//! The items of the share sheet (ztk#903) that iOS
//! (`UIActivityViewController`, `ios/share.zig`) and macOS
//! (`NSSharingServicePicker`, `macos/macshare.zig`) share: an `NSString`
//! for the text, an `NSURL` for the link, and a file `NSURL` for the
//! file, in that order. Mail puts the text in the body and attaches the
//! file. A link that `NSURL` refuses goes as text.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const objc = @import("../../sys/objc.zig");
const plat = @import("../platform.zig");
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

/// An autoreleased `NSArray` of the items.
pub fn array(items: plat.ShareItems) Id {
    const list = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
    const url_class = objc.class("NSURL").?;
    if (items.text.len > 0) objc.send(list, "addObject:", .{objc.tempString(items.text)});
    if (items.url.len > 0) {
        const s = objc.tempString(items.url);
        const u = objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, url_class, "URLWithString:", .{s});
        objc.send(list, "addObject:", .{u orelse s});
    }
    if (items.file.len > 0)
        objc.send(list, "addObject:", .{objc.call(fn (Class, Sel, Id) callconv(.c) Id, url_class, "fileURLWithPath:", .{objc.tempString(items.file)})});
    return list;
}
