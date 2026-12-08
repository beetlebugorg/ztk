//! The check of the names of the native API (docs/dev/api-style.md): the
//! calls of `src/api/calls.zig` and the native calls (`c_calls`) of each
//! kind. `main.zig` runs it before it writes a file, so `zig build
//! bindings` fails on a break.
//!
//! The rules that a program can check:
//!
//! 1. Case: a name is lower snake case, `[a-z][a-z0-9]*(_[a-z0-9]+)*`.
//! 2. Group: a method of a widget (a head that starts with `$w`, or a
//!    native call of a kind) starts with a kind or `widget`; a call of a
//!    command starts with the group of its command.
//! 3. Get and set: when `G_set_X` exists, `G_X` does not; when
//!    `G_select` exists, `G_selected` does not.
//! 4. Verbs: no `configure` or `cget`, no `destroy` but the command
//!    `destroy`, and no pair
//!    `G_on`, `G_off`.
//!
//! `known` lists the breaks of today, which the PR of the renames
//! removes. A name of `known` that the check no longer finds is a break
//! too, so the list shrinks with the renames. A call with `.alias =
//! true` (an old name kept for one release) is skipped.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const common = @import("common.zig");
const api = common.api;

/// The breaks of today (docs/dev/api-style.md, "The breaks of today").
pub const known = [_][]const u8{
    // 2. Group
    "pane_add",             "pane_insert",               "pane_forget",          "pane_options",
    "pane_list",            "pane_sashpos",              "pane_set_sashpos",     "field_set_text",
    "ttk_state",            "ttk_states",                "ttk_instate",          "identify",
    "classes",              "widget_tree",
    // 3. Get and set
                  "tk_appname",           "tk_scaling",
    "style_theme",          "style_scheme",              "style_cursors",        "taskbar_progress",
    "taskbar_badge",        "combobox_current",          "treeview_focus",       "treeview_item",
    "treeview_column",      "treeview_heading",          "notebook_tab",         "notebook_selected",
    "canvas_focus",
    // 4. Verbs
            "ttk_style_configure",       "text_image_cget",      "text_window_cget",
    "listbox_itemcget",     "listbox_itemconfigure",     "menu_entrycget",       "menu_entryconfigure",
    "panedwindow_panecget", "panedwindow_paneconfigure", "grid_columnconfigure", "grid_rowconfigure",
    "canvas_itemconfigure", "canvas_itemcget",           "font_configure",       "tray_configure",
    "tray_destroy",         "debug_sources_on",          "debug_sources_off",
};

/// One name of the API, with what the rules read of it.
const Name = struct {
    name: []const u8,
    /// A method of a widget: its group is a kind.
    method: bool,
    /// For a call of a command: the group of the command, such as `wm`.
    group: []const u8 = "",
};

/// A break: the name and the rule.
pub const Break = struct { name: []const u8, rule: []const u8 };

/// `camelCase` or `PascalCase` in snake case, at comptime.
fn snakeOf(comptime s: []const u8) []const u8 {
    comptime var out: []const u8 = "";
    inline for (s, 0..) |c, i| {
        if (std.ascii.isUpper(c)) {
            if (i > 0) out = out ++ "_";
            out = out ++ .{std.ascii.toLower(c)};
        } else out = out ++ .{c};
    }
    return out;
}

/// The group of one part of a command word: a class such as `Button`
/// in lower case, other words in snake case (`messageBox`).
fn partOf(comptime p: []const u8) []const u8 {
    if (comptime std.ascii.isUpper(p[0])) {
        comptime var out: []const u8 = "";
        inline for (p) |c| out = out ++ .{std.ascii.toLower(c)};
        return out;
    }
    return snakeOf(p);
}

/// The group of a command word: `ttk::style` is `ttk_style`, the first
/// namespace of another word goes (`ztk::ios::Button` is `ios_button`,
/// `tkdnd::drop_target` is `drop_target`), and `tk_` goes
/// (`tk_messageBox` is `message_box`).
fn groupOf(comptime word: []const u8) []const u8 {
    comptime {
        if (std.mem.startsWith(u8, word, "tk_")) return partOf(word[3..]);
        var it = std.mem.splitSequence(u8, word, "::");
        var out: []const u8 = "";
        var first = true;
        while (it.next()) |p| {
            if (first and it.rest().len > 0 and !std.mem.eql(u8, p, "ttk")) {
                first = false;
                continue;
            }
            first = false;
            out = out ++ (if (out.len > 0) "_" else "") ++ partOf(p);
        }
        return out;
    }
}

/// Each name of the API that the rules check.
fn names() []const Name {
    comptime {
        @setEvalBranchQuota(200_000);
        var out: []const Name = &.{};
        for (api.call_groups) |g| {
            for (g.calls) |c| {
                if (@hasDecl(c, "alias") and c.alias) continue;
                const method = std.mem.eql(u8, c.head[0], "$w");
                out = out ++ .{Name{ .name = c.name, .method = method, .group = if (method) "" else groupOf(c.head[0]) }};
            }
        }
        for (common.cKinds()) |k| {
            for (k.c_calls) |c| out = out ++ .{Name{ .name = common.kindName(k) ++ "_" ++ snakeOf(c[0]), .method = true }};
        }
        return out;
    }
}

/// The names of the kinds, the groups of the methods of the widgets.
fn kindNames() []const []const u8 {
    comptime {
        var out: []const []const u8 = &.{"widget"};
        for (api.kinds) |k| out = out ++ .{common.kindName(k)};
        return out;
    }
}

fn isSnake(n: []const u8) bool {
    if (n.len == 0 or !std.ascii.isLower(n[0]) or n[n.len - 1] == '_') return false;
    for (n, 0..) |c, i| {
        if (c == '_') {
            if (n[i - 1] == '_') return false;
        } else if (!std.ascii.isLower(c) and !std.ascii.isDigit(c)) return false;
    }
    return true;
}

