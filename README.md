# bookmark2

Bookmarks and a reading list in one plain-text file, from the command line.

Every link is a record in a single [GNU recutils](https://www.gnu.org/software/recutils/)
file. Tags organize it, and a `/` nests a tag into a tree (`Hardware/FPGA`).
Your reading list is two more tags, `To Read` and `Read`. Because the file is
plain text, `recsel`, `recfix`, `grep` and your editor all work on it, and it
diffs well in git.

```text
%rec: Link
%key: Url

Url: https://www.nand2tetris.org/
Title: Nand to Tetris
Tag: Hardware
Tag: To Read
Note: build a computer from first principles
Created: 2026-12-17T22:50
```

## Features

- **Add, list, show, edit, delete** links: `add`, `list`, `show`, `edit`,
  `rm`. `read` lists what is tagged To Read.
- **Newest first**: `add` stamps `Created`, and `list` sorts by it, or by
  title or URL.
- **Safe writes**: the bytes are librec's, the same ones `recins` writes, and
  a write is refused if another program changed the file since it was read.
- **Fast**: one small binary; listing 2,000 links takes about 20 ms.

## Requirements

- [Zig](https://ziglang.org/) 0.17, to build.
- GNU recutils, which provides librec: `brew install recutils` or
  `apt install recutils`.
- `curl`, to fetch a page title when `add` is given none.

## Install

```bash
git clone https://github.com/raveensrk/bookmark2.git
cd bookmark2
./install.sh --apply          # builds and installs ~/.local/bin/bookmark2
bookmark2 add https://example.com -t Reading/Articles
```

Then run `bookmark2 --help`. `bookmark2 help` prints everything: the file
format, every option, where the data lives and the exit codes.

[`script/backfill_created`](script/backfill_created) gives links saved before
`Created` existed the date of the first git commit that holds them.

## Development

```bash
zig build                     # zig-out/bin/bookmark2
zig build test                # the CLI tests, on temp files
```

[`AGENTS.md`](AGENTS.md) describes the code layout and the project rules.

## License

bookmark2 is free software, licensed under the
[GNU General Public License v3.0 or later](LICENSE). It links GNU librec from
[recutils](https://www.gnu.org/software/recutils/) (GPL-3.0) from your system;
librec is not bundled.
