//! `UITextInput` on the view of a ztk window (ztk#1538). With only
//! `UIKeyInput`, the keyboard of iOS types one key at a time: it turns
//! off swipe typing (QuickPath), autocorrect, and the marked text of an
//! input method, because it cannot read or change the text. With
//! `UITextInput` it reads the text of the focused widget around the
//! insert cursor (the `textContext` of the backend, in `textdoc.zig`) and
//! edits it with `insertText:`, `setMarkedText:selectedRange:`,
//! `unmarkText`, and `replaceRange:withText:`. Each edit gives the
//! actions of the document as events: `commit`, `preedit`,
//! `delete_surrounding`, and `cursor_move`.
//!
//! A position is an instance of a subclass of `UITextPosition` with its
//! offset in UTF-16 units in the Zig data of the instance, and a range a
//! subclass of `UITextRange` with both offsets in it. The geometry
//! methods give the insert cursor of the widget (`textCaret`), so the
//! candidates of an input method show beside it, or the box of the
//! widget (`textInput`) when the cursor is out of view, and no selection
//! rectangles. A change of the text
//! by the app, not by the keyboard, goes to `inputDelegate` with
//! `textWillChange:` and `textDidChange:`, so the keyboard reads again.
//!
//! The backend gives the type `G` with:
//! - `stateOf(view: Id) ?*State`
//! - `emit(view: Id, actions: []const textdoc.Action) void`
//! - `newline(view: Id) void`, the key Return.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const textdoc = @import("../textdoc.zig");

const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

pub const CGPoint = extern struct { x: f64, y: f64 };
pub const CGRect = extern struct { x: f64, y: f64, w: f64, h: f64 };
pub const NSRange = extern struct { location: usize, length: usize };

/// The text input of one view.
pub const State = struct {
    doc: textdoc.Doc,
    /// The `inputDelegate` of UIKit, not retained (a weak property).
    delegate: ?Id = null,
    /// The tokenizer, retained.
    tokenizer: ?Id = null,
    /// The box of the focused widget in points of the view.
    rect: CGRect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    /// The insert cursor in points of the view, with the height of its
    /// line; a height of 0 when it is out of view.
    caret: CGRect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },

    /// The rectangle of the cursor for the keyboard, 2 points wide: the
    /// cursor, or the end of the box of the widget.
    pub fn caretRect(s: *const State) CGRect {
        if (s.caret.h > 0) return .{ .x = s.caret.x, .y = s.caret.y, .w = 2, .h = s.caret.h };
        return .{ .x = s.rect.x + s.rect.w, .y = s.rect.y, .w = 2, .h = s.rect.h };
    }

    pub fn init(gpa: std.mem.Allocator) State {
        return .{ .doc = textdoc.Doc.init(gpa) };
    }

    pub fn deinit(s: *State) void {
        if (s.tokenizer) |k| objc.release(k);
        s.doc.deinit();
    }

    /// The text of the widget around its cursor, from `textContext`. When
    /// the keyboard's copy differed, the keyboard reads it again.
    pub fn setContext(s: *State, view: Id, before: []const u8, after: []const u8) void {
        const del = s.delegate;
        if (del) |d| objc.send(d, "textWillChange:", .{view});
        const changed = s.doc.setContext(before, after) catch false;
        if (del) |d| {
            objc.send(d, "textDidChange:", .{view});
            if (changed) {
                objc.send(d, "selectionWillChange:", .{view});
                objc.send(d, "selectionDidChange:", .{view});
            }
        }
    }
};

// The classes of positions and ranges.

fn positionClass() Class {
    if (objc.class("ZtkTextPosition")) |c| return c;
    return objc.ClassBuilder.begin("UITextPosition", "ZtkTextPosition").?.finish();
}

fn rangeClass() Class {
    if (objc.class("ZtkTextRange")) |c| return c;
    const b = objc.ClassBuilder.begin("UITextRange", "ZtkTextRange").?;
    b.method("start", @ptrCast(&onRangeStart), "@@:");
    b.method("end", @ptrCast(&onRangeEnd), "@@:");
    b.method("isEmpty", @ptrCast(&onRangeEmpty), "B@:");
    return b.finish();
}

fn autorelease(obj: Id) Id {
    return objc.call(fn (Id, Sel) callconv(.c) Id, obj, "autorelease", .{});
}

/// A position at `off`, which the autorelease pool frees.
fn position(off: usize) Id {
    const p = objc.new(positionClass());
    objc.setData(p, @ptrFromInt(off + 1));
    return autorelease(p);
}

fn offsetOf(p: ?Id) usize {
    const pos = p orelse return 0;
    if (objc.call(fn (Id, Sel, Class) callconv(.c) bool, pos, "isKindOfClass:", .{positionClass()}) == false) return 0;
    return @intFromPtr(objc.getData(pos) orelse return 0) - 1;
}

