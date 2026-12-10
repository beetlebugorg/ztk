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
    try t.expectEqualStrings("-name Favorite -description {Marks the item}", try ui.it.str(try ui.it.eval(script)));
    _ = try ui.it.eval("label .x -text Plain; ztk::accessible .x -name {Plain label}");
    try t.expectEqualStrings("Plain label", try ui.it.str(try ui.it.eval("lindex [ztk::accessible .x] 1")));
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
    // A menu with the default tear-off line counts it as an entry, as Tk.
    const pop = try api.Menu.create(&ui, ui.root(), .{});
    try t.expectEqual(@as(usize, 1), try pop.count());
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
    try t.expectEqualStrings("ember modern classic pixel mono phosphor blueprint", try ui.styleThemes());
    try ui.styleSetTheme("modern");
    try ui.styleSetCursors("tk");
    try t.expectEqualStrings("tk", try ui.styleGetCursors());
    try t.expect(std.mem.indexOf(u8, try ui.styleSystem(), "scheme") != null);
    const b = try api.Button.create(&ui, ui.root(), .{ .text = "Go" });
    try b.widget.classAdd("big");
    try b.widget.classAdd("wide");
    try t.expectEqualStrings("big wide", try b.widget.classNames());
    try b.widget.classRemove("big");
    try t.expectEqualStrings("wide", try b.widget.classNames());
    try b.widget.classClear();
    try t.expectEqualStrings("", try b.widget.classNames());
    try ui.ttkStyleSet("Big.TButton", "-foreground", "red");
    try t.expectEqualStrings("red", try ui.ttkStyleLookup("Big.TButton", "-foreground"));
    try ui.ttkStyleThemeUse("default");
    try t.expectError(error.Refused, ui.styleSetScheme("purple"));
}

test "api: watch calls a callback after each write of a variable, until unwatch" {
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
    try t.expect(ui.it.findCommand(id) == null);
    // The callback is free.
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

test "api: the C ABI runs a widget command from the handle, as Tcl would" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    const e = (try api.TtkEntry.create(&ui, ui.root(), .{})).widget;
    const h = try c.handle(e.path);
    const p: abi.Value = .{ .str = e.path };

    try c.runWidget(h, &.{ p, .{ .str = "insert" }, .{ .str = "end" }, .{ .str = "hi" } });
    try t.expectEqualStrings("hi", try c.runWidgetText(h, &.{ p, .{ .str = "get" } }));

    // One compute unit, as a call through Tcl spends.
    const before = ui.it.compute_limit;
    _ = try c.runWidgetText(h, &.{ p, .{ .str = "get" } });
    const direct = before - ui.it.compute_limit;
    const before2 = ui.it.compute_limit;
    _ = try c.runText(&.{ p, .{ .str = "get" } });
    try t.expectEqual(before2 - ui.it.compute_limit, direct);

    // A bad subcommand is an error, with the message of Tcl.
    try t.expectError(error.Refused, c.runWidgetText(h, &.{ p, .{ .str = "nosuch" } }));

    // With a trace of execution, the call goes through Tcl.
    var buf: [128]u8 = undefined;
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "proc saw args {{incr ::seen}}; trace add execution {s} enter saw", .{e.path}));
    _ = try ui.it.eval("set ::seen 0");
    _ = try c.runWidgetText(h, &.{ p, .{ .str = "get" } });
    try t.expectEqualStrings("1", try ui.it.str(try ui.it.eval("set ::seen")));

    // A delete of the command destroys the widget, as in Tk, so a call
    // through the handle finds no widget.
    const e2 = (try api.TtkEntry.create(&ui, ui.root(), .{})).widget;
    const h2 = try c.handle(e2.path);
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "rename {s} {{}}", .{e2.path}));
    try t.expectError(error.Destroyed, c.runWidgetText(h2, &.{ .{ .str = e2.path }, .{ .str = "get" } }));
}

test "api: the precompiled paths of the C ABI give what the path of Tcl gives" {
    const abi = @import("../abi.zig");
    const fast = abi.fast;
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    var buf: [160]u8 = undefined;
    // A ttk entry and a classic entry, each with the same edits through
    // the fast path and through Tcl.
    inline for (.{ "ttk::entry", "entry" }) |cls| {
        _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} .f1; {s} .t1", .{ cls, cls }));
        const h = try c.handle(".f1");
        try t.expect(try fast.entry_insert(&c, h, "end", "hello world"));
        try t.expect(try fast.entry_delete(&c, h, "5", "end"));
        try t.expect(try fast.entry_insert(&c, h, "0", ">"));
        _ = try ui.it.eval(".t1 insert end {hello world}; .t1 delete 5 end; .t1 insert 0 >");
        try t.expectEqualStrings(try ui.it.str(try ui.it.eval(".t1 get")), (try fast.entry_get(&c, h)).?);
        // The cursor and the selection, as through Tcl.
        try t.expect(try fast.entry_set_cursor(&c, h, "2"));
        try t.expect(try fast.entry_select(&c, h, "1", "end"));
        _ = try ui.it.eval(".t1 icursor 2; .t1 selection range 1 end");
        inline for (.{ "index insert", "index sel.first", "index sel.last" }) |q| {
            const a = try ui.it.str(try ui.it.eval(".f1 " ++ q));
            const b = try ui.it.str(try ui.it.eval(".t1 " ++ q));
            try t.expectEqualStrings(b, a);
        }
        try t.expect(try fast.entry_clear_selection(&c, h));
        try t.expectEqualStrings("0", try ui.it.str(try ui.it.eval(".f1 selection present")));
        try t.expectError(error.Refused, fast.entry_select(&c, h, "0", "nowhere"));
        // A bad index is the error of Tcl.
        try t.expectError(error.Refused, fast.entry_insert(&c, h, "nowhere", "x"));
        // A disabled entry takes no edit, as through Tcl.
        _ = try ui.it.eval(if (comptime std.mem.eql(u8, cls, "entry")) ".f1 configure -state disabled" else ".f1 state disabled");
        try t.expect(try fast.entry_insert(&c, h, "end", "!"));
        try t.expectEqualStrings(">hello", (try fast.entry_get(&c, h)).?);
        // One compute unit, as a call through Tcl.
        const before = ui.it.compute_limit;
        _ = try fast.entry_get(&c, h);
        try t.expectEqual(before - 1, ui.it.compute_limit);
        _ = try ui.it.eval("destroy .f1 .t1");
    }
    // Another class, or a trace on the command: the path of Tcl.
    _ = try ui.it.eval("label .l; entry .e; proc saw args {}; trace add execution .e enter saw");
    try t.expect((try fast.entry_get(&c, try c.handle(".l"))) == null);
    try t.expect((try fast.entry_get(&c, try c.handle(".e"))) == null);
}

