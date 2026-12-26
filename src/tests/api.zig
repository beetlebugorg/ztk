//! Tests of the Zig API (src/api.zig) on the headless backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const api = @import("../api.zig");
const t = std.testing;

fn start(ui: *api.Ui) !void {
    try ui.init(t.allocator, .{ .headless = true, .io = t.io });
}

test "api: create, set, typed get, pack, and destroy" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    try ui.title("Hello");
    const f = try api.Frame.create(&ui, ui.root(), .{ .width = 200, .height = 100, .relief = .groove });
    try f.pack(.{ .fill = .both, .expand = true });
    const l = try api.Label.create(&ui, f, .{ .text = "Hello", .anchor = .w });
    try l.pack(.{ .side = .top, .padx = 4 });
    try t.expectEqualStrings("Hello", try l.get(.text));
    try t.expectEqual(api.Anchor.w, try l.get(.anchor));
    try t.expectEqual(@as(i32, 200), try f.get(.width));
    try t.expectEqual(api.Relief.groove, try f.get(.relief));
    // Only the fields that are not null change.
    try l.set(.{ .text = "Bye" });
    try t.expectEqualStrings("Bye", try l.get(.text));
    try t.expectEqual(api.Anchor.w, try l.get(.anchor));
    try t.expectError(error.Refused, l.set(.{ .foreground = "not-a-color" }));
    try t.expect(std.mem.indexOf(u8, ui.lastError(), "not-a-color") != null);
    try ui.update();
    try l.destroy();
    try t.expect(!l.exists());
    try t.expectError(error.Destroyed, l.set(.{ .text = "x" }));
    try t.expectError(error.Destroyed, l.get(.text));
}

test "api: get of a field with a trailing underscore" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const f = try api.Frame.create(&ui, ui.root(), .{ .class_ = "Card" });
    try t.expectEqualStrings("Card", try f.get(.class_));
}

test "api: the Tcl level of the Ui" {
    var ui: api.Ui = undefined;
    try ui.init(t.allocator, .{ .headless = true, .io = t.io, .tcl = "9.1" });
    defer ui.deinit();
    const e = try api.Entry.create(&ui, ui.root(), .{ .locale = "abc_DE" });
    try t.expectEqualStrings("abc_DE", try e.get(.locale));
    var bad: api.Ui = undefined;
    try t.expectError(error.BadTclLevel, bad.init(t.allocator, .{ .headless = true, .io = t.io, .tcl = "7.0" }));
}

test "api: grid" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const l = try api.Label.create(&ui, ui.root(), .{ .text = "a" });
    try l.grid(.{ .row = 1, .column = 2, .sticky = "nsew" });
    const r = try ui.it.eval("dict get [grid info .w1] -column");
    try t.expectEqualStrings("2", try ui.it.str(r));
}

test "api: the accessible name, from Zig and from Tcl" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const l = try api.Label.create(&ui, ui.root(), .{ .text = "★", .a11y = .{ .name = "Favorite", .description = "Marks the item" } });
    var buf: [64]u8 = undefined;
    const script = try std.fmt.bufPrint(&buf, "ztk::accessible {s}", .{l.widget.path});
    try t.expectEqualStrings("-name Favorite -description {Marks the item} -role label -live off", try ui.it.str(try ui.it.eval(script)));
    _ = try ui.it.eval("label .x -text Plain; ztk::accessible .x -name {Plain label}");
    try t.expectEqualStrings("Plain label", try ui.it.str(try ui.it.eval("lindex [ztk::accessible .x] 1")));
    // A live region and an announcement (ztk#2466).
    try l.widget.accessibleName(.{ .role = "status" });
    try t.expectEqualStrings("polite", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "dict get [ztk::accessible {s}] -live", .{l.widget.path}))));
    try ui.announce(.{ .text = "Saved", .politeness = "assertive" });
    try t.expectEqualStrings("assertive Saved", try ui.it.str(try ui.it.eval("ztk::announce")));
}

test "api: a button runs its command on invoke, and not when disabled" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const Count = struct {
        n: u32 = 0,
        fn press(c: *@This(), _: api.Press) void {
            c.n += 1;
        }
    };
    var count: Count = .{};
    const b = try api.Button.create(&ui, ui.root(), .{ .text = "Start", .command = .from(&count, Count.press) });
    try b.pack(.{});
    try t.expectEqualStrings("Start", try b.get(.text));
    try t.expectEqual(api.State.normal, try b.get(.state));
    try b.widget.invoke();
    try t.expectEqual(@as(u32, 1), count.n);
    try b.set(.{ .state = .disabled, .text = "Wait" });
    try t.expectEqual(api.State.disabled, try b.get(.state));
    try b.widget.invoke();
    try t.expectEqual(@as(u32, 1), count.n);
    try t.expectEqualStrings("Wait", try b.get(.text));
    try b.destroy();
    try t.expectError(error.Destroyed, b.widget.invoke());
}

