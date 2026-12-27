return {
  {
    "mason-org/mason.nvim",
    opts = {
      registries = {
        "lua:mason-custom.index",
        "github:mason-org/mason-registry",
      },
    },
  },
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        -- Use system /usr/bin/clangd directly so clangd attaches immediately
        -- and matches the system compiler toolchain.
        clangd = {
          mason = false,
        },
      },
    },
  },
  {
    "scalameta/nvim-metals",
    config = function(self, metals_config)
      local nvim_metals_group = vim.api.nvim_create_augroup("nvim-metals", { clear = true })
      local scala_markers = { "build.sbt", "build.sc", "build.mill", "project.scala", ".scala-build" }

      vim.api.nvim_create_autocmd("FileType", {
        pattern = self.ft,
        callback = function(ev)
          -- Let nvim-jdtls handle standalone/pure Java projects; only attach
          -- Metals to Java buffers that belong to a Scala workspace.
          if vim.bo[ev.buf].filetype == "java" then
            local fname = vim.api.nvim_buf_get_name(ev.buf)
            if fname == "" or not vim.fs.root(fname, scala_markers) then
              return
            end
          end
          require("metals").initialize_or_attach(metals_config)
        end,
        group = nvim_metals_group,
      })
    end,
  },
}
