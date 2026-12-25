//! The KMS output of the direct backend: the display through the kernel
//! mode setting of DRM, with no framebuffer device. It drives any
//! connector of any card: the HDMI ports of a Raspberry Pi 5 (card2,
//! which has no `/dev/fbN`) as well as its DSI panel. `open` finds the
//! connector (by name, as `HDMI-A-1`, or the first that is connected),
//! takes its preferred mode, makes two dumb buffers, and keeps the mode
//! of the console to put back at `close`. `present` writes the rows of
//! the image into the buffer that is not shown and flips to it at the
//! next vertical blank, so a frame never tears. That buffer holds the
//! frame before the last one, so the rows that changed in this frame or
//! in the last are written: one copy of the last image and one flag for
//! each row, not a copy for each buffer. The rotation and the pixel
//! conversion are those of `Fbdev`. Each flip gives the time of its
//! vertical blank on `CLOCK_MONOTONIC`, the clock of ztk: the backend
//! starts a frame just before the next blank (`frameStart`), and the time
//! from an input event to the blank that shows it is kept for the
//! statistics (`input to vblank`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const linux = std.os.linux;
const sys = @import("../sys/linux.zig");
const Image = @import("../render/renderer.zig").Image;
const fbdev = @import("fbdev.zig");

pub const Rotation = fbdev.Rotation;

// The ioctls of drm.h and drm_mode.h: type 'd', read and write.
fn iowr(nr: u8, size: usize) u32 {
    return (3 << 30) | (@as(u32, @intCast(size)) << 16) | (@as(u32, 'd') << 8) | nr;
}

/// `struct drm_mode_modeinfo`.
pub const ModeInfo = extern struct {
    clock: u32 = 0,
    hdisplay: u16 = 0,
    hsync_start: u16 = 0,
    hsync_end: u16 = 0,
    htotal: u16 = 0,
    hskew: u16 = 0,
    vdisplay: u16 = 0,
    vsync_start: u16 = 0,
    vsync_end: u16 = 0,
    vtotal: u16 = 0,
    vscan: u16 = 0,
    vrefresh: u32 = 0,
    flags: u32 = 0,
    type: u32 = 0,
    name: [32]u8 = @splat(0),
};

const CardRes = extern struct {
    fb_id_ptr: u64 = 0,
    crtc_id_ptr: u64 = 0,
    connector_id_ptr: u64 = 0,
    encoder_id_ptr: u64 = 0,
    count_fbs: u32 = 0,
    count_crtcs: u32 = 0,
    count_connectors: u32 = 0,
    count_encoders: u32 = 0,
    min_width: u32 = 0,
    max_width: u32 = 0,
    min_height: u32 = 0,
    max_height: u32 = 0,
};

const GetConnector = extern struct {
    encoders_ptr: u64 = 0,
    modes_ptr: u64 = 0,
    props_ptr: u64 = 0,
    prop_values_ptr: u64 = 0,
    count_modes: u32 = 0,
    count_props: u32 = 0,
    count_encoders: u32 = 0,
    encoder_id: u32 = 0,
    connector_id: u32 = 0,
    connector_type: u32 = 0,
    connector_type_id: u32 = 0,
    connection: u32 = 0,
    mm_width: u32 = 0,
    mm_height: u32 = 0,
    subpixel: u32 = 0,
    pad: u32 = 0,
};

const GetEncoder = extern struct {
    encoder_id: u32 = 0,
    encoder_type: u32 = 0,
    crtc_id: u32 = 0,
    possible_crtcs: u32 = 0,
    possible_clones: u32 = 0,
};

const Crtc = extern struct {
    set_connectors_ptr: u64 = 0,
    count_connectors: u32 = 0,
    crtc_id: u32 = 0,
    fb_id: u32 = 0,
    x: u32 = 0,
    y: u32 = 0,
    gamma_size: u32 = 0,
    mode_valid: u32 = 0,
    mode: ModeInfo = .{},
};

const PageFlip = extern struct { crtc_id: u32 = 0, fb_id: u32 = 0, flags: u32 = 0, reserved: u32 = 0, user_data: u64 = 0 };
const CreateDumb = extern struct { height: u32 = 0, width: u32 = 0, bpp: u32 = 0, flags: u32 = 0, handle: u32 = 0, pitch: u32 = 0, size: u64 = 0 };
const MapDumb = extern struct { handle: u32 = 0, pad: u32 = 0, offset: u64 = 0 };
const DestroyDumb = extern struct { handle: u32 = 0 };
const FbCmd2 = extern struct {
    fb_id: u32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    pixel_format: u32 = 0,
    flags: u32 = 0,
    handles: [4]u32 = @splat(0),
    pitches: [4]u32 = @splat(0),
    offsets: [4]u32 = @splat(0),
    modifier: [4]u64 = @splat(0),
};

