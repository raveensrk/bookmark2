#!/usr/bin/env bash
# serve_test.sh BINARY: starts `bookmark2 serve` on a temp copy of
# examples/data.rec and a free port, and drives its JSON API with curl.
# Run by cli_test.sh. Needs curl, python3 and recutils (recins, recfix).
set -uo pipefail
case "${1:-}" in -h|--help|help|"") sed -n '2,4s/^# //p' "$0"; exit 0 ;; esac
B=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
here=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$HOME/tmp"; tmp=$(mktemp -d "$HOME/tmp/bookmark2-serve.XXXXXX")
cd "$tmp" || exit 1
cp "$here/examples/data.rec" s.rec
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
"$B" serve -d s.rec -p "$port" >log 2>&1 & pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$tmp"' EXIT
u=http://127.0.0.1:$port
for _ in $(seq 50); do curl -s -o /dev/null "$u/" && break; sleep 0.1; done
fails=0
ok() { if eval "$2" >/dev/null 2>&1; then echo "pass  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
# api METHOD JSON: prints the body, then the status on the last line
api() { curl -s -w '\n%{http_code}' -X "$1" -H "Origin: $u" -H 'content-type: application/json' --data-binary "$2" "$u/api/links"; }
ver() { curl -s "$u/api/links" | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])'; }

ok "serve: startup line names bookmark2.localhost" 'grep -q "http://bookmark2.localhost:$port/" log'
ok "serve: page is served" 'curl -sf "$u/" | grep -q "<title>bookmark2</title>"'
ok "serve: list has every link" '[ "$(curl -s "$u/api/links" | python3 -c "import json,sys; print(len(json.load(sys.stdin)[\"links\"]))")" = "$("$B" list -d s.rec | wc -l | tr -d " ")" ]'
ok "serve: Host bookmark2.localhost passes" '[ "$(code -H "Host: bookmark2.localhost:$port" "$u/api/links")" = 200 ]'
ok "serve: Host localhost passes" '[ "$(code -H "Host: localhost:$port" "$u/api/links")" = 200 ]'
ok "serve: Host evil.localhost is 403" '[ "$(code -H "Host: evil.localhost:$port" "$u/api/links")" = 403 ]'
ok "serve: bad Host is 403" '[ "$(code -H "Host: evil.example:$port" "$u/api/links")" = 403 ]'
ok "serve: foreign Origin is 403" '[ "$(code -X DELETE -H "Origin: http://evil.example" --data "{}" "$u/api/links")" = 403 ]'
ok "serve: Origin of another allowed host is 403" '[ "$(code -X DELETE -H "Host: bookmark2.localhost:$port" -H "Origin: $u" --data "{}" "$u/api/links")" = 403 ]'
ok "serve: write with no Origin is 403" '[ "$(code -X POST --data "{}" "$u/api/links")" = 403 ]'
ok "serve: refused writes wrote nothing" 'cmp s.rec "$here/examples/data.rec"'
v=$(ver)
cp s.rec r.rec
ok "serve: add" '[ "$(api POST "{\"version\":\"$v\",\"url\":\"https://demo.example/w\",\"title\":\"Web A\",\"tags\":[\"Tools/Web\"],\"note\":\"from the page\"}" | tail -1)" = 200 ]'
recins -t Link -f Url -v https://demo.example/w -f Title -v "Web A" -f Tag -v Tools/Web \
  -f Note -v "from the page" -f Created -v "$(tail -1 s.rec | sed 's/^Created: //')" r.rec
ok "serve: add bytes match recins" 'cmp r.rec s.rec'
ok "serve: stale version is 409" '[ "$(api POST "{\"version\":\"$v\",\"url\":\"https://demo.example/x\",\"title\":\"X\"}" | tail -1)" = 409 ] && ! grep -q demo.example/x s.rec'
v=$(ver)
ok "serve: edit" '[ "$(api PUT "{\"version\":\"$v\",\"old\":\"https://demo.example/w\",\"url\":\"https://demo.example/w\",\"title\":\"Web B\",\"tags\":[\"Read\"],\"note\":\"\"}" | tail -1)" = 200 ] && "$B" show -d s.rec demo.example/w | grep -qx "Title: Web B" && "$B" show -d s.rec demo.example/w | grep -qx "Tag: Read" && ! "$B" show -d s.rec demo.example/w | grep -q "^Note"'
ok "serve: duplicate add is 400 with a message" 'api POST "{\"version\":\"$(ver)\",\"url\":\"http://www.demo.example/w/\",\"title\":\"D\"}" | grep -q "already saved"'
v=$(ver)
ok "serve: delete" '[ "$(api DELETE "{\"version\":\"$v\",\"url\":\"https://demo.example/w\"}" | tail -1)" = 200 ] && ! grep -q demo.example/w s.rec'
ok "serve: delete leaves the original bytes" 'cmp s.rec "$here/examples/data.rec"'
ok "serve: file passes recfix" 'recfix s.rec'
echo "$fails failed (serve)"
[ "$fails" = 0 ]
