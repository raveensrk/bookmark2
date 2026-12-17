//! GNU librec, declared by hand: the few C functions bookmark2 calls.
//! Signatures follow rec.h from recutils 1.9. librec is GPL-3.0 and is
//! linked from the user's system, never bundled.
//!
//! Every change runs one path:
//!
//!     text -> rec_parse_db -> rec_db_insert / rec_db_delete
//!          -> rec_int_check_db (refuse new errors) -> rec_write_db -> text
//!
//! so the bytes written are librec's own, the same ones recins and recdel
//! write.

const std = @import("std");

pub const Ptr = ?*anyopaque;

extern fn rec_init() void;
extern fn rec_parser_new_str(buffer: [*:0]const u8, source: [*:0]const u8) Ptr;
extern fn rec_parse_db(parser: Ptr, db: *Ptr) bool;
extern fn rec_parser_destroy(parser: Ptr) void;
extern fn rec_writer_new_str(str: *?[*:0]u8, size: *usize) Ptr;
extern fn rec_write_db(writer: Ptr, db: Ptr) bool;
extern fn rec_writer_destroy(writer: Ptr) void;
extern fn rec_db_destroy(db: Ptr) void;
extern fn rec_db_get_rset_by_type(db: Ptr, type_: [*:0]const u8) Ptr;
extern fn rec_rset_num_records(rset: Ptr) usize;
extern fn rec_rset_mset(rset: Ptr) Ptr;
extern fn rec_mset_get_at(mset: Ptr, type_: c_int, position: usize) Ptr;
extern fn rec_mset_append(mset: Ptr, elem_type: c_int, data: Ptr, type_: c_int) Ptr;
extern fn rec_record_new() Ptr;
extern fn rec_record_mset(record: Ptr) Ptr;
extern fn rec_record_num_fields(record: Ptr) usize;
extern fn rec_field_new(name: [*:0]const u8, value: [*:0]const u8) Ptr;
extern fn rec_field_name(field: Ptr) ?[*:0]const u8;
extern fn rec_field_value(field: Ptr) ?[*:0]const u8;
extern fn rec_db_insert(
    db: Ptr,
    type_: [*:0]const u8,
    index: ?[*]usize,
    sex: Ptr,
    fast: ?[*:0]const u8,
    random: usize,
    password: ?[*:0]const u8,
    record: Ptr,
    flags: c_int,
) bool;
extern fn rec_db_delete(
    db: Ptr,
    type_: [*:0]const u8,
    index: ?[*]usize,
    sex: Ptr,
    fast: ?[*:0]const u8,
    random: usize,
    flags: c_int,
) bool;
extern fn rec_buf_new(data: *?[*:0]u8, size: *usize) Ptr;
extern fn rec_buf_close(buf: Ptr) void;
extern fn rec_int_check_db(
    db: Ptr,
    check_descriptors: bool,
    remote_descriptors: bool,
    errors: Ptr,
) c_int;
extern fn free(p: ?*anyopaque) void;

// rec.h: MSET_RECORD and MSET_FIELD are both 1 in their own msets
const mset_record = 1;
const mset_field = 1;
const no_index: usize = std.math.maxInt(usize); // REC_Q_NOINDEX

pub const record_type = "Link";

pub const Field = struct { name: []const u8, value: []const u8 };
pub const Record = []Field;

pub const Error = error{ Parse, Refused, Integrity, OutOfMemory };

/// The message behind the last Error.Integrity, cut to message_buf's size.
pub var last_message: []const u8 = "";
var message_buf: [4096]u8 = undefined;

var started = false;

fn db_of(a: std.mem.Allocator, text: []const u8, source: []const u8) Error!Ptr {
    if (!started) {
        rec_init();
        started = true;
    }
    const t = try a.dupeSentinel(u8, text, 0);
    const s = try a.dupeSentinel(u8, source, 0);
    const parser = rec_parser_new_str(t, s);
    defer rec_parser_destroy(parser);
    var db: Ptr = null;
    if (!rec_parse_db(parser, &db)) return error.Parse;
    return db;
}

/// Every Link record, as name and value pairs, in file order.
pub fn read(a: std.mem.Allocator, text: []const u8, source: []const u8) Error![]Record {
    const db = try db_of(a, text, source);
    defer rec_db_destroy(db);
    var out: std.ArrayList(Record) = .empty;
    const rset = rec_db_get_rset_by_type(db, record_type);
    if (rset == null) return out.items;
    const mset = rec_rset_mset(rset);
    for (0..rec_rset_num_records(rset)) |i| {
        const record = rec_mset_get_at(mset, mset_record, i);
        const fm = rec_record_mset(record);
        const n = rec_record_num_fields(record);
        const fields = try a.alloc(Field, n);
        for (0..n) |j| {
            const f = rec_mset_get_at(fm, mset_field, j);
            fields[j] = .{
                .name = try a.dupe(u8, std.mem.span(rec_field_name(f) orelse "")),
                .value = try a.dupe(u8, std.mem.span(rec_field_value(f) orelse "")),
            };
        }
        try out.append(a, fields);
    }
    return out.items;
}

fn new_record(a: std.mem.Allocator, fields: []const Field) Error!Ptr {
    const record = rec_record_new();
    const m = rec_record_mset(record);
    for (fields) |f| {
        const name = try a.dupeSentinel(u8, f.name, 0);
        const field = rec_field_new(name, try a.dupeSentinel(u8, f.value, 0));
        _ = rec_mset_append(m, mset_field, field, 0);
    }
    return record;
}

fn take(p: ?[*:0]u8) []const u8 {
    return if (p) |s| std.mem.span(s) else "";
}

fn integrity(db: Ptr) c_int {
    var data: ?[*:0]u8 = null;
    var size: usize = 0;
    const buf = rec_buf_new(&data, &size);
    const n = rec_int_check_db(db, true, false, buf);
    rec_buf_close(buf);
    const m = take(data);
    const len = @min(m.len, message_buf.len);
    @memcpy(message_buf[0..len], m[0..len]);
    last_message = message_buf[0..len];
    free(data);
    return n;
}

pub const Change = union(enum) {
    append: []const Field,
    replace: struct { index: usize, fields: []const Field },
    remove: usize,
};

/// The text after one change, written by librec. Refuses a change that
/// leaves more integrity errors than the file had.
pub fn change(
    a: std.mem.Allocator,
    text: []const u8,
    source: []const u8,
    c: Change,
) Error![]const u8 {
    const db = try db_of(a, text, source);
    defer rec_db_destroy(db);
    const before = integrity(db);
    var idx = [4]usize{ 0, 0, no_index, no_index };
    const ok = switch (c) {
        .append => |f| blk: {
            const r = try new_record(a, f);
            break :blk rec_db_insert(db, record_type, null, null, null, 0, null, r, 0);
        },
        .replace => |r| blk: {
            idx[0] = r.index;
            idx[1] = r.index;
            const nr = try new_record(a, r.fields);
            break :blk rec_db_insert(db, record_type, &idx, null, null, 0, null, nr, 0);
        },
        .remove => |i| blk: {
            idx[0] = i;
            idx[1] = i;
            break :blk rec_db_delete(db, record_type, &idx, null, null, 0, 0);
        },
    };
    if (!ok) return error.Refused;
    if (integrity(db) > before) return error.Integrity;
    var out: ?[*:0]u8 = null;
    var size: usize = 0;
    const w = rec_writer_new_str(&out, &size);
    _ = rec_write_db(w, db);
    rec_writer_destroy(w);
    defer free(out);
    return try a.dupe(u8, take(out));
}
