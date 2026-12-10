//! The snapshot of an observe service as a Tcl dict for the panel
//! (`ztk top`). Each value of the service is data from another process,
//! so this file checks each one before the panel sees it:
//!
//! - The line is at most `max_line` bytes of JSON, with at most
//!   `max_nodes` nodes, `max_stack` frames of a stack, and `max_wasm`
//!   instances of a node. Other items are dropped.
//! - A number must be an integer from 0 to 2^53; else the field is the
//!   empty string, which the panel shows as "?".
//! - A word of a fixed set (`kind`, `state`, a capability, `engine`) must
//!   be one of the set; else it is "?".
//! - A line with bytes that are not UTF-8 is bad JSON.
//! - A text (a name, a proc, the program) is cut at `max_text` bytes, a
//!   byte that is not UTF-8 becomes U+FFFD, and each control character
//!   (C0, DEL, and C1) becomes a space. So a text has no escape sequence
//!   and no line break.
//!
//! The result has only the fields below, in a fixed order, so the panel
//! reads no key of the service. The panel shows each value as the text
//! of a widget and gives none to `subst`, `eval`, a variable name, a tag,
//! or an option.
//!
//!   program TEXT pid N t N hz N
//!   nodes {{id N kind WORD name TEXT parent N state WORD units N units_s N
//!           mem N mem_peak N mem_limit N gcs N caps {WORD ...} proc TEXT
//!           line N depth N stack {TEXT ...}
//!           wasm {{name TEXT module TEXT pages N max_pages N calls N
//!                  host_calls N traps N engine WORD} ...}} ...}
//!   ztk {frames N late N slow N widgets N first_frame_us N
//!        frame {p50 N p99 N} stages {events {p50 N p99 N} ...}}
//!
//! `ztk` is empty when the snapshot has no section of ztk.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const J = std.json.Value;

pub const max_line = 4 << 20;
pub const max_nodes = 4096;
pub const max_stack = 64;
pub const max_wasm = 64;
pub const max_text = 200;
const max_int: i64 = 1 << 53;

const kinds = [_][]const u8{ "interp", "child", "thread", "isolate", "guest" };
const states = [_][]const u8{ "busy", "idle", "wait", "blocked", "ended" };
const engines = [_][]const u8{ "jit", "interp", "interpreter" };
const stage_names = [_][]const u8{ "events", "style", "layout", "paint", "render" };

pub const Error = error{ TooLong, BadJson, OutOfMemory };

/// The dict of the snapshot line `line`. The arena `a` holds the result.
pub fn parse(a: std.mem.Allocator, line: []const u8) Error!Value {
    if (line.len > max_line) return error.TooLong;
    const v = std.json.parseFromSliceLeaky(J, a, line, .{ .duplicate_field_behavior = .use_last }) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.BadJson,
    };
    // The answer of the service, `{"id":1,"snapshot":{...}}`, or the
    // snapshot itself.
    const top = obj(v) orelse return error.BadJson;
    const snap = (if (top.get("snapshot")) |s| obj(s) else top) orelse return error.BadJson;
    var out: List = .{ .a = a };
    try out.text("program", snap.get("program"));
    try out.num("pid", snap.get("pid"));
    try out.num("t", snap.get("t"));
    try out.num("hz", snap.get("hz"));
    var nodes: std.ArrayList(Value) = .empty;
    if (snap.get("nodes")) |n| if (arr(n)) |items| {
        for (items[0..@min(items.len, max_nodes)]) |item| {
            const o = obj(item) orelse continue;
            try nodes.append(a, try node(a, o));
        }
    };
    try out.pair("nodes", try ztcl.value.wrapList(a, nodes.items));
    try out.pair("ztk", if (snap.get("ztk")) |z| (if (obj(z)) |o| try section(a, o) else empty()) else empty());
    return out.done();
}

fn node(a: std.mem.Allocator, o: std.json.ObjectMap) Error!Value {
    var out: List = .{ .a = a };
    try out.num("id", o.get("id"));
    try out.word("kind", o.get("kind"), &kinds);
    try out.text("name", o.get("name"));
    try out.num("parent", o.get("parent"));
    try out.word("state", o.get("state"), &states);
    inline for (.{ "units", "units_s", "mem", "mem_peak", "mem_limit", "gcs" }) |k| try out.num(k, o.get(k));
    var caps: std.ArrayList(Value) = .empty;
    if (o.get("caps")) |c| if (arr(c)) |items| for (items[0..@min(items.len, 64)]) |item| {
        try caps.append(a, .{ .str = capWord(item) });
    };
    try out.pair("caps", try ztcl.value.wrapList(a, caps.items));
    try out.text("proc", o.get("proc"));
    try out.num("line", o.get("line"));
    try out.num("depth", o.get("depth"));
    var stack: std.ArrayList(Value) = .empty;
    if (o.get("stack")) |s| if (arr(s)) |items| for (items[0..@min(items.len, max_stack)]) |item| {
        try stack.append(a, .{ .str = try clean(a, item) });
    };
    try out.pair("stack", try ztcl.value.wrapList(a, stack.items));
    var wasm: std.ArrayList(Value) = .empty;
    if (o.get("wasm")) |w| if (arr(w)) |items| for (items[0..@min(items.len, max_wasm)]) |item| {
        const wo = obj(item) orelse continue;
        var one: List = .{ .a = a };
        try one.text("name", wo.get("name"));
        try one.text("module", wo.get("module"));
        inline for (.{ "pages", "max_pages", "calls", "host_calls", "traps" }) |k| try one.num(k, wo.get(k));
        try one.word("engine", wo.get("engine"), &engines);
        try wasm.append(a, try one.done());
    };
    try out.pair("wasm", try ztcl.value.wrapList(a, wasm.items));
    return out.done();
}

