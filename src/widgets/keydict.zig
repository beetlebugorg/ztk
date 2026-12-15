//! The key bindings of the user on macOS (ztk#1075). Cocoa reads
//! `~/Library/KeyBindings/DefaultKeyBinding.dict`, a property list in the
//! old text form of NeXT: a dict `{ "key" = "selector:"; ... }`, where a
//! value may be an array of selectors and a nested dict is a sequence of
//! keys. The parser reads this form with `/* */` and `//` comments, quoted
//! strings with the escapes `\\`, `\UXXXX`, and `\NNN` (octal), and
//! unquoted words. A nested dict is skipped. A key string has the
//! modifiers `^` Control, `~` Option, `@` Command, `$` Shift, and `#` for
//! the keypad (ignored), then one character. The function keys of Cocoa
//! (U+F700 and up) and the control characters map to the keysyms of Tk.
//! Each selector maps to a script of the commands that the built-in keys
//! of the macOS look use, one form for Text and one for Entry, and a key
//! with a selector that has no form for a class is left out for that
//! class. `script` gives the `bind` lines, and `load` evals them after the
//! built-in keys. A bad file gives no script.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const App = @import("../app.zig").App;

const max_size = 64 * 1024;

const Entry = struct {
    key: []const u8,
    sels: []const []const u8,
};

const Parser = struct {
    s: []const u8,
    i: usize = 0,
    a: std.mem.Allocator,
    list: std.ArrayList(Entry) = .empty,

    fn skip(p: *Parser) void {
        while (p.i < p.s.len) {
            const c = p.s[p.i];
            if (std.ascii.isWhitespace(c)) {
                p.i += 1;
            } else if (std.mem.startsWith(u8, p.s[p.i..], "//")) {
                while (p.i < p.s.len and p.s[p.i] != '\n') p.i += 1;
            } else if (std.mem.startsWith(u8, p.s[p.i..], "/*")) {
                const e = std.mem.indexOfPos(u8, p.s, p.i + 2, "*/") orelse p.s.len - 2;
                p.i = e + 2;
            } else break;
        }
    }

    fn peek(p: *Parser) ?u8 {
        p.skip();
        return if (p.i < p.s.len) p.s[p.i] else null;
    }

    /// A quoted string or a word, decoded.
    fn string(p: *Parser) ![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        if (p.peek() == null) return error.Bad;
        if (p.s[p.i] == '"') {
            p.i += 1;
            while (true) {
                if (p.i >= p.s.len) return error.Bad;
                const c = p.s[p.i];
                p.i += 1;
                if (c == '"') break;
                if (c != '\\') {
                    try out.append(p.a, c);
                    continue;
                }
                if (p.i >= p.s.len) return error.Bad;
                const e = p.s[p.i];
                p.i += 1;
                switch (e) {
                    'U', 'u' => {
                        if (p.i + 4 > p.s.len) return error.Bad;
                        const cp = std.fmt.parseInt(u21, p.s[p.i..][0..4], 16) catch return error.Bad;
                        p.i += 4;
                        var b: [4]u8 = undefined;
                        const n = std.unicode.utf8Encode(cp, &b) catch return error.Bad;
                        try out.appendSlice(p.a, b[0..n]);
                    },
                    '0'...'7' => {
                        var v: u32 = e - '0';
                        var k: usize = 0;
                        while (k < 2 and p.i < p.s.len and p.s[p.i] >= '0' and p.s[p.i] <= '7') : (k += 1) {
                            v = v * 8 + (p.s[p.i] - '0');
                            p.i += 1;
                        }
                        if (v > 0xff) return error.Bad;
                        try out.append(p.a, @intCast(v));
                    },
                    'a' => try out.append(p.a, 7),
                    'b' => try out.append(p.a, 8),
                    'f' => try out.append(p.a, 12),
                    'n' => try out.append(p.a, '\n'),
                    'r' => try out.append(p.a, '\r'),
                    't' => try out.append(p.a, '\t'),
                    'v' => try out.append(p.a, 11),
                    'e' => try out.append(p.a, 27),
                    else => try out.append(p.a, e),
                }
            }
            return out.items;
        }
        const start = p.i;
        while (p.i < p.s.len) : (p.i += 1) {
            const c = p.s[p.i];
            if (std.ascii.isWhitespace(c) or std.mem.indexOfScalar(u8, "=;,(){}\"", c) != null) break;
        }
        if (p.i == start) return error.Bad;
        return p.s[start..p.i];
    }

    fn expect(p: *Parser, c: u8) !void {
        if (p.peek() != c) return error.Bad;
        p.i += 1;
    }

    /// Skips a value that is a nested dict or array.
    fn skipValue(p: *Parser) !void {
        const c = p.peek() orelse return error.Bad;
        if (c == '{') {
            p.i += 1;
            while (p.peek() != '}') {
                _ = try p.string();
                try p.expect('=');
                try p.skipValue();
                if (p.peek() == ';') p.i += 1;
            }
            p.i += 1;
        } else if (c == '(') {
            p.i += 1;
            while (p.peek() != ')') {
                try p.skipValue();
                if (p.peek() == ',') p.i += 1;
            }
            p.i += 1;
        } else _ = try p.string();
    }

    fn dict(p: *Parser) !void {
        try p.expect('{');
        while (p.peek() != '}') {
            const key = try p.string();
            try p.expect('=');
            const c = p.peek() orelse return error.Bad;
            if (c == '{') {
                try p.skipValue();
            } else if (c == '(') {
                p.i += 1;
                var sels: std.ArrayList([]const u8) = .empty;
                var ok = true;
                while (p.peek() != ')') {
                    const v = p.peek() orelse return error.Bad;
                    if (v == '{' or v == '(') {
                        try p.skipValue();
                        ok = false;
                    } else try sels.append(p.a, try p.string());
                    if (p.peek() == ',') p.i += 1;
                }
                p.i += 1;
                if (ok) try p.list.append(p.a, .{ .key = key, .sels = sels.items });
            } else {
                const v = try p.string();
                const one = try p.a.alloc([]const u8, 1);
                one[0] = v;
                try p.list.append(p.a, .{ .key = key, .sels = one });
            }
            if (p.peek() == ';') p.i += 1;
        }
    }
};

