//! Tests of the tree of the web build (`a11y_json.zig`, ztk#1224) and of
//! the values, the states, and the items of each widget (`a11y.Detail`,
//! ztk#1227), on the headless backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const a11y = @import("../a11y.zig");
const a11y_json = @import("../a11y_json.zig");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// The tree as parsed JSON.
const Tree = struct {
    text: std.ArrayListUnmanaged(u8) = .empty,
    doc: std.json.Parsed(std.json.Value),

    fn of(h: *Harness) !Tree {
        var text: std.ArrayListUnmanaged(u8) = .empty;
        errdefer text.deinit(t.allocator);
        try a11y_json.write(h.app, t.allocator, &text);
        const doc = try std.json.parseFromSlice(std.json.Value, t.allocator, text.items, .{});
        return .{ .text = text, .doc = doc };
    }

    fn deinit(x: *Tree) void {
        x.doc.deinit();
        x.text.deinit(t.allocator);
    }

    fn node(x: *const Tree, path: []const u8) ?std.json.ObjectMap {
        for (x.doc.value.array.items) |n| if (std.mem.eql(u8, n.object.get("path").?.string, path)) return n.object;
        return null;
    }

    fn nodeOf(x: *const Tree, path: []const u8) !std.json.ObjectMap {
        return x.node(path) orelse {
            std.debug.print("no node: {s}\n", .{path});
            return error.NoNode;
        };
    }

    fn item(x: *const Tree, path: []const u8, i: usize) !std.json.ObjectMap {
        return (try x.nodeOf(path)).get("items").?.array.items[i].object;
    }
};

/// The keys `keys` of an object as one text: `name=Save checked=true`. A
/// key that is absent gives `-`.
fn show(buf: []u8, o: std.json.ObjectMap, keys: []const []const u8) ![]const u8 {
    var w: std.Io.Writer = .fixed(buf);
    for (keys, 0..) |k, i| {
        if (i > 0) try w.writeByte(' ');
        try w.print("{s}=", .{k});
        const v = o.get(k) orelse {
            try w.writeByte('-');
            continue;
        };
        switch (v) {
            .string => |s| try w.writeAll(s),
            .integer => |n| try w.print("{d}", .{n}),
            .float => |n| try w.print("{d}", .{n}),
            .bool => |b| try w.print("{}", .{b}),
            else => try w.writeByte('?'),
        }
    }
    return w.buffered();
}

fn expect(want: []const u8, o: std.json.ObjectMap, keys: []const []const u8) !void {
    var buf: [1024]u8 = undefined;
    try t.expectEqualStrings(want, try show(&buf, o, keys));
}

test "a11y json: a node has its parent, its place, its texts, and the focus (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm title . "Address book"
        \\frame .f; button .f.ok -text "Say \"hi\"\\" ; label .l -text Name; entry .e
        \\pack .l .e .f; pack .f.ok
        \\ztk::accessible .f.ok -description "Greets" -role link
        \\tk accessible set_acc_help .f.ok "Press Space"
        \\update; focus -force .e; update
    );
    var tr = try Tree.of(&h);
    defer tr.deinit();
    try expect("kind=window name=Address book parent=- focus=-", try tr.nodeOf("."), &.{ "kind", "name", "parent", "focus" });
    try expect("kind=button role=link name=Say \"hi\"\\ parent=.f description=Greets help=Press Space focus=-", try tr.nodeOf(".f.ok"), &.{ "kind", "role", "name", "parent", "description", "help", "focus" });
    try expect("kind=text field name=Name parent=. focus=true", try tr.nodeOf(".e"), &.{ "kind", "name", "parent", "focus" });
    const f = try tr.nodeOf(".f");
    try t.expect(f.get("w").?.integer > 0 and f.get("y").?.integer > 0);
}

