//! The share sheet of Windows for `ztk::share::sheet` (ztk#1005): the
//! `DataTransferManager` of WinRT for a desktop window.
//!
//! `show` gets the manager of the window through
//! `IDataTransferManagerInterop::GetForWindow`, adds handlers of the
//! events `DataRequested` and `TargetApplicationChosen`, and calls
//! `ShowShareUIForWindow`. Windows then asks for the data: the handler
//! of `DataRequested` fills the `DataPackage` with the title, the text,
//! the link (`IDataPackage2::SetWebLink`), and the file
//! (`SetStorageItemsReadOnly`, with an `IIterable` of this file), and
//! adds a handler of `ShareCanceled` (`IDataPackage4`, Windows 10 1809
//! and later). A pick of an app ends the sheet with `done` and the name
//! of the app; a close ends it with `cancelled`. Before 1809 a close
//! gives no event, and the sheet stays open for the core.
//!
//! The file is a `StorageFile` of `GetFileFromPathAsync`. `show` waits
//! for it, up to 5 s, before the sheet shows, since the handler of
//! `DataRequested` must answer at once.
//!
//! The handlers, the iterable, and its iterator are static objects: one
//! sheet is open at a time, as the core allows one. Their counts of
//! references stay 1.
//!
//! The slots and the IDs follow `windows.applicationmodel.datatransfer.h`,
//! `windows.storage.h`, `windows.foundation.h`, `asyncinfo.h`, and
//! `ShObjIdl_core.h` of the Windows SDK 10.0.26100.0. combase.dll comes
//! with LoadLibrary, so a system with no WinRT gets no sheet.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const com = @import("../sys/com.zig");
const plat = @import("platform.zig");
const GUID = com.GUID;
const HRESULT = com.HRESULT;
const call = com.call;

const IID_IUnknown = GUID.parse("00000000-0000-0000-c000-000000000046");
const IID_IInspectable = GUID.parse("af86e2e0-b12d-4c6a-9c5a-d7aa65101e90");
const IID_IAgileObject = GUID.parse("94ea2b94-e9cc-49e0-c0ff-ee64ca8f5b90");
const IID_IAsyncInfo = GUID.parse("00000036-0000-0000-c000-000000000046");
const IID_IDataTransferManagerInterop = GUID.parse("3a3dcd6c-3eab-43dc-bcde-45671ce800c8");
const IID_IDataTransferManager = GUID.parse("a5caee9b-8708-49d1-8d36-67d25a8da00c");
const IID_IDataPackage2 = GUID.parse("041c1fe9-2409-45e1-a538-4c53eeee04a7");
const IID_IDataPackage4 = GUID.parse("13a24ec8-9382-536f-852a-3045e1b29a3b");
const IID_IStorageFileStatics = GUID.parse("5984c710-daf2-43c8-8bb4-a4d3eacfd03f");
const IID_IStorageItem = GUID.parse("4207a996-ca2f-42f7-bde8-8b10457a7f30");
const IID_IUriRuntimeClassFactory = GUID.parse("44a9796f-723e-4fdf-a218-033e75b0c084");
/// TypedEventHandler<DataTransferManager, DataRequestedEventArgs>
const IID_DataRequestedHandler = GUID.parse("ec6f9cc8-46d0-5e0e-b4d2-7d7773ae37a0");
/// TypedEventHandler<DataTransferManager, TargetApplicationChosenEventArgs>
const IID_ChosenHandler = GUID.parse("c4ac1ba2-7851-5a44-bc8d-3d7c713f1f41");
/// TypedEventHandler<DataPackage, IInspectable>
const IID_CanceledHandler = GUID.parse("c156b0c3-1cbc-5ca4-901c-62c5a8ca5cb5");
const IID_IIterable_IStorageItem = GUID.parse("bb8b8418-65d1-544b-b083-6d172f568c73");
const IID_IIterator_IStorageItem = GUID.parse("05b487c2-3830-5d3c-98da-25fa11542dbd");

const E_NOINTERFACE: HRESULT = @bitCast(@as(u32, 0x80004002));
const E_BOUNDS: HRESULT = @bitCast(@as(u32, 0x8000000B));
const E_POINTER: HRESULT = @bitCast(@as(u32, 0x80004003));

