//! The badge class (`ztk::badge`): a short label that states a fact, such
//! as "New" or "Restart to apply". It has no action and takes no focus.
//! `-tone` names its colors: neutral, accent, warning, or danger. The tone
//! is a style class of the widget, so a sheet selects `Badge.warning`.
//! The text comes from `-text` or `-textvariable`, as for a label; the
//! size is the text and the padding of the style, on one line.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const label = @import("label.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;

/// The tones of a badge, in the order of `-tone`.
pub const tones = [_][]const u8{ "neutral", "accent", "warning", "danger" };

pub const specs = [_]Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#d9d9d9", .from_style = true, .style_prop = .background },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkDefaultFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#000000", .from_style = true },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "0" },
    .{ .name = "-text", .db_name = "text", .db_class = "Text", .type = .string, .allow_empty = true },
    .{ .name = "-textvariable", .db_name = "textVariable", .db_class = "Variable", .type = .variable, .allow_empty = true },
    .{ .name = "-tone", .db_name = "tone", .db_class = "Tone", .type = .word, .default = "neutral", .words = &tones },
};

pub const class: widget.Class = .{
    .command = "ztk::badge",
    .tk_class = "Badge",
    .role = "label",
    .specs = &specs,
    .option_class = toneOf,
    .init = label.init,
    .deinit = label.deinit,
    .teardown = label.teardown,
    .configured = configured,
    .retrace = label.retrace,
    .trace_command = label.trace_command,
    .traced_var = label.tracedVar,
    .variable_text = label.variableText,
    .measure = measure,
    .paint = paintBadge,
};

/// The tone of the badge: its style class.
fn toneOf(w: *const Widget) []const u8 {
    const v = options.get(w, "-tone").value;
    return if (v == .word and v.word < tones.len) tones[v.word] else tones[0];
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    try label.configured(w, changed);
    if (w.life == .dead) return;
    for (changed) |i| {
        if (std.mem.eql(u8, w.class.specs[i].name, "-tone")) {
            w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
        }
    }
}

fn measure(w: *Widget) geom.Size {
    const app = w.app;
    app.ensureStyle(w);
    const st = &w.style;
    const size = paint.textSize(app, label.text(w), st.font);
    const ins = paint.insets(st);
    return .{ .w = num.add(size.w, ins.horizontal()), .h = num.add(size.h, ins.vertical()) };
}

fn paintBadge(w: *Widget, b: *scene.Builder) anyerror!void {
    const st = anim.shown(w.app, w);
    try paint.box(w, b, st);
    try paint.label(w, b, paint.contentRect(w, st), label.text(w), st, .center, .center);
}

pub fn register(app: *App) !void {
    try app.it.register("ztk::badge", widget.classCommand(&class));
    try app.classes.put(app.gpa, "ztk::badge", &class);
}
