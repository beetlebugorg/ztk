//! The UI Automation provider of the Win32 backend (ztk#320): the tree
//! that Narrator, NVDA, and other tools of Windows read.
//!
//! ztk draws its own widgets in one window, so the system sees one empty
//! pane. On `WM_GETOBJECT` with `UiaRootObjectId`, the window procedure
//! gives UI Automation a provider for the window. The core gives the
//! backend a function (`AccessTree`) that lists the accessible nodes of a
//! window: the window first, then each widget with a role.
//!
//! A `Provider` is one COM object for one node. It has the window handle,
//! the tree function, and the id of its node, and no copy of the tree:
//! each method lists the nodes again and finds its node by the id, so a
//! provider that a client keeps is right after the widgets change. A
//! node that is gone gives `UIA_E_ELEMENTNOTAVAILABLE`. The object has
//! three interfaces, each with its own table:
//!
//! - `IRawElementProviderSimple`: the control type, the name, the
//!   description (`FullDescription`), the automation id (the hash of the widget path as text), and the states
//!   enabled and focused. The provider of the window names the host
//!   provider of the handle, which has the title and the frame.
//! - `IRawElementProviderFragment`: the parent, the siblings, and the
//!   children; the runtime id (`UiaAppendRuntimeId` and the two halves of
//!   the id); and the rectangle in pixels of the screen.
//! - `IRawElementProviderFragmentRoot`, for the window only: the node at
//!   a point, and the node with the focus.
//!
//! A button and a radio button have the pattern `Invoke`, and a check
//! box has `Toggle` with its state. Both do the main action of the node:
//! the provider posts `act_msg` with the id to the window, and the window
//! procedure calls the `act` function of the core after the call of the
//! tool returned, so a script that opens a dialog does not block the
//! tool. `focusChanged` raises the focus event of UI Automation for a
//! node while a client listens: Narrator follows the focus with it.
//!
//! An entry, a combobox, and a spinbox have the pattern `Value`: the
//! text of the widget from the `value` function of the core, and a new
//! text through `set_value`. A password field (an entry with `-show`)
//! has the property `IsPassword` and an empty value.
//!
//! Not here yet: the patterns `RangeValue` and `Text`, the events of a
//! changed name or state, and the items of a list.
//!
//! The interfaces, the ids, and the structures follow
//! `UIAutomationCore.h` and `UIAutomationClient.h` of the Windows SDK
//! 10.0.26100.0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const w32 = @import("win32.zig");
const plat = @import("platform.zig");
const com = @import("../sys/com.zig");

const GUID = com.GUID;
const HRESULT = com.HRESULT;

const S_OK: HRESULT = 0;
const E_NOINTERFACE: HRESULT = @bitCast(@as(u32, 0x80004002));
const E_OUTOFMEMORY: HRESULT = @bitCast(@as(u32, 0x8007000E));
const UIA_E_ELEMENTNOTAVAILABLE: HRESULT = @bitCast(@as(u32, 0x80040201));
const UIA_E_ELEMENTNOTENABLED: HRESULT = @bitCast(@as(u32, 0x80040200));
const E_INVALIDARG: HRESULT = @bitCast(@as(u32, 0x80070057));

const IID_IUnknown = GUID.parse("00000000-0000-0000-c000-000000000046");
const IID_Simple = GUID.parse("d6dd68d1-86fd-4332-8666-9abedea2d24c");
const IID_Fragment = GUID.parse("f7063da8-8359-439c-9297-bbc5299a7d87");
const IID_FragmentRoot = GUID.parse("620ce2a5-ab8f-40a9-86cb-de3c75599b58");
const IID_Invoke = GUID.parse("54fcb24b-e18e-47a2-b4d3-eccbe77599a2");
const IID_Toggle = GUID.parse("56d00bd0-c4f4-433c-a836-1a52a57e0892");
const IID_Value = GUID.parse("c7935180-6fb3-4201-b174-7df73adbf64a");

pub const pattern = struct {
    pub const invoke: i32 = 10000;
    pub const toggle: i32 = 10015;
    pub const value: i32 = 10002;
};
const focus_changed_event: i32 = 20005;

/// The message that a provider posts to its window for the action of a
/// node. The lParam is the id of the node.
pub const act_msg: u32 = w32.WM_APP + 2;

extern "uiautomationcore" fn UiaRaiseAutomationEvent(provider: *anyopaque, event: i32) callconv(.winapi) HRESULT;
extern "uiautomationcore" fn UiaClientsAreListening() callconv(.winapi) i32;