test "api: the typed grid of the C ABI gives what grid of Tcl gives" {
    const abi = @import("../abi.zig");
    const fast = abi.fast;
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    // The fields of ztk_grid_options (bindings/c/abi/geometry.zig).
    const Opts = struct {
        set_row: bool = false,
        row: i64 = 0,
        set_column: bool = false,
        column: i64 = 0,
        set_rowspan: bool = false,
        rowspan: i64 = 0,
        set_columnspan: bool = false,
        columnspan: i64 = 0,
        sticky: ?[*:0]const u8 = null,
        set_padx: bool = false,
        padx: i64 = 0,
        set_padx_right: bool = false,
        padx_right: i64 = 0,
        set_pady: bool = false,
        pady: i64 = 0,
        set_pady_bottom: bool = false,
        pady_bottom: i64 = 0,
        set_ipadx: bool = false,
        ipadx: i64 = 0,
        set_ipady: bool = false,
        ipady: i64 = 0,
        in_: u64 = 0,
    };
    _ = try ui.it.eval("frame .p; frame .p.a; frame .p.b; frame .q; frame .q.a; frame .q.b");
    const o: Opts = .{ .set_row = true, .row = 2, .set_column = true, .column = 1, .set_columnspan = true, .columnspan = 2, .sticky = "nsew", .set_padx = true, .padx = 2, .set_padx_right = true, .padx_right = 5, .set_pady = true, .pady = 3, .set_ipady = true, .ipady = 4 };
    const before = ui.it.compute_limit;
    try t.expect(try fast.grid(&c, try c.handle(".p.a"), o));
    try t.expectEqual(before - 1, ui.it.compute_limit);
    try t.expect(try fast.grid(&c, try c.handle(".p.b"), Opts{}));
    _ = try ui.it.eval("grid .q.a -row 2 -column 1 -columnspan 2 -sticky nsew -padx {2 5} -pady 3 -ipady 4; grid .q.b");
    inline for (.{ "a", "b" }) |n| {
        const x = try ui.it.str(try ui.it.eval("string map {.p .q} [grid info .p." ++ n ++ "]"));
        const y = try ui.it.str(try ui.it.eval("grid info .q." ++ n));
        try t.expectEqualStrings(y, x);
    }
    // A second call changes only the options that it sets.
    try t.expect(try fast.grid(&c, try c.handle(".p.a"), Opts{ .set_row = true, .row = 0 }));
    try t.expectEqualStrings("-in .p -column 1 -row 0 -columnspan 2 -rowspan 1 -ipadx 0 -ipady 4 -padx {2 5} -pady 3 -sticky nesw", try ui.it.str(try ui.it.eval("grid info .p.a")));
    // A bad sticky or a toplevel is the error of Tcl.
    try t.expectError(error.Refused, fast.grid(&c, try c.handle(".p.a"), Opts{ .sticky = "q" }));
    try t.expectError(error.Refused, fast.grid(&c, try c.handle("."), Opts{}));
    // Values that Tcl refuses and -in take the path of Tcl.
    try t.expect(!try fast.grid(&c, try c.handle(".p.a"), Opts{ .set_row = true, .row = -1 }));
    try t.expect(!try fast.grid(&c, try c.handle(".p.a"), Opts{ .set_rowspan = true, .rowspan = 0 }));
    try t.expect(!try fast.grid(&c, try c.handle(".p.a"), Opts{ .set_ipadx = true, .ipadx = -2 }));
    try t.expect(!try fast.grid(&c, try c.handle(".p.a"), Opts{ .in_ = try c.handle(".p") }));
    // A trace on grid, or another grid: the path of Tcl.
    _ = try ui.it.eval("proc saw args {}; trace add execution grid enter saw");
    try t.expect(!try fast.grid(&c, try c.handle(".p.a"), Opts{}));
    _ = try ui.it.eval("trace remove execution grid enter saw; rename grid tk_grid; proc grid args {}");
    try t.expect(!try fast.grid(&c, try c.handle(".p.a"), Opts{}));
}