const GETRESOURCES = iowr(0xA0, @sizeOf(CardRes));
const GETCRTC = iowr(0xA1, @sizeOf(Crtc));
const SETCRTC = iowr(0xA2, @sizeOf(Crtc));
const GETENCODER = iowr(0xA6, @sizeOf(GetEncoder));
const GETCONNECTOR = iowr(0xA7, @sizeOf(GetConnector));
const RMFB = iowr(0xAF, @sizeOf(u32));
const PAGE_FLIP = iowr(0xB0, @sizeOf(PageFlip));
const CREATE_DUMB = iowr(0xB2, @sizeOf(CreateDumb));
const MAP_DUMB = iowr(0xB3, @sizeOf(MapDumb));
const DESTROY_DUMB = iowr(0xB4, @sizeOf(DestroyDumb));
const ADDFB2 = iowr(0xB8, @sizeOf(FbCmd2));
const PrimeHandle = extern struct { handle: u32 = 0, flags: u32 = 0, fd: i32 = -1 };
const GemClose = extern struct { handle: u32 = 0, pad: u32 = 0 };
const PRIME_FD_TO_HANDLE = iowr(0x2E, @sizeOf(PrimeHandle));
/// `DRM_IOCTL_GEM_CLOSE`, which only writes: `_IOW('d', 0x09, ...)`.
const GEM_CLOSE: u32 = (1 << 30) | (@as(u32, @sizeOf(GemClose)) << 16) | (@as(u32, 'd') << 8) | 0x09;
/// `DRM_MODE_FB_MODIFIERS`: the modifier field of `FbCmd2` holds the layout.
const MODE_FB_MODIFIERS: u32 = 2;
/// The modifier of linear memory.
const MOD_LINEAR: u64 = 0;
/// `DRM_IOCTL_SET_MASTER`, with no argument.
const SET_MASTER: u32 = (@as(u32, 0x64) << 8) | 0x1e;

const PAGE_FLIP_EVENT: u32 = 1;
const EVENT_FLIP_COMPLETE: u32 = 2;
const MODE_TYPE_PREFERRED: u32 = 1 << 3;
const CONNECTED: u32 = 1;
/// The fourcc `XR24`: 32 bits, blue in the low byte.
const FORMAT_XRGB8888: u32 = 0x34325258;
/// A flip that does not end in this time (a cable pulled out) stops the wait.
const flip_timeout_ms: i32 = 200;

/// The names of the connector types of drm_mode.h, as the kernel and
/// `/sys/class/drm` print them.
const type_names = [_][]const u8{ "Unknown", "VGA", "DVI-I", "DVI-D", "DVI-A", "Composite", "SVIDEO", "LVDS", "Component", "DIN", "DP", "HDMI-A", "HDMI-B", "TV", "eDP", "Virtual", "DSI", "DPI", "Writeback", "SPI", "USB" };

/// The name of a connector, as `HDMI-A-1`.
pub fn connectorName(buf: []u8, kind: u32, id: u32) []const u8 {
    const tn = if (kind < type_names.len) type_names[kind] else "Unknown";
    return std.fmt.bufPrint(buf, "{s}-{d}", .{ tn, id }) catch buf[0..0];
}

/// The mode to use: the preferred one, else the first (the largest).
pub fn pickMode(modes: []const ModeInfo) ?ModeInfo {
    for (modes) |m| if (m.type & MODE_TYPE_PREFERRED != 0) return m;
    return if (modes.len > 0) modes[0] else null;
}

fn ioctl(fd: i32, req: u32, arg: anytype) linux.E {
    return linux.errno(linux.ioctl(fd, req, @intFromPtr(arg)));
}

/// When to start the next frame: `lead` before the first vertical blank
/// that a frame started now can still reach, so the frame shows the newest
/// input and its flip does not wait. Blanks are at `vblank` + k * `period`.
/// A second frame for the blank of `last_start` waits for the next blank.
pub fn frameStart(now: i64, vblank: i64, period: i64, lead: i64, last_start: i64) i64 {
    const k = std.math.divCeil(i64, now + lead - vblank, period) catch 0;
    var start = vblank + k * period - lead;
    if (start - last_start < @divTrunc(period, 2)) start += period;
    return start;
}

/// How long before the blank a frame starts: the time that the dearest of
/// the last frames took, with a margin. Two stretches of frames keep their
/// largest time, so the lead holds for 64 to 128 frames. A lead that shrinks
/// after each cheap frame is too short for the first dear one: a panel that
/// opens after a small move then misses one blank (ztk#2587).
pub const Lead = struct {
    const stretch = 64;
    now: i64 = 0,
    before: i64 = 0,
    count: u8 = 0,

    /// The lead after a frame that took `busy`, for blanks `period` apart.
    pub fn note(l: *Lead, busy: i64, period: i64) i64 {
        if (l.count == stretch) l.* = .{ .before = l.now };
        // No lead saves a frame that is longer than the period, so it says
        // nothing of the next ones.
        if (busy < period) l.now = @max(l.now, busy);
        l.count += 1;
        const want = @divTrunc(@max(l.now, l.before) * 5, 4) + 1500;
        return std.math.clamp(want, 2000, @max(period - 1000, 2000));
    }
};

