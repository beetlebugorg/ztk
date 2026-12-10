//! Tests of the text store of the Text Services Framework. A fake sink
//! in Zig stands in for TSF: it grants the locks and runs, in each
//! lock, the calls that an input method makes. The tests call the store
//! through its COM tables, so the slots and the calling convention are
//! the ones that TSF uses. The last test makes the thread manager of
//! Windows, and prints SKIP when the session has no TSF.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const com = @import("../sys/com.zig");
const tsf = @import("../platform/tsf.zig");
const textdoc = @import("../platform/textdoc.zig");
const t = std.testing;

const HRESULT = com.HRESULT;
const call = com.call;

const Sink = struct {
    vt: *const [11]*const anyopaque = &table,
    store: ?*tsf.Store = null,
    script: ?*const fn (s: *anyopaque) void = null,
    text_changes: u32 = 0,
    layout_changes: u32 = 0,

    fn of(this: *anyopaque) *Sink {
        const p: *@FieldType(Sink, "vt") = @ptrCast(@alignCast(this));
        return @fieldParentPtr("vt", p);
    }
    fn query(this: *anyopaque, _: *const com.GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
        out.* = this;
        return 0;
    }
    fn ref(_: *anyopaque) callconv(.winapi) u32 {
        return 1;
    }
    fn textChange(this: *anyopaque, _: u32, _: *const tsf.TS_TEXTCHANGE) callconv(.winapi) HRESULT {
        of(this).text_changes += 1;
        return 0;
    }
    fn layoutChange(this: *anyopaque, _: i32, _: u32) callconv(.winapi) HRESULT {
        of(this).layout_changes += 1;
        return 0;
    }
    fn ok() callconv(.winapi) HRESULT {
        return 0;
    }
    fn lockGranted(this: *anyopaque, _: u32) callconv(.winapi) HRESULT {
        const k = of(this);
        if (k.script) |f| f(k.store.?.unknown());
        return 0;
    }
    const table = [11]*const anyopaque{
        @ptrCast(&query), @ptrCast(&ref), @ptrCast(&ref),
        @ptrCast(&textChange), @ptrCast(&ok), // OnSelectionChange
        @ptrCast(&layoutChange), @ptrCast(&ok), // OnStatusChange
        @ptrCast(&ok), // OnAttrsChange
        @ptrCast(&lockGranted),
        @ptrCast(&ok),
        @ptrCast(&ok),
    };
};

const Seen = struct {
    /// The actions of the store in the form `commit(t) preedit(t,c) delete(n) move(n)`.
    log: std.ArrayListUnmanaged(u8) = .empty,
    commits: u32 = 0,

    fn deinit(s: *Seen) void {
        s.log.deinit(t.allocator);
    }
    fn owner(s: *Seen) tsf.Owner {
        return .{ .ctx = s, .emit = onEmit };
    }
    fn onEmit(ctx: *anyopaque, actions: []const textdoc.Action) void {
        const s: *Seen = @ptrCast(@alignCast(ctx));
        for (actions) |a| {
            if (s.log.items.len > 0) s.log.append(t.allocator, ' ') catch {};
            switch (a) {
                .commit => |x| {
                    s.commits += 1;
                    s.log.print(t.allocator, "commit({s})", .{x}) catch {};
                },
                .preedit => |p| s.log.print(t.allocator, "preedit({s},{d})", .{ p.text, p.caret }) catch {},
                .delete => |n| s.log.print(t.allocator, "delete({d})", .{n}) catch {},
                .move => |n| s.log.print(t.allocator, "move({d})", .{n}) catch {},
            }
        }
    }
    /// Checks the log since the last check.
    fn expect(s: *Seen, want: []const u8) !void {
        defer s.log.clearRetainingCapacity();
        try t.expectEqualStrings(want, s.log.items);
    }
};

const u16s = std.unicode.utf8ToUtf16LeStringLiteral;

// Slots of ITextStoreACP2 and ITfContextOwnerCompositionSink.
const advise = 3;
const request_lock = 5;
const get_selection = 8;
const get_text = 10;
const set_text = 11;
const insert_at_selection = 16;
const start_composition = 3;
const end_composition = 5;

fn startAndType(store: *anyopaque) void {
    const s: *tsf.Store = @fieldParentPtr("acp", @as(*@FieldType(tsf.Store, "acp"), @ptrCast(@alignCast(store))));
    var ok: c_int = 0;
    _ = call(HRESULT, s.compositionSink(), start_composition, .{ @as(?*anyopaque, null), &ok });
    const text = u16s("\u{306B}");
    var a: i32 = 0;
    var b: i32 = 0;
    var change: tsf.TS_TEXTCHANGE = undefined;
    _ = call(HRESULT, store, insert_at_selection, .{ @as(u32, 0), @as([*]const u16, text), @as(u32, text.len), &a, &b, &change });
}

