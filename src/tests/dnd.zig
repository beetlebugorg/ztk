//! Tests of `tkdnd::drop_target` with the headless backend, which
//! records the types of the window and queues the phases of a drag.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "dnd: a drop of files and of text on a target and on its child" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 200 -height 100
        \\pack .f
        \\label .f.l -text in
        \\place .f.l -x 0 -y 0 -width 50 -height 50
        \\set ::log {}
        \\tkdnd::drop_target register .f DND_Files
        \\bind .f <<DropEnter>> {lappend ::log enter}
        \\bind .f <<DropLeave>> {lappend ::log leave}
        \\bind .f <<Drop:DND_Files>> {lappend ::log files [llength %D]}
        \\bind .f <<Drop>> {lappend ::log drop %D}
    );
    try h.update();
    try t.expect(h.head.drop_types.files and !h.head.drop_types.text);
    // The label is not a target, so its parent .f takes the drop.
    h.head.dragAt(h.win, .enter, 10, 10, "", "");
    h.head.dragAt(h.win, .over, 20, 20, "", "");
    h.head.dragAt(h.win, .drop, 20, 20, "C:/a b/x.txt\x00C:/y.png", "");
    try h.update();
    try t.expectEqualStrings("enter leave files 2 drop {{C:/a b/x.txt} C:/y.png}", try h.eval("set ::log"));
    // .f takes no text, so a drop of text has no target.
    _ = try h.eval("set ::log {}");
    h.head.dragAt(h.win, .enter, 10, 10, "", "");
    h.head.dragAt(h.win, .drop, 10, 10, "", "hello");
    try h.update();
    try t.expectEqualStrings("enter leave", try h.eval("set ::log"));
    _ = try h.eval("tkdnd::drop_target register .f {DND_Files DND_Text}; set ::log {}");
    h.head.dragAt(h.win, .drop, 10, 10, "", "hello there");
    try h.update();
    try t.expectEqualStrings("drop {hello there}", try h.eval("set ::log"));
    _ = try h.eval("tkdnd::drop_target unregister .f");
    try t.expect(!h.head.drop_types.files and !h.head.drop_types.text);
}

test "dnd: the drop test gives the types of the target under the pointer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f -width 200 -height 100
        \\pack .f -padx 50 -pady 50
        \\label .f.l -text in
        \\place .f.l -x 0 -y 0 -width 50 -height 50
        \\tkdnd::drop_target register .f DND_Text
        \\tkdnd::drop_target register .f.l DND_Files
        \\set ::log {}
        \\foreach w {.f .f.l} { bind $w <<DropEnter>> {lappend ::log enter %W} }
    );
    try h.update();
    const DropTypes = @import("../platform/platform.zig").DropTypes;
    const at = struct {
        fn f(hh: *Harness, x: f32, y: f32, offer: DropTypes) DropTypes {
            const d = hh.head.drop_test.?;
            return d.call(d.ctx, hh.win, x, y, offer);
        }
    }.f;
    const both: DropTypes = .{ .files = true, .text = true };
    // The margin of the window has no target.
    try t.expectEqual(DropTypes{}, at(&h, 10, 10, both));
    try t.expectEqual(DropTypes{ .files = true }, at(&h, 60, 60, both));
    // The label takes no text, so its parent gets it.
    try t.expectEqual(DropTypes{ .text = true }, at(&h, 60, 60, .{ .text = true }));
    try t.expectEqual(DropTypes{ .text = true }, at(&h, 150, 120, both));
    try t.expectEqual(DropTypes{}, at(&h, 150, 120, .{ .files = true }));
    // The enter goes to the widget that accepts the kind of the source.
    h.head.push(.{ .drop = .{ .window = h.win, .phase = .enter, .x = 60, .y = 60, .offers_files = false } });
    try h.update();
    try t.expectEqualStrings("enter .f", try h.eval("set ::log"));
}

