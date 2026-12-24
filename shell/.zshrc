# --- Omarchy 4.6 Environment ---
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
export PATH="$HOME/.local/bin:$OMARCHY_PATH/bin:$PATH"
command -v mise &>/dev/null && eval "$(mise activate zsh)"


# --- History Configuration ---
HISTFILE=~/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt SHARE_HISTORY          # Share history between active terminal tabs
setopt HIST_IGNORE_ALL_DUPS   # Eliminate duplicate entries
setopt HIST_REDUCE_BLANKS     # Remove unnecessary blanks

# --- Basic Completion (cached for fast shell startup) ---
autoload -Uz compinit
_zcompdump="${ZDOTDIR:-$HOME}/.zcompdump"
_zcompdump_stale=( ${_zcompdump}(N.mh+24) )
if [[ ! -f "$_zcompdump" || ${#_zcompdump_stale} -gt 0 ]]; then
  compinit -d "$_zcompdump"
else
  compinit -C -d "$_zcompdump"
fi
unset _zcompdump _zcompdump_stale

# Enable fzf-tab if installed
[[ -f ~/.zsh/fzf-tab/fzf-tab.plugin.zsh ]] && source ~/.zsh/fzf-tab/fzf-tab.plugin.zsh

# Style the fzf popup to match Catppuccin Mocha colors
export FZF_DEFAULT_OPTS=" \
--color=bg+:#313244,bg:#1e1e2e,spinner:#f5e0dc,hl:#f38ba8 \
--color=fg:#cdd6f4,header:#f38ba8,info:#cba6f7,pointer:#f5e0dc \
--color=marker:#b4befe,fg+:#cdd6f4,prompt:#cba6f7,hl+:#f38ba8 \
--color=selected-bg:#45475a \
--multi"

# Preview directory contents with eza when tabbing through 'cd'
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'eza -1 --color=always --icons $realpath'

# Switch group presentation
zstyle ':fzf-tab:*' switch-group '<' '>'


# --- Eza Aliases ---
alias ls='eza --tree --level=1 --icons=auto --group-directories-first'
alias l='eza -l --icons=auto --group-directories-first'
alias ll='eza -lh --icons=auto --git --group-directories-first'
alias la='eza -a --icons=auto --group-directories-first'
alias lla='eza -lha --icons=auto --git --group-directories-first'
alias lt='eza --tree --level=2 --icons=auto'
alias lta='eza --tree --level=2 -a --icons=auto'

# --- Useful Everyday Aliases ---
alias grep='grep --color=auto'
alias diff='diff --color=auto'
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias mkdir='mkdir -p'

# --- Herdr & AI Agent Helpers ---
alias h='herdr'
alias a='omarchy-agent --inline'
alias agy='agy --dangerously-skip-permissions'
alias antigravity='agy --dangerously-skip-permissions'

# Herdr Dev Layout with editor, AI (defaults to Antigravity/Gemini), and terminal
hdl() {
  [[ -z $HERDR_PANE_ID ]] && { echo "You must be inside a Herdr pane to use hdl."; return 1; }

  local current_dir="${PWD}"
  local editor_pane ai_pane ai2_pane
  local ai="${1:-agy --dangerously-skip-permissions}"
  local ai2="${2:-}"

  editor_pane="$HERDR_PANE_ID"
  herdr tab rename "$HERDR_TAB_ID" "$(basename "$current_dir")" >/dev/null

  # Split tab vertically - top 85%, bottom 15%
  herdr pane split "$editor_pane" --direction down --ratio 0.85 --cwd "$current_dir" --no-focus >/dev/null

  # Split editor pane horizontally - AI on right 30%
  ai_pane=$(herdr pane split "$editor_pane" --direction right --ratio 0.7 --cwd "$current_dir" --no-focus | jq -r '.result.pane.pane_id')

  if [[ -n $ai2 ]]; then
    ai2_pane=$(herdr pane split "$ai_pane" --direction down --ratio 0.5 --cwd "$current_dir" --no-focus | jq -r '.result.pane.pane_id')
    herdr pane run "$ai2_pane" "$ai2" >/dev/null
  fi

  herdr pane run "$ai_pane" "$ai" >/dev/null
  herdr pane run "$editor_pane" "${EDITOR:-nvim} ." >/dev/null
}

#THIS MUST BE AT THE END OF THE FILE FOR SDKMAN TO WORK!!!
export SDKMAN_DIR="$HOME/.sdkman"
[[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]] && source "$HOME/.sdkman/bin/sdkman-init.sh"

# Initialize Starship (cached by binary mtime to avoid fork+exec per shell)
if (( $+commands[starship] )); then
  _starship_cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/starship-init.zsh"
  if [[ ! -r "$_starship_cache" || "$commands[starship]" -nt "$_starship_cache" ]]; then
    mkdir -p "${_starship_cache:h}"
    starship init zsh >| "$_starship_cache"
  fi
  source "$_starship_cache"
  unset _starship_cache
fi

# Save prompt state and restore it before each new active line
STARSHIP_PROMPT="$PROMPT"
_restore_prompt() {
  PROMPT="$STARSHIP_PROMPT"
  echo -ne '\e[6 q'
}
precmd_functions+=(_restore_prompt)

# Transient prompt: collapses to ONLY the blue arrow without '╰─' once executed
autoload -Uz add-zle-hook-widget
_transient_prompt() {
  PROMPT="%B%F{#89b4fa}❯%f%b "
  zle reset-prompt
}
add-zle-hook-widget zle-line-finish _transient_prompt

[ -f "$HOME/.local/bin/env" ] && . "$HOME/.local/bin/env"