fn convertAndEnd(store: *anyopaque) void {
    const s: *tsf.Store = @fieldParentPtr("acp", @as(*@FieldType(tsf.Store, "acp"), @ptrCast(@alignCast(store))));
    const text = u16s("\u{65E5}\u{672C}");
    var change: tsf.TS_TEXTCHANGE = undefined;
    _ = call(HRESULT, store, set_text, .{ @as(u32, 0), @as(i32, 0), @as(i32, 1), @as([*]const u16, text), @as(u32, text.len), &change });
    _ = call(HRESULT, s.compositionSink(), end_composition, .{@as(?*anyopaque, null)});
}

fn typeWithNoComposition(store: *anyopaque) void {
    const text = u16s("\u{2014}");
    var change: tsf.TS_TEXTCHANGE = undefined;
    _ = call(HRESULT, store, insert_at_selection, .{ @as(u32, 0), @as([*]const u16, text), @as(u32, text.len), @as(?*i32, null), @as(?*i32, null), &change });
}

test "tsf: a composition gives a preedit and then a commit" {
    var seen: Seen = .{};
    defer seen.deinit();
    const store = try tsf.Store.init(t.allocator, seen.owner());
    defer store.deinit();
    var sink: Sink = .{ .store = store };
    const unk = store.unknown();
    try t.expectEqual(@as(HRESULT, 0), call(HRESULT, unk, advise, .{ &tsf.IID_ITextStoreACPSink, @as(*anyopaque, @ptrCast(&sink.vt)), @as(u32, 0) }));

    // Outside a lock, a read fails.
    var buf: [8]u16 = undefined;
    var got: u32 = 0;
    var runs_got: u32 = 0;
    var next: i32 = 0;
    try t.expect(call(HRESULT, unk, get_text, .{ @as(i32, 0), @as(i32, -1), @as(?[*]u16, &buf), @as(u32, 8), &got, @as(?*anyopaque, null), @as(u32, 0), &runs_got, &next }) < 0);

    var session: HRESULT = 0;
    sink.script = startAndType;
    try t.expectEqual(@as(HRESULT, 0), call(HRESULT, unk, request_lock, .{ tsf.TS_LF_READWRITE | tsf.TS_LF_SYNC, &session }));
    try seen.expect("preedit(\u{306B},3)");

    sink.script = convertAndEnd;
    _ = call(HRESULT, unk, request_lock, .{ tsf.TS_LF_READWRITE | tsf.TS_LF_SYNC, &session });
    try seen.expect("preedit(,0) commit(\u{65E5}\u{672C})");
    // The store keeps the text, as the widget has it now.
    try t.expectEqual(@as(u32, 0), sink.text_changes);

    sink.script = typeWithNoComposition;
    _ = call(HRESULT, unk, request_lock, .{ tsf.TS_LF_READWRITE | tsf.TS_LF_SYNC, &session });
    try seen.expect("commit(\u{2014})");
    try t.expectEqual(@as(u32, 2), seen.commits);
    // The text of the widget agrees: the sink hears of no change.
    try store.setContext("\u{65E5}\u{672C}\u{2014}", "");
    try t.expectEqual(@as(u32, 0), sink.text_changes);
}

const set_selection = 9;
const update_composition = 4;

fn storeOf(p: *anyopaque) *tsf.Store {
    return @fieldParentPtr("acp", @as(*@FieldType(tsf.Store, "acp"), @ptrCast(@alignCast(p))));
}

fn setText(store: *anyopaque, a: i32, b: i32, text: []const u16) void {
    var change: tsf.TS_TEXTCHANGE = undefined;
    _ = call(HRESULT, store, set_text, .{ @as(u32, 0), a, b, @as([*]const u16, text.ptr), @as(u32, @intCast(text.len)), &change });
}

fn insertText(store: *anyopaque, text: []const u16) void {
    var change: tsf.TS_TEXTCHANGE = undefined;
    _ = call(HRESULT, store, insert_at_selection, .{ @as(u32, 0), @as([*]const u16, text.ptr), @as(u32, @intCast(text.len)), @as(?*i32, null), @as(?*i32, null), &change });
}

