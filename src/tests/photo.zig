//! Tests of photo images on the screen: a photo goes in the image page of
//! the atlas, the scene has one image quad for it, and the CPU renderer
//! draws its pixels, at the size of the photo and stretched.
//! Copyright (c) 2026 Jeremy Collins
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
    try t.expectEqualStrings("shot ::tk::icons::error ::tk::icons::information ::tk::icons::question ::tk::icons::warning", try h.eval("image names"));
}

test "photo: a rectangle far past the photo fills only the photo, in a short time" {
    var dog: Watchdog = undefined;
    try dog.start(20_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A photo with a set size does not grow. The fill ends at its edge.
    // An integer has 32 bits, as in wish 8.6.16 and 9.1.0.
    _ = try h.eval("image create photo p -width 4 -height 3; p put red -to 0 0 2147483647 2147483647");
    try t.expectEqualStrings("integer value too large to represent", try h.evalError("p put red -to 0 0 9223372036854775807 9223372036854775807"));
    try t.expectEqualStrings("4 3 {255 0 0} {255 0 0}", try h.eval("list [image width p] [image height p] [p get 0 0] [p get 3 2]"));
    // A start at the largest integer: no pixel, and no error.
    _ = try h.eval("p put blue -to 2147483647 2147483647");
    _ = try h.eval("p put blue -to 2147483646 1 2147483647 2");
    _ = try h.eval("p put {{green green} {green green}} -to 2147483647 2147483647");
    try t.expectEqualStrings("{255 0 0} {255 0 0}", try h.eval("list [p get 0 0] [p get 3 2]"));
    // A negative start is an error, as in wish 8.6.16 and 9.1.0.
    try t.expectEqualStrings("value(s) for the -to option must be non-negative", try h.evalError("p put blue -to -5 -5 2 1"));
    _ = try h.eval("p put blue -to 0 0 2 1");
    try t.expectEqualStrings("{0 0 255} {0 0 255} {255 0 0} {255 0 0}", try h.eval("list [p get 0 0] [p get 1 0] [p get 2 0] [p get 0 1]"));
    // The block form of the C API with a region of the largest size.
    const image = @import("../image.zig");
    const ph = h.app.images.find("p").?;
    const px = [_]u8{ 9, 8, 7, 255 };
    try image.putBlock(h.app, ph, .{ .pixels = &px, .width = 1, .height = 1, .pitch = 4, .pixel_size = 4, .offset = .{ 0, 1, 2, 3 } }, -5, -5, std.math.maxInt(i32), std.math.maxInt(i32), false);
    try t.expectEqualStrings("{9 8 7} {9 8 7}", try h.eval("list [p get 0 0] [p get 3 2]"));
    try t.expectEqualStrings("", h.err.items);
}

test "photo: -data with a byte array gives the pixels and the value of the same text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The byte array and its text, which `append` makes: a PPM, a PGM, a
    // PPM of 16 bits, a PNG, and base64 text as bytes.
    _ = try h.eval(
        \\set png [binary decode base64 iVBORw0KGgoAAAANSUhEUgAAAAMAAAABCAYAAAAb4BS0AAAAEklEQVR4nGP4zwAE/4GQ4X8DABpzBH0Cun2NAAAAAElFTkSuQmCC]
        \\set all [list [binary format a*H* "P6 2 1 255\n" ff00800180fe] [binary format a*H* "P5 2 1 255\n" 80ff] \
        \\    [binary format a*H* "P6 1 1 65535\n" ffff80000000] $png [binary format a* [binary encode base64 $png]]]
        \\proc same {b} {
        \\    set t $b; append t ""; set t [string cat $t ""]
        \\    image create photo x -data $b; image create photo y -data $t
        \\    image create photo u; u put $b; image create photo v; v put $t
        \\    set r [list [expr {[x data] eq [y data]}] [expr {[u data] eq [v data]}] [expr {[x cget -data] eq $t}] [expr {[image width x] > 0}]]
        \\    # The next load reads the held bytes.
        \\    x blank; x configure -format {}; lappend r [expr {[x data] eq [y data]}]
        \\    image delete x y u v
        \\    return $r
        \\}
    );
    try expectAll(&h, &.{
        .{ "lmap b $all {same $b}", "{1 1 1 1 1} {1 1 1 1 1} {1 1 1 1 1} {1 1 1 1 1} {1 1 1 1 1}" },
        .{ "image create photo p -data [lindex $all 0]; list [p get 0 0] [p get 1 0]", "{255 0 128} {1 128 254}" },
        // Text after bytes, and a file that is too short.
        .{ "p configure -data \"P6 1 1 255\\nabc\"; list [p cget -data] [p get 0 0]", "{P6 1 1 255\nabc} {97 98 99}" },
        .{ "list [catch {p configure -data [binary format a*H* \"P6 2 1 255\\n\" ff]} m] $m", "1 {truncated PPM data}" },
    });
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
    // An empty photo gives a PNG with no panic, as in wish, which
    // cannot read it back (#2464).
    try t.expectEqualStrings("1 1 1", try h.eval(
        \\lmap {w h} {0 0 0 5 5 0} {
        \\    image create photo e -width $w -height $h
        \\    set d [e data -format png]
        \\    image delete e
        \\    catch {image create photo e2 -data $d}
        \\}
    ));
    // A WebP, an addition of ztk, keeps the colors and the alpha too.
    _ = try h.eval("image create photo w -data [a data -format webp]; image create photo w2 -data [p data -format webp -from 1 0]");
    try t.expectEqualStrings("1 1 1 WEBP", try h.eval("list [expr {[w data] eq [a data]}] [expr {[w data -background #0000ff] eq [a data -background #0000ff]}] [expr {[w2 data] eq [p data -from 1 0]}] [string range [a data -format webp] 8 11]"));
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

test "photo: data -format gif gives the bytes of wish 8.6, and -background and -grayscale its colors" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\image create photo p -width 3 -height 2
        \\p put {{#ff0000 #00ff00 #0000ff} {#808080 #ffffff #000000}}
        \\proc hex {args} { binary encode hex [uplevel 1 $args] }
        \\proc gifhead {img args} {
        \\    set g [$img data -format gif {*}$args]
        \\    return "[string range $g 0 5] [binary encode hex [string range $g 13 15]]"
        \\}
    );
    // Red with the alphas 1, 127, 128, and 254, and blue with alpha 0.
    _ = try h.eval("image create photo a -data iVBORw0KGgoAAAANSUhEUgAAAAUAAAABCAYAAAAW/mTzAAAAGUlEQVR4nGP4z8DACMT1QNwAxP8YGP4zAABJ1Qb6i6/iHQAAAABJRU5ErkJggg==");
    // Two pixels in one column (p1, c1, o1) or in one row (p2, c2, o2):
    // red and then green with alpha 100, a clear pixel, or opaque green.
    _ = try h.eval("image create photo p1 -data iVBORw0KGgoAAAANSUhEUgAAAAEAAAACCAYAAACZgbYnAAAADklEQVR4nGP4z8AARikAElwDYpUp9fsAAAAASUVORK5CYII=");
    _ = try h.eval("image create photo p2 -data iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAAD0lEQVR4nGP4z8DwHwhTABBdA2K1LfSlAAAAAElFTkSuQmCC");
    _ = try h.eval("image create photo c1 -data iVBORw0KGgoAAAANSUhEUgAAAAEAAAACCAYAAACZgbYnAAAAD0lEQVR4nGP4z8AAREAAAA77Af8H0hXtAAAAAElFTkSuQmCC");
    _ = try h.eval("image create photo c2 -data iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAAD0lEQVR4nGP4z8AARAwMAAz8Af9c/RSVAAAAAElFTkSuQmCC");
    _ = try h.eval("image create photo o1 -data iVBORw0KGgoAAAANSUhEUgAAAAEAAAACCAYAAACZgbYnAAAADklEQVR4nGP4z8AARv8BEvcD/dmzHy0AAAAASUVORK5CYII=");
    _ = try h.eval("image create photo o2 -data iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4z8DwHwQBEPgD/U6VwW8AAAAASUVORK5CYII=");
    // (255, 200, 7) with the alphas 1, 2, 50, 100, 127, 128, 200, and 254.
    _ = try h.eval("image create photo z -data iVBORw0KGgoAAAANSUhEUgAAAAgAAAABCAYAAADjAO9DAAAAH0lEQVR4nGP4f4KdEYiZgNgIiFOAuB6IG4D4BBD/AwAYRhHPz9SBMgAAAABJRU5ErkJggg==");
    // Each case: the command, and the result of wish 8.6.18.
    try expectAll(&h, &.{
        .{ "hex p data -format gif", "47494638396103000200a20000d9d9d9ff000000ff000000ff808080ffffff000000ffffff21f90401000000002c000000000300020000030418325496003b" },
        .{ "hex a data -format gif", "47494638396105000100910000d9d9d9ff0000ffffffffffff21f90401000000002c00000000050001000002038c0305003b" },
        .{ "hex a data -format gif -background white", "47494638376105000100a20000fffefeff8080ff7f7fff0101ffffffffffffffffffffffff2c000000000500010000030408214309003b" },
        .{ "hex a data -format gif -grayscale", "47494638396105000100910000d9d9d9585858ffffffffffff21f90401000000002c00000000050001000002038c0305003b" },
        .{ "hex a data -format gif -from 1 0 3 1", "47494638396102000100910000d9d9d9ff0000ffffffffffff21f90401000000002c00000000020001000002024c0a003b" },
        .{ "hex p data -format {GIF89a -x 1}", "47494638396103000200a20000d9d9d9ff000000ff000000ff808080ffffff000000ffffff21f90401000000002c000000000300020000030418325496003b" },
        .{ "p1 data ", "{#ff0000} #00ff00" },
        .{ "gifhead p1 ", "GIF89a d9d9d9" },
        .{ "p1 data -background white", "{#ff0000} #9bff9b" },
        .{ "gifhead p1 -background white", "GIF87a ff0000" },
        .{ "p1 data -grayscale", "{#585858} #808080" },
        .{ "gifhead p1 -grayscale", "GIF89a d9d9d9" },
        .{ "p1 data -grayscale -background white", "{#ff0000} #00ff00" },
        .{ "gifhead p1 -grayscale -background white", "GIF89a d9d9d9" },
        .{ "p2 data ", "{#ff0000 #00ff00}" },
        .{ "gifhead p2 ", "GIF89a d9d9d9" },
        .{ "p2 data -background white", "{#ff0000 #9bff9b}" },
        .{ "gifhead p2 -background white", "GIF87a ff0000" },
        .{ "p2 data -grayscale", "{#585858 #808080}" },
        .{ "gifhead p2 -grayscale", "GIF89a d9d9d9" },
        .{ "p2 data -grayscale -background white", "{#585858 #cdcdcd}" },
        .{ "gifhead p2 -grayscale -background white", "GIF87a 585858" },
        .{ "c1 data ", "{#ff0000} #000000" },
        .{ "gifhead c1 ", "GIF89a d9d9d9" },
        .{ "c1 data -background white", "{#ff0000} #ffffff" },
        .{ "gifhead c1 -background white", "GIF87a ff0000" },
        .{ "c1 data -grayscale", "{#585858} #000000" },
        .{ "gifhead c1 -grayscale", "GIF89a d9d9d9" },
        .{ "c1 data -grayscale -background white", "{#ff0000} #000000" },
        .{ "gifhead c1 -grayscale -background white", "GIF89a d9d9d9" },
        .{ "c2 data ", "{#ff0000 #000000}" },
        .{ "gifhead c2 ", "GIF89a d9d9d9" },
        .{ "c2 data -background white", "{#ff0000 #ffffff}" },
        .{ "gifhead c2 -background white", "GIF87a ff0000" },
        .{ "c2 data -grayscale", "{#585858 #000000}" },
        .{ "gifhead c2 -grayscale", "GIF89a d9d9d9" },
        .{ "c2 data -grayscale -background white", "{#585858 #ffffff}" },
        .{ "gifhead c2 -grayscale -background white", "GIF87a 585858" },
        .{ "o1 data ", "{#ff0000} #00ff00" },
        .{ "gifhead o1 ", "GIF89a d9d9d9" },
        .{ "o1 data -background white", "{#ff0000} #00ff00" },
        .{ "gifhead o1 -background white", "GIF89a d9d9d9" },
        .{ "o1 data -grayscale", "{#ff0000} #00ff00" },
        .{ "gifhead o1 -grayscale", "GIF89a d9d9d9" },
        .{ "o1 data -grayscale -background white", "{#ff0000} #00ff00" },
        .{ "gifhead o1 -grayscale -background white", "GIF89a d9d9d9" },
        .{ "o2 data ", "{#ff0000 #00ff00}" },
        .{ "gifhead o2 ", "GIF89a d9d9d9" },
        .{ "o2 data -background white", "{#ff0000 #00ff00}" },
        .{ "gifhead o2 -background white", "GIF89a d9d9d9" },
        .{ "o2 data -grayscale", "{#585858 #808080}" },
        .{ "gifhead o2 -grayscale", "GIF87a 585858" },
        .{ "o2 data -grayscale -background white", "{#585858 #808080}" },
        .{ "gifhead o2 -grayscale -background white", "GIF87a 585858" },
        .{ "z data -background #000000", "{#010101 #020201 #322802 #644f03 #7f6404 #806504 #c89d06 #fec807}" },
        .{ "z data -background #000000 -grayscale", "{#010101 #020202 #262626 #4b4b4b #5f5f5f #5f5f5f #959595 #bdbdbd}" },
        .{ "z data -background #ffffff", "{#fffefe #fffefd #fff4ce #ffe99d #ffe383 #ffe382 #ffd33c #ffc807}" },
        .{ "z data -background #ffffff -grayscale", "{#fefefe #fefefe #f2f2f2 #e5e5e5 #dedede #dddddd #cbcbcb #bdbdbd}" },
        .{ "z data -background #204080", "{#21417f #22427f #4c5b68 #787650 #908443 #908543 #cfab21 #ffc807}" },
        .{ "z data -background #204080 -grayscale", "{#404040 #404040 #585858 #717171 #7e7e7e #7f7f7f #a2a2a2 #bdbdbd}" },
        .{ "z data -grayscale", "{#bdbdbd #bdbdbd #bdbdbd #bdbdbd #bdbdbd #bdbdbd #bdbdbd #bdbdbd}" },
    });
    // 255 colors and the clear index fill the table of 256; one more is too many.
    _ = try h.eval(
        \\image create photo m -width 256 -height 1
        \\for {set x 0} {$x < 256} {incr x} { m put [format #%02x0000 $x] -to $x 0 }
    );
    try expectErrors(&h, &.{
        .{ "m data -format gif", "too many colors" },
        .{ "p data -format gi", "image string format \"gi\" is unknown" },
    });
    try expectAll(&h, &.{
        .{ "string range [m data -format gif -from 1 0] 0 5", "GIF89a" },
        .{ "image create photo back -data [p data -format gif]; back data", "{#ff0000 #00ff00 #0000ff} {#808080 #ffffff #000000}" },
    });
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

test "photo: a photo with no width has no height until a put, as in wish 8.6 (#962)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc sizes {o} {
        \\    image create photo z {*}$o
        \\    set r [list [image width z] [image height z] [z cget -width] [z cget -height]]
        \\    z put red -to 0 0 1 1
        \\    lappend r [image width z] [image height z]
        \\    z configure -width 4
        \\    lappend r [image width z] [image height z]
        \\    z configure -height 0
        \\    lappend r [image width z] [image height z]
        \\    z configure -width 0 -height 0
        \\    lappend r [image width z] [image height z]
        \\    image delete z
        \\    return $r
        \\}
    );
    // Each case: the options, and the sizes that wish 8.6.18 gives.
    const cases = [_][2][]const u8{
        .{ "-width 0 -height 5", "0 0 0 5 1 5 4 5 4 5 4 5" },
        .{ "-width 5 -height 0", "0 0 5 0 5 1 4 1 4 1 4 1" },
        .{ "-width 0", "0 0 0 0 1 1 4 1 4 1 4 1" },
        .{ "-height 5", "0 0 0 5 1 5 4 5 4 5 4 5" },
        .{ "-width 3 -height 2", "3 2 3 2 3 2 4 2 4 2 4 2" },
        .{ "", "0 0 0 0 1 1 4 1 4 1 4 1" },
    };
    for (cases) |c| {
        const cmd = try std.fmt.allocPrint(t.allocator, "sizes {{{s}}}", .{c[0]});
        defer t.allocator.free(cmd);
        try t.expectEqualStrings(c[1], try h.eval(cmd));
    }
    try t.expectEqualStrings("2 5", try h.eval("image create photo y -width 0 -height 5; y put {{red green}}; list [image width y] [image height y]"));
}

test "photo: copy with -from, -to, -zoom, -subsample, -shrink, and -compositingrule" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc sz {x} { return "[image width $x]x[image height $x]" }
        \\image create photo src -width 4 -height 4; src put red -to 0 0 4 4; src put blue -to 2 0 4 4; src put {{#00ff00}} -to 0 3
    );
    // Each expected value is the output of wish 8.6.14, in this order.
    const cases = [_][2][]const u8{
        .{ "image create photo d1; d1 copy src; list [sz d1] [d1 get 0 0] [d1 get 3 0] [d1 get 0 3]", "4x4 {255 0 0} {0 0 255} {0 255 0}" },
        .{ "image create photo d2; d2 copy src -from 2 0; list [sz d2] [d2 get 0 0]", "2x4 {0 0 255}" },
        .{ "image create photo d3; d3 copy src -from 0 0 2 2 -to 1 1; list [sz d3] [d3 get 1 1] [d3 get 0 0]", "3x3 {255 0 0} {0 0 0}" },
        .{ "image create photo d4; d4 copy src -zoom 2; list [sz d4] [d4 get 3 0] [d4 get 4 0]", "8x8 {255 0 0} {0 0 255}" },
        .{ "image create photo d5; d5 copy src -subsample 2; list [sz d5] [d5 get 1 0] [d5 get 0 1]", "2x2 {0 0 255} {255 0 0}" },
        .{ "image create photo d6; d6 copy src -subsample -1 1; list [sz d6] [d6 get 0 0] [d6 get 3 0]", "4x4 {0 0 255} {255 0 0}" },
        .{ "image create photo d7; d7 copy src -from 0 0 1 1 -to 0 0 3 2; list [sz d7] [d7 get 2 1]", "3x2 {255 0 0}" },
        .{ "image create photo d8 -width 10 -height 10; d8 copy src; sz d8", "10x10" },
        .{ "image create photo d9; d9 put black -to 0 0 8 8; d9 copy src -shrink; sz d9", "4x4" },
        .{ "image create photo da; da put black -to 0 0 8 8; da copy src -to 1 1 -shrink; sz da", "5x5" },
        .{ "image create photo e1; e1 copy src -from 1; sz e1", "3x3" },
        .{ "image create photo e2; e2 copy src -from 1 2 3; sz e2", "2x1" },
        .{ "image create photo e3; e3 copy src -to 1; sz e3", "5x5" },
        .{ "image create photo e4; e4 copy src -to 1 1 2; sz e4", "2x2" },
        .{ "image create photo e5; e5 copy src -zoom 2 3; sz e5", "8x12" },
        .{ "image create photo d; d copy src; d copy src -to 2 2; sz d", "6x6" },
        .{ "image create photo t -width 2 -height 1; t put red -to 0 0 1 1; image create photo db; db put white -to 0 0 2 1; db copy t; db get 1 0", "255 255 255" },
        .{ "d1 copy d1 -to 4 0; list [sz d1] [d1 get 7 0] [d1 get 4 0]", "8x4 {0 0 255} {255 0 0}" },
        .{ "image create photo f1; f1 copy src -subsample 0; sz f1", "0x0" },
        .{ "image create photo f2; f2 copy src -subsample -2 -2; list [sz f2] [f2 get 0 0] [f2 get 1 1]", "2x2 {0 0 255} {255 0 0}" },
        .{ "image create photo f3; f3 copy src -from 3 3 1 1; list [sz f3] [f3 get 0 0]", "2x2 {255 0 0}" },
        .{ "image create photo f4; f4 copy src -zoom 3 -subsample 2; sz f4", "6x6" },
        .{ "image create photo f5; f5 copy src -to 4 4 0 0; sz f5", "4x4" },
        .{ "list [catch {d1 copy src -from 5 5} m] $m", "1 {coordinates for -from option extend outside source image}" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
    // -compositingrule set puts the clear pixel of t: the alpha of dc at
    // 1 0 is 0, and overlay keeps the white of db.
    _ = try h.eval("image create photo dc; dc put white -to 0 0 2 1; dc copy t -compositingrule set");
    const dc = h.app.images.find("dc").?;
    try t.expectEqual(@as(u8, 0), dc.pixels[4 + 3]);
    try t.expectEqual(@as(u8, 255), h.app.images.find("db").?.pixels[4 + 3]);
}

test "photo: the errors of copy" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\image create photo src -width 4 -height 4
        \\image create photo d1
    );
    // Each message is the output of wish 8.6.14.
    const cases = [_][2][]const u8{
        .{ "d1 copy", "wrong # args: should be \"d1 copy source-image ?-compositingrule rule? ?-from x1 y1 x2 y2? ?-to x1 y1 x2 y2? ?-zoom x y? ?-subsample x y?\"" },
        .{ "d1 copy nope", "image \"nope\" doesn't exist or is not a photo image" },
        .{ "d1 copy src -bogus 1", "unrecognized option \"-bogus\": must be -compositingrule, -from, -shrink, -subsample, -to, or -zoom" },
        .{ "d1 copy src -from", "the \"-from\" option requires one to four integer values" },
        .{ "d1 copy src -zoom 0", "value(s) for the -zoom option must be positive" },
        .{ "d1 copy src -zoom x", "the \"-zoom\" option requires one or two integer values" },
        .{ "d1 copy src -compositingrule foo", "bad compositing rule \"foo\": must be overlay or set" },
        .{ "d1 copy src -compositingrule", "the \"-compositingrule\" option requires a value" },
        .{ "d1 copy src -from -1 0", "value(s) for the -from option must be non-negative" },
        .{ "d1 copy src -to -1 0", "value(s) for the -to option must be non-negative" },
        .{ "d1 copy src -subsample", "the \"-subsample\" option requires one or two integer values" },
        .{ "image create bitmap bm; d1 copy bm", "image \"bm\" doesn't exist or is not a photo image" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.evalError(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "photo: the tRNS key of a gray or an RGB PNG makes its pixels clear" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each PNG is 2 by 1: pixel 0 has the color of the key of its tRNS
    // chunk, and pixel 1 differs from it by one in the last sample.
    const cases = [_][2][]const u8{
        .{ "g4", "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABBAAAAAAUuc1XAAAAAnRSTlMAA++anIIAAAAKSURBVHicY7ACAAA8ADtGXRcXAAAAAElFTkSuQmCC" },
        .{ "g16", "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABEAAAAACB2fwVAAAAAnRSTlMSNC/TSV4AAAANSURBVHicYxAyETIFAAFCAI47CDOaAAAAAElFTkSuQmCC" },
        .{ "rgb8", "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAABnRSTlMACgAUAB7FNin/AAAAD0lEQVR4nGPgEpHjEpEHAAGEAHqcn8DWAAAAAElFTkSuQmCC" },
        .{ "rgb16", "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABEAIAAAAr0DSeAAAABnRSTlMBAgMEBQZektEWAAAAEUlEQVR4nGNgZGJmYWUDk+wAAPwALBTKHEIAAAAASUVORK5CYII=" },
    };
    for (cases) |c| {
        const script = try std.fmt.allocPrint(t.allocator, "image create photo {s} -data {s}", .{ c[0], c[1] });
        defer t.allocator.free(script);
        _ = try h.eval(script);
        const p = h.app.images.find(c[0]).?;
        t.expectEqual(@as(u8, 0), p.pixels[3]) catch |e| {
            std.debug.print("png {s}: pixel 0 is not clear\n", .{c[0]});
            return e;
        };
        t.expectEqual(@as(u8, 255), p.pixels[7]) catch |e| {
            std.debug.print("png {s}: pixel 1 is not opaque\n", .{c[0]});
            return e;
        };
    }
}

test "image: a delete of an import key leaves the image" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    for ([_][]const u8{ "bitmap", "photo" }) |kind| {
        const script = try std.fmt.allocPrint(t.allocator, "image create {s} i1; namespace export i1; namespace eval ns {{namespace import ::i1}}; rename ::ns::i1 {{}}; list [expr {{\"i1\" in [image names]}}] [image type i1] [i1 cget -file]", .{kind});
        defer t.allocator.free(script);
        const want = try std.fmt.allocPrint(t.allocator, "1 {s} {{}}", .{kind});
        defer t.allocator.free(want);
        try t.expectEqualStrings(want, try h.eval(script));
        _ = try h.eval("image delete i1; namespace delete ns");
    }
}

test "photo: the list format, get -withalpha, and transparency -alpha of Tk 9.1 in Tcl 9.1 mode" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // The expected texts are from tkImgListFormat.c and the tests of Tk 9.1.0.
    try expectAll(&h, &.{
        .{ "image create photo a -data {{snow@0.5 #A123} {{1 2 3 4} #fffefd#00}}; a data -format {default -colorformat rgba}", "{#fffafa80 #aa112233} {#01020304 #fffefd00}" },
        .{ "a data -format {default -colorformat list} -from 0 0 1 1", "{{255 250 250 128}}" },
        .{ "a data", "{#fffafa #aa1122} {#010203 #fffefd}" },
        .{ "a get 1 0 -withalpha", "170 17 34 51" },
        .{ "a transparency get 1 1 -alpha", "0" },
        .{ "a transparency set 1 1 200 -alpha; a transparency get 1 1 -alpha", "200" },
        .{ "image create photo b; b put red -to 0 0 3 2; list [image width b] [b get 2 1 -withalpha]", "3 {255 0 0 255}" },
        .{ "b put {}; image width b", "3" },
        .{ "llength [b configure]", "8" },
        .{ "b configure -metadata {dpi 100}; b cget -metadata", "dpi 100" },
        .{ "::ztk::priv::photostringmatch {{red blue} {red blue}}", "2 2" },
    });
    try expectErrors(&h, &.{
        .{ "a data -format {default -bogus}", "bad format option \"-bogus\": must be -colorformat" },
        .{ "a put yellow -format {default -colorformat rgb}", "bad format option \"-colorformat\": no options allowed" },
        .{ "a data -format {default -colorformat tkcolor}", "bad color format \"tkcolor\": must be rgb, rgba, or list" },
        .{ "a put {{white} {white white}}", "invalid row # 1: all rows must have the same number of elements" },
        .{ "a put {{blue red} {green bogus}}", "invalid color name \"bogus\"" },
        .{ "a put {{blue@0.5 blue@bogus}}", "invalid alpha suffix \"@bogus\": expected floating-point value" },
        .{ "a put {{{0 1 2 3} {254 255 256}}}", "invalid color name \"254 255 256\"" },
        .{ "a put {no real data} -format bogus", "image format \"bogus\" is not supported" },
        .{ "a put yellow -from 0 0 1 1", "unrecognized option \"-from\": must be -format, -metadata, or -to" },
        .{ "a get 0 0 -bogus", "unrecognized option \"-bogus\": must be -withalpha" },
        .{ "a transparency set 0 0 256 -alpha", "invalid alpha value \"256\": must be integer between 0 and 255" },
        .{ "a data -to", "unrecognized option \"-to\": must be -background, -format, -from, -grayscale, or -metadata" },
        .{ "a write x.ppm -format default", "image file format \"default\" has no file writing capability" },
        .{ "a read x.ppm -format default", "-file option isn't supported for default images" },
        .{ "image create photo c -metadata {a}", "value for \"-metadata\" not a dict" },
    });
}

test "photo: a GIF keeps the comment of -metadata in Tcl 9.1 mode" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    try expectAll(&h, &.{
        .{ "image create photo g -data {{red blue}} -metadata {comment hi}; image create photo h -data [g data -format gif]; h cget -metadata", "comment hi" },
        .{ "image create photo k -data [g data -format gif -metadata {}] -metadata {A 1}; k cget -metadata", "A 1" },
        .{ "k configure -data [g data -format gif]; k cget -metadata", "A 1 comment hi" },
    });
}

test "photo: two photos that the image page cannot hold together each show their own pixels (#2381)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A photo of 960 by 710 and one of 812 by 740: the page of 1024 by
    // 1024 holds one of them. The first comes from a copy of a deleted
    // photo, as in the photoOf of tools/desk-shots.tcl.
    _ = try h.eval(
        \\set p [image create photo -width 1920 -height 1420]
        \\$p put red -to 0 0 1920 1420
        \\set a [image create photo]
        \\$a copy $p -subsample 2 2
        \\image delete $p
        \\set b [image create photo -width 812 -height 740]
        \\$b put blue -to 0 0 812 740
        \\pack [label .a -image $a -bd 0] [label .b -image $b -bd 0] -side left
        \\update
        \\set s [image create photo -data [ztk::snapshot .]]
    );
    try t.expectEqualStrings("255 0 0", try h.eval("$s get [expr {[winfo x .a] + 400}] [expr {[winfo y .a] + 300}]"));
    try t.expectEqualStrings("0 0 255", try h.eval("$s get [expr {[winfo x .b] + 400}] [expr {[winfo y .b] + 300}]"));
}