/// Which rows a buffer must get: the rows that changed in this frame
/// (`now`), and the rows that changed in the last frame (`last`), which
/// the buffer that was shown two frames ago does not have yet.
pub const Damage = struct {
    last: []bool,
    /// The frames so far, up to 2: before the second, each buffer is new.
    frames: u2 = 0,

    pub fn need(dm: *const Damage, y: usize, now: bool) bool {
        return dm.frames < 2 or now or dm.last[y];
    }
};

const Buffer = struct { handle: u32 = 0, fb_id: u32 = 0, map: []u8 = &.{}, pitch: u32 = 0 };

/// A framebuffer of a dma-buf of another device (`Kms.importFb`).
pub const Imported = struct { fb_id: u32 = 0, handle: u32 = 0 };

pub const Kms = struct {
    gpa: std.mem.Allocator,
    fd: i32,
    /// The mode in pixels, before the rotation.
    width: u32,
    height: u32,
    rotation: Rotation,
    connector_id: u32,
    crtc_id: u32,
    mode: ModeInfo,
    /// The size of the display in millimetres, when the display gives it (EDID).
    mm: [2]u32,
    name_buf: [32]u8 = undefined,
    name_len: usize = 0,
    /// The mode of the console, put back at `close`.
    saved: Crtc,
    bufs: [2]Buffer = .{ .{}, .{} },
    /// The framebuffers of `importFb`, freed at `close`.
    imported: [4]Imported = @splat(.{}),
    /// The buffer that `present` draws into.
    back: u1 = 0,
    flip_pending: bool = false,
    /// The mode is set at the first `present`.
    mode_set: bool = false,
    /// The last image, and the rows that changed in the last frame.
    prev: []u8,
    damage: Damage,
    /// Flips that did not end in time.
    flip_timeouts: u32 = 0,
    /// The time of the last vertical blank (0 before the first flip), and
    /// the time between blanks, from the mode and then from the blanks.
    /// The render thread writes them; the UI thread reads them.
    vblank_us: std.atomic.Value(i64) = .init(0),
    period_us: std.atomic.Value(i64) = .init(16_667),
    last_seq: u32 = 0,
    /// The input time of the frame that the pending flip shows (0: none).
    pending_input_us: i64 = 0,
    /// The time from an input event to the vertical blank that shows it.
    shown_us: [1024]i64 = undefined,
    shown_count: u32 = 0,
    /// The time that the last `present` waited for a flip.
    waited_us: i64 = 0,

    pub fn name(k: *const Kms) []const u8 {
        return k.name_buf[0..k.name_len];
    }

    /// Opens the display of `want` (a connector name, as `HDMI-A-1`), or with
    /// null the first connected connector of the cards `/dev/dri/card0` to `card7`.
    pub fn open(gpa: std.mem.Allocator, want: ?[]const u8, rotation: ?Rotation) !*Kms {
        const k = try openAny(gpa, want, rotation);
        // The first program that opens a card is its master. Another ztk may have
        // had this card open for a moment then (it looked for its own connector),
        // so ask again: the mode set needs the master.
        _ = linux.ioctl(k.fd, SET_MASTER, 0);
        return k;
    }

    fn openAny(gpa: std.mem.Allocator, want: ?[]const u8, rotation: ?Rotation) !*Kms {
        // A named connector: open only its card, so the cards of the other
        // screens stay free for their own programs.
        if (want) |w| if (cardOf(w)) |card| {
            var path: [32]u8 = undefined;
            const p = try std.fmt.bufPrint(&path, "/dev/dri/card{d}", .{card});
            const fd = sys.open(p, .{ .ACCMODE = .RDWR, .CLOEXEC = true }) catch return error.NoDrmCard;
            return openOn(gpa, fd, want, rotation) catch |e| {
                _ = linux.close(fd);
                return e;
            };
        };
        var n: u8 = 0;
        var any_card = false;
        while (n < 8) : (n += 1) {
            var path: [32]u8 = undefined;
            const p = try std.fmt.bufPrint(&path, "/dev/dri/card{d}", .{n});
            const fd = sys.open(p, .{ .ACCMODE = .RDWR, .CLOEXEC = true }) catch continue;
            any_card = true;
            if (openOn(gpa, fd, want, rotation)) |k| return k else |e| {
                _ = linux.close(fd);
                if (e != error.NoConnector) return e;
            }
        }
        return if (any_card) error.NoConnector else error.NoDrmCard;
    }

    fn openOn(gpa: std.mem.Allocator, fd: i32, want: ?[]const u8, rotation: ?Rotation) !*Kms {
        var res: CardRes = .{};
        if (ioctl(fd, GETRESOURCES, &res) != .SUCCESS) return error.NoConnector;
        if (res.count_connectors == 0 or res.count_crtcs == 0) return error.NoConnector;
        const conns = try gpa.alloc(u32, res.count_connectors);
        defer gpa.free(conns);
        const crtcs = try gpa.alloc(u32, res.count_crtcs);
        defer gpa.free(crtcs);
        var res2: CardRes = .{
            .connector_id_ptr = @intFromPtr(conns.ptr),
            .crtc_id_ptr = @intFromPtr(crtcs.ptr),
            .count_connectors = res.count_connectors,
            .count_crtcs = res.count_crtcs,
        };
        if (ioctl(fd, GETRESOURCES, &res2) != .SUCCESS) return error.NoConnector;
        const nc = @min(res2.count_connectors, res.count_connectors);
        for (conns[0..nc]) |cid| {
            var c: GetConnector = .{ .connector_id = cid };
            if (ioctl(fd, GETCONNECTOR, &c) != .SUCCESS) continue;
            var nbuf: [32]u8 = undefined;
            const nm = connectorName(&nbuf, c.connector_type, c.connector_type_id);
            if (want) |w| {
                if (!std.ascii.eqlIgnoreCase(w, nm)) continue;
            } else if (c.connection != CONNECTED) continue;
            if (c.count_modes == 0) {
                if (want != null) return error.ConnectorHasNoMode;
                continue;
            }
            const modes = try gpa.alloc(ModeInfo, c.count_modes);
            defer gpa.free(modes);
            const encs = try gpa.alloc(u32, @max(c.count_encoders, 1));
            defer gpa.free(encs);
            var c2: GetConnector = .{
                .connector_id = cid,
                .modes_ptr = @intFromPtr(modes.ptr),
                .count_modes = c.count_modes,
                .encoders_ptr = @intFromPtr(encs.ptr),
                .count_encoders = c.count_encoders,
            };
            if (ioctl(fd, GETCONNECTOR, &c2) != .SUCCESS) continue;
            const mode = pickMode(modes[0..@min(c2.count_modes, c.count_modes)]) orelse continue;
            const crtc_id = findCrtc(fd, c2.encoder_id, encs[0..@min(c2.count_encoders, c.count_encoders)], crtcs) orelse continue;
            return create(gpa, fd, cid, crtc_id, mode, .{ c2.mm_width, c2.mm_height }, nm, rotation);
        }
        return error.NoConnector;
    }

    /// The CRTC of the encoder that drives the connector now, else the first
    /// CRTC that one of its encoders can drive.
    fn findCrtc(fd: i32, current: u32, encs: []const u32, crtcs: []const u32) ?u32 {
        if (current != 0) {
            var e: GetEncoder = .{ .encoder_id = current };
            if (ioctl(fd, GETENCODER, &e) == .SUCCESS and e.crtc_id != 0) return e.crtc_id;
        }
        for (encs) |eid| {
            var e: GetEncoder = .{ .encoder_id = eid };
            if (ioctl(fd, GETENCODER, &e) != .SUCCESS) continue;
            for (crtcs, 0..) |cr, i| if (i < 32 and e.possible_crtcs & (@as(u32, 1) << @intCast(i)) != 0) return cr;
        }
        return null;
    }

    fn create(gpa: std.mem.Allocator, fd: i32, cid: u32, crtc_id: u32, mode: ModeInfo, mm: [2]u32, nm: []const u8, rotation: ?Rotation) !*Kms {
        const w: u32 = mode.hdisplay;
        const h: u32 = mode.vdisplay;
        if (w == 0 or h == 0) return error.BadMode;
        var saved: Crtc = .{ .crtc_id = crtc_id };
        _ = ioctl(fd, GETCRTC, &saved);
        // A monitor is upright as it comes; a panel on its side needs `--rotate`.
        const rot = rotation orelse .r0;
        const k = try gpa.create(Kms);
        errdefer gpa.destroy(k);
        const iw: usize = if (rot == .r0 or rot == .r180) w else h;
        const ih: usize = if (rot == .r0 or rot == .r180) h else w;
        const prev = try gpa.alloc(u8, iw * ih * 4);
        errdefer gpa.free(prev);
        const last = try gpa.alloc(bool, ih);
        errdefer gpa.free(last);
        @memset(last, true);
        k.* = .{ .gpa = gpa, .fd = fd, .width = w, .height = h, .rotation = rot, .connector_id = cid, .crtc_id = crtc_id, .mode = mode, .mm = mm, .saved = saved, .prev = prev, .damage = .{ .last = last } };
        const dots = @as(i64, mode.htotal) * mode.vtotal;
        if (mode.clock > 0 and dots > 0) k.period_us.store(@divTrunc(dots * 1000, mode.clock), .release);
        const n = @min(nm.len, k.name_buf.len);
        @memcpy(k.name_buf[0..n], nm[0..n]);
        k.name_len = n;
        errdefer k.freeBuffers();
        for (&k.bufs) |*b| b.* = try makeBuffer(fd, w, h);
        return k;
    }

    fn makeBuffer(fd: i32, w: u32, h: u32) !Buffer {
        var cd: CreateDumb = .{ .width = w, .height = h, .bpp = 32 };
        if (ioctl(fd, CREATE_DUMB, &cd) != .SUCCESS) return error.CreateDumbFailed;
        var b: Buffer = .{ .handle = cd.handle, .pitch = cd.pitch };
        errdefer destroyBuffer(fd, &b);
        var fb: FbCmd2 = .{ .width = w, .height = h, .pixel_format = FORMAT_XRGB8888 };
        fb.handles[0] = cd.handle;
        fb.pitches[0] = cd.pitch;
        if (ioctl(fd, ADDFB2, &fb) != .SUCCESS) return error.AddFbFailed;
        b.fb_id = fb.fb_id;
        var md: MapDumb = .{ .handle = cd.handle };
        if (ioctl(fd, MAP_DUMB, &md) != .SUCCESS) return error.MapDumbFailed;
        const len: usize = @intCast(cd.size);
        b.map = std.posix.mmap(null, len, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, md.offset) catch return error.MapDumbFailed;
        // Black, so the rows that the first frame does not cover are not old memory.
        @memset(b.map, 0);
        return b;
    }

    fn destroyBuffer(fd: i32, b: *Buffer) void {
        if (b.map.len > 0) std.posix.munmap(@alignCast(b.map));
        if (b.fb_id != 0) {
            var id = b.fb_id;
            _ = ioctl(fd, RMFB, &id);
        }
        if (b.handle != 0) {
            var d: DestroyDumb = .{ .handle = b.handle };
            _ = ioctl(fd, DESTROY_DUMB, &d);
        }
        b.* = .{};
    }

    fn freeBuffers(k: *Kms) void {
        for (&k.bufs) |*b| destroyBuffer(k.fd, b);
    }

    /// Makes a framebuffer of a dma-buf that another device draws (the GPU):
    /// one plane of FORMAT, W by H, with STRIDE, OFFSET, and MODIFIER. The
    /// card keeps its own reference to the memory: the caller may close FD
    /// and free the memory. `close` frees the framebuffer, after the mode of
    /// the console is back: a framebuffer freed on the screen turns it off.
    pub fn importFb(k: *Kms, fd: i32, w: u32, h: u32, format: u32, stride: u32, offset: u32, modifier: u64) !u32 {
        const slot = for (&k.imported) |*s| {
            if (s.fb_id == 0) break s;
        } else return error.TooManyFramebuffers;
        slot.* = try importOn(k.fd, fd, w, h, format, stride, offset, modifier);
        return slot.fb_id;
    }

    /// `importFb` on the card CARD.
    pub fn importOn(card: i32, fd: i32, w: u32, h: u32, format: u32, stride: u32, offset: u32, modifier: u64) !Imported {
        var ph: PrimeHandle = .{ .fd = fd };
        if (ioctl(card, PRIME_FD_TO_HANDLE, &ph) != .SUCCESS) return error.ImportFailed;
        errdefer {
            var gc: GemClose = .{ .handle = ph.handle };
            _ = ioctl(card, GEM_CLOSE, &gc);
        }
        var fb: FbCmd2 = .{ .width = w, .height = h, .pixel_format = format };
        fb.handles[0] = ph.handle;
        fb.pitches[0] = stride;
        fb.offsets[0] = offset;
        if (modifier != MOD_LINEAR) {
            fb.flags = MODE_FB_MODIFIERS;
            fb.modifier[0] = modifier;
        }
        if (ioctl(card, ADDFB2, &fb) != .SUCCESS) return error.AddFbFailed;
        return .{ .fb_id = fb.fb_id, .handle = ph.handle };
    }

    /// Frees a framebuffer of `importOn`. It must not be on the screen.
    pub fn dropOn(card: i32, im: Imported) void {
        var id = im.fb_id;
        _ = ioctl(card, RMFB, &id);
        var gc: GemClose = .{ .handle = im.handle };
        _ = ioctl(card, GEM_CLOSE, &gc);
    }

    /// Waits for the flip under way: after it, the framebuffer that the
    /// screen showed before it is free to draw into.
    pub fn waitShown(k: *Kms) void {
        const w0 = nowUs();
        k.waitFlip();
        k.waited_us = nowUs() - w0;
    }

    /// Shows the framebuffer FB_ID of `importFb` at the next vertical blank,
    /// after `waitShown`. The dumb buffers then lack the frames that it
    /// showed: the next `present` writes all their rows.
    pub fn showFb(k: *Kms, fb_id: u32, input_us: i64) !void {
        k.waitFlip();
        try k.show(fb_id);
        if (k.flip_pending) k.pending_input_us = input_us;
        k.damage.frames = 0;
    }

    /// The size of the upright image that the renderer draws.
    pub fn imageSize(k: *const Kms) [2]u32 {
        return switch (k.rotation) {
            .r0, .r180 => .{ k.width, k.height },
            .r90, .r270 => .{ k.height, k.width },
        };
    }

    /// Waits for the flip that is under way, so its buffer is free to draw.
    fn waitFlip(k: *Kms) void {
        while (k.flip_pending) {
            var fds = [1]std.posix.pollfd{.{ .fd = k.fd, .events = std.posix.POLL.IN, .revents = 0 }};
            const ready = std.posix.poll(&fds, flip_timeout_ms) catch 0;
            if (ready == 0) {
                k.flip_timeouts += 1;
                k.flip_pending = false;
                return;
            }
            var buf: [256]u8 align(8) = undefined;
            const rc = linux.read(k.fd, &buf, buf.len);
            if (linux.errno(rc) != .SUCCESS) {
                if (linux.errno(rc) == .AGAIN or linux.errno(rc) == .INTR) continue;
                k.flip_pending = false;
                return;
            }
            var off: usize = 0;
            while (off + 8 <= rc) {
                const kind = std.mem.readInt(u32, buf[off..][0..4], .little);
                const len = std.mem.readInt(u32, buf[off + 4 ..][0..4], .little);
                if (kind == EVENT_FLIP_COMPLETE and off + 32 <= rc) {
                    k.flip_pending = false;
                    // struct drm_event_vblank: user_data, tv_sec, tv_usec, sequence.
                    const sec = std.mem.readInt(u32, buf[off + 16 ..][0..4], .little);
                    const usec = std.mem.readInt(u32, buf[off + 20 ..][0..4], .little);
                    const seq = std.mem.readInt(u32, buf[off + 24 ..][0..4], .little);
                    k.noteBlank(@as(i64, sec) * 1_000_000 + usec, seq);
                }
                if (len < 8) break;
                off += len;
            }
        }
    }

    /// Keeps the time of a blank, the period from the blanks, and the latency
    /// of the input that the flip showed.
    fn noteBlank(k: *Kms, t_us: i64, seq: u32) void {
        const prev = k.vblank_us.load(.monotonic);
        const dseq = seq -% k.last_seq;
        if (prev > 0 and dseq > 0 and dseq < 120 and t_us > prev) {
            // The measured period, smoothed: the mode gives only the nominal one.
            const p = @divTrunc(t_us - prev, dseq);
            const old = k.period_us.load(.monotonic);
            if (p > @divTrunc(old, 2) and p < old * 2) k.period_us.store(old + @divTrunc(p - old, 8), .release);
        }
        k.last_seq = seq;
        k.vblank_us.store(t_us, .release);
        if (k.pending_input_us != 0) {
            k.shown_us[k.shown_count % k.shown_us.len] = t_us - k.pending_input_us;
            k.shown_count += 1;
            k.pending_input_us = 0;
        }
    }

    /// Writes the rows of an upright RGBA image that the hidden buffer lacks,
    /// and shows that buffer at the next vertical blank. Returns the count of
    /// rows that it wrote.
    pub fn present(k: *Kms, img: Image, input_us: i64) !u32 {
        std.debug.assert(img.width == k.imageSize()[0] and img.height == k.imageSize()[1]);
        const w0 = nowUs();
        k.waitFlip();
        k.waited_us = nowUs() - w0;
        const b = &k.bufs[k.back];
        var view = fbdev.Fbdev.view(b.map, k.width, k.height, b.pitch, .xrgb8888, k.rotation);
        const stride: usize = @as(usize, img.width) * 4;
        var written: u32 = 0;
        var y: u32 = 0;
        while (y < img.height) : (y += 1) {
            const row = img.pixels[y * stride ..][0..stride];
            const old = k.prev[y * stride ..][0..stride];
            const now = k.damage.frames == 0 or !std.mem.eql(u8, row, old);
            if (k.damage.need(y, now)) {
                view.writeRow(y, row);
                written += 1;
            }
            if (now) @memcpy(old, row);
            k.damage.last[y] = now;
        }
        if (k.damage.frames < 2) k.damage.frames += 1;
        try k.show(b.fb_id);
        if (k.flip_pending) k.pending_input_us = input_us;
        k.back ^= 1;
        return written;
    }

    fn show(k: *Kms, fb_id: u32) !void {
        if (!k.mode_set) {
            var conn = k.connector_id;
            var c: Crtc = .{ .crtc_id = k.crtc_id, .fb_id = fb_id, .set_connectors_ptr = @intFromPtr(&conn), .count_connectors = 1, .mode_valid = 1, .mode = k.mode };
            switch (ioctl(k.fd, SETCRTC, &c)) {
                .SUCCESS => {},
                // Another program (a compositor) is the DRM master.
                .ACCES, .PERM => return error.DisplayInUse,
                else => return error.SetModeFailed,
            }
            k.mode_set = true;
            return;
        }
        var f: PageFlip = .{ .crtc_id = k.crtc_id, .fb_id = fb_id, .flags = PAGE_FLIP_EVENT };
        switch (ioctl(k.fd, PAGE_FLIP, &f)) {
            .SUCCESS => k.flip_pending = true,
            // A flip is still under way (after a timeout): the frame shows at the next one.
            .BUSY => {},
            .ACCES, .PERM => return error.DisplayInUse,
            else => return error.PageFlipFailed,
        }
    }

    /// Puts back the mode of the console and frees the buffers.
    pub fn close(k: *Kms) void {
        k.waitFlip();
        if (k.mode_set and k.saved.mode_valid != 0) {
            var conn = k.connector_id;
            var c = k.saved;
            c.set_connectors_ptr = @intFromPtr(&conn);
            c.count_connectors = 1;
            _ = ioctl(k.fd, SETCRTC, &c);
        }
        k.freeBuffers();
        for (k.imported) |im| if (im.fb_id != 0) dropOn(k.fd, im);
        _ = linux.close(k.fd);
        k.gpa.free(k.prev);
        k.gpa.free(k.damage.last);
        k.gpa.destroy(k);
    }
};