fn section(a: std.mem.Allocator, o: std.json.ObjectMap) Error!Value {
    var out: List = .{ .a = a };
    inline for (.{ "frames", "late", "slow", "widgets", "first_frame_us" }) |k| try out.num(k, o.get(k));
    try out.pair("frame", try pctl(a, o.get("frame")));
    var st: List = .{ .a = a };
    const stages = if (o.get("stages")) |s| obj(s) else null;
    for (stage_names) |name| try st.pair(name, try pctl(a, if (stages) |s| s.get(name) else null));
    try out.pair("stages", try st.done());
    return out.done();
}

fn pctl(a: std.mem.Allocator, v: ?J) Error!Value {
    var out: List = .{ .a = a };
    const o = if (v) |x| obj(x) else null;
    try out.num("p50", if (o) |x| x.get("p50") else null);
    try out.num("p99", if (o) |x| x.get("p99") else null);
    return out.done();
}

/// A flat list of keys and values.
const List = struct {
    a: std.mem.Allocator,
    items: std.ArrayList(Value) = .empty,

    fn pair(l: *List, key: []const u8, v: Value) Error!void {
        try l.items.append(l.a, .{ .str = key });
        try l.items.append(l.a, v);
    }

    fn num(l: *List, key: []const u8, v: ?J) Error!void {
        try l.pair(key, if (v) |x| switch (x) {
            .integer => |n| if (n >= 0 and n <= max_int) Value{ .int = n } else empty(),
            else => empty(),
        } else empty());
    }

    fn text(l: *List, key: []const u8, v: ?J) Error!void {
        try l.pair(key, .{ .str = if (v) |x| try clean(l.a, x) else "" });
    }

    fn word(l: *List, key: []const u8, v: ?J, set: []const []const u8) Error!void {
        try l.pair(key, .{ .str = oneOf(v, set) });
    }

    fn done(l: *List) Error!Value {
        return ztcl.value.wrapList(l.a, l.items.items);
    }
};

fn empty() Value {
    return .{ .str = "" };
}

fn obj(v: J) ?std.json.ObjectMap {
    return if (v == .object) v.object else null;
}

fn arr(v: J) ?[]const J {
    return if (v == .array) v.array.items else null;
}

/// The word of `set` that `v` names, or "?".
fn oneOf(v: ?J, set: []const []const u8) []const u8 {
    const x = v orelse return "?";
    if (x != .string) return "?";
    for (set) |w| if (std.mem.eql(u8, w, x.string)) return w;
    return "?";
}

/// A capability: lower-case letters only, at most 16, or "?".
fn capWord(v: J) []const u8 {
    if (v != .string or v.string.len == 0 or v.string.len > 16) return "?";
    for (v.string) |c| if (c < 'a' or c > 'z') return "?";
    return v.string;
}

/// The text of `v` with no control character, at most `max_text` bytes
/// of valid UTF-8. A value that is no string gives "".
pub fn clean(a: std.mem.Allocator, v: J) Error![]const u8 {
    if (v != .string) return "";
    return cleanText(a, v.string);
}

pub fn cleanText(a: std.mem.Allocator, s: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len and out.items.len < max_text) {
        const n = std.unicode.utf8ByteSequenceLength(s[i]) catch {
            try out.appendSlice(a, "\u{FFFD}");
            i += 1;
            continue;
        };
        if (i + n > s.len) {
            try out.appendSlice(a, "\u{FFFD}");
            break;
        }
        const cp = std.unicode.utf8Decode(s[i .. i + n]) catch {
            try out.appendSlice(a, "\u{FFFD}");
            i += 1;
            continue;
        };
        if (cp < 0x20 or cp == 0x7f or (cp >= 0x80 and cp <= 0x9f)) {
            try out.append(a, ' ');
        } else {
            try out.appendSlice(a, s[i .. i + n]);
        }
        i += n;
    }
    return out.items;
}

/// `::ztk::priv::observe::parse LINE`: the dict of a snapshot line. Only
/// `ztk top` has it (main.zig).
pub fn cmdParse(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::observe::parse line");
    return parse(it.alloc(), try it.str(argv[1])) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.TooLong => it.fail("the snapshot is longer than {d} bytes", .{max_line}),
        error.BadJson => it.fail("the snapshot is no JSON object", .{}),
    };
}

const testing = std.testing;