const slot = struct {
    // IDataTransferManagerInterop (IUnknown)
    const get_for_window = 3;
    const show_share_ui_for_window = 4;
    // IDataTransferManager
    const add_data_requested = 6;
    const remove_data_requested = 7;
    const add_target_application_chosen = 8;
    const remove_target_application_chosen = 9;
    // IDataRequestedEventArgs
    const get_request = 6;
    // IDataRequest
    const get_data = 6;
    // IDataPackage
    const get_properties = 7;
    const set_text = 16;
    const set_storage_items_read_only = 22;
    // IDataPackage2
    const set_web_link = 7;
    // IDataPackage4
    const add_share_canceled = 6;
    const remove_share_canceled = 7;
    // IDataPackagePropertySet
    const put_title = 7;
    // ITargetApplicationChosenEventArgs
    const get_application_name = 6;
    // IStorageFileStatics
    const get_file_from_path_async = 6;
    // IAsyncOperation<StorageFile>
    const get_results = 8;
    // IAsyncInfo
    const get_status = 7;
    const close = 10;
    // IUriRuntimeClassFactory
    const create_uri = 6;
};

const HSTRING = ?*opaque {};
const Token = extern struct { value: i64 = 0 };

/// The functions of combase.dll.
const Combase = struct {
    create: *const fn (src: [*]const u16, len: u32, out: *HSTRING) callconv(.winapi) HRESULT,
    delete: *const fn (s: HSTRING) callconv(.winapi) HRESULT,
    raw: *const fn (s: HSTRING, len: ?*u32) callconv(.winapi) ?[*]const u16,
    factory: *const fn (class: HSTRING, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT,
};

extern "kernel32" fn LoadLibraryExW(name: [*:0]const u16, file: ?*anyopaque, flags: u32) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn GetProcAddress(module: *anyopaque, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "kernel32" fn Sleep(ms: u32) callconv(.winapi) void;

var combase_fns: ?Combase = null;
var combase_tried = false;

fn combase() ?Combase {
    if (combase_tried) return combase_fns;
    combase_tried = true;
    // LOAD_LIBRARY_SEARCH_SYSTEM32
    const lib = LoadLibraryExW(std.unicode.utf8ToUtf16LeStringLiteral("combase.dll"), null, 0x800) orelse return null;
    combase_fns = .{
        .create = @ptrCast(@alignCast(GetProcAddress(lib, "WindowsCreateString") orelse return null)),
        .delete = @ptrCast(@alignCast(GetProcAddress(lib, "WindowsDeleteString") orelse return null)),
        .raw = @ptrCast(@alignCast(GetProcAddress(lib, "WindowsGetStringRawBuffer") orelse return null)),
        .factory = @ptrCast(@alignCast(GetProcAddress(lib, "RoGetActivationFactory") orelse return null)),
    };
    return combase_fns;
}

/// An HSTRING of UTF-8 text, or null for a failure. `slash` turns `/`
/// into `\`, for a path of the host.
fn hstring(cb: Combase, text: []const u8, slash: bool) ?HSTRING {
    var buf: [4096]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&buf, text) catch return null;
    if (slash) for (buf[0..n]) |*c| {
        if (c.* == '/') c.* = '\\';
    };
    var s: HSTRING = null;
    if (cb.create(&buf, @intCast(n), &s) < 0) return null;
    return s;
}

fn activationFactory(cb: Combase, comptime class: []const u8, iid: *const GUID) ?*anyopaque {
    const name = hstring(cb, class, false) orelse return null;
    defer _ = cb.delete(name);
    var f: ?*anyopaque = null;
    if (cb.factory(name, iid, &f) < 0) return null;
    return f;
}

fn query(obj: *anyopaque, iid: *const GUID) ?*anyopaque {
    var out: ?*anyopaque = null;
    if (call(HRESULT, obj, 0, .{ iid, &out }) < 0) return null;
    return out;
}

// ---- The static COM objects ----

/// An event handler: IUnknown and `Invoke(sender, args)`.
const Handler = extern struct {
    vt: *const VTable,
    iid: *const GUID,
    on: *const fn (sender: ?*anyopaque, args: ?*anyopaque) callconv(.c) void,

    const VTable = extern struct {
        query: *const fn (*Handler, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT,
        add_ref: *const fn (*Handler) callconv(.winapi) u32,
        release: *const fn (*Handler) callconv(.winapi) u32,
        invoke: *const fn (*Handler, ?*anyopaque, ?*anyopaque) callconv(.winapi) HRESULT,
    };
    const vtable: VTable = .{ .query = hQuery, .add_ref = oneH, .release = oneH, .invoke = hInvoke };

    fn hQuery(h: *Handler, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
        if (eql(iid, &IID_IUnknown) or eql(iid, &IID_IAgileObject) or eql(iid, h.iid)) {
            out.* = h;
            return 0;
        }
        out.* = null;
        return E_NOINTERFACE;
    }
    fn hInvoke(h: *Handler, sender: ?*anyopaque, args: ?*anyopaque) callconv(.winapi) HRESULT {
        h.on(sender, args);
        return 0;
    }
};

fn oneH(_: *Handler) callconv(.winapi) u32 {
    return 1;
}
fn oneI(_: *Items) callconv(.winapi) u32 {
    return 1;
}
fn oneT(_: *Iter) callconv(.winapi) u32 {
    return 1;
}

fn eql(a: *const GUID, b: *const GUID) bool {
    return std.mem.eql(u8, std.mem.asBytes(a), std.mem.asBytes(b));
}

var requested_handler: Handler = .{ .vt = &Handler.vtable, .iid = &IID_DataRequestedHandler, .on = onDataRequested };
var chosen_handler: Handler = .{ .vt = &Handler.vtable, .iid = &IID_ChosenHandler, .on = onChosen };
var canceled_handler: Handler = .{ .vt = &Handler.vtable, .iid = &IID_CanceledHandler, .on = onCanceled };

/// The IInspectable methods of the iterable and the iterator.
fn getIids(_: *anyopaque, count: *u32, iids: *?[*]GUID) callconv(.winapi) HRESULT {
    count.* = 0;
    iids.* = null;
    return 0;
}
fn getRuntimeClassName(_: *anyopaque, name: *HSTRING) callconv(.winapi) HRESULT {
    name.* = null;
    return 0;
}
fn getTrustLevel(_: *anyopaque, level: *i32) callconv(.winapi) HRESULT {
    level.* = 0; // BaseTrust
    return 0;
}

/// An `IIterable<IStorageItem>` of one item: the file of the sheet.
pub const Items = extern struct {
    vt: *const VTable,
    item: ?*anyopaque = null,

    const VTable = extern struct {
        query: *const fn (*Items, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT,
        add_ref: *const fn (*Items) callconv(.winapi) u32,
        release: *const fn (*Items) callconv(.winapi) u32,
        get_iids: *const fn (*anyopaque, *u32, *?[*]GUID) callconv(.winapi) HRESULT,
        get_runtime_class_name: *const fn (*anyopaque, *HSTRING) callconv(.winapi) HRESULT,
        get_trust_level: *const fn (*anyopaque, *i32) callconv(.winapi) HRESULT,
        first: *const fn (*Items, *?*Iter) callconv(.winapi) HRESULT,
    };
    const vtable: VTable = .{ .query = iQuery, .add_ref = oneI, .release = oneI, .get_iids = getIids, .get_runtime_class_name = getRuntimeClassName, .get_trust_level = getTrustLevel, .first = first };

    fn iQuery(s: *Items, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
        if (eql(iid, &IID_IUnknown) or eql(iid, &IID_IInspectable) or eql(iid, &IID_IAgileObject) or eql(iid, &IID_IIterable_IStorageItem)) {
            out.* = s;
            return 0;
        }
        out.* = null;
        return E_NOINTERFACE;
    }
    fn first(s: *Items, out: *?*Iter) callconv(.winapi) HRESULT {
        iter.items = s;
        iter.at = 0;
        out.* = &iter;
        return 0;
    }
};

/// The `IIterator<IStorageItem>` of `Items`.
pub const Iter = extern struct {
    vt: *const VTable,
    items: *Items,
    at: u32 = 0,

    const VTable = extern struct {
        query: *const fn (*Iter, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT,
        add_ref: *const fn (*Iter) callconv(.winapi) u32,
        release: *const fn (*Iter) callconv(.winapi) u32,
        get_iids: *const fn (*anyopaque, *u32, *?[*]GUID) callconv(.winapi) HRESULT,
        get_runtime_class_name: *const fn (*anyopaque, *HSTRING) callconv(.winapi) HRESULT,
        get_trust_level: *const fn (*anyopaque, *i32) callconv(.winapi) HRESULT,
        get_current: *const fn (*Iter, *?*anyopaque) callconv(.winapi) HRESULT,
        get_has_current: *const fn (*Iter, *u8) callconv(.winapi) HRESULT,
        move_next: *const fn (*Iter, *u8) callconv(.winapi) HRESULT,
        get_many: *const fn (*Iter, u32, ?[*]?*anyopaque, *u32) callconv(.winapi) HRESULT,
    };
    const vtable: VTable = .{ .query = tQuery, .add_ref = oneT, .release = oneT, .get_iids = getIids, .get_runtime_class_name = getRuntimeClassName, .get_trust_level = getTrustLevel, .get_current = current, .get_has_current = hasCurrent, .move_next = moveNext, .get_many = getMany };

    fn count(t: *Iter) u32 {
        return @intFromBool(t.items.item != null);
    }
    fn tQuery(t: *Iter, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
        if (eql(iid, &IID_IUnknown) or eql(iid, &IID_IInspectable) or eql(iid, &IID_IAgileObject) or eql(iid, &IID_IIterator_IStorageItem)) {
            out.* = t;
            return 0;
        }
        out.* = null;
        return E_NOINTERFACE;
    }
    fn current(t: *Iter, out: *?*anyopaque) callconv(.winapi) HRESULT {
        if (t.at >= t.count()) {
            out.* = null;
            return E_BOUNDS;
        }
        const item = t.items.item.?;
        _ = call(u32, item, 1, .{});
        out.* = item;
        return 0;
    }
    fn hasCurrent(t: *Iter, out: *u8) callconv(.winapi) HRESULT {
        out.* = @intFromBool(t.at < t.count());
        return 0;
    }
    fn moveNext(t: *Iter, out: *u8) callconv(.winapi) HRESULT {
        if (t.at < t.count()) t.at += 1;
        out.* = @intFromBool(t.at < t.count());
        return 0;
    }
    fn getMany(t: *Iter, cap: u32, out: ?[*]?*anyopaque, got: *u32) callconv(.winapi) HRESULT {
        got.* = 0;
        const o = out orelse return if (cap == 0) 0 else E_POINTER;
        while (got.* < cap and t.at < t.count()) : (t.at += 1) {
            const item = t.items.item.?;
            _ = call(u32, item, 1, .{});
            o[got.*] = item;
            got.* += 1;
        }
        return 0;
    }
};

var items: Items = .{ .vt = &Items.vtable };
var iter: Iter = .{ .vt = &Iter.vtable, .items = &items };

// ---- The sheet ----

/// The end of the sheet: the name of the app, or null for a close.
pub const OnEnd = *const fn (data: *anyopaque, app: ?[]const u8) void;

const Open = struct {
    manager: *anyopaque,
    requested: Token = .{},
    chosen: Token = .{},
    package: ?*anyopaque = null,
    canceled: Token = .{},
    data: *anyopaque,
    on_end: OnEnd,
    text: []u8,
    url: []u8,
    title: []u8,
    gpa: std.mem.Allocator,
};

var open: ?Open = null;
/// The name of the app of the last end, for `OnEnd`.
var app_name: [256]u8 = undefined;

/// Shows the share sheet of `hwnd`. `.failed` when a sheet is open, when
/// the system has no share sheet, or when the file cannot be read.
pub fn show(gpa: std.mem.Allocator, hwnd: *anyopaque, it: plat.ShareItems, data: *anyopaque, on_end: OnEnd) plat.ShareResult {
    if (open != null) return .failed;
    const cb = combase() orelse return .failed;
    // The file of the last sheet: the target may read it after the end.
    if (items.item) |old| com.release(old);
    items.item = null;
    if (it.file.len > 0) items.item = storageItem(cb, it.file) orelse return .failed;

    const interop = activationFactory(cb, "Windows.ApplicationModel.DataTransfer.DataTransferManager", &IID_IDataTransferManagerInterop) orelse return .failed;
    defer com.release(interop);
    var mgr: ?*anyopaque = null;
    if (call(HRESULT, interop, slot.get_for_window, .{ hwnd, &IID_IDataTransferManager, &mgr }) < 0) return .failed;
    const manager = mgr orelse return .failed;

    const title = if (it.text.len > 0) it.text else if (it.url.len > 0) it.url else std.fs.path.basenamePosix(it.file);
    const text = gpa.dupe(u8, it.text) catch return failOpen(manager);
    const url = gpa.dupe(u8, it.url) catch {
        gpa.free(text);
        return failOpen(manager);
    };
    const name = gpa.dupe(u8, title[0..@min(title.len, 200)]) catch {
        gpa.free(text);
        gpa.free(url);
        return failOpen(manager);
    };
    open = .{ .manager = manager, .data = data, .on_end = on_end, .gpa = gpa, .text = text, .url = url, .title = name };
    const o = &open.?;
    if (call(HRESULT, manager, slot.add_data_requested, .{ &requested_handler, &o.requested }) < 0 or
        call(HRESULT, manager, slot.add_target_application_chosen, .{ &chosen_handler, &o.chosen }) < 0)
    {
        finish(null, false);
        return .failed;
    }
    if (call(HRESULT, interop, slot.show_share_ui_for_window, .{hwnd}) < 0) {
        finish(null, false);
        return .failed;
    }
    return .ok;
}

fn failOpen(manager: *anyopaque) plat.ShareResult {
    com.release(manager);
    return .failed;
}

/// Removes the handlers, frees the copies, and, with `report`, calls the
/// end with the name of the app.
fn finish(app: ?[]const u8, report: bool) void {
    const o = open orelse return;
    open = null;
    _ = call(HRESULT, o.manager, slot.remove_data_requested, .{o.requested});
    _ = call(HRESULT, o.manager, slot.remove_target_application_chosen, .{o.chosen});
    com.release(o.manager);
    if (o.package) |p| {
        _ = call(HRESULT, p, slot.remove_share_canceled, .{o.canceled});
        com.release(p);
    }
    o.gpa.free(o.text);
    o.gpa.free(o.url);
    o.gpa.free(o.title);
    if (report) o.on_end(o.data, app);
}

/// The `IStorageItem` of a file, or null when it cannot be read.
fn storageItem(cb: Combase, path: []const u8) ?*anyopaque {
    const statics = activationFactory(cb, "Windows.Storage.StorageFile", &IID_IStorageFileStatics) orelse return null;
    defer com.release(statics);
    const p = hstring(cb, path, true) orelse return null;
    defer _ = cb.delete(p);
    var op: ?*anyopaque = null;
    if (call(HRESULT, statics, slot.get_file_from_path_async, .{ p, &op }) < 0) return null;
    const operation = op orelse return null;
    defer com.release(operation);
    const info = query(operation, &IID_IAsyncInfo) orelse return null;
    defer com.release(info);
    // The operation runs on a thread of the pool: a wait here needs no
    // messages. 0 is Started, 1 Completed.
    var status: i32 = 0;
    var waited: u32 = 0;
    while (true) : (waited += 5) {
        if (call(HRESULT, info, slot.get_status, .{&status}) < 0) return null;
        if (status != 0 or waited >= 5000) break;
        Sleep(5);
    }
    if (status != 1) return null;
    var file: ?*anyopaque = null;
    if (call(HRESULT, operation, slot.get_results, .{&file}) < 0) return null;
    const f = file orelse return null;
    defer com.release(f);
    _ = call(HRESULT, info, slot.close, .{});
    return query(f, &IID_IStorageItem);
}

fn onDataRequested(_: ?*anyopaque, args: ?*anyopaque) callconv(.c) void {
    if (open == null) return;
    const cb = combase() orelse return;
    const a = args orelse return;
    var req: ?*anyopaque = null;
    if (call(HRESULT, a, slot.get_request, .{&req}) < 0) return;
    const request = req orelse return;
    defer com.release(request);
    var pkg: ?*anyopaque = null;
    if (call(HRESULT, request, slot.get_data, .{&pkg}) < 0) return;
    const package = pkg orelse return;
    defer com.release(package);
    fill(cb, package);
}

/// Puts the items of the open sheet into the package of the request.
fn fill(cb: Combase, package: *anyopaque) void {
    const o = &open.?;
    // A package with no title cannot be shared.
    var props: ?*anyopaque = null;
    if (call(HRESULT, package, slot.get_properties, .{&props}) >= 0) if (props) |ps| {
        defer com.release(ps);
        if (hstring(cb, o.title, false)) |t| {
            _ = call(HRESULT, ps, slot.put_title, .{t});
            _ = cb.delete(t);
        }
    };
    if (o.text.len > 0) if (hstring(cb, o.text, false)) |t| {
        _ = call(HRESULT, package, slot.set_text, .{t});
        _ = cb.delete(t);
    };
    if (o.url.len > 0) link: {
        const factory = activationFactory(cb, "Windows.Foundation.Uri", &IID_IUriRuntimeClassFactory) orelse break :link;
        defer com.release(factory);
        const u = hstring(cb, o.url, false) orelse break :link;
        defer _ = cb.delete(u);
        var uri: ?*anyopaque = null;
        if (call(HRESULT, factory, slot.create_uri, .{ u, &uri }) < 0) break :link;
        const ur = uri orelse break :link;
        defer com.release(ur);
        const p2 = query(package, &IID_IDataPackage2) orelse break :link;
        defer com.release(p2);
        _ = call(HRESULT, p2, slot.set_web_link, .{ur});
    }
    if (items.item != null) _ = call(HRESULT, package, slot.set_storage_items_read_only, .{&items});
    // A close of the sheet, on Windows 10 1809 and later.
    if (o.package == null) if (query(package, &IID_IDataPackage4)) |p4| {
        if (call(HRESULT, p4, slot.add_share_canceled, .{ &canceled_handler, &o.canceled }) >= 0) {
            o.package = p4;
        } else com.release(p4);
    };
}

fn onChosen(_: ?*anyopaque, args: ?*anyopaque) callconv(.c) void {
    if (open == null) return;
    const cb = combase() orelse return finish("", true);
    var name: HSTRING = null;
    const a = args orelse return finish("", true);
    if (call(HRESULT, a, slot.get_application_name, .{&name}) < 0) return finish("", true);
    defer _ = cb.delete(name);
    var len: u32 = 0;
    const raw = cb.raw(name, &len) orelse return finish("", true);
    const n = std.unicode.utf16LeToUtf8(&app_name, raw[0..@min(len, app_name.len / 3)]) catch 0;
    finish(app_name[0..n], true);
}

fn onCanceled(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    finish(null, true);
}

test "winshare: the iterable gives its one item, then the end" {
    var fake_vt = [_]*const anyopaque{ @ptrCast(&Handler.hQuery), @ptrCast(&oneH), @ptrCast(&oneH) };
    var fake: extern struct { vt: *[3]*const anyopaque } = .{ .vt = &fake_vt };
    items.item = @ptrCast(&fake);
    defer items.item = null;
    var it_out: ?*Iter = null;
    try std.testing.expectEqual(@as(HRESULT, 0), Items.first(&items, &it_out));
    const t = it_out.?;
    var has: u8 = 0;
    _ = Iter.hasCurrent(t, &has);
    try std.testing.expectEqual(@as(u8, 1), has);
    var cur: ?*anyopaque = null;
    try std.testing.expectEqual(@as(HRESULT, 0), Iter.current(t, &cur));
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&fake)), cur);
    _ = Iter.moveNext(t, &has);
    try std.testing.expectEqual(@as(u8, 0), has);
    try std.testing.expectEqual(E_BOUNDS, Iter.current(t, &cur));
    // GetMany from the start gives the one item.
    _ = Items.first(&items, &it_out);
    var many: [4]?*anyopaque = .{ null, null, null, null };
    var got: u32 = 0;
    _ = Iter.getMany(t, 4, &many, &got);
    try std.testing.expectEqual(@as(u32, 1), got);
}

test "winshare: a handler answers its own IID and IAgileObject" {
    var out: ?*anyopaque = null;
    try std.testing.expectEqual(@as(HRESULT, 0), Handler.hQuery(&chosen_handler, &IID_ChosenHandler, &out));
    try std.testing.expectEqual(@as(HRESULT, 0), Handler.hQuery(&chosen_handler, &IID_IAgileObject, &out));
    try std.testing.expectEqual(E_NOINTERFACE, Handler.hQuery(&chosen_handler, &IID_CanceledHandler, &out));
}