test "api: an entry and its textvariable, from Zig and from Tcl" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const name = try ui.variable([]const u8, "first");
    const e = try api.Entry.create(&ui, ui.root(), .{ .width = 20, .justify = .right, .textvariable = name });
    try e.pack(.{});
    var buf: [128]u8 = undefined;
    // The entry shows the variable.
    try t.expectEqualStrings("first", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} get", .{e.widget.path}))));
    try name.set("hello");
    try t.expectEqualStrings("hello", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} get", .{e.widget.path}))));
    // A change in the entry changes the variable.
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} delete 0 end; {s} insert 0 typed", .{ e.widget.path, e.widget.path }));
    try t.expectEqualStrings("typed", try name.get());
    try e.set(.{ .state = .readonly });
    try t.expectEqual(api.EntryState.readonly, try e.get(.state));
    try t.expectEqual(api.Justify.right, try e.get(.justify));
}

test "api: a checkbutton and its variable, and its command at a click" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const Count = struct {
        n: u32 = 0,
        fn press(c: *@This(), _: api.Press) void {
            c.n += 1;
        }
    };
    var count: Count = .{};
    const sound = try ui.variable(bool, false);
    const c = try api.Checkbutton.create(&ui, ui.root(), .{ .text = "Sound", .variable = sound, .command = .from(&count, Count.press) });
    try c.pack(.{});
    try c.widget.invoke();
    try t.expect(try sound.get());
    try t.expectEqual(@as(u32, 1), count.n);
    try c.widget.invoke();
    try t.expect(!try sound.get());
    // Tcl sees "1" and "0", the values of a checkbutton.
    try sound.set(true);
    var buf: [128]u8 = undefined;
    try t.expectEqualStrings("1", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "set {s}", .{sound.name}))));
    // A variable of a number.
    const n = try ui.variable(i32, 42);
    try t.expectEqual(@as(i32, 42), try n.get());
    // The text of a number outlives the call that set it.
    const f = try ui.variable(f64, 2.5);
    _ = try ui.variable(f64, 9.75);
    try t.expectEqual(@as(f64, 2.5), try f.get());
}

test "api: radiobuttons share a variable, and a click sets their value" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const size = try ui.variable([]const u8, "m");
    const s = try api.Radiobutton.create(&ui, ui.root(), .{ .text = "Small", .value = "s", .variable = size });
    const m = try api.Radiobutton.create(&ui, ui.root(), .{ .text = "Medium", .value = "m", .variable = size });
    try s.pack(.{});
    try m.pack(.{});
    try s.widget.invoke();
    try t.expectEqualStrings("s", try size.get());
    try t.expectEqualStrings("s", try s.get(.value));
    try m.widget.invoke();
    try t.expectEqualStrings("m", try size.get());
}

test "api: a scale and a spinbox: floats in options and in variables" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const level = try ui.variable(f64, 2.5);
    const sc = try api.Scale.create(&ui, ui.root(), .{ .from = 0, .to = 10, .resolution = 0.5, .orient = .horizontal, .variable = level });
    try sc.pack(.{});
    try t.expectEqual(@as(f64, 10), try sc.get(.to));
    try t.expectEqual(api.Orient.horizontal, try sc.get(.orient));
    var buf: [128]u8 = undefined;
    try t.expectEqualStrings("2.5", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} get", .{sc.widget.path}))));
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} set 7", .{sc.widget.path}));
    try t.expectEqual(@as(f64, 7), try level.get());

    const count = try ui.variable([]const u8, "3");
    const sp = try api.Spinbox.create(&ui, ui.root(), .{ .from = 1, .to = 5, .increment = 1, .textvariable = count });
    try sp.pack(.{});
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} invoke buttonup", .{sp.widget.path}));
    try t.expectEqualStrings("4", try count.get());
}

test "api: a listbox: insert, item, size, delete, and the selection" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const l = try api.Listbox.create(&ui, ui.root(), .{ .height = 5, .selectmode = .multiple });
    try l.pack(.{});
    try l.insert(.end, &.{ "red", "green", "blue" });
    try l.insert(.{ .at = 0 }, &.{"black"});
    try t.expectEqual(@as(usize, 4), try l.size());
    try t.expectEqualStrings("black", try l.item(.{ .at = 0 }));
    try t.expectEqualStrings("blue", try l.item(.end));
    try l.select(.{ .at = 1 }, .{ .at = 2 });
    try l.select(.end, .end);
    try t.expectEqualSlices(usize, &.{ 1, 2, 3 }, try l.selection());
    try l.clearSelection();
    try t.expectEqual(@as(usize, 0), (try l.selection()).len);
    try l.delete(.{ .at = 0 }, .{ .at = 1 });
    try t.expectEqual(@as(usize, 2), try l.size());
    try t.expectEqualStrings("blue", try l.item(.{ .at = 1 }));
    try l.see(.end);
    try t.expectEqual(api.SelectMode.multiple, try l.get(.selectmode));
    try l.destroy();
    try t.expectError(error.Destroyed, l.size());
}

