#!/usr/bin/env bash
set -euo pipefail

if [ "$(uname -s)" != Linux ] ||
   ! grep -qs '^Y$' /sys/module/apparmor/parameters/enabled ||
   ! grep -qs '^1$' /proc/sys/kernel/apparmor_restrict_unprivileged_userns; then
  echo "Codex Bubblewrap AppArmor profile: not needed."
  exit 0
fi

if [ "$(id -u)" != 0 ]; then
  echo "Run from the repo root: sudo ./linux/apparmor-codex.sh" >&2
  exit 1
fi

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
profile="$repo_dir/apparmor.d/codex-bwrap"
target="${APPARMOR_DIR:-/etc/apparmor.d}/codex-bwrap"
if cmp -s "$profile" "$target"; then
  echo "$target is up to date."
  exit 0
fi

echo "Installing $profile as $target for all callers of /usr/bin/bwrap."
install -o root -g root -m 0644 "$profile" "$target"
apparmor_parser -r "$target"

if [ -z "${SUDO_USER:-}" ] || [ "$SUDO_USER" = root ]; then
  echo "Codex sandbox test skipped: no invoking non-root user."
  exit 0
fi

# Use the user's login PATH rather than sudo's restricted PATH.
sudo -H -u "$SUDO_USER" bash -l -s <<'EOF'
if ! command -v codex >/dev/null; then
  echo "Codex sandbox test skipped: codex is not on your PATH."
  exit 0
fi
if codex sandbox -c 'sandbox_mode="workspace-write"' -- /usr/bin/true; then
  echo "Codex sandbox test passed."
else
  echo "Codex sandbox test failed." >&2
  exit 1
fi
EOF