test "api: the typed canvas move and coords of the C ABI give what Tcl gives" {
    const abi = @import("../abi.zig");
    const fast = abi.fast;
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    _ = try ui.it.eval("canvas .a; canvas .b; foreach w {.a .b} { $w create rectangle 1 2 3 4 -tags r; $w create line 0 0 5 5 -tags r; $w create oval 0 0 9 9 }");
    const h = try c.handle(".a");
    const before = ui.it.compute_limit;
    try t.expect(try fast.canvas_move(&c, h, "r", 3, -4));
    try t.expectEqual(before - 1, ui.it.compute_limit);
    try t.expect(try fast.canvas_coords(&c, h, "3", "10 11 2c 13"));
    try t.expect(try fast.canvas_coords(&c, h, "2", "0 0 1 1 2 2"));
    _ = try ui.it.eval(".b move r 3 -4; .b coords 3 10 11 2c 13; .b coords 2 0 0 1 1 2 2");
    inline for (.{ "1", "2", "3" }) |id| {
        const x = try ui.it.str(try ui.it.eval(".a coords " ++ id));
        const y = try ui.it.str(try ui.it.eval(".b coords " ++ id));
        try t.expectEqualStrings(y, x);
    }
    // No item: nothing changes, as in Tcl.
    try t.expect(try fast.canvas_move(&c, h, "nothing", 1, 1));
    try t.expect(try fast.canvas_coords(&c, h, "nothing", "1 2 3 4"));
    // A bad distance or count is the error of Tcl.
    try t.expectError(error.Refused, fast.canvas_coords(&c, h, "1", "1 2 x 4"));
    try t.expectError(error.Refused, fast.canvas_coords(&c, h, "1", "1 2 3"));
    // Another class, or a trace on the command: the path of Tcl.
    _ = try ui.it.eval("label .l; proc saw args {}; trace add execution .b enter saw");
    try t.expect(!try fast.canvas_move(&c, try c.handle(".l"), "1", 1, 1));
    try t.expect(!try fast.canvas_move(&c, try c.handle(".b"), "1", 1, 1));
}

