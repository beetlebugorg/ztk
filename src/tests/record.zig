//! The paint of the widgets through their pictures
//! (docs/dev/widget-recording.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

const ui =
    \\ttk::frame .f -padding 8
    \\pack .f -fill both -expand 1
    \\foreach i {1 2 3 4} { ttk::button .f.b$i -text "Button $i"; pack .f.b$i -fill x }
    \\label .f.l -text "A label" -relief groove -bd 2; pack .f.l -fill x
    \\ttk::checkbutton .f.c -text Check; pack .f.c
    \\listbox .f.list -height 4; .f.list insert end one two three four five six; pack .f.list -fill x
    \\entry .f.e; .f.e insert 0 text; pack .f.e -fill x
    \\update
;

test "record: a change of one widget replays the pictures of the others" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.record = .on;
    _ = try h.eval(ui);
    const before = h.app.record_replays;
    _ = try h.eval(".f.b2 configure -text Changed; update");
    // The other buttons, the label, the check, the list, and the entry.
    try t.expect(h.app.record_replays - before >= 7);
}

test "record: a new photo in a label paints again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.record = .check;
    _ = try h.eval(
        \\image create photo pic -width 8 -height 8
        \\pic put red -to 0 0 8 8
        \\label .p -image pic -bd 0; pack .p; update
        \\pic put blue -to 0 0 8 8; update
    );
    // A replay of the old picture shows red: the check finds it.
    try t.expectEqual(@as(u32, 0), h.app.record_mismatches);
}

test "record: with the check, each replay equals a paint, byte for byte" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.record = .check;
    _ = try h.eval(ui);
    _ = try h.eval(".f.b2 configure -text Changed; update");
    _ = try h.eval(".f.list selection set 2; .f.list yview 2; update");
    _ = try h.eval(".f.e insert end more; .f.e xview end; update");
    _ = try h.eval(".f.c invoke; update; update");
    _ = try h.eval("wm geometry . 300x400; update; update");
    try t.expect(h.app.record_replays > 0);
    try t.expectEqual(@as(u32, 0), h.app.record_mismatches);
}

test "record: a frame through the pictures has the quads of a frame with none" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.record = .off;
    _ = try h.eval(ui);
    _ = try h.eval(".f.b3 configure -text Other; update");
    const plain = try t.allocator.dupe(u8, std.mem.sliceAsBytes(h.app.lastScene().quads.items));
    defer t.allocator.free(plain);
    h.app.record = .on;
    // The first frame records each picture, and the second replays them.
    _ = try h.eval(".f.b3 configure -text Again; update; .f.b3 configure -text Other; update");
    try t.expectEqualSlices(u8, plain, std.mem.sliceAsBytes(h.app.lastScene().quads.items));
}
