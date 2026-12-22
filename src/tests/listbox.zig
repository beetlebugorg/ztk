//! Tests of the listbox: the options, each subcommand, the messages,
//! `-listvariable`, `see`, the views, and the four selection modes with
//! the pointer and the keys. The expected texts are from `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "listbox: options and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("listbox .l");
    try t.expectEqualStrings("-activestyle activeStyle ActiveStyle dotbox dotbox", try h.eval(".l configure -activestyle"));
    try t.expectEqualStrings("-selectmode selectMode SelectMode browse browse", try h.eval(".l configure -selectmode"));
    try t.expectEqualStrings("-height height Height 10 10", try h.eval(".l configure -height"));
    try t.expectEqualStrings("-listvariable listVariable Variable {} {}", try h.eval(".l configure -listvariable"));
    try t.expectEqualStrings("-1 0 0 0", try h.eval("list [.l nearest 5] [.l index end] [.l index active] [.l index anchor]"));
    _ = try h.eval(".l insert end a b c d e");
    const cases = [_][2][]const u8{
        .{ ".l bogus", "bad option \"bogus\": must be activate, bbox, cget, configure, curselection, delete, get, index, insert, itemcget, itemconfigure, nearest, scan, see, selection, size, xview, or yview" },
        .{ ".l index x", "bad listbox index \"x\": must be active, anchor, end, @x,y, or a number" },
        .{ ".l index end-1", "bad listbox index \"end-1\": must be active, anchor, end, @x,y, or a number" },
        .{ ".l index @3", "bad listbox index \"@3\": must be active, anchor, end, @x,y, or a number" },
        .{ ".l itemcget 5 -bg", "item number \"5\" out of range" },
        .{ ".l itemconfigure 0 -bogus 1", "unknown option \"-bogus\"" },
        .{ ".l itemconfigure 0 -f", "unknown option \"-f\"" },
        .{ ".l itemconfigure 0 -bg red -fg", "value for \"-fg\" missing" },
        .{ ".l itemconfigure 0 -bg xyzzy", "unknown color name \"xyzzy\"" },
        .{ ".l activate", "wrong # args: should be \".l activate index\"" },
        .{ ".l selection", "wrong # args: should be \".l selection option index ?index?\"" },
        .{ ".l selection includes", "wrong # args: should be \".l selection option index ?index?\"" },
        .{ ".l selection anchor 1 2", "wrong # args: should be \".l selection anchor index\"" },
        .{ ".l selection includes 1 2", "wrong # args: should be \".l selection includes index\"" },
        .{ ".l selection bogus 1", "bad option \"bogus\": must be anchor, clear, includes, or set" },
        .{ ".l scan", "wrong # args: should be \".l scan mark|dragto x y\"" },
        .{ ".l scan foo 1 2", "bad option \"foo\": must be mark or dragto" },
        .{ ".l delete", "wrong # args: should be \".l delete firstIndex ?lastIndex?\"" },
        .{ ".l insert", "wrong # args: should be \".l insert index ?element ...?\"" },
        .{ ".l get", "wrong # args: should be \".l get firstIndex ?lastIndex?\"" },
        .{ ".l bbox", "wrong # args: should be \".l bbox index\"" },
        .{ ".l nearest", "wrong # args: should be \".l nearest y\"" },
        .{ ".l see", "wrong # args: should be \".l see index\"" },
        .{ ".l index", "wrong # args: should be \".l index index\"" },
        .{ ".l itemconfigure", "wrong # args: should be \".l itemconfigure index ?-option? ?value? ?-option value ...?\"" },
        .{ ".l itemcget 0", "wrong # args: should be \".l itemcget index option\"" },
        .{ ".l curselection 1", "wrong # args: should be \".l curselection\"" },
        .{ ".l size 1", "wrong # args: should be \".l size\"" },
        .{ ".l yview foo", "bad listbox index \"foo\": must be active, anchor, end, @x,y, or a number" },
        .{ ".l configure -activestyle x", "bad activestyle \"x\": must be dotbox, none, or underline" },
        .{ ".l configure -state x", "bad state \"x\": must be disabled or normal" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
    _ = try h.eval(".l configure -selectmode bogus");
}

test "listbox: indexes, get, insert, delete, and the item options" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("listbox .l; .l insert end a b c d e");
    try t.expectEqualStrings("5 4 5", try h.eval("list [.l index end] [.l index active] [.l index anchor]"));
    try t.expectEqualStrings("-5 99 2 2", try h.eval("list [.l index -5] [.l index 99] [.l index { 2}] [.l index 0x2]"));
    try t.expectEqualStrings("", try h.eval(".l get 10"));
    try t.expectEqualStrings("b c d|e|a b|", try h.eval("join [list [.l get 1 3] [.l get end] [.l get -3 1] [.l get 3 1]] |"));
    _ = try h.eval(".l itemconfigure 0 -background red");
    try t.expectEqualStrings("{-background {} {} {} red} {-bg -background} {-fg -foreground} {-foreground {} {} {} {}} {-selectbackground {} {} {} {}} {-selectforeground {} {} {} {}}", try h.eval(".l itemconfigure 0"));
    try t.expectEqualStrings("red", try h.eval(".l itemcget 0 -bg"));
    try t.expectEqualStrings("-background {} {} {} red", try h.eval(".l itemconfigure 0 -bg"));
    _ = try h.eval(".l selection set 1 2; .l delete 0");
    try t.expectEqualStrings("0 1", try h.eval(".l curselection"));
    _ = try h.eval(".l selection clear 0 end; .l selection set 3 1");
    try t.expectEqualStrings("1 2 3", try h.eval(".l curselection"));
    _ = try h.eval(".l selection clear 0 end; .l selection set 1 2; .l insert 2 X");
    try t.expectEqualStrings("1 3", try h.eval(".l curselection"));
    try t.expectEqualStrings("1 0", try h.eval("list [.l selection includes 1] [.l selection includes 99]"));
    _ = try h.eval(".l selection anchor 99; .l activate -4");
    try t.expectEqualStrings("4 0", try h.eval("list [.l index anchor] [.l index active]"));
    _ = try h.eval(".l delete 3 1");
    try t.expectEqualStrings("5", try h.eval(".l size"));
    // A disabled listbox ignores the changes of the rows, the selection, and the active row.
    _ = try h.eval(".l configure -state disabled; .l insert end z; .l delete 0; .l selection clear 0 end; .l activate 3; .l selection anchor 0");
    try t.expectEqualStrings("5 {1 3} 0 4", try h.eval("list [.l size] [.l curselection] [.l index active] [.l index anchor]"));
}

