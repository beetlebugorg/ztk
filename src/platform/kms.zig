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
const PrimeHandle = extern struct { handle: u32 = 0, flags: u32 = 0, fd: i32 = -1 };
const GemClose = extern struct { handle: u32 = 0, pad: u32 = 0 };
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
const PRIME_HANDLE_TO_FD = iowr(0x2D, @sizeOf(PrimeHandle));
const PRIME_FD_TO_HANDLE = iowr(0x2E, @sizeOf(PrimeHandle));
/// _IOW: the kernel only reads it.
const GEM_CLOSE: u32 = (1 << 30) | (@as(u32, @sizeOf(GemClose)) << 16) | ('d' << 8) | 0x09;

/// A buffer of contiguous memory from the CMA heap of the kernel, as a
/// dma-buf: a display that scans out only contiguous memory (the DSI of
/// RP1 on a Raspberry Pi 5) and the GPU can both import it, where the GPU
/// cannot import a dumb buffer of that display.
pub const cma_heap = "/dev/dma_heap/linux,cma";
const HeapAlloc = extern struct { len: u64 = 0, fd: u32 = 0, fd_flags: u32 = 0, heap_flags: u64 = 0 };
const DMA_HEAP_IOCTL_ALLOC: u32 = (3 << 30) | (@as(u32, @sizeOf(HeapAlloc)) << 16) | ('H' << 8) | 0;

/// The handle of a dma-buf on the DRM device `card`.
pub fn primeImport(card: i32, fd: i32) !u32 {
    var ph: PrimeHandle = .{ .fd = fd };
    if (ioctl(card, PRIME_FD_TO_HANDLE, &ph) != .SUCCESS) return error.ImportFailed;
    return ph.handle;
}

/// A dma-buf of `len` bytes from the CMA heap.
pub fn allocCma(len: u64) !i32 {
    const heap = sys.open(cma_heap, .{ .ACCMODE = .RDWR, .CLOEXEC = true }) catch return error.NoCmaHeap;
    defer _ = std.os.linux.close(heap);
    var a: HeapAlloc = .{ .len = len, .fd_flags = drm_cloexec | drm_rdwr };
    if (ioctl(heap, DMA_HEAP_IOCTL_ALLOC, &a) != .SUCCESS) return error.CmaAllocFailed;
    return @intCast(a.fd);
}
/// The flags of a new dma-buf descriptor: O_CLOEXEC and O_RDWR, for the GPU to write.
const drm_cloexec: u32 = 0o2000000;
const drm_rdwr: u32 = 2;

const PAGE_FLIP_EVENT: u32 = 1;
const EVENT_FLIP_COMPLETE: u32 = 2;
const MODE_TYPE_PREFERRED: u32 = 1 << 3;
const CONNECTED: u32 = 1;
/// The fourcc `XR24`: 32 bits, blue in the low byte.
const FORMAT_XRGB8888: u32 = 0x34325258;
/// Bytes R, G, B, X in memory: what the GPU draws (R8G8B8A8).
const FORMAT_XBGR8888: u32 = 0x34324258;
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

