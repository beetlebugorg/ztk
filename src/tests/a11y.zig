//! Tests of the accessible nodes of a window (`a11y.zig`): the list for
//! a window of the headless backend, with the roles, the names, the
//! parents, the rectangles, and the states.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const a11y = @import("../a11y.zig");
const a11ytext = @import("../a11ytext.zig");
const plat = @import("../platform/platform.zig");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn find(nodes: []const a11y.Node, name: []const u8) ?usize {
    for (nodes, 0..) |n, i| if (std.mem.eql(u8, n.name, name)) return i;
    return null;
}

test "a11y: the nodes of a window have the roles, the names, the parents, and the states" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f
        \\button .f.ok -text OK
        \\checkbutton .f.c -text Wrap
        \\label .l -text Name
        \\entry .e
        \\button .gone -text Hidden
        \\pack .l .e .f
        \\pack .f.ok .f.c -side left
        \\.f.c configure -state disabled
        \\toplevel .t
        \\button .t.b -text Other
        \\pack .t.b
        \\update
    );
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    const list = nodes.items;
    // The window is first, with no parent.
    try t.expectEqualStrings("window", list[0].role);
    try t.expect(list[0].parent == null);
    try t.expectEqual(a11y.idOf("."), list[0].id);
    const ok = find(list, "OK").?;
    const wrap = find(list, "Wrap").?;
    const name = for (list, 0..) |n, i| {
        if (n.id == a11y.idOf(".l")) break i;
    } else return error.TestUnexpectedResult;
    try t.expectEqualStrings("button", list[ok].role);
    try t.expectEqualStrings("check box", list[wrap].role);
    try t.expectEqualStrings("label", list[name].role);
    try t.expect(list[wrap].disabled and !list[ok].disabled);
    try t.expectEqual(a11y.idOf(".f.ok"), list[ok].id);
    // A frame has the role of a group, and its buttons hang on it.
    const group = list[ok].parent.?;
    try t.expectEqualStrings("group", list[group].role);
    try t.expectEqual(group, list[wrap].parent.?);
    try t.expectEqual(@as(u32, 0), list[group].parent.?);
    try t.expectEqual(@as(u32, 0), list[name].parent.?);
    // The rectangle of a button is inside the rectangle of its frame, in
    // the pixels of the window.
    const fr = list[group].rect;
    const br = list[ok].rect;
    try t.expect(br.w > 0 and br.h > 0);
    try t.expect(br.x >= fr.x and br.y >= fr.y and br.x + br.w <= fr.x + fr.w and br.y + br.h <= fr.y + fr.h);
    try t.expect(br.x + br.w <= list[wrap].rect.x);
    // An entry has its role, and the name of the label above it.
    var fields: usize = 0;
    for (list) |n| {
        if (std.mem.eql(u8, n.role, "text field")) {
            fields += 1;
            try t.expectEqualStrings("Name", n.name);
        }
    }
    try t.expectEqual(@as(usize, 1), fields);
    // A widget that is not mapped, and a widget of another toplevel, have
    // no node here.
    try t.expect(find(list, "Hidden") == null);
    try t.expect(find(list, "Other") == null);
    // The other toplevel has its own list.
    var other: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer other.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.find(".t").?, &other);
    try t.expectEqual(@as(u32, 0), other.items[find(other.items, "Other").?].parent.?);
    // The widget of an id, for the action of a node.
    try t.expectEqualStrings(".f.ok", a11y.find(h.app.root.?, list[ok].id).?.path);
    try t.expect(a11y.find(h.app.root.?, a11y.idOf(".gone")) == null);
    try t.expect(a11y.find(h.app.root.?, a11y.idOf(".t.b")) == null);
    // The focus is a state of one node.
    _ = try h.eval("focus -force .e; update");
    nodes.clearRetainingCapacity();
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    var focused: usize = 0;
    for (nodes.items[1..]) |n| {
        if (n.focused) {
            focused += 1;
            try t.expectEqualStrings("text field", n.role);
        }
    }
    try t.expectEqual(@as(usize, 1), focused);
}