test "api: a text: insert, range, content, and a disabled state" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const x = try api.Text.create(&ui, ui.root(), .{ .width = 30, .height = 4, .wrap = .word, .undo = true });
    try x.pack(.{});
    try x.insert("end", "first line\nsecond");
    try t.expectEqualStrings("first line\nsecond", try x.content());
    try t.expectEqualStrings("line", try x.range("1.6", "1.end"));
    try x.delete("2.0", "end");
    // The newline before line 2 goes with it, as in Tk: a text always
    // ends with one newline, which content leaves out.
    try t.expectEqualStrings("first line", try x.content());
    try x.setContent("new");
    try t.expectEqualStrings("new", try x.content());
    try t.expectEqual(api.Wrap.word, try x.get(.wrap));
    try x.set(.{ .state = .disabled });
    // A disabled text takes no insert, as in Tk.
    try x.insert("end", " more");
    try t.expectEqualStrings("new", try x.content());
}

test "api: a notebook: pages, tabs, the page that shows, and its errors" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const nb = try api.Notebook.create(&ui, ui.root(), .{ .width = 200, .height = 100 });
    try nb.pack(.{});
    try t.expectEqual(@as(?usize, null), try nb.selected());
    const a = try api.Frame.create(&ui, nb, .{});
    const b = try api.Frame.create(&ui, nb, .{});
    const c = try api.Frame.create(&ui, nb, .{});
    try nb.add(a, .{ .text = "General" });
    try nb.add(b, .{ .text = "Advanced" });
    try t.expectEqual(@as(usize, 2), try nb.count());
    try t.expectEqual(@as(?usize, 0), try nb.selected());
    try nb.select(b);
    try t.expectEqual(@as(?usize, 1), try nb.selected());
    try nb.setTab(b, .{ .text = "More" });
    try t.expectEqualStrings("More", try nb.tabText(b));
    // A frame that is no page, and a disabled tab, give their errors.
    try t.expectError(error.NotAPage, nb.select(c));
    try t.expectError(error.CannotManage, nb.add(nb, .{}));
    try nb.insert(0, c, .{ .text = "First", .state = .disabled });
    try t.expectEqual(@as(usize, 0), try nb.index(c));
    try t.expectEqual(@as(?usize, 2), try nb.selected());
    try t.expectError(error.PageDisabled, nb.select(c));
    try t.expectEqual(api.Notebook.TabState.disabled, try nb.tabState(c));
    try nb.forget(a);
    try t.expectEqual(@as(usize, 2), try nb.count());
    try t.expect(a.exists());
    try t.expectError(error.NotAPage, nb.forget(a));
    try a.destroy();
    try t.expectError(error.Destroyed, nb.select(a));
}

test "api: a notebook: the Tcl command and the API end in the same state" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    // The same steps on two notebooks: by Tcl on .tcl, by Zig on the
    // other. Then each query of Tcl gives the same answer for both.
    _ = try ui.it.eval(
        \\ttk::notebook .tcl
        \\foreach p {a b c} { frame .tcl.$p }
        \\.tcl add .tcl.a -text One
        \\.tcl add .tcl.b -text Two -state disabled
        \\.tcl insert 0 .tcl.c -text Zero
        \\.tcl select .tcl.b
        \\.tcl tab .tcl.a -text Uno
        \\.tcl hide .tcl.c
        \\.tcl forget .tcl.c
    );
    const nb = try api.Notebook.create(&ui, ui.root(), .{});
    const a = try api.Frame.create(&ui, nb, .{});
    const b = try api.Frame.create(&ui, nb, .{});
    const c = try api.Frame.create(&ui, nb, .{});
    try nb.add(a, .{ .text = "One" });
    try nb.add(b, .{ .text = "Two", .state = .disabled });
    try nb.insert(0, c, .{ .text = "Zero" });
    try t.expectError(error.PageDisabled, nb.select(b));
    try nb.setTab(a, .{ .text = "Uno" });
    try nb.hide(c);
    try nb.forget(c);
    var buf: [256]u8 = undefined;
    for ([_][]const u8{ "index end", "index current", "tab 0 -text", "tab 0 -state", "tab 1 -text", "tab 1 -state" }) |q| {
        const want = try std.fmt.bufPrint(&buf, ".tcl {s}", .{q});
        const w = try ui.arena.allocator().dupe(u8, try ui.it.str(try ui.it.eval(want)));
        const got_cmd = try std.fmt.bufPrint(&buf, "{s} {s}", .{ nb.widget.path, q });
        try t.expectEqualStrings(w, try ui.it.str(try ui.it.eval(got_cmd)));
    }
}