/// A buffer of the display. A dumb buffer has `map` and shows as XRGB8888
/// (`fb_id`, the CPU path). For the GPU path a buffer shows as XBGR8888
/// (`fb_gpu`); an imported dma-buf (of the CMA heap or of the GPU) has
/// `dmabuf_fd`, which the buffer owns.
const Buffer = struct { handle: u32 = 0, fb_id: u32 = 0, fb_gpu: u32 = 0, map: []u8 = &.{}, pitch: u32 = 0, dmabuf_fd: i32 = -1 };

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
        if (b.fb_gpu != 0) {
            var id = b.fb_gpu;
            _ = ioctl(fd, RMFB, &id);
        }
        if (b.fb_id != 0) {
            var id = b.fb_id;
            _ = ioctl(fd, RMFB, &id);
        }
        if (b.handle != 0 and b.dmabuf_fd >= 0) {
            var g: GemClose = .{ .handle = b.handle };
            _ = ioctl(fd, GEM_CLOSE, &g);
        } else if (b.handle != 0) {
            var d: DestroyDumb = .{ .handle = b.handle };
            _ = ioctl(fd, DESTROY_DUMB, &d);
        }
        if (b.dmabuf_fd >= 0) _ = linux.close(b.dmabuf_fd);
        b.* = .{};
    }

    /// Replaces the dumb buffers with two buffers of the CMA heap that the
    /// GPU draws into: the display shows them as XBGR8888 (bytes R, G, B, X,
    /// as the GPU draws). Each result is a new descriptor of the dma-buf that
    /// the caller owns; KMS keeps its own. After it, only `beginGpu` and
    /// `showGpu` show frames.
    pub fn cmaBuffers(k: *Kms) ![2]GpuBuffer {
        k.freeBuffers();
        const stride = std.mem.alignForward(u32, k.width * 4, 64);
        var out: [2]GpuBuffer = undefined;
        var made: usize = 0;
        errdefer for (out[0..made]) |o| {
            _ = linux.close(o.fd);
        };
        for (&k.bufs, &out) |*b, *o| {
            const fd = try allocCma(gpuBytes(stride, k.height));
            try k.importBuffer(b, fd, stride);
            const dup = linux.dup(fd);
            if (@as(isize, @bitCast(dup)) < 0) return error.ImportFailed;
            o.* = .{ .fd = @intCast(dup), .stride = stride };
            made += 1;
        }
        return out;
    }

    pub const GpuBuffer = struct { fd: i32, stride: u32 };

    /// Takes the dma-buf FD (owned by the buffer from now on) as buffer B,
    /// shown as XBGR8888.
    fn importBuffer(k: *Kms, b: *Buffer, fd: i32, stride: u32) !void {
        b.* = .{ .dmabuf_fd = fd, .pitch = stride };
        var ph: PrimeHandle = .{ .fd = fd };
        if (ioctl(k.fd, PRIME_FD_TO_HANDLE, &ph) != .SUCCESS) return error.ImportFailed;
        b.handle = ph.handle;
        try k.addGpuFb(b);
    }

    fn addGpuFb(k: *Kms, b: *Buffer) !void {
        var fb: FbCmd2 = .{ .width = k.width, .height = k.height, .pixel_format = FORMAT_XBGR8888 };
        fb.handles[0] = b.handle;
        fb.pitches[0] = b.pitch;
        if (ioctl(k.fd, ADDFB2, &fb) != .SUCCESS) return error.AddFbFailed;
        b.fb_gpu = fb.fb_id;
    }

    /// The dumb buffers of the display as dma-bufs for the GPU, shown as
    /// XBGR8888: for a display whose own buffers the GPU can import. Each
    /// result is a new descriptor that the caller owns.
    pub fn dumbGpuBuffers(k: *Kms) ![2]GpuBuffer {
        var out: [2]GpuBuffer = undefined;
        var made: usize = 0;
        errdefer for (out[0..made]) |o| {
            _ = linux.close(o.fd);
        };
        for (&k.bufs, &out) |*b, *o| {
            if (b.fb_gpu == 0) try k.addGpuFb(b);
            var ph: PrimeHandle = .{ .handle = b.handle, .flags = drm_cloexec | drm_rdwr };
            if (ioctl(k.fd, PRIME_HANDLE_TO_FD, &ph) != .SUCCESS) return error.ExportFailed;
            o.* = .{ .fd = ph.fd, .stride = b.pitch };
            made += 1;
        }
        return out;
    }

    /// Replaces the buffers with two dma-bufs of the GPU (the GPU exports,
    /// the display imports): for a display that is part of the GPU. The
    /// caller keeps its descriptors; KMS takes copies.
    pub fn importGpuBuffers(k: *Kms, bufs: [2]GpuBuffer) !void {
        k.freeBuffers();
        for (&k.bufs, bufs) |*b, g| {
            const dup = linux.dup(g.fd);
            if (@as(isize, @bitCast(dup)) < 0) return error.ImportFailed;
            try k.importBuffer(b, @intCast(dup), g.stride);
        }
    }

    /// Puts back the dumb buffers of the CPU path, after a GPU path that
    /// failed or stopped.
    pub fn cpuBuffers(k: *Kms) !void {
        // The shown buffer goes away: the next frame sets the mode again.
        k.waitFlip();
        k.mode_set = false;
        k.freeBuffers();
        for (&k.bufs) |*b| b.* = try makeBuffer(k.fd, k.width, k.height);
        k.back = 0;
        k.damage.frames = 0;
    }

    /// The bytes of a buffer for the GPU: the rows and one page more, in
    /// whole pages. The V3D of a Pi 5 needs 64 bytes past the last row of a
    /// linear image of 720x1280.
    pub fn gpuBytes(stride: u32, height: u32) u64 {
        return std.mem.alignForward(u64, @as(u64, stride) * height + 4096, 4096);
    }

    /// The buffer that the next frame of the GPU draws into: it waits for the
    /// flip of the last frame, as `present` does.
    pub fn beginGpu(k: *Kms) u32 {
        const w0 = nowUs();
        k.waitFlip();
        k.waited_us = nowUs() - w0;
        return k.back;
    }

    /// Shows the buffer of `beginGpu` after the GPU drew it.
    pub fn showGpu(k: *Kms, input_us: i64) !void {
        try k.show(k.bufs[k.back].fb_gpu);
        if (k.flip_pending) k.pending_input_us = input_us;
        k.back ^= 1;
    }

    /// The size of the buffers: the panel, not turned.
    pub fn panelSize(k: *const Kms) [2]u32 {
        return .{ k.width, k.height };
    }

    fn freeBuffers(k: *Kms) void {
        for (&k.bufs) |*b| destroyBuffer(k.fd, b);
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
    try t.expectEqual(@as(u32, 0xC00C642D), PRIME_HANDLE_TO_FD);
    try t.expectEqual(@as(u32, 0xC00C642E), PRIME_FD_TO_HANDLE);
    try t.expectEqual(@as(u32, 0x40086409), GEM_CLOSE);
    try t.expectEqual(@as(u32, 0xC0184800), DMA_HEAP_IOCTL_ALLOC);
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
