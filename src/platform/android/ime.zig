//! The soft keyboard of Android as a text editor (ztk#1538). Without an
//! `InputConnection`, the keyboard of a `NativeActivity` sends key events
//! only: no composition of an input method, no swipe typing, and no
//! correction reach a widget. While a Tk text widget has the focus, the
//! view `org.ztk.Field` of the dex (src/bundle/dexztk.zig) has the focus
//! of Android, and its `onCreateInputConnection` gives an `org.ztk.Input`.
//! The keyboard calls the methods of `Input` on the main thread of
//! Android, and each calls the native `edit` or `text` here.
//!
//! The document of the keyboard is a `textdoc.Doc` (src/platform/textdoc.zig):
//! the text of the widget around its insert cursor, from `textContext` on
//! the thread of ztk, with the composition. Offsets of Android are UTF-16
//! units from the start of that text, as in the document. Each edit
//! changes the document at once and queues its actions; the thread of
//! ztk takes them in its `poll` (`take`) and gives the events `commit`,
//! `preedit`, `delete_surrounding`, and `cursor_move`. A lock guards the
//! document and the queue, and `ALooper_wake` ends the wait of the thread
//! of ztk. `performEditorAction` and a committed new line are the key
//! Return.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const a = @import("../../sys/android.zig");
const jni = @import("views/jni.zig");
const textdoc = @import("../textdoc.zig");
const J = jni.J;
const Obj = jni.Obj;

const gpa = std.heap.c_allocator;
/// The allocator of the texts of the actions.
pub const allocator = gpa;

var lock: std.atomic.Mutex = .unlocked;
var doc: textdoc.Doc = .{ .gpa = gpa };
/// The actions of the edits that the thread of ztk did not take yet.
var pending: std.ArrayListUnmanaged(textdoc.Action) = .empty;
/// The count of the presses of Return that wait.
var returns: u32 = 0;

/// The looper of the thread of ztk, which `edit` wakes.
pub var looper: ?*a.ALooper = null;
/// The classes `org.ztk.Field` and `org.ztk.Input`, global references.
pub var field_cls: Obj = null;
pub var input_cls: Obj = null;
/// The view of the keyboard, a global reference, made at the first show.
var field: Obj = null;

fn acquire() void {
    while (!lock.tryLock()) std.atomic.spinLoopHint();
}

pub const field_natives = [_]jni.Native{
    .{ .name = "connect", .sig = "(Landroid/view/View;Landroid/view/inputmethod/EditorInfo;)Landroid/view/inputmethod/InputConnection;", .f = @ptrCast(&connect) },
};

pub const input_natives = [_]jni.Native{
    .{ .name = "edit", .sig = "(ILjava/lang/CharSequence;II)Z", .f = @ptrCast(&edit) },
    .{ .name = "text", .sig = "(II)Ljava/lang/CharSequence;", .f = @ptrCast(&text) },
};

/// `EditorInfo.inputType`: TYPE_CLASS_TEXT with the flags of autocorrect
/// (0x8000); `imeOptions`: IME_ACTION_DONE (6) with no extract view in
/// landscape (IME_FLAG_NO_EXTRACT_UI, 0x10000000).
const input_type = 0x1 | 0x8000;
const ime_options = 6 | 0x10000000;

fn connect(env: *a.JNIEnv, _: Obj, view: Obj, info: Obj) callconv(.c) Obj {
    const j: J = .{ .env = env };
    acquire();
    const c: i32 = @intCast(doc.caret());
    lock.unlock();
    j.setField(info, "inputType", input_type);
    j.setField(info, "imeOptions", ime_options);
    j.setField(info, "initialSelStart", c);
    j.setField(info, "initialSelEnd", c);
    if (input_cls == null) return null;
    return j.newOf(input_cls, "(Landroid/view/View;)V", &.{.{ .l = view }});
}

/// The `what` of `Input.edit`, in the order of dexztk.zig.
const What = enum(i32) { commit = 1, compose = 2, finish = 3, delete = 4, delete_points = 5, select = 6, region = 7, action = 8 };

