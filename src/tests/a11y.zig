//! Tests of the accessible nodes of a window (`a11y.zig`): the list for
//! a window of the headless backend, with the roles, the names, the
//! parents, the rectangles, and the states.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const a11y = @import("../a11y.zig");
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
    const name = find(list, "Name").?;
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
    // An entry has its role and no name.
    var fields: usize = 0;
    for (list) |n| {
        if (std.mem.eql(u8, n.role, "text field")) fields += 1;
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
