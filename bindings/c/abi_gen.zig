//! The functions of the native C ABI of ztk (bindings/c/ztk.h), for
//! libztk. Written by tools/api-gen.zig from src/api/: do not edit.
//! Each one calls one native call of the Zig API (src/abi.zig).
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztk = @import("ztk");
const Ui = ztk.abi.Ui;

fn P(comptime f: anytype, comptime i: usize) type {
    return @typeInfo(@TypeOf(f)).@"fn".param_types[i].?;
}

fn E(comptime S: type, comptime field: []const u8) type {
    return @typeInfo(@FieldType(S, field)).optional.child;
}

fn toEnum(comptime T: type, v: c_int) error{BadArgument}!T {
    return std.enums.fromInt(T, v) orelse error.BadArgument;
}

export fn ztk_widget_of(ui: *Ui, path: [*:0]const u8, out: *u64) c_int {
    out.* = ui.handle(std.mem.span(path)) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_widget_path(ui: *Ui, h: u64, out: *[*:0]const u8) c_int {
    const w = ui.widget(h) catch |e| return ui.fail(e);
    out.* = ui.paths.get(h).?.ptr[0..w.path.len :0];
    return 0;
}

export fn ztk_last_error(ui: *Ui) [*:0]const u8 {
    return @ptrCast(&ui.err);
}

const notebook_native = ztk.api.Notebook.Native;

pub const ztk_notebook_tab_options = extern struct {
    text: ?[*:0]const u8 = null,
    set_state: bool = false,
    state: c_int = 0,
    set_sticky: bool = false,
    sticky: i64 = 0,
    image: ?[*:0]const u8 = null,
    compound: ?[*:0]const u8 = null,
    set_underline: bool = false,
    underline: i64 = 0,
};

fn notebook_tab_options(o: *const ztk_notebook_tab_options) error{BadArgument}!notebook_native.TabOptions {
    var r: notebook_native.TabOptions = .{};
    if (o.text) |v| r.text = std.mem.span(v);
    if (o.set_state) r.state = try toEnum(E(notebook_native.TabOptions, "state"), o.state);
    if (o.set_sticky) r.sticky = std.math.cast(E(notebook_native.TabOptions, "sticky"), o.sticky) orelse return error.BadArgument;
    if (o.image) |v| r.image = std.mem.span(v);
    if (o.compound) |v| r.compound = std.mem.span(v);
    if (o.set_underline) r.underline = std.math.cast(E(notebook_native.TabOptions, "underline"), o.underline) orelse return error.BadArgument;
    return r;
}

export fn ztk_notebook_add(ui: *Ui, notebook: u64, page: u64, opts: *const ztk_notebook_tab_options) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = ui.widget(page) catch |e| return ui.fail(e);
    const a2 = notebook_tab_options(opts) catch |e| return ui.fail(e);
    notebook_native.add(a0, a1, a2) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_notebook_insert(ui: *Ui, notebook: u64, at: usize, page: u64, opts: *const ztk_notebook_tab_options) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = at;
    const a2 = ui.widget(page) catch |e| return ui.fail(e);
    const a3 = notebook_tab_options(opts) catch |e| return ui.fail(e);
    notebook_native.insert(a0, a1, a2, a3) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_notebook_forget(ui: *Ui, notebook: u64, page: u64) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = ui.widget(page) catch |e| return ui.fail(e);
    notebook_native.forget(a0, a1) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_notebook_hide(ui: *Ui, notebook: u64, page: u64) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = ui.widget(page) catch |e| return ui.fail(e);
    notebook_native.hide(a0, a1) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_notebook_select(ui: *Ui, notebook: u64, page: u64) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = ui.widget(page) catch |e| return ui.fail(e);
    notebook_native.select(a0, a1) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_notebook_selected(ui: *Ui, notebook: u64, out: *u64) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const r = notebook_native.selected(a0) catch |e| return ui.fail(e);
    out.* = if (r) |x| ui.handleOf(x) catch |e| return ui.fail(e) else 0;
    return 0;
}

