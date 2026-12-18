# bookmark2

![How bookmark2 fits together](ARCHITECTURE.svg)

## What is this project?

bookmark2 keeps your bookmarks and reading list in one plain-text
[GNU recutils](https://www.gnu.org/software/recutils/) file. A small command
line adds, lists, shows, edits and deletes links, and `bookmark2 serve` does
the same from a local web page at `http://bookmark2.localhost:8787/`. Tags
organize them, and a `/` nests a tag.

```text
Url: https://www.nand2tetris.org/
Title: Nand to Tetris
Tag: Hardware
Tag: To Read
Created: 2026-12-17T22:50
```

## Why does this project exist?

Browser bookmarks are locked in one browser and hard to search, script or keep
in git. bookmark2 keeps links in a text file you own, which `grep`, `recsel`
and your editor all read, and saving a link is one fast command.

## How was it developed?

- Zig 0.17, with GNU librec linked from the system, and `curl` for page
  titles. No other libraries.
- Build: `zig build`. Install: `./install.sh --apply` puts the binary in
  `~/.local/bin` and the manpage in `~/.local/share/man/man1`; add
  `--launchd` on macOS to write a launchd agent for `bookmark2 serve`.
- The web page is plain HTML, CSS and JavaScript built into the binary, and
  talks JSON to a small HTTP server from Zig's std.
- Test: `zig build test`, a shell script that acts out every command on temp
  files and checks writes against `recins`.
- Method: test first, on invented data.

Usage: `man bookmark2`, or `bookmark2 --help`.

## Where is it meant to be used?

In a terminal on macOS, where it is developed, and on Linux, tested in Docker
on the latest Ubuntu LTS with the distribution's recutils
([`test/Dockerfile.linux`](test/Dockerfile.linux)). Windows is not supported,
because librec is not packaged for it.

## Who is the target audience?

People who live in a terminal and want their links in a plain file they own
and can keep in git. Mainly its author.

## When will this project be finished?

- [x] Add, list, show, edit and delete links from the command line
- [x] Created dates, and sort newest first
- [x] Writes match `recins` and are refused when the file changed on disk
- [x] A manpage, installed by `install.sh`
- [x] Tested on Linux, in Docker on the latest Ubuntu LTS
- [x] A local web page (`bookmark2 serve`), with an opt-in launchd agent

## License

[GNU General Public License v3.0 or later](LICENSE). bookmark2 links GNU
librec (GPL-3.0) from your system; librec is not bundled.
