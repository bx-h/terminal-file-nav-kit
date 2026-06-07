#!/usr/bin/env bash
set -euo pipefail

KIT_NAME="terminal-file-nav-kit"
START_MARKER="# >>> ${KIT_NAME} >>>"
END_MARKER="# <<< ${KIT_NAME} <<<"
FORMULAE=(yazi fzf bat fd ripgrep neovim)

log() {
  printf '[%s] %s\n' "$KIT_NAME" "$*"
}

die() {
  printf '[%s] ERROR: %s\n' "$KIT_NAME" "$*" >&2
  exit 1
}

ensure_macos() {
  [ "$(uname -s)" = "Darwin" ] || die "This installer currently supports macOS only."
}

load_brew() {
  if command -v brew >/dev/null 2>&1; then
    return
  fi

  if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
    return
  fi

  if [ -x /usr/local/bin/brew ]; then
    eval "$(/usr/local/bin/brew shellenv)"
    return
  fi
}

ensure_brew() {
  load_brew

  if command -v brew >/dev/null 2>&1; then
    return
  fi

  if [ "${INSTALL_HOMEBREW:-0}" = "1" ]; then
    log "Installing Homebrew with the official installer."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    load_brew
  fi

  command -v brew >/dev/null 2>&1 || die "Homebrew is required. Install it first or run with INSTALL_HOMEBREW=1."
}

ensure_brew_shellenv() {
  local zprofile="${ZPROFILE:-$HOME/.zprofile}"
  local brew_bin brew_line

  brew_bin="$(command -v brew)"
  brew_line="eval \"\$(${brew_bin} shellenv)\""

  touch "$zprofile"
  if ! grep -Fq "$brew_line" "$zprofile"; then
    log "Adding Homebrew shellenv to $zprofile"
    printf '\n%s\n' "$brew_line" >> "$zprofile"
  fi
}

install_formulae() {
  local missing=()
  local formula

  for formula in "${FORMULAE[@]}"; do
    if ! brew list --formula "$formula" >/dev/null 2>&1; then
      missing+=("$formula")
    fi
  done

  if [ "${#missing[@]}" -eq 0 ]; then
    log "All Homebrew packages are already installed."
    return
  fi

  log "Installing Homebrew packages: ${missing[*]}"
  brew install "${missing[@]}"
}

write_zsh_block() {
  local zshrc="${ZSHRC:-$HOME/.zshrc}"
  local tmp base raw

  mkdir -p "$(dirname "$zshrc")"
  touch "$zshrc"

  raw="$(mktemp)"
  base="$(mktemp)"
  tmp="$(mktemp)"

  awk -v start="$START_MARKER" -v end="$END_MARKER" '
    $0 == start { skip = 1; next }
    $0 == end { skip = 0; next }
    skip != 1 { print }
  ' "$zshrc" > "$raw"

  awk '
    { lines[NR] = $0 }
    END {
      n = NR
      while (n > 0 && lines[n] == "") {
        n--
      }
      for (i = 1; i <= n; i++) {
        print lines[i]
      }
    }
  ' "$raw" > "$base"

  {
    cat "$base"
    if [ -s "$base" ]; then
      printf '\n\n%s\n' "$START_MARKER"
    else
      printf '%s\n' "$START_MARKER"
    fi
    cat <<'ZSH_BLOCK'
export FILE_NAV_EDITOR="${FILE_NAV_EDITOR:-nvim}"
export EDITOR="${EDITOR:-$FILE_NAV_EDITOR}"

__file_nav_editor() {
  if [ -n "$FILE_NAV_EDITOR" ]; then
    print -r -- "$FILE_NAV_EDITOR"
  elif [ -n "$EDITOR" ]; then
    print -r -- "$EDITOR"
  elif command -v nvim >/dev/null 2>&1; then
    print -r -- "nvim"
  else
    print -r -- "vim"
  fi
}

function y() {
  local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
  command yazi "$@" --cwd-file="$tmp"
  IFS= read -r -d '' cwd < "$tmp"
  [ "$cwd" != "$PWD" ] && [ -d "$cwd" ] && builtin cd -- "$cwd"
  command rm -f -- "$tmp"
}

fp() {
  local file editor
  file=$(command fd --type f --hidden --exclude .git | \
    command fzf --preview 'command bat --style=numbers --color=always --line-range :300 {}')
  editor="$(__file_nav_editor)"
  [ -n "$file" ] && ${=editor} "$file"
}

rgp() {
  local editor
  editor="$(__file_nav_editor)"
  command rg --column --line-number --no-heading --color=always --smart-case "${*:-}" |
    command fzf --ansi \
      --delimiter : \
      --preview 'command bat --style=numbers --color=always --highlight-line {2} {1}' \
      --bind "enter:become($editor {1} +{2})"
}
ZSH_BLOCK
    printf '%s\n' "$END_MARKER"
  } > "$tmp"

  if ! cmp -s "$tmp" "$zshrc"; then
    cp "$zshrc" "${zshrc}.bak.$(date +%Y%m%d%H%M%S)"
    mv "$tmp" "$zshrc"
    log "Updated $zshrc"
  else
    rm -f "$tmp"
    log "$zshrc is already up to date."
  fi

  rm -f "$raw" "$base"
}

write_nvim_config() {
  local config_dir="${NVIM_CONFIG_DIR:-$HOME/.config/nvim}"
  local init_lua="$config_dir/init.lua"
  local init_vim="$config_dir/init.vim"

  mkdir -p "$config_dir"

  if [ -f "$init_lua" ] || [ -f "$init_vim" ]; then
    log "Neovim config already exists; leaving it unchanged."
    return
  fi

  cat > "$init_lua" <<'NVIM_CONFIG'
-- Minimal Neovim defaults for terminal-file-nav-kit.
vim.opt.number = true
vim.opt.cursorline = true
vim.opt.termguicolors = true
vim.opt.signcolumn = "yes"

vim.cmd("syntax enable")
vim.cmd("filetype plugin indent on")

pcall(vim.cmd.colorscheme, "habamax")
NVIM_CONFIG

  log "Created $init_lua"
}

print_summary() {
  cat <<'SUMMARY'

Installed commands:
  y      Open Yazi and cd to the directory where you exit.
  fp     Pick a file with fzf, preview it with bat, and open it in Neovim.
  rgp    Search file contents with ripgrep, preview with bat, and open at the matched line.

Restart your terminal or run:
  source ~/.zshrc
SUMMARY
}

main() {
  ensure_macos
  ensure_brew
  ensure_brew_shellenv
  install_formulae
  write_zsh_block
  write_nvim_config
  print_summary
}

main "$@"
