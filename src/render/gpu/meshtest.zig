//! `tclos::gpu meshtest DATA`: how fast the V3D of a Raspberry Pi draws
//! the shapes of a map from triangles that stay in memory. It shows the
//! map while it measures: a glide of the whole picture, with smooth and
//! with hard edges, then a zoom, which writes each corner again.
//!
//! DATA, little endian: `T57MESH1`; three u32, the number of the colors,
//! of the draws, and of the vertices; the colors (R, G, B, A); for each
//! draw three u32, its first vertex, its count, and its color; for each
//! vertex two i16, its place from the middle of the screen in 1/16 of a
//! pixel. Color 0 is the ground. After them a picture of 800 by 480 (R, G,
//! B) that the first frame must look like.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const v3d = @import("ztcl").pi.v3d;
const timer = @import("ztcl").pi.timer;
const Image = @import("raster").Image;
const Fbdev = @import("../../platform/fbdev.zig").Fbdev;

const frames = 120;
const ref_width = 800;
const ref_height = 480;

const Times = struct {
    sum: i64 = 0,
    max: i64 = 0,

    fn add(t: *Times, us: i64) void {
        t.sum += us;
        t.max = @max(t.max, us);
    }
    fn mean(t: Times) i64 {
        return @divTrunc(t.sum, frames);
    }
};

/// The report as a dict, in OUT.
pub fn run(fb: *Fbdev, data: []const u8, out: []u8) []const u8 {
    if (!v3d.ready()) return "error {the V3D is off}";
    const gpa = std.heap.page_allocator;
    if (data.len < 20 or !std.mem.eql(u8, data[0..8], "T57MESH1")) return "error {not a mesh file}";
    const n_colors = word(data, 8);
    const n_draws = word(data, 12);
    const n_vertices = word(data, 16);
    const at_draws = 20 + n_colors * 4;
    const at_vertices = at_draws + n_draws * 12;
    const at_picture = at_vertices + n_vertices * 4;
    if (n_colors == 0 or data.len < at_picture + ref_width * ref_height * 3) return "error {the mesh file is too short}";

    const width = fb.width;
    const height = fb.height;
    const pixels = gpa.alignedAlloc(u8, .@"64", @as(usize, width) * height * 4) catch return "error {no memory}";
    defer gpa.free(pixels);
    const vertices = gpa.alignedAlloc(v3d.Vertex, .@"64", n_vertices) catch return "error {no memory}";
    defer gpa.free(vertices);
    const draws = gpa.alloc(v3d.Draw, n_draws) catch return "error {no memory}";
    defer gpa.free(draws);
    for (draws, 0..) |*d, i| {
        const at = at_draws + i * 12;
        d.* = .{ .first = @intCast(word(data, at)), .count = @intCast(word(data, at + 4)), .color = @intCast(word(data, at + 8)) };
    }
    const colors: []const [4]u8 = @ptrCast(data[20..at_draws]);
    place(vertices, data[at_vertices..at_picture], 1);

    const middle = [2]i16{ @intCast(width * 8), @intCast(height * 8) };
    var mesh: v3d.Mesh = .{ .vertices = vertices, .draws = draws, .colors = colors, .offset = middle };
    const image: Image = .{ .width = width, .height = height, .pixels = pixels };
    const draw_failed = "error {the V3D did not draw the mesh}";

    if (!v3d.drawMesh(@intFromPtr(pixels.ptr), width, height, colors[0], &mesh)) return draw_failed;
    const wrong = different(image, data[at_picture..]);
    _ = fb.present(image);

    // The glide: a circle, with a new offset for each frame.
    var total: [2]Times = .{ .{}, .{} };
    var bin: [2]Times = .{ .{}, .{} };
    var show: Times = .{};
    for ([2]bool{ true, false }, 0..) |smooth, k| {
        mesh.smooth = smooth;
        for (0..frames) |f| {
            const angle = @as(f32, @floatFromInt(f)) * (2 * std.math.pi / @as(f32, frames));
            mesh.offset = .{
                middle[0] + @as(i16, @intFromFloat(@sin(angle) * 100 * 16)),
                middle[1] + @as(i16, @intFromFloat((1 - @cos(angle)) * 60 * 16)),
            };
            if (!v3d.drawMesh(@intFromPtr(pixels.ptr), width, height, colors[0], &mesh)) return draw_failed;
            total[k].add(v3d.last_us);
            bin[k].add(v3d.last_bin_us);
            const t0 = timer.monoNow(null);
            _ = fb.present(image);
            show.add(timer.monoNow(null) - t0);
        }
    }

    // The zoom: out and in again. Each corner gets a new place.
    var zoom: Times = .{};
    var zoom_draw: Times = .{};
    mesh.smooth = true;
    mesh.offset = middle;
    for (0..frames) |f| {
        const angle = @as(f32, @floatFromInt(f + 1)) * (2 * std.math.pi / @as(f32, frames));
        const t0 = timer.monoNow(null);
        place(vertices, data[at_vertices..at_picture], 0.75 + 0.25 * @cos(angle));
        zoom.add(timer.monoNow(null) - t0);
        if (!v3d.drawMesh(@intFromPtr(pixels.ptr), width, height, colors[0], &mesh)) return draw_failed;
        zoom_draw.add(v3d.last_us);
        _ = fb.present(image);
    }
    return std.fmt.bufPrint(out, "triangles {d} draws {d} size {d}x{d} smooth_us {d} smooth_max {d} smooth_bin {d} hard_us {d} hard_max {d} hard_bin {d} show_us {d} zoom_us {d} zoom_draw_us {d} wrong_pixels {d}", .{
        n_vertices / 3,   n_draws,       width,                           height,
        total[0].mean(),  total[0].max,  bin[0].mean(),                   total[1].mean(),
        total[1].max,     bin[1].mean(), @divTrunc(show.sum, 2 * frames), zoom.mean(),
        zoom_draw.mean(), wrong,
    }) catch "error {no room for the report}";
}

fn word(data: []const u8, at: usize) usize {
    return std.mem.readInt(u32, data[at..][0..4], .little);
}

/// Writes the vertices at the scale SCALE, and gives them to the memory
/// where the V3D reads them.
fn place(vertices: []v3d.Vertex, data: []const u8, scale: f32) void {
    for (vertices, 0..) |*v, i| {
        const x: f32 = @floatFromInt(std.mem.readInt(i16, data[i * 4 ..][0..2], .little));
        const y: f32 = @floatFromInt(std.mem.readInt(i16, data[i * 4 + 2 ..][0..2], .little));
        v.* = .{ .x = @intFromFloat(x * scale), .y = @intFromFloat(y * scale) };
    }
    v3d.cleanRange(@intFromPtr(vertices.ptr), vertices.len * @sizeOf(v3d.Vertex));
}

/// The pixels of IMAGE that are not near those of the picture REF, whose
/// middle is the middle of the image.
fn different(image: Image, ref: []const u8) usize {
    if (image.width != ref_width or image.height > ref_height) return std.math.maxInt(u32);
    const skip = (ref_height - image.height) / 2;
    var n: usize = 0;
    for (0..image.height) |y| for (0..image.width) |x| {
        const a = image.pixels[(y * image.width + x) * 4 ..][0..3];
        const b = ref[((y + skip) * ref_width + x) * 3 ..][0..3];
        for (a, b) |p, q| if (@max(p, q) - @min(p, q) > 64) {
            n += 1;
            break;
        };
    };
    return n;
}
