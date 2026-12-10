//! The share sheet of Android for `ztk::share::sheet` (ztk#903): an
//! `ACTION_SEND` intent of type `text/plain` in the chooser of the
//! system (`Intent.createChooser`).
//!
//! The intent has one text (`EXTRA_TEXT`): the text, then the link on a
//! line of its own, as Android apps send a link. A file needs a content
//! URI of a provider of the app, which the runtime does not have yet, so
//! the backend refuses a file. The chooser gives no word of the choice
//! to the app, so the end is `shown` at once.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("views/jni.zig");
const plat = @import("../platform.zig");

const J = jni.J;
const Obj = jni.Obj;

/// Starts the chooser over the activity `act`.
pub fn show(j: J, gpa: std.mem.Allocator, act: Obj, items: plat.ShareItems) plat.ShareResult {
    if (items.file.len > 0) return .no_file;
    const text = if (items.text.len > 0 and items.url.len > 0)
        std.fmt.allocPrint(gpa, "{s}\n{s}", .{ items.text, items.url }) catch return .failed
    else
        gpa.dupe(u8, if (items.text.len > 0) items.text else items.url) catch return .failed;
    defer gpa.free(text);
    const action = j.string(gpa, "android.intent.action.SEND") orelse return .failed;
    defer j.drop(action);
    const intent = j.new("android/content/Intent", "(Ljava/lang/String;)V", &.{.{ .l = action }}) orelse return .failed;
    defer j.drop(intent);
    const kind = j.string(gpa, "text/plain") orelse return .failed;
    defer j.drop(kind);
    drop(j, j.object(intent, "setType", "(Ljava/lang/String;)Landroid/content/Intent;", &.{.{ .l = kind }}));
    const key = j.string(gpa, "android.intent.extra.TEXT") orelse return .failed;
    defer j.drop(key);
    const value = j.string(gpa, text) orelse return .failed;
    defer j.drop(value);
    drop(j, j.object(intent, "putExtra", "(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;", &.{ .{ .l = key }, .{ .l = value } }));
    const chooser = j.staticObject("android/content/Intent", "createChooser", "(Landroid/content/Intent;Ljava/lang/CharSequence;)Landroid/content/Intent;", &.{ .{ .l = intent }, .{ .l = null } }) orelse return .failed;
    defer j.drop(chooser);
    if (!j.tried(act, "startActivity", "(Landroid/content/Intent;)V", &.{.{ .l = chooser }})) return .failed;
    return .ok;
}

fn drop(j: J, o: Obj) void {
    if (o != null) j.drop(o);
}
