#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/wait.h>
#include <spawn.h>
#include <libgen.h>

extern char **environ;

int main(int argc, char *argv[]) {
    // If called without window geometry arguments, fall back to sample-window-color.py
    if (argc < 5) {
        char exe_path[1024];
        ssize_t len = readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
        if (len > 0) {
            exe_path[len] = '\0';
            char *dir = dirname(exe_path);
            char py_script[1024];
            snprintf(py_script, sizeof(py_script), "%s/sample-window-color.py", dir);
            if (access(py_script, X_OK) == 0 || access(py_script, R_OK) == 0) {
                char *py_args[] = { "python3", py_script, NULL };
                execvp("python3", py_args);
            }
        }
        printf("#181824\n");
        return 0;
    }

    int at_x = atoi(argv[1]);
    int at_y = atoi(argv[2]);
    int w = atoi(argv[3]);
    int h = atoi(argv[4]);

    if (w <= 0 || h <= 0) {
        printf("SKIP\n");
        return 0;
    }

    int has_mon = (argc >= 9);
    int mon_x = has_mon ? atoi(argv[5]) : 0;
    int mon_y = has_mon ? atoi(argv[6]) : 0;
    int mon_w = has_mon ? atoi(argv[7]) : 0;
    int mon_h = has_mon ? atoi(argv[8]) : 0;

    // Inset horizontally to avoid borders/edges and clamp to visible monitor bounds
    int x1 = at_x + (w > 24 ? 8 : 0);
    int x2 = at_x + w - (w > 24 ? 8 : 0);
    if (has_mon && mon_w > 0) {
        if (x1 < mon_x) x1 = mon_x;
        if (x2 > mon_x + mon_w) x2 = mon_x + mon_w;
    } else if (x1 < 0) {
        x1 = 0;
    }

    int cap_w = x2 - x1;
    if (cap_w < 8) {
        printf("SKIP\n");
        return 0;
    }

    // Sample a 6px strip just below the top edge of the window (avoids 1px hairlines)
    int step = h / 25;
    if (step > 6) step = 6;
    if (step < 2) step = 2;
    int y = at_y + step;
    int cap_h = (h >= step + 6) ? 6 : 1;

    if (has_mon && mon_h > 0) {
        if (y < mon_y) y = mon_y;
        if (y + cap_h > mon_y + mon_h) {
            cap_h = (mon_y + mon_h) - y;
            if (cap_h < 1) {
                printf("SKIP\n");
                return 0;
            }
        }
    } else if (y < 0) {
        y = 0;
    }

    char geom[96];
    snprintf(geom, sizeof(geom), "%d,%d %dx%d", x1, y, cap_w, cap_h);

    int pipefd[2];
    if (pipe(pipefd) != 0) {
        printf("SKIP\n");
        return 0;
    }

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDOUT_FILENO);
    posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    posix_spawn_file_actions_addclose(&actions, pipefd[0]);
    posix_spawn_file_actions_addclose(&actions, pipefd[1]);

    char *const grim_args_scaled[] = { "grim", "-s", "0.5", "-g", geom, "-t", "ppm", "-", NULL };
    char *const grim_args_native[] = { "grim", "-g", geom, "-t", "ppm", "-", NULL };
    char *const *grim_args = (cap_w >= 400) ? grim_args_scaled : grim_args_native;
    pid_t pid;
    if (posix_spawnp(&pid, "grim", &actions, NULL, grim_args, environ) != 0) {
        posix_spawn_file_actions_destroy(&actions);
        close(pipefd[0]);
        close(pipefd[1]);
        printf("SKIP\n");
        return 0;
    }
    posix_spawn_file_actions_destroy(&actions);
    close(pipefd[1]);

    FILE *f = fdopen(pipefd[0], "rb");
    if (!f) {
        close(pipefd[0]);
        waitpid(pid, NULL, 0);
        printf("SKIP\n");
        return 0;
    }

    // Read PPM header: "P6\n<w> <h>\n255\n"
    char magic[3] = {0};
    if (fread(magic, 1, 2, f) != 2 || magic[0] != 'P' || magic[1] != '6') {
        fclose(f);
        waitpid(pid, NULL, 0);
        printf("SKIP\n");
        return 0;
    }

    int pw = 0, ph = 0, maxval = 0;
    int c;
    while ((c = fgetc(f)) != EOF && (c == ' ' || c == '\n' || c == '\r' || c == '\t'));
    if (c == '#') {
        while ((c = fgetc(f)) != EOF && c != '\n');
    } else if (c != EOF) {
        ungetc(c, f);
    }
    if (fscanf(f, "%d %d", &pw, &ph) != 2 || pw <= 0 || ph <= 0) {
        fclose(f);
        waitpid(pid, NULL, 0);
        printf("SKIP\n");
        return 0;
    }
    while ((c = fgetc(f)) != EOF && (c == ' ' || c == '\n' || c == '\r' || c == '\t'));
    if (c != EOF) ungetc(c, f);
    if (fscanf(f, "%d", &maxval) != 1) {
        fclose(f);
        waitpid(pid, NULL, 0);
        printf("SKIP\n");
        return 0;
    }
    fgetc(f); // single whitespace char after maxval

    size_t total_bytes = (size_t)pw * (size_t)ph * 3;
    unsigned char *px = malloc(total_bytes);
    if (!px) {
        fclose(f);
        waitpid(pid, NULL, 0);
        printf("SKIP\n");
        return 0;
    }

    size_t read_bytes = fread(px, 1, total_bytes, f);
    fclose(f);
    waitpid(pid, NULL, 0);

    size_t num_pixels = read_bytes / 3;
    if (num_pixels == 0) {
        free(px);
        printf("SKIP\n");
        return 0;
    }

    // 16-step quantization buckets (16 * 16 * 16 = 4096)
    static uint32_t bucket_counts[4096];
    static uint32_t bucket_r[4096];
    static uint32_t bucket_g[4096];
    static uint32_t bucket_b[4096];
    memset(bucket_counts, 0, sizeof(bucket_counts));
    memset(bucket_r, 0, sizeof(bucket_r));
    memset(bucket_g, 0, sizeof(bucket_g));
    memset(bucket_b, 0, sizeof(bucket_b));

    int max_bucket = 0;
    uint32_t max_count = 0;

    for (size_t i = 0; i < num_pixels; i++) {
        unsigned char r = px[i * 3];
        unsigned char g = px[i * 3 + 1];
        unsigned char b = px[i * 3 + 2];
        int b_idx = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
        bucket_counts[b_idx]++;
        bucket_r[b_idx] += r;
        bucket_g[b_idx] += g;
        bucket_b[b_idx] += b;
        if (bucket_counts[b_idx] > max_count) {
            max_count = bucket_counts[b_idx];
            max_bucket = b_idx;
        }
    }
    free(px);

    if (max_count == 0) {
        printf("SKIP\n");
        return 0;
    }

    int avg_r = (int)(bucket_r[max_bucket] / max_count);
    int avg_g = (int)(bucket_g[max_bucket] / max_count);
    int avg_b = (int)(bucket_b[max_bucket] / max_count);

    printf("#%02x%02x%02x\n", avg_r, avg_g, avg_b);
    return 0;
}