test "api: a tab of a notebook sets and keeps its underline" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const nb = try api.Notebook.create(&ui, ui.root(), .{});
    const a = try api.Frame.create(&ui, nb, .{});
    try nb.add(a, .{ .text = "General", .underline = 0 });
    try t.expectEqualStrings("0", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "{s} tab 0 -underline", .{nb.widget.path}))));
    // A null underline keeps the value.
    try nb.setTab(a, .{ .text = "Main" });
    try t.expectEqualStrings("0", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "{s} tab 0 -underline", .{nb.widget.path}))));
}

test "api: menuAdd gives an entry a command and an accelerator" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const Count = struct {
        n: u32 = 0,
        fn press(c: *@This(), _: api.Press) void {
            c.n += 1;
        }
    };
    var picks: Count = .{};
    const m = try api.Menu.create(&ui, ui.root(), .{ .tearoff = false });
    try m.widget.menuAdd(.{ .kind = "command", .label = "New", .accelerator = "Ctrl+N", .command = .from(&picks, Count.press) });
    try m.invoke(0);
    try t.expectEqual(@as(u32, 1), picks.n);
    try t.expectEqualStrings("Ctrl+N", try m.widget.menuGetEntry("0", "-accelerator"));
}

test "api: a menu bar with a cascade, a command, a check, and choices" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const Count = struct {
        n: u32 = 0,
        fn press(c: *@This(), _: api.Press) void {
            c.n += 1;
        }
    };
    var opened: Count = .{};
    const bar = try api.Menu.create(&ui, ui.root(), .{ .tearoff = false });
    const file = try api.Menu.create(&ui, bar, .{ .tearoff = false });
    try file.addCommand("Open", .from(&opened, Count.press));
    try file.addSeparator();
    const wrap = try ui.variable(bool, false);
    try file.addCheckbutton("Wrap lines", wrap);
    const size = try ui.variable([]const u8, "m");
    try file.addRadiobutton("Small", "s", size);
    try file.addRadiobutton("Medium", "m", size);
    try bar.addCascade("File", file);
    try bar.attach(ui.root());
    try t.expectEqual(@as(usize, 1), try bar.count());
    try t.expectEqual(@as(usize, 5), try file.count());
    try file.invoke(0);
    try t.expectEqual(@as(u32, 1), opened.n);
    try file.invoke(2);
    try t.expect(try wrap.get());
    try file.invoke(3);
    try t.expectEqualStrings("s", try size.get());
    try t.expectEqualStrings(bar.widget.path, try ui.it.str(try ui.it.eval(". cget -menu")));
    // Tk 9.1 gives a new menu no tear-off line: it has no entry.
    const pop = try api.Menu.create(&ui, ui.root(), .{});
    try t.expectEqual(@as(usize, 0), try pop.count());
}

test "api: a callback calls a method of the state" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const State = struct {
        n: u32 = 0,
        fn press(s: *@This(), _: api.Press) void {
            s.n += 1;
        }
    };
    var state: State = .{};
    const w = try ui.create("button", ui.root(), .{ .command = api.Callback(api.Press).from(&state, State.press) });
    var buf: [64]u8 = undefined;
    _ = ui.it.eval(try std.fmt.bufPrint(&buf, "{s} invoke; {s} invoke", .{ w.path, w.path })) catch |e| {
        std.debug.print("error: {s}\n", .{ui.lastError()});
        return e;
    };
    try t.expectEqual(@as(u32, 2), state.n);
    // The option is a command value of ztcl with no command of its name
    // (ztk#2247), and `cget` keeps it.
    try t.expectEqualStrings("", try ui.it.str(try ui.it.eval("info commands ::ztk::api::*")));
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{{*}}[{s} cget -command]", .{w.path}));
    try t.expectEqual(@as(u32, 3), state.n);
}

test "api: clipboard, wm title, and winfo" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    try root.clipboardClear();
    try root.clipboardAppend("-copied");
    try t.expectEqualStrings("-copied", try root.clipboardGet());
    try root.wmSetTitle("Tools");
    try t.expectEqualStrings("Tools", try ui.it.str(try ui.it.eval("wm title .")));
    const e = try api.Entry.create(&ui, root, .{ .width = 12 });
    try e.widget.pack(.{});
    try ui.update();
    try t.expectEqualStrings("Entry", try e.widget.winfoClass());
    try t.expect(try e.widget.winfoIsmapped());
    try t.expect(try e.widget.winfoReqwidth() > 0);
}

