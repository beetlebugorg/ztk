//! `ztk direct perf`: runs the scroll and drag scenes of `--direct` for a
//! set time with `ZTK_FRAME_STATS=1`, and prints one report for the issue:
//! the board model, the kernel, the mode, the selected touch panel with its
//! axis ranges, and the frame and input times of each scene.
//! The child processes use this program with `--direct`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const kms_mod = @import("kms.zig");
const evdev = @import("evdev.zig");

pub const usage =
    \\usage: ztk direct perf [options]
    \\  --time SECONDS      the time of each scene (default 10)
    \\  --connector NAME    the display, as HDMI-A-1 (default: the first connected)
    \\  --input DEVICE      an input device, as /dev/input/event1; give it again for more
    \\  --output NAME       auto, kms, framebuffer, or vulkan (default: auto)
    \\  --renderer NAME     auto, cpu, or vulkan (default: auto)
    \\  --rotate DEG        0, 90, 180, or 270: the rotation of the panel
    \\  --touch-rotate DEG  0, 90, 180, or 270: the turn of the touch panel
    \\  --tty DEVICE        the VT, as /dev/tty1 (default: the active VT)
    \\  --scenes DIR        the folder with direct-scroll.tcl and direct-drag.tcl (default: bench/)
    \\  --ztk PATH          the ztk program (default: this program)
    \\  --help              print this text
    \\
;

pub const Options = struct {
    seconds: u32 = 10,
    connector: ?[]const u8 = null,
    output: ?[]const u8 = null,
    renderer: ?[]const u8 = null,
    rotation: ?[]const u8 = null,
    touch_rotation: ?[]const u8 = null,
    tty: ?[]const u8 = null,
    scenes: ?[]const u8 = null,
    ztk: ?[]const u8 = null,
    inputs: [8][]const u8 = @splat(""),
    input_count: usize = 0,
};

fn copyInto(dst: []u8, len: *usize, text: []const u8) void {
    const n = @min(dst.len, text.len);
    @memcpy(dst[0..n], text[0..n]);
    len.* = n;
}

pub const SceneResult = struct {
    ok: bool = false,
    frames: u64 = 0,
    replaced: u64 = 0,
    frame_p50: u64 = 0,
    frame_p99: u64 = 0,
    draw_p50: u64 = 0,
    draw_p99: u64 = 0,
    input_count: u64 = 0,
    input_p50: u64 = 0,
    input_p99: u64 = 0,
    vblank_count: u64 = 0,
    vblank_p50: u64 = 0,
    vblank_p99: u64 = 0,
    output_name: [24]u8 = undefined,
    output_len: usize = 0,
    connector: [32]u8 = undefined,
    connector_len: usize = 0,
    renderer: [24]u8 = undefined,
    renderer_len: usize = 0,
    note: [192]u8 = undefined,
    note_len: usize = 0,

    fn output(r: *const SceneResult) []const u8 {
        return r.output_name[0..r.output_len];
    }
    fn connectorName(r: *const SceneResult) []const u8 {
        return r.connector[0..r.connector_len];
    }
    fn rendererName(r: *const SceneResult) []const u8 {
        return r.renderer[0..r.renderer_len];
    }
    fn noteText(r: *const SceneResult) []const u8 {
        return r.note[0..r.note_len];
    }
};

fn numberAfter(line: []const u8, prefix: []const u8) ?u64 {
    const at = std.mem.indexOf(u8, line, prefix) orelse return null;
    var i = at + prefix.len;
    while (i < line.len and !std.ascii.isDigit(line[i])) : (i += 1) {}
    const start = i;
    while (i < line.len and std.ascii.isDigit(line[i])) : (i += 1) {}
    if (i == start) return null;
    return std.fmt.parseInt(u64, line[start..i], 10) catch null;
}