fn edit(env: *a.JNIEnv, _: Obj, what: i32, seq: Obj, x: i32, y: i32) callconv(.c) u8 {
    const j: J = .{ .env = env };
    const w = std.enums.fromInt(What, what) orelse return 0;
    const t = j.units16(gpa, seq) catch return 0;
    defer gpa.free(t);
    const ux: usize = @intCast(@max(x, 0));
    const uy: usize = @intCast(@max(y, 0));
    acquire();
    defer {
        lock.unlock();
        if (looper) |l| a.ALooper_wake(l);
    }
    const out = &pending;
    (switch (w) {
        .commit => if (t.len == 1 and t[0] == '\n') blk: {
            returns += 1;
            break :blk doc.unmark(out);
        } else doc.insert(out, t),
        .compose => doc.setMarked(out, t, t.len),
        .finish => doc.unmark(out),
        .delete, .delete_points => blk: {
            const before = if (w == .delete_points) doc.unitsOf(ux, false) else ux;
            const after = if (w == .delete_points) doc.unitsOf(uy, true) else uy;
            const c = doc.caret();
            if (after > 0) doc.replace(out, c, c + after, &.{}) catch |e| break :blk e;
            if (before > 0) break :blk doc.replace(out, c -| before, c, &.{});
        },
        .select => doc.select(out, ux),
        .region => doc.markRange(out, ux, uy),
        .action => blk: {
            returns += 1;
            break :blk doc.unmark(out);
        },
    }) catch return 0;
    return 1;
}

fn text(env: *a.JNIEnv, _: Obj, what: i32, n: i32) callconv(.c) Obj {
    const j: J = .{ .env = env };
    if (what == 3) return null;
    acquire();
    const c = doc.caret();
    const k: usize = @intCast(@max(n, 0));
    const t = (if (what == 1) doc.text(c -| k, c) else doc.text(c, c + k)) catch {
        lock.unlock();
        return null;
    };
    lock.unlock();
    defer gpa.free(t);
    return j.string16(t);
}

/// The text of the widget around its cursor, on the thread of ztk. True
/// when the keyboard's copy differed: the keyboard must read it again.
pub fn setContext(before: []const u8, after: []const u8) bool {
    acquire();
    defer lock.unlock();
    return doc.setContext(before, after) catch false;
}

/// Moves the waiting actions to `out` and gives the count of the presses
/// of Return, on the thread of ztk. The caller frees the texts of the
/// actions with `textdoc.Doc.freeActions`.
pub fn take(out: *std.ArrayListUnmanaged(textdoc.Action)) u32 {
    acquire();
    defer lock.unlock();
    out.appendSlice(gpa, pending.items) catch {};
    pending.clearRetainingCapacity();
    const r = returns;
    returns = 0;
    return r;
}

/// Tells the keyboard the new cursor and composition after a change of
/// the text by the app, on the main thread (`InputMethodManager.updateSelection`).
pub fn notify(j: J, imm: Obj) void {
    const v = field orelse return;
    acquire();
    const c: i32 = @intCast(doc.caret());
    const m = doc.markedRange();
    lock.unlock();
    const ms: i32 = if (m) |r| @intCast(r[0]) else -1;
    const me: i32 = if (m) |r| @intCast(r[1]) else -1;
    j.call(imm, "updateSelection", "(Landroid/view/View;IIII)V", &.{ .{ .l = v }, .{ .i = c }, .{ .i = c }, .{ .i = ms }, .{ .i = me } });
}

/// The view that has the focus for the keyboard, on the main thread: made
/// once, 1 by 1 pixel, in the content of the activity. Null for an APK
/// with no dex.
pub fn fieldView(j: J, activity: Obj) Obj {
    if (field != null) return field;
    if (field_cls == null) return null;
    const v = j.newOf(field_cls, "(Landroid/content/Context;)V", &.{.{ .l = activity }});
    if (v == null) return null;
    j.call(v, "setFocusable", "(Z)V", &.{.{ .i = 1 }});
    j.call(v, "setFocusableInTouchMode", "(Z)V", &.{.{ .i = 1 }});
    const lp = j.new("android/view/ViewGroup$LayoutParams", "(II)V", &.{ .{ .i = 1 }, .{ .i = 1 } });
    defer j.drop(lp);
    j.call(activity, "addContentView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = v }, .{ .l = lp } });
    if (j.failed()) {
        j.drop(v);
        return null;
    }
    field = j.keep(v);
    return field;
}
