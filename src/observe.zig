//! `ztk --observe[=ADDRESS]`: the observe service of ztcl in a ztk app,
//! with a section `ztk` for the panel (`ztk top`).
//!
//! The program starts the service of ztcl (`ztcl.observe.start`) with the
//! same rules as `ztcl --observe`: a local socket of the user (the
//! default address in a folder of the user with mode 0700, or the address
//! of the flag), a token in a file of the user next to it, and no service
//! without the flag. The library and `App` never start it.
//!
//! At the end of a frame, `frameDone` writes the section at most `hz`
//! times a second: the count of frames, late frames (over 16.7 ms), and
//! slow frames (over 100 ms), the count of widgets, and the 50th and 99th
//! percentile of the time of the frame and of each stage over the last
//! `window` frames, in microseconds. The UI thread writes the text, and
//! the service copies it under its own lock (`Service.publish`). The
//! service reads no state of ztk and calls no code of ztk.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const stats = @import("stats.zig");

/// The name of the section in the snapshot.
pub const section = "ztk";
/// The frames of the percentiles.
pub const window = 256;
/// The sections each second at most.
pub const hz = 10;

var service: ?*ztcl.observe.Service = null;
var last_us: i64 = std.math.minInt(i64) / 2;

pub const supported = ztcl.observe.supported;

/// Starts the service at `address` (empty: the default address of the
/// process). `program` is the name in the snapshot.
pub fn start(it: *ztcl.Interp, app: *App, address_flag: []const u8, program: []const u8, env: *const fn ([]const u8) ?[]const u8, a: std.mem.Allocator) ![]const u8 {
    if (comptime !supported) return error.Unsupported;
    const address = if (address_flag.len > 0) address_flag else try ztcl.observe.defaultAddress(a, ztcl.localsock.pid(), env);
    var token: [32]u8 = undefined;
    ztcl.isoproto.entropy(&token);
    service = try ztcl.observe.start(std.heap.page_allocator, .{
        .address = address,
        .token_path = try ztcl.observe.tokenPath(a, address, env),
        .dir = if (address_flag.len == 0 and builtin.os.tag != .windows) std.fs.path.dirname(address) else null,
        .token = token,
        .program = program,
        .section = section,
    }, it);
    app.frame_hook = frameDone;
    return address;
}

/// Where push mode sends each snapshot line: a transport of the
/// embedder, such as the Wi-Fi of a board. It gives false when it takes
/// no line now; the next frame tries again.
pub const Sink = *const fn (line: []const u8) bool;
var sink: ?Sink = null;
var push_hz: u32 = 4;
var last_push_us: i64 = std.math.minInt(i64) / 2;
var push_gpa: std.mem.Allocator = undefined;

/// Starts the service in push mode (`ztcl.observe.startPush`), for a
/// target with no local socket, such as a board: at most `hz` times a
/// second, a frame samples the counters and gives the snapshot line to
/// SINK. A relay on another machine serves the panel from the lines.
pub fn startPush(it: *ztcl.Interp, app: *App, a: std.mem.Allocator, program: []const u8, hz_push: u32, to: Sink) !void {
    push_gpa = a;
    service = try ztcl.observe.startPush(a, .{ .program = program, .section = section, .hz = hz_push }, it);
    sink = to;
    push_hz = @max(1, hz_push);
    app.frame_hook = frameDone;
}

/// Stops the service: its socket and its token file go away.
pub fn stop() void {
    if (comptime !supported) return;
    const s = service orelse return;
    service = null;
    ztcl.observe.stop(s);
}

/// Writes the section, at most `hz` times a second.
fn frameDone(app: *App, now_us: i64) void {
    const s = service orelse return;
    if (now_us - last_us < std.time.us_per_s / hz) return;
    last_us = now_us;
    var buf: [2048]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    write(&w, &app.stats, app.widgets.count()) catch return;
    s.publish(w.buffered()) catch {};
    const to = sink orelse return;
    if (now_us - last_push_us < std.time.us_per_s / push_hz) return;
    s.sample();
    var line: std.Io.Writer.Allocating = .init(push_gpa);
    defer line.deinit();
    ztcl.observe.snapshotLine(s, &line.writer) catch return;
    if (to(line.written())) last_push_us = now_us;
}

/// The JSON object of the section.
pub fn write(w: *std.Io.Writer, st: *const stats.Stats, widgets: usize) std.Io.Writer.Error!void {
    try w.print("{{\"frames\":{d},\"late\":{d},\"slow\":{d},\"widgets\":{d},\"first_frame_us\":{d},\"frame\":", .{ st.frames, st.late, st.slow, widgets, st.first_frame_us });
    var buf: [window]i64 = undefined;
    try pair(w, st.recentTotals(&buf));
    try w.writeAll(",\"stages\":{");
    inline for (@typeInfo(stats.Stage).@"enum".field_names, 0..) |name, i| {
        if (i > 0) try w.writeByte(',');
        try w.print("\"{s}\":", .{name});
        try pair(w, st.recent(i, &buf));
    }
    try w.writeAll("}}");
}

fn pair(w: *std.Io.Writer, samples: []const i64) std.Io.Writer.Error!void {
    try w.print("{{\"p50\":{d},\"p99\":{d}}}", .{ stats.percentileOf(samples, 50), stats.percentileOf(samples, 99) });
}

const testing = std.testing;

test "observe: the section of ztk is one JSON object with each stage" {
    var g: stats.Rings = .{};
    var st: stats.Stats = .{ .rings = &g };
    var now: i64 = 0;
    for (0..3) |k| {
        inline for (@typeInfo(stats.Stage).@"enum".field_values) |v| {
            st.begin(@fromBackingInt(@intCast(v)), now);
            now += if (k == 2) 30_000 else 100;
            st.end(@fromBackingInt(@intCast(v)), now);
        }
        st.frameDone(now);
    }
    var buf: [2048]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try write(&w, &st, 7);
    const text = w.buffered();
    try testing.expect(try std.json.validate(testing.allocator, text));
    try testing.expect(std.mem.startsWith(u8, text, "{\"frames\":3,\"late\":1,\"slow\":1,\"widgets\":7,"));
    try testing.expect(std.mem.indexOf(u8, text, "\"paint\":{\"p50\":100,\"p99\":30000}") != null);
    try testing.expect(std.mem.indexOf(u8, text, "\"frame\":{\"p50\":500,\"p99\":150000}") != null);
}
