//! Tests of external images (`text/external.zig`): a frame of 1920 by
//! 1200 pixels at scale 2, as a web view of 960 by 600 gives it on a
//! Retina screen, goes from the atlas of the UI to the atlas of the
//! render side as patches, and the CPU renderer shows each of its pixels
//! at full resolution. Then a patch of a part changes only that part.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene_mod = @import("../scene.zig");
const cpu = @import("../render/cpu.zig");
const Atlas = @import("../text/atlas.zig").Atlas;
const renderer = @import("../render/renderer.zig");
const Image = renderer.Image;
const t = std.testing;

const fw = 1920;
const fh = 1200;

/// A pixel that no other pixel of the frame has, so a pixel of the
/// output at another place, or a mix of two pixels, shows as a change.
fn texel(x: usize, y: usize) [4]u8 {
    return .{ @intCast(x & 255), @intCast(y & 255), @intCast((x >> 8) | ((y >> 8) << 4)), 255 };
}

fn moveAll(gpa: std.mem.Allocator, ui: *Atlas, rs: *Atlas, seen: *u32) !usize {
    var patches: std.ArrayListUnmanaged(scene_mod.AtlasPatch) = .empty;
    defer {
        for (patches.items) |p| p.deinit(gpa);
        patches.deinit(gpa);
    }
    try ui.takePatchesFor(gpa, &patches, seen);
    for (patches.items) |p| try rs.applyPatch(p);
    var bytes: usize = 0;
    for (patches.items) |p| bytes += p.bytes.len;
    return bytes;
}

test "external image: a frame of 1920x1200 at scale 2 shows at full resolution" {
    const gpa = t.allocator;
    const frame = try gpa.alloc(u8, fw * fh * 4);
    defer gpa.free(frame);
    for (0..fh) |y| for (0..fw) |x| {
        frame[(y * fw + x) * 4 ..][0..4].* = texel(x, y);
    };

    var ui = Atlas.init(gpa);
    defer ui.deinit();
    var rs = Atlas.init(gpa);
    defer rs.deinit();
    var seen: u32 = Atlas.seen_none;
    try ui.ext.set(gpa, 5, fw, fh, frame);
    try t.expectEqual(@as(usize, fw * fh * 4), try moveAll(gpa, &ui, &rs, &seen));

    // A widget of 960 by 600 logical pixels at scale 2.
    var sc: scene_mod.Scene = .{};
    defer sc.deinit(gpa);
    sc.reset(fw, fh);
    var b = scene_mod.Builder.init(gpa, &sc, 2);
    try b.external(.{ .x = 0, .y = 0, .w = fw / 2, .h = fh / 2 }, 5, fw, fh, 1);
    try t.expectEqual(@as(usize, 1), sc.quads.items.len);
    try t.expectEqual([4]f32{ 0, 0, fw, fh }, sc.quads.items[0].rect);

    const px = try gpa.alloc(u8, fw * fh * 4);
    defer gpa.free(px);
    var out: Image = .{ .width = fw, .height = fh, .pixels = px };
    try t.expectEqual([4]u32{ 0, 0, fw, fh }, rs.ext.takeDirty(0).?);
    cpu.render(&sc, &rs, &out);
    for (0..fh) |y| for (0..fw) |x| {
        const got = px[(y * fw + x) * 4 ..][0..4].*;
        if (!std.mem.eql(u8, &got, &texel(x, y))) {
            std.debug.print("pixel {d},{d}: {any}, want {any}\n", .{ x, y, got, texel(x, y) });
            return error.TestUnexpectedResult;
        }
    };

    // A change of a part of the frame moves only that part, and the
    // renderer shows it.
    frame[(700 * fw + 1500) * 4 ..][0..4].* = .{ 9, 8, 7, 255 };
    try ui.ext.mark(gpa, 5, .{ 1500, 700, 1, 1 });
    try t.expectEqual(@as(usize, 4), try moveAll(gpa, &ui, &rs, &seen));
    try t.expectEqual([4]u32{ 1500, 700, 1501, 701 }, rs.ext.takeDirty(0).?);
    cpu.render(&sc, &rs, &out);
    try t.expectEqual([4]u8{ 9, 8, 7, 255 }, px[(700 * fw + 1500) * 4 ..][0..4].*);

    // A drop frees the frame of the render side.
    try ui.ext.drop(gpa, 5);
    _ = try moveAll(gpa, &ui, &rs, &seen);
    try t.expectEqual(@as(usize, 0), rs.ext.images.items.len);
}