test "api: the typed pack of the C ABI gives what pack of Tcl gives" {
    const abi = @import("../abi.zig");
    const fast = abi.fast;
    const types = @import("../api/types.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    // The fields of ztk_pack_options (bindings/c/abi/geometry.zig).
    const Opts = struct {
        set_side: bool = false,
        side: c_int = 0,
        set_fill: bool = false,
        fill: c_int = 0,
        set_expand: bool = false,
        expand: bool = false,
        set_anchor: bool = false,
        anchor: c_int = 0,
        set_padx: bool = false,
        padx: i64 = 0,
        set_padx_right: bool = false,
        padx_right: i64 = 0,
        set_pady: bool = false,
        pady: i64 = 0,
        set_pady_bottom: bool = false,
        pady_bottom: i64 = 0,
        set_ipadx: bool = false,
        ipadx: i64 = 0,
        set_ipady: bool = false,
        ipady: i64 = 0,
        in_: u64 = 0,
        before: u64 = 0,
        after: u64 = 0,
    };
    _ = try ui.it.eval("frame .p; frame .p.a; frame .p.b; frame .q; frame .q.a; frame .q.b");
    const o: Opts = .{
        .set_side = true,
        .side = @backingInt(types.Side.left),
        .set_fill = true,
        .fill = @backingInt(types.Fill.y),
        .set_expand = true,
        .expand = true,
        .set_anchor = true,
        .anchor = @backingInt(types.Anchor.n),
        .set_padx = true,
        .padx = 2,
        .set_pady = true,
        .pady = 3,
        .set_pady_bottom = true,
        .pady_bottom = 4,
        .set_ipadx = true,
        .ipadx = 5,
    };
    const before = ui.it.compute_limit;
    try t.expect(try fast.pack(&c, try c.handle(".p.a"), o));
    try t.expectEqual(before - 1, ui.it.compute_limit);
    try t.expect(try fast.pack(&c, try c.handle(".p.b"), Opts{}));
    _ = try ui.it.eval("pack .q.a -side left -fill y -expand 1 -anchor n -padx 2 -pady {3 4} -ipadx 5; pack .q.b");
    inline for (.{ "a", "b" }) |n| {
        const x = try ui.it.str(try ui.it.eval("string map {.p .q} [pack info .p." ++ n ++ "]"));
        const y = try ui.it.str(try ui.it.eval("pack info .q." ++ n));
        try t.expectEqualStrings(y, x);
    }
    try t.expectEqualStrings(".p.a .p.b", try ui.it.str(try ui.it.eval("pack slaves .p")));
    // A second call changes only the options that it sets.
    try t.expect(try fast.pack(&c, try c.handle(".p.a"), Opts{ .set_side = true, .side = @backingInt(types.Side.top) }));
    try t.expectEqualStrings("-in .p -anchor n -expand 1 -fill y -ipadx 5 -ipady 0 -padx 2 -pady {3 4} -side top", try ui.it.str(try ui.it.eval("pack info .p.a")));
    // Values that Tcl refuses, -in, -before, and -after take the path of Tcl.
    try t.expect(!try fast.pack(&c, try c.handle(".p.a"), Opts{ .set_padx = true, .padx = -1 }));
    try t.expect(!try fast.pack(&c, try c.handle(".p.a"), Opts{ .set_side = true, .side = 9 }));
    try t.expect(!try fast.pack(&c, try c.handle(".p.a"), Opts{ .in_ = try c.handle(".p") }));
    // A toplevel is the error of Tcl.
    try t.expectError(error.Refused, fast.pack(&c, try c.handle("."), Opts{}));
    // Another pack, then the original back: the path of Tcl, then the
    // fast path again (the command of a fast path stays only for one
    // epoch of the interp).
    try t.expect(try fast.pack(&c, try c.handle(".p.a"), Opts{}));
    _ = try ui.it.eval("rename pack tk_pack; proc pack args {}");
    try t.expect(!try fast.pack(&c, try c.handle(".p.a"), Opts{}));
    _ = try ui.it.eval("rename pack {}; rename tk_pack pack");
    try t.expect(try fast.pack(&c, try c.handle(".p.a"), Opts{}));
    // A trace on pack, or another pack: the path of Tcl.
    _ = try ui.it.eval("proc saw args {}; trace add execution pack enter saw");
    try t.expect(!try fast.pack(&c, try c.handle(".p.a"), Opts{}));
    _ = try ui.it.eval("trace remove execution pack enter saw; rename pack tk_pack; proc pack args {}");
    try t.expect(!try fast.pack(&c, try c.handle(".p.a"), Opts{}));
}

test "api: font, image, option, bindtags, selection, tk, and tkwait" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    // font
    try t.expectEqualStrings("big", try ui.fontCreate(.{ .name = "big", .family = "Helvetica", .size = 20, .weight = "bold" }));
    try t.expectEqualStrings("bold", try ui.fontActual("big", "-weight"));
    try t.expect(try ui.fontMeasure("big", "hello") > 0);
    try t.expect(try ui.fontMetrics("big", "-linespace") > 0);
    try ui.fontSet(.{ .name = "big", .size = 30 });
    try t.expectEqualStrings("30", try ui.it.str(try ui.it.eval("font configure big -size")));
    try t.expect((try ui.fontFamilies()).len > 0);
    try ui.fontDelete("big");
    try t.expectEqualStrings("0", try ui.it.str(try ui.it.eval("expr {\"big\" in [font names]}")));
    // image: a PNG of one pixel
    const png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
    try t.expectEqualStrings("dot", try ui.imageCreatePhoto(.{ .name = "dot", .data = png }));
    try t.expectEqual(@as(i64, 1), try ui.imageWidth("dot"));
    try t.expectEqual(@as(i64, 1), try ui.imageHeight("dot"));
    try t.expectEqualStrings("photo", try ui.imageType("dot"));
    try t.expect(std.mem.indexOf(u8, try ui.imageNames(), "dot") != null);
    try ui.imageDelete("dot");
    // option
    try ui.optionAdd("*Label.background", "gray90");
    const l = try api.Label.create(&ui, root, .{ .text = "x" });
    try t.expectEqualStrings("gray90", try l.widget.optionGet("background", "Background"));
    try ui.optionClear();
    try t.expectEqualStrings("", try l.widget.optionGet("background", "Background"));
    // bindtags
    const a = ui.arena.allocator();
    const tags = try a.dupe(u8, try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(a, "bindtags {s}", .{l.widget.path}))));
    try t.expectEqualStrings(tags, try l.widget.bindtagsGet());
    try l.widget.bindtagsSet("mytag all");
    try t.expectEqualStrings("mytag all", try l.widget.bindtagsGet());
    // selection
    try root.selectionClear(.{});
    try root.selectionClear(.{ .selection = "CLIPBOARD" });
    // tk
    const name = try a.dupe(u8, try ui.tkSetAppname("demo"));
    try t.expectEqualStrings(name, try ui.tkGetAppname());
    try ui.tkSetScaling(2.0);
    try t.expectEqual(@as(f64, 2.0), try std.fmt.parseFloat(f64, try ui.tkGetScaling()));
    const ws = try ui.tkWindowingsystem();
    try t.expect(std.mem.eql(u8, ws, "x11") or std.mem.eql(u8, ws, "aqua") or std.mem.eql(u8, ws, "win32"));
    // tkwait: a timer sets the variable and destroys the widget.
    _ = try ui.it.eval("after 1 {set ::done 1}");
    try ui.tkwaitVariable("done");
    try t.expectEqualStrings("1", try ui.it.str(try ui.it.eval("set ::done")));
    const b = try api.Label.create(&ui, root, .{ .text = "gone" });
    _ = try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "after 1 {{destroy {s}}}", .{b.widget.path}));
    try b.widget.tkwaitWindow();
    try t.expectEqualStrings("0", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "winfo exists {s}", .{b.widget.path}))));
}

test "api: ztk::clock, snapshot, tree, hotkey, and limit" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    const l = try api.Label.create(&ui, root, .{ .text = "pic" });
    try l.widget.pack(.{});
    try ui.update();
    try ui.clockSet(1000);
    try t.expectEqual(@as(i64, 1000), try ui.clockGet());
    const png = try ui.arena.allocator().dupe(u8, try l.widget.snapshot());
    try t.expect(std.mem.startsWith(u8, png, "iVBORw0KGgo"));
    try t.expect(std.mem.indexOf(u8, try root.tree(), l.widget.path) != null);
    try t.expectEqualStrings("", try ui.hotkeyNames());
    // A shortcut of the system needs the grant of the embedder.
    const Nop = struct {
        fn press(_: *@This(), _: api.Press) void {}
    };
    var nop: Nop = .{};
    try t.expectError(error.Refused, ui.hotkeyAdd("Control-Alt-k", .from(&nop, Nop.press)));
    try t.expectEqualStrings("4", try ui.limitCompute(1000, "expr {2 + 2}"));
    try t.expectError(error.Refused, ui.limitCompute(50, "while 1 {}"));
}