fn nowUs() i64 {
    var ts: linux.timespec = undefined;
    _ = linux.clock_gettime(.MONOTONIC, &ts);
    return @as(i64, ts.sec) * 1_000_000 + @divFloor(@as(i64, ts.nsec), 1000);
}

const t = std.testing;

test "kms: a frame starts its lead before the next blank it can reach" {
    // Blanks at 1000 + k * 16000; a lead of 5000.
    // At 2000 the blank at 17000 is reachable: start at 12000.
    try t.expectEqual(@as(i64, 12000), frameStart(2000, 1000, 16000, 5000, 0));
    // At 13000 it is not: the blank at 33000, start at 28000.
    try t.expectEqual(@as(i64, 28000), frameStart(13000, 1000, 16000, 5000, 0));
    // Exactly at the start time: start now.
    try t.expectEqual(@as(i64, 12000), frameStart(12000, 1000, 16000, 5000, 0));
    // A frame for the blank at 17000 was started at 12000: the next waits for 33000.
    try t.expectEqual(@as(i64, 28000), frameStart(12500, 1000, 16000, 5000, 12000));
    // A blank far in the past still gives the right phase.
    try t.expectEqual(@as(i64, 1000 + 100 * 16000 - 5000), frameStart(1000 + 99 * 16000 + 100, 1000, 16000, 5000, 0));
}