test "external image: a surface that missed a take gets the whole frame" {
    const gpa = t.allocator;
    var frame: [8 * 4 * 4]u8 = undefined;
    for (&frame, 0..) |*v, i| v.* = @intCast(i);
    var ui = Atlas.init(gpa);
    defer ui.deinit();
    var one = Atlas.init(gpa);
    defer one.deinit();
    var two = Atlas.init(gpa);
    defer two.deinit();
    // A glyph page, as a window with text has: a surface that missed a
    // take gets the pages again (`Atlas.takePatchesFor`).
    ui.pixels = try gpa.alloc(u8, Atlas.page_size * Atlas.page_size);
    @memset(ui.pixels, 0);
    var seen_one: u32 = Atlas.seen_none;
    var seen_two: u32 = Atlas.seen_none;
    try ui.ext.set(gpa, 3, 8, 4, &frame);
    _ = try moveAll(gpa, &ui, &one, &seen_one);
    try ui.ext.mark(gpa, 3, .{ 0, 0, 1, 1 });
    _ = try moveAll(gpa, &ui, &one, &seen_one);
    // The second surface took nothing yet: it gets all of the image.
    _ = try moveAll(gpa, &ui, &two, &seen_two);
    try t.expectEqual(@as(usize, 1), two.ext.images.items.len);
    try t.expectEqualSlices(u8, &frame, two.ext.images.items[0].pixels);
}

test "external image: no window and no menu keeps a texture that it does not show" {
    const testing_h = @import("../testing.zig");
    const Texture = @import("../text/external.zig").Texture;
    const Nothing = struct {
        fn destroy(_: *Texture) void {}
    };
    var a: Texture = .init(2, 2, .{ .metal = @ptrFromInt(16) }, Nothing.destroy);
    var b: Texture = .init(2, 2, .{ .metal = @ptrFromInt(16) }, Nothing.destroy);
    var h: testing_h.Harness = undefined;
    try h.init();
    defer h.deinit();
    const ext = &h.app.atlas.ext;
    try ext.show(h.app.gpa, 5, &a);
    _ = try h.eval("label .l -text one; pack .l; toplevel .t; label .t.l -text two; pack .t.l; menu .m; .m add command -label Cut; update; .m post 10 10; update");
    // One use of the program, and one of the list of images.
    try t.expectEqual(@as(u32, 2), a.uses.load(.acquire));
    try ext.show(h.app.gpa, 5, &b);
    _ = try h.eval(".l configure -text three; update");
    // The second window and the menu drew nothing new.
    try t.expect(a.idle());
    try t.expectEqual(@as(u32, 2), b.uses.load(.acquire));
    try ext.drop(h.app.gpa, 5);
}

test "external image: a frame with new pixels of an image alone is a new frame" {
    const gpa = t.allocator;
    var frame: [8 * 4 * 4]u8 = @splat(255);
    var ui = Atlas.init(gpa);
    defer ui.deinit();
    var rs = Atlas.init(gpa);
    defer rs.deinit();
    var seen: u32 = Atlas.seen_none;
    var s: scene_mod.Scene = .{};
    defer s.deinit(gpa);
    s.reset(8, 4);
    var b = scene_mod.Builder.init(gpa, &s, 1);
    try b.external(.{ .x = 0, .y = 0, .w = 8, .h = 4 }, 3, 8, 4, 1);
    try ui.ext.set(gpa, 3, 8, 4, &frame);
    _ = try moveAll(gpa, &ui, &rs, &seen);
    const first = renderer.frameHash(&s, &rs);
    // Nothing new: the same frame.
    _ = try moveAll(gpa, &ui, &rs, &seen);
    try t.expectEqual(first, renderer.frameHash(&s, &rs));
    // New pixels in the same place: the scene is the same, the frame is not.
    frame[0] = 0;
    try ui.ext.mark(gpa, 3, .{ 0, 0, 1, 1 });
    _ = try moveAll(gpa, &ui, &rs, &seen);
    try t.expect(first != renderer.frameHash(&s, &rs));
}
