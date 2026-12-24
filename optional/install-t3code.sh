#!/usr/bin/env bash
# Optional: install or update T3 Code (https://t3.codes) with its official
# installer. Works on macOS and Linux. setup.sh and rebuild.sh never run this.
set -euo pipefail

case "$(uname -s)" in
Darwin | Linux) ;;
*) echo "T3 Code installer: unsupported OS $(uname -s)" >&2; exit 1 ;;
esac

if command -v t3 >/dev/null 2>&1; then
	echo "T3 Code already installed at $(command -v t3); running the installer to update it."
fi

curl -fsSL https://t3.codes/install.sh | sh

if ! command -v t3 >/dev/null 2>&1; then
	echo "T3 Code installed, but t3 is not on PATH yet. Open a new shell and run: t3 --version" >&2
fi