/// A range of `[a, b)`; the offsets are below 2^31.
fn range(a: usize, b: usize) Id {
    const lo = @min(a, b);
    const hi = @max(a, b);
    const r = objc.new(rangeClass());
    objc.setData(r, @ptrFromInt((@as(usize, 1) << 63) | (lo << 31) | hi));
    return autorelease(r);
}

fn rangeOf(r: ?Id) ?[2]usize {
    const obj = r orelse return null;
    if (objc.call(fn (Id, Sel, Class) callconv(.c) bool, obj, "isKindOfClass:", .{rangeClass()}) == false) return null;
    const v = @intFromPtr(objc.getData(obj) orelse return null) & ~(@as(usize, 1) << 63);
    return .{ v >> 31, v & ((@as(usize, 1) << 31) - 1) };
}

fn onRangeStart(r: Id, _: Sel) callconv(.c) Id {
    return position((rangeOf(r) orelse [2]usize{ 0, 0 })[0]);
}

fn onRangeEnd(r: Id, _: Sel) callconv(.c) Id {
    return position((rangeOf(r) orelse [2]usize{ 0, 0 })[1]);
}

fn onRangeEmpty(r: Id, _: Sel) callconv(.c) bool {
    const v = rangeOf(r) orelse return true;
    return v[0] == v[1];
}

/// The UTF-16 units of an `NSString`, which the caller frees.
fn units(gpa: std.mem.Allocator, s: ?Id) ![]u16 {
    const str = s orelse return gpa.alloc(u16, 0);
    const n = objc.call(fn (Id, Sel) callconv(.c) usize, str, "length", .{});
    const buf = try gpa.alloc(u16, n);
    objc.call(fn (Id, Sel, [*]u16, NSRange) callconv(.c) void, str, "getCharacters:range:", .{ buf.ptr, NSRange{ .location = 0, .length = n } });
    return buf;
}

fn nsString16(t: []const u16) Id {
    const s = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSString").?, "alloc", .{});
    return autorelease(objc.call(fn (Id, Sel, [*]const u16, usize) callconv(.c) Id, s, "initWithCharacters:length:", .{ t.ptr, t.len }));
}

/// Adds the methods of `UITextInput` to the class of the view, and the
/// protocol.
pub fn install(b: objc.ClassBuilder, comptime G: type) void {
    const M = Methods(G);
    b.method("hasText", @ptrCast(&M.hasText), "B@:");
    b.method("insertText:", @ptrCast(&M.insertText), "v@:@");
    b.method("deleteBackward", @ptrCast(&M.deleteBackward), "v@:");
    b.method("textInRange:", @ptrCast(&M.textInRange), "@@:@");
    b.method("replaceRange:withText:", @ptrCast(&M.replaceRange), "v@:@@");
    b.method("selectedTextRange", @ptrCast(&M.selectedTextRange), "@@:");
    b.method("setSelectedTextRange:", @ptrCast(&M.setSelectedTextRange), "v@:@");
    b.method("markedTextRange", @ptrCast(&M.markedTextRange), "@@:");
    b.method("markedTextStyle", @ptrCast(&M.nothing), "@@:");
    b.method("setMarkedTextStyle:", @ptrCast(&M.ignore), "v@:@");
    b.method("setMarkedText:selectedRange:", @ptrCast(&M.setMarkedText), "v@:@{_NSRange=QQ}");
    b.method("unmarkText", @ptrCast(&M.unmarkText), "v@:");
    b.method("beginningOfDocument", @ptrCast(&M.beginning), "@@:");
    b.method("endOfDocument", @ptrCast(&M.end), "@@:");
    b.method("textRangeFromPosition:toPosition:", @ptrCast(&M.rangeFrom), "@@:@@");
    b.method("positionFromPosition:offset:", @ptrCast(&M.positionOffset), "@@:@q");
    b.method("positionFromPosition:inDirection:offset:", @ptrCast(&M.positionDirection), "@@:@qq");
    b.method("comparePosition:toPosition:", @ptrCast(&M.compare), "q@:@@");
    b.method("offsetFromPosition:toPosition:", @ptrCast(&M.offsetFrom), "q@:@@");
    b.method("inputDelegate", @ptrCast(&M.inputDelegate), "@@:");
    b.method("setInputDelegate:", @ptrCast(&M.setInputDelegate), "v@:@");
    b.method("tokenizer", @ptrCast(&M.tokenizer), "@@:");
    b.method("positionWithinRange:farthestInDirection:", @ptrCast(&M.farthest), "@@:@q");
    b.method("characterRangeByExtendingPosition:inDirection:", @ptrCast(&M.extend), "@@:@q");
    b.method("baseWritingDirectionForPosition:inDirection:", @ptrCast(&M.writingDirection), "q@:@q");
    b.method("setBaseWritingDirection:forRange:", @ptrCast(&M.setWritingDirection), "v@:q@");
    b.method("firstRectForRange:", @ptrCast(&M.firstRect), "{CGRect={CGPoint=dd}{CGSize=dd}}@:@");
    b.method("caretRectForPosition:", @ptrCast(&M.caretRect), "{CGRect={CGPoint=dd}{CGSize=dd}}@:@");
    b.method("selectionRectsForRange:", @ptrCast(&M.selectionRects), "@@:@");
    b.method("closestPositionToPoint:", @ptrCast(&M.closest), "@@:{CGPoint=dd}");
    b.method("closestPositionToPoint:withinRange:", @ptrCast(&M.closestWithin), "@@:{CGPoint=dd}@");
    b.method("characterRangeAtPoint:", @ptrCast(&M.rangeAtPoint), "@@:{CGPoint=dd}");
    _ = b.protocol("UIKeyInput");
    _ = b.protocol("UITextInput");
}

