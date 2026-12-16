//! The spell check of macOS for `-spellcheck` (ztk#1075), with the
//! shared NSSpellChecker of AppKit, as the text fields of Cocoa use it.
//!
//! `check` walks the text with checkSpellingOfString:startingAt:..., which
//! gives the next misspelled word as a range of UTF-16 units, and turns
//! each range into UTF-8 bytes. `suggest` gives the guesses of the
//! checker, at most 5. `correct` gives its automatic correction of a word. `learn` adds a word to the dictionary of the user,
//! or ignores it in the one document of the app, for the session. An
//! empty language is the automatic language of the checker.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const plat = @import("../platform.zig");

const Id = objc.Id;
const NSRange = extern struct { location: usize, length: usize };

var doc_tag: isize = 0;

fn checker() ?Id {
    const cls = objc.class("NSSpellChecker") orelse return null;
    return objc.call(fn (objc.Class, objc.Sel) callconv(.c) ?Id, cls, "sharedSpellChecker", .{});
}

fn tag(c: Id) isize {
    if (doc_tag == 0) doc_tag = objc.call(fn (objc.Class, objc.Sel) callconv(.c) isize, objc.class("NSSpellChecker").?, "uniqueSpellDocumentTag", .{});
    _ = c;
    return doc_tag;
}

fn language(lang: []const u8) ?Id {
    if (lang.len == 0) return null;
    // The checker names a language with an underscore, as en_US.
    var buf: [32]u8 = undefined;
    if (lang.len > buf.len) return null;
    for (lang, 0..) |ch, i| buf[i] = if (ch == '-') '_' else ch;
    return objc.tempString(buf[0..lang.len]);
}

/// The byte of `text` at `units` UTF-16 units from its start.
fn byteAt(text: []const u8, units: usize) usize {
    var u: usize = 0;
    var i: usize = 0;
    while (i < text.len and u < units) {
        const n = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
        u += if (n == 4) 2 else 1;
        i += @min(n, text.len - i);
    }
    return i;
}

pub fn check(lang: []const u8, text: []const u8, out: *std.ArrayListUnmanaged(plat.SpellRange), gpa: std.mem.Allocator) void {
    const c = checker() orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    const s = objc.tempString(text);
    const len = objc.call(fn (Id, objc.Sel) callconv(.c) usize, s, "length", .{});
    const t = tag(c);
    var at: usize = 0;
    while (at < len) {
        var count: isize = 0;
        const r = objc.call(fn (Id, objc.Sel, Id, isize, ?Id, bool, isize, *isize) callconv(.c) NSRange, c, "checkSpellingOfString:startingAt:language:wrap:inSpellDocumentWithTag:wordCount:", .{ s, @as(isize, @intCast(at)), language(lang), false, t, &count });
        if (r.length == 0 or r.location == std.math.maxInt(isize) or r.location < at) break;
        const start = byteAt(text, r.location);
        const end = byteAt(text, r.location + r.length);
        out.append(gpa, .{ .start = @intCast(start), .len = @intCast(end - start) }) catch return;
        at = r.location + r.length;
    }
}

pub fn suggest(lang: []const u8, word: []const u8, gpa: std.mem.Allocator) [][]u8 {
    const c = checker() orelse return &.{};
    const pool = objc.Pool.push();
    defer pool.pop();
    const s = objc.tempString(word);
    const len = objc.call(fn (Id, objc.Sel) callconv(.c) usize, s, "length", .{});
    const list = objc.call(fn (Id, objc.Sel, NSRange, Id, ?Id, isize) callconv(.c) ?Id, c, "guessesForWordRange:inString:language:inSpellDocumentWithTag:", .{ NSRange{ .location = 0, .length = len }, s, language(lang), tag(c) }) orelse return &.{};
    const n = @min(objc.call(fn (Id, objc.Sel) callconv(.c) usize, list, "count", .{}), 5);
    var out: std.ArrayListUnmanaged([]u8) = .empty;
    for (0..n) |i| {
        const g = objc.call(fn (Id, objc.Sel, usize) callconv(.c) Id, list, "objectAtIndex:", .{i});
        const copy = gpa.dupe(u8, objc.utf8(g)) catch break;
        out.append(gpa, copy) catch {
            gpa.free(copy);
            break;
        };
    }
    return out.toOwnedSlice(gpa) catch &.{};
}

/// The automatic correction of the checker for `word`, or null.
pub fn correct(lang: []const u8, word: []const u8, gpa: std.mem.Allocator) ?[]u8 {
    const c = checker() orelse return null;
    const pool = objc.Pool.push();
    defer pool.pop();
    const s = objc.tempString(word);
    const len = objc.call(fn (Id, objc.Sel) callconv(.c) usize, s, "length", .{});
    const r = objc.call(fn (Id, objc.Sel, NSRange, Id, ?Id, isize) callconv(.c) ?Id, c, "correctionForWordRange:inString:language:inSpellDocumentWithTag:", .{ NSRange{ .location = 0, .length = len }, s, language(lang), tag(c) }) orelse return null;
    return gpa.dupe(u8, objc.utf8(r)) catch null;
}

pub fn learn(word: []const u8, add: bool) void {
    const c = checker() orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    const s = objc.tempString(word);
    if (add) {
        objc.send(c, "learnWord:", .{s});
    } else {
        objc.call(fn (Id, objc.Sel, Id, isize) callconv(.c) void, c, "ignoreWord:inSpellDocumentWithTag:", .{ s, tag(c) });
    }
}
