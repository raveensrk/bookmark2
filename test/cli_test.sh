#!/usr/bin/env bash
# cli_test.sh BINARY: acts out add, list, show, edit and rm on invented data
# in a temp folder, and checks writes against recins byte for byte.
# Run by `zig build test`. Needs recutils (recins, recfix).
set -uo pipefail
case "${1:-}" in -h|--help|help|"") sed -n '2,3s/^# //p' "$0"; exit 0 ;; esac
B=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
here=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$HOME/tmp"; tmp=$(mktemp -d "$HOME/tmp/bookmark2-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cd "$tmp" || exit 1
export BOOKMARK2_DATA=$tmp/t.rec XDG_CONFIG_HOME=$tmp/cfg XDG_DATA_HOME=$tmp/data
fails=0
ok() { if eval "$2" >/dev/null 2>&1; then echo "pass  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi; }

cp "$here/examples/data.rec" t.rec
ok "bare call exits 1" '! "$B"'
ok "unknown command exits 1" '! "$B" bogus'
ok "help exits 0" '"$B" help && "$B" -h && "$B" add -h'
"$B" add https://demo.example/a "Demo A" -t " Tools / Demo/ " -t Tools/Demo >/dev/null
ok "add cleans and dedupes tags" '[ "$("$B" show demo.example/a | grep -c "^Tag: Tools/Demo$")" = 1 ]'
ok "add writes Created" '"$B" show demo.example/a | grep -Eq "^Created: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$"'
cp "$here/examples/data.rec" r.rec
recins -t Link -f Url -v https://demo.example/a -f Title -v "Demo A" -f Tag -v Tools/Demo \
  -f Created -v "$(sed -n 's/^Created: //p' t.rec)" r.rec
ok "add bytes match recins" 'cmp r.rec t.rec'
ok "duplicate refused" '! "$B" add http://www.demo.example/a/#top'
ok "list puts the newest first" '"$B" list | head -1 | grep -q demo.example/a'
ok "list -t filters below a tag" '[ "$("$B" list -t Tools | wc -l)" -eq 1 ]'
ok "json parses" '"$B" list -j | python3 -m json.tool'
"$B" edit demo.example/a --remove-tag Tools/Demo --add-tag Read --created 2020-01-02T03:04 >/dev/null
ok "edit moves tags and date" '"$B" show demo.example/a | grep -q "^Tag: Read$" && "$B" show demo.example/a | grep -q "^Created: 2020-01-02T03:04$"'
ok "dated sorts before undated" '"$B" list | head -1 | grep -q demo.example/a'
ok "bad --created refused" '! "$B" edit demo.example/a --created yesterday'
cp t.rec before.rec
ok "dry run writes nothing" '"$B" rm demo.example/a -n && cmp t.rec before.rec'
ok "rm asks; no keeps it" '! echo n | "$B" rm demo.example/a && cmp t.rec before.rec'
ok "rm -y deletes" '"$B" rm demo.example/a -y && ! "$B" show demo.example/a'
ok "file passes recfix" 'recfix t.rec'
ok "first add creates file and folders" '"$B" -d new/sub/x.rec add https://demo.example/b B && recfix new/sub/x.rec'
ok "missing URL exits 1" '! "$B" edit'
echo "$fails failed"
[ "$fails" = 0 ]