test "a11y: the action and the text value of a node run the commands of the widget" {
    const App = @import("../app.zig").App;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set pressed 0
        \\button .b -text OK -command {incr ::pressed}
        \\button .off -text Off -state disabled -command {incr ::pressed 100}
        \\checkbutton .c -text Wrap -variable ::wrap
        \\label .l -text Name
        \\entry .e
        \\.e insert 0 hello
        \\entry .p -show *
        \\.p insert 0 secret
        \\ttk::entry .r
        \\.r insert 0 fixed
        \\.r state readonly
        \\pack .b .off .c .l .e .p .r
        \\update
    );
    const win = h.app.window.?;
    // The action of a button and of a check box is `invoke`. A disabled
    // button, a label, and an id of no widget have no action.
    try t.expect(App.accessAct(h.app, win, a11y.idOf(".b")));
    try t.expect(App.accessAct(h.app, win, a11y.idOf(".c")));
    try t.expect(!App.accessAct(h.app, win, a11y.idOf(".off")));
    try t.expect(!App.accessAct(h.app, win, a11y.idOf(".l")));
    try t.expect(!App.accessAct(h.app, win, a11y.idOf(".none")));
    try t.expectEqualStrings("1 1", try h.eval("list $::pressed $::wrap"));
    // The value of an entry is its text.
    const v = App.accessValue(h.app, win, a11y.idOf(".e"), t.allocator).?;
    defer t.allocator.free(v.text);
    try t.expectEqualStrings("hello", v.text);
    try t.expect(!v.read_only and !v.password);
    // A password field gives no text, and takes a new one.
    const p = App.accessValue(h.app, win, a11y.idOf(".p"), t.allocator).?;
    defer t.allocator.free(p.text);
    try t.expectEqualStrings("", p.text);
    try t.expect(p.password);
    try t.expect(App.accessSetValue(h.app, win, a11y.idOf(".p"), "new"));
    try t.expect(App.accessSetValue(h.app, win, a11y.idOf(".e"), "a b {c"));
    try t.expectEqualStrings("a b {c", try h.eval(".e get"));
    try t.expectEqualStrings("new", try h.eval(".p get"));
    // A read-only entry gives its text and takes no change.
    const r = App.accessValue(h.app, win, a11y.idOf(".r"), t.allocator).?;
    defer t.allocator.free(r.text);
    try t.expectEqualStrings("fixed", r.text);
    try t.expect(r.read_only);
    try t.expect(!App.accessSetValue(h.app, win, a11y.idOf(".r"), "x"));
    try t.expectEqualStrings("fixed", try h.eval(".r get"));
    // A button has no value.
    try t.expect(App.accessValue(h.app, win, a11y.idOf(".b"), t.allocator) == null);
    try t.expect(!App.accessSetValue(h.app, win, a11y.idOf(".b"), "x"));
}

fn disabledNode(h: *Harness, path: []const u8) !bool {
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    for (nodes.items) |n| if (n.id == a11y.idOf(path)) return n.disabled;
    return error.NoNode;
}

test "a11y: each widget with a state gives a disabled node when disabled (ztk#1227)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const tk = [_][]const u8{ "button", "checkbutton", "radiobutton", "label", "menubutton", "entry", "spinbox", "scale", "listbox", "text", "canvas" };
    const ttk = [_][]const u8{ "ttk::button", "ttk::checkbutton", "ttk::radiobutton", "ttk::label", "ttk::menubutton", "ttk::entry", "ttk::spinbox", "ttk::combobox", "ttk::scale", "ttk::scrollbar" };
    var buf: [96]u8 = undefined;
    // The column is taller than the screen, the default maxsize.
    _ = try h.eval("wm maxsize . 4000 8000");
    for (tk, 0..) |cmd, i| _ = try h.eval(try std.fmt.bufPrint(&buf, "{s} .k{d}; pack .k{d}; .k{d} configure -state disabled", .{ cmd, i, i, i }));
    for (ttk, 0..) |cmd, i| _ = try h.eval(try std.fmt.bufPrint(&buf, "{s} .t{d}; pack .t{d}; .t{d} state disabled", .{ cmd, i, i, i }));
    try h.update();
    var bad: u32 = 0;
    for (tk, 0..) |cmd, i| {
        const off = try disabledNode(&h, try std.fmt.bufPrint(&buf, ".k{d}", .{i}));
        if (!off) std.debug.print("not disabled: {s}\n", .{cmd});
        if (!off) bad += 1;
    }
    for (ttk, 0..) |cmd, i| {
        const off = try disabledNode(&h, try std.fmt.bufPrint(&buf, ".t{d}", .{i}));
        if (!off) std.debug.print("not disabled: {s}\n", .{cmd});
        if (!off) bad += 1;
    }
    try t.expectEqual(@as(u32, 0), bad);
}

test "a11y: a text has the state disabled from its creation, and loses it with -state normal" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .x -state disabled; pack .x; update");
    try t.expect(h.app.find(".x").?.state.disabled);
    try t.expect(try disabledNode(&h, ".x"));
    _ = try h.eval(".x configure -state normal; update");
    try t.expect(!h.app.find(".x").?.state.disabled);
    try t.expect(!try disabledNode(&h, ".x"));
}

