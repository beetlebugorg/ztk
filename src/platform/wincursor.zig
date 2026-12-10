//! The cursors of ztk that Windows does not have (ztk#862): an open hand
//! for `grab` and a closed hand for `grabbing`. Windows has a pointing
//! hand (`IDC_HAND`) and no other hand, so with only the cursors of the
//! system `grab` looked like `pointer`, and `grabbing` like `move`.
//!
//! The pixels come from `cursor_art.zig`. A 32-bit DIB of them and a mask
//! of zeros make the cursor with `CreateIconIndirect`, as the icons of
//! the tray do, with the hot spot of the art. A cursor is made at its
//! first use for each shape and size, and kept until the backend ends.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const w32 = @import("win32.zig");
const art = @import("cursor_art.zig");
const wintray = @import("wintray.zig");

pub const Hand = art.Hand;
pub const sizeFor = art.sizeFor;

/// The cursors made so far.
pub const Cache = struct {
    const Entry = struct { hand: Hand, size: u32, cursor: w32.HCURSOR };
    list: std.ArrayListUnmanaged(Entry) = .empty,

    /// The cursor of a hand at a size, or null when Windows refuses it.
    pub fn get(c: *Cache, gpa: std.mem.Allocator, hand: Hand, size: u32) ?w32.HCURSOR {
        for (c.list.items) |e| if (e.hand == hand and e.size == size) return e.cursor;
        const d = art.draw(gpa, hand, size) catch return null;
        defer gpa.free(d.pixels);
        const icon = wintray.makeIconAt(.{ .width = d.width, .height = d.height, .pixels = d.pixels }, d.hot) orelse return null;
        const cur: w32.HCURSOR = @ptrCast(icon);
        c.list.append(gpa, .{ .hand = hand, .size = size, .cursor = cur }) catch {
            _ = w32.DestroyIcon(icon);
            return null;
        };
        return cur;
    }

    pub fn deinit(c: *Cache, gpa: std.mem.Allocator) void {
        for (c.list.items) |e| _ = w32.DestroyIcon(@ptrCast(e.cursor));
        c.list.deinit(gpa);
    }
};
