//! The error report of the `ztk` program when the main script fails.
//!
//! The report has three parts: the message, the stack, and a fix when the
//! program knows one. The stack comes from `::errorInfo`: each frame is a
//! line `while executing` or `invoked from within`, the quoted command,
//! and an optional place in parentheses, such as `(procedure "b" line 1)`
//! or `(file "app.tcl" line 3)`. The report shows the first line of each
//! command and its place, innermost first, at most `max_frames` of them.
//! The fix names the capability that is off and gives the full command
//! again with that capability in `--allow`. Colors go only to a terminal.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// The most frames that the report shows.
pub const max_frames = 6;

/// A capability that is off, from the message of the error.
pub const Missing = struct {
    /// The name for `--allow`.
    cap: []const u8,
    /// What the script tried to use, for the text of the fix.
    what: []const u8,
};

/// The capability that the error `msg` asks for, or null.
pub fn missing(msg: []const u8) ?Missing {
    if (std.mem.eql(u8, msg, "couldn't find HOME environment variable to expand path"))
        return .{ .cap = "env", .what = "HOME" };
    const lead = "invalid command name \"";
    if (!std.mem.startsWith(u8, msg, lead) or !std.mem.endsWith(u8, msg, "\"")) return null;
    return ofCommand(msg[lead.len .. msg.len - 1]);
}

/// The capability of the command `name`, or null for a name of no
/// capability.
pub fn ofCommand(name: []const u8) ?Missing {
    // A command of a capability, by its name or by its namespace: the
    // namespace `ztcl::audio` has `ztcl::audio` and `ztcl::audio::sound`.
    const table = [_]struct { []const u8, []const u8 }{
        .{ "exec", "exec" },                .{ "socket", "socket" },
        .{ "interp", "interp" },            .{ "sqlite3", "sqlite" },
        .{ "after", "event" },              .{ "vwait", "event" },
        .{ "fileevent", "event" },          .{ "ztcl::audio", "audio" },
        .{ "ztcl::sysinfo", "sysinfo" },    .{ "ztcl::notify", "notify" },
        .{ "ztcl::open", "launch" },        .{ "ztcl::device", "device" },
        .{ "ztcl::location", "location" },  .{ "ztcl::motion", "sensors" },
        .{ "ztcl::meter", "meter" },        .{ "thread::create", "thread" },
        .{ "tsv::set", "thread" },          .{ "tsv::get", "thread" },
        .{ "ztk::hotkey", "hotkey" },
    };
    for (table) |row| {
        const n, const c = row;
        if (std.mem.eql(u8, n, name)) return .{ .cap = c, .what = n };
        if (std.mem.startsWith(u8, name, n) and std.mem.startsWith(u8, name[n.len..], "::"))
            return .{ .cap = c, .what = n };
    }
    return null;
}

/// One frame of the stack.
pub const Frame = struct {
    /// The first line of the command.
    cmd: []const u8,
    /// The command has more lines.
    more: bool,
    /// The text in the parentheses after the command, or empty.
    place: []const u8,
};

/// Splits `info` (the text of `::errorInfo`) into frames. Returns the
/// count of frames, and fills at most `out.len` of them.
pub fn frames(info: []const u8, out: []Frame) usize {
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, info, '\n');
    var in_cmd = false;
    var cur: Frame = .{ .cmd = "", .more = false, .place = "" };
    var first_cmd_line = true;
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        const t = std.mem.trim(u8, line, " \t");
        const head = std.mem.startsWith(u8, line, "    ") and
            (std.mem.eql(u8, t, "while executing") or std.mem.eql(u8, t, "invoked from within") or
                std.mem.eql(u8, t, "while compiling") or std.mem.startsWith(u8, t, "while executing"));
        if (head) {
            if (in_cmd) {
                if (n < out.len) out[n] = cur;
                n += 1;
            }
            in_cmd = true;
            first_cmd_line = true;
            cur = .{ .cmd = "", .more = false, .place = "" };
            continue;
        }
        if (!in_cmd) continue;
        if (std.mem.startsWith(u8, line, "    (") and std.mem.endsWith(u8, t, ")")) {
            cur.place = t[1 .. t.len - 1];
            if (n < out.len) out[n] = cur;
            n += 1;
            in_cmd = false;
            continue;
        }
        if (first_cmd_line) {
            var c = line;
            if (std.mem.startsWith(u8, c, "\"")) c = c[1..];
            if (std.mem.endsWith(u8, c, "\"")) c = c[0 .. c.len - 1];
            if (std.mem.endsWith(u8, c, "...")) {
                c = c[0 .. c.len - 3];
                cur.more = true;
            }
            cur.cmd = std.mem.trim(u8, c, " \t");
            first_cmd_line = false;
        } else if (t.len > 0) {
            cur.more = true;
        }
    }
    if (in_cmd) {
        if (n < out.len) out[n] = cur;
        n += 1;
    }
    return n;
}

