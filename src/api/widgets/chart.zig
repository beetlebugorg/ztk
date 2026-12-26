//! Chart: bars and lines over a category axis and a value axis, with a
//! title and a legend (`ztk::chart`).
//!
//! The calls go to the native calls of the chart
//! (`src/widgets/chart/chart.zig`), the same calls as its Tcl subcommand
//! `series`: no Tcl words, and an error for each case.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Widget = @import("../Widget.zig");
const Base = @import("../Handle.zig").Base;
const ui_widget = @import("../../widget.zig");
const native = @import("../../widgets/chart/chart.zig");

pub const Chart = struct {
    widget: Widget,

    pub const Options = spec.Options("ztk::chart", struct {
        a11y: t.A11y = .{},
    });

    const B = Base(@This(), "ztk::chart", Options);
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
    pub const native_src = "widgets/chart/chart.zig";
    /// The native calls of the C ABI, and the names of their arguments
    /// after the chart: `ztk_chart_add_series(ui, w, series)`.
    pub const c_calls = .{
        .{ "addSeries", "series" },
        .{ "setSeries", "series" },
        .{ "deleteSeries", "series" },
        .{ "seriesCount", "", "get_series_count" },
        .{ "seriesName", "index", "get_series_name" },
    };
    pub const Series = native.SeriesSpec;
    pub const SeriesName = native.SeriesName;
    pub const Kind = native.Kind;

    /// The errors of the calls of a chart.
    pub const Error = t.Error || error{
        /// No series has the name.
        NoSeries,
        /// A series has the name.
        SeriesExists,
        /// A value is not a number, or a color is not a color.
        BadValue,
    };

    fn node(w: Widget) Error!*ui_widget.Widget {
        return w.ui.app.find(w.path) orelse error.Destroyed;
    }

    fn mapError(e: native.Error) Error {
        return switch (e) {
            error.NotAChart => unreachable,
            inline else => |x| x,
        };
    }

    /// Adds a series at the end of the chart.
    pub fn addSeries(c: Chart, series: Series) Error!void {
        native.addSeries(try node(c.widget), series) catch |e| return mapError(e);
    }

    /// Changes the fields of the series `series.name` that are not null.
    pub fn setSeries(c: Chart, series: Series) Error!void {
        native.setSeries(try node(c.widget), series) catch |e| return mapError(e);
    }

    /// Deletes the series `name`.
    pub fn deleteSeries(c: Chart, name: []const u8) Error!void {
        native.deleteSeries(try node(c.widget), .{ .name = name }) catch |e| return mapError(e);
    }

    /// The count of the series.
    pub fn seriesCount(c: Chart) Error!usize {
        return native.seriesCount(try node(c.widget)) catch |e| mapError(e);
    }

    /// The name of the series at `index`, from 0, in the memory of the
    /// `Ui` until its next call.
    pub fn seriesName(c: Chart, index: usize) Error![]const u8 {
        const n = native.seriesName(try node(c.widget), index) catch |e| return mapError(e);
        return try c.widget.ui.arena.allocator().dupe(u8, n);
    }
};
