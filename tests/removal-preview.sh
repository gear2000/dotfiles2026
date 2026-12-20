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
echo 'removal-preview: ok'