test "kms: a dear frame after cheap ones has the time that it needs" {
    // The pattern of ztk#2587: a small move of 36 frames, then a panel whose
    // first frame is dear, whose next ones are cheaper, and then one more
    // dear one. Only the first dear frame of all is late.
    var frames: [51]i64 = @splat(2600);
    @memset(frames[36..], 6000);
    frames[36] = 9400;
    frames[46] = 10900;
    var l: Lead = .{};
    var lead: i64 = 6000;
    var late: usize = 0;
    for (0..12) |_| for (frames) |busy| {
        if (busy > lead) late += 1;
        lead = l.note(busy, 15700);
    };
    try t.expectEqual(@as(usize, 1), late);
    // After 128 cheap frames, the frames start late again, with new input.
    for (0..2 * Lead.stretch) |_| lead = l.note(2600, 15700);
    try t.expectEqual(@as(i64, 2600 * 5 / 4 + 1500), lead);
    // The lead leaves a part of the period, and is never below 2 ms.
    try t.expectEqual(@as(i64, 14700), l.note(15000, 15700));
    var quick: Lead = .{};
    try t.expectEqual(@as(i64, 2000), quick.note(100, 15700));
    // A frame longer than the period does not change it.
    try t.expectEqual(@as(i64, 2000), quick.note(40000, 15700));
}

