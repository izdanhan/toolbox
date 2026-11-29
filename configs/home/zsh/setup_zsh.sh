#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ZSHRC_SOURCE="${ZSHRC_SOURCE:-$SCRIPT_DIR/zshrc}"
ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"

install_zsh_package() {
  if command -v zsh >/dev/null 2>&1; then
    echo "zsh already installed: $(zsh --version)"
    return 0
  fi

  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update && sudo apt-get install -y zsh git curl
  elif command -v dnf >/dev/null 2>&1; then
    sudo dnf install -y zsh git curl
  else
    echo "Error: Unsupported package manager. Install zsh, git, and curl manually." >&2
    exit 1
  fi
}

install_oh_my_zsh() {
  if [ -d "$HOME/.oh-my-zsh" ]; then
    echo "Oh My Zsh already exists at $HOME/.oh-my-zsh"
    return 0
  fi

  # RUNZSH=no avoids dropping into an interactive zsh subshell mid-script;
  # CHSH=no avoids prompting for password inside a scripted run.
  RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
}

clone_or_update_repo() {
  local repo_url="$1"
  local target_dir="$2"

  if [ -d "$target_dir/.git" ]; then
    git -C "$target_dir" pull --ff-only
  else
    mkdir -p "$(dirname -- "$target_dir")"
    git clone --depth=1 "$repo_url" "$target_dir"
  fi
}

deploy_zshrc() {
  if [ ! -f "$ZSHRC_SOURCE" ]; then
    echo "Error: Source file not found at '$ZSHRC_SOURCE'. Set ZSHRC_SOURCE=/path/to/zshrc if it lives elsewhere." >&2
    exit 1
  fi

  if [ -e "$HOME/.zshrc" ] || [ -L "$HOME/.zshrc" ]; then
    local backup_path="$HOME/.zshrc.bak.$(date +%Y%m%d-%H%M%S)"
    cp -a "$HOME/.zshrc" "$backup_path"
    echo "Backed up existing ~/.zshrc to $backup_path"
  fi

  cp -f "$ZSHRC_SOURCE" "$HOME/.zshrc"
  echo "Copied $ZSHRC_SOURCE -> $HOME/.zshrc"
}

install_zsh_package
install_oh_my_zsh
clone_or_update_repo "https://github.com/zsh-users/zsh-autosuggestions" "$ZSH_CUSTOM/plugins/zsh-autosuggestions"
clone_or_update_repo "https://github.com/zsh-users/zsh-syntax-highlighting.git" "$ZSH_CUSTOM/plugins/zsh-syntax-highlighting"
deploy_zshrc

current_shell="$(getent passwd "$USER" | cut -d: -f7)"
   if [ "$current_shell" != "$(command -v zsh)" ]; then
     chsh -s "$(command -v zsh)"
   fi
