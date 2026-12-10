//! The application object of AppKit (`NSApp`), for the files of the
//! macOS backend that need it: the dialogs, the Dock, and the menus.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const objc = @import("../../sys/objc.zig");

/// `[NSApplication sharedApplication]`.
pub fn get() objc.Id {
    return objc.call(fn (objc.Class, objc.Sel) callconv(.c) objc.Id, objc.class("NSApplication").?, "sharedApplication", .{});
}