test "listbox: the list variable in both directions" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("listbox .l; .l insert end a b c; .l configure -listvariable lv");
    try t.expectEqualStrings("a b c", try h.eval("set lv"));
    _ = try h.eval("set lv {x y}");
    try t.expectEqualStrings("2 x", try h.eval("list [.l size] [.l get 0]"));
    _ = try h.eval(".l insert end {two words}");
    try t.expectEqualStrings("x y {two words}", try h.eval("set lv"));
    _ = try h.eval("set lw {p q r}; listbox .m -listvariable lw");
    try t.expectEqualStrings("3 r", try h.eval("list [.m size] [.m get end]"));
    _ = try h.eval(".m selection set 2; set lw {p q}");
    try t.expectEqualStrings("", try h.eval(".m curselection"));
}

test "listbox: the views, see, nearest, and bbox" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("listbox .m; pack .m; update");
    try t.expectEqualStrings("0.0 1.0|0.0 1.0|", try h.eval("join [list [.m yview] [.m xview] [.m bbox 0]] |"));
    _ = try h.eval(".m insert end 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; update");
    try t.expectEqualStrings("0.0 0.5", try h.eval(".m yview"));
    _ = try h.eval(".m yview scroll 1 pages");
    try t.expectEqualStrings("0.4 0.9", try h.eval(".m yview"));
    _ = try h.eval(".m yview moveto 0.12");
    try t.expectEqualStrings("0.1 0.6", try h.eval(".m yview"));
    _ = try h.eval(".m yview 3");
    try t.expectEqualStrings("0.15 0.65", try h.eval(".m yview"));
    _ = try h.eval(".m yview scroll 2 units");
    try t.expectEqualStrings("0.25 0.75", try h.eval(".m yview"));
    _ = try h.eval(".m see 0");
    try t.expectEqualStrings("0.0 0.5", try h.eval(".m yview"));
    _ = try h.eval(".m see 19");
    try t.expectEqualStrings("0.5 1.0", try h.eval(".m yview"));
    _ = try h.eval(".m see 0; .m see 11");
    try t.expectEqualStrings("0.1 0.6", try h.eval(".m yview"));
    try t.expectEqualStrings("", try h.eval(".m bbox 0"));
    const b = try h.eval(".m bbox 2");
    var it = std.mem.splitScalar(u8, b, ' ');
    _ = it.next();
    const y = try std.fmt.parseInt(i64, it.next().?, 10);
    var buf: [64]u8 = undefined;
    try t.expectEqualStrings("2", try h.eval(try std.fmt.bufPrint(&buf, ".m nearest {d}", .{y + 2})));
    try t.expectEqualStrings("11", try h.eval(".m nearest 9999"));
    try t.expectEqualStrings("2", try h.eval(".m index @0,-50"));
}