test "kms: the structures and ioctls match drm_mode.h on a 64-bit system" {
    try t.expectEqual(@as(usize, 68), @sizeOf(ModeInfo));
    try t.expectEqual(@as(usize, 64), @sizeOf(CardRes));
    try t.expectEqual(@as(usize, 80), @sizeOf(GetConnector));
    try t.expectEqual(@as(usize, 104), @sizeOf(Crtc));
    try t.expectEqual(@as(usize, 104), @sizeOf(FbCmd2));
    // The values of libdrm's DRM_IOCTL_MODE_*.
    try t.expectEqual(@as(u32, 0xC04064A0), GETRESOURCES);
    try t.expectEqual(@as(u32, 0xC06864A1), GETCRTC);
    try t.expectEqual(@as(u32, 0xC06864A2), SETCRTC);
    try t.expectEqual(@as(u32, 0xC01464A6), GETENCODER);
    try t.expectEqual(@as(u32, 0xC05064A7), GETCONNECTOR);
    try t.expectEqual(@as(u32, 0xC00464AF), RMFB);
    try t.expectEqual(@as(u32, 0xC01864B0), PAGE_FLIP);
    try t.expectEqual(@as(u32, 0xC02064B2), CREATE_DUMB);
    try t.expectEqual(@as(u32, 0xC01064B3), MAP_DUMB);
    try t.expectEqual(@as(u32, 0xC00464B4), DESTROY_DUMB);
    try t.expectEqual(@as(u32, 0xC06864B8), ADDFB2);
}

