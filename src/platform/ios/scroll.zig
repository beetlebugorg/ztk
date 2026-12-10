//! The scroll of a trackpad and of a mouse wheel on iOS (ztk#1008).
//!
//! UIKit gives an indirect scroll to no touch method of a view. It gives
//! it only to a `UIPanGestureRecognizer` whose `allowedScrollTypesMask`
//! has the continuous scroll of a trackpad and the discrete scroll of a
//! wheel. `attach` adds such a recognizer to the view of a window, with
//! an empty `allowedTouchTypes`, so it gets no direct touch, and the
//! fingers on the screen stay touches (`touchesBegan` and the others).
//!
//! The recognizer gives the translation since the start of the gesture.
//! `step` reads it, sets it back to zero, and gives the change and the
//! place of the pointer in points of the view. A move of the fingers down
//! gives a positive y, as `scrollingDeltaY` of AppKit, so the backend
//! sends the negated change as a `scroll` event in pixels, as macOS does
//! for a trackpad. The core makes it `<TouchpadScroll>`, or `<MouseWheel>`
//! with 120 for each 100 pixels.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const objc = @import("../../sys/objc.zig");
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

const CGPoint = extern struct { x: f64, y: f64 };

/// `UIScrollTypeMaskContinuous | UIScrollTypeMaskDiscrete`.
const scroll_types: isize = 3;

/// The selector that the recognizer sends to the view.
pub const action = "ztkScroll:";

/// Adds the recognizer of the scrolls to `view`.
pub fn attach(view: Id) void {
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIPanGestureRecognizer").?, "alloc", .{});
    const g = objc.call(fn (Id, Sel, Id, Sel) callconv(.c) Id, alloc, "initWithTarget:action:", .{ view, objc.sel(action) });
    objc.send(g, "setAllowedScrollTypesMask:", .{scroll_types});
    const none = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSArray").?, "array", .{});
    objc.send(g, "setAllowedTouchTypes:", .{none});
    objc.send(g, "setCancelsTouchesInView:", .{false});
    objc.send(view, "addGestureRecognizer:", .{g});
    objc.release(g);
}

/// The change of one call of the recognizer.
pub const Step = struct { dx: f64, dy: f64, x: f64, y: f64 };

/// The change since the last call, and the place of the pointer, in
/// points of `view`. Null when the change is zero.
pub fn step(view: Id, g: Id) ?Step {
    const t = objc.call(fn (Id, Sel, Id) callconv(.c) CGPoint, g, "translationInView:", .{view});
    objc.call(fn (Id, Sel, CGPoint, Id) callconv(.c) void, g, "setTranslation:inView:", .{ CGPoint{ .x = 0, .y = 0 }, view });
    if (t.x == 0 and t.y == 0) return null;
    const p = objc.call(fn (Id, Sel, Id) callconv(.c) CGPoint, g, "locationInView:", .{view});
    return .{ .dx = t.x, .dy = t.y, .x = p.x, .y = p.y };
}
