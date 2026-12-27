//! The installed fonts of a Linux system for the built-in text path, as
//! a `Finder` of `text/fontdir.zig`. The `ztk` program makes one when the
//! platform has no text engine of its own. The first lookup of a family
//! name walks the font folders: `$XDG_DATA_HOME/fonts` (or
//! `~/.local/share/fonts`), `~/.fonts`, `/usr/local/share/fonts`, and
//! `/usr/share/fonts`. It maps each file with the extension `.ttf`,
//! `.ttc`, or `.otf`, reads its faces with `fontdir.readFaces`, and
//! unmaps it. A family in an earlier folder hides the same face in a
//! later folder. A lookup maps the file of the chosen face, and the map
//! stays until `deinit`, so a run reads only the pages of the glyphs
//! that it draws. `cover` finds a face for a code point that no face
//! of the text has (ztk#2392).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const fontdir = @import("../../text/fontdir.zig");
const ttf = @import("../../text/ttf.zig");

/// The most files that the walk reads, and the largest file.
const max_files = 8192;
const max_file_size = 256 << 20;

pub const SystemFonts = struct {
    gpa: std.mem.Allocator,
    io: Io,
    /// The font folders, in the order of the search.
    dirs: std.ArrayListUnmanaged([]u8) = .empty,
    index: ?fontdir.Index = null,
    /// The path of each file of the index, by its number.
    paths: std.ArrayListUnmanaged([]u8) = .empty,
    /// The maps of the files that a lookup chose, by the file number.
    maps: std.AutoHashMapUnmanaged(u32, Map) = .empty,
    /// The files that did not map.
    bad: std.AutoHashMapUnmanaged(u32, void) = .empty,

    const Map = struct { file: Io.File, map: Io.File.MemoryMap };

    /// `home` and `data_home` are `$HOME` and `$XDG_DATA_HOME`, or null.
    pub fn init(gpa: std.mem.Allocator, io: Io, home: ?[]const u8, data_home: ?[]const u8) !*SystemFonts {
        const s = try gpa.create(SystemFonts);
        s.* = .{ .gpa = gpa, .io = io };
        errdefer s.deinit();
        if (data_home) |d| if (std.fs.path.isAbsolute(d)) try s.addDir(&.{ d, "fonts" });
        if (home) |h| if (std.fs.path.isAbsolute(h)) {
            if (data_home == null or data_home.?.len == 0) try s.addDir(&.{ h, ".local/share/fonts" });
            try s.addDir(&.{ h, ".fonts" });
        };
        try s.addDir(&.{"/usr/local/share/fonts"});
        try s.addDir(&.{"/usr/share/fonts"});
        return s;
    }

    fn addDir(s: *SystemFonts, parts: []const []const u8) !void {
        const p = try std.fs.path.join(s.gpa, parts);
        errdefer s.gpa.free(p);
        try s.dirs.append(s.gpa, p);
    }

    pub fn deinit(s: *SystemFonts) void {
        var it = s.maps.valueIterator();
        while (it.next()) |m| {
            m.map.destroy(s.io);
            m.file.close(s.io);
        }
        s.maps.deinit(s.gpa);
        s.bad.deinit(s.gpa);
        if (s.index) |*ix| ix.deinit();
        for (s.paths.items) |p| s.gpa.free(p);
        s.paths.deinit(s.gpa);
        for (s.dirs.items) |d| s.gpa.free(d);
        s.dirs.deinit(s.gpa);
        s.gpa.destroy(s);
    }

    pub fn finder(s: *SystemFonts) fontdir.Finder {
        return .{ .ctx = s, .vtable = &vtable };
    }

    const vtable: fontdir.Finder.VTable = .{ .find = find, .families = families, .cover = cover };

    /// The first face of the index with a glyph for `cp`: a face of
    /// weight 400, upright, and with no "mono" in its family first (the
    /// text around it is not of fixed width), then a face of weight 400
    /// and upright, then any face. The first two passes leave out a face
    /// of color images, such as a color emoji face, for a code point
    /// with a text form (`fontdir.outlineFirst`). With `color`, each pass
    /// takes only a face of color images.
    fn cover(ctx: *anyopaque, cp: u21, color: bool) ?fontdir.Found {
        const s: *SystemFonts = @ptrCast(@alignCast(ctx));
        const ix = s.ensureIndex() orelse return null;
        for (0..3) |pass| {
            for (ix.entries.items, 0..) |*e, id| {
                if (pass < 2 and (e.weight != 400 or e.italic)) continue;
                if (pass == 0 and std.ascii.findIgnoreCase(e.family, "mono") != null) continue;
                const data = s.mapped(e.file) orelse continue;
                const face = ttf.Face.initIndex(data, e.index) catch continue;
                if (face.glyphIndex(cp) == 0) continue;
                // A face of outlines goes before a color emoji face for
                // a sign with a text form (ztk#630).
                if (color) {
                    if (!face.hasColor()) continue;
                } else if (pass < 2 and face.hasColor() and fontdir.outlineFirst(cp)) continue;
                return .{ .id = @intCast(id), .data = data, .index = e.index, .family = e.family };
            }
        }
        return null;
    }

    fn find(ctx: *anyopaque, family: []const u8, weight: u16, italic: bool) ?fontdir.Found {
        const s: *SystemFonts = @ptrCast(@alignCast(ctx));
        const ix = s.ensureIndex() orelse return null;
        const e = ix.lookup(family, weight, italic) orelse return null;
        const data = s.mapped(e.file) orelse return null;
        const id: u32 = @intCast(e - ix.entries.items.ptr);
        return .{ .id = id, .data = data, .index = e.index, .family = e.family };
    }

    fn families(ctx: *anyopaque) []const []const u8 {
        const s: *SystemFonts = @ptrCast(@alignCast(ctx));
        const ix = s.ensureIndex() orelse return &.{};
        return ix.names;
    }

    fn ensureIndex(s: *SystemFonts) ?*fontdir.Index {
        if (s.index) |*ix| return ix;
        s.index = fontdir.Index.init(s.gpa);
        const ix = &s.index.?;
        for (s.dirs.items) |d| s.scanDir(ix, d) catch {};
        ix.finish() catch {};
        return ix;
    }

    /// Adds the faces of each font file under `root`.
    fn scanDir(s: *SystemFonts, ix: *fontdir.Index, root: []const u8) !void {
        var dir = Io.Dir.openDirAbsolute(s.io, root, .{ .iterate = true }) catch return;
        defer dir.close(s.io);
        var walker = try dir.walk(s.gpa);
        defer walker.deinit();
        var infos: [64]fontdir.Info = undefined;
        while (walker.next(s.io) catch null) |entry| {
            if (s.paths.items.len >= max_files) return;
            if (entry.kind != .file and entry.kind != .sym_link) continue;
            if (!isFontName(entry.basename)) continue;
            const path = try std.fs.path.join(s.gpa, &.{ root, entry.path });
            var keep = false;
            defer if (!keep) s.gpa.free(path);
            const file_no: u32 = @intCast(s.paths.items.len);
            const n = readFile(s.io, path, &infos);
            for (infos[0..n]) |*info| ix.add(file_no, info) catch {};
            if (n > 0) {
                try s.paths.append(s.gpa, path);
                keep = true;
            }
        }
    }

    /// The bytes of the file `no`, mapped at the first call.
    fn mapped(s: *SystemFonts, no: u32) ?[]const u8 {
        if (s.maps.get(no)) |m| return m.map.memory;
        if (s.bad.contains(no)) return null;
        const m = mapFile(s.io, s.paths.items[no]) orelse {
            s.bad.put(s.gpa, no, {}) catch {};
            return null;
        };
        s.maps.put(s.gpa, no, m) catch {
            var x = m;
            x.map.destroy(s.io);
            x.file.close(s.io);
            return null;
        };
        return m.map.memory;
    }
};