/// Writes the place of a frame in a short form: `app.tcl:3` for a file,
/// `proc b, line 1` for a procedure, and the text as it is for the rest.
fn writePlace(w: anytype, place: []const u8) !void {
    if (std.mem.startsWith(u8, place, "file \"")) {
        const rest = place["file \"".len..];
        if (std.mem.indexOf(u8, rest, "\" line ")) |q| {
            return w.print("{s}:{s}", .{ rest[0..q], rest[q + "\" line ".len ..] });
        }
    }
    if (std.mem.startsWith(u8, place, "procedure \"")) {
        const rest = place["procedure \"".len..];
        if (std.mem.indexOf(u8, rest, "\" line ")) |q| {
            var name = rest[0..q];
            if (std.mem.startsWith(u8, name, "::")) name = name[2..];
            return w.print("proc {s}, line {s}", .{ name, rest[q + "\" line ".len ..] });
        }
    }
    return w.writeAll(place);
}

/// The input of `write`.
pub const Input = struct {
    /// The message of the error.
    msg: []const u8,
    /// The text of `::errorInfo`, or empty.
    info: []const u8 = "",
    /// The words of the command line, for the command of the fix.
    args: []const []const u8 = &.{},
    /// The path of the main script, for a frame at its top level.
    script: []const u8 = "",
    /// The output is a terminal, with no NO_COLOR.
    color: bool = false,
};

/// Writes the report.
pub fn write(w: anytype, in: Input) !void {
    const red = if (in.color) "\x1b[1;31m" else "";
    const bold = if (in.color) "\x1b[1m" else "";
    const dim = if (in.color) "\x1b[2m" else "";
    const green = if (in.color) "\x1b[1;32m" else "";
    const off = if (in.color) "\x1b[0m" else "";

    try w.print("{s}error:{s} {s}{s}{s}\n", .{ red, off, bold, in.msg, off });

    var buf: [max_frames]Frame = undefined;
    const n = frames(in.info, &buf);
    if (n > 0) try w.writeAll("\n");
    for (buf[0..@min(n, max_frames)], 0..) |f, i| {
        const label = if (i == 0) "at  " else "from";
        try w.print("  {s}{s}{s} ", .{ dim, label, off });
        if (f.place.len > 0) try writePlace(w, f.place) else if (in.script.len > 0) try w.writeAll(in.script) else try w.writeAll("the main script");
        try w.writeAll("\n");
        const cut = 100;
        const cmd = if (f.cmd.len > cut) f.cmd[0..cut] else f.cmd;
        const ell = if (f.more or f.cmd.len > cut) " …" else "";
        try w.print("       {s}{s}{s}{s}\n", .{ dim, cmd, ell, off });
    }
    if (n > max_frames) try w.print("  {s}… {d} more frames{s}\n", .{ dim, n - max_frames, off });

    const m = missing(in.msg) orelse return;
    try w.print("\n{s}fix:{s} {s} needs the capability {s}{s}{s}, which is off. Run the script again with it:\n\n", .{ green, off, m.what, bold, m.cap, off });
    try w.writeAll("       ");
    try writeCommand(w, in.args, m.cap);
    try w.writeAll("\n");
}