const keysyms = [_]struct { u21, []const u8 }{
    .{ 0xF700, "Up" },     .{ 0xF701, "Down" },    .{ 0xF702, "Left" },    .{ 0xF703, "Right" },
    .{ 0xF728, "Delete" }, .{ 0xF729, "Home" },    .{ 0xF72B, "End" },     .{ 0xF72C, "Prior" },
    .{ 0xF72D, "Next" },   .{ 0x7f, "BackSpace" }, .{ 0x08, "BackSpace" }, .{ '\r', "Return" },
    .{ '\n', "Return" },   .{ '\t', "Tab" },       .{ 0x1b, "Escape" },    .{ ' ', "space" },
};

const punct = "!exclam \"quotedbl #numbersign $dollar %percent &ampersand 'apostrophe (parenleft )parenright *asterisk +plus ,comma -minus .period /slash :colon ;semicolon <less =equal >greater ?question @at [bracketleft \\backslash ]bracketright ^asciicircum _underscore `grave |bar ~asciitilde";

fn keysym(cp: u21) ?[]const u8 {
    for (keysyms) |k| if (k[0] == cp) return k[1];
    if (cp < 0x80) {
        var it = std.mem.tokenizeScalar(u8, punct, ' ');
        while (it.next()) |w| if (w[0] == cp) return w[1..];
    }
    return null;
}