test "api: the calls of the app: toast, has, platform, tooltip, popup" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var buf: [64]u8 = undefined;
    const path = try ui.toast(.{ .text = "Saved", .duration = 50 });
    try t.expectEqualStrings("Label", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "winfo class {s}", .{path}))));
    _ = try ui.has("tray");
    try t.expect((try ui.platformOs()).len > 0);
    try t.expect((try ui.platformForm()).len > 0);
    try t.expectError(error.Refused, ui.has("-bad feature-"));
    const b = try api.Button.create(&ui, ui.root(), .{ .text = "Go" });
    try b.widget.tooltip("Runs it");
    try b.widget.tooltip("");
    const m = try api.Menu.create(&ui, ui.root(), .{ .tearoff = false });
    try m.widget.popup(10, 10);
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} unpost", .{m.widget.path}));
}

test "api: the stylesheets, the scheme, the style classes, and the styles of ttk" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const id = try ui.gpa.dupe(u8, try ui.styleAdd(".big { font-size: 30px; }"));
    defer ui.gpa.free(id);
    try t.expect(std.mem.startsWith(u8, id, "style"));
    try t.expectEqualStrings("", try ui.styleDiagnostics(id));
    try ui.styleRemove(id);
    try ui.styleSetScheme("dark");
    try t.expectEqualStrings("dark", try ui.styleGetScheme());
    try ui.styleSetScheme("light");
    try t.expectEqualStrings("light", try ui.styleGetScheme());
    try ui.styleSetTheme("classic");
    try t.expectEqualStrings("classic", try ui.styleGetTheme());
    try t.expectEqualStrings("ember modern classic pixel mono phosphor blueprint deck", try ui.styleThemes());
    try ui.styleSetTheme("modern");
    try ui.styleSetCursors("tk");
    try t.expectEqualStrings("tk", try ui.styleGetCursors());
    try t.expect(std.mem.indexOf(u8, try ui.styleSystem(), "scheme") != null);
    const b = try api.Button.create(&ui, ui.root(), .{ .text = "Go" });
    _ = try ui.styleAdd("Button { --ink: #123456; color: var(--ink); padding: 3px 9px; }");
    try t.expectEqualStrings("#123456", try b.widget.styleGet("--ink"));
    try t.expectEqualStrings("3 9 3 9", try b.widget.styleGet("padding"));
    try t.expectError(error.Refused, b.widget.styleGet("colour"));
    try ui.root().styleSetWindowScheme("dark");
    try t.expectEqualStrings("dark", try b.widget.styleGetWindowScheme());
    try t.expectEqualStrings("light", try ui.styleGetScheme());
    try ui.root().styleSetWindowScheme("inherit");
    try t.expectEqualStrings("light", try b.widget.styleGetWindowScheme());
    try t.expectError(error.Refused, b.widget.styleSetWindowScheme("dark"));
    try b.widget.classAdd("big");
    try b.widget.classAdd("wide");
    try t.expectEqualStrings("big wide", try b.widget.classNames());
    try b.widget.classRemove("big");
    try t.expectEqualStrings("wide", try b.widget.classNames());
    try b.widget.classClear();
    try t.expectEqualStrings("", try b.widget.classNames());
    try ui.ttkStyleSet("Big.TButton", "-foreground", "red");
    try t.expectEqualStrings("red", try ui.ttkStyleLookup("Big.TButton", "-foreground"));
    try ui.ttkStyleSetMap("Big.TButton", "-background", "active #1d4ed8");
    try t.expectEqualStrings("-background {active #1d4ed8}", try ui.ttkStyleGetMap("Big.TButton"));
    try ui.ttkStyleThemeUse("default");
    try t.expectError(error.Refused, ui.styleSetScheme("purple"));
}

test "api: watch calls a command value after each write of a variable, until unwatch" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const State = struct {
        n: u32 = 0,
        fn press(s: *@This(), _: api.Press) void {
            s.n += 1;
        }
    };
    var st: State = .{};
    const v = try ui.variable([]const u8, "a");
    const holds = ui.holds.items.len;
    const id = try v.watch(api.Callback(api.Press).from(&st, State.press));
    try v.set("b");
    var buf: [96]u8 = undefined;
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "set {s} c", .{v.name}));
    try t.expectEqual(@as(u32, 2), st.n);
    try v.unwatch(id);
    try v.set("d");
    try t.expectEqual(@as(u32, 2), st.n);
    // The trace runs a command value: no command has the name of the id
    // (ztk#2247), and unwatch frees its callback (ztk#2366).
    try t.expect(ui.it.findCommand(id) == null);
    try t.expectEqual(holds, ui.holds.items.len);
    var i: u32 = 0;
    while (i < 10_000) : (i += 1) try v.unwatch(try v.watch(api.Callback(api.Press).from(&st, State.press)));
    try t.expectEqual(holds, ui.holds.items.len);
}

