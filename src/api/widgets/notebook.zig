//! Notebook: pages with a tab each; a click on a tab shows its page. A
//! page is a widget made with the notebook as its parent, such as a
//! `Frame`, and `add` gives it its tab. This is `ttk::notebook`: Tk has
//! no classic notebook.
//!
//! The calls go to the native calls of the notebook
//! (`src/ttk/notebook.zig`), the same calls as its Tcl subcommands: no
//! Tcl words, the values of Zig, and an error for each case.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Widget = @import("../Widget.zig");
const Base = @import("../Handle.zig").Base;
const ui_widget = @import("../../widget.zig");
const native = @import("../../ttk/notebook.zig");

pub const Notebook = struct {
    widget: Widget,

    pub const Options = spec.Options("ttk::notebook", struct {
        /// The width of the page area in pixels.
        width: ?i32 = null,
        /// The height of the page area in pixels.
        height: ?i32 = null,
        a11y: t.A11y = .{},
    });

    const B = Base(@This(), "ttk::notebook", Options);
    pub const class = B.class;
    pub const Field = B.Field;
    pub const Value = B.Value;
    pub const create = B.create;
    pub const set = B.set;
    pub const get = B.get;
    pub const pack = B.pack;
    pub const grid = B.grid;
    pub const accessible = B.accessible;
    pub const exists = B.exists;
    pub const destroy = B.destroy;

    /// The native calls, for the C ABI (tools/api-gen/).
    pub const Native = native;
    /// The file of `Native`, for the doc comments of the bindings.
    pub const native_src = "ttk/notebook.zig";
    /// The native calls of the C ABI, and the names of their arguments
    /// after the notebook: `ztk_notebook_select(ui, nb, page)`. A third
    /// element is the C name when it differs from the Zig name in snake
    /// case, and a fourth is the old C name, kept for one release
    /// (docs/dev/api-style.md).
    pub const c_calls = .{
        .{ "add", "page opts" },
        .{ "insert", "at page opts" },
        .{ "forget", "page" },
        .{ "hide", "page" },
        .{ "select", "page" },
        .{ "selected", "", "get_selected", "selected" },
        .{ "count", "" },
        .{ "index", "page" },
        .{ "pageAt", "at" },
        .{ "setTab", "page opts" },
        .{ "tabText", "page", "get_tab_text", "tab_text" },
        .{ "tabState", "page", "get_tab_state", "tab_state" },
    };

    /// The errors of the calls of a notebook.
    pub const Error = t.Error || error{
        /// The widget is not a page of the notebook.
        NotAPage,
        /// The tab of the page is disabled.
        PageDisabled,
        /// The page is the notebook, a toplevel, or not inside the
        /// parent of the notebook.
        CannotManage,
    };

    /// The state of a tab: a `hidden` tab has no place in the row.
    pub const TabState = native.TabState;

    /// The options of a tab. A null field keeps its value.
    pub const Tab = struct {
        text: ?[]const u8 = null,
        state: ?TabState = null,
        /// The index of the letter of the text to underline, from 0, and
        /// the key of the tab with ttk::notebook::enableTraversal. -1 is
        /// none.
        underline: ?i64 = null,

        fn native_(tab: Tab) native.TabOptions {
            return .{ .text = tab.text, .state = tab.state, .underline = tab.underline };
        }
    };

    fn node(w: Widget) Error!*ui_widget.Widget {
        return w.ui.app.find(w.path) orelse error.Destroyed;
    }

    fn mapError(e: native.Error) Error {
        return switch (e) {
            error.NotANotebook => unreachable,
            inline else => |x| x,
        };
    }

    /// Adds `page`, a widget or a handle inside the notebook, as the last
    /// page, with the tab `tab`. The first page is selected.
    pub fn add(n: Notebook, page: anytype, tab: Tab) Error!void {
        native.add(try node(n.widget), try node(Widget.of(page)), tab.native_()) catch |e| return mapError(e);
    }

    /// Puts `page` at the place `at`, from 0: a new page, or a page that
    /// moves there.
    pub fn insert(n: Notebook, at: usize, page: anytype, tab: Tab) Error!void {
        native.insert(try node(n.widget), at, try node(Widget.of(page)), tab.native_()) catch |e| return mapError(e);
    }

    /// Shows `page`, as a click on its tab does.
    pub fn select(n: Notebook, page: anytype) Error!void {
        native.select(try node(n.widget), try node(Widget.of(page))) catch |e| return mapError(e);
    }

    /// The place of the page that shows, from 0, or null with no page.
    pub fn selected(n: Notebook) Error!?usize {
        const nb = try node(n.widget);
        const page = (native.selected(nb) catch |e| return mapError(e)) orelse return null;
        return native.index(nb, page) catch |e| mapError(e);
    }

    /// The place of `page`, from 0.
    pub fn index(n: Notebook, page: anytype) Error!usize {
        return native.index(try node(n.widget), try node(Widget.of(page))) catch |e| mapError(e);
    }

    /// The count of pages, with the hidden ones.
    pub fn count(n: Notebook) Error!usize {
        return native.count(try node(n.widget)) catch |e| mapError(e);
    }

    /// Changes the tab of `page`: the fields of `tab` that are not null.
    pub fn setTab(n: Notebook, page: anytype, tab: Tab) Error!void {
        native.setTab(try node(n.widget), try node(Widget.of(page)), tab.native_()) catch |e| return mapError(e);
    }

    /// The text of the tab of `page`. Valid until the tab changes.
    pub fn tabText(n: Notebook, page: anytype) Error![]const u8 {
        return native.tabText(try node(n.widget), try node(Widget.of(page))) catch |e| mapError(e);
    }

    /// The state of the tab of `page`.
    pub fn tabState(n: Notebook, page: anytype) Error!TabState {
        return native.tabState(try node(n.widget), try node(Widget.of(page))) catch |e| mapError(e);
    }

    /// Hides the tab of `page`. `add` shows it again.
    pub fn hide(n: Notebook, page: anytype) Error!void {
        native.hide(try node(n.widget), try node(Widget.of(page))) catch |e| return mapError(e);
    }

    /// Takes `page` out of the notebook. The widget stays, hidden.
    pub fn forget(n: Notebook, page: anytype) Error!void {
        native.forget(try node(n.widget), try node(Widget.of(page))) catch |e| return mapError(e);
    }
};
