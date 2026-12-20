#!/usr/bin/env bash
set -euo pipefail

usage() {
  sed -n '1,120p' "$0" | sed -n '/^# Usage:/,/^$/p' | sed 's/^# //'
}

# Usage:
#   ./setup.sh [--macos|--linux] [--user USER] [--host-platform PLATFORM] [--install-nix] [--dry-run|--no-switch] [--yes] [--no-nvim-sync]
#
# Fresh-machine bootstrap for this dotfiles repo.
#
# What it does:
#   1. Detects OS, username, home directory, and CPU architecture.
#   2. Optionally installs Determinate Nix when Nix is missing.
#   3. Builds and previews removals. --dry-run stops here; --yes approves them.
#      --no-switch remains an alias for --dry-run.
#   4. On macOS, builds/applies nix-darwin + Home Manager.
#   5. On Linux, builds/applies standalone Home Manager.
#   6. Syncs Neovim plugins with Lazy unless --no-nvim-sync is passed.
#
# Notes:
#   - If Nix is missing, pass --install-nix to run the Determinate Nix installer.
#   - Existing Home Manager-managed file conflicts are backed up with .hm-backup.
#     After a switch, any newly created backup is listed with a restore hint.
#   - Machine-local shell overrides belong in ~/.zshrc.local and
#     ~/.bash_aliases.local; Home Manager never touches those files.

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
dotfiles_home="${HOME:-}"

# Follow the generation's top-level link, not links inside home-files.
managed_paths() {
  (cd "$1" && find . \( -type f -o -type l \) -print0)
}

preview_dropped() {
  local old="$1" new="$2" label="$3" path
  [[ -d "$old" ]] || return 0
  managed_paths "$old" | while IFS= read -r -d '' path; do
    if [[ ! -e "$new/$path" && ! -L "$new/$path" ]]; then
      printf '  %s%s\n' "$label" "${path#./}"
    fi
  done
}

# Use the built targets, including generated files, rather than walking $HOME.
snapshot_backups() {
  local path
  while IFS= read -r -d '' path; do
    path="$dotfiles_home/${path#./}"
    if [[ -e "$path.hm-backup" ]]; then
      printf '%s\n' "$path.hm-backup"
    fi
  done <"$work/targets" | sort -u
}

# Print backups present in the after-list but not the before-list.
report_new_backups() {
  local before="$1" after="$2" new
  new="$(comm -13 "$before" "$after")"
  [ -n "$new" ] || return 0
  echo
  echo "Home Manager replaced these files and kept a backup:"
  printf '%s\n' "$new" | sed 's/^/  /'
  echo "Merge the parts you still need into ~/.zshrc.local or ~/.bash_aliases.local."
  echo "Those files are never managed, so they survive every future switch."
}

brew_cleanup() {
  PATH="$prefix/bin:$PATH" HOMEBREW_NO_AUTO_UPDATE=1 brew bundle cleanup --file="$work/Brewfile" "$@" </dev/null
}

# Bundle returns 1 for removals, but also for errors. Redirect stdin above
# so Brew's interactive prompt cannot turn a preview into a cleanup.
preview_brew() {
  local output status=0
  output="$(brew_cleanup)" || status=$?
  if [[ $status == 0 && -z "$output" ]]; then
    return 0
  fi
  case "$status:$output" in
    [01]:'Would uninstall '*|[01]:'Would untap:'*|0:"Would \`brew cleanup\`:"*)
      printf '%s\n' "$output" ;;
    *)
      printf 'Homebrew cleanup preview failed (exit %s): %s\n' "$status" "$output" >&2
      return 1 ;;
  esac
}

confirm_removals() {
  local answer
  [[ $assume_yes == 0 ]] || return 0
  printf 'Proceed with these removals? [y/N] ' >&2
  if ! IFS= read -r answer || [[ ! "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]; then
    echo 'Cancelled.' >&2
    return 1
  fi
}

if [ "${SETUP_SH_LIB_ONLY:-0}" = 1 ]; then
  # shellcheck disable=SC2317
  return 0 2>/dev/null || exit 0
fi

dotfiles_user="${USER:-$(id -un)}"
host_platform=""
target_os=""
install_nix=0
do_switch=1
assume_yes=0
do_nvim_sync=1

while [ "$#" -gt 0 ]; do
  case "$1" in
    --macos|--darwin)
      target_os="Darwin"
      shift
      ;;
    --linux)
      target_os="Linux"
      shift
      ;;
    --user)
      dotfiles_user="${2:?missing value for --user}"
      shift 2
      ;;
    --host-platform)
      host_platform="${2:?missing value for --host-platform}"
      shift 2
      ;;
    --install-nix)
      install_nix=1
      shift
      ;;
    --yes)
      assume_yes=1
      shift
      ;;
    --dry-run|--no-switch)
      do_switch=0
      shift
      ;;
    --no-nvim-sync)
      do_nvim_sync=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