test "dnd: the errors of the arguments" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("tkdnd::drop_target register .nope"));
    try t.expectEqualStrings("bad type \"DND_Color\": must be DND_Files, DND_Text, or *", try h.evalError("tkdnd::drop_target register . DND_Color"));
    try t.expectEqualStrings("bad option \"list\": must be register or unregister", try h.evalError("tkdnd::drop_target list ."));
}

test "dnd: a drag checks its options" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("a drag needs -files or -text", try h.evalError("ztk::dnd drag ."));
    try t.expectEqualStrings("bad option \"-url\": must be -command, -files, -image, -move, or -text", try h.evalError("ztk::dnd drag . -url x"));
    try t.expectEqualStrings("expected boolean value but got \"x\"", try h.evalError("ztk::dnd drag . -text a -move x"));
}

test "dnd: an in-app drag from one widget to a target of the same window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\label .src -text drag
        \\label .dst -text here
        \\place .src -x 0 -y 0 -width 50 -height 30
        \\place .dst -x 100 -y 0 -width 50 -height 30
        \\. configure -width 200 -height 100
        \\set ::log {}
        \\tkdnd::drop_target register .dst DND_Text
        \\bind .dst <<DropEnter>> {lappend ::log enter}
        \\bind .dst <<DropLeave>> {lappend ::log leave}
        \\bind .dst <<DropPosition>> {lappend ::log pos %x %y %X}
        \\bind .dst <<Drop:DND_Text>> {lappend ::log text %D}
        \\bind .src <B1-Motion> {ztk::dnd drag .src -text "a b" -move 1 -command {lappend ::log end}}
        \\bind .src <ButtonRelease-1> {lappend ::log release}
        \\update
        \\ztk::inject . motion 10 10
        \\ztk::inject . press 1 10 10
        \\ztk::inject . motion 20 10 -state 256
        \\ztk::inject . motion 110 12 -state 256
        \\ztk::inject . release 1 110 12
        \\update
    );
    try t.expectEqualStrings("enter pos 10 12 110 leave text {a b} end move release", try h.eval("set ::log"));
    // Escape cancels, and a release off each target gives none.
    _ = try h.eval(
        \\set ::log {}
        \\ztk::inject . press 1 10 10
        \\ztk::inject . motion 110 12 -state 256
        \\ztk::inject . key Escape
        \\ztk::inject . release 1 110 12
        \\ztk::inject . press 1 10 10
        \\ztk::inject . motion 30 12 -state 256
        \\ztk::inject . release 1 30 12
        \\update
    );
    try t.expectEqualStrings("enter pos 10 12 110 leave end none release end none release", try h.eval("set ::log"));
}

test "dnd: the files of a drop of the web page are a mount that ztk::dnd read reads" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const dnd = @import("../dnd.zig");
    const Entry = @import("ztcl").zipwrite.Entry;
    const paths = try dnd.mountFiles(h.app, &[_]Entry{
        .{ .name = "notes.txt", .data = "line one\nline two\n" },
        .{ .name = "a/../notes.txt", .data = "x" },
        .{ .name = "..", .data = "" },
    });
    defer h.app.gpa.free(paths);
    try t.expectEqualStrings("//zipfs:/drop/1/notes.txt\x00//zipfs:/drop/1/a_.._notes.txt\x00//zipfs:/drop/1/file", paths);
    try t.expectEqualStrings("line one\nline two\n", try h.eval("ztk::dnd read //zipfs:/drop/1/notes.txt"));
    try t.expectEqualStrings("read \"//zipfs:/drop/1/nope\": no such file or directory", try h.evalError("ztk::dnd read //zipfs:/drop/1/nope"));
    // The files of the oldest drop go when a drop past the kept count comes.
    var k: usize = 0;
    while (k < dnd.kept_drops) : (k += 1) {
        const p = try dnd.mountFiles(h.app, &[_]Entry{.{ .name = "b.txt", .data = "b" }});
        h.app.gpa.free(p);
    }
    try t.expectEqualStrings("1 b", try h.eval("list [catch {ztk::dnd read //zipfs:/drop/1/notes.txt}] [ztk::dnd read //zipfs:/drop/5/b.txt]"));
    const big = try h.app.gpa.alloc(u8, dnd.max_file_bytes + 1);
    defer h.app.gpa.free(big);
    try t.expectError(error.TooLarge, dnd.mountFiles(h.app, &[_]Entry{.{ .name = "big", .data = big }}));
}

