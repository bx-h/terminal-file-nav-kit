# terminal-file-nav-kit

One-command macOS setup for a fast terminal file workflow:

- `yazi` as the primary terminal file browser
- `fzf`, `bat`, and `fd` for fast file picking with previews
- `ripgrep`, `fzf`, and `bat` for content search with previews
- `neovim` as the default editor for selected files

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/bx-h/terminal-file-nav-kit/main/install.sh | bash
```

If Homebrew is not installed, install it first or run:

```sh
curl -fsSL https://raw.githubusercontent.com/bx-h/terminal-file-nav-kit/main/install.sh | INSTALL_HOMEBREW=1 bash
```

Then restart your terminal or run:

```sh
source ~/.zshrc
```

## Commands

Open Yazi:

```zsh
y
```

Exit Yazi and your shell will change to the directory where you exited.

Pick a file by name or path:

```zsh
fp
```

Search file contents:

```zsh
rgp "keyword"
rgp "TODO|FIXME"
```

## What The Installer Changes

The installer uses Homebrew to install:

```text
yazi fzf bat fd ripgrep neovim
```

It writes a managed block to `~/.zshrc`:

```text
# >>> terminal-file-nav-kit >>>
...
# <<< terminal-file-nav-kit <<<
```

Re-running the installer replaces that block instead of appending duplicates.

If no Neovim config exists, it creates a minimal `~/.config/nvim/init.lua` with syntax highlighting, line numbers, cursorline, true color, and the built-in `habamax` theme. Existing Neovim configs are left unchanged.

## Customize Editor

The wrappers use `FILE_NAV_EDITOR`, defaulting to `nvim`.

```zsh
export FILE_NAV_EDITOR=nvim
```

If `$EDITOR` is empty, the installer also defaults it to `$FILE_NAV_EDITOR`.

## Uninstall

Remove the managed block from `~/.zshrc` and optionally remove the packages:

```sh
brew uninstall yazi fzf bat fd ripgrep neovim
```

The installer creates timestamped `.zshrc.bak.*` backups before changing `~/.zshrc`.