test "a11y json: each check box, radio button, and switch has its value (ztk#1227)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set on 1; set off 0; set r b; set tri mixed
        \\checkbutton .a -text a -variable on
        \\checkbutton .b -text b -variable off
        \\checkbutton .c -text c -variable tri -tristatevalue mixed
        \\ttk::checkbutton .d -text d -variable on
        \\ttk::checkbutton .e -text e; .e state alternate
        \\radiobutton .ra -text ra -variable r -value a
        \\radiobutton .rb -text rb -variable r -value b
        \\ttk::radiobutton .rc -text rc -variable r -value b
        \\ttk::toggleswitch .s1 -variable on
        \\ttk::toggleswitch .s2 -variable off
        \\pack .a .b .c .d .e .ra .rb .rc .s1 .s2; update
    );
    var tr = try Tree.of(&h);
    defer tr.deinit();
    const want = [_][2][]const u8{ .{ ".a", "true" }, .{ ".b", "false" }, .{ ".c", "mixed" }, .{ ".d", "true" }, .{ ".e", "mixed" }, .{ ".ra", "false" }, .{ ".rb", "true" }, .{ ".rc", "true" }, .{ ".s1", "true" }, .{ ".s2", "false" } };
    var bad: u32 = 0;
    for (want) |x| {
        const got = (try tr.nodeOf(x[0])).get("checked").?.string;
        if (!std.mem.eql(u8, got, x[1])) {
            std.debug.print("{s}: checked {s}, wants {s}\n", .{ x[0], got, x[1] });
            bad += 1;
        }
    }
    try t.expectEqual(@as(u32, 0), bad);
    try t.expectEqualStrings("switch", (try tr.nodeOf(".s1")).get("kind").?.string);
}

test "a11y json: the ranges have a value, their ends, and a direction (ztk#1227)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\scale .s -from 10 -to -10 -orient horizontal; .s set 4
        \\ttk::scale .t -from 0 -to 1 -orient vertical -value 0.5
        \\ttk::progressbar .p -maximum 50 -value 20
        \\ttk::progressbar .q -mode indeterminate
        \\spinbox .n -from 0 -to 9 -textvariable n; set n 7
        \\ttk::spinbox .m -values {red green}; .m set green
        \\listbox .l -height 2; .l insert end a b c d e f g h i j
        \\scrollbar .b -command {.l yview}; .l configure -yscrollcommand {.b set}
        \\ttk::separator .sep -orient vertical
        \\pack .s .t .p .q .n .m .l .b .sep; update; .l yview 4; update
    );
    var tr = try Tree.of(&h);
    defer tr.deinit();
    const k = [_][]const u8{ "now", "min", "max", "vertical" };
    try expect("now=4 min=-10 max=10 vertical=false", try tr.nodeOf(".s"), &k);
    try expect("now=0.5 min=0 max=1 vertical=true", try tr.nodeOf(".t"), &k);
    try expect("now=20 min=0 max=50 vertical=false", try tr.nodeOf(".p"), &k);
    try expect("now=- min=- max=- vertical=false", try tr.nodeOf(".q"), &k);
    try expect("now=7 min=0 max=9 text=7", try tr.nodeOf(".n"), &.{ "now", "min", "max", "text" });
    try expect("now=- min=- max=- text=green", try tr.nodeOf(".m"), &.{ "now", "min", "max", "text" });
    try expect("now=50 min=0 max=100 vertical=true controls=.l", try tr.nodeOf(".b"), &.{ "now", "min", "max", "vertical", "controls" });
    try expect("vertical=true", try tr.nodeOf(".sep"), &.{"vertical"});
}

test "a11y json: a text field has its text, its caret, and its selection, and a password gives dots (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\entry .e -exportselection 0; .e insert 0 "héllo"; .e selection range 1 3; .e icursor 3
        \\entry .p -show *; .p insert 0 secret
        \\ttk::entry .r; .r insert 0 fixed; .r state readonly
        \\text .t -width 20 -height 4; .t insert end "one\ntwo\nthree"
        \\.t mark set insert 2.1; .t tag add sel 2.0 2.3
        \\pack .e .p .r .t; update
    );
    var tr = try Tree.of(&h);
    defer tr.deinit();
    const k = [_][]const u8{ "text", "caret", "first", "last", "readonly", "password" };
    try expect("text=h\u{e9}llo caret=3 first=1 last=3 readonly=- password=-", try tr.nodeOf(".e"), &k);
    try expect("text=\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022} caret=6 first=0 last=0 readonly=- password=true", try tr.nodeOf(".p"), &k);
    try t.expect(std.mem.indexOf(u8, tr.text.items, "secret") == null);
    try expect("text=fixed caret=5 first=0 last=0 readonly=true password=-", try tr.nodeOf(".r"), &k);
    try expect("text=one\ntwo\nthree caret=5 first=4 last=7 readonly=- password=-", try tr.nodeOf(".t"), &k);
}