/// A widget of Tk or ttk and the role of its node in `a11y.zig`. A widget
/// with `text` gets `-text T<index>`, and its node has that name. The
/// tests of each backend (`windows.zig`, `mac_access.zig`) map these
/// roles to the roles of the system (ztk#1227).
pub const Widget = struct { cmd: []const u8, text: bool, role: []const u8 };

pub const widgets = [_]Widget{
    .{ .cmd = "button", .text = true, .role = "button" },
    .{ .cmd = "checkbutton", .text = true, .role = "check box" },
    .{ .cmd = "radiobutton", .text = true, .role = "radio button" },
    .{ .cmd = "label", .text = true, .role = "label" },
    .{ .cmd = "message", .text = true, .role = "label" },
    .{ .cmd = "menubutton", .text = true, .role = "button" },
    .{ .cmd = "labelframe", .text = true, .role = "group" },
    .{ .cmd = "frame", .text = false, .role = "group" },
    .{ .cmd = "entry", .text = false, .role = "text field" },
    .{ .cmd = "spinbox", .text = false, .role = "spin button" },
    .{ .cmd = "scale", .text = false, .role = "slider" },
    .{ .cmd = "scrollbar", .text = false, .role = "scroll bar" },
    .{ .cmd = "listbox", .text = false, .role = "listbox" },
    .{ .cmd = "text", .text = false, .role = "text area" },
    .{ .cmd = "canvas", .text = false, .role = "canvas" },
    .{ .cmd = "panedwindow", .text = false, .role = "group" },
    .{ .cmd = "ttk::button", .text = true, .role = "button" },
    .{ .cmd = "ttk::checkbutton", .text = true, .role = "check box" },
    .{ .cmd = "ttk::radiobutton", .text = true, .role = "radio button" },
    .{ .cmd = "ttk::label", .text = true, .role = "label" },
    .{ .cmd = "ttk::menubutton", .text = true, .role = "button" },
    .{ .cmd = "ttk::labelframe", .text = true, .role = "group" },
    .{ .cmd = "ttk::frame", .text = false, .role = "group" },
    .{ .cmd = "ttk::entry", .text = false, .role = "text field" },
    .{ .cmd = "ttk::spinbox", .text = false, .role = "spin button" },
    .{ .cmd = "ttk::combobox", .text = false, .role = "combo box" },
    .{ .cmd = "ttk::scale", .text = false, .role = "slider" },
    .{ .cmd = "ttk::scrollbar", .text = false, .role = "scroll bar" },
    .{ .cmd = "ttk::progressbar", .text = false, .role = "progress bar" },
    .{ .cmd = "ttk::notebook", .text = false, .role = "tablist" },
    .{ .cmd = "ttk::treeview", .text = false, .role = "tree" },
    .{ .cmd = "ttk::separator", .text = false, .role = "separator" },
    .{ .cmd = "ttk::panedwindow", .text = false, .role = "group" },
};

/// Makes `.w<index>` for each widget of `widgets`, packed. The column of
/// widgets is taller than the screen: a maxsize above it keeps each widget
/// in the window, as the screen size limits a toplevel by default, as in Tk.
pub fn makeWidgets(h: *Harness) !void {
    var buf: [128]u8 = undefined;
    _ = try h.eval("wm maxsize . 4000 8000");
    for (widgets, 0..) |wd, i| {
        const s = if (wd.text)
            try std.fmt.bufPrint(&buf, "{s} .w{d} -text T{d}; pack .w{d}", .{ wd.cmd, i, i, i })
        else
            try std.fmt.bufPrint(&buf, "{s} .w{d}; pack .w{d}", .{ wd.cmd, i, i });
        _ = try h.eval(s);
    }
    try h.update();
}

test "a11y: each widget of Tk and ttk has its role and its name (ztk#1227)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try makeWidgets(&h);
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    var buf: [16]u8 = undefined;
    var bad: u32 = 0;
    for (widgets, 0..) |wd, i| {
        const id = a11y.idOf(try std.fmt.bufPrint(&buf, ".w{d}", .{i}));
        const n = for (nodes.items) |n| {
            if (n.id == id) break n;
        } else {
            std.debug.print("no node: {s}\n", .{wd.cmd});
            bad += 1;
            continue;
        };
        if (!std.mem.eql(u8, n.role, wd.role)) {
            std.debug.print("{s}: role \"{s}\", wants \"{s}\"\n", .{ wd.cmd, n.role, wd.role });
            bad += 1;
        }
        const want = if (wd.text) try std.fmt.bufPrint(&buf, "T{d}", .{i}) else "";
        if (wd.text and !std.mem.eql(u8, n.name, want)) {
            std.debug.print("{s}: name \"{s}\", wants \"{s}\"\n", .{ wd.cmd, n.name, want });
            bad += 1;
        }
    }
    try t.expectEqual(@as(u32, 0), bad);
}

