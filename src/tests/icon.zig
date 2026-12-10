//! Tests of the image type `icon` (`icon.zig`): the options and their
//! errors, the clear pixels, and the color of the path, which is the
//! color of the text of the widget, a disabled one included, unless the
//! icon has its own.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const scene = @import("../scene.zig");
const t = std.testing;

/// The colors of the mesh quads of the last scene, as 0xRRGGBB.
fn meshColors(h: *Harness, out: []u32) []u32 {
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind != @backingInt(scene.Kind.mesh) or n == out.len) continue;
        const k = struct {
            fn b(v: f32) u32 {
                return @intFromFloat(@round(std.math.clamp(v, 0, 1) * 255));
            }
        };
        out[n] = (k.b(q.fill[0]) << 16) | (k.b(q.fill[1]) << 8) | k.b(q.fill[2]);
        n += 1;
    }
    return out[0..n];
}

/// The color of the first glyph of the last scene: the text color.
fn glyphColor(h: *Harness) u32 {
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind != @backingInt(scene.Kind.glyph)) continue;
        const k = struct {
            fn b(v: f32) u32 {
                return @intFromFloat(@round(std.math.clamp(v, 0, 1) * 255));
            }
        };
        return (k.b(q.fill[0]) << 16) | (k.b(q.fill[1]) << 8) | k.b(q.fill[2]);
    }
    return 0xffffffff;
}

test "icon: the options, the type, the size, and the errors" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cases = [_][2][]const u8{
        .{ "image create icon back -data {M19 12H5M12 19l-7-7 7-7} -stroke 2", "back" },
        .{ "list [image type back] [image width back] [image height back]", "icon 16 16" },
        .{ "image types", "bitmap icon photo" },
        .{ "back cget -stroke", "2.0" },
        .{ "back cget -viewbox", "0.0 0.0 24.0 24.0" },
        .{ "back configure -size 24; image width back", "24" },
        .{ "llength [back configure]", "5" },
        .{ "list [catch {image create icon b2 -data {M x}} e] $e", "1 {bad path data \"M x\"}" },
        .{ "list [catch {image create icon b3 -size 0} e] $e", "1 {bad size \"0\": must be 1 to 1024}" },
        .{ "list [catch {image create icon b4 -viewbox {0 0 0 4}} e] $e", "1 {bad viewbox \"0 0 0 4\": the width and the height must be more than 0}" },
        .{ "list [catch {image create icon b5 -foreground nocolor} e] $e", "1 {unknown color name \"nocolor\"}" },
        .{ "list [catch {image create icon b6 -bogus 1} e] $e", "1 {unknown option \"-bogus\": must be -data, -foreground, -size, -stroke, or -viewbox}" },
        // An icon is no photo: the photo commands refuse it.
        .{ "list [catch {ztk::photo flip back back horizontal} e] $e", "1 {image \"back\" doesn't exist or is not a photo image}" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
}

test "icon: a widget draws the path in its own text color, a disabled one too" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\image create icon star -data {M12 2l3 7h7l-6 4 2 7-6-4-6 4 2-7-6-4h7z}
        \\ttk::button .on -image star -text Star -compound left
        \\pack .on
        \\update
    );
    try h.update();
    var buf: [8]u32 = undefined;
    const on = meshColors(&h, &buf);
    try t.expectEqual(@as(usize, 1), on.len);
    try t.expectEqual(glyphColor(&h), on[0]);
    // Disabled: the color of the text of a disabled button, whatever it
    // is in the theme.
    _ = try h.eval(".on state disabled; update");
    try h.update();
    const off = meshColors(&h, &buf);
    try t.expectEqual(@as(usize, 1), off.len);
    try t.expectEqual(glyphColor(&h), off[0]);
    // An icon with a color keeps it.
    _ = try h.eval("star configure -foreground #c03030; update");
    try h.update();
    const own = meshColors(&h, &buf);
    try t.expectEqual(@as(u32, 0xc03030), own[0]);
}