/// Reads the `ZTK_FRAME_STATS=1` lines of a scene into a result.
pub fn parseStats(text: []const u8) SceneResult {
    var r: SceneResult = .{};
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (std.mem.startsWith(u8, line, "frames: ")) {
            r.frames = std.fmt.parseInt(u64, std.mem.trim(u8, line[8..], " "), 10) catch r.frames;
        } else if (std.mem.startsWith(u8, line, "frame: ")) {
            if (numberAfter(line, "p50 ")) |v| r.frame_p50 = v;
            if (numberAfter(line, "p99 ")) |v| r.frame_p99 = v;
        } else if (std.mem.startsWith(u8, line, "draw: ")) {
            if (numberAfter(line, "replaced ")) |v| r.replaced = v;
            if (numberAfter(line, "p50 ")) |v| r.draw_p50 = v;
            if (numberAfter(line, "p99 ")) |v| r.draw_p99 = v;
        } else if (std.mem.startsWith(u8, line, "input to draw: ")) {
            if (numberAfter(line, "count ")) |v| r.input_count = v;
            if (numberAfter(line, "p50 ")) |v| r.input_p50 = v;
            if (numberAfter(line, "p99 ")) |v| r.input_p99 = v;
        } else if (std.mem.startsWith(u8, line, "input to vblank: ")) {
            if (numberAfter(line, "count ")) |v| r.vblank_count = v;
            if (numberAfter(line, "p50 ")) |v| r.vblank_p50 = v;
            if (numberAfter(line, "p99 ")) |v| r.vblank_p99 = v;
        } else if (std.mem.startsWith(u8, line, "output: ")) {
            r.ok = true;
            const rest = std.mem.trim(u8, line["output: ".len..], " ");
            var parts = std.mem.splitScalar(u8, rest, ',');
            if (parts.next()) |first| {
                var words = std.mem.tokenizeScalar(u8, std.mem.trim(u8, first, " "), ' ');
                if (words.next()) |name| copyInto(&r.output_name, &r.output_len, name);
                if (words.next()) |name| copyInto(&r.connector, &r.connector_len, name);
            }
            if (parts.next()) |second| {
                const part = std.mem.trim(u8, second, " ");
                if (std.mem.startsWith(u8, part, "renderer ")) copyInto(&r.renderer, &r.renderer_len, part["renderer ".len..]);
            }
        } else if (std.mem.startsWith(u8, line, "ztk: --renderer vulkan: ")) {
            copyInto(&r.note, &r.note_len, line["ztk: ".len..]);
        }
    }
    return r;
}