test "kms: the names of connectors are those of /sys/class/drm" {
    var buf: [32]u8 = undefined;
    try t.expectEqualStrings("HDMI-A-1", connectorName(&buf, 11, 1));
    try t.expectEqualStrings("DSI-2", connectorName(&buf, 16, 2));
    try t.expectEqualStrings("Unknown-3", connectorName(&buf, 999, 3));
}

test "kms: the preferred mode wins, else the first" {
    var a: ModeInfo = .{ .hdisplay = 1920, .vdisplay = 1080 };
    var b: ModeInfo = .{ .hdisplay = 1280, .vdisplay = 800, .type = MODE_TYPE_PREFERRED };
    try t.expectEqual(@as(u16, 1280), pickMode(&.{ a, b }).?.hdisplay);
    b.type = 0;
    try t.expectEqual(@as(u16, 1920), pickMode(&.{ a, b }).?.hdisplay);
    a = .{};
    try t.expectEqual(@as(?ModeInfo, null), pickMode(&.{}));
}

test "kms: a buffer gets the rows of this frame and of the last" {
    var last = [_]bool{ true, true, true };
    var dm: Damage = .{ .last = &last };
    // The first two frames write each row: each buffer is new.
    try t.expect(dm.need(0, false));
    dm.frames = 2;
    last = .{ false, true, false };
    try t.expect(!dm.need(0, false));
    try t.expect(dm.need(1, false));
    try t.expect(dm.need(2, true));
}