test "api: after runs a callback one time and frees it" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const State = struct {
        n: u32 = 0,
        fn press(s: *@This(), _: api.Press) void {
            s.n += 1;
        }
    };
    var state: State = .{};
    const cb = api.Callback(api.Press).from(&state, State.press);
    const holds = ui.holds.items.len;
    _ = try ui.after(0, cb);
    const id = try ui.afterIdle(cb);
    try t.expect(std.mem.startsWith(u8, id, "after#"));
    const gone = try ui.after(10_000, cb);
    try ui.afterCancel(gone);
    try t.expectEqual(holds + 3, ui.holds.items.len);
    _ = try ui.it.eval("after 5 {set ::done 1}; vwait ::done");
    try ui.update();
    try t.expectEqual(@as(u32, 2), state.n);
    // The two that ran are free; the canceled one stays until deinit.
    try t.expectEqual(holds + 1, ui.holds.items.len);
}

test "api: bind gets the fields of an event of event generate" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const State = struct {
        x: i32 = 0,
        y: i32 = 0,
        button: i32 = 0,
        fn on(s: *@This(), e: api.Event) void {
            s.x = e.x;
            s.y = e.y;
            s.button = e.button;
        }
    };
    var state: State = .{};
    const l = try api.Label.create(&ui, ui.root(), .{ .text = "click", .width = 20, .height = 4 });
    try l.widget.pack(.{});
    try ui.update();
    try l.widget.bind("<Button-1>", api.Callback(api.Event).from(&state, State.on));
    try l.widget.eventGenerate(.{ .sequence = "<Button-1>", .x = 5, .y = 7 });
    try t.expectEqual(@as(i32, 5), state.x);
    try t.expectEqual(@as(i32, 7), state.y);
    try t.expectEqual(@as(i32, 1), state.button);
}

test "api: pack, grid, and place, with a pad of two values" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const f = try api.Frame.create(&ui, ui.root(), .{});
    const l = try api.Label.create(&ui, ui.root(), .{ .text = "a" });
    try l.widget.pack(.{ .side = .left, .padx = 16, .padx_right = 0, .in_ = f.widget });
    var buf: [128]u8 = undefined;
    const padx = try ui.it.eval(try std.fmt.bufPrint(&buf, "dict get [pack info {s}] -padx", .{l.widget.path}));
    try t.expectEqualStrings("16 0", try ui.it.str(padx));
    try l.widget.packForget();
    try f.widget.gridSetColumn(2, .{ .weight = 3 });
    const w = try ui.it.eval(try std.fmt.bufPrint(&buf, "grid columnconfigure {s} 2 -weight", .{f.widget.path}));
    try t.expectEqualStrings("3", try ui.it.str(w));
    try l.widget.place(.{ .relx = 0.5, .anchor = .center });
    const relx = try ui.it.eval(try std.fmt.bufPrint(&buf, "dict get [place info {s}] -relx", .{l.widget.path}));
    try t.expectEqualStrings("0.5", try ui.it.str(relx));
}

test "api: a validate callback gets the fields of Tk and its result is used" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const State = struct {
        last: [16]u8 = undefined,
        n: usize = 0,
        fn check(s: *@This(), v: api.Validate) bool {
            @memcpy(s.last[0..v.new.len], v.new);
            s.n = v.new.len;
            return std.mem.indexOfAny(u8, v.change, "0123456789") == null;
        }
    };
    var state: State = .{};
    const e = try api.Entry.create(&ui, ui.root(), .{ .validate = "key", .validatecommand = api.Callback(api.Validate).from(&state, State.check) });
    var buf: [128]u8 = undefined;
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} insert end ab; {s} insert end 7", .{ e.widget.path, e.widget.path }));
    try t.expectEqualStrings("ab7", state.last[0..state.n]);
    const got = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} get", .{e.widget.path}));
    try t.expectEqualStrings("ab", try ui.it.str(got));
    // The callback is a command value that gets its fields as words, so a
    // brace or a space in the text reaches it as typed (ztk#2247).
    try t.expectEqualStrings("", try ui.it.str(try ui.it.eval("info commands ::ztk::api::*")));
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} insert end \" \\{{x\"", .{e.widget.path}));
    try t.expectEqualStrings("ab {x", state.last[0..state.n]);
}