test "a11y: a scale has the name of its -label (ztk#2309)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("scale .s -label Volume -orient horizontal; pack .s; update");
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    const id = a11y.idOf(".s");
    const n = for (nodes.items) |n| {
        if (n.id == id) break n;
    } else return error.NoNode;
    try t.expectEqualStrings("Volume", n.name);
}

test "a11y: a widget with no name takes the text of the label next to it (ztk#2337)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\label .ln -text Volume; scale .s -orient horizontal
        \\grid .ln .s
        \\label .lq -text Query; grid .lq -
        \\entry .q; grid .q -
        \\entry .named; tk accessible set_acc_name .named Own; grid .named -
        \\label .lz -text Far; entry .lone; grid .lz; grid .lone -column 1
        \\update
    );
    const a11y_mod = @import("../a11y.zig");
    try t.expectEqualStrings("Volume", a11y_mod.nameOf(h.app.find(".s").?));
    try t.expectEqualStrings("Query", a11y_mod.nameOf(h.app.find(".q").?));
    try t.expectEqualStrings("Own", a11y_mod.nameOf(h.app.find(".named").?));
    // A label names no other label.
    try t.expectEqualStrings("Query", a11y_mod.nameOf(h.app.find(".lq").?));
    // A frame gets no name from the label: VoiceOver drops a group
    // with no name.
    _ = try h.eval("label .lf -text Box; frame .f -width 20 -height 20; ttk::frame .tf -width 20 -height 20; grid .lf .f .tf; update");
    try t.expectEqualStrings("", a11y_mod.nameOf(h.app.find(".f").?));
    try t.expectEqualStrings("", a11y_mod.nameOf(h.app.find(".tf").?));
}

test "a11y: a label with the role status says each new text once, politely, and keeps the focus (ztk#2466)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\label .status -text ""
        \\entry .e
        \\pack .status .e
        \\update
        \\focus -force .e
        \\ztk::accessible .status -role status
        \\update
        \\.status configure -text "Milk is already on the list."
        \\update
        \\update
    );
    try t.expectEqualStrings("polite {Milk is already on the list.}", try h.eval("ztk::announce"));
    try t.expectEqualStrings(".e", try h.eval("focus"));
    try t.expectEqualStrings("-name {} -description {} -role status -live polite", try h.eval("ztk::accessible .status"));
    // The node of the tree is a live region.
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    const id = a11y.idOf(".status");
    const n = for (nodes.items) |n| {
        if (n.id == id) break n;
    } else return error.NoNode;
    try t.expectEqual(a11y.Politeness.polite, n.live);
    try t.expectEqualStrings("status", n.role);
    // An empty text says nothing; the same text again says nothing.
    _ = try h.eval(".status configure -text {}; update; .status configure -text Saved; update; update");
    try t.expectEqualStrings("polite {Milk is already on the list.} polite Saved", try h.eval("ztk::announce"));
}

test "a11y: -live, the role alert, and the role of Tk 9.1 make a live region (ztk#2466)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\label .a -text Ready
        \\label .b -text 0
        \\label .c -text Idle
        \\pack .a .b .c
        \\ztk::accessible .a -role alert
        \\ztk::accessible .b -live polite
        \\tk accessible set_acc_role .c status
        \\update
        \\.a configure -text "Disk full"
        \\.b configure -text 1
        \\.c configure -text Busy
        \\update
    );
    try t.expectEqualStrings("assertive {Disk full} polite 1 polite Busy", try h.eval("ztk::announce"));
    try t.expectEqualStrings("-name {} -description {} -role status -live polite", try h.eval("ztk::accessible .c"));
    try t.expectEqualStrings("-name {} -description {} -role label -live off", try h.eval("label .d; ztk::accessible .d"));
    // -live off silences a role.
    _ = try h.eval("ztk::accessible .a -live off; .a configure -text Fine; update");
    try t.expectEqualStrings("6", try h.eval("llength [ztk::announce]"));
}

test "a11y: ztk::announce says a text with no widget, and checks its words (ztk#2466)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::announce Saved; ztk::announce {Connection lost} -politeness assertive");
    try t.expectEqualStrings("polite Saved assertive {Connection lost}", try h.eval("ztk::announce"));
    try t.expectEqualStrings("bad politeness \"off\": must be polite or assertive", try h.eval("catch {ztk::announce x -politeness off} m; set m"));
    try t.expectEqualStrings("bad option \"-loud\": must be -name, -description, -role, or -live", try h.eval("label .l; catch {ztk::accessible .l -loud 1} m; set m"));
    // A bad -live sets nothing.
    try t.expectEqualStrings("1 {}", try h.eval("list [catch {ztk::accessible .l -name Status -live loud}] [tk accessible get_acc_name .l]"));
}