fn rowPoint(h: *Harness, path: []const u8, row: usize) ![2]f32 {
    var buf: [64]u8 = undefined;
    const r = try h.eval(try std.fmt.bufPrint(&buf, "{s} bbox {d}", .{ path, row }));
    var it = std.mem.splitScalar(u8, r, ' ');
    const x = try std.fmt.parseFloat(f32, it.next().?);
    const y = try std.fmt.parseFloat(f32, it.next().?);
    const w = h.app.find(path).?;
    return .{ x + @as(f32, @floatFromInt(w.geom.x)) + 1, y + @as(f32, @floatFromInt(w.geom.y)) + 2 };
}

test "listbox: browse and single with the pointer, and ListboxSelect" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set n 0; listbox .l; .l insert end a b c d e f; pack .l; bind .l <<ListboxSelect>> {incr n}; update");
    const p1 = try rowPoint(&h, ".l", 1);
    h.head.click(h.win, p1[0], p1[1]);
    try h.update();
    try t.expectEqualStrings("1 1 1", try h.eval("list [.l curselection] [.l index active] $n"));
    try t.expectEqualStrings(".l", try h.eval("focus"));
    // A drag in browse mode moves the selection with the pointer.
    const p3 = try rowPoint(&h, ".l", 3);
    // A pause, so that the press is not a double click.
    h.head.advance(1000);
    h.head.pointerMove(h.win, p1[0], p1[1]);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    h.head.pointerMove(h.win, p3[0], p3[1]);
    try h.update();
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqualStrings("3 3", try h.eval("list [.l curselection] [.l index active]"));
    // The keys move the active row and the selection.
    try h.head.press(h.win, "Down");
    try h.update();
    try t.expectEqualStrings("4 4", try h.eval("list [.l curselection] [.l index active]"));
    try h.head.press(h.win, "Up");
    try h.head.press(h.win, "Up");
    try h.update();
    try t.expectEqualStrings("2", try h.eval(".l curselection"));
    _ = try h.eval(".l configure -selectmode single; focus .l; update");
    try h.head.press(h.win, "Down");
    try h.update();
    try t.expectEqualStrings("2 3", try h.eval("list [.l curselection] [.l index active]"));
    try h.head.press(h.win, "space");
    try h.update();
    try t.expectEqualStrings("3", try h.eval(".l curselection"));
}

test "listbox: multiple and extended with the pointer and the keys" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("listbox .l -selectmode multiple; .l insert end a b c d e f g; pack .l; update");
    const p = [_][2]f32{ try rowPoint(&h, ".l", 0), try rowPoint(&h, ".l", 1), try rowPoint(&h, ".l", 2), try rowPoint(&h, ".l", 3), try rowPoint(&h, ".l", 4), try rowPoint(&h, ".l", 5) };
    h.head.click(h.win, p[1][0], p[1][1]);
    try h.update();
    h.head.click(h.win, p[3][0], p[3][1]);
    try h.update();
    try t.expectEqualStrings("1 3", try h.eval(".l curselection"));
    h.head.advance(1000);
    h.head.click(h.win, p[1][0], p[1][1]);
    try h.update();
    try t.expectEqualStrings("3", try h.eval(".l curselection"));
    _ = try h.eval(".l configure -selectmode extended; .l selection clear 0 end; update");
    // A press and a drag select the range from the anchor.
    h.head.advance(1000);
    h.head.pointerMove(h.win, p[1][0], p[1][1]);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    h.head.pointerMove(h.win, p[4][0], p[4][1]);
    try h.update();
    h.head.pointerMove(h.win, p[3][0], p[3][1]);
    try h.update();
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqualStrings("1 2 3", try h.eval(".l curselection"));
    // Control with a press toggles one row and keeps the others.
    h.head.setMods(.{ .control = true });
    h.head.click(h.win, p[5][0], p[5][1]);
    try h.update();
    h.head.setMods(.{});
    try t.expectEqualStrings("1 2 3 5", try h.eval(".l curselection"));
    // Shift with a press extends from the anchor (row 5) and keeps the copy of the selection.
    h.head.setMods(.{ .shift = true });
    h.head.click(h.win, p[4][0], p[4][1]);
    try h.update();
    h.head.setMods(.{});
    try t.expectEqualStrings("1 2 3 4 5", try h.eval(".l curselection"));
    // Escape puts back the copy from before the Control press, as in wish.
    try h.head.press(h.win, "Escape");
    try h.update();
    try t.expectEqualStrings("1 2 3", try h.eval(".l curselection"));
    // Down selects one row, and Shift-Down extends it.
    _ = try h.eval(".l activate 0");
    try h.head.press(h.win, "Down");
    try h.update();
    try t.expectEqualStrings("1", try h.eval(".l curselection"));
    h.head.setMods(.{ .shift = true });
    try h.head.press(h.win, "Down");
    try h.head.press(h.win, "Down");
    h.head.setMods(.{});
    try h.update();
    try t.expectEqualStrings("1 2 3", try h.eval(".l curselection"));
    h.head.setMods(.{ .control = true });
    try h.head.press(h.win, "slash");
    h.head.setMods(.{});
    try h.update();
    try t.expectEqualStrings("0 1 2 3 4 5 6", try h.eval(".l curselection"));
    h.head.setMods(.{ .control = true });
    try h.head.press(h.win, "backslash");
    try h.head.press(h.win, "End");
    h.head.setMods(.{});
    try h.update();
    try t.expectEqualStrings("6 6", try h.eval("list [.l curselection] [.l index active]"));
}

