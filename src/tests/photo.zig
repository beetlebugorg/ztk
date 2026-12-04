//! Tests of photo images on the screen: a photo goes in the image page of
//! the atlas, the scene has one image quad for it, and the CPU renderer
//! draws its pixels, at the size of the photo and stretched.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const testing_h = @import("../testing.zig");
const Harness = testing_h.Harness;
const Watchdog = testing_h.Watchdog;
const scene_mod = @import("../scene.zig");
const cpu = @import("../render/cpu.zig");
const Atlas = @import("../text/atlas.zig").Atlas;
const Image = @import("../render/renderer.zig").Image;
const t = std.testing;

fn pixel(img: Image, x: usize, y: usize) [4]u8 {
    return img.pixels[(y * img.width + x) * 4 ..][0..4].*;
}

test "label-photo" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 60x40");
    // A photo of 4 by 2 pixels: red, green, blue, and white, then black,
    // and a clear pixel.
    _ = try h.eval(
        \\image create photo dot -width 4 -height 2
        \\dot put {{#ff0000 #00ff00 #0000ff #ffffff} {#000000 #000000 #000000 #000000}}
        \\ttk::label .l -image dot -padding 0
        \\place .l -x 10 -y 10
    );
    try h.update();
    const scene = h.app.lastScene();
    var images: usize = 0;
    for (scene.quads.items) |q| {
        if (q.kind == @backingInt(scene_mod.Kind.image)) images += 1;
    }
    try t.expectEqual(@as(usize, 1), images);
    const img = h.head.image(h.win).?;
    try t.expectEqual([4]u8{ 255, 0, 0, 255 }, pixel(img, 10, 10));
    try t.expectEqual([4]u8{ 0, 255, 0, 255 }, pixel(img, 11, 10));
    try t.expectEqual([4]u8{ 0, 0, 255, 255 }, pixel(img, 12, 10));
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(img, 13, 10));
    try t.expectEqual([4]u8{ 0, 0, 0, 255 }, pixel(img, 10, 11));
    try testing_h.expectGolden("label-photo", img, .{});
    try testing_h.expectScene("label-photo", scene);
}

test "photo: an image quad stretched to twice its size" {
    var atlas = Atlas.init(t.allocator);
    defer atlas.deinit();
    // A 2 by 1 image: red and clear blue.
    const px = [_]u8{ 255, 0, 0, 255, 0, 0, 255, 0 };
    const uv = (try atlas.image(1, 2, 1, &px)).?;
    var scene: scene_mod.Scene = .{};
    defer scene.deinit(t.allocator);
    scene.reset(8, 4);
    scene.clear = .{ 1, 1, 1, 1 };
    var b = scene_mod.Builder.init(t.allocator, &scene, 2);
    try b.image(.{ .x = 0, .y = 0, .w = 2, .h = 1 }, uv, 1);
    var out: Image = .{ .width = 8, .height = 4, .pixels = try t.allocator.alloc(u8, 8 * 4 * 4) };
    defer t.allocator.free(out.pixels);
    cpu.render(&scene, &atlas, &out);
    // The left pixel is red, the pixel past the middle is a mix, and the
    // right pixel shows the white clear color through the clear texel.
    try t.expectEqual([4]u8{ 255, 0, 0, 255 }, pixel(out, 0, 0));
    const mid = pixel(out, 2, 0);
    try t.expect(mid[0] > 128 and mid[0] < 255 and mid[1] > 0);
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(out, 3, 0));
    // Below the image the clear color stays.
    try t.expectEqual([4]u8{ 255, 255, 255, 255 }, pixel(out, 0, 2));
}

test "photo: a new photo with the name of an old one replaces it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The name of each new photo is a new string. The command map keeps
    // one entry for the name.
    _ = try h.eval("image create photo shot -width 2 -height 2");
    const count = h.it.commands.map.count();
    _ = try h.eval(
        \\image create photo [string range xshot 1 end] -width 3 -height 1
        \\image create photo [string range xshot 1 end] -width 5 -height 4
    );
    try t.expectEqual(count, h.it.commands.map.count());
    try t.expectEqualStrings("5", try h.eval("image width shot"));
    try t.expectEqualStrings("4", try h.eval("shot cget -height"));
    try t.expectEqualStrings("shot", try h.eval("image names"));
}