// `ztk::accessible` gave the memory of the widget itself. A new name freed it,
// and a value that a script had read before showed the bytes of something else.
test "a11y: the texts that ztk::accessible gave stay the same after a new one is set" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("{The first name} {The first text} alert", try h.eval(
        \\label .l
        \\ztk::accessible .l -name "The first name" -description "The first text" -role alert
        \\set before [ztk::accessible .l]
        \\ztk::accessible .l -name "The second name" -description "The second text" -role status
        \\list [dict get $before -name] [dict get $before -description] [dict get $before -role]
    ));
    // The widget can go too.
    try t.expectEqualStrings("The second name", try h.eval(
        \\set before [ztk::accessible .l]
        \\destroy .l
        \\dict get $before -name
    ));
}

/// The node with the name `name`, or an error.
fn named(nodes: []const a11y.Node, name: []const u8) !a11y.Node {
    return nodes[find(nodes, name) orelse return error.NoNode];
}

test "a11y: the node of a widget has the text of -description" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\button .a -text Connect; button .b -text Close
        \\pack .a .b
        \\ztk::accessible .a -description "Not connected"
        \\update
    );
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    try t.expectEqualStrings("Not connected", (try named(nodes.items, "Connect")).description);
    try t.expectEqualStrings("", (try named(nodes.items, "Close")).description);
}

test "a11y: a frame with the role of a control gets the click of a press" {
    const App = @import("../app.zig").App;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set ::got {}
        \\foreach w {.ship .gone .plain} {
        \\    frame $w -width 40 -height 20
        \\    pack $w
        \\    bind $w <Button-1> {lappend ::got press%W %x %y}
        \\    bind $w <ButtonRelease-1> {lappend ::got release%W}
        \\}
        \\bind .ship <Enter> {lappend ::got in}
        \\bind .ship <Leave> {lappend ::got out}
        \\ztk::accessible .ship -name Alma -role button
        \\ztk::accessible .gone -name Gone -role "check box"
        \\bind .gone <Button-1> {lappend ::got gone; destroy .gone}
        \\update
    );
    const win = h.app.window.?;
    try t.expect(App.accessAct(h.app, win, a11y.idOf(".ship")));
    try t.expectEqualStrings("in press.ship 20 10 release.ship out", try h.eval("set ::got"));
    // A script of the press can destroy the widget.
    _ = try h.eval("set ::got {}");
    try t.expect(App.accessAct(h.app, win, a11y.idOf(".gone")));
    try t.expectEqualStrings("gone", try h.eval("set ::got"));
    // A frame with no role of a control has no press.
    try t.expect(!App.accessAct(h.app, win, a11y.idOf(".plain")));
    try t.expectEqualStrings("gone", try h.eval("set ::got"));
}