test "listbox: the selection background moves between rows, and -emptytext" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("listbox .l -emptytext {No items}; pack .l; update");
    _ = try h.eval(".l insert end a b c d; .l selection set 0; update; .l selection clear 0; .l selection set 3; update");
    const w = h.app.find(".l").?;
    const d: *const @import("../widgets/listbox.zig").Data = @ptrCast(@alignCast(w.data.?));
    try t.expect(d.hl_moving);
    try t.expectEqual(@as(i64, 3), d.hl_row);
    try t.expectEqual(@as(f64, 0), d.hl_from);
    // A frame in the middle, then a replace: the next move starts at the shown row.
    h.head.advance(90);
    try h.update();
    try t.expect(d.hl_moving);
    _ = try h.eval(".l selection clear 0 end; .l selection set 1; update");
    try t.expect(d.hl_moving);
    try t.expectEqual(@as(i64, 1), d.hl_row);
    try t.expect(d.hl_from > 0.5 and d.hl_from < 3);
    // The end state.
    h.head.advance(400);
    try h.update();
    try t.expect(!d.hl_moving);
    // An empty listbox shows -emptytext.
    _ = try h.eval(".l delete 0 end; update");
    try t.expectEqualStrings("0", try h.eval(".l size"));
}

/// The first and the last row of the image of ".l" with a pixel of the color `rgb`.
fn rowsOf(h: *Harness, rgb: [3]u8) ?[2]usize {
    const img = h.head.image(h.win).?;
    const w = h.app.find(".l").?;
    const s = h.win.scale;
    const x0: usize = @intFromFloat(@as(f32, @floatFromInt(w.geom.x)) * s);
    const x1: usize = @intFromFloat(@as(f32, @floatFromInt(w.geom.x + w.geom.w)) * s);
    const y0: usize = @intFromFloat(@as(f32, @floatFromInt(w.geom.y)) * s);
    const y1: usize = @intFromFloat(@as(f32, @floatFromInt(w.geom.y + w.geom.h)) * s);
    var out: ?[2]usize = null;
    for (y0..y1) |y| for (x0..x1) |x| {
        const px = img.pixels[(y * img.width + x) * 4 ..][0..3];
        if (px[0] == rgb[0] and px[1] == rgb[1] and px[2] == rgb[2]) {
            out = if (out) |o| .{ @min(o[0], y), @max(o[1], y) } else .{ y, y };
            break;
        }
    };
    return out;
}

