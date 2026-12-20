#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
mkdir -p "$tmp_dir/bin"
export CALLS="$tmp_dir/calls" STATUS_JSON="$tmp_dir/status.json"
export PATH="$tmp_dir/bin:$PATH"

printf '{"ExitNodeStatus":null,"Peer":{}}\n' > "$STATUS_JSON"
printf '#!/usr/bin/env bash\nexec "$@"\n' > "$tmp_dir/bin/sudo"
cat > "$tmp_dir/bin/tailscale" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == status && "${2:-}" == --json ]]; then
  cat "$STATUS_JSON"
else
  printf 'tailscale %s\n' "$*" >> "$CALLS"
fi
EOF
cat > "$tmp_dir/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >> "$CALLS"
EOF
chmod +x "$tmp_dir/bin/"*

: > "$CALLS"
bash "$repo_dir/modules/scripts/tailscale-control" on
printf 'systemctl enable --now tailscaled.service\ntailscale up --exit-node=\n' > "$tmp_dir/expected"
diff -u "$tmp_dir/expected" "$CALLS"

: > "$CALLS"
bash "$repo_dir/modules/scripts/tailscale-control" off
printf 'tailscale down\nsystemctl disable --now tailscaled.service\n' > "$tmp_dir/expected"
diff -u "$tmp_dir/expected" "$CALLS"

: > "$CALLS"
bash "$repo_dir/modules/scripts/exit-node" on
printf 'tailscale set --exit-node=sg-sin-wg-001.mullvad.ts.net --exit-node-allow-lan-access=true\n' > "$tmp_dir/expected"
diff -u "$tmp_dir/expected" "$CALLS"

: > "$CALLS"
bash "$repo_dir/modules/scripts/exit-node" off
printf 'tailscale set --exit-node=\n' > "$tmp_dir/expected"
diff -u "$tmp_dir/expected" "$CALLS"

: > "$CALLS"
[[ "$(bash "$repo_dir/modules/scripts/exit-node")" == 'Exit node: OFF' ]]
[[ ! -s "$CALLS" ]]

echo 'Tailscale controls: PASS'