test "a11y: the lines of a drawn menu are nodes with a role, a state, and a press" {
    const App = @import("../app.zig").App;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x240
        \\set ::ran {}
        \\menu .bar -tearoff 0
        \\menu .bar.file -tearoff 1
        \\.bar.file add command -label Open -accelerator Ctrl+O -command {lappend ::ran open}
        \\.bar.file add checkbutton -label Grid -variable ::grid
        \\.bar.file add separator
        \\.bar.file add command -label Locked -state disabled -command {lappend ::ran locked}
        \\.bar add cascade -label File -menu .bar.file
        \\. configure -menu .bar
        \\button .b -text Go
        \\pack .b
        \\set ::grid 1
        \\update
        \\focus -force .b
        \\update
    );
    const root = h.app.root.?;
    const win = h.app.window.?;
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    // A closed menu bar shows its own entries only.
    try a11y.collect(t.allocator, root, &nodes);
    const file = try named(nodes.items, "File");
    try t.expectEqualStrings("menu", file.role);
    try t.expectEqualStrings("menu bar", nodes.items[file.parent.?].role);
    try t.expect(find(nodes.items, "Open") == null);
    try t.expect((try named(nodes.items, "Go")).focused);
    // A press on File opens it, and its first line has the focus.
    try t.expect(App.accessAct(h.app, win, file.id));
    try h.update();
    nodes.clearRetainingCapacity();
    try a11y.collect(t.allocator, root, &nodes);
    const open = try named(nodes.items, "Open");
    try t.expectEqualStrings("menu item", open.role);
    try t.expectEqualStrings("Ctrl+O", open.description);
    try t.expectEqual(file.id, nodes.items[open.parent.?].id);
    try t.expect(open.focused and !(try named(nodes.items, "Go")).focused);
    const grid = try named(nodes.items, "Grid");
    try t.expectEqualStrings("check menu item", grid.role);
    try t.expect(grid.selected and !grid.focused);
    try t.expect(open.rect.h > 0 and grid.rect.y == open.rect.y + open.rect.h);
    const locked = try named(nodes.items, "Locked");
    try t.expect(locked.disabled);
    // The arrow moves the focus, and there is one focus.
    _ = try h.eval("ztk::inject . key Down; update");
    nodes.clearRetainingCapacity();
    try a11y.collect(t.allocator, root, &nodes);
    try t.expect((try named(nodes.items, "Grid")).focused);
    var focused: u32 = 0;
    for (nodes.items) |n| focused += @intFromBool(n.focused);
    try t.expectEqual(@as(u32, 1), focused);
    // A disabled line has no press. The press of a line runs it and closes the menu.
    try t.expect(!App.accessAct(h.app, win, locked.id));
    try t.expect(App.accessAct(h.app, win, open.id));
    try h.update();
    try t.expectEqualStrings("open", try h.eval("set ::ran"));
    try t.expect(!App.accessAct(h.app, win, open.id));
    // A second press on the open entry of the bar closes its menu.
    try t.expect(App.accessAct(h.app, win, file.id));
    try t.expect(h.app.menu_root != null);
    try t.expect(App.accessAct(h.app, win, file.id));
    try t.expect(h.app.menu_root == null);
    // An entry of the bar with no menu runs its command, also while the
    // menu of another entry is open.
    _ = try h.eval("set ::ran {}; .bar add command -label Help -command {lappend ::ran help}; update");
    nodes.clearRetainingCapacity();
    try a11y.collect(t.allocator, root, &nodes);
    const help = try named(nodes.items, "Help");
    try t.expectEqualStrings("menu item", help.role);
    try t.expect(App.accessAct(h.app, win, help.id));
    try t.expect(App.accessAct(h.app, win, file.id));
    try t.expect(App.accessAct(h.app, win, help.id));
    try t.expect(h.app.menu_root == null);
    try t.expectEqualStrings("help help", try h.eval("set ::ran"));
    // A posted menu is a popup menu of the window.
    _ = try h.eval("tk_popup .bar.file 20 60; update");
    nodes.clearRetainingCapacity();
    try a11y.collect(t.allocator, root, &nodes);
    const line = try named(nodes.items, "Open");
    try t.expectEqualStrings("popup menu", nodes.items[line.parent.?].role);
    _ = try h.eval(".bar.file unpost; update");
}

test "a11y: a toplevel of the class Dialog or with a master is a dialog, and a withdrawn one is hidden" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\toplevel .plain
        \\toplevel .class -class Dialog
        \\toplevel .master
        \\wm transient .master .
        \\toplevel .gone
        \\wm withdraw .gone
        \\update
    );
    const cases = [_]struct { []const u8, bool, bool }{
        .{ ".", false, false },      .{ ".plain", false, false }, .{ ".class", true, false },
        .{ ".master", true, false }, .{ ".gone", false, true },
    };
    for (cases) |c| {
        const n = a11y.windowNode(h.app.find(c[0]).?);
        try t.expectEqualStrings("window", n.role);
        try t.expectEqual(c[1], n.dialog);
        try t.expectEqual(c[2], n.hidden);
    }
}

test "a11y: a scale, a progress bar, and a spinbox have a number with its ends" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\scale .s -from 0 -to 50 -resolution 5
        \\.s set 20
        \\ttk::scale .ts -from 10 -to 0 -value 4
        \\ttk::progressbar .p -maximum 200 -value 30
        \\ttk::progressbar .busy -mode indeterminate
        \\spinbox .n -from 1 -to 9 -increment 2
        \\.n set 3
        \\ttk::spinbox .w -values {red green blue}
        \\.w set green
        \\spinbox .bad -from 1 -to 9
        \\.bad delete 0 end
        \\button .b
        \\update
    );
    const cases = [_]struct { []const u8, ?[4]f64 }{
        .{ ".s", .{ 20, 0, 50, 5 } }, .{ ".ts", .{ 4, 0, 10, 0 } }, .{ ".p", .{ 30, 0, 200, 0 } },
        .{ ".busy", null },           .{ ".n", .{ 3, 1, 9, 2 } },   .{ ".w", .{ 1, 0, 2, 1 } },
        .{ ".bad", null },            .{ ".b", null },
    };
    for (cases) |c| {
        errdefer std.debug.print("the widget {s}\n", .{c[0]});
        const r = a11y.rangeOf(h.app.find(c[0]).?);
        if (c[1]) |want| {
            try t.expectEqual(want, .{ r.?.now, r.?.min, r.?.max, r.?.step });
        } else try t.expect(r == null);
    }
}

