#!/usr/bin/env bash
# install.sh: build Bookmark2.app and install it in ~/Applications/My_Apps/Tools,
# or in --dest DIR. No tests. macOS only. Prints `installed: PATH`.
#
#   ./install.sh [--apply] [--dest DIR]
# Without --apply it is a dry run: it prints what it would install and
# writes nothing.
#   ./install.sh -h | --help | help
#
# The bookmark2 command on the PATH and the config are separate:
# script/install (it runs this checkout, so run it from the checkout you keep).
apply=0 args=()
for a in "$@"; do if [ "$a" = --apply ]; then apply=1; else args+=("$a"); fi; done
set -- ${args[@]+"${args[@]}"}
set -euo pipefail
case "${1:-}" in -h|--help|help) sed -n '2,/^[^#]/{/^[^#]/d;s/^# \{0,1\}//;p;}' "$0"; exit 0 ;; esac
if [ "$apply" = 0 ]; then
  echo "dry run: would build Bookmark2.app and install it in ${2:-$HOME/Applications/My_Apps/Tools}"
  echo "nothing written; run ./install.sh --apply to install"
  exit 0
fi
[ "$(uname -s)" = Darwin ] || { echo "error: Bookmark2.app is macOS only" >&2; exit 1; }
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/script/build_app" "$@"
