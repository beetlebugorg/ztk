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