/// The Tk event of a key string, or null when it has no form.
fn event(a: std.mem.Allocator, key: []const u8) !?[]const u8 {
    var ctrl = false;
    var opt = false;
    var cmd = false;
    var shift = false;
    var i: usize = 0;
    while (i + 1 < key.len) : (i += 1) {
        switch (key[i]) {
            '^' => ctrl = true,
            '~' => opt = true,
            '@' => cmd = true,
            '$' => shift = true,
            '#' => {},
            else => break,
        }
    }
    const rest = key[i..];
    if (rest.len == 0) return null;
    const n = std.unicode.utf8ByteSequenceLength(rest[0]) catch return null;
    if (n != rest.len) return null;
    const cp = std.unicode.utf8Decode(rest) catch return null;
    var sym_buf: [1]u8 = undefined;
    var sym: []const u8 = undefined;
    if (std.ascii.isAlphabetic(@intCast(cp & 0x7f)) and cp < 0x80) {
        // A letter with Shift is the capital, as in `Command-Key-Z`.
        sym_buf[0] = if (shift) std.ascii.toUpper(@intCast(cp)) else std.ascii.toLower(@intCast(cp));
        sym = &sym_buf;
        shift = false;
    } else if (cp < 0x80 and std.ascii.isDigit(@intCast(cp))) {
        sym_buf[0] = @intCast(cp);
        sym = &sym_buf;
    } else sym = keysym(cp) orelse return null;
    var out: std.ArrayList(u8) = .empty;
    try out.append(a, '<');
    if (cmd) try out.appendSlice(a, "Command-");
    if (ctrl) try out.appendSlice(a, "Control-");
    if (opt) try out.appendSlice(a, "Option-");
    if (shift) try out.appendSlice(a, "Shift-");
    try out.appendSlice(a, "Key-");
    try out.appendSlice(a, sym);
    try out.append(a, '>');
    return out.items;
}

const Class = enum { text, entry };

const move_names = [_]struct { []const u8, []const u8, []const u8 }{
    // selector stem, Text move kind, Entry move kind
    .{ "Left", "left", "prev_char" },
    .{ "Backward", "left", "prev_char" },
    .{ "Right", "right", "next_char" },
    .{ "Forward", "right", "next_char" },
    .{ "Up", "up", "line_start" },
    .{ "Down", "down", "line_end" },
    .{ "WordLeft", "wordleft", "prev_word" },
    .{ "WordBackward", "wordleft", "prev_word" },
    .{ "WordRight", "wordright", "next_word" },
    .{ "WordForward", "wordright", "next_word" },
    .{ "ToBeginningOfLine", "home", "line_start" },
    .{ "ToLeftEndOfLine", "home", "line_start" },
    .{ "ToEndOfLine", "end", "line_end" },
    .{ "ToRightEndOfLine", "end", "line_end" },
    .{ "ToBeginningOfDocument", "docstart", "line_start" },
    .{ "ToEndOfDocument", "docend", "line_end" },
};

const delete_names = [_]struct { []const u8, []const u8, []const u8, bool }{
    // selector, Text kind, Entry kind, backward
    .{ "deleteWordBackward:", "wordleft", "prev_word", true },
    .{ "deleteWordForward:", "wordright", "next_word", false },
    .{ "deleteToBeginningOfLine:", "home", "line_start", true },
    .{ "deleteToEndOfLine:", "end", "line_end", false },
};