test "api: tk accessible of Tk 9.1 is an alias of ztk::accessible" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    _ = try ui.it.eval("button .b -text ★; tk accessible set_acc_name .b Favorite; tk accessible set_acc_role .b button; tk accessible set_acc_help .b {Marks it}");
    try t.expectEqualStrings("Favorite", try ui.it.str(try ui.it.eval("lindex [ztk::accessible .b] 1")));
    _ = try ui.it.eval("ztk::accessible .b -description {Marks the item}");
    try t.expectEqualStrings("Marks the item", try ui.it.str(try ui.it.eval("tk accessible get_acc_description .b")));
    try t.expectEqualStrings("button", try ui.it.str(try ui.it.eval("tk accessible get_acc_role .b")));
    try t.expectEqualStrings("Marks it", try ui.it.str(try ui.it.eval("tk accessible get_acc_help .b")));
    _ = try ui.it.eval("tk accessible emit_focus_change .b; tk accessible add_acc_object .b; tk accessible check_screenreader");
    try t.expectError(error.TclError, ui.it.eval("tk accessible set_acc_name .nope x"));
    try t.expectError(error.TclError, ui.it.eval("tk accessible bogus .b"));
}

test "api: Ui.init picks the backend from the environment" {
    var env: std.process.Environ.Map = .init(t.allocator);
    defer env.deinit();
    try env.put("ZTK_HEADLESS", "1");
    var ui: api.Ui = undefined;
    try ui.init(t.allocator, .{ .io = t.io, .environ_map = &env });
    defer ui.deinit();
    try t.expectEqualStrings("Hi", try (try api.Label.create(&ui, ui.root(), .{ .text = "Hi" })).get(.text));
    var none: api.Ui = undefined;
    try t.expectError(error.NoPlatform, none.init(t.allocator, .{ .io = t.io }));
}

test "api: run with ZTK_SCREENSHOT writes the picture and returns" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const n = try tmp.dir.realPathFile(t.io, ".", &buf);
    const file = try std.fmt.allocPrint(t.allocator, "{s}/shot.png", .{buf[0..n]});
    defer t.allocator.free(file);
    var env: std.process.Environ.Map = .init(t.allocator);
    defer env.deinit();
    try env.put("ZTK_HEADLESS", "1");
    try env.put("ZTK_SCREENSHOT", file);
    var ui: api.Ui = undefined;
    try ui.init(t.allocator, .{ .io = t.io, .environ_map = &env });
    defer ui.deinit();
    try (try api.Label.create(&ui, ui.root(), .{ .text = "Hi" })).pack(.{});
    try ui.run();
    const png = try tmp.dir.readFileAlloc(t.io, "shot.png", t.allocator, .limited(1 << 20));
    defer t.allocator.free(png);
    try t.expect(std.mem.startsWith(u8, png, "\x89PNG"));
}