fn pathExists(io: Io, path: []const u8) bool {
    Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

fn readSmall(io: Io, a: std.mem.Allocator, path: []const u8, limit: usize) ?[]u8 {
    return Io.Dir.cwd().readFileAlloc(io, path, a, .limited(limit)) catch null;
}

fn deviceText(io: Io, a: std.mem.Allocator, path: []const u8) []const u8 {
    const raw = readSmall(io, a, path, 4096) orelse return "";
    return std.mem.trim(u8, raw, "\x00 \t\r\n");
}

fn activeTty(io: Io, a: std.mem.Allocator) ?[]const u8 {
    const raw = readSmall(io, a, "/sys/class/tty/tty0/active", 64) orelse return null;
    const name = std.mem.trim(u8, raw, " \t\r\n");
    if (name.len == 0) return null;
    return std.fmt.allocPrint(a, "/dev/{s}", .{name}) catch null;
}

fn runScene(
    gpa: std.mem.Allocator,
    a: std.mem.Allocator,
    io: Io,
    env: *const std.process.Environ.Map,
    exe: []const u8,
    o: *const Options,
    scene: []const u8,
    ms: u32,
    err: *Io.Writer,
) !SceneResult {
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(a);
    try argv.appendSlice(a, &.{ exe, "--direct", "--direct-unsafe-test-device" });
    const tty = o.tty orelse activeTty(io, a);
    if (tty) |t| try argv.appendSlice(a, &.{ "--tty", t });
    if (o.connector) |v| try argv.appendSlice(a, &.{ "--connector", v });
    for (o.inputs[0..o.input_count]) |v| try argv.appendSlice(a, &.{ "--input", v });
    if (o.output) |v| try argv.appendSlice(a, &.{ "--output", v });
    if (o.renderer) |v| try argv.appendSlice(a, &.{ "--renderer", v });
    if (o.rotation) |v| try argv.appendSlice(a, &.{ "--rotate", v });
    if (o.touch_rotation) |v| try argv.appendSlice(a, &.{ "--touch-rotate", v });
    const ms_text = try std.fmt.allocPrint(a, "{d}", .{ms});
    try argv.appendSlice(a, &.{ scene, ms_text });
    const res = std.process.run(gpa, io, .{
        .argv = argv.items,
        .environ_map = env,
        .stdout_limit = .limited(4 << 20),
        .stderr_limit = .limited(4 << 20),
    }) catch |e| {
        try err.print("ztk direct perf: cannot run {s}: {s}\n", .{ exe, @errorName(e) });
        return .{};
    };
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    const ok = switch (res.term) {
        .exited => |code| code == 0,
        else => false,
    };
    if (!ok) {
        const code = switch (res.term) {
            .exited => |c| c,
            .signal => |s| 128 + @as(u32, @backingInt(s)),
            else => 1,
        };
        try err.print("ztk direct perf: {s} failed with status {d}:\n{s}\n", .{ scene, code, res.stderr });
        return .{};
    }
    const r = parseStats(res.stderr);
    if (!r.ok and res.stderr.len > 0) {
        // The run ended before a frame: show the child's error.
        try err.print("ztk direct perf: {s} printed no frame statistics:\n{s}\n", .{ scene, res.stderr });
    }
    return r;
}

fn findBench(io: Io, a: std.mem.Allocator, o: *const Options) ?[]const u8 {
    if (o.scenes) |d| return d;
    if (pathExists(io, "bench/direct-scroll.tcl")) return "bench";
    const exe_dir = std.process.executableDirPathAlloc(io, a) catch return null;
    const bench = std.fs.path.resolve(a, &.{ exe_dir, "..", "..", "bench" }) catch return null;
    const check = std.fs.path.join(a, &.{ bench, "direct-scroll.tcl" }) catch return null;
    if (pathExists(io, check)) return bench;
    return null;
}

fn parseOptions(args: []const []const u8, o: *Options) bool {
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (i + 1 >= args.len) return false;
        i += 1;
        const v = args[i];
        if (std.mem.eql(u8, arg, "--time")) {
            o.seconds = std.fmt.parseInt(u32, v, 10) catch return false;
            if (o.seconds == 0 or o.seconds > 3600) return false;
        } else if (std.mem.eql(u8, arg, "--connector")) {
            o.connector = v;
        } else if (std.mem.eql(u8, arg, "--output")) {
            o.output = v;
        } else if (std.mem.eql(u8, arg, "--renderer")) {
            o.renderer = v;
        } else if (std.mem.eql(u8, arg, "--rotate")) {
            o.rotation = v;
        } else if (std.mem.eql(u8, arg, "--touch-rotate")) {
            o.touch_rotation = v;
        } else if (std.mem.eql(u8, arg, "--tty")) {
            o.tty = v;
        } else if (std.mem.eql(u8, arg, "--scenes")) {
            o.scenes = v;
        } else if (std.mem.eql(u8, arg, "--ztk")) {
            o.ztk = v;
        } else if (std.mem.eql(u8, arg, "--input")) {
            if (o.input_count == o.inputs.len) return false;
            o.inputs[o.input_count] = v;
            o.input_count += 1;
        } else return false;
    }
    return true;
}

const TouchName = struct {
    buf: [96]u8 = undefined,
    len: usize = 0,
    fn text(t: *const TouchName) []const u8 {
        return t.buf[0..t.len];
    }
};

fn printScene(out: *Io.Writer, label: []const u8, r: *const SceneResult) !void {
    try out.print(
        "{s}: output {s} {s}, renderer {s}, frames {d}, frame p50 {d} us, p99 {d} us, draw p50 {d} us, p99 {d} us, input to draw count {d}, p50 {d} us, p99 {d} us",
        .{
            label,       r.output(),  r.connectorName(), r.rendererName(), r.frames,
            r.frame_p50, r.frame_p99, r.draw_p50,        r.draw_p99,       r.input_count,
            r.input_p50, r.input_p99,
        },
    );
    if (r.vblank_count > 0) try out.print(", input to vblank count {d}, p50 {d} us, p99 {d} us", .{ r.vblank_count, r.vblank_p50, r.vblank_p99 });
    try out.writeAll("\n");
    if (r.note_len > 0) try out.print("  {s}\n", .{r.noteText()});
}