test "dnd: a finger on a drag source starts an in-app drag, and the list does not scroll" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x200
        \\listbox .lb
        \\for {set i 0} {$i < 100} {incr i} {.lb insert end row$i}
        \\label .dst -text here
        \\place .lb -x 0 -y 0 -width 150 -height 200
        \\place .dst -x 200 -y 0 -width 100 -height 200
        \\set ::log {}
        \\tkdnd::drop_target register .dst DND_Text
        \\bind .dst <<Drop:DND_Text>> {lappend ::log %D}
        \\bind .lb <B1-Motion> {ztk::dnd drag .lb -text [.lb get 0] -command {lappend ::log}}
        \\update
    );
    h.head.touch(h.win, 1, .began, 50, 100);
    var i: u32 = 1;
    while (i <= 10) : (i += 1) {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, 50 + 20 * @as(f32, @floatFromInt(i)), 100 - 5 * @as(f32, @floatFromInt(i)));
    }
    h.head.touch(h.win, 1, .ended, 250, 50);
    try h.update();
    try t.expectEqualStrings("row0 copy", try h.eval("set ::log"));
    try t.expectEqualStrings("0.0", try h.eval("lindex [.lb yview] 0"));
}

/// The pixels of a box of an image that differ from the background of
/// the window (the pixel at the bottom right corner).
fn darkIn(img: anytype, x0: u32, y0: u32, w: u32, h: u32) usize {
    const bg = img.pixels[((img.height - 1) * img.width + img.width - 1) * 4 ..][0..3];
    var n: usize = 0;
    var y = y0;
    while (y < @min(y0 + h, img.height)) : (y += 1) {
        var x = x0;
        while (x < @min(x0 + w, img.width)) : (x += 1) {
            const p = img.pixels[(y * img.width + x) * 4 ..][0..3];
            var d: u32 = 0;
            for (p, bg) |a, b| d = @max(d, if (a > b) a - b else b - a);
            if (d > 30) n += 1;
        }
    }
    return n;
}

test "dnd: the frame in the middle of a drag shows the dragged rows of a list at the pointer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 320x200
        \\listbox .lb -height 6 -exportselection 0
        \\.lb insert end Apples Bread Cheese Dates
        \\place .lb -x 0 -y 0 -width 120 -height 120
        \\.lb selection set 0
        \\.lb selection set 2
        \\bind .lb <B1-Motion> {ztk::dnd drag .lb -text [.lb get 0] -command {set ::end}}
        \\update
    );
    try h.update();
    // The text of a row that is not selected, as the dragged row is once
    // the press selects it, and the empty place where the pointer goes.
    const row = try h.eval("lindex [.lb bbox 1] 1");
    const ry = try std.fmt.parseInt(u32, row, 10);
    const shown = h.head.image(h.win).?;
    const before: struct { width: u32, height: u32, pixels: []u8 } = .{ .width = shown.width, .height = shown.height, .pixels = try t.allocator.dupe(u8, shown.pixels) };
    defer t.allocator.free(before.pixels);
    const src_dark = darkIn(before, 0, ry, 120, 14);
    try t.expect(src_dark > 20);
    try t.expectEqual(@as(usize, 0), darkIn(before, 180, 120, 120, 60));
    _ = try h.eval(
        \\ztk::inject . motion 10 5
        \\ztk::inject . press 1 10 5
        \\ztk::inject . motion 20 8 -state 256
        \\ztk::inject . motion 190 130 -state 256
    );
    try h.update();
    // The row is under the pointer: the picture has the text of the row,
    // at 85 % opacity, at the place of the grab.
    const during = h.head.image(h.win).?;
    const pic_dark = darkIn(during, 180, 120, 120, 60);
    try t.expect(pic_dark * 2 > src_dark);
    try t.expectEqualStrings("dnd-source", try h.eval("ztk::class .lb"));
    var faded: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.params[3] > 0.8 and q.params[3] < 0.9) faded += 1;
    }
    try t.expect(faded > 0);
    // Escape ends the drag; with reduced motion the picture goes at once.
    _ = try h.eval(
        \\ztk::animate reduce 1
        \\ztk::inject . key Escape
        \\ztk::inject . release 1 190 130
    );
    try h.update();
    try t.expectEqualStrings("", try h.eval("ztk::class .lb"));
    try t.expectEqual(@as(usize, 0), darkIn(h.head.image(h.win).?, 180, 120, 120, 60));
}