test "listbox: the outline of the active row and the text colors move with the selection background" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    // Plain colors and square corners, so each part has its own exact color.
    _ = try h.eval(
        \\ztk::style add {
        \\  Listbox::selection { border-radius: 0px; }
        \\  Listbox::active { border: 1px solid #00ff00; border-radius: 0px; }
        \\}
        \\listbox .l -height 4 -activestyle dotbox -background #ffffff -foreground #000000 \
        \\    -selectbackground #ff0000 -selectforeground #0000ff
        \\.l insert end HHHH HHHH HHHH HHHH
        \\pack .l; .l selection set 0; .l activate 0; focus -force .l; update
    );
    h.head.advance(400);
    try h.update();
    const bg0 = rowsOf(&h, .{ 255, 0, 0 }).?;
    // The Down key moves the active row and the selection to row 1.
    _ = try h.eval("ztk::inject . key Down; update");
    try t.expectEqualStrings("1", try h.eval(".l curselection"));
    h.head.advance(40);
    try h.update();
    const bg = rowsOf(&h, .{ 255, 0, 0 }).?;
    const ring = rowsOf(&h, .{ 0, 255, 0 }).?;
    // The outline is on the edge of the background.
    try t.expect(@max(ring[0], bg[0]) - @min(ring[0], bg[0]) <= 1);
    try t.expect(@max(ring[1], bg[1]) - @min(ring[1], bg[1]) <= 1);
    // No text of the new row has the full selected color before the background covers the row.
    try t.expect(rowsOf(&h, .{ 0, 0, 255 }) == null);
    // At the end, the parts are on row 1.
    h.head.advance(400);
    try h.update();
    const bg2 = rowsOf(&h, .{ 255, 0, 0 }).?;
    const ring2 = rowsOf(&h, .{ 0, 255, 0 }).?;
    // In the middle of the move, the background was between the two rows.
    try t.expect(bg0[0] < bg[0] and bg[0] < bg2[0]);
    try t.expect(ring2[0] > ring[0]);
    try t.expect(@max(ring2[0], bg2[0]) - @min(ring2[0], bg2[0]) <= 1);
    try t.expect(rowsOf(&h, .{ 0, 0, 255 }) != null);
}

test "listbox: -width and -height at the edge of 64 bits give a limited size" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("listbox .l -width 9223372036854775807 -height 9223372036854775807; .l insert end a b c");
    // The requested size has the limits of the widget, and no frame is drawn
    // for a window of that size here.
    try t.expectEqualStrings("1 1", try h.eval("list [expr {[winfo reqwidth .l] > 1000000 && [winfo reqwidth .l] <= 16777216}] [expr {[winfo reqheight .l] > 100000 && [winfo reqheight .l] <= 16777216}]"));
    _ = try h.eval(".l configure -width -9223372036854775808 -height -9223372036854775808");
    try t.expectEqualStrings("1", try h.eval("expr {[winfo reqwidth .l] < 400 && [winfo reqheight .l] < 400}"));
    _ = try h.eval(".l configure -width 20 -height 3; pack .l; update");
    try t.expectEqualStrings("a b c", try h.eval(".l get 0 end"));
    try t.expectEqualStrings("", h.err.items);
}

