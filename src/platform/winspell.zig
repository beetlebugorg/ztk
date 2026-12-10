//! Spell check on Windows with the Spell Checking API of Windows 8 and
//! later (`spellcheck.h`, ztk#1080): the factory makes a checker for each
//! language tag, and the checker gives the misspelled words of a text,
//! the suggestions for a word, and adds a word to the dictionary of the
//! user or ignores it for the session. The API counts in UTF-16 units,
//! and ztk in UTF-8 bytes, so the ranges go through `byteRanges`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const com = @import("../sys/com.zig");
const plat = @import("platform.zig");

const HRESULT = com.HRESULT;
const GUID = com.GUID;
const call = com.call;

const CLSID_SpellCheckerFactory = GUID.parse("7AB36653-1796-484B-BDFA-E74F1DB7C1DC");
const IID_ISpellCheckerFactory = GUID.parse("8E018A9D-2415-4677-BF08-794EA61F94BB");

// The slots of the methods that ztk calls, after the 3 of IUnknown, in
// the order of spellcheck.h and objidl.h.
const slot = struct {
    const factory_is_supported = 4;
    const factory_create = 5;
    const checker_check = 4;
    const checker_suggest = 5;
    const checker_add = 6;
    const checker_ignore = 7;
    const error_start = 3;
    const error_length = 4;
    const enum_next = 3;
};