detected_os="$(uname -s)"
if [ -z "$target_os" ]; then
  target_os="$detected_os"
fi

case "$target_os" in
  Darwin|Linux) ;;
  *)
    echo "Unsupported target OS: $target_os" >&2
    exit 1
    ;;
esac

if [ "$target_os" != "$detected_os" ]; then
  echo "Requested $target_os but this machine reports $detected_os." >&2
  exit 1
fi

if [ -z "$host_platform" ]; then
  case "$target_os:$(uname -m)" in
    Darwin:arm64) host_platform="aarch64-darwin" ;;
    Darwin:x86_64) host_platform="x86_64-darwin" ;;
    Linux:x86_64) host_platform="x86_64-linux" ;;
    Linux:aarch64|Linux:arm64) host_platform="aarch64-linux" ;;
    *)
      echo "Unsupported architecture: $target_os $(uname -m)" >&2
      exit 1
      ;;
  esac
fi

case "$host_platform" in
  aarch64-darwin|x86_64-darwin|x86_64-linux|aarch64-linux) ;;
  *)
    echo "Unsupported host platform: $host_platform" >&2
    exit 1
    ;;
esac

case "$target_os:$host_platform" in
  Darwin:*-darwin|Linux:*-linux) ;;
  *)
    echo "Host platform $host_platform does not match target OS $target_os." >&2
    exit 1
    ;;
esac

if [ -z "$dotfiles_home" ]; then
  if [ "$target_os" = "Darwin" ]; then
    dotfiles_home="/Users/${dotfiles_user}"
  else
    dotfiles_home="/home/${dotfiles_user}"
  fi
fi

if [ "$target_os" = "Darwin" ] && ! xcode-select -p >/dev/null 2>&1; then
  echo "Command Line Tools are missing. Run this, then rerun setup:"
  echo "  xcode-select --install"
  exit 1
fi

if ! command -v nix >/dev/null 2>&1; then
  if [ "$install_nix" -ne 1 ]; then
    echo "Nix is not installed."
    echo "Rerun with --install-nix to install Determinate Nix:"
    echo "  ./setup.sh --install-nix"
    exit 1
  fi

  curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install
fi