/// True for the name of a TrueType or OpenType file or collection.
fn isFontName(name: []const u8) bool {
    const exts = [_][]const u8{ ".ttf", ".ttc", ".otf" };
    for (exts) |e| if (name.len > e.len and std.ascii.eqlIgnoreCase(name[name.len - e.len ..], e)) return true;
    return false;
}

fn mapFile(io: Io, path: []const u8) ?SystemFonts.Map {
    const file = Io.Dir.openFileAbsolute(io, path, .{}) catch return null;
    const len = if (file.stat(io)) |st| std.math.cast(usize, st.size) orelse 0 else |_| 0;
    if (len >= 12 and len <= max_file_size) {
        if (file.createMemoryMap(io, .{ .len = len, .protection = .{ .read = true, .write = false }, .populate = false })) |m| {
            return .{ .file = file, .map = m };
        } else |_| {}
    }
    file.close(io);
    return null;
}

/// Reads the faces of one file into `out` and gives their count.
fn readFile(io: Io, path: []const u8, out: []fontdir.Info) usize {
    var m = mapFile(io, path) orelse return 0;
    defer {
        m.map.destroy(io);
        m.file.close(io);
    }
    return fontdir.readFaces(m.map.memory, out);
}

test "linux fonts: the names of font files" {
    try std.testing.expect(isFontName("DejaVuSerif.ttf"));
    try std.testing.expect(isFontName("NotoSansCJK-Regular.TTC"));
    try std.testing.expect(isFontName("a.otf"));
    try std.testing.expect(!isFontName("fonts.dir"));
    try std.testing.expect(!isFontName("x.pcf.gz"));
    try std.testing.expect(!isFontName(".ttf"));
}