test "photo: a copy of rows gives the pixels of the copy of each pixel (ztk#2427)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The same copy through the rows (zoom 1) and through each pixel
    // (zoom 1 with a -to region of the same size), with a part past the
    // edge, a -from region, and overlay with a clear pixel.
    try t.expectEqualStrings("1 1 1", try h.eval(
        \\image create photo s -width 4 -height 3
        \\s put {{#ff0000 #00ff00 #0000ff #ffffff} {#101010 #202020 #303030 #404040} {#505050 #606060 #707070 #808080}}
        \\s transparency set 1 1 1
        \\set out {}
        \\foreach opts {{-from 1 0 4 3 -to 2 1} {-to 3 2} {-from 0 0 4 3 -to 1 0 -compositingrule overlay}} {
        \\    image create photo a -width 5 -height 4
        \\    image create photo b -width 5 -height 4
        \\    foreach p {a b} {$p put #00ffff -to 0 0 5 4}
        \\    a copy s {*}$opts
        \\    set i [lsearch $opts -to]
        \\    set to [lrange $opts $i+1 $i+2]
        \\    set from [expr {[lsearch $opts -from] < 0 ? {0 0 4 3} : [lrange $opts 1 4]}]
        \\    lassign $to x y
        \\    lassign $from x0 y0 x1 y1
        \\    b copy s {*}[lreplace $opts $i $i+2 -to $x $y [expr {$x + $x1 - $x0}] [expr {$y + $y1 - $y0}]]
        \\    lappend out [expr {[a data] eq [b data] && [a transparency get 2 1] == [b transparency get 2 1]}]
        \\    image delete a b
        \\}
        \\set out
    ));
}

test "photo: a label asks for the new size when its photo changes size (ztk#2438)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("image create photo p -width 100 -height 50; label .l -image p -borderwidth 0 -padx 0 -pady 0 -highlightthickness 0; pack .l; update");
    try t.expectEqualStrings("100x50", try h.eval("list [winfo reqwidth .l]x[winfo reqheight .l]"));
    _ = try h.eval("p configure -width 300 -height 80; update");
    try t.expectEqualStrings("300x80", try h.eval("list [winfo reqwidth .l]x[winfo reqheight .l]"));
    _ = try h.eval("image create photo q -width 400 -height 90; p configure -width 0 -height 0; p copy q; update");
    try t.expectEqualStrings("400x90", try h.eval("list [winfo reqwidth .l]x[winfo reqheight .l]"));
    // ttk::label has the same rule.
    _ = try h.eval("ttk::label .t -image p -padding 0; pack .t; update; p configure -width 200 -height 60; update");
    try t.expectEqualStrings("200 60", try h.eval("list [winfo reqwidth .t] [winfo reqheight .t]"));
}

test "photo: copy with integers of more than 32 bits gives the errors of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("image create photo a -width 4 -height 4; image create photo b; proc go args {list [catch {b copy a {*}$args} m] $m [image width b] [image height b]}");
    const big = "1 {integer value too large to represent} 0 0";
    for ([_][]const u8{ "9223372036854775807", "9223372036854775807 1", "1 9223372036854775807", "-9223372036854775808", "4294967296", "99999999999999999999" }) |v| {
        for ([_][]const u8{ "-subsample", "-zoom", "-to", "-from" }) |o| {
            var buf: [120]u8 = undefined;
            try t.expectEqualStrings(big, try h.eval(try std.fmt.bufPrint(&buf, "go {s} {s}", .{ o, v })));
        }
    }
    try t.expectEqualStrings("1 {ARITH IOVERFLOW {integer value too large to represent}}", try h.eval("list [catch {b copy a -subsample 4294967296}] $::errorCode"));
    // 32 bits hold these: the high half is negative, as in wish.
    try t.expectEqualStrings("1 {value(s) for the -zoom option must be positive} 0 0", try h.eval("go -zoom 2147483648"));
    try t.expectEqualStrings("1 {value(s) for the -from option must be non-negative} 0 0", try h.eval("go -from 0 0 2147483648 3"));
    try t.expectEqualStrings("0 {} 3 3", try h.eval("go -zoom 2147483647 -to 0 0 3 3"));
    try t.expectEqualStrings("0 {} 3 3", try h.eval("go -subsample 2147483647"));
    try t.expectEqualStrings("0 {} 3 3", try h.eval("go -subsample -2147483648"));
}