test "api: ztk::inject, photo, animate, and flex" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    const a = ui.arena.allocator();
    // inject: a click in the middle of a button runs its command.
    const Count = struct {
        n: u32 = 0,
        fn press(c: *@This(), _: api.Press) void {
            c.n += 1;
        }
    };
    var count: Count = .{};
    const b = try api.Button.create(&ui, root, .{ .text = "Go", .command = .from(&count, Count.press) });
    try b.widget.pack(.{});
    try ui.update();
    const x = try b.widget.winfoX() + @divTrunc(try b.widget.winfoWidth(), 2);
    const y = try b.widget.winfoY() + @divTrunc(try b.widget.winfoHeight(), 2);
    try root.injectMotion(.{ .x = x, .y = y });
    try root.injectPress(.{ .button = 1, .x = x, .y = y });
    try root.injectRelease(.{ .button = 1, .x = x, .y = y });
    try ui.update();
    try t.expectEqual(@as(u32, 1), count.n);
    // photo: a PNG of one pixel, scaled to 4 by 3.
    const png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
    _ = try ui.imageCreatePhoto(.{ .name = "dot", .data = png });
    _ = try ui.imageCreatePhoto(.{ .name = "big" });
    try ui.photoResize(.{ .src = "dot", .dst = "big", .width = 4, .height = 3 });
    try t.expectEqual(@as(i64, 4), try ui.imageWidth("big"));
    try t.expectEqual(@as(i64, 3), try ui.imageHeight("big"));
    try ui.photoRotate(.{ .src = "big", .dst = "big", .degrees = 90 });
    try t.expectEqual(@as(i64, 3), try ui.imageWidth("big"));
    // animate
    const l = try api.Label.create(&ui, root, .{ .text = "fade" });
    const id = try a.dupe(u8, try l.widget.animate(.{ .option = "-background", .value = "red", .duration = 1000 }));
    try t.expect(std.mem.indexOf(u8, try ui.animateInfo(), id) != null);
    try ui.animateCancel(id);
    // flex
    const f = try api.Frame.create(&ui, root, .{});
    try f.widget.flexContainer(.{ .gap = "8", .direction = "column" });
    const item = try api.Label.create(&ui, f.widget, .{ .text = "item" });
    try item.widget.flexItem(.{ .grow = 1 });
    const info = try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(a, "flex info {s}", .{item.widget.path})));
    try t.expect(std.mem.indexOf(u8, info, "-grow 1") != null);
    try item.widget.flexForget();
}

test "api: ztk::debug, game, and scene" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    const a = ui.arena.allocator();
    // debug
    try ui.debugSetSources(true);
    const l = try api.Label.create(&ui, root, .{ .text = "why" });
    try l.widget.pack(.{});
    try ui.update();
    try t.expect(std.mem.indexOf(u8, try l.widget.debugWhyOption("-text"), "why") != null);
    try t.expect((try l.widget.debugGeometry()).len > 0);
    try t.expect(std.mem.indexOf(u8, try root.debugTree(), l.widget.path) != null);
    try ui.debugSetSources(false);
    try ui.debugSetSources(true);
    try ui.debugMark("m1");
    try t.expectEqualStrings("m1", try ui.debugMarks());
    try ui.debugForget("m1");
    // game
    const Steps = struct {
        n: u32 = 0,
        fn press(c: *@This(), _: api.Press) void {
            c.n += 1;
        }
    };
    var steps: Steps = .{};
    try ui.gameAction(.{ .name = "jump", .keys = "space" });
    try t.expect(!try ui.gamePressed("jump"));
    try ui.gameAxis(.{ .name = "x", .keys = "Left Right" });
    try t.expectEqual(@as(f64, 0), try ui.gameGetAxis("x"));
    try ui.gameLoop(.{ .update = .from(&steps, Steps.press), .rate = 60 });
    try ui.gamePause();
    try ui.gameStep(3);
    try t.expectEqual(@as(u32, 3), steps.n);
    try t.expectEqual(@as(i64, 3), try ui.gameTime());
    try ui.gameSetSeed(7);
    const r1 = try ui.gameRandomInt(1, 100);
    try ui.gameSetSeed(7);
    try t.expectEqual(r1, try ui.gameRandomInt(1, 100));
    const f = try ui.gameRandom();
    try t.expect(f >= 0 and f <= 1);
    try ui.gameStop();
    // scene
    const path = try a.dupe(u8, try ui.sceneCreate(.{ .pathname = ".sky", .width = "100", .height = "50" }));
    try t.expectEqualStrings(".sky", path);
    const sky = ui.window(path);
    try sky.sceneBackdrop("%W create rectangle 0 0 100 50 -fill navy");
    try sky.scenePaint(.{ .color = "#ffd27a", .x0 = 1, .y0 = 1, .x1 = 5, .y1 = 5 });
    try t.expect(std.mem.indexOf(u8, try sky.sceneInfo(), "items") != null);
}