pub fn run(
    gpa: std.mem.Allocator,
    a: std.mem.Allocator,
    io: Io,
    env: *const std.process.Environ.Map,
    exe: []const u8,
    args: []const []const u8,
    out: *Io.Writer,
    err: *Io.Writer,
) !u8 {
    var o: Options = .{};
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            try out.writeAll(usage);
            return 0;
        }
    }
    if (!parseOptions(args, &o)) {
        // A key with no value and an unknown key both print the usage.
        try err.writeAll(usage);
        return 2;
    }
    const bench = findBench(io, a, &o) orelse {
        try err.writeAll("ztk direct perf: cannot find bench/direct-scroll.tcl; run it in the repository or give --scenes DIR\n");
        return 1;
    };
    const scroll = try std.fs.path.join(a, &.{ bench, "direct-scroll.tcl" });
    const drag = try std.fs.path.join(a, &.{ bench, "direct-drag.tcl" });
    const ztk_exe = o.ztk orelse exe;
    const tty = o.tty orelse activeTty(io, a);
    if (tty == null) {
        try err.writeAll("ztk direct perf: cannot find the active VT; give --tty DEVICE, for example /dev/tty1\n");
        return 1;
    }
    var child_env = try env.clone(gpa);
    defer child_env.deinit();
    try child_env.put("ZTK_FRAME_STATS", "1");
    const ms = o.seconds * 1000;
    const s_scroll = try runScene(gpa, a, io, &child_env, ztk_exe, &o, scroll, ms, err);
    if (!s_scroll.ok) return 1;
    const s_drag = try runScene(gpa, a, io, &child_env, ztk_exe, &o, drag, ms, err);
    if (!s_drag.ok) return 1;

    // The connector of the run, or the one from the options.
    var connector: []const u8 = s_scroll.connectorName();
    if (connector.len == 0) connector = s_drag.connectorName();
    if (connector.len == 0) if (o.connector) |c| {
        connector = c;
    };

    var scr: std.ArrayListUnmanaged(kms_mod.Screen) = .empty;
    kms_mod.screens(a, &scr) catch {};
    var screen: ?*const kms_mod.Screen = null;
    for (scr.items) |*s| {
        if (!s.connected) continue;
        if (connector.len > 0 and std.ascii.eqlIgnoreCase(s.name(), connector)) {
            screen = s;
            break;
        }
        if (screen == null and connector.len == 0) screen = s;
    }
    if (screen == null) for (scr.items) |*s| {
        if (s.connected and connector.len > 0 and std.ascii.eqlIgnoreCase(s.name(), connector)) {
            screen = s;
            break;
        }
    };
    if (connector.len == 0) if (screen) |s| {
        connector = s.name();
    };

    // The touch panels, and the one that this screen selects.
    var cands: [evdev.max_devices]evdev.TouchCandidate = undefined;
    var names: [evdev.max_devices]TouchName = undefined;
    var nc: usize = 0;
    var n: u32 = 0;
    while (n < evdev.max_devices) : (n += 1) {
        const kind = evdev.Input.kindOfEvent(n) catch continue;
        if (kind != .touch) continue;
        var p: [96]u8 = undefined;
        const path = std.fmt.bufPrint(&p, "/sys/class/input/event{d}/device/name", .{n}) catch continue;
        var nm: TouchName = .{};
        const raw = readSmall(io, a, path, nm.buf.len) orelse &[_]u8{};
        const trimmed = std.mem.trim(u8, raw, "\x00 \t\r\n");
        copyInto(&nm.buf, &nm.len, trimmed);
        cands[nc] = .{
            .n = n,
            .bus = evdev.busOf(n),
            .ranges = evdev.Input.eventRanges(n),
            .full = evdev.Input.isFullTouch(n),
        };
        names[nc] = nm;
        nc += 1;
    }
    const out_px: ?[2]u32 = if (screen) |s| .{ s.width, s.height } else null;
    const pick = evdev.chooseTouch(cands[0..nc], out_px, evdev.busOfConnector(connector));

    try out.writeAll("ztk direct perf\n");
    try out.print("model: {s}\n", .{deviceText(io, a, "/proc/device-tree/model")});
    try out.print("kernel: {s}\n", .{deviceText(io, a, "/proc/sys/kernel/osrelease")});
    if (screen) |s| {
        if (s.mm[0] > 0) {
            try out.print("mode: {s} {d}x{d} @ {d} Hz, {d}x{d} mm, scale {d}\n", .{ s.name(), s.width, s.height, s.hz, s.mm[0], s.mm[1], kms_mod.autoScale(s.width, s.mm[0]) });
        } else {
            try out.print("mode: {s} {d}x{d} @ {d} Hz, no size (scale 1)\n", .{ s.name(), s.width, s.height, s.hz });
        }
    } else {
        try out.print("mode: {s} (no DRM screen)\n", .{if (connector.len > 0) connector else "none"});
    }
    if (pick) |k| {
        const c = cands[k];
        try out.print("touch: /dev/input/event{d} {s} {s}", .{ c.n, names[k].text(), @tagName(c.bus) });
        if (c.ranges) |r| {
            try out.print(" x {d}..{d}, y {d}..{d}\n", .{ r[0].min, r[0].max, r[1].min, r[1].max });
        } else try out.writeAll(" (no axis ranges)\n");
    } else try out.writeAll("touch: none\n");
    try printScene(out, "scroll", &s_scroll);
    try printScene(out, "drag", &s_drag);
    return 0;
}

