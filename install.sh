#!/usr/bin/env bash
# install.sh: build bookmark2 and install the binary in ~/.local/bin, or in
# --dest DIR. No tests. Prints `installed: PATH`.
#
#   ./install.sh [--apply] [--dest DIR]
# Without --apply it is a dry run: it prints what it would install and
# writes nothing. Needs Zig 0.17 and GNU recutils (librec).
#   ./install.sh -h | --help | help
apply=0 dest="$HOME/.local/bin"
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help|help) sed -n '2,/^[^#]/{/^[^#]/d;s/^# \{0,1\}//;p;}' "$0"; exit 0 ;;
    --apply) apply=1 ;;
    --dest) dest="${2:?--dest needs a DIR}"; shift ;;
    *) echo "install.sh: unknown argument $1, see './install.sh --help'" >&2; exit 1 ;;
  esac
  shift
done
set -euo pipefail
if [ "$apply" = 0 ]; then
  echo "dry run: would build bookmark2 and install it as $dest/bookmark2"
  echo "nothing written; run ./install.sh --apply to install"
  exit 0
fi
cd "$(dirname "${BASH_SOURCE[0]}")"
zig build -Doptimize=ReleaseSafe
mkdir -p "$dest"
cp zig-out/bin/bookmark2 "$dest/bookmark2.new"
mv "$dest/bookmark2.new" "$dest/bookmark2"
echo "installed: $dest/bookmark2"
