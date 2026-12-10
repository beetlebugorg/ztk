//! Webview: a page of the web view of the system (`ztk::webview`). The
//! app needs the grant `webview` of the embedder (`Options.webview`).
//!
//! The calls go to the native calls of the widget
//! (`src/webview/widget.zig`), the same calls as its Tcl subcommands.
//! `eval` drops the value of the script; the bridge of calls between the
//! page and Tcl (`bind`, `on`, and `eval` with a value) is in Tcl.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Widget = @import("../Widget.zig");
const Base = @import("../Handle.zig").Base;
const ui_widget = @import("../../widget.zig");
const native = @import("../../webview/widget.zig");

pub const Webview = struct {
    widget: Widget,

    pub const Options = spec.Options("ztk::webview", struct {
        a11y: t.A11y = .{},
    });

    const B = Base(@This(), "ztk::webview", Options);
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
    pub const native_src = "webview/widget.zig";
    /// The native calls of the C ABI, and the names of their arguments
    /// after the web view: `ztk_webview_load(ui, w, url)`.
    pub const c_calls = .{
        .{ "load", "page" },
        .{ "loadHtml", "page" },
        .{ "back", "" },
        .{ "forward", "" },
        .{ "reload", "" },
        .{ "stop", "" },
        .{ "url", "" },
        .{ "title", "" },
        .{ "emit", "event" },
        .{ "eval", "script" },
    };

    pub const Page = native.Page;
    pub const Event = native.Event;
    pub const Script = native.Script;

    /// The errors of the calls of a web view.
    pub const Error = t.Error;

    fn node(w: Widget) Error!*ui_widget.Widget {
        return w.ui.app.find(w.path) orelse error.Destroyed;
    }

    fn mapError(e: anyerror) Error {
        return switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            else => error.Destroyed,
        };
    }

    /// Loads the page of `page.url`.
    pub fn load(v: Webview, page: Page) Error!void {
        native.load(try node(v.widget), page) catch |e| return mapError(e);
    }

    /// Shows `page.html` as a page, with the base URL `page.base`.
    pub fn loadHtml(v: Webview, page: Page) Error!void {
        native.loadHtml(try node(v.widget), page) catch |e| return mapError(e);
    }

    /// Moves back in the history.
    pub fn back(v: Webview) Error!void {
        native.back(try node(v.widget)) catch |e| return mapError(e);
    }

    /// Moves forward in the history.
    pub fn forward(v: Webview) Error!void {
        native.forward(try node(v.widget)) catch |e| return mapError(e);
    }

    /// Loads the page again.
    pub fn reload(v: Webview) Error!void {
        native.reload(try node(v.widget)) catch |e| return mapError(e);
    }

    /// Stops the load of the page.
    pub fn stop(v: Webview) Error!void {
        native.stop(try node(v.widget)) catch |e| return mapError(e);
    }

    /// The URL of the page. Valid until the next event of the app.
    pub fn url(v: Webview) Error![]const u8 {
        return native.url(try node(v.widget)) catch |e| mapError(e);
    }

    /// The title of the page. Valid until the next event of the app.
    pub fn title(v: Webview) Error![]const u8 {
        return native.title(try node(v.widget)) catch |e| mapError(e);
    }

    /// Calls each listener of `ztk.on(event.name, fn)` of the page with `event.value`.
    pub fn emit(v: Webview, event: Event) Error!void {
        native.emit(try node(v.widget), event) catch |e| return mapError(e);
    }

    /// Runs a script in the page and drops its value.
    pub fn eval(v: Webview, script: Script) Error!void {
        native.eval(try node(v.widget), script) catch |e| return mapError(e);
    }
};