if [ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
  # shellcheck disable=SC1091
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi

if ! command -v nix >/dev/null 2>&1; then
  echo "nix is still not on PATH. Open a new terminal and rerun setup." >&2
  exit 1
fi

export DOTFILES_USER="$dotfiles_user"
export DOTFILES_HOST_PLATFORM="$host_platform"
export DOTFILES_HOME="$dotfiles_home"

echo "Dotfiles repo:       $repo_dir"
echo "Target OS:           $target_os"
echo "User:                $DOTFILES_USER"
echo "Home:                $DOTFILES_HOME"
echo "Host platform:       $DOTFILES_HOST_PLATFORM"
echo "Stable symlink:      ${dotfiles_home}/.dotfiles -> $repo_dir"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
nix_cmd=(nix --extra-experimental-features 'nix-command flakes')
# Build, preview and switch the same source, even if the checkout changes.
flake="path:$(cd "$repo_dir" && "${nix_cmd[@]}" eval --impure --raw --expr '(builtins.getFlake (toString ./.)).outPath')"
"${nix_cmd[@]}" flake check "$flake" --impure

state="${XDG_STATE_HOME:-$dotfiles_home/.local/state}"
old_home="$state/home-manager/gcroots/current-home"
if [[ ! -e "$old_home" && ! -L "$old_home" ]]; then
  old_home="$state/nix/profiles/home-manager"
  if [[ ! -e "$old_home" && ! -L "$old_home" ]]; then
    old_home="${NIX_STATE_DIR:-/nix/var/nix}/profiles/per-user/$dotfiles_user/home-manager"
  fi
fi
new="$work/result"
brew_plan=''
removals=0
removal_count=0

if [ "$target_os" = "Darwin" ]; then
  if command -v darwin-rebuild >/dev/null 2>&1; then
    darwin_rebuild=(darwin-rebuild)
  else
    darwin_rebuild=(nix --extra-experimental-features 'nix-command flakes' run github:nix-darwin/nix-darwin/nix-darwin-26.05#darwin-rebuild --)
  fi

  (cd "$work" && "${darwin_rebuild[@]}" build --flake "$flake#mac" --impure)
  old=/run/current-system
  mac="$flake#darwinConfigurations.mac.config"
  new_home="$("${nix_cmd[@]}" eval --impure --raw "$mac.home-manager.users.$dotfiles_user.home.activationPackage.outPath")"
else
  home_manager=("${nix_cmd[@]}" run github:nix-community/home-manager/release-26.05 -- --flake "$flake#$dotfiles_user" --impure)
  (cd "$work" && "${home_manager[@]}" build)
  old="$old_home"
  new_home="$new"
fi

if [[ ! -d "$new" || ! -d "$new_home/home-files" ]] ||
   [[ ( -L "$old_home" || -e "$old_home" ) && ! -d "$old_home/home-files" ]]; then
  echo 'Cannot inspect the Home Manager generations. Stopping.' >&2
  exit 1
fi
if [[ -e "$old" || -L "$old" ]]; then
  changes="$("${nix_cmd[@]}" store diff-closures "$old" "$new")"
  printf 'Nix closure changes:\n%s\n' "${changes:-  (none)}"
  if [[ "$changes" == *' removed'* || "$changes" == *'→ ∅'* ]]; then
    removals=1
    removal_count="$(printf '%s\n' "$changes" | awk '/ removed|→ ∅/ { n++ } END { print n+0 }')"
  fi
fi

link="$dotfiles_home/.dotfiles"
if [[ -e "$link" && ! -L "$link" && ! "$link" -ef "$repo_dir" ]]; then
  echo "Refusing to replace $link. Move it aside first." >&2
  exit 1
fi
managed_paths "$new_home/home-files" >"$work/targets"
{
  if [[ -L "$link" && ! "$link" -ef "$repo_dir" ]]; then
    printf '  Replace %s -> %s\n' "$link" "$(readlink "$link")"
  fi
  preview_dropped "$old_home/home-files" "$new_home/home-files" 'Stop managing ~/'
  preview_dropped "$old_home/home-path/bin" "$new_home/home-path/bin" 'Remove command: '
  while IFS= read -r -d '' path; do
    target="$dotfiles_home/${path#./}"
    if [[ -L "$target" ]]; then
      if [[ $(readlink "$target") != /nix/store/*-home-manager-files/* ]]; then
        printf '  Replace or conflict with link: %s\n' "$target"
      fi
    elif [[ -e "$target" ]]; then
      printf '  Move to backup: %s -> %s.hm-backup\n' "$target" "$target"
      if [[ -e "$target.hm-backup" || -L "$target.hm-backup" ]]; then
        echo "  Backup already exists. Move $target.hm-backup aside first."
        backup_conflict=1
      fi
    fi
  done <"$work/targets"
  if [[ $target_os == Darwin ]]; then
    preview_dropped "$old_home/LaunchAgents" "$new_home/LaunchAgents" "$dotfiles_home/Library/LaunchAgents/"
    for dir in etc Library/LaunchAgents Library/LaunchDaemons user/Library/LaunchAgents sw/bin; do
      preview_dropped "$old/$dir" "$new/$dir" "nix-darwin: $dir/"
    done
    preview_dropped '/Applications/Nix Apps' "$new/Applications" '/Applications/Nix Apps/'
    preview_dropped '/Library/Fonts/Nix Fonts' "$new/Library/Fonts/Nix Fonts" '/Library/Fonts/Nix Fonts/'
    font_version="$new_home/home-files/Library/Fonts/.home-manager-fonts-version"
    if [[ -f "$font_version" ]] && ! cmp -s "$font_version" "$dotfiles_home/Library/Fonts/.home-manager-fonts-version"; then
      preview_dropped "$dotfiles_home/Library/Fonts/HomeManager" "$(<"$font_version")/share/fonts" "$dotfiles_home/Library/Fonts/HomeManager/"
    fi
    if [[ -e /var/lib/linux-builder || -L /var/lib/linux-builder ]]; then
      echo '  Delete /var/lib/linux-builder (nix-darwin Linux builder disabled)'
    fi
    prefix="$("${nix_cmd[@]}" eval --impure --raw "$mac.homebrew.prefix")"
    if [[ -d "$prefix/.git" || -d "$prefix/Homebrew/.git" ]]; then
      echo "  Migrate Homebrew under $prefix (remove old Git checkout, keep packages)"
    fi
  fi
} >"$work/removed"
if [[ -s "$work/removed" ]]; then
  echo 'Paths to remove or replace:'
  printf '%s\n' "$(<"$work/removed")"
  removals=1
  path_count="$(awk '!/^  Backup already exists\./ { n++ } END { print n+0 }' "$work/removed")"
  removal_count=$((removal_count + path_count))
fi

if [[ $target_os == Darwin ]]; then
  if [[ -x "$prefix/bin/brew" ]]; then
    "${nix_cmd[@]}" eval --impure --raw "$mac.homebrew.brewfile" >"$work/Brewfile"
    [[ -s "$work/Brewfile" ]] || { echo 'Empty Brewfile. Stopping.' >&2; exit 1; }
    brew_plan="$(preview_brew)"
    if [[ -n "$brew_plan" ]]; then
      printf 'Homebrew cleanup (also resets tap trust to the Brewfile):\n%s\n' "$brew_plan"
      removals=1
      # Captured Brew output lists one item per line, with headings and a hint.
      brew_count="$(printf '%s\n' "$brew_plan" | awk '
        /^[[:space:]]*$/ || /^Would uninstall .*:$/ || /^Would untap:$/ ||
        /^Would `brew cleanup`:$/ || /^Run `brew bundle cleanup --force`/ { next }
        { n++ }
        END { print n+0 }
      ')"
      removal_count=$((removal_count + brew_count))
    fi
  else
    echo "No $prefix/bin/brew yet. Skipping cleanup."
  fi
fi

if [[ $do_switch == 0 ]]; then
  if [[ $removal_count == 0 ]]; then
    echo 'Dry run: nothing would be removed. Nothing was changed.'
  else
    printf 'Dry run: %s item(s) would be removed. Nothing was changed.\n' "$removal_count"
  fi
  exit 0
fi
if [[ ${backup_conflict:-0} == 1 ]]; then
  echo 'Stopping to protect existing backups.' >&2
  exit 1
fi
if [[ $removals == 1 ]]; then
  confirm_removals
fi

snapshot_backups >"$work/before"
if [[ ! "$link" -ef "$repo_dir" ]]; then
  ln -sfn "$repo_dir" "$link"
fi
if [[ $target_os == Darwin ]]; then
  sudo env DOTFILES_USER="$DOTFILES_USER" DOTFILES_HOME="$DOTFILES_HOME" DOTFILES_HOST_PLATFORM="$DOTFILES_HOST_PLATFORM" \
    "${darwin_rebuild[@]}" switch --flake "$flake#mac" --impure
else
  "${home_manager[@]}" -b hm-backup switch
fi
snapshot_backups >"$work/after"
report_new_backups "$work/before" "$work/after"

if [[ $target_os == Linux && -x /usr/bin/bwrap && ! -e /etc/apparmor.d/codex-bwrap ]] &&
   grep -qs '^1$' /proc/sys/kernel/apparmor_restrict_unprivileged_userns; then
  echo "If Codex fails with 'bwrap: loopback', check 'Codex sandbox on Ubuntu' in $repo_dir/README.md."
  echo "To install the profile, run from $repo_dir: sudo ./linux/apparmor-codex.sh"
fi

if [[ -n "$brew_plan" ]]; then
  # Installation can change the dependency graph. Don't apply a different list.
  current_plan="$(preview_brew)"
  if [[ "$current_plan" != "$brew_plan" ]]; then
    echo 'Homebrew cleanup changed after switch. Skipping cleanup. Rerun to review.' >&2
    exit 1
  fi
  brew_cleanup --force
fi

if [ "$do_nvim_sync" -eq 1 ]; then
  if command -v nvim >/dev/null 2>&1; then
    nvim --headless '+Lazy! sync' '+qa'
  else
    echo "nvim is not on PATH yet. Open a new terminal after switch, then run:"
    echo "  nvim --headless '+Lazy! sync' '+qa'"
  fi
fi

echo "Setup complete."
