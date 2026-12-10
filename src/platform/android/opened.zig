//! The URL or the file that the system opens in an Android app (ztk#904).
//!
//! The manifest of `ztk bundle` gives the activity an intent filter of
//! `ACTION_VIEW` for each URL scheme and file type of the app, and the
//! launch mode `singleTask`, so a link to a running app goes to the same
//! activity. `org.ztk.Main` of `classes.dex` (`bundle/dexztk.zig`) keeps
//! the intent of `onNewIntent` with `setIntent`, and the activity resumes
//! after it. So at each resume `take` reads the intent of the activity:
//! a VIEW intent with data is an open, and `take` changes its action to
//! `org.ztk.OPENED`, so the next resume gives it no more.
//!
//! A `content:` URI is no path that a script can open: `take` copies its
//! bytes to a new file of the folder `ztk-opened` of the root folder of
//! the app (`files/app`), with the name that the provider gives, and the
//! open is that path. A `file:` URI gives its path, and any other scheme
//! is a URL.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const jni = @import("views/jni.zig");

const J = jni.J;
const Obj = jni.Obj;

pub const Open = struct { text: []u8, file: bool };

const opened = "org.ztk.OPENED";

/// The open of the intent of `activity`, with its text owned, or null.
pub fn take(j: J, gpa: std.mem.Allocator, activity: Obj, root: []const u8) ?Open {
    const intent = j.object(activity, "getIntent", "()Landroid/content/Intent;", &.{});
    defer j.drop(intent);
    if (intent == null) return null;
    const action = j.object(intent, "getAction", "()Ljava/lang/String;", &.{});
    defer j.drop(action);
    if (action == null) return null;
    var buf: std.ArrayListUnmanaged(u8) = .empty;
    defer buf.deinit(gpa);
    j.utf8(gpa, action, &buf) catch return null;
    if (!std.mem.eql(u8, buf.items, "android.intent.action.VIEW")) return null;
    const uri = j.object(intent, "getData", "()Landroid/net/Uri;", &.{});
    defer j.drop(uri);
    if (uri == null) return null;
    const mark = j.string(gpa, opened);
    defer j.drop(mark);
    j.drop(j.object(intent, "setAction", "(Ljava/lang/String;)Landroid/content/Intent;", &.{.{ .l = mark }}));
    buf.clearRetainingCapacity();
    const scheme = j.object(uri, "getScheme", "()Ljava/lang/String;", &.{});
    defer j.drop(scheme);
    if (scheme != null) j.utf8(gpa, scheme, &buf) catch return null;
    if (std.mem.eql(u8, buf.items, "file")) {
        const path = j.object(uri, "getPath", "()Ljava/lang/String;", &.{});
        defer j.drop(path);
        return text(j, gpa, path, true);
    }
    if (std.mem.eql(u8, buf.items, "content")) {
        const path = copy(j, gpa, activity, uri, root) orelse return null;
        return .{ .text = path, .file = true };
    }
    const s = j.object(uri, "toString", "()Ljava/lang/String;", &.{});
    defer j.drop(s);
    return text(j, gpa, s, false);
}

fn text(j: J, gpa: std.mem.Allocator, s: Obj, file: bool) ?Open {
    if (s == null) return null;
    var out: std.ArrayListUnmanaged(u8) = .empty;
    j.utf8(gpa, s, &out) catch {
        out.deinit(gpa);
        return null;
    };
    return .{ .text = out.toOwnedSlice(gpa) catch return null, .file = file };
}

/// Copies the bytes of the content `uri` to `ROOT/ztk-opened/NAME`, and
/// gives that path, owned.
fn copy(j: J, gpa: std.mem.Allocator, activity: Obj, uri: Obj, root: []const u8) ?[]u8 {
    const resolver = j.object(activity, "getContentResolver", "()Landroid/content/ContentResolver;", &.{});
    defer j.drop(resolver);
    if (resolver == null) return null;
    var name: std.ArrayListUnmanaged(u8) = .empty;
    defer name.deinit(gpa);
    displayName(j, gpa, resolver, uri, &name);
    const folder = std.fmt.allocPrintSentinel(gpa, "{s}/ztk-opened", .{root}, 0) catch return null;
    defer gpa.free(folder);
    _ = std.c.mkdir(folder, 0o700);
    const path = std.fmt.allocPrint(gpa, "{s}/{s}", .{ folder, safeName(name.items) }) catch return null;
    const in = j.object(resolver, "openInputStream", "(Landroid/net/Uri;)Ljava/io/InputStream;", &.{.{ .l = uri }});
    defer j.drop(in);
    if (in == null) return fail(gpa, path);
    defer j.call(in, "close", "()V", &.{});
    const s = j.string(gpa, path);
    defer j.drop(s);
    const f = j.new("java/io/File", "(Ljava/lang/String;)V", &.{.{ .l = s }});
    defer j.drop(f);
    const target = j.object(f, "toPath", "()Ljava/nio/file/Path;", &.{});
    defer j.drop(target);
    // REPLACE_EXISTING: a file opened again replaces its last copy.
    const replace = j.staticField("java/nio/file/StandardCopyOption", "REPLACE_EXISTING", "Ljava/nio/file/StandardCopyOption;");
    if (replace == null) return fail(gpa, path);
    defer j.drop(replace);
    const opts = j.objectArray("java/nio/file/CopyOption", &.{replace});
    if (opts == null) return fail(gpa, path);
    defer j.drop(opts);
    if (j.staticCallLong("java/nio/file/Files", "copy", "(Ljava/io/InputStream;Ljava/nio/file/Path;[Ljava/nio/file/CopyOption;)J", &.{ .{ .l = in }, .{ .l = target }, .{ .l = opts } }) == null) return fail(gpa, path);
    return path;
}

fn fail(gpa: std.mem.Allocator, path: []u8) ?[]u8 {
    gpa.free(path);
    return null;
}

/// The column `_display_name` of the provider for `uri`, if it has one.
fn displayName(j: J, gpa: std.mem.Allocator, resolver: Obj, uri: Obj, out: *std.ArrayListUnmanaged(u8)) void {
    const cols = j.strings(gpa, &.{"_display_name"});
    defer j.drop(cols);
    const cursor = j.object(resolver, "query", "(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;)Landroid/database/Cursor;", &.{ .{ .l = uri }, .{ .l = cols }, .{ .l = null }, .{ .l = null }, .{ .l = null } });
    defer j.drop(cursor);
    if (cols == null or cursor == null) return;
    defer j.call(cursor, "close", "()V", &.{});
    if (!j.boolean(cursor, "moveToFirst", "()Z", &.{})) return;
    const s = j.object(cursor, "getString", "(I)Ljava/lang/String;", &.{.{ .i = 0 }});
    defer j.drop(s);
    if (s != null) j.utf8(gpa, s, out) catch {};
}

/// A file name with no folder part: the last part of `name`, or `opened`
/// for an empty name or a dot name.
fn safeName(name: []const u8) []const u8 {
    const base = if (std.mem.lastIndexOfScalar(u8, name, '/')) |i| name[i + 1 ..] else name;
    if (base.len == 0 or std.mem.eql(u8, base, ".") or std.mem.eql(u8, base, "..")) return "opened";
    return base;
}

test "opened: a safe file name" {
    const t = std.testing;
    try t.expectEqualStrings("a.cards", safeName("a.cards"));
    try t.expectEqualStrings("b.txt", safeName("../x/b.txt"));
    try t.expectEqualStrings("opened", safeName(".."));
    try t.expectEqualStrings("opened", safeName(""));
}