export fn ztk_notebook_count(ui: *Ui, notebook: u64, out: *usize) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const r = notebook_native.count(a0) catch |e| return ui.fail(e);
    out.* = r;
    return 0;
}

export fn ztk_notebook_index(ui: *Ui, notebook: u64, page: u64, out: *usize) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = ui.widget(page) catch |e| return ui.fail(e);
    const r = notebook_native.index(a0, a1) catch |e| return ui.fail(e);
    out.* = r;
    return 0;
}

export fn ztk_notebook_page_at(ui: *Ui, notebook: u64, at: usize, out: *u64) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = at;
    const r = notebook_native.pageAt(a0, a1) catch |e| return ui.fail(e);
    out.* = if (r) |x| ui.handleOf(x) catch |e| return ui.fail(e) else 0;
    return 0;
}

export fn ztk_notebook_set_tab(ui: *Ui, notebook: u64, page: u64, opts: *const ztk_notebook_tab_options) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = ui.widget(page) catch |e| return ui.fail(e);
    const a2 = notebook_tab_options(opts) catch |e| return ui.fail(e);
    notebook_native.setTab(a0, a1, a2) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_notebook_tab_text(ui: *Ui, notebook: u64, page: u64, out: *[*]const u8, out_len: *usize) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = ui.widget(page) catch |e| return ui.fail(e);
    const r = notebook_native.tabText(a0, a1) catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_notebook_tab_state(ui: *Ui, notebook: u64, page: u64, out: *c_int) c_int {
    const a0 = ui.widget(notebook) catch |e| return ui.fail(e);
    const a1 = ui.widget(page) catch |e| return ui.fail(e);
    const r = notebook_native.tabState(a0, a1) catch |e| return ui.fail(e);
    out.* = @backingInt(r);
    return 0;
}

const Value = ztk.abi.Value;

fn tag(comptime T: type, v: c_int) error{BadArgument}![]const u8 {
    return @tagName(try toEnum(T, v));
}

fn F(comptime S: type, comptime field: []const u8) type {
    const T = @FieldType(S, field);
    return if (@typeInfo(T) == .optional) @typeInfo(T).optional.child else T;
}

fn varWord(ui: *Ui, v: u64) ztk.abi.Error!Value {
    return .{ .str = try ui.app.it.alloc().dupe(u8, try ui.varName(v)) };
}

fn parseInt(text: []const u8) error{Refused}!i64 {
    return std.fmt.parseInt(i64, text, 10) catch error.Refused;
}

