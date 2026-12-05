#!/usr/bin/env bash
# Installs the sharepoint-artifact skill for Claude Code running in WSL (the Windows OneDrive app does the syncing).
#   curl -fsSL https://raw.githubusercontent.com/dotrunghieu96/artifact_via_sharepoint_skill/master/install.sh | bash
# SPA_SRC=<dir> installs from a local checkout's sharepoint-artifact folder instead of GitHub.
set -euo pipefail

if ! command -v powershell.exe >/dev/null || ! command -v wslpath >/dev/null; then
  echo "This installer is for WSL with Windows interop. Plain Linux is not supported yet." >&2
  exit 1
fi

raw=https://raw.githubusercontent.com/dotrunghieu96/artifact_via_sharepoint_skill/master/sharepoint-artifact
dir="$HOME/.claude/skills/sharepoint-artifact"
mkdir -p "$dir"
for f in SKILL.md resolve-url.ps1 resolve-url.sh; do
  if [[ -n "${SPA_SRC:-}" ]]; then cp "$SPA_SRC/$f" "$dir/$f"; else curl -fsSL "$raw/$f" -o "$dir/$f"; fi
done
sed -i 's/\r$//' "$dir/resolve-url.sh"
chmod +x "$dir/resolve-url.sh"

root=$("$dir/resolve-url.sh" --root) || { echo "Installed to $dir, but no OneDrive for Business account was found in Windows." >&2; exit 1; }
mkdir -p "$root"
echo "Installed to $dir. Pages will go to $root. Restart Claude Code."