fn dictText(a: std.mem.Allocator, v: Value) ![]const u8 {
    var it: ztcl.Interp = undefined;
    try it.init(testing.allocator);
    defer it.deinit();
    return a.dupe(u8, try it.str(v));
}

test "observedata: a snapshot gives the dict of fixed fields" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const line =
        \\{"id":1,"snapshot":{"protocol":1,"program":"app.tcl","pid":42,"t":900,"hz":10,"nodes":[{"id":1,"kind":"interp","name":"main","parent":0,"state":"busy","units":5000,"units_s":1200,"mem":4096,"mem_peak":8192,"mem_limit":null,"gcs":3,"caps":["file","thread"],"proc":"::tick","line":7,"depth":2,"stack":["::tick","::run"],"wasm":[]}],"ztk":{"frames":3,"late":1,"slow":0,"widgets":22,"first_frame_us":100,"frame":{"p50":500,"p99":900},"stages":{"events":{"p50":1,"p99":2}}}}}
    ;
    const d = try dictText(a, try parse(a, line));
    try testing.expect(std.mem.startsWith(u8, d, "program app.tcl pid 42 t 900 hz 10 nodes {{id 1 kind interp name main parent 0 state busy units 5000 units_s 1200 mem 4096 mem_peak 8192 mem_limit {} gcs 3 caps {file thread} proc ::tick line 7 depth 2 stack {::tick ::run} wasm {}}}"));
    try testing.expect(std.mem.endsWith(u8, d, "ztk {frames 3 late 1 slow 0 widgets 22 first_frame_us 100 frame {p50 500 p99 900} stages {events {p50 1 p99 2} style {p50 {} p99 {}} layout {p50 {} p99 {}} paint {p50 {} p99 {}} render {p50 {} p99 {}}}}"));
}

test "observedata: hostile values become plain text, ? or empty" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // Escape sequences, a C1 byte, a line break, Tcl syntax, bad UTF-8,
    // words outside the sets, numbers of the wrong type or range, a long
    // name, and an unknown field.
    const line = "{\"program\":\"a\\u001b]52;c;eA==\\u0007b\\u009bc\\nd\",\"pid\":-1,\"t\":1e400,\"hz\":\"10\"," ++
        "\"nodes\":[{\"id\":9007199254740993,\"kind\":\"[exec rm]\",\"name\":\"$x [y] {z}\",\"state\":\"busy;x\"," ++
        "\"units\":1.5,\"caps\":[\"file\",\"FILE\",\"a b\",5],\"proc\":\"p\\u0000q\",\"stack\":[1,\"ok\"],\"evil\":\"x\"},7]," ++
        "\"ztk\":[1]}";
    const v = try parse(a, line);
    const d = try dictText(a, v);
    var it: ztcl.Interp = undefined;
    try it.init(testing.allocator);
    defer it.deinit();
    const items = try it.list(v);
    try testing.expectEqualStrings("a ]52;c;eA== b c d", try it.str(items[1]));
    try testing.expectEqualStrings("", try it.str(items[3]));
    try testing.expectEqualStrings("", try it.str(items[5]));
    try testing.expectEqualStrings("", try it.str(items[7]));
    const nodes = try it.list(items[9]);
    try testing.expectEqual(@as(usize, 1), nodes.len);
    const n = try it.list(nodes[0]);
    try testing.expectEqualStrings("id", try it.str(n[0]));
    try testing.expectEqualStrings("", try it.str(n[1]));
    try testing.expectEqualStrings("?", try it.str(n[3]));
    try testing.expectEqualStrings("$x [y] {z}", try it.str(n[5]));
    try testing.expectEqualStrings("?", try it.str(n[9]));
    try testing.expectEqualStrings("", try it.str(n[11]));
    try testing.expectEqualStrings("file ? ? ?", try it.str(n[23]));
    try testing.expectEqualStrings("p q", try it.str(n[25]));
    try testing.expectEqualStrings("{} ok", try it.str(n[31]));
    try testing.expect(std.mem.indexOf(u8, d, "evil") == null);
    try testing.expectEqualStrings("", try it.str(items[11]));
    // Bytes that are not UTF-8: the JSON parser refuses the line, and
    // the cleaner of a text replaces each one.
    try testing.expectError(error.BadJson, parse(a, "{\"program\":\"\xff\xfe\"}"));
    try testing.expectEqualStrings("a\u{FFFD}\u{FFFD}b", try cleanText(a, "a\xff\xfeb"));
    // A long name is cut.
    const long = try a.alloc(u8, 1000);
    @memset(long, 'x');
    try testing.expectEqual(@as(usize, max_text), (try cleanText(a, long)).len);
}

test "observedata: bad JSON, a line too long, and no snapshot fail" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectError(error.BadJson, parse(a, "{\"snapshot\":"));
    try testing.expectError(error.BadJson, parse(a, "[1,2]"));
    try testing.expectError(error.BadJson, parse(a, "{\"snapshot\":3}"));
    const big = try a.alloc(u8, max_line + 1);
    @memset(big, ' ');
    try testing.expectError(error.TooLong, parse(a, big));
}