test "dnd: a tree, a text, a canvas, and entries give the boxes of the dragged items" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\ttk::treeview .tv -show tree -height 4
        \\.tv insert {} end -id a -text Alpha
        \\.tv insert {} end -id b -text Beta
        \\.tv insert {} end -id c -text Gamma
        \\.tv selection set {a c}
        \\text .tx -width 20 -height 4
        \\.tx insert end "one two three\nfour five six"
        \\.tx tag add sel 1.4 2.4
        \\canvas .cv -width 120 -height 80 -highlightthickness 0
        \\.cv create rectangle 20 20 60 50 -fill red
        \\place .tv -x 0 -y 0 -width 150 -height 100
        \\place .tx -x 0 -y 120 -width 200 -height 80
        \\place .cv -x 250 -y 0
        \\entry .en -exportselection 0; .en insert end "hello world"; .en selection range 6 11
        \\ttk::entry .te -exportselection 0; .te insert end "hello world"; .te selection range 6 11
        \\place .en -x 0 -y 220 -width 150
        \\place .te -x 200 -y 220 -width 150
        \\update
    );
    try h.update();
    const Case = struct { path: []const u8, x: i32, y: i32, pieces: usize, count: usize };
    // The tree: the selected item under the point and the other selected
    // item. The text: the two lines of the selection, one piece. The
    // canvas: the rectangle under the point, with its outline (bbox).
    const ent_x = try std.fmt.parseInt(i32, try h.eval("expr {[lindex [.en bbox 7] 0] + 1}"), 10);
    const tent_x = try std.fmt.parseInt(i32, try h.eval("expr {[lindex [.te bbox 7] 0] + 1}"), 10);
    const tv_y = try std.fmt.parseInt(i32, try h.eval("expr {[lindex [.tv bbox a] 1] + 4}"), 10);
    const tx = try h.eval("lassign [.tx bbox 1.6] x y; list [expr {$x + 2}] [expr {$y + 4}]");
    var it = std.mem.tokenizeScalar(u8, tx, ' ');
    const tx_x = try std.fmt.parseInt(i32, it.next().?, 10);
    const tx_y = try std.fmt.parseInt(i32, it.next().?, 10);
    const cases = [_]Case{
        .{ .path = ".tv", .x = 20, .y = tv_y, .pieces = 2, .count = 2 },
        .{ .path = ".tx", .x = tx_x, .y = tx_y, .pieces = 1, .count = 1 },
        .{ .path = ".cv", .x = 30, .y = 30, .pieces = 1, .count = 1 },
        .{ .path = ".en", .x = ent_x, .y = 8, .pieces = 1, .count = 1 },
        .{ .path = ".te", .x = tent_x, .y = 8, .pieces = 1, .count = 1 },
    };
    for (cases) |c| {
        const w = h.app.find(c.path).?;
        var items: @import("../dragimage.zig").Items = .{};
        w.class.drag_items.?(w, c.x, c.y, &items);
        var pieces: usize = 0;
        for (items.piece[0..items.n]) |p| pieces = @max(pieces, @as(usize, p) + 1);
        try t.expectEqual(c.pieces, pieces);
        try t.expectEqual(c.count, items.count);
        if (std.mem.eql(u8, c.path, ".tx")) try t.expectEqual(@as(usize, 2), items.n);
        if (std.mem.eql(u8, c.path, ".cv")) try t.expectEqual(@as(i32, 42), items.boxes[0].w);
    }
    // An entry: the selection "world" only, and nothing off the selection.
    const en = h.app.find(".en").?;
    var sel: @import("../dragimage.zig").Items = .{};
    en.class.drag_items.?(en, ent_x, 8, &sel);
    const w0 = try std.fmt.parseInt(i32, try h.eval("lindex [.en bbox 6] 0"), 10);
    try t.expectEqual(w0, sel.boxes[0].x);
    var off: @import("../dragimage.zig").Items = .{};
    en.class.drag_items.?(en, 2, 8, &off);
    try t.expectEqual(@as(usize, 0), off.n);
}