test "photo: inuse sees canvas states, texts, menus, treeviews, image lists, and elements (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("image create photo i -width 5 -height 5; image create photo j -width 5 -height 5; proc use {} { list [image inuse i] [image inuse j] }");
    // The answers of wish 8.6.16 and 9.1.0.
    try expectAll(&h, &.{
        .{ "canvas .c; .c create image 5 5 -activeimage i -disabledimage j; use", "1 1" },
        .{ ".c itemconfigure 1 -activeimage {}; use", "0 1" },
        .{ ".c delete 1; use", "0 0" },
        .{ "text .t; .t image create end -image i; use", "1 0" },
        .{ ".t image configure 1.0 -image j; use", "0 1" },
        .{ ".t delete 1.0 end; use", "0 0" },
        .{ "menu .m -tearoff 0; .m add command -image i; .m add checkbutton -selectimage j; use", "1 1" },
        .{ ".m delete 0; use", "0 1" },
        .{ "destroy .m; use", "0 0" },
        .{ "ttk::treeview .v -columns a; .v insert {} end -id x -image i; use", "1 0" },
        .{ ".v item x -image {}; .v heading a -image i; .v tag configure q -image j; use", "0 0" },
        .{ "destroy .v; use", "0 0" },
        .{ "ttk::label .l -image {i active j}; use", "1 1" },
        .{ ".l configure -image {i {active !disabled} j}; use", "1 1" },
        .{ ".l configure -image {}; use", "0 0" },
        .{ "ttk::style element create E image {j active i}; use", "1 1" },
    });
}