test "api: the pictures of ztk::draw, native and through the calls" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const gpa = ui.app.gpa;
    // Native: a path and a picture of the drawing API, with no Tcl.
    const pic = try ui.picture("tri");
    var p: api.Ui.Draw.Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 20, 0);
    try p.lineTo(gpa, 10, 16);
    try p.close(gpa);
    try pic.fill(gpa, &p, .{ .color = .{ 1, 0, 0, 1 } });
    ui.pictureChanged();
    // The calls, as the C, Go, and Rust bindings make them.
    try t.expectEqualStrings("sq", try ui.drawCreate("sq"));
    try ui.drawFill(.{ .name = "sq", .d = "M 0 0 h 10 v 10 h -10 Z", .color = "#00ff00", .opacity = 0.5 });
    try ui.drawStroke(.{ .name = "sq", .d = "M 0 12 h 10", .color = "black", .width = 2, .cap = .round, .join = .bevel, .dash = "3 2" });
    try ui.drawPush(.{ .name = "sq", .transform = "1 0 0 1 20 0", .clip = "0 0 40 40", .opacity = 0.5 });
    try ui.drawRect(.{ .name = "sq", .x = 0, .y = 0, .width = 10, .height = 6, .color = "red", .radius = "2", .smooth = true, .borderwidth = 1, .bordercolor = "blue" });
    try ui.drawText(.{ .name = "sq", .x = 0, .y = 20, .text = "Hi", .font = "TkDefaultFont", .color = "black" });
    try ui.drawImage(.{ .name = "sq", .photo = "none", .x = 0, .y = 0, .width = 4, .height = 4, .nearest = true });
    try ui.drawPicture(.{ .name = "sq", .other = "tri", .transform = "0.5 0 0 0.5 0 0" });
    try ui.drawPop("sq");
    try t.expectEqualStrings("tri sq", try ui.drawNames());
    try t.expectEqualStrings("8", try ui.it.str(try ui.it.eval("dict get [ztk::draw info sq] commands")));
    // A canvas item shows the native picture.
    _ = try ui.it.eval("canvas .dc -width 60 -height 40; pack .dc; .dc create picture 10 10 -picture tri -tags t");
    try ui.update();
    try t.expectEqualStrings("10 10 30 26", try ui.it.str(try ui.it.eval(".dc bbox t")));
    try ui.drawClear("sq");
    try ui.drawDelete("sq");
    try t.expect(ui.deletePicture("tri"));
    try t.expect(!ui.deletePicture("tri"));
    try t.expectEqualStrings("", try ui.drawNames());
}

test "api: the ttk, button, field, scale, pane, and treeview calls of calls.zig" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const eq = t.expectEqualStrings;

    const b = (try api.TtkButton.create(&ui, ui.root(), .{ .text = "Go" })).widget;
    _ = try b.widgetSetState("disabled");
    try t.expect(try b.widgetInstate("disabled"));
    try eq("disabled", try b.widgetGetState());

    const e = (try api.TtkEntry.create(&ui, ui.root(), .{})).widget;
    try e.entryInsert("end", "hello");
    try t.expectEqual(@as(i64, 5), try e.entryIndex("end"));
    try t.expect(try e.entryValidate());

    const sb = (try api.TtkSpinbox.create(&ui, ui.root(), .{})).widget;
    try sb.entrySetText("7");
    try eq("7", try sb.entryGet());

    const s = (try api.TtkScale.create(&ui, ui.root(), .{ .to = 10 })).widget;
    try s.scaleSetValue(4);
    try t.expectEqual(@as(f64, 4), try s.scaleGet());

    const sc = (try api.TtkScrollbar.create(&ui, ui.root(), .{})).widget;
    try sc.scrollbarSetView(0.25, 0.75);
    try eq("0.25 0.75", try sc.scrollbarGet());

    const tv = (try api.Treeview.create(&ui, ui.root(), .{})).widget;
    const a = try tv.treeviewInsert(.{ .parent = "", .index = "end", .text = "A" });
    const c = try tv.treeviewInsert(.{ .parent = "", .index = "end", .text = "B" });
    try t.expect(try tv.treeviewExists(a));
    try eq(c, try tv.treeviewNext(a));
    try tv.treeviewMove(c, "", "0");
    try t.expectEqual(@as(i64, 0), try tv.treeviewIndex(c));
    try tv.treeviewSetFocus(a);
    try eq(a, try tv.treeviewGetFocus());

    const pw = (try api.TtkPanedwindow.create(&ui, ui.root(), .{})).widget;
    const f1 = (try api.TtkFrame.create(&ui, pw, .{})).widget;
    try pw.panedwindowAdd(.{ .child = f1 });
    try eq(f1.path, try pw.panedwindowPanes());
    try pw.panedwindowForget("0");
    try eq("", try pw.panedwindowPanes());

    try t.expect((try ui.ttkStyleElementNames()).len > 0);
}

test "api: the canvas, text, listbox, and menu calls of calls.zig" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const eq = t.expectEqualStrings;

    const c = (try api.Canvas.create(&ui, ui.root(), .{})).widget;
    const id = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "0 0 10 10", .tags = "box" });
    try c.canvasAddtag("big", "withtag", id);
    try eq("box big", try c.canvasGettags(id));
    try eq("rectangle", try c.canvasType(id));
    try c.canvasDtag(id, "big");
    try eq(id, try c.canvasFind("withtag", "box"));

    const tx = (try api.Text.create(&ui, ui.root(), .{})).widget;
    try tx.textInsert("end", "hello");
    try eq("hello", try tx.textGet("1.0", "1.end"));
    // A mark of left gravity stays before the text that goes in at it.
    try tx.textMarkSet("m", "1.2");
    try eq("right", try tx.textGetMarkGravity("m"));
    try tx.textSetMarkGravity("m", "left");
    try eq("left", try tx.textGetMarkGravity("m"));
    try tx.textInsert("m", "X");
    try eq("1.2", try tx.textIndex("m"));
    try tx.textDelete("1.2", "1.3");
    try t.expect(try tx.textCompare("1.0", "<", "1.end"));
    try eq("1.2", try tx.textSearch("l", "1.0"));

    const lb = (try api.Listbox.create(&ui, ui.root(), .{})).widget;
    try lb.textInsert("end", "a");
    try lb.textInsert("end", "b");
    try t.expectEqual(@as(i64, 2), try lb.listboxSize());
    try lb.listboxSetSelection("1", "1");
    try eq("1", try lb.listboxGetSelection());

    const m = (try api.Menu.create(&ui, ui.root(), .{})).widget;
    try m.menuAdd(.{ .kind = "command", .label = "Open" });
    try eq("command", try m.menuType("end"));
    try eq("Open", try m.menuGetEntry("end", "-label"));
}

