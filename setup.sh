#!/bin/bash
# Set up one of my machines from my dotfiles (github.com/0thomasholland/dotfiles,
# private). Safe to run again: it skips whatever is already done.
#
#   curl -fsSLO https://thomasholland.link/setup.sh
#   less setup.sh          # read it first
#   bash setup.sh th-mbp   # or th-macmini (macOS), th-desktop (Linux)
#
# What it does: Command Line Tools and Homebrew (macOS), Determinate Nix, GitHub
# sign-in in the browser, a clone of the dotfiles, then the machine's Nix
# config (nix-darwin on a Mac, home-manager on Linux). It holds no secrets; the
# private repo needs the GitHub sign-in.
set -euo pipefail

host=${1:-}
branch=${DOTFILES_BRANCH:-nix}
dir="$HOME/.local/share/chezmoi"
url=https://github.com/0thomasholland/dotfiles.git
nix=/nix/var/nix/profiles/default/bin/nix

case "$host" in
  th-mbp | th-macmini | th-desktop) ;;
  *)
    echo "usage: bash setup.sh th-mbp | th-macmini | th-desktop" >&2
    exit 1
    ;;
esac

step() { printf '\n==> %s\n' "$*"; }

if [[ "$OSTYPE" == darwin* ]]; then
  if ! xcode-select -p >/dev/null 2>&1; then
    step "Installing the Command Line Tools (finish the dialog that opens)"
    xcode-select --install || true
    until xcode-select -p >/dev/null 2>&1; do sleep 10; done
  fi
  if [ ! -x /opt/homebrew/bin/brew ]; then
    step "Installing Homebrew (used for apps)"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi
fi

if [ ! -x "$nix" ]; then
  step "Installing Determinate Nix"
  curl -fsSL https://install.determinate.systems/nix | sh -s -- install --no-confirm
fi

# gh and git from Nix for this script only.
step "Fetching gh and git"
PATH="$("$nix" build --no-link --print-out-paths nixpkgs#gh nixpkgs#git | sed 's#$#/bin#' | paste -sd: -):$PATH"
export PATH

if ! gh auth status >/dev/null 2>&1; then
  step "Signing in to GitHub (a browser opens; use the YubiKey there)"
  gh auth login --hostname github.com --git-protocol https --web
fi

# Use the GitHub sign-in over HTTPS, even for a clone whose remote is SSH (the
# YubiKey SSH keys are only set up after this script).
git_gh() {
  git -c credential.helper= -c credential.helper='!gh auth git-credential' \
    -c url.https://github.com/.insteadOf=git@github.com: "$@"
}
if [ -d "$dir/.git" ]; then
  step "Updating the dotfiles in $dir"
  git_gh -C "$dir" pull --ff-only
  git_gh -C "$dir" submodule update --init --quiet
else
  step "Cloning the dotfiles to $dir"
  git_gh clone --branch "$branch" --recurse-submodules "$url" "$dir"
fi

if [[ "$OSTYPE" == darwin* ]]; then
  step "Naming this Mac $host"
  sudo scutil --set LocalHostName "$host"
  sudo scutil --set HostName "$host"
  printf '\nSign in to the App Store now if you have not (App Store apps install next), then press Enter. '
  read -r _
  step "Applying the nix-darwin config for $host (tools, apps and dotfiles)"
  sudo "$nix" run nix-darwin -- switch --flake "$dir#$host"
else
  step "Applying the home-manager config for $USER@$host"
  "$nix" run home-manager -- switch --flake "$dir#$USER@$host"
fi

cat <<'EOF'

Done. Still by hand (see the dotfiles README):
  - Insert the YubiKey, then: cd ~/.ssh && ssh-keygen -K, and rename the
    files to match ~/.ssh/config (id_ed25519_sk_rk_github -> id_ed25519_sk_github).
  - ~/.gitconfig.local with the signing and delta includes.
  - On a Mac: allow AeroSpace under Privacy & Security > Accessibility.
  - Open a new terminal.
EOF