test "photo: -format reads only the data of that format, also after the configure (#2502)" {
    inline for (.{ .v8_6, .v9_1 }) |level| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(level);
        _ = try h.eval(
            \\image create photo src -data [binary format a*c12 "P6\n2 2\n255\n" {255 0 0  0 0 255  255 255 255  0 0 0}]
            \\set ppm [src data -format ppm]
            \\set png [src data -format png]
            \\set gif [src data -format gif]
            \\image create photo i
        );
        // The errors of wish 8.6.16 and 9.1.0.
        try expectErrors(&h, &.{
            .{ "i configure -data $gif -format ppm", "couldn't recognize image data" },
            .{ "i configure -data $png -format gif", "couldn't recognize image data" },
            .{ "i put $png -format ppm", "couldn't recognize image data" },
            .{ "i configure -format gif -data $ppm", "couldn't recognize image data" },
        });
        try expectAll(&h, &.{
            .{ "image create photo i -data $gif -format GIF; image width i", "2" },
            .{ "image create photo i -format gif; image width i", "0" },
        });
        // The stored -format reads later data.
        try expectErrors(&h, &.{.{ "i configure -data $ppm", "couldn't recognize image data" }});
        try expectErrors(&h, &.{.{ "image create photo k -format xx; k configure -data $ppm", "image format \"xx\" is not supported" }});
        // A new -format reads the data again.
        try expectAll(&h, &.{
            .{ "i configure -format ppm; i get 1 0", "0 0 255" },
            .{ "i put green -to 3 3; i configure -format PPM; image width i", "2" },
        });
    }
}