test "a11y json: a long text gives the lines around the insert cursor (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t; for {set i 1} {$i <= 2000} {incr i} { .t insert end "line $i\n" }
        \\pack .t; .t mark set insert 1000.2; focus -force .t; update
    );
    var tr = try Tree.of(&h);
    defer tr.deinit();
    const n = try tr.nodeOf(".t");
    const text = n.get("text").?.string;
    try t.expect(text.len < 4000);
    const caret: usize = @intCast(n.get("caret").?.integer);
    try t.expectEqualStrings("line 1000", text[caret - 2 ..][0..9]);
    // `from` is the count of characters before the part.
    var buf: [96]u8 = undefined;
    const got = try h.eval(try std.fmt.bufPrint(&buf, ".t index \"1.0 + {d} chars\"", .{n.get("from").?.integer + n.get("caret").?.integer}));
    try t.expectEqualStrings("1000.2", got);
}

test "a11y json: the rows of a listbox, a tree, and the tabs of a notebook are items (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\listbox .l -height 3 -selectmode extended
        \\for {set i 0} {$i < 100} {incr i} { .l insert end "row $i" }
        \\.l selection set 41; .l activate 41; .l see 40
        \\ttk::treeview .t -columns {size} -height 6; .t heading #0 -text Name
        \\.t insert {} end -id a -text Docs -open 1; .t insert a end -id b -text plan.md -values {{4 kB}}
        \\.t insert {} end -id c -text Music; .t insert c end -id d -text song
        \\.t selection set b; .t focus b
        \\ttk::notebook .n; ttk::frame .n.a; ttk::frame .n.b; ttk::frame .n.c
        \\.n add .n.a -text General; .n add .n.b -text Fonts; .n add .n.c -text Off -state disabled
        \\.n select .n.b
        \\pack .l .t .n; update
    );
    var tr = try Tree.of(&h);
    defer tr.deinit();
    const k = [_][]const u8{ "key", "role", "name", "selected", "expanded", "level", "pos", "size", "disabled" };
    const l = try tr.nodeOf(".l");
    try expect("multiselect=true active=41", l, &.{ "multiselect", "active" });
    const rows = l.get("items").?.array.items;
    try t.expect(rows.len >= 3 and rows.len <= 5);
    for (rows) |r| if (std.mem.eql(u8, r.object.get("key").?.string, "41")) {
        try expect("key=41 role=option name=row 41 selected=true expanded=- level=- pos=42 size=100 disabled=-", r.object, &k);
    };
    try expect("key=a role=treeitem name=Docs selected=false expanded=true level=1 pos=1 size=2 disabled=-", try tr.item(".t", 0), &k);
    try expect("key=b role=treeitem name=plan.md, 4 kB selected=true expanded=- level=2 pos=1 size=1 disabled=-", try tr.item(".t", 1), &k);
    try expect("key=c role=treeitem name=Music selected=false expanded=false level=1 pos=2 size=2 disabled=-", try tr.item(".t", 2), &k);
    try expect("active=b", try tr.nodeOf(".t"), &.{"active"});
    try expect("key=.n.b role=tab name=Fonts selected=true expanded=- level=- pos=2 size=3 disabled=-", try tr.item(".n", 1), &k);
    try expect("key=.n.c role=tab name=Off selected=false expanded=- level=- pos=3 size=3 disabled=true", try tr.item(".n", 2), &k);
    // The page that shows is a node, and the others are not.
    try t.expect(tr.node(".n.b") != null and tr.node(".n.a") == null);
}