fn setSelection(store: *anyopaque, a: i32, b: i32) void {
    const sel = [1]tsf.TS_SELECTION_ACP{.{ .acpStart = a, .acpEnd = b }};
    _ = call(HRESULT, store, set_selection, .{ @as(u32, 1), @as([*]const tsf.TS_SELECTION_ACP, &sel) });
}

fn startComposition(store: *anyopaque, view: ?*anyopaque) void {
    var ok: c_int = 0;
    _ = call(HRESULT, storeOf(store).compositionSink(), start_composition, .{ view, &ok });
}

fn endComposition(store: *anyopaque) void {
    _ = call(HRESULT, storeOf(store).compositionSink(), end_composition, .{@as(?*anyopaque, null)});
}

/// The whole document, read in a lock as an input method reads it.
fn readAll(store: *anyopaque) void {
    var runs_got: u32 = 0;
    var next: i32 = 0;
    _ = call(HRESULT, store, get_text, .{ @as(i32, 0), @as(i32, -1), @as(?[*]u16, &read_buf), @as(u32, read_buf.len), &read_len, @as(?*anyopaque, null), @as(u32, 0), &runs_got, &next });
    readSelection(store);
}
var read_buf: [64]u16 = undefined;
var read_len: u32 = 0;

fn expectRead(store: *tsf.Store, sink: *Sink, want: []const u16, caret: i32) !void {
    sink.script = readAll;
    var session: HRESULT = 0;
    _ = call(HRESULT, store.unknown(), request_lock, .{ tsf.TS_LF_READ | tsf.TS_LF_SYNC, &session });
    try t.expectEqualSlices(u16, want, read_buf[0..read_len]);
    try t.expectEqual(caret, read_sel.acpStart);
}

fn lock(store: *tsf.Store, sink: *Sink, script: *const fn (s: *anyopaque) void) void {
    sink.script = script;
    var session: HRESULT = 0;
    _ = call(HRESULT, store.unknown(), request_lock, .{ tsf.TS_LF_READWRITE | tsf.TS_LF_SYNC, &session });
}

fn open(seen: *Seen, sink: *Sink) !*tsf.Store {
    const store = try tsf.Store.init(t.allocator, seen.owner());
    sink.store = store;
    _ = call(HRESULT, store.unknown(), advise, .{ &tsf.IID_ITextStoreACPSink, @as(*anyopaque, @ptrCast(&sink.vt)), @as(u32, 0) });
    return store;
}

test "tsf: the input method reads the text around the cursor and corrects a word" {
    var seen: Seen = .{};
    defer seen.deinit();
    var sink: Sink = .{};
    const store = try open(&seen, &sink);
    defer store.deinit();
    try store.setContext("I saw teh ", "end");
    try t.expectEqual(@as(u32, 1), sink.text_changes);
    try expectRead(store, &sink, u16s("I saw teh end"), 10);
    // "teh" is [6, 9): only "eh" changes, and the cursor at 10 stays after the space.
    lock(store, &sink, struct {
        fn run(s: *anyopaque) void {
            setText(s, 6, 9, u16s("the"));
            setSelection(s, 10, 10);
        }
    }.run);
    try seen.expect("move(-1) delete(2) commit(he) move(1)");
    // The widget catches up: the same text, no news for the sink.
    try store.setContext("I saw the ", "end");
    try t.expectEqual(@as(u32, 1), sink.text_changes);
    // A move of the cursor by the input method.
    lock(store, &sink, struct {
        fn run(s: *anyopaque) void {
            setSelection(s, 2, 2);
        }
    }.run);
    try seen.expect("move(-8)");
}

test "tsf: a composition between the text of the widget" {
    var seen: Seen = .{};
    defer seen.deinit();
    var sink: Sink = .{};
    const store = try open(&seen, &sink);
    defer store.deinit();
    try store.setContext("x", "y");
    lock(store, &sink, struct {
        fn run(s: *anyopaque) void {
            startComposition(s, null);
            insertText(s, u16s("\u{306B}"));
        }
    }.run);
    try seen.expect("preedit(\u{306B},3)");
    try expectRead(store, &sink, u16s("x\u{306B}y"), 2);
    // The widget changes during the composition: the composition stays at its cursor.
    try store.setContext("ax", "y");
    try t.expectEqual(@as(u32, 2), sink.text_changes);
    try expectRead(store, &sink, u16s("ax\u{306B}y"), 3);
    lock(store, &sink, struct {
        fn run(s: *anyopaque) void {
            setText(s, 2, 3, u16s("\u{65E5}"));
            endComposition(s);
        }
    }.run);
    try seen.expect("preedit(,0) commit(\u{65E5})");
    try expectRead(store, &sink, u16s("ax\u{65E5}y"), 3);
}