test "api: the methods of the widgets of calls.zig" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const eq = t.expectEqualStrings;

    const e = (try api.TtkEntry.create(&ui, ui.root(), .{})).widget;
    try e.entryInsert("end", "hello world");
    try e.entryDelete("5", "end");
    try e.entrySetCursor("0");
    try e.entrySelect("0", "2");
    try e.entryClearSelection();
    try eq("hello", try e.entryGet());

    const c = (try api.Canvas.create(&ui, ui.root(), .{})).widget;
    const id = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "10 10 80 40", .fill = "red", .tags = "box" });
    try c.canvasSetItem(id, "-fill", "blue");
    try eq("blue", try c.canvasGetItem("box", "-fill"));
    try c.canvasCoords(id, "0 0 20 20");
    try c.canvasMove("box", 5, 5);
    try c.canvasRaise(id);
    try eq("5.0 5.0 25.0 25.0", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "{s} coords {s}", .{ c.path, id }))));
    try c.canvasDelete("all");
    try c.canvasArtboardCreate(.{ .name = "page", .size = "Letter", .origin = "10 20", .fill = "red", .visible = false });
    try c.canvasSetArtboard(.{ .name = "page", .orientation = "landscape" });
    try eq("10 20 1066 836 0", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "concat [{0s} artboard cget page -box] [{0s} artboard cget page -visible]", .{c.path}))));
    const g = try c.canvasGuideCreate(.{ .x = 40 });
    try eq("guide1", g);
    try c.canvasSetGuide(.{ .name = g, .y = 7.5 });
    try eq("7.5", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "{s} guide cget guide1 -y", .{c.path}))));
    try eq("guide2", try c.canvasGuideCreate(.{ .angle = 45, .through = "0 100" }));
    try c.canvasGuideDelete(g);
    try eq("guide2", try c.canvasGuideNames());
    _ = try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "{s} layer create marks -space screen", .{c.path}));
    try c.canvasSetGuideLayer("marks");
    try eq("marks", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "{s} guide layer", .{c.path}))));
    try c.canvasSetGuideLayer("");
    try eq("", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "{s} guide layer", .{c.path}))));
    try eq("page", try c.canvasArtboardNames());
    try c.canvasArtboardDelete("page");
    try eq("", try c.canvasArtboardNames());

    const tv = (try api.Treeview.create(&ui, ui.root(), .{})).widget;
    _ = try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "{s} configure -columns size", .{tv.path}));
    const top = try tv.treeviewInsert(.{ .parent = "", .index = "end", .text = "Docs", .open = true });
    const kid = try tv.treeviewInsert(.{ .parent = top, .index = "end", .text = "a.txt", .values = "12" });
    try tv.treeviewSetCell(kid, "size", "13");
    try eq(kid, try tv.treeviewChildren(top));
    try tv.treeviewSetSelection(kid);
    try tv.treeviewSee(kid);
    try eq(kid, try tv.treeviewGetSelection());
    try tv.treeviewDelete(top);
    try eq("", try tv.treeviewChildren(""));

    const cb = (try api.Combobox.create(&ui, ui.root(), .{ .values = "red green blue" })).widget;
    try t.expectEqual(@as(i64, -1), try cb.comboboxGetCurrent());
    try cb.comboboxSetCurrent("2");
    try t.expectEqual(@as(i64, 2), try cb.comboboxGetCurrent());
    try eq("blue", try cb.entryGet());

    const pb = (try api.Progressbar.create(&ui, ui.root(), .{})).widget;
    try pb.progressbarStep(25);
    try pb.progressbarStart(50);
    try pb.progressbarStop();

    const pw = (try api.TtkPanedwindow.create(&ui, ui.root(), .{})).widget;
    try pw.panedwindowAdd(.{ .child = (try api.Frame.create(&ui, pw, .{})).widget });
}

test "api: a get of a value that the field can not hold says why (ztk#1868)" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    // An empty text has no line 5: -endline stays "", which no i32 holds.
    const x = try api.Text.create(&ui, ui.root(), .{ .endline = 5 });
    try t.expectError(error.Refused, x.get(.endline));
    try t.expectEqualStrings("expected integer but got \"\"", ui.lastError());
}

test "api: wmGetTitle reads the title and textEditReset clears the undo stack" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    try root.wmSetTitle("Notes");
    try t.expectEqualStrings("Notes", try root.wmGetTitle());
    const x = try api.Text.create(&ui, root, .{ .undo = true });
    try x.widget.textInsert("end", "Plant");
    try x.widget.textEditReset();
    try t.expectError(error.Refused, x.widget.textEditUndo());
    try t.expectEqualStrings("Plant", try x.widget.textGet("1.0", "end-1c"));
}

test "api: pdfview makes a viewer of a PDF document (ztk#1756)" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    const doc = try ui.it.str(try ui.it.eval(
        \\package require ztcl::pdf
        \\set d [ztcl::pdf create]
        \\ztcl::pdf page $d 200 300
        \\ztcl::pdf page $d 200 300
        \\ztcl::pdf open [ztcl::pdf bytes $d]
    ));
    const v = try ui.pdfview(root, .{ .path = "", .document = doc, .zoom = "50", .gap = 4 });
    const script = try std.fmt.allocPrint(t.allocator, "list [{s} cget -zoom] [{s} cget -gap] [{s} pages]", .{ v.path, v.path, v.path });
    defer t.allocator.free(script);
    try t.expectEqualStrings("50 4 2", try ui.it.str(try ui.it.eval(script)));
    try t.expectError(error.Refused, ui.pdfview(root, .{ .path = "", .zoom = "5" }));
}

test "wm: a position of wm geometry is from the user, and a destroyed icon window ends" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const got = try ui.it.str(try ui.it.eval(
        \\toplevel .a
        \\set r [list [wm positionfrom .a]]
        \\wm geometry .a 100x50
        \\lappend r [wm positionfrom .a]
        \\wm geometry .a +0+0
        \\lappend r [wm positionfrom .a]
        \\wm positionfrom .a program
        \\wm geometry .a +5+5
        \\lappend r [wm positionfrom .a]
        \\toplevel .i
        \\wm iconwindow .a .i
        \\lappend r [wm iconwindow .a]
        \\destroy .i
        \\lappend r [wm iconwindow .a]
    ));
    try t.expectEqualStrings("{} {} user program .i {}", got);
}