test "a11y json: a press on a row follows -selectmode of the listbox (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\listbox .l -selectmode multiple; .l insert end a b c d; pack .l
        \\.l selection set 0; .l selection set 2; set n 0; bind .l <<ListboxSelect>> {incr n}; update
    );
    // The mode, the row, and the selection after the press.
    for ([_][3][]const u8{
        .{ "multiple", "3", "0 2 3" }, .{ "multiple", "3", "0 2" },
        .{ "multiple", "0", "2" },     .{ "multiple", "9", "2" },
        .{ "extended", "1", "1" },     .{ "browse", "3", "3" },
        .{ "single", "0", "0" },
    }) |c| {
        try h.app.it.setVar("m", .{ .str = c[0] });
        _ = try h.eval(".l configure -selectmode $m; update");
        try t.expect(a11y_json.press(h.app, ".l", c[1]));
        try t.expectEqualStrings(c[2], try h.eval("update; .l curselection"));
    }
    try t.expectEqualStrings("6", try h.eval("set n"));
}

test "a11y json: a menu bar, a posted menu, and the list of a combobox have nodes (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\menu .m -tearoff 0; . configure -menu .m
        \\menu .m.file -tearoff 0; .m add cascade -label File -menu .m.file
        \\.m.file add command -label Open -accelerator Ctrl+O -command {set done open}
        \\.m.file add separator
        \\set wrap 1; .m.file add checkbutton -label Wrap -variable wrap
        \\.m.file add command -label Print -state disabled
        \\button .b -text b; ttk::combobox .c -values {red green blue}; .c set green
        \\pack .b .c; focus -force .b; update
    );
    var tr = try Tree.of(&h);
    const bar = for (tr.doc.value.array.items) |n| {
        if (std.mem.eql(u8, n.object.get("kind").?.string, "menubar")) break n.object;
    } else return error.NoNode;
    const bar_path = try t.allocator.dupe(u8, bar.get("path").?.string);
    defer t.allocator.free(bar_path);
    try expect("role=menuitem name=File expanded=false popup=true", bar.get("items").?.array.items[0].object, &.{ "role", "name", "expanded", "popup" });
    try expect("focus=true", try tr.nodeOf(".b"), &.{"focus"});
    tr.deinit();
    // The press of the entry of the bar opens its menu, with the focus.
    try t.expect(a11y_json.press(h.app, bar_path, "0"));
    try h.update();
    tr = try Tree.of(&h);
    const m = for (tr.doc.value.array.items) |n| {
        if (std.mem.eql(u8, n.object.get("kind").?.string, "menu")) break n.object;
    } else return error.NoNode;
    try expect("focus=true active=0", m, &.{ "focus", "active" });
    try expect("focus=-", try tr.nodeOf(".b"), &.{"focus"});
    const k = [_][]const u8{ "role", "name", "checked", "disabled", "pos", "size", "keys" };
    const items = m.get("items").?.array.items;
    try expect("role=menuitem name=Open checked=- disabled=- pos=1 size=3 keys=Ctrl+O", items[0].object, &k);
    try expect("role=separator name=- checked=- disabled=- pos=- size=- keys=-", items[1].object, &k);
    try expect("role=menuitemcheckbox name=Wrap checked=true disabled=- pos=2 size=3 keys=-", items[2].object, &k);
    try expect("role=menuitem name=Print checked=- disabled=true pos=3 size=3 keys=-", items[3].object, &k);
    const menu_path = try t.allocator.dupe(u8, m.get("path").?.string);
    defer t.allocator.free(menu_path);
    tr.deinit();
    try t.expect(!a11y_json.press(h.app, menu_path, "3"));
    try t.expect(a11y_json.press(h.app, menu_path, "0"));
    try t.expectEqualStrings("open", try h.eval("set done"));
    // The combobox is closed, then its list opens.
    tr = try Tree.of(&h);
    try expect("kind=combo box popup=listbox expanded=false text=green", try tr.nodeOf(".c"), &.{ "kind", "popup", "expanded", "text" });
    tr.deinit();
    _ = try h.eval("focus -force .c; event generate .c <Key-Down>; update");
    tr = try Tree.of(&h);
    defer tr.deinit();
    try expect("expanded=true", try tr.nodeOf(".c"), &.{"expanded"});
    try expect("role=option name=green selected=true pos=2 size=3", try tr.item(".c list", 1), &.{ "role", "name", "selected", "pos", "size" });
    try t.expect(a11y_json.press(h.app, ".c list", "2"));
    try t.expectEqualStrings("blue", try h.eval(".c get"));
}