export fn ztk_var_new(ui: *Ui, initial: ?[*:0]const u8, out: *u64) c_int {
    out.* = ui.varNew(if (initial) |s| std.mem.span(s) else "") catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_var_set(ui: *Ui, v: u64, text: [*:0]const u8) c_int {
    ui.varSet(v, std.mem.span(text)) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_var_get(ui: *Ui, v: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.varGet(v) catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_widget_destroy(ui: *Ui, w: u64) c_int {
    ui.destroy(w) catch |e| return ui.fail(e);
    return 0;
}

const frame_api = ztk.api.Frame.Options;

pub const ztk_frame_options = extern struct {
    set_width: bool = false,
    width: i64 = 0,
    set_height: bool = false,
    height: i64 = 0,
    set_relief: bool = false,
    relief: c_int = 0,
    set_borderwidth: bool = false,
    borderwidth: i64 = 0,
    background: ?[*:0]const u8 = null,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn frame_pairs(ui: *Ui, o: *const ztk_frame_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.set_width) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-width" };
        buf[n + 1] = .{ .int = o.width };
        n += 2;
    }
    if (o.set_height) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-height" };
        buf[n + 1] = .{ .int = o.height };
        n += 2;
    }
    if (o.set_relief) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-relief" };
        buf[n + 1] = .{ .str = try tag(F(frame_api, "relief"), o.relief) };
        n += 2;
    }
    if (o.set_borderwidth) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-borderwidth" };
        buf[n + 1] = .{ .int = o.borderwidth };
        n += 2;
    }
    if (o.background != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-background" };
        buf[n + 1] = .{ .str = std.mem.span(o.background.?) };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_frame_create(ui: *Ui, parent: u64, o: ?*const ztk_frame_options, out: *u64) c_int {
    const opts: ztk_frame_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = frame_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("frame", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_frame_set(ui: *Ui, w: u64, o: *const ztk_frame_options) c_int {
    var buf: [64]Value = undefined;
    const ps = frame_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_frame_get_width(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-width") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_frame_get_height(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-height") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_frame_get_relief(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-relief") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(frame_api, "relief"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_frame_get_borderwidth(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-borderwidth") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_frame_get_background(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-background") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

const label_api = ztk.api.Label.Options;

pub const ztk_label_options = extern struct {
    text: ?[*:0]const u8 = null,
    set_anchor: bool = false,
    anchor: c_int = 0,
    set_wraplength: bool = false,
    wraplength: i64 = 0,
    foreground: ?[*:0]const u8 = null,
    background: ?[*:0]const u8 = null,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn label_pairs(ui: *Ui, o: *const ztk_label_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.text != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-text" };
        buf[n + 1] = .{ .str = std.mem.span(o.text.?) };
        n += 2;
    }
    if (o.set_anchor) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-anchor" };
        buf[n + 1] = .{ .str = try tag(F(label_api, "anchor"), o.anchor) };
        n += 2;
    }
    if (o.set_wraplength) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-wraplength" };
        buf[n + 1] = .{ .int = o.wraplength };
        n += 2;
    }
    if (o.foreground != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-foreground" };
        buf[n + 1] = .{ .str = std.mem.span(o.foreground.?) };
        n += 2;
    }
    if (o.background != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-background" };
        buf[n + 1] = .{ .str = std.mem.span(o.background.?) };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_label_create(ui: *Ui, parent: u64, o: ?*const ztk_label_options, out: *u64) c_int {
    const opts: ztk_label_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = label_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("label", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_label_set(ui: *Ui, w: u64, o: *const ztk_label_options) c_int {
    var buf: [64]Value = undefined;
    const ps = label_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_label_get_text(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-text") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_label_get_anchor(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-anchor") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(label_api, "anchor"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_label_get_wraplength(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-wraplength") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_label_get_foreground(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-foreground") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_label_get_background(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-background") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

const button_api = ztk.api.Button.Options;

pub const ztk_button_options = extern struct {
    text: ?[*:0]const u8 = null,
    command: Ui.Callback = null,
    command_data: ?*anyopaque = null,
    set_state: bool = false,
    state: c_int = 0,
    set_width: bool = false,
    width: i64 = 0,
    set_anchor: bool = false,
    anchor: c_int = 0,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn button_pairs(ui: *Ui, o: *const ztk_button_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.text != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-text" };
        buf[n + 1] = .{ .str = std.mem.span(o.text.?) };
        n += 2;
    }
    if (o.command != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-command" };
        buf[n + 1] = try ui.callback(o.command, o.command_data, h);
        n += 2;
    }
    if (o.set_state) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-state" };
        buf[n + 1] = .{ .str = try tag(F(button_api, "state"), o.state) };
        n += 2;
    }
    if (o.set_width) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-width" };
        buf[n + 1] = .{ .int = o.width };
        n += 2;
    }
    if (o.set_anchor) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-anchor" };
        buf[n + 1] = .{ .str = try tag(F(button_api, "anchor"), o.anchor) };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_button_create(ui: *Ui, parent: u64, o: ?*const ztk_button_options, out: *u64) c_int {
    const opts: ztk_button_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = button_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("button", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_button_set(ui: *Ui, w: u64, o: *const ztk_button_options) c_int {
    var buf: [64]Value = undefined;
    const ps = button_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_button_get_text(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-text") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_button_get_state(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-state") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(button_api, "state"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_button_get_width(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-width") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_button_get_anchor(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-anchor") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(button_api, "anchor"), r) orelse return ui.fail(error.Refused));
    return 0;
}

const entry_api = ztk.api.Entry.Options;

pub const ztk_entry_options = extern struct {
    set_width: bool = false,
    width: i64 = 0,
    show: ?[*:0]const u8 = null,
    set_state: bool = false,
    state: c_int = 0,
    set_justify: bool = false,
    justify: c_int = 0,
    textvariable: u64 = 0,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn entry_pairs(ui: *Ui, o: *const ztk_entry_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.set_width) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-width" };
        buf[n + 1] = .{ .int = o.width };
        n += 2;
    }
    if (o.show != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-show" };
        buf[n + 1] = .{ .str = std.mem.span(o.show.?) };
        n += 2;
    }
    if (o.set_state) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-state" };
        buf[n + 1] = .{ .str = try tag(F(entry_api, "state"), o.state) };
        n += 2;
    }
    if (o.set_justify) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-justify" };
        buf[n + 1] = .{ .str = try tag(F(entry_api, "justify"), o.justify) };
        n += 2;
    }
    if (o.textvariable != 0) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-textvariable" };
        buf[n + 1] = try varWord(ui, o.textvariable);
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_entry_create(ui: *Ui, parent: u64, o: ?*const ztk_entry_options, out: *u64) c_int {
    const opts: ztk_entry_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = entry_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("entry", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_entry_set(ui: *Ui, w: u64, o: *const ztk_entry_options) c_int {
    var buf: [64]Value = undefined;
    const ps = entry_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_entry_get_width(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-width") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_entry_get_show(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-show") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_entry_get_state(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-state") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(entry_api, "state"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_entry_get_justify(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-justify") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(entry_api, "justify"), r) orelse return ui.fail(error.Refused));
    return 0;
}

const checkbutton_api = ztk.api.Checkbutton.Options;

pub const ztk_checkbutton_options = extern struct {
    text: ?[*:0]const u8 = null,
    command: Ui.Callback = null,
    command_data: ?*anyopaque = null,
    set_state: bool = false,
    state: c_int = 0,
    variable: u64 = 0,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn checkbutton_pairs(ui: *Ui, o: *const ztk_checkbutton_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.text != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-text" };
        buf[n + 1] = .{ .str = std.mem.span(o.text.?) };
        n += 2;
    }
    if (o.command != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-command" };
        buf[n + 1] = try ui.callback(o.command, o.command_data, h);
        n += 2;
    }
    if (o.set_state) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-state" };
        buf[n + 1] = .{ .str = try tag(F(checkbutton_api, "state"), o.state) };
        n += 2;
    }
    if (o.variable != 0) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-variable" };
        buf[n + 1] = try varWord(ui, o.variable);
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_checkbutton_create(ui: *Ui, parent: u64, o: ?*const ztk_checkbutton_options, out: *u64) c_int {
    const opts: ztk_checkbutton_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = checkbutton_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("checkbutton", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_checkbutton_set(ui: *Ui, w: u64, o: *const ztk_checkbutton_options) c_int {
    var buf: [64]Value = undefined;
    const ps = checkbutton_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_checkbutton_get_text(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-text") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_checkbutton_get_state(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-state") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(checkbutton_api, "state"), r) orelse return ui.fail(error.Refused));
    return 0;
}

const radiobutton_api = ztk.api.Radiobutton.Options;

pub const ztk_radiobutton_options = extern struct {
    text: ?[*:0]const u8 = null,
    value: ?[*:0]const u8 = null,
    variable: u64 = 0,
    command: Ui.Callback = null,
    command_data: ?*anyopaque = null,
    set_state: bool = false,
    state: c_int = 0,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn radiobutton_pairs(ui: *Ui, o: *const ztk_radiobutton_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.text != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-text" };
        buf[n + 1] = .{ .str = std.mem.span(o.text.?) };
        n += 2;
    }
    if (o.value != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-value" };
        buf[n + 1] = .{ .str = std.mem.span(o.value.?) };
        n += 2;
    }
    if (o.variable != 0) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-variable" };
        buf[n + 1] = try varWord(ui, o.variable);
        n += 2;
    }
    if (o.command != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-command" };
        buf[n + 1] = try ui.callback(o.command, o.command_data, h);
        n += 2;
    }
    if (o.set_state) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-state" };
        buf[n + 1] = .{ .str = try tag(F(radiobutton_api, "state"), o.state) };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_radiobutton_create(ui: *Ui, parent: u64, o: ?*const ztk_radiobutton_options, out: *u64) c_int {
    const opts: ztk_radiobutton_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = radiobutton_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("radiobutton", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_radiobutton_set(ui: *Ui, w: u64, o: *const ztk_radiobutton_options) c_int {
    var buf: [64]Value = undefined;
    const ps = radiobutton_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_radiobutton_get_text(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-text") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_radiobutton_get_value(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-value") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_radiobutton_get_state(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-state") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(radiobutton_api, "state"), r) orelse return ui.fail(error.Refused));
    return 0;
}

const scale_api = ztk.api.Scale.Options;

pub const ztk_scale_options = extern struct {
    set_from: bool = false,
    from: f64 = 0,
    set_to: bool = false,
    to: f64 = 0,
    set_resolution: bool = false,
    resolution: f64 = 0,
    set_orient: bool = false,
    orient: c_int = 0,
    set_length: bool = false,
    length: i64 = 0,
    set_showvalue: bool = false,
    showvalue: bool = false,
    label: ?[*:0]const u8 = null,
    variable: u64 = 0,
    command: Ui.Callback = null,
    command_data: ?*anyopaque = null,
    set_state: bool = false,
    state: c_int = 0,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn scale_pairs(ui: *Ui, o: *const ztk_scale_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.set_from) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-from" };
        buf[n + 1] = .{ .double = o.from };
        n += 2;
    }
    if (o.set_to) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-to" };
        buf[n + 1] = .{ .double = o.to };
        n += 2;
    }
    if (o.set_resolution) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-resolution" };
        buf[n + 1] = .{ .double = o.resolution };
        n += 2;
    }
    if (o.set_orient) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-orient" };
        buf[n + 1] = .{ .str = try tag(F(scale_api, "orient"), o.orient) };
        n += 2;
    }
    if (o.set_length) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-length" };
        buf[n + 1] = .{ .int = o.length };
        n += 2;
    }
    if (o.set_showvalue) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-showvalue" };
        buf[n + 1] = .{ .int = @intFromBool(o.showvalue) };
        n += 2;
    }
    if (o.label != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-label" };
        buf[n + 1] = .{ .str = std.mem.span(o.label.?) };
        n += 2;
    }
    if (o.variable != 0) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-variable" };
        buf[n + 1] = try varWord(ui, o.variable);
        n += 2;
    }
    if (o.command != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-command" };
        buf[n + 1] = try ui.callback(o.command, o.command_data, h);
        n += 2;
    }
    if (o.set_state) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-state" };
        buf[n + 1] = .{ .str = try tag(F(scale_api, "state"), o.state) };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_scale_create(ui: *Ui, parent: u64, o: ?*const ztk_scale_options, out: *u64) c_int {
    const opts: ztk_scale_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = scale_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("scale", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_scale_set(ui: *Ui, w: u64, o: *const ztk_scale_options) c_int {
    var buf: [64]Value = undefined;
    const ps = scale_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_scale_get_from(ui: *Ui, w: u64, out: *f64) c_int {
    const r = ui.cget(w, "-from") catch |e| return ui.fail(e);
    out.* = std.fmt.parseFloat(f64, r) catch return ui.fail(error.Refused);
    return 0;
}

export fn ztk_scale_get_to(ui: *Ui, w: u64, out: *f64) c_int {
    const r = ui.cget(w, "-to") catch |e| return ui.fail(e);
    out.* = std.fmt.parseFloat(f64, r) catch return ui.fail(error.Refused);
    return 0;
}

export fn ztk_scale_get_resolution(ui: *Ui, w: u64, out: *f64) c_int {
    const r = ui.cget(w, "-resolution") catch |e| return ui.fail(e);
    out.* = std.fmt.parseFloat(f64, r) catch return ui.fail(error.Refused);
    return 0;
}

export fn ztk_scale_get_orient(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-orient") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(scale_api, "orient"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_scale_get_length(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-length") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_scale_get_showvalue(ui: *Ui, w: u64, out: *bool) c_int {
    const r = ui.cget(w, "-showvalue") catch |e| return ui.fail(e);
    out.* = ztk.abi.parseBool(r) orelse return ui.fail(error.Refused);
    return 0;
}

export fn ztk_scale_get_label(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) c_int {
    const r = ui.cget(w, "-label") catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

export fn ztk_scale_get_state(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-state") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(scale_api, "state"), r) orelse return ui.fail(error.Refused));
    return 0;
}

const spinbox_api = ztk.api.Spinbox.Options;

pub const ztk_spinbox_options = extern struct {
    set_from: bool = false,
    from: f64 = 0,
    set_to: bool = false,
    to: f64 = 0,
    set_increment: bool = false,
    increment: f64 = 0,
    set_wrap: bool = false,
    wrap: bool = false,
    set_width: bool = false,
    width: i64 = 0,
    set_state: bool = false,
    state: c_int = 0,
    set_justify: bool = false,
    justify: c_int = 0,
    textvariable: u64 = 0,
    command: Ui.Callback = null,
    command_data: ?*anyopaque = null,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn spinbox_pairs(ui: *Ui, o: *const ztk_spinbox_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.set_from) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-from" };
        buf[n + 1] = .{ .double = o.from };
        n += 2;
    }
    if (o.set_to) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-to" };
        buf[n + 1] = .{ .double = o.to };
        n += 2;
    }
    if (o.set_increment) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-increment" };
        buf[n + 1] = .{ .double = o.increment };
        n += 2;
    }
    if (o.set_wrap) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-wrap" };
        buf[n + 1] = .{ .int = @intFromBool(o.wrap) };
        n += 2;
    }
    if (o.set_width) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-width" };
        buf[n + 1] = .{ .int = o.width };
        n += 2;
    }
    if (o.set_state) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-state" };
        buf[n + 1] = .{ .str = try tag(F(spinbox_api, "state"), o.state) };
        n += 2;
    }
    if (o.set_justify) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-justify" };
        buf[n + 1] = .{ .str = try tag(F(spinbox_api, "justify"), o.justify) };
        n += 2;
    }
    if (o.textvariable != 0) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-textvariable" };
        buf[n + 1] = try varWord(ui, o.textvariable);
        n += 2;
    }
    if (o.command != null) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-command" };
        buf[n + 1] = try ui.callback(o.command, o.command_data, h);
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_spinbox_create(ui: *Ui, parent: u64, o: ?*const ztk_spinbox_options, out: *u64) c_int {
    const opts: ztk_spinbox_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = spinbox_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("spinbox", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_spinbox_set(ui: *Ui, w: u64, o: *const ztk_spinbox_options) c_int {
    var buf: [64]Value = undefined;
    const ps = spinbox_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_spinbox_get_from(ui: *Ui, w: u64, out: *f64) c_int {
    const r = ui.cget(w, "-from") catch |e| return ui.fail(e);
    out.* = std.fmt.parseFloat(f64, r) catch return ui.fail(error.Refused);
    return 0;
}

export fn ztk_spinbox_get_to(ui: *Ui, w: u64, out: *f64) c_int {
    const r = ui.cget(w, "-to") catch |e| return ui.fail(e);
    out.* = std.fmt.parseFloat(f64, r) catch return ui.fail(error.Refused);
    return 0;
}

export fn ztk_spinbox_get_increment(ui: *Ui, w: u64, out: *f64) c_int {
    const r = ui.cget(w, "-increment") catch |e| return ui.fail(e);
    out.* = std.fmt.parseFloat(f64, r) catch return ui.fail(error.Refused);
    return 0;
}

export fn ztk_spinbox_get_wrap(ui: *Ui, w: u64, out: *bool) c_int {
    const r = ui.cget(w, "-wrap") catch |e| return ui.fail(e);
    out.* = ztk.abi.parseBool(r) orelse return ui.fail(error.Refused);
    return 0;
}

export fn ztk_spinbox_get_width(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-width") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_spinbox_get_state(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-state") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(spinbox_api, "state"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_spinbox_get_justify(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-justify") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(spinbox_api, "justify"), r) orelse return ui.fail(error.Refused));
    return 0;
}

const listbox_api = ztk.api.Listbox.Options;

pub const ztk_listbox_options = extern struct {
    set_height: bool = false,
    height: i64 = 0,
    set_width: bool = false,
    width: i64 = 0,
    set_selectmode: bool = false,
    selectmode: c_int = 0,
    set_state: bool = false,
    state: c_int = 0,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn listbox_pairs(ui: *Ui, o: *const ztk_listbox_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.set_height) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-height" };
        buf[n + 1] = .{ .int = o.height };
        n += 2;
    }
    if (o.set_width) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-width" };
        buf[n + 1] = .{ .int = o.width };
        n += 2;
    }
    if (o.set_selectmode) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-selectmode" };
        buf[n + 1] = .{ .str = try tag(F(listbox_api, "selectmode"), o.selectmode) };
        n += 2;
    }
    if (o.set_state) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-state" };
        buf[n + 1] = .{ .str = try tag(F(listbox_api, "state"), o.state) };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_listbox_create(ui: *Ui, parent: u64, o: ?*const ztk_listbox_options, out: *u64) c_int {
    const opts: ztk_listbox_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = listbox_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("listbox", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_listbox_set(ui: *Ui, w: u64, o: *const ztk_listbox_options) c_int {
    var buf: [64]Value = undefined;
    const ps = listbox_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_listbox_get_height(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-height") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_listbox_get_width(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-width") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_listbox_get_selectmode(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-selectmode") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(listbox_api, "selectmode"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_listbox_get_state(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-state") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(listbox_api, "state"), r) orelse return ui.fail(error.Refused));
    return 0;
}

const text_api = ztk.api.Text.Options;

pub const ztk_text_options = extern struct {
    set_width: bool = false,
    width: i64 = 0,
    set_height: bool = false,
    height: i64 = 0,
    set_wrap: bool = false,
    wrap: c_int = 0,
    set_state: bool = false,
    state: c_int = 0,
    set_undo: bool = false,
    undo: bool = false,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn text_pairs(ui: *Ui, o: *const ztk_text_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.set_width) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-width" };
        buf[n + 1] = .{ .int = o.width };
        n += 2;
    }
    if (o.set_height) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-height" };
        buf[n + 1] = .{ .int = o.height };
        n += 2;
    }
    if (o.set_wrap) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-wrap" };
        buf[n + 1] = .{ .str = try tag(F(text_api, "wrap"), o.wrap) };
        n += 2;
    }
    if (o.set_state) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-state" };
        buf[n + 1] = .{ .str = try tag(F(text_api, "state"), o.state) };
        n += 2;
    }
    if (o.set_undo) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-undo" };
        buf[n + 1] = .{ .int = @intFromBool(o.undo) };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_text_create(ui: *Ui, parent: u64, o: ?*const ztk_text_options, out: *u64) c_int {
    const opts: ztk_text_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = text_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("text", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_text_set(ui: *Ui, w: u64, o: *const ztk_text_options) c_int {
    var buf: [64]Value = undefined;
    const ps = text_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_text_get_width(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-width") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_text_get_height(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-height") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_text_get_wrap(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-wrap") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(text_api, "wrap"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_text_get_state(ui: *Ui, w: u64, out: *c_int) c_int {
    const r = ui.cget(w, "-state") catch |e| return ui.fail(e);
    out.* = @backingInt(std.meta.stringToEnum(F(text_api, "state"), r) orelse return ui.fail(error.Refused));
    return 0;
}

export fn ztk_text_get_undo(ui: *Ui, w: u64, out: *bool) c_int {
    const r = ui.cget(w, "-undo") catch |e| return ui.fail(e);
    out.* = ztk.abi.parseBool(r) orelse return ui.fail(error.Refused);
    return 0;
}

const notebook_api = ztk.api.Notebook.Options;

pub const ztk_notebook_options = extern struct {
    set_width: bool = false,
    width: i64 = 0,
    set_height: bool = false,
    height: i64 = 0,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn notebook_pairs(ui: *Ui, o: *const ztk_notebook_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.set_width) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-width" };
        buf[n + 1] = .{ .int = o.width };
        n += 2;
    }
    if (o.set_height) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-height" };
        buf[n + 1] = .{ .int = o.height };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_notebook_create(ui: *Ui, parent: u64, o: ?*const ztk_notebook_options, out: *u64) c_int {
    const opts: ztk_notebook_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = notebook_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("ttk::notebook", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_notebook_set(ui: *Ui, w: u64, o: *const ztk_notebook_options) c_int {
    var buf: [64]Value = undefined;
    const ps = notebook_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_notebook_get_width(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-width") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_notebook_get_height(ui: *Ui, w: u64, out: *i64) c_int {
    const r = ui.cget(w, "-height") catch |e| return ui.fail(e);
    out.* = parseInt(r) catch |e| return ui.fail(e);
    return 0;
}

const menu_api = ztk.api.Menu.Options;

pub const ztk_menu_options = extern struct {
    set_tearoff: bool = false,
    tearoff: bool = false,
    a11y_name: ?[*:0]const u8 = null,
    a11y_description: ?[*:0]const u8 = null,
};

fn menu_pairs(ui: *Ui, o: *const ztk_menu_options, h: u64, buf: []Value) ztk.abi.Error![]const Value {
    _ = .{ ui, h };
    var n: usize = 0;
    if (o.set_tearoff) {
        if (n + 2 > buf.len) return error.OutOfMemory;
        buf[n] = .{ .str = "-tearoff" };
        buf[n + 1] = .{ .int = @intFromBool(o.tearoff) };
        n += 2;
    }
    return buf[0..n];
}

export fn ztk_menu_create(ui: *Ui, parent: u64, o: ?*const ztk_menu_options, out: *u64) c_int {
    const opts: ztk_menu_options = if (o) |x| x.* else .{};
    var buf: [64]Value = undefined;
    const from = ui.holds.items.len;
    const ps = menu_pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
    const h = ui.create("menu", parent, ps) catch |e| return ui.fail(e);
    ui.fixHolds(from, h);
    ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
    out.* = h;
    return 0;
}

export fn ztk_menu_set(ui: *Ui, w: u64, o: *const ztk_menu_options) c_int {
    var buf: [64]Value = undefined;
    const ps = menu_pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
    ui.configure(w, ps) catch |e| return ui.fail(e);
    ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
    return 0;
}

export fn ztk_menu_get_tearoff(ui: *Ui, w: u64, out: *bool) c_int {
    const r = ui.cget(w, "-tearoff") catch |e| return ui.fail(e);
    out.* = ztk.abi.parseBool(r) orelse return ui.fail(error.Refused);
    return 0;
}