test "photo: the file comes before the data, and an empty -file or -data reads nothing (#2502)" {
    inline for (.{ .v8_6, .v9_1 }) |level| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(level);
        _ = try h.eval(
            \\proc ::ztk::priv::readbinary {f} { binary format a*c6 "P6\n1 2\n255\n" {255 0 0  0 255 0} }
            \\image create photo src -width 3 -height 1
            \\set d [src data -format png]
            \\proc size {} { list [image width i] [image height i] }
        );
        // The sizes of wish 8.6.16 and 9.1.0: the file is 1 by 2, and the data 3 by 1.
        try expectAll(&h, &.{
            .{ "image create photo i -file a.ppm -file {}; size", "0 0" },
            .{ "image create photo i -file a.ppm -data $d; size", "1 2" },
            .{ "i configure -data $d; size", "1 2" },
            .{ "i configure -file {}; size", "3 1" },
            .{ "i configure -data {}; list [size] [i cget -data]", "{3 1} {}" },
            .{ "image create photo i -data $d -file a.ppm; size", "1 2" },
            .{ "i configure -data {}; size", "1 2" },
            .{ "i configure -file {}; list [size] [i cget -file]", "{1 2} {}" },
        });
    }
}

test "photo: put of image data with clear pixels replaces the pixels (#2502)" {
    inline for (.{ .v8_6, .v9_1 }) |level| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(level);
        _ = try h.eval("image create photo s; s put {{red blue}}; s transparency set 1 0 1; set png [s data -format png]; image create photo d; d put {{white white}}; d put $png");
        try t.expectEqualStrings("0 1 {255 0 0}", try h.eval("list [d transparency get 0 0] [d transparency get 1 0] [d get 0 0]"));
    }
}

