//! The options of a kind from the option table of its class: each option
//! that a script can set becomes a field of the `Options` of the kind,
//! so the Zig API, and the bindings that tools/api-gen writes from it,
//! have each option of Tk.
//!
//! `Options(command, Hand)` is the struct `Hand` (the fields with their
//! own types and docs, such as `command: ?Callback(Press)`) and then a
//! field for each other option of the class, in the order of its table,
//! with the type of its kind of value:
//!
//! - text, a color, a font, an image, a cursor, a bitmap, a word, or a
//!   state: `?[]const u8`
//! - an int or a screen distance: `?i32`; a double: `?f64`; a boolean: `?bool`
//! - an anchor, a relief, or a justify: the enum of types.zig
//! - a variable: `?Var([]const u8)`
//! - a script: `?Callback(E)`, with the event `E` of its words
//!   (event.zig): `Press` for `command` and `postcommand`, `Scroll` for
//!   `xscrollcommand` and `yscrollcommand`, `Data` for `exitcommand`,
//!   `inputcommand`, and `tearoffcommand`, and `Validate` for
//!   `validatecommand` and `invalidcommand`
//!
//! A synonym (`-bg`), a hidden option, and a script with no event (such
//! as `-vcmd`, a synonym) have no field.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("types.zig");
const Var = @import("Var.zig").Var;
const Class = @import("../widget.zig").Class;
const Type = @import("../options.zig").Type;

/// The class of each command of a kind.
pub fn classOf(comptime command: []const u8) *const Class {
    const ttk = @import("../ttk/widgets.zig");
    const range = @import("../ttk/range.zig");
    const list = .{
        .{ "frame", &@import("../widgets/frame.zig").class },
        .{ "label", &@import("../widgets/label.zig").class },
        .{ "button", &@import("../widgets/button.zig").class },
        .{ "checkbutton", &@import("../widgets/check.zig").check_class },
        .{ "radiobutton", &@import("../widgets/check.zig").radio_class },
        .{ "entry", &@import("../widgets/entry.zig").class },
        .{ "spinbox", &@import("../widgets/spinbox.zig").class },
        .{ "scale", &@import("../widgets/scale.zig").class },
        .{ "scrollbar", &@import("../widgets/scrollbar.zig").class },
        .{ "listbox", &@import("../widgets/listbox.zig").class },
        .{ "canvas", &@import("../canvas/canvas.zig").class },
        .{ "labelframe", &@import("../widgets/labelframe.zig").class },
        .{ "message", &@import("../widgets/message.zig").class },
        .{ "panedwindow", &@import("../widgets/paned.zig").class },
        .{ "menubutton", &@import("../widgets/menubutton.zig").class },
        .{ "menu", &@import("../widgets/menu.zig").class },
        .{ "toplevel", &@import("../widgets/toplevel.zig").class },
        .{ "text", &@import("../widgets/text.zig").class },
        .{ "ttk::frame", &ttk.frame_class },
        .{ "ttk::label", &ttk.label_class },
        .{ "ttk::button", &ttk.button_class },
        .{ "ttk::checkbutton", &ttk.check_class },
        .{ "ttk::radiobutton", &ttk.radio_class },
        .{ "ttk::entry", &ttk.entry_class },
        .{ "ttk::combobox", &@import("../ttk/combobox.zig").class },
        .{ "ttk::spinbox", &range.spinbox_class },
        .{ "ttk::scale", &range.scale_class },
        .{ "ttk::scrollbar", &range.scrollbar_class },
        .{ "ttk::progressbar", &range.progress_class },
        .{ "ttk::separator", &ttk.separator_class },
        .{ "ttk::sizegrip", &ttk.sizegrip_class },
        .{ "ttk::labelframe", &ttk.labelframe_class },
        .{ "ttk::notebook", &@import("../ttk/notebook.zig").class },
        .{ "ttk::panedwindow", &@import("../widgets/paned.zig").ttk_class },
        .{ "ttk::menubutton", &@import("../widgets/menubutton.zig").ttk_class },
        .{ "ttk::treeview", &@import("../ttk/treeview.zig").class },
        .{ "ttk::toggleswitch", &@import("../ttk/toggleswitch.zig").class },
        .{ "ztk::terminal", &@import("../term/widget.zig").class },
        .{ "ztk::badge", &@import("../widgets/badge.zig").class },
        .{ "ztk::chart", &@import("../widgets/chart/chart.zig").class },
        .{ "ztk::webview", &@import("../webview/widget.zig").class },
    };
    inline for (list) |e| {
        if (comptime std.mem.eql(u8, e[0], command)) return e[1];
    }
    @compileError("spec: no class for " ++ command);
}