fn selector(a: std.mem.Allocator, c: Class, sel: []const u8) !?[]const u8 {
    const w = if (c == .text) "::ztk::priv::text" else "::ztk::priv::entry";
    if (sel.len == 0 or std.mem.eql(u8, sel, "noop:")) return "break";
    if (std.mem.eql(u8, sel, "deleteBackward:")) return try std.fmt.allocPrint(a, "{s} backspace %W", .{w});
    if (std.mem.eql(u8, sel, "deleteForward:")) return try std.fmt.allocPrint(a, "{s} delete %W", .{w});
    if (std.mem.eql(u8, sel, "selectAll:")) return "event generate %W <<SelectAll>>";
    if (std.mem.eql(u8, sel, "cut:")) return "event generate %W <<Cut>>";
    if (std.mem.eql(u8, sel, "copy:")) return "event generate %W <<Copy>>";
    if (std.mem.eql(u8, sel, "paste:")) return "event generate %W <<Paste>>";
    if (std.mem.eql(u8, sel, "undo:")) return "event generate %W <<Undo>>";
    if (std.mem.eql(u8, sel, "redo:")) return "event generate %W <<Redo>>";
    for (delete_names) |d| {
        if (!std.mem.eql(u8, sel, d[0])) continue;
        const kind = if (c == .text) d[1] else d[2];
        const op = if (d[3]) "backspace" else "delete";
        if (c == .text) {
            // Control-k deletes the newline at the end of a line.
            const cond = if (std.mem.eql(u8, d[0], "deleteToEndOfLine:"))
                "[%W tag ranges sel] eq \"\" && [%W compare insert != {insert lineend}]"
            else
                "[%W tag ranges sel] eq \"\"";
            return try std.fmt.allocPrint(a, "if {{{s}}} {{%W mark set tk::anchor1 insert; {s} move %W {s} 1}}; {s} {s} %W", .{ cond, w, kind, w, op });
        }
        return try std.fmt.allocPrint(a, "if {{![%W selection present]}} {{%W selection from insert; {s} move %W {s} 1}}; {s} {s} %W", .{ w, kind, w, op });
    }
    if (std.mem.startsWith(u8, sel, "move") and sel[sel.len - 1] == ':') {
        var stem = sel[4 .. sel.len - 1];
        var ext: u8 = '0';
        if (std.mem.endsWith(u8, stem, "AndModifySelection")) {
            stem = stem[0 .. stem.len - "AndModifySelection".len];
            ext = '1';
        }
        for (move_names) |m| {
            if (!std.mem.eql(u8, stem, m[0])) continue;
            const kind = if (c == .text) m[1] else m[2];
            return try std.fmt.allocPrint(a, "{s} move %W {s} {c}", .{ w, kind, ext });
        }
    }
    return null;
}

/// The `bind` lines for Text and Entry of a dict text. A bad text gives
/// an empty script.
pub fn script(alloc: std.mem.Allocator, text: []const u8) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var p: Parser = .{ .s = text, .a = a };
    p.dict() catch return alloc.alloc(u8, 0);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    for (p.list.items) |e| {
        const ev = (try event(a, e.key)) orelse continue;
        for ([_]Class{ .text, .entry }) |c| {
            var body: std.ArrayList(u8) = .empty;
            var ok = e.sels.len > 0;
            for (e.sels) |s| {
                const part = (try selector(a, c, s)) orelse {
                    ok = false;
                    break;
                };
                if (body.items.len > 0) try body.appendSlice(a, "; ");
                try body.appendSlice(a, part);
            }
            if (!ok) continue;
            const class = if (c == .text) "Text" else "Entry";
            const line = try std.fmt.allocPrint(a, "bind {s} {s} {{{s}}}\n", .{ class, ev, body.items });
            try out.appendSlice(alloc, line);
        }
    }
    return out.toOwnedSlice(alloc);
}

/// Reads the dict of the user and binds its keys, in the macOS look. It
/// does nothing in the tests, with no file, or with a file that is too big.
pub fn load(app: *App) void {
    // Only a program on macOS reads the file: a browser has no home folder.
    if (builtin.is_test or builtin.os.tag != .macos) return;
    const look = app.platform.nativeLook() orelse "";
    if (!std.mem.eql(u8, look, "macos")) return;
    const io = app.io orelse return;
    const home = std.c.getenv("HOME") orelse return;
    var arena = std.heap.ArenaAllocator.init(app.gpa);
    defer arena.deinit();
    const path = std.fmt.allocPrint(arena.allocator(), "{s}/Library/KeyBindings/DefaultKeyBinding.dict", .{std.mem.span(home)}) catch return;
    const text = std.Io.Dir.cwd().readFileAlloc(io, path, arena.allocator(), .limited(max_size)) catch return;
    const s = script(app.gpa, text) catch return;
    defer app.gpa.free(s);
    if (s.len > 0) _ = app.it.eval(s) catch {};
}
