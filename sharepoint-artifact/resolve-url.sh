#!/usr/bin/env bash
# WSL front end for resolve-url.ps1: Claude Code runs in WSL, the Windows OneDrive app does the syncing.
#   resolve-url.sh <path>            print the SharePoint URL once OneDrive has uploaded the file
#   resolve-url.sh <path> --no-wait  print it straight away
#   resolve-url.sh --root            print the default folder for pages, as a WSL path
#   resolve-url.sh --list            synced libraries: WSL path<TAB>web address
# Paths may be WSL paths (/mnt/c/...) or Windows paths. Stdout is only the result; messages go to stderr.
set -euo pipefail

ps=$(command -v powershell.exe || true)
if [[ -z "$ps" ]] || ! command -v wslpath >/dev/null; then
  echo "This needs WSL with Windows interop (powershell.exe and wslpath). Plain Linux is not supported yet." >&2
  exit 3
fi

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script=$(wslpath -w "$here/resolve-url.ps1")
run() { "$ps" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$script" -Utf8 "$@" </dev/null | tr -d '\r'; }

case "${1:-}" in
  --root) win=$(run -Root); wslpath -u "$win" ;;
  --list) run -List | while IFS=$'\t' read -r mount url; do printf '%s\t%s\n' "$(wslpath -u "$mount")" "$url"; done ;;
  ""|-h|--help) sed -n '2,7p' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
  *)
    path=$1; shift
    args=()
    for a in "$@"; do case "$a" in --no-wait) args+=(-NoWait) ;; *) echo "Unknown option: $a" >&2; exit 2 ;; esac; done
    # Make relative paths absolute, then hand Windows a Windows path. A path outside the Windows drives
    # (e.g. ~/page.html in the WSL filesystem) can't be in OneDrive.
    [[ "$path" == /* || "$path" =~ ^[A-Za-z]: ]] || path="$PWD/$path"
    if [[ "$path" == /* && "$path" != /mnt/[a-z]/* ]]; then
      echo "Not on a Windows drive: $path. Pages must live under /mnt/c/... in a OneDrive-synced folder (see --root)." >&2
      exit 1
    fi
    [[ "$path" == /* ]] && path=$(wslpath -w "$path")
    run "$path" "${args[@]}"
    ;;
esac