test "tsf: a character outside the BMP is one character" {
    var seen: Seen = .{};
    defer seen.deinit();
    var sink: Sink = .{};
    const store = try open(&seen, &sink);
    defer store.deinit();
    try store.setContext("a\u{1F600}", "\u{1F600}b");
    lock(store, &sink, struct {
        fn run(s: *anyopaque) void {
            setText(s, 1, 3, &.{});
        }
    }.run);
    try seen.expect("delete(1)");
    lock(store, &sink, struct {
        fn run(s: *anyopaque) void {
            setSelection(s, 3, 3);
        }
    }.run);
    try seen.expect("move(1)");
}

/// A composition view and its range, as TSF gives them: the range has
/// `ITfRangeACP` with the extent of `extent`.
const FakeRange = struct {
    vt: *const [27]*const anyopaque = &table,
    fn query(this: *anyopaque, _: *const com.GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
        out.* = this;
        return 0;
    }
    fn ref(_: *anyopaque) callconv(.winapi) u32 {
        return 1;
    }
    fn getExtent(_: *anyopaque, start: *i32, count: *i32) callconv(.winapi) HRESULT {
        start.* = extent[0];
        count.* = extent[1] - extent[0];
        return 0;
    }
    fn getRange(_: *anyopaque, out: *?*anyopaque) callconv(.winapi) HRESULT {
        out.* = @ptrCast(&range.vt);
        return 0;
    }
    fn notImpl() callconv(.winapi) HRESULT {
        return @bitCast(@as(u32, 0x80004001));
    }
    const table = blk: {
        var v: [27]*const anyopaque = @splat(@ptrCast(&notImpl));
        v[0] = @ptrCast(&query);
        v[1] = @ptrCast(&ref);
        v[2] = @ptrCast(&ref);
        v[25] = @ptrCast(&getExtent);
        break :blk v;
    };
    const view_table = [5]*const anyopaque{ @ptrCast(&query), @ptrCast(&ref), @ptrCast(&ref), @ptrCast(&notImpl), @ptrCast(&getRange) };
    var range: FakeRange = .{};
    var view: struct { vt: *const [5]*const anyopaque = &view_table } = .{};
    var extent: [2]i32 = .{ 0, 0 };
};

test "tsf: a composition over the text of the widget gets the range of its view" {
    var seen: Seen = .{};
    defer seen.deinit();
    var sink: Sink = .{};
    const store = try open(&seen, &sink);
    defer store.deinit();
    try store.setContext("abcdef", "");
    // A reconversion of "cd": the composition starts over [2, 4).
    FakeRange.extent = .{ 2, 4 };
    lock(store, &sink, struct {
        fn run(s: *anyopaque) void {
            startComposition(s, @ptrCast(&FakeRange.view.vt));
        }
    }.run);
    try seen.expect("move(-2) delete(2) preedit(cd,2)");
    FakeRange.extent = .{ 2, 3 };
    lock(store, &sink, struct {
        fn run(s: *anyopaque) void {
            setText(s, 2, 4, u16s("\u{5B57}"));
            _ = call(HRESULT, storeOf(s).compositionSink(), update_composition, .{ @as(?*anyopaque, @ptrCast(&FakeRange.view.vt)), @as(?*anyopaque, @ptrCast(&FakeRange.range.vt)) });
            endComposition(s);
        }
    }.run);
    try seen.expect("preedit(,0) commit(\u{5B57})");
    try expectRead(store, &sink, u16s("ab\u{5B57}ef"), 3);
}

fn readSelection(store: *anyopaque) void {
    var sel: [1]tsf.TS_SELECTION_ACP = undefined;
    var fetched: u32 = 0;
    _ = call(HRESULT, store, get_selection, .{ @as(u32, 0xffffffff), @as(u32, 1), @as([*]tsf.TS_SELECTION_ACP, &sel), &fetched });
    read_sel = sel[0];
}
var read_sel: tsf.TS_SELECTION_ACP = undefined;