fn Methods(comptime G: type) type {
    return struct {
        fn edit(view: Id, comptime f: anytype, args: anytype) void {
            const s = G.stateOf(view) orelse return;
            const gpa = s.doc.gpa;
            var out: std.ArrayListUnmanaged(textdoc.Action) = .empty;
            defer {
                textdoc.Doc.freeActions(gpa, out.items);
                out.deinit(gpa);
            }
            @call(.auto, f, .{ &s.doc, &out } ++ args) catch return;
            if (out.items.len > 0) G.emit(view, out.items);
        }

        fn hasText(view: Id, _: Sel) callconv(.c) bool {
            const s = G.stateOf(view) orelse return false;
            return s.doc.len() > 0;
        }

        fn insertText(view: Id, _: Sel, text: ?Id) callconv(.c) void {
            const s = G.stateOf(view) orelse return;
            const t = units(s.doc.gpa, text) catch return;
            defer s.doc.gpa.free(t);
            // A new line is the key Return, for the bindings of an entry.
            if (t.len == 1 and t[0] == '\n') {
                edit(view, textdoc.Doc.unmark, .{});
                return G.newline(view);
            }
            edit(view, textdoc.Doc.insert, .{t});
        }

        fn deleteBackward(view: Id, _: Sel) callconv(.c) void {
            edit(view, textdoc.Doc.deleteBackward, .{});
        }

        fn textInRange(view: Id, _: Sel, r: ?Id) callconv(.c) ?Id {
            const s = G.stateOf(view) orelse return null;
            const v = rangeOf(r) orelse return null;
            const t = s.doc.text(v[0], v[1]) catch return null;
            defer s.doc.gpa.free(t);
            return nsString16(t);
        }

        fn replaceRange(view: Id, _: Sel, r: ?Id, text: ?Id) callconv(.c) void {
            const s = G.stateOf(view) orelse return;
            const v = rangeOf(r) orelse return;
            const t = units(s.doc.gpa, text) catch return;
            defer s.doc.gpa.free(t);
            edit(view, textdoc.Doc.replace, .{ v[0], v[1], t });
        }

        fn selectedTextRange(view: Id, _: Sel) callconv(.c) ?Id {
            const s = G.stateOf(view) orelse return null;
            const c = s.doc.caret();
            return range(c, c);
        }

        fn setSelectedTextRange(view: Id, _: Sel, r: ?Id) callconv(.c) void {
            const v = rangeOf(r) orelse return;
            edit(view, textdoc.Doc.select, .{v[0]});
        }

        fn markedTextRange(view: Id, _: Sel) callconv(.c) ?Id {
            const s = G.stateOf(view) orelse return null;
            const m = s.doc.markedRange() orelse return null;
            return range(m[0], m[1]);
        }

        fn nothing(_: Id, _: Sel) callconv(.c) ?Id {
            return null;
        }

        fn ignore(_: Id, _: Sel, _: ?Id) callconv(.c) void {}

        fn setMarkedText(view: Id, _: Sel, text: ?Id, sel: NSRange) callconv(.c) void {
            const s = G.stateOf(view) orelse return;
            // The text is an NSString or an NSAttributedString.
            const str: ?Id = if (text) |x| (if (objc.call(fn (Id, Sel, Sel) callconv(.c) bool, x, "respondsToSelector:", .{objc.sel("string")})) objc.call(fn (Id, Sel) callconv(.c) Id, x, "string", .{}) else x) else null;
            const t = units(s.doc.gpa, str) catch return;
            defer s.doc.gpa.free(t);
            edit(view, textdoc.Doc.setMarked, .{ t, sel.location + sel.length });
        }

        fn unmarkText(view: Id, _: Sel) callconv(.c) void {
            edit(view, textdoc.Doc.unmark, .{});
        }

        fn beginning(_: Id, _: Sel) callconv(.c) Id {
            return position(0);
        }

        fn end(view: Id, _: Sel) callconv(.c) Id {
            const s = G.stateOf(view) orelse return position(0);
            return position(s.doc.len());
        }

        fn rangeFrom(_: Id, _: Sel, a: ?Id, b: ?Id) callconv(.c) ?Id {
            if (a == null or b == null) return null;
            return range(offsetOf(a), offsetOf(b));
        }

        fn moved(view: Id, p: ?Id, by: isize) ?Id {
            const s = G.stateOf(view) orelse return null;
            const o: isize = @intCast(offsetOf(p));
            const n = o + by;
            if (n < 0 or n > @as(isize, @intCast(s.doc.len()))) return null;
            return position(@intCast(n));
        }

        fn positionOffset(view: Id, _: Sel, p: ?Id, off: isize) callconv(.c) ?Id {
            return moved(view, p, off);
        }

        /// UITextLayoutDirection: right 2, left 3, up 4, down 5; the
        /// storage directions forward 0 and backward 1.
        fn positionDirection(view: Id, _: Sel, p: ?Id, dir: isize, off: isize) callconv(.c) ?Id {
            return switch (dir) {
                0, 2 => moved(view, p, off),
                1, 3 => moved(view, p, -off),
                else => null,
            };
        }

        fn compare(_: Id, _: Sel, a: ?Id, b: ?Id) callconv(.c) isize {
            const x = offsetOf(a);
            const y = offsetOf(b);
            return if (x < y) -1 else if (x > y) 1 else 0;
        }

        fn offsetFrom(_: Id, _: Sel, a: ?Id, b: ?Id) callconv(.c) isize {
            return @as(isize, @intCast(offsetOf(b))) - @as(isize, @intCast(offsetOf(a)));
        }

        fn inputDelegate(view: Id, _: Sel) callconv(.c) ?Id {
            const s = G.stateOf(view) orelse return null;
            return s.delegate;
        }

        fn setInputDelegate(view: Id, _: Sel, d: ?Id) callconv(.c) void {
            const s = G.stateOf(view) orelse return;
            s.delegate = d;
        }

        fn tokenizer(view: Id, _: Sel) callconv(.c) ?Id {
            const s = G.stateOf(view) orelse return null;
            if (s.tokenizer == null) {
                const k = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UITextInputStringTokenizer").?, "alloc", .{});
                s.tokenizer = objc.call(fn (Id, Sel, Id) callconv(.c) Id, k, "initWithTextInput:", .{view});
            }
            return s.tokenizer;
        }

        fn farthest(_: Id, _: Sel, r: ?Id, dir: isize) callconv(.c) ?Id {
            const v = rangeOf(r) orelse return null;
            return position(if (dir == 3 or dir == 4 or dir == 1) v[0] else v[1]);
        }

        fn extend(view: Id, _: Sel, p: ?Id, dir: isize) callconv(.c) ?Id {
            const o = offsetOf(p);
            const next = (if (dir == 3 or dir == 1) moved(view, p, -1) else moved(view, p, 1)) orelse return null;
            return range(o, offsetOf(next));
        }

        fn writingDirection(_: Id, _: Sel, _: ?Id, _: isize) callconv(.c) isize {
            return 0;
        }

        fn setWritingDirection(_: Id, _: Sel, _: isize, _: ?Id) callconv(.c) void {}

        fn firstRect(view: Id, _: Sel, _: ?Id) callconv(.c) CGRect {
            const s = G.stateOf(view) orelse return .{ .x = 0, .y = 0, .w = 0, .h = 0 };
            return if (s.caret.h > 0) s.caretRect() else s.rect;
        }

        fn caretRect(view: Id, _: Sel, _: ?Id) callconv(.c) CGRect {
            const s = G.stateOf(view) orelse return .{ .x = 0, .y = 0, .w = 0, .h = 0 };
            return s.caretRect();
        }

        fn selectionRects(_: Id, _: Sel, _: ?Id) callconv(.c) Id {
            return objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSArray").?, "array", .{});
        }

        fn closest(view: Id, _: Sel, _: CGPoint) callconv(.c) ?Id {
            const s = G.stateOf(view) orelse return null;
            return position(s.doc.caret());
        }

        fn closestWithin(view: Id, _: Sel, _: CGPoint, r: ?Id) callconv(.c) ?Id {
            const s = G.stateOf(view) orelse return null;
            const v = rangeOf(r) orelse return position(s.doc.caret());
            return position(std.math.clamp(s.doc.caret(), v[0], v[1]));
        }

        fn rangeAtPoint(view: Id, _: Sel, _: CGPoint) callconv(.c) ?Id {
            const s = G.stateOf(view) orelse return null;
            const c = s.doc.caret();
            return range(c, c);
        }
    };
}