const testing = std.testing;

test "direct perf: parse the statistics lines and the output line" {
    const text =
        \\ztk: slow frame 1000 us: paint 900
        \\frames: 512
        \\frame: p50 3011 us, p99 8638 us, max 12000 us
        \\draw: count 512, replaced 16, p50 2500 us, p99 8000 us, max 11000 us
        \\input to draw: count 600, p50 16350 us, p99 25250 us, max 30000 us
        \\input to vblank: count 600, p50 30145 us, p99 38952 us, max 40000 us; period 16666 us, lead 6000 us, flip timeouts 0
        \\output: kms HDMI-A-1, renderer vulkan, rows for each frame: 24, frames shown with no copy: 512
        \\
    ;
    const r = parseStats(text);
    try testing.expect(r.ok);
    try testing.expectEqual(@as(u64, 512), r.frames);
    try testing.expectEqual(@as(u64, 3011), r.frame_p50);
    try testing.expectEqual(@as(u64, 8638), r.frame_p99);
    try testing.expectEqual(@as(u64, 16), r.replaced);
    try testing.expectEqual(@as(u64, 2500), r.draw_p50);
    try testing.expectEqual(@as(u64, 8000), r.draw_p99);
    try testing.expectEqual(@as(u64, 600), r.input_count);
    try testing.expectEqual(@as(u64, 16350), r.input_p50);
    try testing.expectEqual(@as(u64, 25250), r.input_p99);
    try testing.expectEqual(@as(u64, 600), r.vblank_count);
    try testing.expectEqual(@as(u64, 30145), r.vblank_p50);
    try testing.expectEqual(@as(u64, 38952), r.vblank_p99);
    try testing.expectEqualStrings("kms", r.output());
    try testing.expectEqualStrings("HDMI-A-1", r.connectorName());
    try testing.expectEqualStrings("vulkan", r.rendererName());
}

test "direct perf: a failed renderer note is kept" {
    const text =
        \\frames: 1
        \\output: kms HDMI-A-1, renderer cpu, rows for each frame: 800, frames shown with no copy: 0
        \\ztk: --renderer vulkan: NoVulkan: libvulkan.so.1 not found; the CPU renderer draws
        \\
    ;
    const r = parseStats(text);
    try testing.expect(r.ok);
    try testing.expectEqualStrings("cpu", r.rendererName());
    try testing.expect(std.mem.indexOf(u8, r.noteText(), "libvulkan.so.1 not found") != null);
}