test "tsf: a second lock in a session waits, and a sync one fails" {
    var seen: Seen = .{};
    defer seen.deinit();
    const store = try tsf.Store.init(t.allocator, seen.owner());
    defer store.deinit();
    var sink: Sink = .{ .store = store };
    const unk = store.unknown();
    _ = call(HRESULT, unk, advise, .{ &tsf.IID_ITextStoreACPSink, @as(*anyopaque, @ptrCast(&sink.vt)), @as(u32, 0) });
    const nested = struct {
        fn run(s: *anyopaque) void {
            calls += 1;
            // The waiting lock runs the script again, which then makes no request.
            if (calls > 1) return;
            var hr: HRESULT = 0;
            _ = call(HRESULT, s, request_lock, .{ tsf.TS_LF_READ | tsf.TS_LF_SYNC, &hr });
            sync_result = hr;
            _ = call(HRESULT, s, request_lock, .{ tsf.TS_LF_READ, &hr });
            async_result = hr;
        }
        var calls: u32 = 0;
        var sync_result: HRESULT = 0;
        var async_result: HRESULT = 0;
    };
    sink.script = nested.run;
    var session: HRESULT = 0;
    _ = call(HRESULT, unk, request_lock, .{ tsf.TS_LF_READWRITE, &session });
    try t.expect(nested.sync_result < 0);
    try t.expectEqual(@as(HRESULT, 0x00040300), nested.async_result);
    try t.expectEqual(@as(u32, 2), nested.calls);
    // The waiting lock ran after the first one, with the same script.
    sink.script = readSelection;
    _ = call(HRESULT, unk, request_lock, .{ tsf.TS_LF_READ | tsf.TS_LF_SYNC, &session });
    try t.expectEqual(@as(i32, 0), read_sel.acpStart);
}

test "tsf: the text rectangle is the box of the caret, or the widget with none" {
    var seen: Seen = .{};
    defer seen.deinit();
    const store = try tsf.Store.init(t.allocator, seen.owner());
    defer store.deinit();
    var sink: Sink = .{ .store = store };
    const unk = store.unknown();
    _ = call(HRESULT, unk, advise, .{ &tsf.IID_ITextStoreACPSink, @as(*anyopaque, @ptrCast(&sink.vt)), @as(u32, 0) });
    // No window: the screen is the client area at 0, 0, at a scale of 2.
    store.scale = 2;
    store.rect = .{ .x = 10, .y = 20, .w = 200, .h = 80 };
    const get_text_ext = 26;
    var rc: @import("../platform/win32.zig").RECT = .{};
    var clipped: c_int = 1;
    _ = call(HRESULT, unk, get_text_ext, .{ @as(u32, 0), @as(i32, 0), @as(i32, 0), &rc, &clipped });
    try t.expectEqual(@as(i32, 20), rc.left);
    try t.expectEqual(@as(i32, 200), rc.bottom);
    try t.expectEqual(@as(c_int, 0), clipped);
    // The caret on the third line: the candidate window goes below it.
    store.setCaret(.{ .x = 40, .y = 56, .w = 0, .h = 16 });
    try t.expectEqual(@as(u32, 1), sink.layout_changes);
    _ = call(HRESULT, unk, get_text_ext, .{ @as(u32, 0), @as(i32, 0), @as(i32, 0), &rc, &clipped });
    try t.expectEqual(@as(i32, 80), rc.left);
    try t.expectEqual(@as(i32, 81), rc.right);
    try t.expectEqual(@as(i32, 112), rc.top);
    try t.expectEqual(@as(i32, 144), rc.bottom);
    // The same box again leaves the count of layout changes at one.
    store.setCaret(.{ .x = 40, .y = 56, .w = 0, .h = 16 });
    try t.expectEqual(@as(u32, 1), sink.layout_changes);
    // A cursor out of view: the widget again.
    store.setCaret(.{});
    try t.expectEqual(@as(u32, 2), sink.layout_changes);
    _ = call(HRESULT, unk, get_text_ext, .{ @as(u32, 0), @as(i32, 0), @as(i32, 0), &rc, &clipped });
    try t.expectEqual(@as(i32, 20), rc.left);
}

test "tsf: the thread manager of Windows activates and accepts a store" {
    if (!(t.environ.contains(t.allocator, "ZTK_TEST_WINDOWS") catch false)) {
        return tst.skip("set ZTK_TEST_WINDOWS=1 to run the TSF test", .{});
    }
    var mgr = tsf.Tsf.init() catch |e| {
        return tst.skip("no TSF in this session ({s})", .{@errorName(e)});
    };
    defer mgr.deinit();
    var seen: Seen = .{};
    defer seen.deinit();
    const store = try tsf.Store.init(t.allocator, seen.owner());
    defer store.deinit();
    try mgr.attach(store);
    // TSF gave the store its sink when the context took the store.
    try t.expect(store.sink != null);
    try t.expect(store.doc != null);
    mgr.detach(store);
    try t.expect(store.doc == null);
}