test "api: the wm, winfo, geometry, and command calls of calls.zig" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const eq = t.expectEqualStrings;

    const top = (try api.Toplevel.create(&ui, ui.root(), .{})).widget;
    try top.wmSetMinsize(100, 80);
    try top.wmSetResizable(false, true);
    var rbuf: [64]u8 = undefined;
    try eq("0 1", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&rbuf, "wm resizable {s}", .{top.path}))));
    const f = (try api.Frame.create(&ui, top, .{})).widget;
    try t.expect(try f.winfoExists());
    try eq(top.path, try f.winfoParent());
    try eq(top.path, try f.winfoToplevel());
    try f.grid(.{});
    try eq(f.path, try top.gridSlaves());
    try top.gridSetPropagate(false);
    try eq("0", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&rbuf, "grid propagate {s}", .{top.path}))));
    try f.gridRemove();
    try eq("", try top.gridSlaves());
    try ui.eventAdd("<<Go>>", "<Control-g>");
    try eq("<Control-Key-g>", try ui.it.str(try ui.it.eval("event info <<Go>>")));
    try t.expect((try ui.imageTypes()).len > 0);
    try f.destroyWidget();
    try t.expect(try top.winfoExists());
}

test "api: the command of a scrollbar gives moveto and scroll, and the view calls take them" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const l = try api.Listbox.create(&ui, ui.root(), .{ .height = 2 });
    try l.pack(.{});
    try l.insert(.end, &.{ "0", "1", "2", "3", "4", "5", "6", "7", "8", "9" });
    try ui.update();
    // The command of the scrollbar moves the view of the listbox, as
    // `-command {.l yview}` does in Tcl.
    const State = struct {
        list: api.Widget,
        seen: ?api.View = null,
        fn view(s: *@This(), ev: api.View) void {
            s.seen = ev;
            switch (ev.action) {
                .moveto => s.list.textYviewMoveto(ev.fraction) catch {},
                .scroll => s.list.textYviewScroll(ev.number, ev.what) catch {},
            }
        }
    };
    var state: State = .{ .list = l.widget };
    inline for (.{ "scrollbar", "ttk::scrollbar" }) |kind| {
        const sb = try ui.create(kind, ui.root(), .{ .command = api.Callback(api.View).from(&state, State.view) });
        const steps = [_]struct { words: []const u8, view: []const u8, ev: api.View }{
            .{ .words = "moveto 0.5", .view = "0.5 0.7", .ev = .{ .widget = sb, .action = .moveto, .fraction = 0.5 } },
            .{ .words = "scroll 1 units", .view = "0.6 0.8", .ev = .{ .widget = sb, .action = .scroll, .number = 1 } },
            // Tk moves a page of a listbox by its lines less 2, at least 1.
            .{ .words = "scroll -1 pages", .view = "0.5 0.7", .ev = .{ .widget = sb, .action = .scroll, .number = -1, .what = .pages } },
        };
        for (steps) |s| {
            var buf: [128]u8 = undefined;
            _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{{*}}[{s} cget -command] {s}", .{ sb.path, s.words }));
            const seen = state.seen.?;
            try t.expectEqual(s.ev.action, seen.action);
            try t.expectEqual(s.ev.fraction, seen.fraction);
            try t.expectEqual(s.ev.number, seen.number);
            try t.expectEqual(s.ev.what, seen.what);
            try t.expectEqualStrings(sb.path, seen.widget.path);
            try t.expectEqualStrings(s.view, try l.widget.textYview());
        }
        // Words that are not a view call no callback.
        state.seen = null;
        var buf: [128]u8 = undefined;
        _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{{*}}[{s} cget -command] scroll 1 lines", .{sb.path}));
        try t.expect(state.seen == null);
        try l.widget.textYviewMoveto(0);
    }
    // The other kinds: a canvas, a treeview, a text, and an entry.
    const tv = try ui.create("ttk::treeview", ui.root(), .{ .height = 2 });
    try tv.pack(.{});
    _ = try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "foreach i {{0 1 2 3 4 5 6 7 8 9}} {{ {s} insert {{}} end -text $i }}", .{tv.path}));
    try ui.update();
    try tv.treeviewYviewMoveto(0.5);
    try t.expectEqualStrings("0.5 0.7", try tv.treeviewYview());
    try tv.treeviewYviewScroll(1, .units);
    try t.expectEqualStrings("0.6 0.8", try tv.treeviewYview());
    const c = try ui.create("canvas", ui.root(), .{ .width = 100, .height = 100, .scrollregion = "0 0 1000 1000" });
    try c.pack(.{});
    try c.canvasXviewMoveto(0.25);
    try t.expectEqualStrings("0.25 0.35", try c.canvasXview());
}

