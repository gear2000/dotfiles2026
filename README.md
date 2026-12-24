# dotfiles2026

Portable dotfiles managed with Nix.

- macOS: nix-darwin + Home Manager + nix-homebrew
- Linux: standalone Home Manager for user-level packages and config
- Shared config: repo-backed `.dotfiles/config` tree

## For an agent: update a machine safely

1. Enter the repo with `cd ~/.dotfiles`, or use the clone path. Run `git status`.
   The working tree must be clean. If it is not, stop and ask the human.
   Then run `git pull --ff-only origin main`.
2. Never skip the dry run. On Linux, run `./rebuild.sh --dry-run`.
   On macOS, run `./rebuild.sh --macos --dry-run`.
3. Read the output. If the last line says
   `Dry run: nothing would be removed. Nothing was changed.`, continue.
   If anything would be removed or moved aside, show the human the full list
   and ask for approval. Do not decide alone.
4. Apply with `./rebuild.sh` on Linux or `./rebuild.sh --macos` on macOS.
   Do not pass `--yes`. This keeps the `Proceed with these removals? [y/N]`
   prompt when there are removals or paths to replace. Answer only what the
   human approved. The prompt reads stdin. If a non-interactive run gets EOF,
   it cancels before switching. Do not bypass the prompt to retry.
   Never use `--yes` or run `darwin-rebuild switch`, `home-manager switch`,
   or `brew bundle cleanup --force` directly. They bypass the checks.
