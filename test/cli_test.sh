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
  -f Created -v "$(tail -1 t.rec | sed 's/^Created: //')" r.rec
ok "add bytes match recins" 'cmp r.rec t.rec'
ok "duplicate refused" '! "$B" add http://www.demo.example/a/#top'
ok "list puts the newest first" '"$B" list | head -1 | grep -q demo.example/a'
ok "list -t filters below a tag" '[ "$("$B" list -t Tools | wc -l)" -eq 1 ]'
ok "json parses" '"$B" list -j | python3 -m json.tool'
"$B" edit demo.example/a --remove-tag Tools/Demo --add-tag Read --created 2020-01-02T03:04 >/dev/null
ok "edit moves tags and date" '"$B" show demo.example/a | grep -q "^Tag: Read$" && "$B" show demo.example/a | grep -q "^Created: 2020-01-02T03:04$"'
ok "dated sorts before undated" '"$B" list | grep -n . | grep demo.example/a | cut -d: -f1 | { read -r n; [ "$n" -lt "$("$B" list | grep -n neovim.io | cut -d: -f1)" ]; }'
ok "bad --created refused" '! "$B" edit demo.example/a --created yesterday'
cp t.rec before.rec
ok "dry run writes nothing" '"$B" rm demo.example/a -n && cmp t.rec before.rec'
ok "rm asks; no keeps it" '! echo n | "$B" rm demo.example/a && cmp t.rec before.rec'
ok "rm -y deletes" '"$B" rm demo.example/a -y && ! "$B" show demo.example/a'
ok "file passes recfix" 'recfix t.rec'
ok "first add creates file and folders" '"$B" -d new/sub/x.rec add https://demo.example/b B && recfix new/sub/x.rec'
ok "missing URL exits 1" '! "$B" edit'
ok "unused option refused" '! "$B" list --title x 2>err && grep -qx "bookmark2: --title does not apply to list" err'
ok "rm refuses -t" '! "$B" rm demo.example/b -t x'
ok "global options pass" '"$B" list -d t.rec -j >/dev/null'
printf '<html><head><title>One &#8211; Two &#x2014; Three &amp; Four</title></head>' > page.html
"$B" add "file://$tmp/page.html" >/dev/null
ok "numeric entities decode" '"$B" show "file://$tmp/page.html" | grep -qx "Title: One – Two — Three & Four"'
"$B" add https://demo.example/c C --note "" >/dev/null
recins -t Link -f Url -v https://demo.example/n -f Tag -v X -f Created -v 2026-03-04T05:06 t.rec
"$B" edit demo.example/n --note "new note" --title "New title" >/dev/null
ok "new Title after Url, new Note before Created" '[ "$("$B" show demo.example/n | cut -d: -f1 | tr "\n" " ")" = "Url Title Tag Note Created " ]'
recins -t Link -f Url -v https://demo.example/m -f Tag -v X t.rec
"$B" edit demo.example/m --note last >/dev/null
ok "new Note last without Created" '"$B" show demo.example/m | tail -1 | grep -qx "Note: last"'
# changed on disk: rm waits on a FIFO, the file changes, then it gets "y"
mkfifo ans
"$B" rm demo.example/n <ans >/dev/null 2>&1 & pid=$!
exec 3>ans
sleep 0.5
printf '\nUrl: https://demo.example/late\n' >> t.rec
cp t.rec changed.rec
echo y >&3; exec 3>&-
wait "$pid"; rc=$?
ok "changed on disk refused" '[ "$rc" = 1 ] && cmp t.rec changed.rec && grep -q demo.example/late t.rec && grep -q demo.example/n t.rec'
printf '<title>Fetched &amp; Fine</title>' > ft.html
"$B" add "file://$tmp/ft.html" "Old" >/dev/null
ok "edit --fetch-title sets the page title" '"$B" edit "file://$tmp/ft.html" --fetch-title && "$B" show "file://$tmp/ft.html" | grep -q "^Title: Fetched & Fine$"'
printf 'no title here' > nt.html
"$B" add "file://$tmp/nt.html" "Keep" >/dev/null
ok "edit --fetch-title refuses a page with no title" '! "$B" edit "file://$tmp/nt.html" --fetch-title && "$B" show "file://$tmp/nt.html" | grep -q "^Title: Keep$"'
bash "$here/test/serve_test.sh" "$B" || fails=$((fails + 1))
echo "$fails failed"
[ "$fails" = 0 ]