test "a11y json: another toplevel is a window with its title, and a withdrawn one has no node (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\toplevel .d; wm title .d "Save the file?"; button .d.b -text Save; pack .d.b
        \\toplevel .w; button .w.b -text No; pack .w.b; wm withdraw .w
        \\update; focus -force .d.b; grab .d; update
    );
    var tr = try Tree.of(&h);
    defer tr.deinit();
    try expect("kind=window name=Save the file? parent=. modal=true", try tr.nodeOf(".d"), &.{ "kind", "name", "parent", "modal" });
    try expect("parent=.d focus=true", try tr.nodeOf(".d.b"), &.{ "parent", "focus" });
    try t.expect(tr.node(".w") == null and tr.node(".w.b") == null);
}

test "a11y json: a press runs the command, selects a row, a tab, or gives the focus (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set n 0; button .b -text b -command {incr n}; button .off -state disabled -command {incr n 10}
        \\ttk::toggleswitch .s -variable sw; set sw 0
        \\listbox .l; .l insert end a b c; bind .l <<ListboxSelect>> {set got [.l curselection]}
        \\ttk::treeview .t; .t insert {} end -id "x y" -text X
        \\ttk::notebook .nb; ttk::frame .nb.a; ttk::frame .nb.b; .nb add .nb.a -text A; .nb add .nb.b -text B
        \\menubutton .mb -text M -menu .mb.m; menu .mb.m -tearoff 0; .mb.m add command -label One
        \\entry .e; label .lab -text L
        \\pack .b .off .s .l .t .nb .mb .e .lab; update
    );
    const a = h.app;
    try t.expect(a11y_json.press(a, ".b", null));
    try t.expect(!a11y_json.press(a, ".off", null));
    try t.expect(a11y_json.press(a, ".s", null));
    try t.expectEqualStrings("1 1", try h.eval("list $n $sw"));
    try t.expect(a11y_json.press(a, ".l", "2"));
    try t.expectEqualStrings("2", try h.eval("set got"));
    try t.expect(a11y_json.press(a, ".t", "x y"));
    try t.expectEqualStrings("{x y}", try h.eval(".t selection"));
    try t.expect(a11y_json.press(a, ".nb", ".nb.b"));
    try t.expectEqualStrings(".nb.b", try h.eval(".nb select"));
    try t.expect(a11y_json.press(a, ".e", null));
    try t.expectEqualStrings(".e", try h.eval("focus"));
    try t.expect(!a11y_json.press(a, ".lab", null));
    try t.expect(!a11y_json.press(a, ".none", null));
    try t.expect(a11y_json.press(a, ".mb", null));
    try t.expectEqualStrings("1", try h.eval("winfo ismapped .mb.m"));
    // The action of the other backends does the same.
    _ = try h.eval("::tk::MenuUnpost .mb.m; update");
    const App = @import("../app.zig").App;
    try t.expect(App.accessAct(a, a.window.?, a11y.idOf(".s")));
    try t.expectEqualStrings("0", try h.eval("set sw"));
    try t.expect(App.accessAct(a, a.window.?, a11y.idOf(".mb")));
    try t.expectEqualStrings("1", try h.eval("winfo ismapped .mb.m"));
}

test "a11y json: a change of a text field of the page changes the widget (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\entry .e; .e insert 0 "helo world"; text .t; .t insert end "one\ntwo"
        \\ttk::entry .r; .r insert 0 x; .r state readonly
        \\pack .e .t .r; update
    );
    try t.expect(a11y_json.replace(h.app, ".e", 0, 4, "helo", "h\u{e9}llo"));
    try t.expectEqualStrings("h\u{e9}llo world|5", try h.eval("return [.e get]|[.e index insert]"));
    try t.expect(a11y_json.replace(h.app, ".t", 4, 7, "two", "2 [x]"));
    try t.expectEqualStrings("one\n2 [x]|2.5", try h.eval("return [.t get 1.0 end-1c]|[.t index insert]"));
    try t.expect(!a11y_json.replace(h.app, ".r", 0, 1, "x", "y"));
    try t.expect(!a11y_json.replace(h.app, ".none", 0, 1, "", "y"));
}