/// The card of a connector, from `/sys/class/drm/cardN-NAME`. Null when no
/// card has a connector of that name.
pub fn cardOf(name: []const u8) ?u8 {
    var n: u8 = 0;
    while (n < 8) : (n += 1) {
        var p: [96]u8 = undefined;
        const path = std.fmt.bufPrint(&p, "/sys/class/drm/card{d}-{s}/status", .{ n, name }) catch return null;
        const fd = sys.open(path, .{ .ACCMODE = .RDONLY }) catch continue;
        _ = linux.close(fd);
        return n;
    }
    return null;
}

/// The scale of a display from its size: 160 pixels to the inch is 1,
/// as on Android, in steps of 0.5 and at least 1. A display that gives no
/// size (no EDID, a mode with no millimetres) gets 1.
pub fn autoScale(px: u32, mm: u32) f32 {
    if (px == 0 or mm == 0) return 1;
    const dpi = @as(f32, @floatFromInt(px)) * 25.4 / @as(f32, @floatFromInt(mm));
    return @max(1, @round(dpi / 160 * 2) / 2);
}

/// One connector of a card, for `ztk direct list`.
pub const Screen = struct {
    card: u8,
    name_buf: [32]u8 = undefined,
    name_len: usize = 0,
    connected: bool,
    /// The preferred mode, before any rotation, and its refresh rate.
    width: u32 = 0,
    height: u32 = 0,
    hz: u32 = 0,
    mm: [2]u32 = .{ 0, 0 },

    pub fn name(s: *const Screen) []const u8 {
        return s.name_buf[0..s.name_len];
    }
};

/// The connectors of the cards `/dev/dri/card0` to `card7`. It reads them
/// and sets no mode, so it runs while other programs draw on the cards.
pub fn screens(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Screen)) !void {
    var n: u8 = 0;
    while (n < 8) : (n += 1) {
        var path: [32]u8 = undefined;
        const p = try std.fmt.bufPrint(&path, "/dev/dri/card{d}", .{n});
        const fd = sys.open(p, .{ .ACCMODE = .RDWR, .CLOEXEC = true }) catch continue;
        defer _ = linux.close(fd);
        var res: CardRes = .{};
        if (ioctl(fd, GETRESOURCES, &res) != .SUCCESS or res.count_connectors == 0) continue;
        const conns = try gpa.alloc(u32, res.count_connectors);
        defer gpa.free(conns);
        var res2: CardRes = .{ .connector_id_ptr = @intFromPtr(conns.ptr), .count_connectors = res.count_connectors };
        if (ioctl(fd, GETRESOURCES, &res2) != .SUCCESS) continue;
        for (conns[0..@min(res2.count_connectors, res.count_connectors)]) |cid| {
            var c: GetConnector = .{ .connector_id = cid };
            if (ioctl(fd, GETCONNECTOR, &c) != .SUCCESS) continue;
            var s: Screen = .{ .card = n, .connected = c.connection == CONNECTED, .mm = .{ c.mm_width, c.mm_height } };
            s.name_len = connectorName(&s.name_buf, c.connector_type, c.connector_type_id).len;
            if (std.mem.startsWith(u8, s.name(), "Writeback")) continue;
            if (c.count_modes > 0) {
                const modes = try gpa.alloc(ModeInfo, c.count_modes);
                defer gpa.free(modes);
                var c2: GetConnector = .{ .connector_id = cid, .modes_ptr = @intFromPtr(modes.ptr), .count_modes = c.count_modes };
                if (ioctl(fd, GETCONNECTOR, &c2) == .SUCCESS) {
                    if (pickMode(modes[0..@min(c2.count_modes, c.count_modes)])) |m| {
                        s.width = m.hdisplay;
                        s.height = m.vdisplay;
                        s.hz = m.vrefresh;
                    }
                    s.mm = .{ c2.mm_width, c2.mm_height };
                }
            }
            try out.append(gpa, s);
        }
    }
}

test "kms: the scale of a display from its size" {
    // The 5-inch DSI panel of a Raspberry Pi, 720 pixels on 62 mm: 295 dpi.
    try t.expectEqual(@as(f32, 2), autoScale(720, 62));
    // A 7-inch HDMI screen of 800 pixels on 154 mm, and a 27-inch monitor.
    try t.expectEqual(@as(f32, 1), autoScale(800, 154));
    try t.expectEqual(@as(f32, 1), autoScale(2560, 597));
    // A 13-inch laptop panel of 2560 pixels on 286 mm: 227 dpi.
    try t.expectEqual(@as(f32, 1.5), autoScale(2560, 286));
    // No size.
    try t.expectEqual(@as(f32, 1), autoScale(1920, 0));
}