test "api: a checkbutton has three values: on, off, and mixed" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const all = try api.Checkbutton.create(&ui, ui.root(), .{ .text = "All folders", .tristatevalue = "some" });
    try t.expectEqual(api.Checkbutton.Tristate.off, try all.value());
    try all.setValue(.mixed);
    try t.expectEqual(api.Checkbutton.Tristate.mixed, try all.value());
    // The variable holds the tristate value, as a script sees it.
    var buf: [128]u8 = undefined;
    const vname = try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} cget -variable", .{all.widget.path})));
    const varname = try t.allocator.dupe(u8, vname);
    defer t.allocator.free(varname);
    try t.expectEqualStrings("some", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "set {s}", .{varname}))));
    try all.setValue(.on);
    try t.expectEqual(api.Checkbutton.Tristate.on, try all.value());
    try t.expectEqualStrings("1", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "set {s}", .{varname}))));
    // A script that sets the tristate value gives mixed too.
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "set {s} some", .{varname}));
    try t.expectEqual(api.Checkbutton.Tristate.mixed, try all.value());
    try all.setValue(.off);
    try t.expectEqual(api.Checkbutton.Tristate.off, try all.value());
    // A ttk::checkbutton shows mixed with the state alternate.
    const tc = try api.TtkCheckbutton.create(&ui, ui.root(), .{ .text = "x" });
    try tc.setValue(.mixed);
    try t.expectEqual(api.TtkCheckbutton.Tristate.mixed, try tc.value());
    try t.expectEqualStrings("alternate", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} state", .{tc.widget.path}))));
    try tc.setValue(.on);
    try t.expectEqual(api.TtkCheckbutton.Tristate.on, try tc.value());
    try t.expectEqualStrings("selected", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} state", .{tc.widget.path}))));
    try all.destroy();
    try t.expectError(error.Destroyed, all.value());
}

test "api: the option webview of the Ui grants the web view" {
    var off: api.Ui = undefined;
    try start(&off);
    defer off.deinit();
    try t.expectError(error.Refused, api.Webview.create(&off, off.root(), .{}));
    var on: api.Ui = undefined;
    try on.init(t.allocator, .{ .headless = true, .io = t.io, .webview = true });
    defer on.deinit();
    const w = try api.Webview.create(&on, on.root(), .{ .width = 120, .height = 80 });
    try t.expectEqual(120, try w.get(.width));
}

test "api: the calls of a photo image (IMAGENAME SUB)" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const p = try ui.imageCreatePhoto(.{ .name = "dot", .width = 2, .height = 2 });
    try ui.imagePut(.{ .name = p, .data = "red" });
    try t.expectEqualStrings("255 0 0", try ui.imageGetPixel(p, 0, 0));
    try t.expectEqualStrings("2", try ui.imageGetOption(p, "-width"));
    try ui.imageSet(.{ .name = p, .width = 3 });
    try t.expectEqual(3, try ui.imageWidth(p));
    try t.expectEqualStrings("{#ff0000 #000000 #000000} {#000000 #000000 #000000}", try ui.imageData(.{ .name = p }));
    const q = try ui.imageCreatePhoto(.{ .name = "copy" });
    try ui.imageCopy(.{ .name = q, .source = p });
    try t.expectEqualStrings("255 0 0", try ui.imageGetPixel(q, 0, 0));
    try ui.imageBlank(q);
    try t.expectEqualStrings("0 0 0", try ui.imageGetPixel(q, 0, 0));
    try t.expectError(error.Refused, ui.imageGetPixel(p, 9, 9));
}

test "api: the options of a pane of a panedwindow" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var buf: [160]u8 = undefined;
    const p = (try api.Panedwindow.create(&ui, ui.root(), .{})).widget;
    const a = (try api.Frame.create(&ui, p, .{})).widget;
    const b = (try api.Frame.create(&ui, p, .{})).widget;
    try p.panedwindowAdd(.{ .child = b, .stretch = .never, .minsize = 40 });
    try p.panedwindowAdd(.{ .child = a, .before = b, .sticky = "ns" });
    const order = try std.fmt.bufPrint(&buf, "{s} {s}", .{ a.path, b.path });
    try t.expectEqualStrings(order, try p.panedwindowPanes());
    const stretch = try std.fmt.bufPrint(&buf, "{s} panecget {s} -stretch", .{ p.path, b.path });
    try t.expectEqualStrings("never", try ui.it.str(try ui.it.eval(stretch)));
    const tp = (try api.TtkPanedwindow.create(&ui, ui.root(), .{})).widget;
    const c = (try api.TtkFrame.create(&ui, tp, .{})).widget;
    try tp.panedwindowAdd(.{ .child = c, .weight = 2 });
    const weight = try std.fmt.bufPrint(&buf, "{s} pane 0 -weight", .{tp.path});
    try t.expectEqualStrings("2", try ui.it.str(try ui.it.eval(weight)));
}

fn noEvent(_: ?*anyopaque, _: api.Event) void {}

test "api: the tags of a text widget: options, tagged text, and bindings" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var buf: [160]u8 = undefined;
    const x = (try api.Text.create(&ui, ui.root(), .{})).widget;
    try x.textSetTag(.{ .tagname = "title", .font = "TkDefaultFont 14 bold", .spacing3 = 6, .underline = true, .justify = .center });
    try x.textInsertTagged("end", "ztk 1.2", "title");
    try x.textInsertTagged("end", "\nplain", "");
    const cget = try std.fmt.bufPrint(&buf, "list [{s} tag cget title -spacing3] [{s} tag cget title -justify] [{s} tag names 1.0] [{s} tag names 2.0]", .{ x.path, x.path, x.path, x.path });
    try t.expectEqualStrings("6 center title {}", try ui.it.str(try ui.it.eval(cget)));
    try x.textTagBind("title", "<Enter>", .{ .f = noEvent, .ctx = null });
    const bound = try std.fmt.bufPrint(&buf, "{s} tag bind title", .{x.path});
    try t.expectEqualStrings("<Enter>", try ui.it.str(try ui.it.eval(bound)));
}
