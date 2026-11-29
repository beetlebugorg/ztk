//! The native dialogs of `tk_messageBox` and `tk_chooseColor` on iOS.
//!
//! A Tk script waits for the answer of each one, so `messageBox` and
//! `colorDialog` show the dialog of UIKit over the top controller of the
//! window and run the run loop of the main thread until the dialog
//! closes, as `vwait` does in the backend. The events of the windows of
//! Tk wait in the queue of the backend meanwhile.
//!
//! - `tk_messageBox` is a `UIAlertController`. As in `NSAlert` on macOS,
//!   `-message` is its title and `-detail` its text. Each button is a
//!   `UIAlertAction` with a block of `sys/block.zig`; Cancel has the
//!   style `cancel`, and the button of `-default` is the preferred
//!   action, in bold. UIKit keeps the controller, and the handlers of its
//!   actions, after the box closes, so the block of each kind of button
//!   is a global variable that lives as long as the program, and it
//!   writes to the `Wait` of the box that shows (`current`).
//! - `tk_chooseColor` is a `UIColorPickerViewController` with no alpha.
//!   Its delegate, an object of the run-time class `ZtkColorDelegate`,
//!   hears `colorPickerViewControllerDidFinish:`, which iOS sends for
//!   the close button and for a swipe down. The picker has no Cancel, so
//!   each close gives the color of the picker.
//!
//! `ZTK_TEST_MODAL` of the environment closes each dialog after a second
//! with an answer, for the tests and the pictures: a button name such as
//! `yes` for a message box, a color `#RRGGBB` for the color picker.
//! `ZTK_TEST_MODAL_WAIT` sets the seconds, such as 4 for a picture.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const block = @import("../../sys/block.zig");
const plat = @import("../platform.zig");
const geom = @import("../../base/geom.zig");
const alert = @import("views/alert.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const Button = plat.MessageBox.Button;

extern "c" fn CFRunLoopRunInMode(mode: *const anyopaque, seconds: f64, return_after_source: bool) i32;
extern "c" const kCFRunLoopDefaultMode: *const anyopaque;
extern "c" fn CFAbsoluteTimeGetCurrent() f64;

/// The state of one dialog while it shows.
const Wait = struct { done: bool = false, button: ?Button = null };

/// The data of the block of one button.
const Data = extern struct { button: u8 };
const Handler = fn (*anyopaque, ?Id) callconv(.c) void;
const ButtonBlock = block.Block(Data, Handler);
const descriptor: block.Descriptor = .{ .size = @sizeOf(ButtonBlock), .signature = "v@?@" };

/// The block of each kind of button, made at the first box.
var button_blocks: [@typeInfo(Button).@"enum".field_names.len]ButtonBlock = undefined;
var blocks_made = false;
/// The wait of the message box that shows.
var current: ?*Wait = null;

fn label(b: Button) []const u8 {
    return switch (b) {
        .abort => "Abort",
        .retry => "Retry",
        .ignore => "Ignore",
        .ok => "OK",
        .cancel => "Cancel",
        .no => "No",
        .yes => "Yes",
    };
}

fn buttonsOf(b: plat.MessageBox.Buttons) []const Button {
    return switch (b) {
        .ok => &.{.ok},
        .okcancel => &.{ .ok, .cancel },
        .yesno => &.{ .yes, .no },
        .yesnocancel => &.{ .yes, .no, .cancel },
        .retrycancel => &.{ .retry, .cancel },
        .abortretryignore => &.{ .abort, .retry, .ignore },
    };
}

/// Runs an alert to its end and gives its button.
pub fn messageBox(window: Id, opts: *const plat.MessageBox) ?Button {
    if (!blocks_made) {
        for (&button_blocks, 0..) |*b, i| b.* = ButtonBlock.make(&onButton, &descriptor, .{ .button = @intCast(i) });
        blocks_made = true;
    }
    const pool = objc.Pool.push();
    defer pool.pop();
    const title = if (opts.message.len > 0) opts.message else opts.title;
    const t = objc.nsString(title);
    defer objc.release(t);
    const m = if (opts.detail.len > 0) objc.nsString(opts.detail) else null;
    defer if (m) |x| objc.release(x);
    // UIAlertControllerStyleAlert.
    const controller = objc.call(fn (Class, Sel, ?Id, ?Id, isize) callconv(.c) Id, objc.class("UIAlertController").?, "alertControllerWithTitle:message:preferredStyle:", .{ t, m, 1 });
    var wait: Wait = .{};
    // A box over a box: the outer one waits again after the inner one.
    const outer = current;
    current = &wait;
    defer current = outer;
    const buttons = buttonsOf(opts.buttons);
    for (buttons) |b| {
        const name = objc.nsString(label(b));
        defer objc.release(name);
        // UIAlertActionStyle: default 0, cancel 1.
        const style: isize = if (b == .cancel) 1 else 0;
        const action = objc.call(fn (Class, Sel, Id, isize, *anyopaque) callconv(.c) Id, objc.class("UIAlertAction").?, "actionWithTitle:style:handler:", .{ name, style, button_blocks[@intFromEnum(b)].id() });
        objc.call(fn (Id, Sel, Id) callconv(.c) void, controller, "addAction:", .{action});
        if (b == opts.default) objc.call(fn (Id, Sel, Id) callconv(.c) void, controller, "setPreferredAction:", .{action});
    }
    alert.present(window, controller);
    const test_answer = testAnswer();
    run(&wait, test_answer != null, controller);
    if (test_answer) |name| {
        if (!wait.done) {
            alert.dismiss(controller, false);
            for (buttons) |b| if (std.mem.eql(u8, @tagName(b), name)) return b;
            return null;
        }
    }
    return wait.button;
}

fn onButton(blk: *anyopaque, _: ?Id) callconv(.c) void {
    const b: *ButtonBlock = @ptrCast(@alignCast(blk));
    const w = current orelse return;
    w.button = @enumFromInt(b.data.button);
    w.done = true;
}

/// Runs a color picker to its end and gives its color.
pub fn colorDialog(window: Id, opts: *const plat.ColorDialog) ?geom.Color {
    const pool = objc.Pool.push();
    defer pool.pop();
    const cls = objc.class("UIColorPickerViewController") orelse return null;
    const picker = objc.new(cls);
    defer objc.release(picker);
    const c = opts.initial;
    const color = objc.call(fn (Class, Sel, f64, f64, f64, f64) callconv(.c) Id, objc.class("UIColor").?, "colorWithRed:green:blue:alpha:", .{ @as(f64, @floatFromInt(c.r)) / 255, @as(f64, @floatFromInt(c.g)) / 255, @as(f64, @floatFromInt(c.b)) / 255, 1 });
    objc.call(fn (Id, Sel, Id) callconv(.c) void, picker, "setSelectedColor:", .{color});
    objc.call(fn (Id, Sel, bool) callconv(.c) void, picker, "setSupportsAlpha:", .{false});
    if (opts.title.len > 0) {
        const t = objc.nsString(opts.title);
        defer objc.release(t);
        objc.call(fn (Id, Sel, Id) callconv(.c) void, picker, "setTitle:", .{t});
    }
    var wait: Wait = .{};
    const delegate = objc.new(delegateClass());
    defer objc.release(delegate);
    objc.setData(delegate, &wait);
    objc.call(fn (Id, Sel, Id) callconv(.c) void, picker, "setDelegate:", .{delegate});
    defer objc.call(fn (Id, Sel, ?Id) callconv(.c) void, picker, "setDelegate:", .{null});
    alert.present(window, picker);
    const test_answer = testAnswer();
    run(&wait, test_answer != null, picker);
    if (test_answer) |hex| if (!wait.done) {
        alert.dismiss(picker, false);
        return parseHex(hex);
    };
    alert.dismiss(picker, true);
    const chosen = objc.call(fn (Id, Sel) callconv(.c) Id, picker, "selectedColor", .{});
    var r: f64 = 0;
    var g: f64 = 0;
    var b: f64 = 0;
    var a: f64 = 0;
    if (!objc.call(fn (Id, Sel, *f64, *f64, *f64, *f64) callconv(.c) bool, chosen, "getRed:green:blue:alpha:", .{ &r, &g, &b, &a })) return null;
    return .{ .r = channel(r), .g = channel(g), .b = channel(b) };
}

/// A component of an extended sRGB color of UIKit as a byte.
fn channel(v: f64) u8 {
    return @intFromFloat(@round(std.math.clamp(v, 0, 1) * 255));
}

fn parseHex(s: []const u8) ?geom.Color {
    if (s.len != 7 or s[0] != '#') return null;
    const n = std.fmt.parseInt(u24, s[1..], 16) catch return null;
    return .{ .r = @intCast(n >> 16), .g = @intCast((n >> 8) & 0xff), .b = @intCast(n & 0xff) };
}

fn delegateClass() Class {
    if (objc.class("ZtkColorDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkColorDelegate").?;
    _ = b.protocol("UIColorPickerViewControllerDelegate");
    b.method("colorPickerViewControllerDidFinish:", @ptrCast(&onFinish), "v@:@");
    return b.finish();
}

fn onFinish(delegate: Id, _: Sel, _: Id) callconv(.c) void {
    const w: *Wait = @ptrCast(@alignCast(objc.getData(delegate) orelse return));
    w.done = true;
}

/// The seconds of `ZTK_TEST_MODAL_WAIT`, 1 by default.
fn testWait() f64 {
    const v = std.c.getenv("ZTK_TEST_MODAL_WAIT") orelse return 1;
    return std.fmt.parseFloat(f64, std.mem.span(v)) catch 1;
}

/// The answer of `ZTK_TEST_MODAL`, or null.
fn testAnswer() ?[]const u8 {
    const v = std.c.getenv("ZTK_TEST_MODAL") orelse return null;
    const s = std.mem.span(v);
    return if (s.len > 0) s else null;
}

/// Runs the run loop until the dialog closes, or for a second in the
/// mode of `ZTK_TEST_MODAL`. A controller that left the window, as after
/// a dismiss of the system, also ends the wait.
fn run(wait: *Wait, test_mode: bool, controller: Id) void {
    const start = CFAbsoluteTimeGetCurrent();
    while (!wait.done) {
        _ = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
        const waited = CFAbsoluteTimeGetCurrent() - start;
        if (test_mode and waited >= testWait()) return;
        // Shown once, the dialog has a presenting controller until it
        // closes.
        if (waited > 1.0 and objc.call(fn (Id, Sel) callconv(.c) ?Id, controller, "presentingViewController", .{}) == null) return;
    }
}