test "photo: a rectangle far past the photo fills only the photo, in a short time" {
    var dog: Watchdog = undefined;
    try dog.start(20_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A photo with a set size does not grow. The fill ends at its edge.
    _ = try h.eval("image create photo p -width 4 -height 3; p put red -to 0 0 9223372036854775807 9223372036854775807");
    try t.expectEqualStrings("4 3 {255 0 0} {255 0 0}", try h.eval("list [image width p] [image height p] [p get 0 0] [p get 3 2]"));
    // A start at the largest integer: no pixel, and no error.
    _ = try h.eval("p put blue -to 9223372036854775807 9223372036854775807");
    _ = try h.eval("p put blue -to 9223372036854775806 1 9223372036854775807 2");
    _ = try h.eval("p put {{green green} {green green}} -to 9223372036854775807 9223372036854775807");
    try t.expectEqualStrings("{255 0 0} {255 0 0}", try h.eval("list [p get 0 0] [p get 3 2]"));
    // A negative start fills from the edge of the photo.
    _ = try h.eval("p put blue -to -9223372036854775807 -5 2 1");
    try t.expectEqualStrings("{0 0 255} {0 0 255} {255 0 0} {255 0 0}", try h.eval("list [p get 0 0] [p get 1 0] [p get 2 0] [p get 0 1]"));
    // The block form of the C API with a region of the largest size.
    const image = @import("../image.zig");
    const ph = h.app.images.find("p").?;
    const px = [_]u8{ 9, 8, 7, 255 };
    try image.putBlock(h.app, ph, .{ .pixels = &px, .width = 1, .height = 1, .pitch = 4, .pixel_size = 4, .offset = .{ 0, 1, 2, 3 } }, -5, -5, std.math.maxInt(i32), std.math.maxInt(i32), false);
    try t.expectEqualStrings("{9 8 7} {9 8 7}", try h.eval("list [p get 0 0] [p get 3 2]"));
    try t.expectEqualStrings("", h.err.items);
}

test "photo: data and write give the colors, the PPM, and the PNG of wish 8.6 (#968)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\image create photo p -width 3 -height 2
        \\p put {{#ff0000 #00ff00 #0000ff} {#808080 #ffffff #000000}}
        \\image create photo g -width 8 -height 1
        \\g put {{#010203 #7f7f7f #fe0000 #00fe00 #0000fe #123456 #a0b0c0 #ffffff}}
        \\proc hex {args} { binary encode hex [uplevel 1 $args] }
    );
    // A photo of 3 by 1: red with alpha 0, green, and blue with alpha 128.
    _ = try h.eval("image create photo a -data iVBORw0KGgoAAAANSUhEUgAAAAMAAAABCAYAAAAb4BS0AAAAEklEQVR4nGP4zwAE/4GQ4X8DABpzBH0Cun2NAAAAAElFTkSuQmCC");
    // Each case: the command, and the result of wish 8.6.18.
    try expectAll(&h, &.{
        .{ "p data", "{#ff0000 #00ff00 #0000ff} {#808080 #ffffff #000000}" },
        .{ "p data -from 1 0", "{#00ff00 #0000ff} {#ffffff #000000}" },
        .{ "p data -from 1 0 2 2", "{#00ff00} #ffffff" },
        .{ "p data -from 1", "{#ffffff #000000}" },
        .{ "p data -from 1 0 2", "{#00ff00} #ffffff" },
        .{ "p data -from 3 0", "" },
        .{ "p data -from 2 1 0 0", "{#ff0000 #00ff00}" },
        .{ "p data -grayscale", "{#585858 #808080 #282828} {#808080 #ffffff #000000}" },
        .{ "g data -grayscale", "{#020202 #7f7f7f #575757 #7f7f7f #282828 #2e2e2e #adadad #ffffff}" },
        .{ "g data -grayscale -from 0 0 2 1", "{#020202 #7f7f7f}" },
        // One column keeps its colors.
        .{ "p data -grayscale -from 0 0 1 2", "{#ff0000} #808080" },
        .{ "a data", "{#ff0000 #00ff00 #0000ff}" },
        .{ "a data -background #0000ff", "{#0000ff #00ff00 #0000ff}" },
        .{ "a data -background white -grayscale", "{#ffffff #808080 #939393}" },
        .{ "hex p data -format ppm", "50360a3320320a3235350aff000000ff000000ff808080ffffff000000" },
        .{ "hex p data -for ppm -grayscale -from 1 0", "50360a3220320a3235350a808080282828ffffff000000" },
        .{ "hex a data -format {ppm -foo} -background white", "50360a3320310a3235350affffff00ff007f7fff" },
        .{ "hex p data -format PPM", "50360a3320320a3235350aff000000ff000000ff808080ffffff000000" },
    });
    // A PNG keeps the colors and the alpha.
    _ = try h.eval("image create photo r -data [a data -format png]; image create photo r2 -data [p data -format png -from 1 0]");
    try t.expectEqualStrings("1 1 1", try h.eval("list [expr {[r data] eq [a data]}] [expr {[r data -background #0000ff] eq [a data -background #0000ff]}] [expr {[r2 data] eq [p data -from 1 0]}]"));
    try expectErrors(&h, &.{
        .{ "p data -format bogus", "image string format \"bogus\" is unknown" },
        .{ "p data -format {bogus -x}", "image string format \"bogus -x\" is unknown" },
        .{ "p data -bogus", "wrong # args: should be \"p data ?-option value ...?\"" },
        .{ "p data -bogus 1", "unrecognized option \"-bogus\": must be -background, -format, -from, or -grayscale" },
        .{ "p data -f png", "unrecognized option \"-f\": must be -background, -format, -from, or -grayscale" },
        .{ "p data -from", "the \"-from\" option requires one to four integer values" },
        .{ "p data -from -1 0", "value(s) for the -from option must be non-negative" },
        .{ "p data -from 0 0 5 5", "coordinates for -from option extend outside image" },
        .{ "p data -from 4 0", "coordinates for -from option extend outside image" },
        .{ "p data -from 0 0 2 1 5", "wrong # args: should be \"p data ?-option value ...?\"" },
        .{ "p data -background", "the \"-background\" option requires a value" },
        .{ "p data -background nocolor", "unknown color name \"nocolor\"" },
        .{ "p data -format", "the \"-format\" option requires a value" },
        .{ "p write", "wrong # args: should be \"p write fileName ?-option value ...?\"" },
        .{ "p write x -from", "the \"-from\" option requires one to four integer values" },
        .{ "p write x -format bogus", "image file format \"bogus\" is unknown" },
    });
    // write goes through open: with no file capability it fails.
    try t.expectEqualStrings("1", try h.eval("catch {p write x.ppm}"));
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const n = try tmp.dir.realPathFile(t.io, ".", &buf);
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setHost(&h.it);
    _ = try h.eval(try std.fmt.allocPrint(h.it.alloc(), "set dir {{{s}}}", .{buf[0..n]}));
    _ = try h.eval(
        \\proc bytes {path} { set f [open $path rb]; set b [read $f]; close $f; return $b }
        \\p write $dir/a.out
        \\p write $dir/b.png -format png -from 1 0
        \\image create photo back -file $dir/b.png
    );
    // With no -format, write gives PPM, whatever the name of the file.
    try t.expectEqualStrings("1 1 {}", try h.eval("list [expr {[bytes $dir/a.out] eq [p data -format ppm]}] [expr {[back data] eq [p data -from 1 0]}] [p write $dir/c.ppm -from 0 0 2 1]"));
    try t.expectEqualStrings("1", try h.eval("catch {p write $dir/none/x.png -format png}"));
}

fn expectAll(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
        std.debug.print("command: {s}\n", .{c[0]});
        return e;
    };
}

fn expectErrors(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| t.expectEqualStrings(c[1], try h.evalError(c[0])) catch |e| {
        std.debug.print("command: {s}\n", .{c[0]});
        return e;
    };
}