/// The lParam of `WM_GETOBJECT` that asks for the UI Automation provider.
pub const root_object_id: w32.LPARAM = -25;
pub const WM_GETOBJECT: u32 = 0x003D;

const provider_options_server_side: i32 = 0x2;
const append_runtime_id: i32 = 3;

pub const prop = struct {
    pub const control_type: i32 = 30003;
    pub const name: i32 = 30005;
    pub const has_keyboard_focus: i32 = 30008;
    pub const is_keyboard_focusable: i32 = 30009;
    pub const is_enabled: i32 = 30010;
    pub const automation_id: i32 = 30011;
    pub const is_control_element: i32 = 30016;
    pub const is_content_element: i32 = 30017;
    pub const is_password: i32 = 30019;
    pub const value: i32 = 30045;
    pub const value_is_read_only: i32 = 30046;
    pub const live_setting: i32 = 30135;
    /// `UIA_FullDescriptionPropertyId`, Windows 10 1703 and later.
    pub const full_description: i32 = 30159;
};

const VT_EMPTY: u16 = 0;
const VT_I4: u16 = 3;
const VT_BSTR: u16 = 8;
const VT_BOOL: u16 = 11;

/// A VARIANT: 24 bytes on a 64-bit system.
pub const VARIANT = extern struct {
    vt: u16 = VT_EMPTY,
    reserved: [3]u16 = @splat(0),
    val: extern union { int: i32, boolean: i16, bstr: ?[*:0]u16, two: [2]usize } = .{ .two = .{ 0, 0 } },
};

pub const UiaRect = extern struct { left: f64 = 0, top: f64 = 0, width: f64 = 0, height: f64 = 0 };

extern "uiautomationcore" fn UiaReturnRawElementProvider(hwnd: ?w32.HWND, wp: w32.WPARAM, lp: w32.LPARAM, provider: ?*anyopaque) callconv(.winapi) w32.LRESULT;
extern "uiautomationcore" fn UiaHostProviderFromHwnd(hwnd: w32.HWND, out: *?*anyopaque) callconv(.winapi) HRESULT;
extern "oleaut32" fn SysAllocStringLen(text: ?[*]const u16, len: u32) callconv(.winapi) ?[*:0]u16;
extern "oleaut32" fn SysFreeString(text: ?[*:0]u16) callconv(.winapi) void;
extern "kernel32" fn GetModuleHandleW(name: [*:0]const u16) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn GetProcAddress(module: *anyopaque, name: [*:0]const u8) callconv(.winapi) ?*const anyopaque;
extern "oleaut32" fn SafeArrayCreateVector(vt: u16, low: i32, count: u32) callconv(.winapi) ?*anyopaque;
extern "oleaut32" fn SafeArrayPutElement(array: *anyopaque, index: *const i32, value: *const anyopaque) callconv(.winapi) HRESULT;

/// The control type of UI Automation for a role of a widget class.
pub fn controlType(role: []const u8) i32 {
    const map = [_]struct { role: []const u8, id: i32 }{
        .{ .role = "button", .id = 50000 },
        .{ .role = "check box", .id = 50002 },
        .{ .role = "combo box", .id = 50003 },
        .{ .role = "text field", .id = 50004 },
        .{ .role = "listbox", .id = 50008 },
        .{ .role = "menu", .id = 50009 },
        .{ .role = "progress bar", .id = 50012 },
        .{ .role = "radio button", .id = 50013 },
        .{ .role = "scroll bar", .id = 50014 },
        .{ .role = "slider", .id = 50015 },
        .{ .role = "spin button", .id = 50016 },
        .{ .role = "tablist", .id = 50018 },
        .{ .role = "label", .id = 50020 },
        .{ .role = "tree", .id = 50023 },
        .{ .role = "group", .id = 50026 },
        .{ .role = "text area", .id = 50030 },
        .{ .role = "terminal", .id = 50030 },
        .{ .role = "window", .id = 50032 },
        .{ .role = "canvas", .id = 50033 },
        .{ .role = "separator", .id = 50038 },
    };
    for (map) |m| if (std.mem.eql(u8, m.role, role)) return m.id;
    // Custom.
    return 50025;
}

/// True for a role that takes the keyboard focus.
fn focusable(role: []const u8) bool {
    for ([_][]const u8{ "label", "group", "separator", "window", "progress bar" }) |r| {
        if (std.mem.eql(u8, r, role)) return false;
    }
    return true;
}

