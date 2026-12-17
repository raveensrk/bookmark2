# AGENTS.md

Guidance for anyone, human or coding agent, changing bookmark2. Usage lives in
`bookmark2 help`, and the overview in [README.md](README.md).

bookmark2 keeps every link in one GNU recutils file: `Link` records with a
`Url`, optional `Title` and `Note`, any number of `Tag` fields, and `Created`.
A `/` nests a tag. A Zig command line reads and writes that file through
librec. Nobody's personal data lives in this repo; only
[`examples/data.rec`](examples/data.rec) holds sample links.

## Layout

- [`src/main.zig`](src/main.zig) - the command line: arguments, finding the
  database, add, list, read, show, edit, rm, the help, the title fetch.
- [`src/rec.zig`](src/rec.zig) - GNU librec, declared by hand as `extern fn`
  (Zig 0.17 has no `@cImport`), and the one read and one change path.
- [`build.zig`](build.zig) - the binary, linked to the system's librec;
  `-Dlibrec-dir=DIR` when it is elsewhere.
- [`test/cli_test.sh`](test/cli_test.sh) - acts out every command on temp
  files; `zig build test` runs it.
- [`script/backfill_created`](script/backfill_created) - dates old links from
  git history.
- [`install.sh`](install.sh) - builds and installs the binary; dry run unless
  `--apply`.

## Rules

- No libraries beyond Zig's std, libc and librec.
- Writes are librec's bytes, the same ones `recins` writes. The test checks
  that against the real tool; keep it passing.
- librec is GPL-3.0. It is linked from the user's system, never bundled.
- An extern declaration must match `rec.h` (recutils 1.9) exactly.
- Every write is a change on the text read, refused when the file changed on
  disk since, and lands with one rename. A write that adds librec integrity
  errors is refused.
- Every command takes `-h`; writes take `--dry-run`; `rm` asks unless `-y`.
- Never commit a personal database. `/*.rec` is gitignored, and tests use temp
  files or `examples/data.rec`.

## Check

```bash
zig build test
recfix examples/data.rec
```