test "photo: put fills, clips, and checks its region at Tk 8.6 (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v8_6);
    _ = try h.eval(
        \\proc new {} { image create photo i; i put {{black white black} {black black black}} }
        \\set data {{red blue} {white black} {#0f0 #123}}
        \\new
    );
    // The pixels and the errors of wish 8.6.16.
    try expectAll(&h, &.{
        .{ "i put $data -to 0 0 5 1; i data -from 0 0 5 1", "{#ff0000 #0000ff #ff0000 #0000ff #ff0000}" },
        .{ "new; i put $data -to 3 3 0 0; i data", "{#ff0000 #0000ff #ff0000} {#ffffff #000000 #ffffff} {#00ff00 #112233 #00ff00}" },
        .{ "new; i put $data -to 1 1 2 2; i data", "{#000000 #ffffff #000000} {#000000 #ff0000 #000000}" },
        .{ "new; i put $data -to 2 2 2 4; i data", "{#000000 #ffffff #000000} {#000000 #000000 #000000}" },
        .{ "new; i put red -to 1 1 3; list [image width i] [image height i] [i get 2 2]", "3 3 {255 0 0}" },
        .{ "new; i put red -t 1; i data", "{#000000 #ffffff #000000} {#000000 #ff0000 #000000}" },
        .{ "new; i put red -to 0x2 1; i get 2 1", "255 0 0" },
        .{ "new; i put {}; i data", "{#000000 #ffffff #000000} {#000000 #000000 #000000}" },
    });
    try expectErrors(&h, &.{
        .{ "i put red -to", "the \"-to\" option requires one to four integer values" },
        .{ "i put red -to x", "the \"-to\" option requires one to four integer values" },
        .{ "i put red -to -1 -1", "value(s) for the -to option must be non-negative" },
        .{ "i put red -to 1.5 1", "expected integer but got \"1.5\"" },
        .{ "i put red -to 1 2 3 4 5", "wrong # args: should be \"i put data ?-option value ...?\"" },
        .{ "i put red -bogus", "unrecognized option \"-bogus\": must be -format, or -to" },
        .{ "i put red -format {}", "image format \"\" is not supported" },
        .{ "i put {{red bogus}}", "can't parse color \"bogus\"" },
        .{ "i put {{red} {red blue}}", "all elements of color list must have the same number of elements" },
        .{ "i put \"\\{\"", "unmatched open brace in list" },
    });
    // A bad color changes no pixel.
    try t.expectEqualStrings("{#000000 #ffffff #000000} {#000000 #000000 #000000}", try h.eval("i data"));
}

test "photo: a block past a fixed side does not grow the photo along the other side (#2502)" {
    inline for (.{ .v8_6, .v9_1 }) |level| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(level);
        _ = try h.eval("proc new {o} { image create photo i {*}$o }; proc size {} { list [image width i] [image height i] }; image create photo j; j put {{blue blue}}");
        // The sizes of wish 8.6.16 and 9.1.0.
        try expectAll(&h, &.{
            .{ "new {-width 3}; i put red -to 8 5; size", "0 0" },
            .{ "new {-width 3}; i put red -to 3 0; size", "0 0" },
            .{ "new {-width 3}; i put red -to 2 1; size", "3 2" },
            .{ "new {-width 3}; i copy j -to 8 5; size", "0 0" },
            .{ "new {-width 3}; i copy j -to 2 5; size", "3 6" },
            .{ "new {-width 3}; i copy j -to 8 5 -shrink; size", "3 6" },
            .{ "new {-height 3}; i put red -to 8 5; size", "0 0" },
            .{ "new {-height 3}; i copy j -to 5 5 9 9; size", "0 0" },
            .{ "new {-height 3}; i put green -to 0 0 3 1; i put red -to 8 5; size", "3 3" },
        });
    }
}

test "photo: a label measures again when an empty photo replaces its photo (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc sizes {} { update; list [winfo reqwidth .l] [winfo reqwidth .t] }
        \\image create photo e
        \\label .l -image e; ttk::label .t -image e; pack .l .t
        \\set empty [sizes]
        \\image create photo e -width 40 -height 40
        \\set full [sizes]
        \\image create photo e
    );
    try t.expectEqualStrings("1 1", try h.eval("list [expr {$full ne $empty}] [expr {[sizes] eq $empty}]"));
}