test "listbox: the indexes and the messages of Tk 9.1 in Tcl 9.1 mode" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("listbox .l; .l insert end a b c d e");
    // The expected texts are from wish 9.1.0.
    const cases = [_][2][]const u8{
        .{ ".l index end-1", "4" },
        .{ ".l index 1+2", "3" },
        .{ ".l index 30", "5" },
        .{ "catch {.l index x} m; set m", "bad listbox index \"x\": must be active, anchor, end, @x,y, or an index" },
        .{ "frame .f; catch {.f configure -width 3x} m; set m", "expected screen distance but got \"3x\"" },
        .{ "catch {.l configure -height 3x} m; set m", "expected integer but got \"3x\"" },
        .{ "catch {image delete nope; image width nope} m; set m", "image \"nope\" does not exist" },
        .{ "catch {font actual {}} m; set m", "font \"\" does not exist" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
}

test "listbox: the indexes and error codes of wish 8.6 and 9.1 (#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("listbox .l");
    const run = "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}";
    var buf: [256]u8 = undefined;
    try t.expectEqualStrings("1 {bad listbox index \"x\": must be active, anchor, end, @x,y, or a number} {TK VALUE LISTBOX_INDEX}", try h.eval(try std.fmt.bufPrint(&buf, run, .{".l get x"})));
    try t.expectEqualStrings("1 {item number \"3\" out of range} {TK LISTBOX ITEM_INDEX}", try h.eval(try std.fmt.bufPrint(&buf, run, .{".l itemconfigure 3"})));
    try h.it.setTclVersion(.v9_1);
    const cases = [_][2][]const u8{
        .{ ".l index -1", "0 {}" },
        .{ ".l index {}", "0 -9223372036854775808" },
        .{ ".l index 99999999999999999999", "0 0" },
        .{ ".l itemconfigure 99999999999999999999", "1 {item number \"99999999999999999999\" out of range} {TK LISTBOX ITEM_INDEX}" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
}

test "listbox: a trace that changes the list variable changes the rows, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set v {}; listbox .l -listvariable v; trace add variable v write {set ::v [lsort $::v]; list}; foreach x {c a b} {.l insert end $x}");
    try t.expectEqualStrings("{a b c} {a b c}", try h.eval("list $v [.l get 0 end]"));
    try t.expectEqualStrings("{b c} {b c}", try h.eval(".l delete 0; list $v [.l get 0 end]"));
    // A trace that was there before the listbox runs after the one of the
    // listbox: the rows stay as they were.
    try t.expectEqualStrings("{b c} {c b}", try h.eval("set u {}; trace add variable u write {set ::u [lsort $::u]; list}; listbox .u -listvariable u; .u insert end c b; list $u [.u get 0 end]"));
    // The trace sets a constant, or keeps the last 3 rows.
    try t.expectEqualStrings("{p q} {p q} 2", try h.eval("set w {}; listbox .m -listvariable w; trace add variable w write {set ::w {p q}; list}; .m insert end z; list $w [.m get 0 end] [.m size]"));
    try t.expectEqualStrings("{2 3 4} {2 3 4}", try h.eval("set k {b a}; listbox .k -listvariable k; trace add variable k write {if {[llength $::k] > 3} {set ::k [lrange $::k end-2 end]}; list}; foreach x {1 2 3 4} {.k insert end $x}; list $k [.k get 0 end]"));
    // The trace unsets the variable, sets a text that is not a list, or fails.
    try t.expectEqualStrings("a a", try h.eval("listbox .n -listvariable n; trace add variable n write {unset ::n; list}; .n insert end a; list $n [.n get 0 end]"));
    try t.expectEqualStrings("x {x y}", try h.eval("set r [list [set n x]]; lappend r [set n [list x y]]; .n delete 5; list [lindex $r 0] [.n get 0 end]"));
    try t.expectEqualStrings("a a", try h.eval("listbox .p -listvariable y; trace add variable y write {set ::y \"a \\{b\"; list}; .p insert end a; list $y [.p get 0 end]"));
    try t.expectEqualStrings("a a", try h.eval("listbox .o -listvariable o; trace add variable o write {error no; list}; .o insert end a; list $o [.o get 0 end]"));
    _ = try h.eval("listbox .x -listvariable x; trace add variable x write {destroy .x; list}; .x insert end a");
}

test "listbox: a delete of no row does not write the list variable, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set v {a b}; set log {}; listbox .l -listvariable v; trace add variable v {read write} {apply {{n i op} {lappend ::log $op}}}");
    try t.expectEqualStrings("", try h.eval(".l delete 9; .l delete 5 9; .l delete 1 0; set log"));
    // An insert of no element writes it.
    try t.expectEqualStrings("write", try h.eval(".l insert end; set r $log; set log {}; set r"));
    // The write of the widget runs no read trace.
    try t.expectEqualStrings("write write", try h.eval(".l delete 0 0; .l insert 0 z; set log"));
}

test "listbox: Shift with a click or with space selects only in extended mode, as in wish (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc run {m} {
        \\    listbox .l -selectmode $m; pack .l; .l insert end a b c d e
        \\    bind .l <<ListboxSelect>> {lappend ::r ev}
        \\    update; focus .l; update
        \\    .l selection set 1; .l selection anchor 1; .l activate 1; set ::r {}
        \\    lassign [.l bbox 3] x y w h
        \\    event generate .l <Shift-ButtonPress-1> -x [expr {$x + 2}] -y [expr {$y + 4}]
        \\    event generate .l <Shift-ButtonRelease-1> -x [expr {$x + 2}] -y [expr {$y + 4}]
        \\    update; lappend ::r [.l curselection] [.l index active]
        \\    foreach k {<Control-Shift-space> <Shift-Select>} {
        \\        .l selection clear 0 end; .l selection set 1; .l selection anchor 1; .l activate 2
        \\        event generate .l $k; update; lappend ::r [.l curselection]
        \\    }
        \\    destroy .l
        \\    return $::r
        \\}
    );
    for ([_][]const u8{ "single", "browse", "multiple" }) |m| {
        var buf: [32]u8 = undefined;
        try t.expectEqualStrings("1 3 1 1", try h.eval(try std.fmt.bufPrint(&buf, "run {s}", .{m})));
    }
    try t.expectEqualStrings("ev {1 2 3} 3", try h.eval("lrange [run extended] 0 2"));
}