test "dnd: the picture of a drag of the system is the picture of the items in premultiplied BGRA" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 320x200
        \\listbox .lb -height 6 -exportselection 0
        \\.lb insert end Apples Bread Cheese Dates
        \\place .lb -x 0 -y 0 -width 120 -height 120
        \\.lb selection set 0
        \\.lb selection set 2
        \\image create photo red -width 10 -height 10
        \\red put #ff0000 -to 0 0 10 10
        \\update
    );
    try h.update();
    const dnd = @import("../dnd.zig");
    const w = h.app.find(".lb").?;
    var items: @import("../dragimage.zig").Items = .{};
    w.class.drag_items.?(w, 20, 12, &items);
    try t.expectEqual(@as(usize, 2), items.count);

    // Two rows in a stack, with the shadow and the badge, at scale 2.
    const p = (try dnd.systemPicture(h.app, w, items, 20, 12, "", 2)).?;
    defer h.app.gpa.free(p.pixels);
    try t.expectEqual(@as(f32, 2), p.scale);
    try t.expectEqual(@as(usize, p.width) * p.height * 4, p.pixels.len);
    // The row is about 100 logical pixels wide; the picture holds it at
    // scale 2, and not the whole room around it.
    try t.expect(p.width >= 200 and p.width < 2 * (120 + 2 * 48));
    try t.expect(p.hot_x >= 0 and p.hot_x < p.width and p.hot_y >= 0 and p.hot_y < p.height);
    // The pixel under the pointer is the row: covered, at the opacity of
    // the picture.
    const at = (@as(usize, @intCast(p.hot_y)) * p.width + @as(usize, @intCast(p.hot_x))) * 4;
    try t.expect(p.pixels[at + 3] > 150);
    // Premultiplied: no channel is above the alpha.
    var i: usize = 0;
    while (i < p.pixels.len) : (i += 4) {
        const a = p.pixels[i + 3];
        try t.expect(p.pixels[i] <= a and p.pixels[i + 1] <= a and p.pixels[i + 2] <= a);
    }

    // A photo: red at the hot spot, in the order B, G, R, A.
    const q = (try dnd.systemPicture(h.app, w, items, 20, 12, "red", 2)).?;
    defer h.app.gpa.free(q.pixels);
    const c = (@as(usize, @intCast(q.hot_y)) * q.width + @as(usize, @intCast(q.hot_x))) * 4;
    try t.expect(q.pixels[c + 2] > 180 and q.pixels[c] < 30 and q.pixels[c + 1] < 30);
    try t.expect(q.pixels[c + 3] > 180);
    try t.expect(q.width >= 20 and q.width < 20 + 2 * 2 * 48);
}

/// The y of the insert line in the last frame (a box of 2 pixels of
/// height and of at least `min_w` of width), or null.
fn insertLineY(h: *Harness, min_w: f32) ?f32 {
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == @backingInt(@import("../scene.zig").Kind.box) and q.rect[3] == 2 and q.rect[2] >= min_w) return q.rect[1] + 1;
    }
    return null;
}