test "photo: copy and read take option prefixes, a late name, and each form of an integer (#2502)" {
    inline for (.{ .v8_6, .v9_1 }) |level| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(level);
        _ = try h.eval(
            \\proc ::ztk::priv::readbinary {f} { binary format a*c12 "P6\n2 2\n255\n" {255 0 0  0 0 255  255 255 255  0 0 0} }
            \\image create photo j; j put {{blue blue}}
            \\proc run {args} { image create photo i; i {*}$args; list [image width i] [image height i] }
        );
        // The sizes and the errors of wish 8.6.16 and 9.1.0.
        try expectAll(&h, &.{
            .{ "run copy j -fr 0 0 1 1", "1 1" },
            .{ "run copy j -sub 2", "1 1" },
            .{ "run copy j -zo 2", "4 2" },
            .{ "run copy j -t 1 -sh", "3 2" },
            .{ "run copy j -compo o; run copy j -c se", "2 1" },
            .{ "run copy -to 1 1 j", "3 2" },
            .{ "run copy j -to 0x1 1", "3 2" },
            .{ "run read a.ppm -fr 1 1", "1 1" },
            .{ "run read a.ppm -from 1; list [run read a.ppm -from 0 0 1] [run read a.ppm -from 2 2 0 0]", "{1 1} {2 2}" },
            .{ "run read -shrink a.ppm", "2 2" },
            .{ "run read a.ppm -shrink -from 2 1", "0 0" },
            .{ "run read a.ppm -to 1; list [run read a.ppm -to 1] [run read a.ppm -to 1 1 2 2]", "{3 3} {3 3}" },
        });
        try expectErrors(&h, &.{
            .{ "run copy j j", "wrong # args: should be \"i copy source-image ?-compositingrule rule? ?-from x1 y1 x2 y2? ?-to x1 y1 x2 y2? ?-zoom x y? ?-subsample x y?\"" },
            .{ "run copy j -bogus", "unrecognized option \"-bogus\": must be -compositingrule, -from, -shrink, -subsample, -to, or -zoom" },
            .{ "run copy j -compo {}", "ambiguous compositing rule \"\": must be overlay or set" },
            .{ "run copy j -zoom 1.5", "expected integer but got \"1.5\"" },
            .{ "run read a.ppm b.ppm", "wrong # args: should be \"i read fileName ?-option value ...?\"" },
            .{ "run read a.ppm -format", "the \"-format\" option requires a value" },
            .{ "run read a.ppm -to -1 0", "value(s) for the -to option must be non-negative" },
            .{ "run read a.ppm -from 0 0 3 3", "coordinates for -from option extend outside source image" },
        });
    }
}

test "bitmap image: the options take a prefix of one name (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("image create bitmap i -fore red");
    // The answers of wish 8.6.16 and 9.1.0.
    try expectAll(&h, &.{
        .{ "i cget -fore", "red" },
        .{ "i configure -back blue; i cget -background", "blue" },
        .{ "i configure -ba", "-background {} {} {} blue" },
    });
    try expectErrors(&h, &.{
        .{ "i cget -f", "ambiguous option \"-f\"" },
        .{ "i cget -", "unknown option \"-\"" },
        .{ "i configure -bogus 1 -fore", "unknown option \"-bogus\"" },
        .{ "i configure -fore red -back", "value for \"-back\" missing" },
    });
}

test "options: a boolean takes each number of Tcl (#2502)" {
    inline for (.{ .v8_6, .v9_1 }) |level| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(level);
        // The answers of wish 8.6.16 and 9.1.0.
        _ = try h.eval(
            \\image create photo i -width 1 -height 1
            \\entry .e; text .t; frame .f; panedwindow .p; .p add .f; toplevel .w
            \\ttk::treeview .v -columns a; .v insert {} end -id q
            \\proc all {v} {
            \\    i transparency set 0 0 $v
            \\    .e configure -exportselection $v
            \\    .t configure -undo $v
            \\    .p paneconfigure .f -hide $v
            \\    wm overrideredirect .w $v
            \\    .v column a -stretch $v
            \\    .v item q -open $v
            \\    grid propagate .f $v
            \\    list [i transparency get 0 0] [.e cget -exportselection] [.t cget -undo] [.p panecget .f -hide] [wm overrideredirect .w] [.v column a -stretch] [grid propagate .f]
            \\}
        );
        for ([_][]const u8{ "1", "2", "-1", "0x1", "1.5", "1e3", "{ 1 }", "99999999999999999999", "0b1", "tr", "ye", "Y", "on", "inf" }) |v| {
            const cmd = try std.fmt.allocPrint(t.allocator, "all {s}", .{v});
            defer t.allocator.free(cmd);
            try expectAll(&h, &.{.{ cmd, "1 1 1 1 1 1 1" }});
        }
        for ([_][]const u8{ "0", "0x0", "00", "0.0", "of", "N", "f" }) |v| {
            const cmd = try std.fmt.allocPrint(t.allocator, "all {s}", .{v});
            defer t.allocator.free(cmd);
            try expectAll(&h, &.{.{ cmd, "0 0 0 0 0 0 0" }});
        }
        for ([_][]const u8{ "o", "{}", "nan", "{ true}", "truex", "1x" }) |v| {
            const cmd = try std.fmt.allocPrint(t.allocator, ".e configure -exportselection {s}", .{v});
            defer t.allocator.free(cmd);
            _ = try h.evalError(cmd);
        }
    }
    // The canvas and the scrollbar of Tk 8.6 take only 0, 1, and the words.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v8_6);
    _ = try h.eval("canvas .c; .c configure -confine tr");
    try expectErrors(&h, &.{.{ ".c configure -confine 2", "expected boolean value but got \"2\"" }});
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(".c configure -confine 2");
}

test "photo: image delete and a new image of the name run the delete traces of the command (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc log {args} { lappend ::log $args [image inuse i] }
        \\proc new {script} { set ::log {}; image create photo i -width 5 -height 5; trace add command i delete $script }
        \\proc there {} { expr {"i" in [image names]} }
    );
    // The answers of wish 8.6.16 and 9.1.0: the image is there in the trace.
    try expectAll(&h, &.{
        .{ "new log; image delete i; list $log [there]", "{{::i {} delete} 0} 0" },
        .{ "new log; image create photo i -width 6; list $log [there] [trace info command i]", "{{::i {} delete} 0} 1 {}" },
        .{ "new log; image create bitmap i; set log", "{::i {} delete} 0" },
        .{ "new log; rename i k; image delete i; list $log [info commands k]", "{{::k {} delete} 0} {}" },
        // A trace that deletes the image, where wish can end with a
        // memory error, or its command.
        .{ "new {image delete i; list}; image delete i; there", "0" },
        .{ "new {rename i {}; list}; image delete i; there", "0" },
        .{ "new {image delete i; list}; image create photo i -width 7; list [there] [i cget -width]", "1 7" },
        .{ "new {error foo}; image delete i; there", "0" },
    });
}

test "photo: a -gamma of 0 or less reads as 1.0 (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The answers of wish 8.6.16 and 9.1.0.
    try t.expectEqualStrings("1.0 1.0 2.5 1.0", try h.eval("image create photo p; lmap g {0 -1 2.5 0.0} { p configure -gamma $g; p cget -gamma }"));
}

test "photo: image create photo {} makes an image with an empty name (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The answers of wish 8.6.16 and 9.1.0.
    try expectAll(&h, &.{
        .{ "image create photo {} -width 4 -height 4", "" },
        .{ "list [expr {{} in [image names]}] [image type {}] [image width {}]", "1 photo 4" },
        .{ "{} configure -width 7; image width {}", "7" },
        .{ "label .l; pack .l; update; image inuse {}", "0" },
        .{ "image delete {}; expr {{} in [image names]}", "0" },
        .{ "string match image* [image create photo -width 3]", "1" },
    });
}