/// The type of the field of an option, or null for no field.
fn FieldType(comptime command: []const u8, comptime ty: Type, comptime name: []const u8) ?type {
    return switch (ty) {
        .string, .color, .font, .image, .cursor, .bitmap, .word, .state, .locale => ?[]const u8,
        .int, .pixels => ?i32,
        .double => ?f64,
        .boolean => ?bool,
        .anchor => ?t.Anchor,
        .relief => ?t.Relief,
        .justify => ?t.Justify,
        .variable => ?Var([]const u8),
        .script => ?t.Callback(eventOf(command, name) orelse return null),
        .synonym => null,
    };
}

/// The name of the field of an option: its name, with `_` after a word
/// that C, C++, Go, or Rust keeps (`class`, `default`, `type`, `use`). The Tk
/// name drops the `_` again (`tkName`).
pub fn fieldName(comptime name: []const u8) [:0]const u8 {
    for ([_][]const u8{ "class", "default", "type", "use" }) |k| {
        if (std.mem.eql(u8, k, name)) return name ++ "_";
    }
    return std.fmt.comptimePrint("{s}", .{name});
}

/// The Tk name of the option of a field, with no dash: `type_` → `type`.
pub fn tkName(comptime field: []const u8) []const u8 {
    return std.mem.trimEnd(u8, field, "_");
}

/// The event of the callback of a script option, by its name.
fn eventOf(comptime command: []const u8, comptime name: []const u8) ?type {
    const eq = std.mem.eql;
    // A scrollbar appends `moveto F` or `scroll N units|pages`.
    if (eq(u8, name, "command") and (eq(u8, command, "scrollbar") or eq(u8, command, "ttk::scrollbar"))) return t.View;
    if (eq(u8, name, "command") or eq(u8, name, "postcommand")) return t.Press;
    if (eq(u8, name, "xscrollcommand") or eq(u8, name, "yscrollcommand")) return t.Scroll;
    if (eq(u8, name, "exitcommand") or eq(u8, name, "inputcommand") or eq(u8, name, "tearoffcommand") or eq(u8, name, "navigate") or eq(u8, name, "request")) return t.Data;
    if (eq(u8, name, "validatecommand") or eq(u8, name, "invalidcommand")) return t.Validate;
    return null;
}

/// The fields of `Hand`, then a field for each other option of the class
/// of `command`.
pub fn Options(comptime command: []const u8, comptime Hand: type) type {
    @setEvalBranchQuota(200_000);
    const specs = classOf(command).specs;
    const hand = @typeInfo(Hand).@"struct";
    comptime var names: []const [:0]const u8 = hand.field_names;
    comptime var types: []const type = hand.field_types;
    comptime var attrs: []const std.builtin.Type.Struct.FieldAttributes = hand.field_attrs;
    inline for (specs) |sp| {
        if (sp.hidden) continue;
        const name = sp.name[1..];
        const T = FieldType(command, sp.type, name) orelse continue;
        const field = fieldName(name);
        if (@hasField(Hand, field)) continue;
        const none: T = null;
        names = names ++ .{field};
        types = types ++ .{T};
        attrs = attrs ++ .{std.builtin.Type.Struct.FieldAttributes{ .default_value_ptr = &none }};
    }
    return @Struct(.auto, null, names, types, attrs);
}
