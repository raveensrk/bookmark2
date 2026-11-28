#!/usr/bin/env bash
# install.sh: build Bookmark2.app and install it in ~/Applications/My_Apps/Tools,
# or in --dest DIR. No tests. macOS only. Prints `installed: PATH`.
#
#   ./install.sh [--dest DIR]
#   ./install.sh -h | --help | help
#
# The bookmark2 command on the PATH and the config are separate:
# script/install (it runs this checkout, so run it from the checkout you keep).
set -euo pipefail
case "${1:-}" in -h|--help|help) sed -n '2,/^[^#]/{/^[^#]/d;s/^# \{0,1\}//;p;}' "$0"; exit 0 ;; esac
[ "$(uname -s)" = Darwin ] || { echo "error: Bookmark2.app is macOS only" >&2; exit 1; }
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/script/build_app" "$@"
