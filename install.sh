#!/usr/bin/env bash
set -euo pipefail

KIT_NAME="terminal-file-nav-kit"
START_MARKER="# >>> ${KIT_NAME} >>>"
END_MARKER="# <<< ${KIT_NAME} <<<"
LUA_START_MARKER="-- >>> ${KIT_NAME} >>>"
LUA_END_MARKER="-- <<< ${KIT_NAME} <<<"
FORMULAE=(yazi fzf bat fd ripgrep neovim lazygit git-delta)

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

write_managed_block() {
  local file="$1"
  local start="$2"
  local end="$3"
  local tmp base raw block

  mkdir -p "$(dirname "$file")"
  touch "$file"

  raw="$(mktemp)"
  base="$(mktemp)"
  block="$(mktemp)"
  tmp="$(mktemp)"

  cat > "$block"

  awk -v start="$start" -v end="$end" '
    $0 == start { skip = 1; next }
    $0 == end { skip = 0; next }
    skip != 1 { print }
  ' "$file" > "$raw"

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
      printf '\n\n%s\n' "$start"
    else
      printf '%s\n' "$start"
    fi
    cat "$block"
    printf '%s\n' "$end"
  } > "$tmp"

  if ! cmp -s "$tmp" "$file"; then
    cp "$file" "${file}.bak.$(date +%Y%m%d%H%M%S)"
    mv "$tmp" "$file"
    log "Updated $file"
  else
    rm -f "$tmp"
    log "$file is already up to date."
  fi

  rm -f "$raw" "$base" "$block"
}

write_zsh_block() {
  local zshrc="${ZSHRC:-$HOME/.zshrc}"

  write_managed_block "$zshrc" "$START_MARKER" "$END_MARKER" <<'ZSH_BLOCK'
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

diffnav() {
  local root file editor
  root="$(command git rev-parse --show-toplevel 2>/dev/null)" || {
    print -u2 "diffnav: not inside a git repository"
    return 1
  }

  file="$(
    {
      command git -C "$root" diff --name-only --relative
      command git -C "$root" diff --cached --name-only --relative
      command git -C "$root" ls-files --others --exclude-standard
    } | command awk 'NF' | command sort -u | DIFFNAV_ROOT="$root" command fzf \
      --preview 'bash -c '\''cd "$DIFFNAV_ROOT" || exit; file="$1"; if git ls-files --error-unmatch -- "$file" >/dev/null 2>&1; then { git diff --color=always -- "$file"; git diff --cached --color=always -- "$file"; } else git -c color.ui=always diff --no-index -- /dev/null "$file"; fi | delta --dark --paging=never --line-numbers'\'' _ {}'
  )"

  editor="$(__file_nav_editor)"
  [ -n "$file" ] && [ -e "$root/$file" ] && ${=editor} "$root/$file"
}
ZSH_BLOCK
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

write_lazygit_config() {
  local config_dir="${LAZYGIT_CONFIG_DIR:-$HOME/.config/lazygit}"
  local config_file="$config_dir/config.yml"

  mkdir -p "$config_dir"

  if [ ! -f "$config_file" ]; then
    cat > "$config_file" <<'LAZYGIT_CONFIG'
gui:
  showIcons: true

git:
  paging:
    colorArg: always
    pager: delta --dark --paging=never --line-numbers
LAZYGIT_CONFIG
    log "Created $config_file"
    return
  fi

  if grep -Fq "pager: delta --dark --paging=never" "$config_file"; then
    log "$config_file already uses delta."
  else
    log "$config_file already exists; leaving it unchanged. Add git.paging.pager: delta --dark --paging=never --line-numbers manually if desired."
  fi
}

install_yazi_plugins() {
  local package_file="${YAZI_CONFIG_DIR:-$HOME/.config/yazi}/package.toml"

  if ! command -v ya >/dev/null 2>&1; then
    log "ya is unavailable; skipping Yazi plugins."
    return
  fi

  if [ -f "$package_file" ] &&
    grep -Fq 'use = "yazi-rs/plugins:git"' "$package_file" &&
    grep -Fq 'use = "yazi-rs/plugins:vcs-files"' "$package_file"; then
    log "Yazi Git plugins are already listed in $package_file."
    return
  fi

  log "Installing Yazi Git plugins."
  env -u GITHUB_TOKEN -u GH_TOKEN ya pkg add yazi-rs/plugins:git yazi-rs/plugins:vcs-files
}

write_yazi_config() {
  local config_dir="${YAZI_CONFIG_DIR:-$HOME/.config/yazi}"

  write_managed_block "$config_dir/init.lua" "$LUA_START_MARKER" "$LUA_END_MARKER" <<'YAZI_INIT'
require("git"):setup {
	order = 1500,
}
YAZI_INIT

  write_managed_block "$config_dir/yazi.toml" "$START_MARKER" "$END_MARKER" <<'YAZI_TOML'
[[plugin.prepend_fetchers]]
url   = "*"
run   = "git"
group = "git"

[[plugin.prepend_fetchers]]
url   = "*/"
run   = "git"
group = "git"
YAZI_TOML

  write_managed_block "$config_dir/keymap.toml" "$START_MARKER" "$END_MARKER" <<'YAZI_KEYMAP'
[[mgr.prepend_keymap]]
on   = [ "g", "c" ]
run  = "plugin vcs-files"
desc = "Show Git file changes"

[[mgr.prepend_keymap]]
on   = [ "g", "l" ]
run  = "shell --block -- lazygit"
desc = "Open lazygit"
YAZI_KEYMAP
}

print_summary() {
  cat <<'SUMMARY'

Installed commands:
  y      Open Yazi and cd to the directory where you exit.
  fp     Pick a file with fzf, preview it with bat, and open it in Neovim.
  rgp    Search file contents with ripgrep, preview with bat, and open at the matched line.
  lazygit
         Open the main Git TUI.
  diffnav
         Pick a changed Git file, preview only its diff with delta, and open it in Neovim.

Yazi Git shortcuts:
  g c    Show changed files through vcs-files.yazi.
  g l    Open lazygit from Yazi.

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
  write_lazygit_config
  install_yazi_plugins
  write_yazi_config
  print_summary
}

main "$@"
