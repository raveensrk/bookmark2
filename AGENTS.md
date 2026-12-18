# AGENTS.md

@~/repos/agent1/docs/prompts/doc_zero.md

Guidance for anyone, human or coding agent, changing bookmark2. Usage lives in
`bookmark2 help` and the manpage, and the overview in [README.md](README.md).

bookmark2 keeps every link in one GNU recutils file: `Link` records with a
`Url`, optional `Title` and `Note`, any number of `Tag` fields, and `Created`.
A `/` nests a tag. A Zig command line reads and writes that file through
librec. Nobody's personal data lives in this repo; only
[`examples/data.rec`](examples/data.rec) holds sample links.

## Layout

- [`src/main.zig`](src/main.zig) - the command line: arguments, finding the
  database, add, list, read, show, edit, rm, serve (the local HTTP server and
  its JSON API), the help, the title fetch.
- [`src/page.html`](src/page.html) - the web page `serve` sends, embedded in
  the binary; plain HTML, CSS and JavaScript, no framework.
- [`src/rec.zig`](src/rec.zig) - GNU librec, declared by hand as `extern fn`
  (Zig 0.17 has no `@cImport`), and the one read and one change path.
- [`build.zig`](build.zig) - the binary, linked to the system's librec;
  `-Dlibrec-dir=DIR` when it is elsewhere.
- [`test/cli_test.sh`](test/cli_test.sh) - acts out every command on temp
  files, and runs [`test/serve_test.sh`](test/serve_test.sh), which drives
  `serve` with curl; `zig build test` runs both.
- [`launchd/bookmark2.serve.plist`](launchd/bookmark2.serve.plist) - the
  launchd agent template that `install.sh --launchd` fills in.
- [`script/backfill_created`](script/backfill_created) - dates old links from
  git history.
- [`install.sh`](install.sh) - builds and installs the binary and the
  manpage; dry run unless `--apply`.
- [`bookmark2.1`](bookmark2.1) - the manpage, hand-written mdoc.

## Rules

- No libraries beyond Zig's std, libc and librec.
- Writes are librec's bytes, the same ones `recins` writes. The test checks
  that against the real tool; keep it passing.
- librec is GPL-3.0. It is linked from the user's system, never bundled.
- An extern declaration must match `rec.h` (recutils 1.9) exactly.
- Every write is a change on the text read, refused when the file changed on
  disk since, and lands with one rename. A write that adds librec integrity
  errors is refused. `serve` writes through the same add, edit and rm code.
- `serve` binds 127.0.0.1 only, serves only Host `bookmark2.localhost`,
  `localhost` or `127.0.0.1` with its port, and takes a write only with the
  Origin of the page; a stale page version gets 409.
- Every command takes `-h`; writes take `--dry-run`; `rm` asks unless `-y`.
- Docs are doc zero: `README.md`, `ARCHITECTURE.svg` and the manpage. A change
  to a command or option updates `bookmark2.1` and the help text in the same
  commit; `mandoc -Tlint bookmark2.1` stays clean.
- Never commit a personal database. `/*.rec` is gitignored, and tests use temp
  files or `examples/data.rec`.

## Check

```bash
zig build test
recfix examples/data.rec
mandoc -Tlint bookmark2.1
docker build -f test/Dockerfile.linux -t bookmark2-linuxtest .
docker run --rm bookmark2-linuxtest
```