test "dnd: a list that is a drop target shows the insert line at the gap nearest the pointer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 320x200
        \\listbox .a -exportselection 0
        \\.a insert end Apples Bread
        \\listbox .b -exportselection 0
        \\.b insert end One Two Three Four
        \\place .a -x 0 -y 0 -width 120 -height 120
        \\place .b -x 160 -y 0 -width 120 -height 120
        \\tkdnd::drop_target register .b DND_Text
        \\bind .a <B1-Motion> {ztk::dnd drag .a -text [.a get 0]}
        \\update
    );
    try h.update();
    const b = try h.eval(".b bbox 2");
    var it = std.mem.tokenizeScalar(u8, b, ' ');
    _ = it.next();
    const ry = try std.fmt.parseFloat(f32, it.next().?);
    _ = it.next();
    const rh = try std.fmt.parseFloat(f32, it.next().?);
    // Over the source, which is no target: no line.
    _ = try h.eval(
        \\ztk::inject . motion 10 12
        \\ztk::inject . press 1 10 12
        \\ztk::inject . motion 20 14 -state 256
    );
    try h.update();
    try t.expect(insertLineY(&h, 100) == null);
    // The upper half of row 2 of the target: the gap before it.
    var buf: [96]u8 = undefined;
    _ = try h.eval(try std.fmt.bufPrint(&buf, "ztk::inject . motion 200 {d} -state 256", .{@as(i32, @intFromFloat(ry + 2))}));
    try h.update();
    try t.expectEqual(@as(?f32, ry), insertLineY(&h, 100));
    // The lower half: the gap after it.
    _ = try h.eval(try std.fmt.bufPrint(&buf, "ztk::inject . motion 200 {d} -state 256", .{@as(i32, @intFromFloat(ry + rh - 2))}));
    try h.update();
    try t.expectEqual(@as(?f32, ry + rh), insertLineY(&h, 100));
    // The drop ends the line.
    _ = try h.eval(try std.fmt.bufPrint(&buf, "ztk::inject . release 1 200 {d}", .{@as(i32, @intFromFloat(ry + rh - 2))}));
    try h.update();
    try t.expect(insertLineY(&h, 100) == null);
}

test "dnd: timers run during a drag of the system, and a script can destroy its window" {
    const Drag = struct {
        const plat = @import("../platform/platform.zig");
        var app: *@import("../app.zig").App = undefined;

        /// A drag that ends when the script sets `done`.
        fn start(_: *anyopaque, _: *plat.Window, d: plat.DragData) plat.DragAction {
            const p = d.pump.?;
            for (0..1000) |_| {
                if (!p.call(p.ctx)) return .none;
                const v = app.it.eval("set ::done") catch return .none;
                if ((v.asInt() orelse 0) == 1) return .move;
            }
            return .none;
        }
    };
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    Drag.app = h.app;
    var vtable = h.app.platform.vtable.*;
    vtable.dragStart = Drag.start;
    const old = h.app.platform.vtable;
    h.app.platform.vtable = &vtable;
    defer h.app.platform.vtable = old;
    _ = try h.eval(
        \\toplevel .t
        \\label .t.l -text x
        \\pack .t.l
        \\set ::log {}
        \\set ::done 0
        \\after 1 {lappend ::log [ztk::dnd drag .t.l -text again -command {lappend ::log no}]}
        \\after 2 {destroy .t.l; lappend ::log gone}
        \\after 3 {destroy .t; update; set ::done 1}
    );
    _ = try h.eval("update idletasks");
    try t.expectEqualStrings("move", try h.eval("ztk::dnd drag .t.l -text data -move 1 -command {lappend ::log end}"));
    // The second drag gives an empty string and runs no command.
    try t.expectEqualStrings("{} gone end move", try h.eval("set ::log"));
    _ = try h.eval("label .l -text x; pack .l; update; set ::done 0; after 1 {set ::done 1}");
    try t.expectEqualStrings("move", try h.eval("ztk::dnd drag .l -text data"));
    // The end of the app ends the drag.
    _ = try h.eval("set ::done 0; after 1 {destroy .}; after 60000 {set ::done 1}");
    try t.expectEqualStrings("none", try h.eval("ztk::dnd drag .l -text data"));
}
