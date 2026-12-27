//! The photos that a paint of a canvas drew, for the retained paint
//! (`Retained` in canvas.zig). The paint notes the name of each photo
//! that it looks up, with the serial and the version of the photo, or 0
//! for a name with no photo. `same` is true while each name still gives
//! the same photo with the same pixels. A frame with no change of any
//! image compares one number. After a change it goes one time through the
//! photos of the app, so a change of a photo that the canvas does not
//! show paints nothing again (ztk#2615).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const image = @import("../image.zig");

pub const PhotoUse = struct {
    /// By the hash of the key of the name.
    seen: std.AutoHashMapUnmanaged(u64, Mark) = .empty,
    /// The count of the names in `seen` with a photo.
    found: usize = 0,
    /// `Registry.generation` when the marks were last right.
    generation: u32 = 0,

    const Mark = struct { serial: u32, version: u32 };

    pub fn deinit(u: *PhotoUse, gpa: std.mem.Allocator) void {
        u.seen.deinit(gpa);
    }

    /// Forgets the marks, as a paint starts.
    pub fn start(u: *PhotoUse, reg: *const image.Registry) void {
        u.seen.clearRetainingCapacity();
        u.found = 0;
        u.generation = reg.generation;
    }

    /// Notes that the paint looked up `name` and got `ph`.
    pub fn note(u: *PhotoUse, gpa: std.mem.Allocator, name: []const u8, ph: ?*const image.Photo) !void {
        if (name.len == 0) return;
        const slot = try u.seen.getOrPut(gpa, hash(name));
        if (slot.found_existing) return;
        slot.value_ptr.* = if (ph) |p| .{ .serial = p.serial, .version = p.version } else .{ .serial = 0, .version = 0 };
        if (ph != null) u.found += 1;
    }

    /// True when a paint now draws the same photos.
    pub fn same(u: *PhotoUse, reg: *const image.Registry) bool {
        if (u.generation == reg.generation) return true;
        if (u.seen.count() > 0) {
            var left = u.found;
            for (reg.list.items) |p| {
                const m = u.seen.get(hash(p.name)) orelse continue;
                if (m.serial != p.serial or m.version != p.version) return false;
                left -= 1;
            }
            if (left != 0) return false;
        }
        u.generation = reg.generation;
        return true;
    }

    fn hash(name: []const u8) u64 {
        return std.hash.Wyhash.hash(0, image.key(name));
    }
};