test "photo: an overlay copy of two half-clear pixels is the exact over (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // The exact values are 213.4 63.0 54.7 with the alpha 178. Tk 8.6 and
    // 9.1 give 148 43 37: docs/differences.md has the difference.
    try expectAll(&h, &.{
        .{ "image create photo s -data {{{222 49 52 164}}}; image create photo d -data {{{114 224 86 40}}}; d copy s; d get 0 0 -withalpha", "213 63 54 178" },
        .{ "d copy s -compositingrule set; d get 0 0 -withalpha", "222 49 52 164" },
    });
}

test "photo: an image that the read of its file deletes stays allocated until the command ends (ztk#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The read deletes the image and makes another one, as a trace on
    // `open` can. The new image keeps its size of 0 by 0.
    _ = try h.eval(
        \\set ppm "P6\n9 9\n255\n[string repeat x 243]"
        \\proc ::ztk::priv::readbinary args {image delete i; image create photo z; return $::ppm}
        \\image create photo i -width 4 -height 4
    );
    _ = try h.eval("i configure -file f");
    try t.expectEqualStrings("0 0 0", try h.eval("list [image width z] [image height z] [expr {{i} in [image names]}]"));
    _ = try h.eval("image create photo i; i read f");
    try t.expectEqualStrings("0 0 0", try h.eval("list [image width z] [image height z] [expr {{i} in [image names]}]"));
    // The same for a bitmap, for `rename`, and for a read that sets -file
    // of its image.
    _ = try h.eval(
        \\set xbm "#define a_width 8\n#define a_height 1\nstatic char a_bits\[\] = {0xff};"
        \\proc ::ztk::priv::readbinary args {rename b {}; image create photo z; return $::xbm}
        \\image create bitmap b
        \\b configure -file f
    );
    try t.expectEqualStrings("0 0 0", try h.eval("list [image width z] [image height z] [expr {{b} in [image names]}]"));
    try t.expectEqualStrings("couldn't recognize data in image file \"first\"", try h.evalError(
        \\proc ::ztk::priv::readbinary args {
        \\    proc ::ztk::priv::readbinary args {return $::ppm}
        \\    i configure -file [string repeat other 40]
        \\    return bad
        \\}
        \\image create photo i
        \\i configure -file first
    ));
}

test "photo: a read that makes an image with the name of the new one leaves one image (ztk#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set ppm "P6\n9 9\n255\n[string repeat x 243]"
        \\proc ::ztk::priv::readbinary args {image create photo zz -width 2 -height 2; return $::ppm}
        \\image create photo zz -file f
    );
    try t.expectEqualStrings("zz 9 9", try h.eval("list [lsearch -all -inline [image names] zz] [image width zz] [image height zz]"));
}

test "photo: a photo of more than 8192 pixels on a side keeps its size and its pixels" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const wide =
        \\set ppm "P6\n10000 2\n255\n[string repeat \x01\x02\x03 20000]"
        \\proc ::ztk::priv::readbinary args {return $::ppm}
        \\image create photo dot -width 1 -height 1
        \\dot put red
        \\set out {}
        \\foreach cmd {
        \\    {p put red -to 0 0 1 1}
        \\    {p put red -to 0 0 9 3}
        \\    {p put {{red green} {red green}}}
        \\    {p put "P6\n1 1\n255\nabc"}
        \\    {p copy dot}
        \\    {p copy dot -to 3 3 6 6}
        \\} {
        \\    image create photo p -file f
        \\    eval $cmd
        \\    lappend out [image width p] [p get 9999 1]
        \\}
        \\image delete p
        \\set out
    ;
    const want = "10000 {1 2 3} 10000 {1 2 3} 10000 {1 2 3} 10000 {1 2 3} 10000 {1 2 3} 10000 {1 2 3}";
    try t.expectEqualStrings(want, try h.eval(wide));
    // The picture fits also in an empty photo, by copy, read, and put.
    const whole =
        \\image create photo p -file f
        \\set out {}
        \\foreach cmd {{q copy p} {q copy p -shrink} {q read f} {q read f -shrink} {q put $ppm}} {
        \\    image create photo q
        \\    eval $cmd
        \\    lappend out [image width q] [q get 9999 1]
        \\}
        \\set out
    ;
    const want2 = "10000 {1 2 3} 10000 {1 2 3} 10000 {1 2 3} 10000 {1 2 3} 10000 {1 2 3}";
    try t.expectEqualStrings(want2, try h.eval(whole));
    // A part that does not fit is an error, and the photo stays as it is.
    const full = "not enough free memory for image buffer: this photo grows to at most 10000 by 8192 pixels";
    _ = try h.eval("image create photo q");
    for ([_][]const u8{ "q copy p -to 1 0", "q copy p -zoom 2", "q read f -to 1 0", "q put $ppm -to 1 0" }) |c| {
        try t.expectEqualStrings(full, try h.evalError(c));
        try t.expectEqualStrings("0 0", try h.eval("list [image width q] [image height q]"));
    }
    // A photo of a set size takes the part that is inside it.
    try t.expectEqualStrings("5 1 {1 2 3}", try h.eval("q configure -width 5 -height 1; q copy p -zoom 2; list [image width q] [image height q] [q get 4 0]"));
    try h.it.setTclVersion(.v9_1);
    try t.expectEqualStrings(want, try h.eval(wide));
    try t.expectEqualStrings(want2, try h.eval(whole));
    try t.expectEqualStrings(full, try h.evalError("image create photo q; q put $ppm -to 1 0"));
    // An empty region of -to grows no photo.
    try t.expectEqualStrings("0", try h.eval("q put red -to 5 5 5 5; image width q"));
}

test "photo: a widget shows an image whose name has a space" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The -image of a Tk widget is one name. The -image of a ttk widget
    // and of a tab is a list whose first element is the name.
    _ = try h.eval(
        \\image create photo {my img} -width 40 -height 30
        \\image create photo {odd\{img} -width 20 -height 10
        \\label .a -image {my img} -borderwidth 0 -padx 0 -pady 0 -highlightthickness 0
        \\ttk::label .b -image {{my img}} -padding 0
        \\ttk::label .c -image [list {my img} disabled {my img}] -padding 0
        \\ttk::label .d -image [list {odd\{img}] -padding 0
        \\ttk::notebook .n
        \\frame .n.f
        \\.n add .n.f -image {{my img}}
        \\ttk::notebook .m
        \\frame .m.f
        \\.m add .m.f
        \\pack .a .b .c .d .n .m
        \\update
    );
    try t.expectEqualStrings("{40 30} {40 30} {40 30} {20 10}", try h.eval("lmap w {.a .b .c .d} {list [winfo reqwidth $w] [winfo reqheight $w]}"));
    try t.expectEqualStrings("1", try h.eval("expr {[winfo reqheight .n] >= [winfo reqheight .m] + 10}"));
    try t.expectEqualStrings("1", try h.eval("image inuse {my img}"));
    // A new size of the image reaches the widgets.
    _ = try h.eval("{my img} configure -width 60; update");
    try t.expectEqualStrings("60 60", try h.eval("list [winfo reqwidth .a] [winfo reqwidth .b]"));
    // The words of a Tk widget are one name, and a bad list is an error.
    try t.expectEqualStrings("image \"my img x\" doesn't exist", try h.evalError("label .x -image {my img x}"));
    try t.expectEqualStrings("image \"my\" doesn't exist", try h.evalError("ttk::label .x -image {my img}"));
    try t.expectEqualStrings("unmatched open brace in list", try h.evalError("ttk::label .x -image \\{"));
}