/// Writes `args` as a command line, with `cap` added to the value of the
/// first `--allow`, or with `--allow cap` after the program name.
pub fn writeCommand(w: anytype, args: []const []const u8, cap: []const u8) !void {
    if (args.len == 0) return w.print("ztk --allow {s} SCRIPT", .{cap});
    var has_allow = false;
    for (args) |a| {
        if (std.mem.eql(u8, a, "--allow")) has_allow = true;
    }
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        if (i > 0) try w.writeAll(" ");
        const a = if (i == 0) std.fs.path.basename(args[0]) else args[i];
        try writeWord(w, a);
        if (i == 0 and !has_allow) try w.print(" --allow {s}", .{cap});
        if (std.mem.eql(u8, args[i], "--allow") and i + 1 < args.len) {
            i += 1;
            try w.writeAll(" ");
            try writeWord(w, args[i]);
            try w.print(",{s}", .{cap});
        }
    }
}

/// Writes a word, in single quotes when it has a character that a shell
/// reads.
fn writeWord(w: anytype, a: []const u8) !void {
    const plain = a.len > 0 and for (a) |c| {
        if (!(std.ascii.isAlphanumeric(c) or std.mem.indexOfScalar(u8, "-_./,=:@+%", c) != null)) break false;
    } else true;
    if (plain) return w.writeAll(a);
    try w.writeAll("'");
    for (a) |c| {
        if (c == '\'') try w.writeAll("'\\''") else try w.writeByte(c);
    }
    try w.writeAll("'");
}

test "frames reads the commands and the places of errorInfo" {
    const info =
        \\divide by zero
        \\    while executing
        \\"expr {$y / 0}"
        \\    (procedure "b" line 1)
        \\    invoked from within
        \\"b $x"
        \\    (procedure "a" line 1)
        \\    invoked from within
        \\"a 4"
        \\    (file "e.tcl" line 3)
    ;
    var buf: [8]Frame = undefined;
    const n = frames(info, &buf);
    try std.testing.expectEqual(@as(usize, 3), n);
    try std.testing.expectEqualStrings("expr {$y / 0}", buf[0].cmd);
    try std.testing.expectEqualStrings("procedure \"b\" line 1", buf[0].place);
    try std.testing.expectEqualStrings("a 4", buf[2].cmd);
    try std.testing.expectEqualStrings("file \"e.tcl\" line 3", buf[2].place);
}

test "write gives the stack and the fix with the full command" {
    const info =
        \\couldn't find HOME environment variable to expand path
        \\    while executing
        \\"file home"
        \\    invoked from within
        \\"namespace eval wh {
        \\    variable dir [file join [file home] .workhorse]
        \\}"
        \\    (file "app.tcl" line 18)
    ;
    var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    const args = [_][]const u8{ "/usr/bin/ztk", "--allow", "socket,event", "--net", "any", "app.tcl" };
    try write(&out.writer, .{ .msg = "couldn't find HOME environment variable to expand path", .info = info, .args = &args });
    try std.testing.expectEqualStrings(
        \\error: couldn't find HOME environment variable to expand path
        \\
        \\  at   the main script
        \\       file home
        \\  from app.tcl:18
        \\       namespace eval wh { …
        \\
        \\fix: HOME needs the capability env, which is off. Run the script again with it:
        \\
        \\       ztk --allow socket,event,env --net any app.tcl
        \\
    , out.written());
}

test "writeCommand adds --allow after the program name when there is none" {
    var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    const args = [_][]const u8{ "ztk", "my app.tcl" };
    try writeCommand(&out.writer, &args, "socket");
    try std.testing.expectEqualStrings("ztk --allow socket 'my app.tcl'", out.written());
}

test "missing names the capability of a command and of HOME" {
    try std.testing.expectEqualStrings("socket", missing("invalid command name \"socket\"").?.cap);
    try std.testing.expectEqualStrings("sqlite", missing("invalid command name \"sqlite3\"").?.cap);
    try std.testing.expectEqualStrings("env", missing("couldn't find HOME environment variable to expand path").?.cap);
    try std.testing.expectEqualStrings("audio", missing("invalid command name \"ztcl::audio\"").?.cap);
    try std.testing.expectEqualStrings("audio", missing("invalid command name \"ztcl::audio::sound\"").?.cap);
    try std.testing.expectEqualStrings("event", missing("invalid command name \"after\"").?.cap);
    try std.testing.expect(missing("invalid command name \"ztcl::audiox\"") == null);
    try std.testing.expect(missing("invalid command name \"clock\"") == null);
    try std.testing.expect(missing("can't read \"clock\": no such variable") == null);
}
