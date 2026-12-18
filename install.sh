#!/usr/bin/env bash
# install.sh: build bookmark2 and install the binary in ~/.local/bin, or in
# --dest DIR, and the manpage in DIR/../share/man/man1. No tests. Prints one
# `installed: PATH` line per file. With --launchd (macOS) it also writes a
# launchd agent that runs `bookmark2 serve` at login, in
# ~/Library/LaunchAgents/bookmark2.serve.plist; it does not load it.
#
#   ./install.sh [--apply] [--dest DIR] [--launchd]
# Without --apply it is a dry run: it prints what it would install and
# writes nothing. Needs Zig 0.17 and GNU recutils (librec).
#   ./install.sh -h | --help | help
apply=0 launchd=0 dest="$HOME/.local/bin"
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help|help) sed -n '2,/^[^#]/{/^[^#]/d;s/^# \{0,1\}//;p;}' "$0"; exit 0 ;;
    --apply) apply=1 ;;
    --launchd) launchd=1 ;;
    --dest) dest="${2:?--dest needs a DIR}"; shift ;;
    *) echo "install.sh: unknown argument $1, see './install.sh --help'" >&2; exit 1 ;;
  esac
  shift
done
set -euo pipefail
if [ "$apply" = 0 ]; then
  echo "dry run: would build bookmark2 and install it as $dest/bookmark2"
  echo "dry run: would install the manpage as $(dirname "$dest")/share/man/man1/bookmark2.1"
  agent="$HOME/Library/LaunchAgents/bookmark2.serve.plist"
  [ "$launchd" = 1 ] && echo "dry run: would write the launchd agent $agent"
  echo "nothing written; run ./install.sh --apply to install"
  exit 0
fi
cd "$(dirname "${BASH_SOURCE[0]}")"
zig build -Doptimize=ReleaseSafe
mkdir -p "$dest"
cp zig-out/bin/bookmark2 "$dest/bookmark2.new"
mv "$dest/bookmark2.new" "$dest/bookmark2"
echo "installed: $dest/bookmark2"
man1="$(dirname "$dest")/share/man/man1"
mkdir -p "$man1"
cp bookmark2.1 "$man1/bookmark2.1"
echo "installed: $man1/bookmark2.1"
if [ "$launchd" = 1 ]; then
  agent="$HOME/Library/LaunchAgents/bookmark2.serve.plist"
  mkdir -p "$(dirname "$agent")"
  sed "s|BINARY|$dest/bookmark2|" launchd/bookmark2.serve.plist > "$agent"
  echo "installed: $agent"
  echo "start it with: launchctl bootstrap gui/$(id -u) $agent"
fi