const SimpleVtbl = extern struct {
    QueryInterface: *const fn (*Simple, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT = simpleQI,
    AddRef: *const fn (*Simple) callconv(.winapi) u32 = simpleAddRef,
    Release: *const fn (*Simple) callconv(.winapi) u32 = simpleRelease,
    get_ProviderOptions: *const fn (*Simple, *i32) callconv(.winapi) HRESULT = providerOptions,
    GetPatternProvider: *const fn (*Simple, i32, *?*anyopaque) callconv(.winapi) HRESULT = patternProvider,
    GetPropertyValue: *const fn (*Simple, i32, *VARIANT) callconv(.winapi) HRESULT = propertyValue,
    get_HostRawElementProvider: *const fn (*Simple, *?*anyopaque) callconv(.winapi) HRESULT = hostProvider,
};
const FragmentVtbl = extern struct {
    QueryInterface: *const fn (*Fragment, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT = fragmentQI,
    AddRef: *const fn (*Fragment) callconv(.winapi) u32 = fragmentAddRef,
    Release: *const fn (*Fragment) callconv(.winapi) u32 = fragmentRelease,
    Navigate: *const fn (*Fragment, i32, *?*Fragment) callconv(.winapi) HRESULT = navigate,
    GetRuntimeId: *const fn (*Fragment, *?*anyopaque) callconv(.winapi) HRESULT = runtimeId,
    get_BoundingRectangle: *const fn (*Fragment, *UiaRect) callconv(.winapi) HRESULT = boundingRectangle,
    GetEmbeddedFragmentRoots: *const fn (*Fragment, *?*anyopaque) callconv(.winapi) HRESULT = embeddedRoots,
    SetFocus: *const fn (*Fragment) callconv(.winapi) HRESULT = setFocus,
    get_FragmentRoot: *const fn (*Fragment, *?*Root) callconv(.winapi) HRESULT = fragmentRoot,
};
const RootVtbl = extern struct {
    QueryInterface: *const fn (*Root, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT = rootQI,
    AddRef: *const fn (*Root) callconv(.winapi) u32 = rootAddRef,
    Release: *const fn (*Root) callconv(.winapi) u32 = rootRelease,
    ElementProviderFromPoint: *const fn (*Root, f64, f64, *?*Fragment) callconv(.winapi) HRESULT = fromPoint,
    GetFocus: *const fn (*Root, *?*Fragment) callconv(.winapi) HRESULT = getFocus,
};
const InvokeVtbl = extern struct {
    QueryInterface: *const fn (*Invoke, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT = invokeQI,
    AddRef: *const fn (*Invoke) callconv(.winapi) u32 = invokeAddRef,
    Release: *const fn (*Invoke) callconv(.winapi) u32 = invokeRelease,
    Invoke: *const fn (*Invoke) callconv(.winapi) HRESULT = invokeInvoke,
};
const ToggleVtbl = extern struct {
    QueryInterface: *const fn (*Toggle, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT = toggleQI,
    AddRef: *const fn (*Toggle) callconv(.winapi) u32 = toggleAddRef,
    Release: *const fn (*Toggle) callconv(.winapi) u32 = toggleRelease,
    Toggle: *const fn (*Toggle) callconv(.winapi) HRESULT = toggleToggle,
    get_ToggleState: *const fn (*Toggle, *i32) callconv(.winapi) HRESULT = toggleState,
};
const invoke_vtbl: InvokeVtbl = .{};
const toggle_vtbl: ToggleVtbl = .{};
const ValueVtbl = extern struct {
    QueryInterface: *const fn (*ValueIface, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT = valueQI,
    AddRef: *const fn (*ValueIface) callconv(.winapi) u32 = valueAddRef,
    Release: *const fn (*ValueIface) callconv(.winapi) u32 = valueRelease,
    SetValue: *const fn (*ValueIface, ?[*:0]const u16) callconv(.winapi) HRESULT = valueSet,
    get_Value: *const fn (*ValueIface, *?[*:0]u16) callconv(.winapi) HRESULT = valueGet,
    get_IsReadOnly: *const fn (*ValueIface, *i32) callconv(.winapi) HRESULT = valueReadOnly,
};
const value_vtbl: ValueVtbl = .{};
const simple_vtbl: SimpleVtbl = .{};
const fragment_vtbl: FragmentVtbl = .{};
const root_vtbl: RootVtbl = .{};

/// The three interface pointers of a provider. A client has the address
/// of one of them.
pub const Simple = extern struct { vtbl: *const SimpleVtbl = &simple_vtbl };
pub const Fragment = extern struct { vtbl: *const FragmentVtbl = &fragment_vtbl };
pub const Root = extern struct { vtbl: *const RootVtbl = &root_vtbl };
pub const Invoke = extern struct { vtbl: *const InvokeVtbl = &invoke_vtbl };
pub const Toggle = extern struct { vtbl: *const ToggleVtbl = &toggle_vtbl };
pub const ValueIface = extern struct { vtbl: *const ValueVtbl = &value_vtbl };

pub const Provider = struct {
    simple: Simple = .{},
    fragment: Fragment = .{},
    root: Root = .{},
    invoke: Invoke = .{},
    toggle: Toggle = .{},
    value: ValueIface = .{},
    refs: u32 = 1,
    gpa: std.mem.Allocator,
    hwnd: w32.HWND,
    win: *plat.Window,
    tree: plat.AccessTree,
    /// The id of the node, and true for the node of the window.
    id: u64,
    is_root: bool,

    /// A provider with one reference, or null with no memory.
    pub fn create(gpa: std.mem.Allocator, hwnd: w32.HWND, win: *plat.Window, tree: plat.AccessTree, id: u64, is_root: bool) ?*Provider {
        const p = gpa.create(Provider) catch return null;
        p.* = .{ .gpa = gpa, .hwnd = hwnd, .win = win, .tree = tree, .id = id, .is_root = is_root };
        return p;
    }

    fn addRef(p: *Provider) u32 {
        p.refs += 1;
        return p.refs;
    }

    pub fn release(p: *Provider) u32 {
        p.refs -= 1;
        const left = p.refs;
        if (left == 0) p.gpa.destroy(p);
        return left;
    }

    fn query(p: *Provider, iid: *const GUID, out: *?*anyopaque) HRESULT {
        if (std.meta.eql(iid.*, IID_IUnknown) or std.meta.eql(iid.*, IID_Simple)) {
            out.* = &p.simple;
        } else if (std.meta.eql(iid.*, IID_Fragment)) {
            out.* = &p.fragment;
        } else if (p.is_root and std.meta.eql(iid.*, IID_FragmentRoot)) {
            out.* = &p.root;
        } else if (std.meta.eql(iid.*, IID_Invoke)) {
            out.* = &p.invoke;
        } else if (std.meta.eql(iid.*, IID_Toggle)) {
            out.* = &p.toggle;
        } else if (std.meta.eql(iid.*, IID_Value)) {
            out.* = &p.value;
        } else {
            out.* = null;
            return E_NOINTERFACE;
        }
        _ = p.addRef();
        return S_OK;
    }

    /// A new provider of the same window for another node.
    fn sibling(p: *Provider, node: plat.AccessNode) ?*Provider {
        return create(p.gpa, p.hwnd, p.win, p.tree, node.id, node.parent == null);
    }
};

/// The nodes of the window of a provider, and the index of its node.
const Snapshot = struct {
    nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty,
    at: usize = 0,

    fn take(p: *Provider) ?Snapshot {
        var s: Snapshot = .{};
        p.tree.call(p.tree.ctx, p.win, p.gpa, &s.nodes);
        for (s.nodes.items, 0..) |n, i| {
            if (n.id == p.id and (n.parent == null) == p.is_root) {
                s.at = i;
                return s;
            }
        }
        s.nodes.deinit(p.gpa);
        return null;
    }

    fn deinit(s: *Snapshot, p: *Provider) void {
        s.nodes.deinit(p.gpa);
    }

    fn node(s: *const Snapshot) plat.AccessNode {
        return s.nodes.items[s.at];
    }
};

fn ofSimple(s: *Simple) *Provider {
    return @fieldParentPtr("simple", s);
}
fn ofFragment(f: *Fragment) *Provider {
    return @fieldParentPtr("fragment", f);
}
fn ofRoot(r: *Root) *Provider {
    return @fieldParentPtr("root", r);
}

fn simpleQI(s: *Simple, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
    return ofSimple(s).query(iid, out);
}
fn simpleAddRef(s: *Simple) callconv(.winapi) u32 {
    return ofSimple(s).addRef();
}
fn simpleRelease(s: *Simple) callconv(.winapi) u32 {
    return ofSimple(s).release();
}
fn fragmentQI(f: *Fragment, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
    return ofFragment(f).query(iid, out);
}
fn fragmentAddRef(f: *Fragment) callconv(.winapi) u32 {
    return ofFragment(f).addRef();
}
fn fragmentRelease(f: *Fragment) callconv(.winapi) u32 {
    return ofFragment(f).release();
}
fn rootQI(r: *Root, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
    return ofRoot(r).query(iid, out);
}
fn rootAddRef(r: *Root) callconv(.winapi) u32 {
    return ofRoot(r).addRef();
}
fn rootRelease(r: *Root) callconv(.winapi) u32 {
    return ofRoot(r).release();
}

// ---- IRawElementProviderSimple ----

fn providerOptions(_: *Simple, out: *i32) callconv(.winapi) HRESULT {
    out.* = provider_options_server_side;
    return S_OK;
}

fn patternProvider(s: *Simple, id: i32, out: *?*anyopaque) callconv(.winapi) HRESULT {
    const p = ofSimple(s);
    out.* = null;
    if (id != pattern.invoke and id != pattern.toggle and id != pattern.value) return S_OK;
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    const role = snap.node().role;
    const eql = std.mem.eql;
    if (id == pattern.invoke and (eql(u8, role, "button") or eql(u8, role, "radio button"))) {
        out.* = &p.invoke;
    } else if (id == pattern.toggle and eql(u8, role, "check box")) {
        out.* = &p.toggle;
    } else if (id == pattern.value and hasValue(role) and p.tree.value != null) {
        out.* = &p.value;
    } else return S_OK;
    _ = p.addRef();
    return S_OK;
}

// ---- IInvokeProvider and IToggleProvider ----

fn ofInvoke(i: *Invoke) *Provider {
    return @fieldParentPtr("invoke", i);
}
fn ofToggle(t: *Toggle) *Provider {
    return @fieldParentPtr("toggle", t);
}
fn invokeQI(i: *Invoke, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
    return ofInvoke(i).query(iid, out);
}
fn invokeAddRef(i: *Invoke) callconv(.winapi) u32 {
    return ofInvoke(i).addRef();
}
fn invokeRelease(i: *Invoke) callconv(.winapi) u32 {
    return ofInvoke(i).release();
}
fn toggleQI(t: *Toggle, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
    return ofToggle(t).query(iid, out);
}
fn toggleAddRef(t: *Toggle) callconv(.winapi) u32 {
    return ofToggle(t).addRef();
}
fn toggleRelease(t: *Toggle) callconv(.winapi) u32 {
    return ofToggle(t).release();
}

/// Posts the action of the node to its window. A node that is gone or
/// disabled gives an error.
fn postAction(p: *Provider) HRESULT {
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    if (snap.node().disabled) return UIA_E_ELEMENTNOTENABLED;
    _ = w32.PostMessageW(p.hwnd, act_msg, 0, @bitCast(p.id));
    return S_OK;
}

fn invokeInvoke(i: *Invoke) callconv(.winapi) HRESULT {
    return postAction(ofInvoke(i));
}

fn toggleToggle(t: *Toggle) callconv(.winapi) HRESULT {
    return postAction(ofToggle(t));
}

/// ToggleState_Off is 0, and ToggleState_On is 1.
fn toggleState(t: *Toggle, out: *i32) callconv(.winapi) HRESULT {
    const p = ofToggle(t);
    out.* = 0;
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    out.* = @intFromBool(snap.node().selected);
    return S_OK;
}

fn bstr(gpa: std.mem.Allocator, text: []const u8) ?[*:0]u16 {
    const wide = std.unicode.utf8ToUtf16LeAlloc(gpa, text) catch return SysAllocStringLen(null, 0);
    defer gpa.free(wide);
    return SysAllocStringLen(wide.ptr, @intCast(wide.len));
}

fn boolean(v: bool) VARIANT {
    return .{ .vt = VT_BOOL, .val = .{ .boolean = if (v) -1 else 0 } };
}

fn propertyValue(s: *Simple, id: i32, out: *VARIANT) callconv(.winapi) HRESULT {
    const p = ofSimple(s);
    out.* = .{};
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    const n = snap.node();
    switch (id) {
        prop.control_type => out.* = .{ .vt = VT_I4, .val = .{ .int = controlType(n.role) } },
        // A live region (ztk#2466): Polite is 1 and Assertive is 2.
        prop.live_setting => if (n.live != .off) {
            out.* = .{ .vt = VT_I4, .val = .{ .int = @backingInt(n.live) } };
        },
        // The host provider of the window has its title.
        prop.name => if (!p.is_root) {
            out.* = .{ .vt = VT_BSTR, .val = .{ .bstr = bstr(p.gpa, n.name) orelse return E_OUTOFMEMORY } };
        },
        prop.full_description => if (n.description.len > 0) {
            out.* = .{ .vt = VT_BSTR, .val = .{ .bstr = bstr(p.gpa, n.description) orelse return E_OUTOFMEMORY } };
        },
        prop.automation_id => if (!p.is_root) {
            var buf: [20]u8 = undefined;
            const text = std.fmt.bufPrint(&buf, "{x}", .{n.id}) catch unreachable;
            out.* = .{ .vt = VT_BSTR, .val = .{ .bstr = bstr(p.gpa, text) orelse return E_OUTOFMEMORY } };
        },
        prop.is_enabled => out.* = boolean(!n.disabled),
        prop.has_keyboard_focus => if (!p.is_root) {
            out.* = boolean(n.focused);
        },
        prop.is_keyboard_focusable => if (!p.is_root) {
            out.* = boolean(focusable(n.role) and !n.disabled);
        },
        prop.is_control_element, prop.is_content_element => out.* = boolean(true),
        prop.value, prop.value_is_read_only, prop.is_password => if (hasValue(n.role)) {
            if (valueOf(p)) |val| {
                defer p.gpa.free(val.text);
                out.* = switch (id) {
                    prop.value => .{ .vt = VT_BSTR, .val = .{ .bstr = bstr(p.gpa, val.text) orelse return E_OUTOFMEMORY } },
                    prop.value_is_read_only => boolean(val.read_only),
                    else => boolean(val.password),
                };
            }
        },
        else => {},
    }
    return S_OK;
}

fn hostProvider(s: *Simple, out: *?*anyopaque) callconv(.winapi) HRESULT {
    const p = ofSimple(s);
    out.* = null;
    if (!p.is_root) return S_OK;
    return UiaHostProviderFromHwnd(p.hwnd, out);
}

// ---- IValueProvider ----

fn ofValue(v: *ValueIface) *Provider {
    return @fieldParentPtr("value", v);
}
fn valueQI(v: *ValueIface, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT {
    return ofValue(v).query(iid, out);
}
fn valueAddRef(v: *ValueIface) callconv(.winapi) u32 {
    return ofValue(v).addRef();
}
fn valueRelease(v: *ValueIface) callconv(.winapi) u32 {
    return ofValue(v).release();
}

/// True for a role whose widget has a text value.
fn hasValue(role: []const u8) bool {
    for ([_][]const u8{ "text field", "combo box", "spin button" }) |r| {
        if (std.mem.eql(u8, r, role)) return true;
    }
    return false;
}

/// The value of the node from the core, in memory of `p.gpa`, or null
/// for a node that is gone or has no value.
fn valueOf(p: *Provider) ?plat.AccessValue {
    const f = p.tree.value orelse return null;
    return f(p.tree.ctx, p.win, p.id, p.gpa);
}

fn valueSet(v: *ValueIface, text: ?[*:0]const u16) callconv(.winapi) HRESULT {
    const p = ofValue(v);
    const f = p.tree.set_value orelse return UIA_E_ELEMENTNOTENABLED;
    const wide = std.mem.sliceTo(text orelse return E_INVALIDARG, 0);
    const utf8 = std.unicode.utf16LeToUtf8Alloc(p.gpa, wide) catch return E_INVALIDARG;
    defer p.gpa.free(utf8);
    return if (f(p.tree.ctx, p.win, p.id, utf8)) S_OK else UIA_E_ELEMENTNOTENABLED;
}

/// The text of the value. A password field gives an empty text.
fn valueGet(v: *ValueIface, out: *?[*:0]u16) callconv(.winapi) HRESULT {
    const p = ofValue(v);
    out.* = null;
    const val = valueOf(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer p.gpa.free(val.text);
    out.* = bstr(p.gpa, val.text) orelse return E_OUTOFMEMORY;
    return S_OK;
}

fn valueReadOnly(v: *ValueIface, out: *i32) callconv(.winapi) HRESULT {
    const p = ofValue(v);
    out.* = 1;
    const val = valueOf(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer p.gpa.free(val.text);
    out.* = @intFromBool(val.read_only);
    return S_OK;
}

// ---- IRawElementProviderFragment ----

pub const nav = struct {
    pub const parent: i32 = 0;
    pub const next_sibling: i32 = 1;
    pub const previous_sibling: i32 = 2;
    pub const first_child: i32 = 3;
    pub const last_child: i32 = 4;
};

fn navigate(f: *Fragment, direction: i32, out: *?*Fragment) callconv(.winapi) HRESULT {
    const p = ofFragment(f);
    out.* = null;
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    const nodes = snap.nodes.items;
    const me: u32 = @intCast(snap.at);
    var found: ?usize = null;
    switch (direction) {
        // The parent of the window comes from the host provider.
        nav.parent => found = if (nodes[me].parent) |i| i else null,
        nav.first_child => for (nodes, 0..) |n, i| {
            if (n.parent == me) {
                found = i;
                break;
            }
        },
        nav.last_child => for (nodes, 0..) |n, i| {
            if (n.parent == me) found = i;
        },
        nav.next_sibling => if (nodes[me].parent) |up| {
            for (nodes[me + 1 ..], me + 1..) |n, i| {
                if (n.parent == up) {
                    found = i;
                    break;
                }
            }
        },
        nav.previous_sibling => if (nodes[me].parent) |up| {
            for (nodes[0..me], 0..) |n, i| {
                if (n.parent == up) found = i;
            }
        },
        else => {},
    }
    const i = found orelse return S_OK;
    const other = p.sibling(nodes[i]) orelse return E_OUTOFMEMORY;
    out.* = &other.fragment;
    return S_OK;
}

fn runtimeId(f: *Fragment, out: *?*anyopaque) callconv(.winapi) HRESULT {
    const p = ofFragment(f);
    out.* = null;
    // The host provider gives the runtime id of the window.
    if (p.is_root) return S_OK;
    const array = SafeArrayCreateVector(VT_I4, 0, 3) orelse return E_OUTOFMEMORY;
    const parts = [3]i32{ append_runtime_id, @bitCast(@as(u32, @truncate(p.id))), @bitCast(@as(u32, @truncate(p.id >> 32))) };
    for (parts, 0..) |v, i| {
        const index: i32 = @intCast(i);
        _ = SafeArrayPutElement(array, &index, &v);
    }
    out.* = array;
    return S_OK;
}

fn boundingRectangle(f: *Fragment, out: *UiaRect) callconv(.winapi) HRESULT {
    const p = ofFragment(f);
    out.* = .{};
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    const r = snap.node().rect;
    // Logical pixels of the window to pixels of the screen.
    const scale: f64 = @as(f64, @floatFromInt(w32.GetDpiForWindow(p.hwnd))) / 96.0;
    var origin: w32.POINT = .{ .x = 0, .y = 0 };
    _ = w32.ClientToScreen(p.hwnd, &origin);
    out.* = .{
        .left = @as(f64, @floatFromInt(origin.x)) + @as(f64, @floatFromInt(r.x)) * scale,
        .top = @as(f64, @floatFromInt(origin.y)) + @as(f64, @floatFromInt(r.y)) * scale,
        .width = @as(f64, @floatFromInt(r.w)) * scale,
        .height = @as(f64, @floatFromInt(r.h)) * scale,
    };
    return S_OK;
}

fn embeddedRoots(_: *Fragment, out: *?*anyopaque) callconv(.winapi) HRESULT {
    out.* = null;
    return S_OK;
}

fn setFocus(_: *Fragment) callconv(.winapi) HRESULT {
    return S_OK;
}

fn fragmentRoot(f: *Fragment, out: *?*Root) callconv(.winapi) HRESULT {
    const p = ofFragment(f);
    out.* = null;
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    const top = p.sibling(snap.nodes.items[0]) orelse return E_OUTOFMEMORY;
    out.* = &top.root;
    return S_OK;
}

// ---- IRawElementProviderFragmentRoot ----

fn fromPoint(r: *Root, x: f64, y: f64, out: *?*Fragment) callconv(.winapi) HRESULT {
    const p = ofRoot(r);
    out.* = null;
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    const scale: f64 = @as(f64, @floatFromInt(w32.GetDpiForWindow(p.hwnd))) / 96.0;
    var origin: w32.POINT = .{ .x = 0, .y = 0 };
    _ = w32.ClientToScreen(p.hwnd, &origin);
    const lx = (x - @as(f64, @floatFromInt(origin.x))) / scale;
    const ly = (y - @as(f64, @floatFromInt(origin.y))) / scale;
    // A later node is a child or is drawn after: the last hit is the
    // deepest one.
    var hit: usize = 0;
    for (snap.nodes.items, 0..) |n, i| {
        const rc = n.rect;
        if (lx >= @as(f64, @floatFromInt(rc.x)) and ly >= @as(f64, @floatFromInt(rc.y)) and lx < @as(f64, @floatFromInt(rc.x + rc.w)) and ly < @as(f64, @floatFromInt(rc.y + rc.h))) hit = i;
    }
    const other = p.sibling(snap.nodes.items[hit]) orelse return E_OUTOFMEMORY;
    out.* = &other.fragment;
    return S_OK;
}

fn getFocus(r: *Root, out: *?*Fragment) callconv(.winapi) HRESULT {
    const p = ofRoot(r);
    out.* = null;
    var snap = Snapshot.take(p) orelse return UIA_E_ELEMENTNOTAVAILABLE;
    defer snap.deinit(p);
    for (snap.nodes.items[1..]) |n| {
        if (!n.focused) continue;
        const other = p.sibling(n) orelse return E_OUTOFMEMORY;
        out.* = &other.fragment;
        break;
    }
    return S_OK;
}

/// The answer of `WM_GETOBJECT` with `root_object_id`: the provider of
/// the window goes to UI Automation, which keeps its own reference.
pub fn getObject(gpa: std.mem.Allocator, hwnd: w32.HWND, win: *plat.Window, tree: plat.AccessTree, wp: w32.WPARAM, lp: w32.LPARAM) w32.LRESULT {
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(gpa);
    tree.call(tree.ctx, win, gpa, &nodes);
    if (nodes.items.len == 0) return 0;
    const p = Provider.create(gpa, hwnd, win, tree, nodes.items[0].id, true) orelse return 0;
    defer _ = p.release();
    return UiaReturnRawElementProvider(hwnd, wp, lp, &p.simple);
}

/// Tells UI Automation that the window is gone, so it lets each provider
/// of the window go.
pub fn disconnect(hwnd: w32.HWND) void {
    _ = UiaReturnRawElementProvider(hwnd, 0, 0, null);
}

/// The focus moved to the node `id` of the window: raises the focus
/// event of UI Automation, while a client listens.
pub fn focusChanged(gpa: std.mem.Allocator, hwnd: w32.HWND, win: *plat.Window, tree: plat.AccessTree, id: u64) void {
    if (UiaClientsAreListening() == 0) return;
    const p = Provider.create(gpa, hwnd, win, tree, id, false) orelse return;
    defer _ = p.release();
    _ = UiaRaiseAutomationEvent(&p.simple, focus_changed_event);
}

/// `UiaRaiseNotificationEvent` of Windows 10 1709 and later, looked up
/// once, so an older Windows starts and says nothing.
const RaiseNotification = *const fn (provider: *anyopaque, kind: i32, processing: i32, display: ?[*:0]u16, activity: ?[*:0]u16) callconv(.winapi) HRESULT;
var raise_notification: ?RaiseNotification = null;
var raise_looked = false;

fn notificationFn() ?RaiseNotification {
    if (!raise_looked) {
        raise_looked = true;
        const lib = GetModuleHandleW(std.unicode.utf8ToUtf16LeStringLiteral("uiautomationcore.dll")) orelse return null;
        if (GetProcAddress(lib, "UiaRaiseNotificationEvent")) |f| raise_notification = @ptrCast(f);
    }
    return raise_notification;
}

/// NotificationKind_Other, and NotificationProcessing_All (polite: each
/// text in its turn) or NotificationProcessing_ImportantAll (assertive:
/// before the other texts).
const notification_kind_other: i32 = 4;
const processing_important_all: i32 = 0;
const processing_all: i32 = 2;

/// Says `text` with a notification event of UI Automation on the window
/// (ztk#2466), while a client listens.
pub fn announce(gpa: std.mem.Allocator, hwnd: w32.HWND, win: *plat.Window, tree: plat.AccessTree, text: []const u8, politeness: plat.Politeness) void {
    if (UiaClientsAreListening() == 0) return;
    const f = notificationFn() orelse return;
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(gpa);
    tree.call(tree.ctx, win, gpa, &nodes);
    if (nodes.items.len == 0) return;
    const p = Provider.create(gpa, hwnd, win, tree, nodes.items[0].id, true) orelse return;
    defer _ = p.release();
    const display = bstr(gpa, text) orelse return;
    defer SysFreeString(display);
    const activity = bstr(gpa, "ztk.announce") orelse return;
    defer SysFreeString(activity);
    _ = f(&p.simple, notification_kind_other, if (politeness == .assertive) processing_important_all else processing_all, display, activity);
}
