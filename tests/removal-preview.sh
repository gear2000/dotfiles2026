#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck disable=SC1091
SETUP_SH_LIB_ONLY=1 source "$repo_dir/setup.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
prefix="$work"
mkdir -p "$prefix/bin" "$work/old/.config" "$work/new/.config"
ln -s "$work/old" "$work/home-files"
ln -s /missing "$work/old/.config/old file"
touch "$work/old/.config/keep" "$work/new/.config/keep" "$work/new/.config/added"
[[ $(preview_dropped "$work/home-files" "$work/new" 'Stop managing ~/') == '  Stop managing ~/.config/old file' ]]
[[ -z $(preview_dropped "$work/old" "$work/old" '') ]]

printf 'brew "git"\n' >"$work/Brewfile"
cat >"$prefix/bin/brew" <<'FAKE'
#!/usr/bin/env bash
set -eu
[[ $# == 3 && $1 == bundle && $2 == cleanup && $3 == --file=*/Brewfile ]]
[[ $HOMEBREW_NO_AUTO_UPDATE == 1 && -s ${3#--file=} ]]
if read -r answer; then exit 9; fi
printf '%s' "$BREW_OUTPUT"
exit "$BREW_STATUS"
FAKE
chmod +x "$prefix/bin/brew"
export BREW_OUTPUT='' BREW_STATUS=0
plan="$(preview_brew <<<y)"
[[ -z $plan ]]
BREW_OUTPUT="Would \`brew cleanup\`:
old cache"
[[ $(preview_brew) == "$BREW_OUTPUT" ]]
BREW_STATUS=1
BREW_OUTPUT='Would uninstall formulae:
unused'
[[ $(preview_brew) == "$BREW_OUTPUT" ]]
BREW_OUTPUT='Would untap:
owner/tap'
[[ $(preview_brew) == "$BREW_OUTPUT" ]]
BREW_OUTPUT='Error: cannot load Brewfile'
if preview_brew 2>"$work/error"; then exit 1; fi
grep -q 'cannot load Brewfile' "$work/error"
BREW_STATUS=2
BREW_OUTPUT='Would uninstall casks:'
if preview_brew 2>"$work/error"; then exit 1; fi

assume_yes=0
if confirm_removals </dev/null 2>"$work/prompt"; then exit 1; fi
grep -Fq '[y/N]' "$work/prompt"
if confirm_removals <<<'' 2>/dev/null; then exit 1; fi
if confirm_removals <<<n 2>/dev/null; then exit 1; fi
confirm_removals <<<y 2>/dev/null
assume_yes=1
confirm_removals </dev/null 2>"$work/prompt"
[[ ! -s $work/prompt ]]

# Exercise the wrapper without allowing a switch or touching the real home.
mkdir -p "$work/state/home-manager/gcroots" "$work/home" "$work/new/home-files" \
  "$work/old/home-files" "$work/old/home-path/bin" "$work/system"
ln -s "$work/old" "$work/state/home-manager/gcroots/current-home"
ln -s /missing "$work/old/home-files/dropped file"
ln -s /missing "$work/old/home-path/bin/old-command"
cat >"$prefix/bin/nix" <<'FAKE'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
  *' eval '*--expr*) printf '%s\n' "$FIXTURE" ;;
  *' flake check '*) ;;
  *' store diff-closures '*) printf '%s' "$CLOSURE_CHANGES" ;;
  *' run '*home-manager*' build') ln -s "$FIXTURE/new" result ;;
  *' eval '*activationPackage.outPath) printf '%s\n' "$FIXTURE/new" ;;
  *' eval '*homebrew.prefix) printf '%s\n' "$FIXTURE" ;;
  *' eval '*homebrew.brewfile) printf 'brew "git"\n' ;;
  *) printf 'Unexpected nix command: %s\n' "$*" >&2; exit 9 ;;
esac
FAKE
cat >"$prefix/bin/uname" <<'FAKE'
#!/usr/bin/env bash
case "$1" in
  -s) printf '%s\n' "$FIXTURE_OS" ;;
  -m) echo x86_64 ;;
  *) exit 9 ;;