test "a11y: each field of a large form has the name that a scan of its neighbors gives" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Labels and entries at places with rows, columns, and equal gaps.
    _ = try h.eval(
        \\. configure -width 900 -height 900
        \\for {set i 0} {$i < 200} {incr i} {
        \\  set x [expr {($i * 37) % 23 * 30}]
        \\  set y [expr {($i * 53) % 29 * 25}]
        \\  if {$i % 3 == 0} { label .w$i -text "L$i" } else { entry .w$i }
        \\  place .w$i -x $x -y $y -width [expr {20 + $i % 4 * 15}] -height 20
        \\}
        \\update
    );
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    const root = h.app.root.?;
    try a11y.collect(t.allocator, root, &nodes);
    try t.expectEqual(@as(usize, 201), nodes.items.len);
    var with_name: usize = 0;
    for (nodes.items[1..]) |n| {
        try t.expectEqualStrings(a11y.nameOf(a11y.find(root, n.id).?), n.name);
        if (n.name.len > 0) with_name += 1;
    }
    try t.expect(with_name > 100);
}

test "a11y: an entry gives its caret, its selection, and the word at the caret, and a password nothing" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\pack [entry .e] [entry .p -show *] [ttk::combobox .c]
        \\.e insert 0 "caf\u00e9 au lait"
        \\.e icursor 5
        \\.e selection range 5 7
        \\.p insert 0 secret
        \\.c set "one two"
        \\.c icursor 4
        \\update
    );
    const e = a11ytext.editOf(h.app.find(".e").?).?;
    try t.expectEqual(@as(u32, 12), e.chars);
    try t.expectEqual(@as(u32, 5), e.caret);
    try t.expectEqual([2]u32{ 5, 7 }, [2]u32{ e.first, e.last });
    const word = a11ytext.spanOf(h.app.find(".e").?, .word, 5, 0, t.allocator).?;
    defer t.allocator.free(word.text);
    try t.expectEqualStrings("au ", word.text);
    try t.expectEqual([2]u32{ 5, 8 }, [2]u32{ word.start, word.end });
    try t.expectEqual(@as(u32, 4), a11ytext.editOf(h.app.find(".c").?).?.caret);
    const p = a11ytext.editOf(h.app.find(".p").?).?;
    try t.expect(p.password and p.chars == 0 and p.caret == 0);
    const none = a11ytext.spanOf(h.app.find(".p").?, .range, 0, 99, t.allocator).?;
    defer t.allocator.free(none.text);
    try t.expectEqualStrings("", none.text);
}

test "a11y: a text gives its caret, its selection, its lines on the screen, and only the part that is asked for" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\pack [text .t -width 20 -height 5 -wrap word]
        \\.t insert end "first line\nseven words that go over the edge\nend"
        \\.t mark set insert 2.6
        \\.t tag add sel 2.0 2.5
        \\update
    );
    const w = h.app.find(".t").?;
    const e = a11ytext.editOf(w).?;
    try t.expectEqual(@as(u32, 11 + 34 + 3), e.chars);
    try t.expectEqual(@as(u32, 17), e.caret);
    try t.expectEqual([2]u32{ 11, 16 }, [2]u32{ e.first, e.last });
    try t.expect(!e.read_only);
    const Want = struct { unit: a11ytext.Unit, at: u32, text: []const u8, start: u32 };
    for ([_]Want{
        .{ .unit = .char, .at = 17, .text = "w", .start = 17 },
        .{ .unit = .char, .at = 10, .text = "\n", .start = 10 },
        .{ .unit = .word, .at = 17, .text = "words ", .start = 17 },
        .{ .unit = .word, .at = 10, .text = "line\n", .start = 6 },
        .{ .unit = .word_end, .at = 7, .text = " line\n", .start = 5 },
        .{ .unit = .word_end, .at = 17, .text = " words", .start = 16 },
        .{ .unit = .sentence, .at = 17, .text = "seven words that go over the edge\n", .start = 11 },
        .{ .unit = .line, .at = 3, .text = "first line\n", .start = 0 },
        .{ .unit = .line, .at = 47, .text = "end", .start = 45 },
        .{ .unit = .line, .at = 48, .text = "end", .start = 45 },
        .{ .unit = .paragraph, .at = 40, .text = "seven words that go over the edge\n", .start = 11 },
    }) |want| {
        const s = a11ytext.spanOf(w, want.unit, want.at, 0, t.allocator).?;
        defer t.allocator.free(s.text);
        try t.expectEqualStrings(want.text, s.text);
        try t.expectEqual(want.start, s.start);
        try t.expectEqual(want.start + a11ytext.count(want.text), s.end);
    }
    // The lines on the screen of the second paragraph give it together.
    var at: u32 = 11;
    var lines: u32 = 0;
    while (at < 45) : (lines += 1) {
        const s = a11ytext.spanOf(w, .line, at, 0, t.allocator).?;
        defer t.allocator.free(s.text);
        try t.expectEqual(at, s.start);
        at = s.end;
    }
    try t.expectEqual(@as(u32, 45), at);
    try t.expect(lines >= 2);
    const part = a11ytext.spanOf(w, .range, 6, 16, t.allocator).?;
    defer t.allocator.free(part.text);
    try t.expectEqualStrings("line\nseven", part.text);
}

