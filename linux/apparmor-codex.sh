#!/usr/bin/env bash
set -euo pipefail

if [ "$(uname -s)" != Linux ] ||
   ! grep -qs '^Y$' /sys/module/apparmor/parameters/enabled ||
   ! grep -qs '^1$' /proc/sys/kernel/apparmor_restrict_unprivileged_userns; then
  echo "Codex Bubblewrap AppArmor profile: not needed."
  exit 0
fi

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
profile="$repo_dir/apparmor.d/codex-bwrap"
apparmor_dir="${APPARMOR_DIR:-/etc/apparmor.d}"
target="$apparmor_dir/codex-bwrap"

# Two profiles that attach to /usr/bin/bwrap conflict: AppArmor then runs
# bwrap unconfined and the userns restriction strips net_admin. Newer Ubuntu
# ships its own bwrap profile (bwrap-userns-restrict), so ours must not load.
existing="$(grep -lE '^[[:space:]]*profile[[:space:]]+[^[:space:]]+[[:space:]]+/usr/bin/bwrap([[:space:]]|$)' \
  "$apparmor_dir"/* 2>/dev/null | grep -vx "$target" || true)"
if [ -n "$existing" ]; then
  echo "Codex Bubblewrap AppArmor profile: not needed. /usr/bin/bwrap is covered by:"
  echo "$existing"
  if [ -e "$target" ]; then
    if [ "$(id -u)" != 0 ]; then
      echo "$target conflicts with it. Remove it: sudo ./linux/apparmor-codex.sh" >&2
      exit 1
    fi
    apparmor_parser -R "$target" 2>/dev/null || true
    rm -f "$target"
    echo "Removed conflicting $target."
  fi
  exit 0
fi

if [ "$(id -u)" != 0 ]; then
  echo "Run from the repo root: sudo ./linux/apparmor-codex.sh" >&2
  exit 1
fi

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