esac
FAKE
cat >"$prefix/bin/darwin-rebuild" <<'FAKE'
#!/usr/bin/env bash
set -eu
[[ $1 == build ]]
ln -s "$FIXTURE/system" result
FAKE
cat >"$prefix/bin/xcode-select" <<'FAKE'
#!/usr/bin/env bash
[[ $1 == -p ]]
FAKE
for command in sudo nvim; do
  printf '#!/usr/bin/env bash\necho "Unexpected %s invocation" >&2\nexit 9\n' "$command" >"$prefix/bin/$command"
done
chmod +x "$prefix/bin/"*
export FIXTURE="$work" FIXTURE_OS=Linux CLOSURE_CHANGES=''
export __ETC_PROFILE_NIX_SOURCED=1
# LIB_ONLY was set only for the source command above, never for the wrapper.
unset SETUP_SH_LIB_ONLY
export PATH="$prefix/bin:$PATH" HOME="$work/home" XDG_STATE_HOME="$work/state"
for flag in --dry-run --no-switch; do
  output="$("$repo_dir/rebuild.sh" "$flag" </dev/null)"
  grep -Fq 'Stop managing ~/dropped file' <<<"$output"
  grep -Fq 'Remove command: old-command' <<<"$output"
  [[ ${output##*$'\n'} == 'Dry run: 2 item(s) would be removed. Nothing was changed.' ]]
  [[ ! -e $HOME/.dotfiles && ! -L $HOME/.dotfiles ]]
  [[ -L $work/old/home-files/'dropped file' && -L $work/old/home-path/bin/old-command ]]
done
CLOSURE_CHANGES=$'old-package: 1.0 → ∅\nnew-package: ∅ → 2.0\nupdated: 1.0 → 2.0'
output="$("$repo_dir/rebuild.sh" --dry-run </dev/null)"
[[ ${output##*$'\n'} == 'Dry run: 3 item(s) would be removed. Nothing was changed.' ]]
CLOSURE_CHANGES=''
# An existing backup adds a warning, not another removal item.
touch "$work/new/home-files/conflict" "$HOME/conflict" "$HOME/conflict.hm-backup"
output="$("$repo_dir/rebuild.sh" --dry-run </dev/null)"
grep -Fq 'Backup already exists.' <<<"$output"
[[ ${output##*$'\n'} == 'Dry run: 3 item(s) would be removed. Nothing was changed.' ]]
[[ -f $HOME/conflict && -f $HOME/conflict.hm-backup ]]
rm "$work/new/home-files/conflict" "$work/old/home-files/dropped file" "$work/old/home-path/bin/old-command"
output="$("$repo_dir/rebuild.sh" --dry-run </dev/null)"
[[ ${output##*$'\n'} == 'Dry run: nothing would be removed. Nothing was changed.' ]]

# Homebrew section headings and the rerun hint are not removal items.
FIXTURE_OS=Darwin
BREW_STATUS=1
BREW_OUTPUT=$'Would uninstall formulae:\nunused\nother\nWould uninstall casks:\nold-app\nWould untap:\nowner/tap\nWould `brew cleanup`:\nWould remove: /cache/old file (1MB)\nRun `brew bundle cleanup --force` to make these changes.'
output="$("$repo_dir/rebuild.sh" --macos --dry-run </dev/null)"
grep -Fq "$BREW_OUTPUT" <<<"$output"
# A real Mac may also list its existing system paths; never modify those.
path_count="$(awk '
  /^Paths to remove or replace:/ { paths=1; next }
  /^Homebrew cleanup / { paths=0 }
  paths { n++ }
  END { print n+0 }
' <<<"$output")"
[[ ${output##*$'\n'} == "Dry run: $((5 + path_count)) item(s) would be removed. Nothing was changed." ]]
[[ ! -e $HOME/.dotfiles && ! -L $HOME/.dotfiles ]]
echo 'removal-preview: ok'