test "a11y: the caret and a line of a log of 50,000 lines take a small part of a frame" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\pack [text .t -width 40 -height 5]
        \\.t insert end [string repeat "a line of the log\n" 50000]
        \\.t mark set insert 49000.3
        \\update
    );
    const w = h.app.find(".t").?;
    var bytes: [256]u8 = undefined;
    for (0..20) |_| {
        const e = a11ytext.editOf(w).?;
        try t.expectEqual(@as(u32, 48999 * 18 + 3), e.caret);
        // The answer has the memory of a line, and never of the text.
        var small = std.heap.FixedBufferAllocator.init(&bytes);
        const s = a11ytext.spanOf(w, .line, e.caret, 0, small.allocator()).?;
        try t.expectEqualStrings("a line of the log\n", s.text);
    }
}

/// Counts what the screen readers hear of the focus.
const Ear = struct {
    var said: u32 = 0;
    var id: u64 = 0;

    fn accessFocus(_: *anyopaque, _: *plat.Window, node: u64) void {
        said += 1;
        id = node;
    }
};

test "a11y: a grab of the keyboard says no focus, and a new widget of the same path says it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var vt = h.app.platform.vtable.*;
    vt.accessFocus = Ear.accessFocus;
    h.app.platform.vtable = &vt;
    Ear.said = 0;
    _ = try h.eval("pack [entry .e]; update; focus -force .e; update");
    try t.expectEqual(a11y.idOf(".e"), Ear.id);
    const start = Ear.said;

    // A reader grabs a key of its own on X11, two times.
    for (0..2) |_| {
        h.head.push(.{ .focus = .{ .window = h.win, .focused = false, .grab = true } });
        h.head.push(.{ .focus = .{ .window = h.win, .focused = true, .grab = true } });
        _ = try h.eval("update");
    }
    try t.expectEqual(start, Ear.said);
    try t.expectEqualStrings(".e", try h.eval("focus"));

    // The person goes to another program and comes back.
    h.head.setFocused(h.win, false);
    h.head.setFocused(h.win, true);
    _ = try h.eval("update");
    try t.expectEqual(start + 1, Ear.said);

    // A page that is made new has the same path and the same id.
    _ = try h.eval("destroy .e; pack [entry .e]; focus .e; update");
    try t.expectEqual(start + 2, Ear.said);
}

test "a11y: a focus that moves during a grab of the keyboard is said at its end" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    var vt = h.app.platform.vtable.*;
    vt.accessFocus = Ear.accessFocus;
    h.app.platform.vtable = &vt;
    _ = try h.eval("pack [entry .e] [entry .f]; update; focus -force .e; update");
    const start = Ear.said;
    h.head.push(.{ .focus = .{ .window = h.win, .focused = false, .grab = true } });
    _ = try h.eval("update; focus .f; update");
    h.head.push(.{ .focus = .{ .window = h.win, .focused = true, .grab = true } });
    _ = try h.eval("update");
    try t.expectEqualStrings(".f", try h.eval("focus"));
    try t.expectEqual(start + 1, Ear.said);
}

test "a11y: a chart is an image with its title and its summary (ztk#2377)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::chart .c -title Tickets -summary "Open tickets, 2 to 6"
        \\ztk::chart .d
        \\pack .c .d
        \\ztk::accessible .d -description Commits
        \\update
    );
    var nodes: std.ArrayListUnmanaged(a11y.Node) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    const c = find(nodes.items, "Tickets").?;
    try t.expectEqualStrings("image", nodes.items[c].role);
    try t.expectEqualStrings("Open tickets, 2 to 6", nodes.items[c].description);
    for (nodes.items) |n| if (n.id == a11y.idOf(".d")) try t.expectEqualStrings("Commits", n.description);
    if (comptime @import("builtin").os.tag == .linux) try t.expectEqual(@as(u32, 27), @import("../platform/atspi.zig").roleNumber("image", false));
}
