//! bookmark2: links in one GNU recutils file, from the command line.
//!
//! One Link record per URL: Url, optional Title and Note, any number of Tag
//! fields (a / nests a tag), and Created, the local time it was added.
//! The reading list is two tags, To Read and Read. Reads and writes go
//! through librec (rec.zig); a write is refused when the file changed on
//! disk since it was read, and lands with one rename.

const std = @import("std");
const rec = @import("rec.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;

const to_read = "To Read";
const header =
    \\%rec: Link
    \\%doc: every link, bookmarks and the reading list, organized by tags (a / nests them)
    \\%key: Url
    \\
;

const short_help =
    \\bookmark2 - your links in one recfile, from the command line.
    \\
    \\Usage:
    \\  bookmark2 add URL [TITLE...] [-t TAG]...   add a link (no -t: To Read)
    \\  bookmark2 list [-t TAG] [-s KEY] [-r] [-j]  print links, newest first
    \\  bookmark2 read [-j]                         print the To Read links
    \\  bookmark2 show URL [-j]                     print one link, every field
    \\  bookmark2 edit URL [options]                change a link
    \\  bookmark2 rm URL [-y]                       delete a link
    \\  bookmark2 serve [-p PORT]                   a web page on bookmark2.localhost
    \\  bookmark2 help                              long help
    \\
    \\Options:
    \\  -d, --data FILE     the database (default: BOOKMARK2_DATA, then :data in
    \\                      ~/.config/bookmark2/config.edn, then
    \\                      ~/.local/share/bookmark2/data.rec)
    \\  -n, --dry-run       add, edit, rm: print the result, write nothing
    \\  -h, --help          short help; works on every command
    \\
    \\Example:
    \\  bookmark2 add https://icestudio.io -t Hardware/FPGA
    \\
;

const long_help =
    \\
    \\COMMANDS
    \\  add URL [TITLE...]  -t, --tag TAG (repeat), --note TEXT. Refused when the
    \\                      URL is already saved (scheme, www., a trailing / and
    \\                      #fragment are ignored when comparing).
    \\  list                -t, --tag TAG: only that tag and below.
    \\                      -s, --sort KEY: created (default, newest first),
    \\                      title or url. -r, --reverse flips it.
    \\                      -j, --json: JSON instead of tab-separated lines:
    \\                      created date, url, title, tags.
    \\  read                list -t "To Read".
    \\  show URL            every field of one link.
    \\  edit URL            --title TEXT, --note TEXT (empty removes it),
    \\                      --url NEW, -t, --tag TAG (replaces every tag),
    \\                      --add-tag TAG, --remove-tag TAG (repeatable),
    \\                      --created WHEN (YYYY-MM-DDTHH:MM),
    \\                      --fetch-title (the page's title, through curl).
    \\                      Mark a link read:
    \\                        bookmark2 edit URL --remove-tag "To Read" --add-tag Read
    \\  rm URL              asks "Are you sure?"; -y, --yes skips the question.
    \\  serve               a web page to add, edit and delete links, on
    \\                      http://bookmark2.localhost:8787/ until Ctrl-C;
    \\                      -p, --port PORT. Listens on 127.0.0.1 only. Only
    \\                      Host bookmark2.localhost, localhost or 127.0.0.1
    \\                      with PORT is served, and a write needs the Origin
    \\                      the page was loaded from. A save
    \\                      is refused when the file changed since the page
    \\                      loaded it.
    \\
    \\  -d and -h work on every command; any other option a command does not
    \\  take is refused, e.g. "bookmark2: --title does not apply to list".
    \\
    \\THE DATABASE
    \\  One GNU recutils file, read and written through librec:
    \\
    \\    %rec: Link
    \\    %key: Url
    \\
    \\    Url: https://icestudio.io/
    \\    Title: Icestudio
    \\    Tag: Hardware/FPGA
    \\    Tag: To Read
    \\    Note: visual editor
    \\    Created: 2026-12-17T22:50
    \\
    \\  Links without Created sort after the rest, newest in the file first.
    \\  Writes are the bytes recins would write; if another program changed
    \\  the file since it was read, nothing is written. The first add creates
    \\  the file and its folders.
    \\
    \\ENVIRONMENT
    \\  BOOKMARK2_DATA     the database, like --data
    \\  XDG_CONFIG_HOME    config location (default ~/.config)
    \\  XDG_DATA_HOME      default database location (default ~/.local/share)
    \\
    \\FILES
    \\  reads, writes   the database
    \\  reads           ~/.config/bookmark2/config.edn (only :data "FILE")
    \\  runs            curl, to fetch a page title on add with no title
    \\  listens         127.0.0.1:PORT, only while serve runs
    \\
    \\EXIT CODES
    \\  0  ok, or help
    \\  1  no command, an unknown one, a bad call, a refusal or a failure
    \\
;

const Cmd = enum { add, list, read, show, edit, rm, serve };

const cmd_help = [_]struct { Cmd, []const u8 }{
    .{ .add, "bookmark2 add URL [TITLE...] [-t TAG]... [--note TEXT] [-n]\n" ++
        "  add a link; no -t tags it To Read; no title fetches the page's title\n\n" ++
        "Example:\n  bookmark2 add https://ziglang.org Zig -t Software/Zig\n" },
    .{ .list, "bookmark2 list [-t TAG] [-s created|title|url] [-r] [-j]\n" ++
        "  print links, newest Created first\n\n" ++
        "Example:\n  bookmark2 list -t Hardware\n" },
    .{ .read, "bookmark2 read [-j]\n  print the links tagged To Read\n\n" ++
        "Example:\n  bookmark2 read\n" },
    .{ .show, "bookmark2 show URL [-j]\n  print every field of one link\n\n" ++
        "Example:\n  bookmark2 show https://ziglang.org\n" },
    .{ .edit, "bookmark2 edit URL [--title T] [--note T] [--url NEW] [-t TAG]...\n" ++
        "               [--add-tag TAG]... [--remove-tag TAG]... [--created WHEN] [-n]\n" ++
        "  change a link; -t replaces every tag\n\n" ++
        "  --fetch-title sets the title from the page\n\n" ++
        "Example:\n" ++
        "  bookmark2 edit https://ziglang.org --remove-tag \"To Read\" --add-tag Read\n" },
    .{ .rm, "bookmark2 rm URL [-y] [-n]\n  delete a link; asks first unless -y\n\n" ++
        "Example:\n  bookmark2 rm https://ziglang.org -y\n" },
    .{ .serve, "bookmark2 serve [-p PORT]\n" ++
        "  a web page for your links on http://bookmark2.localhost:PORT/ (default 8787),\n" ++
        "  in the foreground until Ctrl-C\n\n" ++
        "Example:\n  bookmark2 serve -p 8787\n" },
};

const Flag = enum {
    help,
    data,
    json,
    reverse,
    yes,
    dry_run,
    tag,
    add_tag,
    remove_tag,
    sort,
    title,
    note,
    url,
    created,
    fetch_title,
    port,
};

/// Every flag: its long and short spelling, and whether it takes a value.
const flag_table = [_]struct { Flag, []const u8, []const u8, bool }{
    .{ .help, "--help", "-h", false },
    .{ .data, "--data", "-d", true },
    .{ .json, "--json", "-j", false },
    .{ .reverse, "--reverse", "-r", false },
    .{ .yes, "--yes", "-y", false },
    .{ .dry_run, "--dry-run", "-n", false },
    .{ .tag, "--tag", "-t", true },
    .{ .add_tag, "--add-tag", "", true },
    .{ .remove_tag, "--remove-tag", "", true },
    .{ .sort, "--sort", "-s", true },
    .{ .title, "--title", "", true },
    .{ .note, "--note", "", true },
    .{ .url, "--url", "", true },
    .{ .created, "--created", "", true },
    .{ .fetch_title, "--fetch-title", "", false },
    .{ .port, "--port", "-p", true },
};

/// The flags each command takes, besides --data and --help.
fn applies(cmd: Cmd, f: Flag) bool {
    if (f == .help or f == .data) return true;
    const ok: []const Flag = switch (cmd) {
        .add => &.{ .tag, .note, .dry_run },
        .list => &.{ .tag, .sort, .reverse, .json },
        .read, .show => &.{.json},
        .edit => &.{
            .title, .note,    .url,         .tag, .add_tag, .remove_tag,
            .created, .dry_run, .fetch_title,
        },
        .rm => &.{ .yes, .dry_run },
        .serve => &.{.port},
    };
    return std.mem.indexOfScalar(Flag, ok, f) != null;
}

const Opts = struct {
    cmd: ?Cmd = null,
    help: bool = false,
    words: std.ArrayList([]const u8) = .empty,
    tags: std.ArrayList([]const u8) = .empty,
    tags_set: bool = false,
    add_tags: std.ArrayList([]const u8) = .empty,
    remove_tags: std.ArrayList([]const u8) = .empty,
    data: ?[]const u8 = null,
    json: bool = false,
    sort: []const u8 = "created",
    reverse: bool = false,
    title: ?[]const u8 = null,
    note: ?[]const u8 = null,
    url: ?[]const u8 = null,
    created: ?[]const u8 = null,
    fetch_title: bool = false,
    yes: bool = false,
    dry_run: bool = false,
    port: u16 = 8787,
    seen: std.ArrayList(struct { Flag, []const u8 }) = .empty,
};

var g_io: Io = undefined;
var g_a: Allocator = undefined;
var g_env: *std.process.Environ.Map = undefined;

fn out(comptime fmt: []const u8, args: anytype) void {
    var buf: [4096]u8 = undefined;
    var w = Io.File.stdout().writerStreaming(g_io, &buf);
    w.interface.print(fmt, args) catch {};
    w.interface.flush() catch {};
}

/// A question goes to stderr, so `> file` keeps it on the screen.
fn prompt(comptime fmt: []const u8, args: anytype) void {
    var buf: [1024]u8 = undefined;
    var w = Io.File.stderr().writerStreaming(g_io, &buf);
    w.interface.print(fmt, args) catch {};
    w.interface.flush() catch {};
}

/// The message of the last error.Fail.
var g_msg: []const u8 = "";
var msg_buf: [4096]u8 = undefined;

/// Records a message for the caller to show: main prints it and exits 1,
/// serve sends it back to the page.
fn fail(comptime fmt: []const u8, args: anytype) error{Fail} {
    g_msg = std.fmt.bufPrint(&msg_buf, fmt, args) catch msg_buf[0..];
    return error.Fail;
}

pub fn main(init: std.process.Init) !void {
    g_io = init.io;
    g_a = init.arena.allocator();
    g_env = init.environ_map;
    const argv = try init.minimal.args.toSlice(g_a);
    run(argv[1..]) catch |e| {
        if (e != error.Fail) g_msg = @errorName(e);
        var buf: [1024]u8 = undefined;
        var w = Io.File.stderr().writerStreaming(g_io, &buf);
        w.interface.print("bookmark2: {s}\n", .{g_msg}) catch {};
        w.interface.flush() catch {};
        std.process.exit(1);
    };
}

fn run(args: []const [:0]const u8) !void {

    if (args.len == 1 and std.mem.eql(u8, args[0], "help"))
        return out("{s}{s}", .{ short_help, long_help });
    var o = try parse(args);
    if (o.cmd == null) {
        if (o.help) return out("{s}", .{short_help});
        if (o.words.items.len > 0)
            return fail("'{s}' is not a command, see 'bookmark2 --help'", .{o.words.items[0]});
        out("{s}", .{short_help});
        std.process.exit(1);
    }
    const cmd = o.cmd.?;
    for (o.seen.items) |f| {
        if (!applies(cmd, f[0])) return fail("{s} does not apply to {s}", .{ f[1], @tagName(cmd) });
    }
    if (o.help) {
        for (cmd_help) |h| if (h[0] == cmd) return out("usage: {s}", .{h[1]});
    }
    if ((cmd == .list or cmd == .read or cmd == .serve) and o.words.items.len > 0)
        return fail("unexpected argument '{s}', see 'bookmark2 {s} --help'", .{ o.words.items[0], @tagName(cmd) });
    const path = try dataPath(o.data);
    switch (cmd) {
        .add => try add(path, &o),
        .list => try list(path, if (o.tags.items.len > 0) o.tags.items[0] else null, &o),
        .read => try list(path, to_read, &o),
        .show => try show(path, &o),
        .edit => try edit(path, &o),
        .rm => try remove(path, &o),
        .serve => try serve(path, o.port),
    }
}

// ------------------------------------------------------------------ args

fn parse(args: []const [:0]const u8) !Opts {
    var o: Opts = .{};
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (a.len == 0 or a[0] != '-' or std.mem.eql(u8, a, "-")) {
            if (o.cmd == null and o.words.items.len == 0) {
                if (std.meta.stringToEnum(Cmd, a)) |c| {
                    o.cmd = c;
                    continue;
                }
            }
            try o.words.append(g_a, a);
            continue;
        }
        var flag: ?Flag = null;
        var takes = false;
        for (flag_table) |e| {
            if (std.mem.eql(u8, a, e[1]) or (e[2].len > 0 and std.mem.eql(u8, a, e[2]))) {
                flag = e[0];
                takes = e[3];
            }
        }
        const f = flag orelse return fail("unknown option {s}, see 'bookmark2 --help'", .{a});
        try o.seen.append(g_a, .{ f, a });
        var v: []const u8 = "";
        if (takes) {
            i += 1;
            if (i >= args.len) return fail("{s} needs a value", .{a});
            v = args[i];
        }
        switch (f) {
            .help => o.help = true,
            .data => o.data = v,
            .json => o.json = true,
            .reverse => o.reverse = true,
            .yes => o.yes = true,
            .dry_run => o.dry_run = true,
            .tag => {
                try o.tags.append(g_a, v);
                o.tags_set = true;
            },
            .add_tag => try o.add_tags.append(g_a, v),
            .remove_tag => try o.remove_tags.append(g_a, v),
            .sort => {
                if (std.meta.stringToEnum(enum { created, title, url }, v) == null)
                    return fail("--sort takes created, title or url, not {s}", .{v});
                o.sort = v;
            },
            .title => o.title = v,
            .note => o.note = v,
            .url => o.url = v,
            .created => o.created = v,
            .fetch_title => o.fetch_title = true,
            .port => o.port = std.fmt.parseInt(u16, v, 10) catch
                return fail("--port takes a number from 1 to 65535, not {s}", .{v}),
        }
    }
    return o;
}

// ------------------------------------------------------------------ paths

fn home() []const u8 {
    return g_env.get("HOME") orelse "/";
}

fn expand(p: []const u8) ![]const u8 {
    if (std.mem.startsWith(u8, p, "~/")) return std.fs.path.join(g_a, &.{ home(), p[2..] });
    return p;
}

/// --data, else BOOKMARK2_DATA, else :data in config.edn, else the XDG path.
fn dataPath(flag: ?[]const u8) ![]const u8 {
    if (flag) |f| return expand(f);
    if (g_env.get("BOOKMARK2_DATA")) |e| if (e.len > 0) return expand(e);
    const cfg_home = if (g_env.get("XDG_CONFIG_HOME")) |x| (if (x.len > 0) x else null) else null;
    const cfg_dir = cfg_home orelse try std.fs.path.join(g_a, &.{ home(), ".config" });
    const cfg = try std.fs.path.join(g_a, &.{ cfg_dir, "bookmark2", "config.edn" });
    if (Io.Dir.cwd().readFileAlloc(g_io, cfg, g_a, .limited(1 << 20))) |text| {
        if (std.mem.indexOf(u8, text, ":data \"")) |k| {
            const rest = text[k + 7 ..];
            if (std.mem.indexOfScalar(u8, rest, '"')) |e| return expand(rest[0..e]);
        }
    } else |_| {}
    const data_home = if (g_env.get("XDG_DATA_HOME")) |x| (if (x.len > 0) x else null) else null;
    const data_dir = data_home orelse try std.fs.path.join(g_a, &.{ home(), ".local", "share" });
    return std.fs.path.join(g_a, &.{ data_dir, "bookmark2", "data.rec" });
}

// ------------------------------------------------------------------ links

const Link = struct {
    index: usize,
    fields: rec.Record,

    fn get(l: Link, name: []const u8) ?[]const u8 {
        for (l.fields) |f| if (std.mem.eql(u8, f.name, name)) return f.value;
        return null;
    }
    fn tags(l: Link) ![]const []const u8 {
        var t: std.ArrayList([]const u8) = .empty;
        for (l.fields) |f| if (std.mem.eql(u8, f.name, "Tag")) try t.append(g_a, f.value);
        return t.items;
    }
};

const Db = struct { path: []const u8, text: []const u8, links: []Link };

fn load(path: []const u8, create: bool) !Db {
    const read = Io.Dir.cwd().readFileAlloc(g_io, path, g_a, .limited(256 << 20));
    const text = read catch |e| switch (e) {
        error.FileNotFound => if (create) ""
            else return fail("no database at {s} (the first add creates it)", .{path}),
        else => return fail("cannot read {s}: {s}", .{ path, @errorName(e) }),
    };
    const recs = rec.read(g_a, if (text.len == 0) header else text, path) catch
        return fail("{s}: librec cannot parse it (run recfix on it for details)", .{path});
    const links = try g_a.alloc(Link, recs.len);
    for (recs, 0..) |r, i| links[i] = .{ .index = i, .fields = r };
    return .{ .path = path, .text = text, .links = links };
}

/// The duplicate key: no scheme, no leading www., no #fragment, no trailing /.
fn norm(url: []const u8) []const u8 {
    var u = std.mem.trim(u8, url, " \t\r\n");
    if (std.mem.indexOfScalar(u8, u, '#')) |k| u = u[0..k];
    inline for (.{ "https://", "http://" }) |p| {
        if (std.ascii.startsWithIgnoreCase(u, p)) u = u[p.len..];
    }
    if (std.ascii.startsWithIgnoreCase(u, "www.")) u = u[4..];
    return std.mem.trimEnd(u8, u, "/");
}

fn find(db: Db, url: []const u8) ?Link {
    const k = norm(url);
    for (db.links) |l| if (std.mem.eql(u8, norm(l.get("Url") orelse ""), k)) return l;
    return null;
}

fn needUrl(o: *Opts, what: []const u8) ![]const u8 {
    if (o.words.items.len == 0) return fail("missing URL, see 'bookmark2 {s} --help'", .{what});
    return o.words.items[0];
}

fn findOrFail(db: Db, url: []const u8) !Link {
    return find(db, url) orelse return fail("no link {s}", .{url});
}

/// A tidy tag: " Hardware / FPGA/ " -> "Hardware/FPGA"; blank -> null.
fn cleanTag(t: []const u8) !?[]const u8 {
    var parts: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, t, '/');
    while (it.next()) |p| {
        const s = std.mem.trim(u8, p, " \t");
        if (s.len > 0) try parts.append(g_a, s);
    }
    if (parts.items.len == 0) return null;
    return try std.mem.join(g_a, "/", parts.items);
}

fn under(t: []const u8, p: []const u8) bool {
    if (std.mem.eql(u8, t, p)) return true;
    return std.mem.startsWith(u8, t, p) and t.len > p.len and t[p.len] == '/';
}

// ------------------------------------------------------------------ writing

/// Lands new text: refused when the file changed since it was read; a
/// temp file and one rename.
fn commit(db: Db, text: []const u8, dry_run: bool, label: []const u8) !void {
    if (dry_run) {
        out("{s}", .{text});
        out("bookmark2: dry run, nothing written ({s})\n", .{label});
        return;
    }
    const read = Io.Dir.cwd().readFileAlloc(g_io, db.path, g_a, .limited(256 << 20));
    const now = read catch |e| switch (e) {
        error.FileNotFound => "",
        else => return fail("cannot read {s}: {s}", .{ db.path, @errorName(e) }),
    };
    if (g_version) |v| if (!std.mem.eql(u8, v, try version(db.text))) return error.Stale;
    if (!std.mem.eql(u8, now, db.text))
        return fail("{s} changed on disk since it was read; nothing written", .{db.path});
    if (std.fs.path.dirname(db.path)) |d| Io.Dir.cwd().createDirPath(g_io, d) catch |e|
        return fail("cannot create {s}: {s}", .{ d, @errorName(e) });
    const tmp = try std.fmt.allocPrint(g_a, "{s}.tmp-bookmark2", .{db.path});
    Io.Dir.cwd().writeFile(g_io, .{ .sub_path = tmp, .data = text }) catch |e|
        return fail("cannot write {s}: {s}", .{ tmp, @errorName(e) });
    Io.Dir.rename(Io.Dir.cwd(), tmp, Io.Dir.cwd(), db.path, g_io) catch |e|
        return fail("cannot replace {s}: {s}", .{ db.path, @errorName(e) });
}

fn apply(db: Db, c: rec.Change) ![]const u8 {
    const base = if (db.text.len == 0) header else db.text;
    return rec.change(g_a, base, db.path, c) catch |e| switch (e) {
        error.Integrity => return fail("librec integrity check failed:\n{s}", .{rec.last_message}),
        error.Parse => return fail("{s}: librec cannot parse it", .{db.path}),
        else => return fail("librec refused the change ({s})", .{@errorName(e)}),
    };
}

const Tm = extern struct {
    sec: c_int,
    min: c_int,
    hour: c_int,
    mday: c_int,
    mon: c_int,
    year: c_int,
    wday: c_int,
    yday: c_int,
    isdst: c_int,
    gmtoff: c_long,
    zone: ?[*:0]const u8,
};
extern fn time(t: ?*c_long) c_long;
extern fn localtime_r(t: *const c_long, tm: *Tm) ?*Tm;

/// Local time now, 2026-12-17T22:50.
fn nowStamp() ![]const u8 {
    var t = time(null);
    var tm: Tm = undefined;
    _ = localtime_r(&t, &tm);
    return std.fmt.allocPrint(g_a, "{d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}", .{
        @as(u32, @intCast(tm.year + 1900)),
        @as(u32, @intCast(tm.mon + 1)),
        @as(u32, @intCast(tm.mday)),
        @as(u32, @intCast(tm.hour)),
        @as(u32, @intCast(tm.min)),
    });
}

fn validStamp(s: []const u8) bool {
    if (s.len != 10 and s.len != 16) return false;
    const pat = "dddd-dd-ddTdd:dd";
    for (s, 0..) |ch, i| {
        if (pat[i] == 'd') {
            if (!std.ascii.isDigit(ch)) return false;
        } else if (ch != pat[i]) return false;
    }
    return true;
}

fn checkUrl(url: []const u8) !void {
    const u = std.mem.trim(u8, url, " ");
    if (u.len == 0 or std.mem.indexOfAny(u8, u, " \t\n") != null or
        (std.mem.indexOf(u8, u, "://") == null and std.mem.indexOfScalar(u8, u, '.') == null))
        return fail("not a URL: {s}", .{url});
}

fn add(path: []const u8, o: *Opts) !void {
    const url = std.mem.trim(u8, try needUrl(o, "add"), " ");
    try checkUrl(url);
    const db = try load(path, true);
    if (find(db, url)) |d| return fail("already saved: {s}", .{d.get("Title") orelse d.get("Url").?});
    const title = if (o.words.items.len > 1)
        try std.mem.join(g_a, " ", o.words.items[1..])
    else
        try fetchTitle(url);
    var f: std.ArrayList(rec.Field) = .empty;
    try f.append(g_a, .{ .name = "Url", .value = url });
    if (title.len > 0) try f.append(g_a, .{ .name = "Title", .value = title });
    var tags: std.ArrayList([]const u8) = .empty;
    next: for (o.tags.items) |t| if (try cleanTag(t)) |c| {
        for (tags.items) |x| if (std.mem.eql(u8, x, c)) continue :next;
        try tags.append(g_a, c);
    };
    if (tags.items.len == 0) try tags.append(g_a, to_read);
    for (tags.items) |t| try f.append(g_a, .{ .name = "Tag", .value = t });
    if (o.note) |n| if (n.len > 0) try f.append(g_a, .{ .name = "Note", .value = n });
    try f.append(g_a, .{ .name = "Created", .value = try nowStamp() });
    try commit(db, try apply(db, .{ .append = f.items }), o.dry_run, "add");
    if (!o.dry_run) {
        const tj = try std.mem.join(g_a, ", ", tags.items);
        out("Added: {s}  [{s}]\n", .{ if (title.len > 0) title else url, tj });
    }
}

fn nonEmpty(v: ?[]const u8) ?[]const u8 {
    const s = v orelse return null;
    return if (s.len > 0) s else null;
}

fn edit(path: []const u8, o: *Opts) !void {
    const url = try needUrl(o, "edit");
    const db = try load(path, false);
    const l = try findOrFail(db, url);
    if (o.fetch_title and o.title == null) {
        const u = l.get("Url").?;
        o.title = try pageTitle(u) orelse return fail("no title found at {s}", .{u});
    }
    if (o.url) |nu| {
        try checkUrl(nu);
        if (find(db, nu)) |other| if (other.index != l.index) return fail("already saved: {s}", .{nu});
    }
    if (o.created) |c| if (!validStamp(c))
        return fail("--created takes YYYY-MM-DD or YYYY-MM-DDTHH:MM, not {s}", .{c});

    // the tags after the change, in order
    var tags: std.ArrayList([]const u8) = .empty;
    const src = if (o.tags_set) o.tags.items else try l.tags();
    for (src) |t| if (try cleanTag(t)) |c| try tags.append(g_a, c);
    for (o.add_tags.items) |t| if (try cleanTag(t)) |c| try tags.append(g_a, c);
    var kept: std.ArrayList([]const u8) = .empty;
    outer: for (tags.items) |t| {
        for (o.remove_tags.items) |r| {
            if (std.mem.eql(u8, t, (try cleanTag(r)) orelse "")) continue :outer;
        }
        for (kept.items) |k| if (std.mem.eql(u8, k, t)) continue :outer;
        try kept.append(g_a, t);
    }

    // rebuild in the record's own order; fields bookmark2 does not know are kept
    var f: std.ArrayList(rec.Field) = .empty;
    // a new Title goes right after Url; a new Note before Created, else last
    const new_title = if (l.get("Title") == null) nonEmpty(o.title) else null;
    var new_note = if (l.get("Note") == null) nonEmpty(o.note) else null;
    var tags_done = false;
    var seen_created = false;
    for (l.fields) |fl| {
        const n = fl.name;
        if (std.mem.eql(u8, n, "Url")) {
            try f.append(g_a, .{ .name = n, .value = o.url orelse fl.value });
            if (new_title) |v| try f.append(g_a, .{ .name = "Title", .value = v });
        } else if (std.mem.eql(u8, n, "Title")) {
            const v = o.title orelse fl.value;
            if (v.len > 0) try f.append(g_a, .{ .name = n, .value = v });
        } else if (std.mem.eql(u8, n, "Tag")) {
            if (!tags_done) for (kept.items) |t| try f.append(g_a, .{ .name = "Tag", .value = t });
            tags_done = true;
        } else if (std.mem.eql(u8, n, "Note")) {
            const v = o.note orelse fl.value;
            if (v.len > 0) try f.append(g_a, .{ .name = n, .value = v });
        } else if (std.mem.eql(u8, n, "Created")) {
            seen_created = true;
            if (new_note) |v| try f.append(g_a, .{ .name = "Note", .value = v });
            new_note = null;
            try f.append(g_a, .{ .name = n, .value = o.created orelse fl.value });
        } else try f.append(g_a, fl);
    }
    if (!tags_done) for (kept.items) |t| try f.append(g_a, .{ .name = "Tag", .value = t });
    if (new_note) |v| try f.append(g_a, .{ .name = "Note", .value = v });
    if (!seen_created) if (o.created) |v| try f.append(g_a, .{ .name = "Created", .value = v });

    const text = try apply(db, .{ .replace = .{ .index = l.index, .fields = f.items } });
    try commit(db, text, o.dry_run, "edit");
    if (!o.dry_run) out("Changed: {s}\n", .{o.url orelse l.get("Url").?});
}

fn remove(path: []const u8, o: *Opts) !void {
    const url = try needUrl(o, "rm");
    const db = try load(path, false);
    const l = try findOrFail(db, url);
    const name = l.get("Title") orelse l.get("Url").?;
    if (!o.yes and !o.dry_run) {
        prompt("Delete {s}? Are you sure? [y/N] ", .{name});
        var buf: [256]u8 = undefined;
        var r = Io.File.stdin().reader(g_io, &buf);
        const line = r.interface.takeDelimiter('\n') catch null;
        const ans = std.mem.trim(u8, line orelse "", " \r\t");
        const yes = std.ascii.eqlIgnoreCase(ans, "y") or std.ascii.eqlIgnoreCase(ans, "yes");
        if (!yes) return fail("not deleted; use -y to skip the question", .{});
    }
    try commit(db, try apply(db, .{ .remove = l.index }), o.dry_run, "rm");
    if (!o.dry_run) out("Deleted: {s}\n", .{name});
}

// ------------------------------------------------------------------ reading

fn lessThan(key: []const u8, a: Link, b: Link) bool {
    if (std.mem.eql(u8, key, "created")) {
        const ca = a.get("Created");
        const cb = b.get("Created");
        // newest first; undated last, newest in the file first
        if (ca != null and cb != null) {
            const o = std.mem.order(u8, ca.?, cb.?);
            return if (o == .eq) a.index > b.index else o == .gt;
        }
        if (ca != null) return true;
        if (cb != null) return false;
        return a.index > b.index;
    }
    const name = if (std.mem.eql(u8, key, "title")) "Title" else "Url";
    const va = a.get(name) orelse a.get("Url").?;
    const vb = b.get(name) orelse b.get("Url").?;
    return switch (std.ascii.orderIgnoreCase(va, vb)) {
        .lt => true,
        .gt => false,
        .eq => a.index < b.index,
    };
}

fn list(path: []const u8, tag: ?[]const u8, o: *Opts) !void {
    const db = try load(path, true);
    const want = if (tag) |t| try cleanTag(t) else null;
    var links: std.ArrayList(Link) = .empty;
    for (db.links) |l| {
        if (want) |w| {
            const ts = try l.tags();
            var hit = false;
            for (ts) |t| if (under(t, w)) {
                hit = true;
            };
            if (!hit) continue;
        }
        try links.append(g_a, l);
    }
    std.mem.sort(Link, links.items, o.sort, lessThan);
    if (o.reverse) std.mem.reverse(Link, links.items);

    var buf: [8192]u8 = undefined;
    var w = Io.File.stdout().writerStreaming(g_io, &buf);
    const wr = &w.interface;
    if (o.json) {
        try wr.writeAll("[");
        for (links.items, 0..) |l, i| {
            if (i > 0) try wr.writeAll(",");
            try writeJson(wr, l);
        }
        try wr.writeAll("]\n");
    } else for (links.items) |l| {
        const c = l.get("Created");
        const day = if (c) |s| s[0..@min(10, s.len)] else "-";
        try wr.print("{s}\t{s}\t{s}\t", .{ day, l.get("Url").?, l.get("Title") orelse "" });
        for (try l.tags(), 0..) |t, i| try wr.print("{s}{s}", .{ if (i > 0) ", " else "", t });
        try wr.writeAll("\n");
    }
    try wr.flush();
}

fn show(path: []const u8, o: *Opts) !void {
    const db = try load(path, false);
    const l = try findOrFail(db, try needUrl(o, "show"));
    var buf: [8192]u8 = undefined;
    var w = Io.File.stdout().writerStreaming(g_io, &buf);
    if (o.json) {
        try writeJson(&w.interface, l);
        try w.interface.writeAll("\n");
    } else for (l.fields) |f| {
        var it = std.mem.splitScalar(u8, f.value, '\n');
        try w.interface.print("{s}: {s}\n", .{ f.name, it.next().? });
        while (it.next()) |more| try w.interface.print("+ {s}\n", .{more});
    }
    try w.interface.flush();
}

fn jsonStr(w: *Io.Writer, s: []const u8) !void {
    try w.writeByte('"');
    for (s) |ch| switch (ch) {
        '"' => try w.writeAll("\\\""),
        '\\' => try w.writeAll("\\\\"),
        '\n' => try w.writeAll("\\n"),
        '\r' => try w.writeAll("\\r"),
        '\t' => try w.writeAll("\\t"),
        0...8, 11, 12, 14...31 => try w.print("\\u{x:0>4}", .{ch}),
        else => try w.writeByte(ch),
    };
    try w.writeByte('"');
}

fn writeJson(w: *Io.Writer, l: Link) !void {
    try w.writeAll("{\"url\":");
    try jsonStr(w, l.get("Url").?);
    inline for (.{ .{ "title", "Title" }, .{ "note", "Note" }, .{ "created", "Created" } }) |p| {
        try w.print(",\"{s}\":", .{p[0]});
        if (l.get(p[1])) |v| try jsonStr(w, v) else try w.writeAll("null");
    }
    try w.writeAll(",\"tags\":[");
    for (try l.tags(), 0..) |t, i| {
        if (i > 0) try w.writeAll(",");
        try jsonStr(w, t);
    }
    try w.writeAll("]}");
}

// ------------------------------------------------------------------ serve

/// The version the page last saw; serve sets it so commit refuses a stale save.
var g_version: ?[]const u8 = null;

/// The file's version: a hash of its text.
fn version(text: []const u8) ![]const u8 {
    return std.fmt.allocPrint(g_a, "{x}", .{std.hash.Wyhash.hash(0, text)});
}

const page = @embedFile("page.html");

/// One request at a time, one request per connection, until killed.
fn serve(path: []const u8, port: u16) !void {
    const addr = try Io.net.IpAddress.parseIp4("127.0.0.1", port);
    var srv = addr.listen(g_io, .{ .reuse_address = true }) catch |e|
        return fail("cannot listen on 127.0.0.1:{d}: {s}", .{ port, @errorName(e) });
    out("bookmark2: serving {s} on http://bookmark2.localhost:{d}/ (Ctrl-C stops)\n", .{ path, port });
    const base = g_a;
    while (true) {
        const conn = srv.accept(g_io) catch continue;
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        g_a = arena.allocator();
        handle(conn, path, port) catch {};
        g_a = base;
        g_version = null;
        arena.deinit();
        conn.close(g_io);
    }
}

const Body = struct {
    version: []const u8 = "",
    old: []const u8 = "",
    url: []const u8 = "",
    title: []const u8 = "",
    tags: []const []const u8 = &.{},
    note: []const u8 = "",
};

fn handle(conn: Io.net.Stream, path: []const u8, port: u16) !void {
    var rb: [16 << 10]u8 = undefined;
    var wb: [16 << 10]u8 = undefined;
    var sr = conn.reader(g_io, &rb);
    var sw = conn.writer(g_io, &wb);
    var hs = std.http.Server.init(&sr.interface, &sw.interface);
    var req = try hs.receiveHead();
    var host: []const u8 = "";
    var origin: []const u8 = "";
    var it = req.iterateHeaders();
    while (it.next()) |h| {
        if (std.ascii.eqlIgnoreCase(h.name, "host")) host = try g_a.dupe(u8, h.value);
        if (std.ascii.eqlIgnoreCase(h.name, "origin")) origin = try g_a.dupe(u8, h.value);
    }
    const target = try g_a.dupe(u8, req.head.target);
    const method = req.head.method;

    // the guard: our own Host only (no DNS rebinding), and our own Origin on writes
    const h1 = try std.fmt.allocPrint(g_a, "127.0.0.1:{d}", .{port});
    const h2 = try std.fmt.allocPrint(g_a, "localhost:{d}", .{port});
    const h3 = try std.fmt.allocPrint(g_a, "bookmark2.localhost:{d}", .{port});
    const good_host = std.mem.eql(u8, host, h1) or std.mem.eql(u8, host, h2) or
        std.mem.eql(u8, host, h3);
    const own = try std.fmt.allocPrint(g_a, "http://{s}", .{host});
    const write = method == .POST or method == .PUT or method == .DELETE;
    if (!good_host or (write and !std.mem.eql(u8, origin, own)))
        return send(&req, .forbidden, "{\"error\":\"forbidden\"}");

    if (method == .GET and std.mem.eql(u8, target, "/"))
        return sendType(&req, .ok, page, "text/html; charset=utf-8");
    if (!std.mem.eql(u8, target, "/api/links")) return send(&req, .not_found, "{\"error\":\"not found\"}");
    if (method == .GET) return send(&req, .ok, try listJson(path));
    if (!write) return send(&req, .method_not_allowed, "{\"error\":\"method not allowed\"}");

    var bb: [4096]u8 = undefined;
    try req.writeExpectContinue();
    try req.server.out.flush();
    // std's reader skips a DELETE body, so take the body reader directly
    const r = req.server.reader.bodyReader(&bb, req.head.transfer_encoding, req.head.content_length);
    const raw = try r.allocRemaining(g_a, .limited(1 << 20));
    const b = std.json.parseFromSliceLeaky(Body, g_a, raw, .{ .ignore_unknown_fields = true }) catch
        return send(&req, .bad_request, "{\"error\":\"bad JSON\"}");

    g_version = b.version;
    var o: Opts = .{ .yes = true };
    switch (method) {
        .POST => {
            try o.words.append(g_a, b.url);
            if (b.title.len > 0) try o.words.append(g_a, b.title);
            o.tags = .fromOwnedSlice(@constCast(b.tags));
            o.note = b.note;
        },
        .PUT => {
            try o.words.append(g_a, b.old);
            if (b.url.len > 0) o.url = b.url;
            // an empty title is fetched from the page, else removed
            o.title = if (b.title.len > 0) b.title else (try pageTitle(if (b.url.len > 0) b.url else b.old)) orelse "";
            o.tags = .fromOwnedSlice(@constCast(b.tags));
            o.tags_set = true;
            o.note = b.note;
        },
        else => try o.words.append(g_a, b.url),
    }
    const done = switch (method) {
        .POST => add(path, &o),
        .PUT => edit(path, &o),
        else => remove(path, &o),
    };
    done catch |e| switch (e) {
        error.Stale => return send(&req, .conflict, "{\"error\":\"stale\"}"),
        error.Fail => {
            var m: Io.Writer.Allocating = .init(g_a);
            try m.writer.writeAll("{\"error\":");
            try jsonStr(&m.writer, g_msg);
            try m.writer.writeAll("}");
            return send(&req, .bad_request, m.written());
        },
        else => return e,
    };
    g_version = null;
    return send(&req, .ok, try listJson(path));
}

fn send(req: *std.http.Server.Request, status: std.http.Status, body: []const u8) !void {
    return sendType(req, status, body, "application/json");
}

fn sendType(req: *std.http.Server.Request, status: std.http.Status, body: []const u8, ct: []const u8) !void {
    try req.respond(body, .{ .status = status, .keep_alive = false, .extra_headers = &.{
        .{ .name = "content-type", .value = ct },
        .{ .name = "cache-control", .value = "no-store" },
        .{ .name = "x-content-type-options", .value = "nosniff" },
    } });
}

/// {"version", "path", "links"}: every link, newest first.
fn listJson(path: []const u8) ![]const u8 {
    const db = try load(path, true);
    std.mem.sort(Link, db.links, @as([]const u8, "created"), lessThan);
    var m: Io.Writer.Allocating = .init(g_a);
    const w = &m.writer;
    try w.print("{{\"version\":\"{s}\",\"path\":", .{try version(db.text)});
    const h = home();
    const shown = if (h.len > 1 and std.mem.startsWith(u8, path, h))
        try std.fmt.allocPrint(g_a, "~{s}", .{path[h.len..]})
    else
        path;
    try jsonStr(w, shown);
    try w.writeAll(",\"links\":[");
    for (db.links, 0..) |l, i| {
        if (i > 0) try w.writeAll(",");
        try writeJson(w, l);
    }
    try w.writeAll("]}");
    return m.written();
}

// ------------------------------------------------------------------ titles

/// The page's <title> through curl, else the URL's last path segment.
fn fetchTitle(url: []const u8) ![]const u8 {
    if (try pageTitle(url)) |t| return t;
    const u = std.mem.trimEnd(u8, url, "/");
    const k = std.mem.lastIndexOfScalar(u8, u, '/') orelse return u;
    return u[k + 1 ..];
}

/// The page's <title> through curl; null when there is none.
fn pageTitle(url: []const u8) !?[]const u8 {
    const fallback: ?[]const u8 = null;
    const r = std.process.run(g_a, g_io, .{
        .argv = &.{
            "curl", "-sL", "--max-time", "8", "--max-filesize", "2000000",
            "-A", "Mozilla/5.0 bookmark2", url,
        },
        .stdout_limit = .limited(4 << 20),
        .stderr_limit = .limited(1 << 16),
    }) catch return fallback;
    const html = r.stdout;
    const lower = try std.ascii.allocLowerString(g_a, html);
    const s = std.mem.indexOf(u8, lower, "<title") orelse return fallback;
    const gt = std.mem.indexOfScalarPos(u8, lower, s, '>') orelse return fallback;
    const e = std.mem.indexOfPos(u8, lower, gt, "</title>") orelse return fallback;
    var t: std.ArrayList(u8) = .empty;
    var ws = false;
    for (std.mem.trim(u8, html[gt + 1 .. e], " \t\r\n")) |ch| {
        if (ch == ' ' or ch == '\t' or ch == '\n' or ch == '\r') {
            ws = true;
            continue;
        }
        if (ws) try t.append(g_a, ' ');
        ws = false;
        try t.append(g_a, ch);
    }
    const res = try decodeEntities(t.items);
    return if (res.len > 0) res else fallback;
}

const named_entities = [_]struct { []const u8, []const u8 }{
    .{ "amp", "&" },
    .{ "lt", "<" },
    .{ "gt", ">" },
    .{ "quot", "\"" },
    .{ "apos", "'" },
    .{ "nbsp", " " },
};

/// HTML entities to text: the named ones above, &#NNN; and &#xHH; as UTF-8.
/// An entity it does not know stays as written.
fn decodeEntities(s: []const u8) ![]const u8 {
    var r: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) {
        if (s[i] == '&') {
            if (std.mem.indexOfScalarPos(u8, s, i + 1, ';')) |semi| {
                if (try entity(&r, s[i + 1 .. semi])) {
                    i = semi + 1;
                    continue;
                }
            }
        }
        try r.append(g_a, s[i]);
        i += 1;
    }
    return r.items;
}

fn entity(r: *std.ArrayList(u8), name: []const u8) !bool {
    if (name.len > 1 and name[0] == '#') {
        const hex = name[1] == 'x' or name[1] == 'X';
        const digits = if (hex) name[2..] else name[1..];
        const cp = std.fmt.parseInt(u21, digits, if (hex) 16 else 10) catch return false;
        var buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &buf) catch return false;
        try r.appendSlice(g_a, buf[0..n]);
        return true;
    }
    for (named_entities) |e| if (std.mem.eql(u8, name, e[0])) {
        try r.appendSlice(g_a, e[1]);
        return true;
    };
    return false;
}