test "a11y json: a replacement is one change: one validation, one undo, and none on an old text (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set seen {}
        \\entry .v -validate key -validatecommand {lappend seen %P; expr {![string match *hello* %P]}}; .v insert 0 {say helo}
        \\text .t -undo 1; .t insert end {one two}; .t edit reset
        \\toplevel .d; entry .d.e; pack .d.e; pack .v .t; update; set seen {}
    );
    try t.expect(!a11y_json.replace(h.app, ".v", 7, 8, "o", "lo"));
    try t.expectEqualStrings("{say hello} {say helo}", try h.eval("list [lindex $seen 0] [.v get]"));
    try t.expectEqualStrings("1", try h.eval("llength $seen"));
    try t.expect(a11y_json.replace(h.app, ".v", 7, 8, "o", "p"));
    try t.expectEqualStrings("{say help} 8 {say helo}", try h.eval("list [.v get] [.v index insert] [event generate .v <<Undo>>; .v get]"));
    try t.expect(!a11y_json.replace(h.app, ".v", 0, 3, "abc", "x"));
    try t.expect(!a11y_json.replace(h.app, ".v", 0, 90, "say helo", "x"));
    try t.expect(a11y_json.replace(h.app, ".t", 4, 7, "two", "TWO"));
    try t.expectEqualStrings("{one TWO} {one two}", try h.eval("list [.t get 1.0 end-1c] [.t edit undo; .t get 1.0 end-1c]"));
    try t.expect(!a11y_json.replace(h.app, ".t", 4, 7, "TWO", "x"));
    // A grab keeps the actions of a screen reader in its window.
    _ = try h.eval("button .b -command {set hit 1}; pack .b; update; focus -force .d.e; grab .d");
    try t.expect(!a11y_json.press(h.app, ".b", null));
    try t.expect(!a11y_json.focusOn(h.app, ".v"));
    try t.expect(!a11y_json.replace(h.app, ".v", 0, 3, "say", "x"));
    try t.expect(a11y_json.focusOn(h.app, ".d.e"));
    try t.expectEqualStrings("0 .d.e", try h.eval("list [info exists hit] [focus]"));
    _ = try h.eval("grab release .d");
    try t.expect(a11y_json.press(h.app, ".b", null));
}

test "a11y json: a long line gives the part around the insert cursor (ztk#1224)" {
    var h: Harness = .unset;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -wrap none; .t insert end [string repeat abcdefghi\u00e9 20000]
        \\pack .t; .t mark set insert 1.150005; focus -force .t; update
    );
    var tr = try Tree.of(&h);
    defer tr.deinit();
    const n = try tr.nodeOf(".t");
    const text = n.get("text").?.string;
    const caret: usize = @intCast(n.get("caret").?.integer);
    try t.expectEqual(@as(i64, 150005), n.get("from").?.integer + n.get("caret").?.integer);
    try t.expectEqual(@as(usize, 32 * 1024), try std.unicode.utf8CountCodepoints(text));
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    for (0..caret) |_| _ = it.nextCodepoint();
    try t.expectEqualStrings("fghi\u{e9}", text[it.i..][0..6]);
}

test "a11y: the rows of a tree have their place among the siblings that show, also after a scroll" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::treeview .t -height 4 -show tree; pack .t
        \\foreach p {a b} {.t insert {} end -id $p -text $p -open 1; foreach k {1 2 3 4 5 6} {.t insert $p end -id $p$k -text $p$k}}
        \\.t detach a2; .t focus b6; update; .t yview scroll 5 units; update
    );
    var tree = try Tree.of(&h);
    defer tree.deinit();
    var seen: usize = 0;
    for ((try tree.nodeOf(".t")).get("items").?.array.items) |v| {
        const o = v.object;
        const key = o.get("key").?.string;
        const pos = o.get("pos").?.integer;
        const size = o.get("size").?.integer;
        seen += 1;
        const want: [2]i64 = if (std.mem.eql(u8, key, "a")) .{ 1, 2 } else if (std.mem.eql(u8, key, "b")) .{ 2, 2 } else if (key[0] == 'b') .{ key[1] - '0', 6 } else .{ @max(1, key[1] - '1'), 5 };
        try t.expectEqual(want, [2]i64{ pos, size });
    }
    // The rows in view, and the row with the focus below them.
    try t.expect(seen >= 5);
}