fn startsGroup(n: []const u8, g: []const u8) bool {
    return std.mem.eql(u8, n, g) or (n.len > g.len and std.mem.startsWith(u8, n, g) and n[g.len] == '_');
}

fn has(list: []const Name, n: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x.name, n)) return true;
    return false;
}

/// The breaks of `list` by the rules, each name once.
pub fn breaks(arena: std.mem.Allocator, list: []const Name, kinds: []const []const u8) ![]Break {
    var out: std.ArrayList(Break) = .empty;
    for (list) |x| {
        const n = x.name;
        const rule: ?[]const u8 = blk: {
            if (!isSnake(n)) break :blk "1. a name is lower snake case";
            if (x.method) {
                for (kinds) |k| {
                    if (startsGroup(n, k)) break;
                } else break :blk "2. a method of a widget starts with a kind or widget";
            } else if (!startsGroup(n, x.group)) break :blk "2. a call starts with the group of its command";
            if (std.mem.indexOf(u8, n, "configure") != null or std.mem.indexOf(u8, n, "cget") != null) break :blk "4. set_X and get_X, no configure or cget";
            if (std.mem.indexOf(u8, n, "destroy") != null and !std.mem.eql(u8, x.group, "destroy")) break :blk "4. destroy is for widgets; delete frees an object";
            if (std.mem.endsWith(u8, n, "_on") and has(list, try std.mem.concat(arena, u8, &.{ n[0 .. n.len - 3], "_off" }))) break :blk "4. one setter with a boolean, no _on and _off";
            if (std.mem.endsWith(u8, n, "_off") and has(list, try std.mem.concat(arena, u8, &.{ n[0 .. n.len - 4], "_on" }))) break :blk "4. one setter with a boolean, no _on and _off";
            if (std.mem.endsWith(u8, n, "_selected") and has(list, try std.mem.concat(arena, u8, &.{ n[0 .. n.len - 2], "" }))) break :blk "3. the reader of a value with a setter is get_X";
            // G_X beside G_set_X: for each split of the name into G and X.
            var i: usize = 0;
            while (std.mem.indexOfScalarPos(u8, n, i, '_')) |u| : (i = u + 1) {
                const setter = try std.mem.concat(arena, u8, &.{ n[0..u], "_set", n[u..] });
                if (has(list, setter)) break :blk "3. the reader of a value with a setter is get_X";
            }
            break :blk null;
        };
        if (rule) |r| try out.append(arena, .{ .name = n, .rule = r });
    }
    return out.items;
}

/// Runs the rules over the API. Prints each break that `known` does not
/// list, and each name of `known` that is no break now, and gives their
/// count.
pub fn check(arena: std.mem.Allocator) !usize {
    const list = comptime names();
    const found = try breaks(arena, list, comptime kindNames());
    var bad: usize = 0;
    for (found) |b| {
        for (known) |k| {
            if (std.mem.eql(u8, k, b.name)) break;
        } else {
            std.debug.print("api-style: {s}: {s} (docs/dev/api-style.md)\n", .{ b.name, b.rule });
            bad += 1;
        }
    }
    for (known) |k| {
        for (found) |b| {
            if (std.mem.eql(u8, k, b.name)) break;
        } else {
            std.debug.print("api-style: {s} is no break now: remove it from known in tools/api-gen/style.zig\n", .{k});
            bad += 1;
        }
    }
    return bad;
}

test "the group of a command word" {
    try std.testing.expectEqualStrings("wm", comptime groupOf("wm"));
    try std.testing.expectEqualStrings("message_box", comptime groupOf("tk_messageBox"));
    try std.testing.expectEqualStrings("style", comptime groupOf("ztk::style"));
    try std.testing.expectEqualStrings("ttk_style", comptime groupOf("ttk::style"));
    try std.testing.expectEqualStrings("ios_tkscreen", comptime groupOf("ztk::ios::TkScreen"));
    try std.testing.expectEqualStrings("share_sheet", comptime groupOf("ztk::share::sheet"));
    try std.testing.expectEqualStrings("drop_target", comptime groupOf("tkdnd::drop_target"));
}

test "the rules find each kind of break" {
    var a = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer a.deinit();
    const list = [_]Name{
        .{ .name = "BadCase", .method = false, .group = "bad_case" },
        .{ .name = "pane_add", .method = true },
        .{ .name = "entry_get", .method = true },
        .{ .name = "wm_title", .method = false, .group = "wm" },
        .{ .name = "font_measure", .method = false, .group = "font" },
        .{ .name = "fonts_measure", .method = false, .group = "font" },
        .{ .name = "tk_scaling", .method = false, .group = "tk" },
        .{ .name = "tk_set_scaling", .method = false, .group = "tk" },
        .{ .name = "notebook_select", .method = true },
        .{ .name = "notebook_selected", .method = true },
        .{ .name = "grid_columnconfigure", .method = false, .group = "grid" },
        .{ .name = "tray_destroy", .method = false, .group = "tray" },
        .{ .name = "debug_sources_on", .method = false, .group = "debug" },
        .{ .name = "debug_sources_off", .method = false, .group = "debug" },
        .{ .name = "destroy_widget", .method = false, .group = "destroy" },
    };
    const found = try breaks(a.allocator(), &list, &.{ "widget", "entry", "notebook" });
    var got: std.ArrayList(u8) = .empty;
    for (found) |b| try got.print(a.allocator(), "{s} ", .{b.name});
    try std.testing.expectEqualStrings("BadCase pane_add fonts_measure tk_scaling notebook_selected grid_columnconfigure tray_destroy debug_sources_on debug_sources_off ", got.items);
}
