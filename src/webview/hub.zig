//! The hub of the web views: the one queue of the messages that the
//! engines send to the main thread of an app (ztk#1809).
//!
//! An engine runs its own thread (WebKitGTK) or the run loop of the
//! system (WKWebView, WebView2). Its callbacks call `push`, which copies
//! the message into the queue under the lock, marks the inbox of the
//! app of the view, and wakes the wait of that app. `push` needs no
//! timer: each message ends the wait at once. The main thread calls
//! `take` from the drain hook of the app and gets the messages of its
//! own views in order.
//!
//! The map of view ids to apps lives under the same lock. `register`
//! adds a view and `unregister` removes it, so a message of a view that
//! is gone, or of an app that is gone, is dropped in `push`.
//!
//! A frame of an engine that draws offscreen does not go through the
//! queue: the engine keeps the last frame in its view and pushes one
//! `.frame` message for each run of frames that the main thread has
//! not taken yet.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const App = @import("../app.zig").App;

pub const Kind = enum(u8) {
    /// A message of the bridge of the page: JSON text in `text`.
    message,
    /// A page finished its load: the URL in `text`.
    loaded,
    /// The title changed: the title in `text`.
    title,
    /// The URL of the main frame changed: the URL in `text`.
    url,
    /// A navigation waits for `-navigate`: the URL in `text`, the
    /// request in `token`.
    navigate,
    /// A new frame of an offscreen engine is ready.
    frame,
    /// The process of the page stopped: the reason in `text`.
    crashed,
    /// A field of the page took the focus (`text` "1") or lost it ("0"),
    /// for an engine whose page gets its keys from a script (iOS).
    editing,
    /// The page asks for a pointer shape: the shape in `text`, a CSS
    /// name such as `pointer` or `text`.
    cursor,
    /// A request of the page ended, with `traffic on`: the fields of
    /// `traffic.zig`, each after a byte 0x1f.
    request,
    /// The answer of a method of the DevTools Protocol: the JSON text of
    /// the result, or of the error, in `text`; the id of the call in the
    /// low 32 bits of `token`, and bit 32 set on success.
    devtools_result,
    /// An event of the DevTools Protocol: its name, a byte 0x1f, and the
    /// JSON text of its parameters.
    devtools_event,
    /// A request of the page waits for `-request`: the fields id,
    /// method, URL, and type, each after a byte 0x1f, in `text`, and the
    /// token of the answer in `token`.
    resource_ask,
    /// A download started, went on, or ended: the fields id, URL, file,
    /// state, received bytes, total bytes, and percent, each after a
    /// byte 0x1f.
    download,
};

pub const Msg = struct {
    view: u32,
    kind: Kind,
    text: []u8 = &.{},
    token: u64 = 0,
};

const Entry = struct { view: u32, app: *App };

var mutex: std.atomic.Mutex = .unlocked;
var views: std.ArrayListUnmanaged(Entry) = .empty;
var queue: std.ArrayListUnmanaged(Msg) = .empty;
var next_id: u32 = 1;

// The threads of the engines allocate here; a wasm build and an image
// with no operating system link no libc, and their hub stays empty.
const gpa = if (@import("builtin").cpu.arch.isWasm()) std.heap.wasm_allocator else if (@import("builtin").os.tag == .freestanding) std.heap.page_allocator else std.heap.c_allocator;

fn lock() void {
    while (!mutex.tryLock()) std.atomic.spinLoopHint();
}

fn unlock() void {
    mutex.unlock();
}

/// A new view id of `app`. The main thread calls it.
pub fn register(app: *App) !u32 {
    lock();
    defer unlock();
    const id = next_id;
    next_id +%= 1;
    try views.append(gpa, .{ .view = id, .app = app });
    return id;
}

/// Removes the view and drops its messages.
pub fn unregister(id: u32) void {
    lock();
    defer unlock();
    for (views.items, 0..) |e, i| if (e.view == id) {
        _ = views.swapRemove(i);
        break;
    };
    var i: usize = 0;
    while (i < queue.items.len) {
        if (queue.items[i].view == id) {
            gpa.free(queue.items[i].text);
            _ = queue.orderedRemove(i);
        } else i += 1;
    }
}

/// Copies `text` into the queue and wakes the app of the view. Safe
/// from any thread. A message of a view that is gone is dropped.
pub fn push(view: u32, kind: Kind, text: []const u8, token: u64) void {
    lock();
    defer unlock();
    const app = for (views.items) |e| {
        if (e.view == view) break e.app;
    } else return;
    const copy = gpa.dupe(u8, text) catch return;
    queue.append(gpa, .{ .view = view, .kind = kind, .text = copy, .token = token }) catch {
        gpa.free(copy);
        return;
    };
    app.post();
}

/// Moves the messages of the views of `app` into `out`, in order. The
/// caller frees each `text` with `free`.
pub fn take(app: *App, out: *std.ArrayListUnmanaged(Msg)) void {
    lock();
    defer unlock();
    var i: usize = 0;
    while (i < queue.items.len) {
        const m = queue.items[i];
        const mine = for (views.items) |e| {
            if (e.view == m.view) break e.app == app;
        } else false;
        if (mine) {
            out.append(gpa, m) catch return;
            _ = queue.orderedRemove(i);
        } else i += 1;
    }
}

pub fn free(m: Msg) void {
    gpa.free(m.text);
}

pub fn freeList(list: *std.ArrayListUnmanaged(Msg)) void {
    for (list.items) |m| free(m);
    list.deinit(gpa);
}

test "hub: a message of a view that is gone is dropped" {
    unregister(0);
    push(999_999, .title, "x", 0);
    lock();
    const n = queue.items.len;
    unlock();
    try std.testing.expectEqual(@as(usize, 0), n);
}