5. On Ubuntu only, optionally run `sudo ./linux/apparmor-codex.sh`.
   Ask the human first. It needs sudo. See [Codex sandbox on Ubuntu](#codex-sandbox-on-ubuntu).
6. Optionally run `./optional/install-t3code.sh` to install or update
   [T3 Code](https://t3.codes). Ask the human first. It runs the official
   installer (`curl -fsSL https://t3.codes/install.sh | sh`) on macOS or Linux.
7. Report what changed.

## Fresh macOS machine

```sh
git clone git@github.com:gear2000/dotfiles2026.git ~/dotfiles2026
cd ~/dotfiles2026
./setup.sh --macos --install-nix
```

If Nix is already installed:

```sh
./setup.sh --macos
```

## Fresh Linux machine

```sh
git clone git@github.com:gear2000/dotfiles2026.git ~/dotfiles2026
cd ~/dotfiles2026
./setup.sh --linux --install-nix
```

If Nix is already installed:

```sh
./setup.sh --linux
```

The setup script detects:

- current OS
- current username
- current home directory
- CPU architecture / Nix host platform
- whether Nix and `darwin-rebuild` are available

It then:

- creates `~/.dotfiles -> <repo>`
- builds the flake with `DOTFILES_USER`, `DOTFILES_HOME`, and `DOTFILES_HOST_PLATFORM`
- applies nix-darwin/Home Manager on macOS
- applies standalone Home Manager on Linux
- syncs Neovim plugins with Lazy

### Codex sandbox on Ubuntu

If Codex reports `bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted`,
check the kernel log for a `net_admin` denial under `unprivileged_userns`:

```sh
journalctl -k -g 'comm="bwrap"' -n 10
```

Use this profile only if Codex runs `/usr/bin/bwrap` and no installed profile
already covers it. It lets **every caller of `/usr/bin/bwrap`** create user
namespaces without Ubuntu stripping the capabilities needed to set up loopback.
The system-wide restriction stays on.

Home Manager cannot write to `/etc/apparmor.d`. To install or update the
profile, run this command from the repo root:

```sh
sudo ./linux/apparmor-codex.sh
```

The script does nothing if the restriction is off or the profile is up to date.
It also does nothing if another profile already attaches to `/usr/bin/bwrap`,
such as Ubuntu's `bwrap-userns-restrict`. Two profiles for the same path
conflict: the kernel logs `conflicting profile attachments`, runs bwrap
unconfined, and Codex fails with the loopback error. If the script installed
`codex-bwrap` next to such a profile before, running it again removes it.
After installing and loading the profile, it tests the sandbox as your user.
If it skips the test because `codex` is not on your login PATH, run this in
your usual shell. It should exit 0:

```sh
codex sandbox -c 'sandbox_mode="workspace-write"' -- /usr/bin/true
```

## Update an existing machine

Agents must follow [For an agent: update a machine safely](#for-an-agent-update-a-machine-safely).

```sh
cd ~/.dotfiles
git pull --ff-only
./rebuild.sh
```

Run `./rebuild.sh --dry-run` to build and preview only. On macOS, use
`./rebuild.sh --macos --dry-run`. `--no-switch` remains an alias. A dry run
leaves the active generation and `~/.dotfiles` alone and ends with a count of
removal items in the preview, including Homebrew items. It does not switch or
clean up. A normal rebuild shows Nix closure changes, paths Home Manager will
stop managing, backup conflicts and, on a Mac, Homebrew's cleanup list.
If there are removals or files to move aside,
press `y` to proceed. Enter, `n` or EOF cancels before switching. With none,
the switch proceeds without a removal prompt. `--yes` approves removals for
unattended runs. It does not bypass `sudo` or a failed preview.

Homebrew activation installs listed packages without automatic cleanup.
After a successful Mac switch, the script checks the approved cleanup list
again. If it changed, cleanup stops. Rerun the preview before deciding.
Cleanup can also remove taps, old versions and caches, and reset tap trust.
Add packages you want to keep to `configuration.nix` before approving.

The preview compares generations, not every action in an activation script.
It does not list every preference write, service restart or system migration.
A package leaving the Nix closure does not delete its old store path.
Use the wrapper: direct switch commands bypass its checks.

## Validate without changing system state

```sh
./check.sh
```

## Herdr

Home Manager installs `herdr` pinned to `preview-2026-12-05-47171967debc`.
Use it as the cockpit. The kit's UpAgent Hub uses the same binary.

After an update that changes the Herdr version, restart the Herdr server once.
Restarting closes all its panes, so wait until no agent is running. Home Manager
never restarts the server for you.

## ClaudeX (Claude Code through Codex OAuth)

Home Manager installs [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI)
and three wrappers. It also starts a per-user proxy on `127.0.0.1:8317`.
Remote management and the management control panel are disabled. The committed
configuration contains no upstream credentials. Its fixed client marker is not
a secret; the loopback bind is the access boundary. OAuth state is created only
in `~/.cli-proxy-api/`.

After rebuilding, authorize CLIProxyAPI with Codex:

```sh
claudex-login             # device code; works locally and over SSH
claudex-login --browser   # optional local-browser callback flow
```

The default prints a short-lived code to enter at OpenAI's device-login page,
so the shell and browser do not need to be on the same machine. Never copy the
resulting files, terminal output, tokens, or account details into this
repository. Check the service and required model afterward:

```sh
claudex-doctor                 # checks gpt-5.6-sol
claudex-doctor another-model   # checks an explicit model
```

Use ClaudeX with its default model or an optional first model argument. All
remaining arguments are passed to Claude Code unchanged; put `--` first when a
positional prompt should use the default model:

```sh
claudex --dangerously-skip-permissions
claudex gpt-5.6-sol --effort max -p "Summarize this repository"
claudex -- "Start with README.md"
```

`claudex` refuses to launch if `claude` is missing, the proxy is stopped, or
the selected model is absent from `/v1/models`. It sets the loopback gateway,
main model, subagent model, proxy effort support, tool concurrency of three, and
upfront tool loading only for the child process. It adds `--effort high` when no
effort flag was supplied, then uses `exec`. A native flag such as `--effort max`
is forwarded once and remains effective. The raw `claude` command and shell
environment are unchanged and continue to use Anthropic normally.

To stop the proxy temporarily:

```sh
systemctl --user stop cli-proxy-api                    # Linux
launchctl bootout "gui/$UID/org.nix-community.home.cli-proxy-api" # macOS
```

A later Home Manager activation starts it again. To disable ClaudeX
persistently, remove `./modules/claudex.nix` from `home.nix`'s `imports`, rebuild,
and remove local state separately if desired. Never add that state to Git.

## Tailscale on Linux

After a Home Manager switch, use the separate commands in `~/.local/bin`:

```sh
tailscale-control on       # join Tailscale without an exit node
tailscale-control off      # leave Tailscale and disable tailscaled at boot
tailscale-control status
exit-node on              # select the existing Mullvad Singapore default
exit-node on HOSTNAME     # select a different exit node
exit-node off             # keep Tailscale on, use the normal internet route
exit-node status
```

`exit-node` without arguments only reports status; it never turns on an exit node.
`tailscale-control on` also clears any saved exit-node choice. These commands
change this Linux host's Tailscale connection, not the Tailscale sidecars in k3s.
Run `tailscale-control off` only from a local session if you rely on Tailscale
for remote access. Home Manager installs the commands but does not change any
networking state when it switches.

Surfshark is not managed by these commands. On the Linux host its snap services were
stopped and disabled; the existing VPN scripts remain in `~/bin`.

## Machine-local overrides

Home Manager owns `~/.zshrc`, `~/.zshenv`, `~/.bash_aliases` (Linux), and all of
`~/.config/nvim`. On every switch it replaces those with store symlinks and keeps
a pre-existing file as `<file>.hm-backup`, which nothing sources afterwards.
Keep per-machine aliases, functions, and settings in these files instead. They are
never declared in `home.nix`, so a switch never touches them:

| File | Loaded by |
|------|-----------|
| `~/.zshrc.local` | last line of the managed `.zshrc`, after repo aliases, so local definitions win |
| `~/.bash_aliases.local` | last line of the managed `.bash_aliases` (Linux) |
| `~/.config/nvim-local/lua/local.lua` | end of `init.lua`, after plugins load; options and keymaps only, no new plugins |

After each switch, `setup.sh` prints any newly created `.hm-backup` file with a
restore hint. If a conflicting path already has a backup, move that backup
somewhere safe before switching. `tests/local-overrides.sh` fails the
build if the source lines disappear or a managed entry claims one of these paths.

To recover something a past switch hid, look in the backup and move it over:

```sh
grep -n awsuse ~/.zshrc.hm-backup ~/.zshenv.hm-backup 2>/dev/null
# then paste the function into ~/.zshrc.local and open a new shell
```

## Repo layout

```text
.
├── flake.nix
├── configuration.nix
├── home.nix
├── modules/
│   ├── claudex.nix
│   ├── herdr.nix
│   └── scripts/
├── tests/
│   ├── backup-report.sh
│   ├── claudex.sh
│   ├── local-overrides.sh
│   ├── nvim-local.sh
│   └── removal-preview.sh
├── setup.sh
├── rebuild.sh
├── check.sh
└── .dotfiles/
    └── config/
        ├── cmux/
        ├── git/
        ├── karabiner/
        ├── nvim/
        ├── opencode/
        ├── sunshine/
        └── wezterm/
```

## Important safety rule

Do not copy all of `~/.config` into this repo. Only copy portable config files. Avoid logs, state, sessions, tokens, host credentials, and generated caches.

The repo includes `.dotfiles/.gitignore` rules for common risky files, but review changes before committing.

## Nix portability details

The flake defaults to `gary` and `aarch64-darwin` so plain local evaluation remains useful. The setup/rebuild scripts pass machine-specific values through:

```sh
DOTFILES_USER="$USER"
DOTFILES_HOME="$HOME"
DOTFILES_HOST_PLATFORM="aarch64-darwin" # x86_64-darwin, x86_64-linux, or aarch64-linux
```

and invoke Nix with `--impure` so the same committed flake can be used across Macs.

## Linux scope

Linux support is intentionally user-level:

- installs Home Manager packages such as `neovim`, `wezterm`, `ripgrep`, `fd`, `fzf`, `jq`, and `lazygit`
- on Ubuntu/Debian, manages shared Bash aliases through the `~/.bash_aliases` file sourced by the default `~/.bashrc`
- manages Zsh config, Starship, autosuggestions, and syntax highlighting
- manages shared `~/.config` files
- does not configure system-level services, NixOS modules, display managers, drivers, sudo, or distro package managers

That keeps `./setup.sh --linux` safe to run on ordinary Linux distributions with Nix installed.