extern "ole32" fn CoInitializeEx(reserved: ?*anyopaque, flags: u32) callconv(.winapi) HRESULT;
extern "ole32" fn CoCreateInstance(clsid: *const GUID, outer: ?*anyopaque, ctx: u32, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT;
extern "ole32" fn CoUninitialize() callconv(.winapi) void;
extern "ole32" fn CoTaskMemFree(p: ?*anyopaque) callconv(.winapi) void;
extern "kernel32" fn GetUserDefaultLocaleName(name: [*]u16, len: c_int) callconv(.winapi) c_int;

/// The most suggestions for a word.
pub const max_suggestions = 5;

pub const Spell = struct {
    gpa: std.mem.Allocator,
    factory: ?*anyopaque = null,
    /// A checker for each language tag, or null for a tag with no
    /// dictionary.
    checkers: std.StringHashMapUnmanaged(?*anyopaque) = .empty,
    /// No COM or no factory: each call gives no result.
    broken: bool = false,
    /// `CoInitializeEx` succeeded (S_OK or S_FALSE), so `deinit` calls
    /// `CoUninitialize` once.
    com_init: bool = false,

    pub fn deinit(s: *Spell) void {
        var it = s.checkers.iterator();
        while (it.next()) |e| {
            s.gpa.free(e.key_ptr.*);
            if (e.value_ptr.*) |c| com.release(c);
        }
        s.checkers.deinit(s.gpa);
        if (s.factory) |f| com.release(f);
        if (s.com_init) CoUninitialize();
        s.* = .{ .gpa = s.gpa };
    }

    fn factoryOf(s: *Spell) ?*anyopaque {
        if (s.factory) |f| return f;
        if (s.broken) return null;
        // COINIT_APARTMENTTHREADED. S_FALSE and RPC_E_CHANGED_MODE mean
        // that COM is there on this thread. Each success counts, and
        // RPC_E_CHANGED_MODE needs no CoUninitialize.
        s.com_init = CoInitializeEx(null, 0x2) >= 0;
        var f: ?*anyopaque = null;
        if (CoCreateInstance(&CLSID_SpellCheckerFactory, null, 0x1, &IID_ISpellCheckerFactory, &f) < 0 or f == null) {
            s.broken = true;
            return null;
        }
        s.factory = f;
        return f;
    }

    /// The checker of `lang`, a tag such as `en-US`; empty is the locale
    /// of the user. A tag with no dictionary tries its language alone
    /// (`de` for `de-AT`).
    fn checkerOf(s: *Spell, lang: []const u8) ?*anyopaque {
        var user_buf: [85]u8 = undefined;
        const tag = if (lang.len > 0) lang else userTag(&user_buf) orelse return null;
        if (s.checkers.get(tag)) |c| return c;
        const f = s.factoryOf() orelse return null;
        const c = create(f, tag) orelse if (std.mem.indexOfScalar(u8, tag, '-')) |k| create(f, tag[0..k]) else null;
        const key = s.gpa.dupe(u8, tag) catch {
            if (c) |p| com.release(p);
            return null;
        };
        s.checkers.put(s.gpa, key, c) catch {
            s.gpa.free(key);
            if (c) |p| com.release(p);
            return null;
        };
        return c;
    }

    /// Adds the misspelled words of `text` to `out`, as UTF-8 byte ranges.
    pub fn check(s: *Spell, lang: []const u8, text: []const u8, out: *std.ArrayListUnmanaged(plat.SpellRange)) void {
        const c = s.checkerOf(lang) orelse return;
        const wide = std.unicode.utf8ToUtf16LeAllocZ(s.gpa, text) catch return;
        defer s.gpa.free(wide);
        var errs: ?*anyopaque = null;
        if (call(HRESULT, c, slot.checker_check, .{ wide.ptr, &errs }) < 0) return;
        const e = errs orelse return;
        defer com.release(e);
        var units: std.ArrayListUnmanaged(plat.SpellRange) = .empty;
        defer units.deinit(s.gpa);
        while (true) {
            var one: ?*anyopaque = null;
            // S_FALSE (1): no more errors.
            if (call(HRESULT, e, slot.enum_next, .{&one}) != 0) break;
            const err = one orelse break;
            defer com.release(err);
            var start: u32 = 0;
            var len: u32 = 0;
            if (call(HRESULT, err, slot.error_start, .{&start}) < 0) continue;
            if (call(HRESULT, err, slot.error_length, .{&len}) < 0) continue;
            units.append(s.gpa, .{ .start = start, .len = len }) catch return;
        }
        byteRanges(wide, units.items, out, s.gpa) catch {};
    }

    /// The suggestions for `word`, at most `max_suggestions`, each one
    /// allocated with `gpa`, as the list.
    pub fn suggest(s: *Spell, lang: []const u8, word: []const u8, gpa: std.mem.Allocator) [][]u8 {
        var out: std.ArrayListUnmanaged([]u8) = .empty;
        const c = s.checkerOf(lang) orelse return &.{};
        const wide = std.unicode.utf8ToUtf16LeAllocZ(s.gpa, word) catch return &.{};
        defer s.gpa.free(wide);
        var list: ?*anyopaque = null;
        if (call(HRESULT, c, slot.checker_suggest, .{ wide.ptr, &list }) < 0) return &.{};
        const l = list orelse return &.{};
        defer com.release(l);
        while (out.items.len < max_suggestions) {
            var str: ?[*:0]u16 = null;
            var got: u32 = 0;
            if (call(HRESULT, l, slot.enum_next, .{ @as(u32, 1), &str, &got }) != 0 or got == 0) break;
            const p = str orelse break;
            defer CoTaskMemFree(p);
            const utf8 = std.unicode.utf16LeToUtf8Alloc(gpa, std.mem.span(p)) catch break;
            out.append(gpa, utf8) catch {
                gpa.free(utf8);
                break;
            };
        }
        return out.toOwnedSlice(gpa) catch {
            for (out.items) |x| gpa.free(x);
            out.deinit(gpa);
            return &.{};
        };
    }

    /// Adds `word` to the dictionary of the user (`add`), or ignores it
    /// for this session.
    pub fn learn(s: *Spell, lang: []const u8, word: []const u8, add: bool) void {
        const c = s.checkerOf(lang) orelse return;
        const wide = std.unicode.utf8ToUtf16LeAllocZ(s.gpa, word) catch return;
        defer s.gpa.free(wide);
        if (add) {
            _ = call(HRESULT, c, slot.checker_add, .{wide.ptr});
        } else _ = call(HRESULT, c, slot.checker_ignore, .{wide.ptr});
    }
};

fn create(f: *anyopaque, tag: []const u8) ?*anyopaque {
    var wide: [86]u16 = undefined;
    if (tag.len >= wide.len) return null;
    const n = std.unicode.utf8ToUtf16Le(&wide, tag) catch return null;
    wide[n] = 0;
    var ok: i32 = 0;
    if (call(HRESULT, f, slot.factory_is_supported, .{ @as([*:0]const u16, @ptrCast(&wide)), &ok }) < 0 or ok == 0) return null;
    var c: ?*anyopaque = null;
    if (call(HRESULT, f, slot.factory_create, .{ @as([*:0]const u16, @ptrCast(&wide)), &c }) < 0) return null;
    return c;
}

/// The locale of the user as a language tag, such as `en-US`.
fn userTag(buf: []u8) ?[]const u8 {
    var wide: [85]u16 = undefined;
    const n = GetUserDefaultLocaleName(&wide, wide.len);
    if (n <= 1) return null;
    const len = std.unicode.utf16LeToUtf8(buf, wide[0..@intCast(n - 1)]) catch return null;
    return buf[0..len];
}

/// Turns ranges in UTF-16 units of `wide` into ranges in UTF-8 bytes of
/// the same text, in the same order, and adds them to `out`.
pub fn byteRanges(wide: []const u16, units: []const plat.SpellRange, out: *std.ArrayListUnmanaged(plat.SpellRange), gpa: std.mem.Allocator) !void {
    var unit: usize = 0;
    var byte: usize = 0;
    for (units) |r| {
        const at = r.start;
        const end = @as(usize, r.start) + r.len;
        if (end > wide.len or at < unit) continue;
        byte += utf8Len(wide[unit..at]);
        const len = utf8Len(wide[at..end]);
        try out.append(gpa, .{ .start = @intCast(byte), .len = @intCast(len) });
        byte += len;
        unit = end;
    }
}

/// The count of UTF-8 bytes of UTF-16 units. A lone surrogate counts as
/// the 3 bytes of the replacement character.
fn utf8Len(units: []const u16) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < units.len) : (i += 1) {
        const u = units[i];
        if (u < 0x80) {
            n += 1;
        } else if (u < 0x800) {
            n += 2;
        } else if (u >= 0xD800 and u < 0xDC00 and i + 1 < units.len and units[i + 1] >= 0xDC00 and units[i + 1] < 0xE000) {
            n += 4;
            i += 1;
        } else n += 3;
    }
    return n;
}

test "winspell: ranges in UTF-16 units become ranges in UTF-8 bytes" {
    const gpa = std.testing.allocator;
    // "née 😀 helo": é is 2 bytes and 1 unit, the emoji 4 bytes and 2 units.
    const text = "n\u{e9}e \u{1F600} helo";
    const wide = try std.unicode.utf8ToUtf16LeAlloc(gpa, text);
    defer gpa.free(wide);
    var out: std.ArrayListUnmanaged(plat.SpellRange) = .empty;
    defer out.deinit(gpa);
    // "née" at unit 0, length 3; "helo" at unit 7, length 4.
    try byteRanges(wide, &.{ .{ .start = 0, .len = 3 }, .{ .start = 7, .len = 4 } }, &out, gpa);
    try std.testing.expectEqual(@as(usize, 2), out.items.len);
    try std.testing.expectEqualStrings("n\u{e9}e", text[out.items[0].start..][0..out.items[0].len]);
    try std.testing.expectEqualStrings("helo", text[out.items[1].start..][0..out.items[1].len]);
}
