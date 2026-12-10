//! The engine of `ztk::webview` on Windows: WebView2, with the Evergreen
//! runtime of the system found at run time (ztk#1809). The program has
//! no WebView2Loader.dll and links no library of WebView2, so a system
//! with no runtime still runs ztk, and the widget gives an error at its
//! create.
//!
//!   - `open` finds the runtime: the folder of the variable
//!     `WEBVIEW2_BROWSER_EXECUTABLE_FOLDER`, else the values `location`
//!     and `pv` of the client key of the runtime under EdgeUpdate (the
//!     machine, then the user). It loads
//!     `LOCATION\PV\EBWebView\ARCH\EmbeddedBrowserWebView.dll` and calls
//!     its export `CreateWebViewEnvironmentWithOptionsInternal`, which
//!     makes the environment of WebView2. The export has no public
//!     documentation: the arguments 1, 1, the user data folder, no
//!     options, and the handler make the environment of runtime
//!     158.0.4370.61. The user data folder is
//!     `%LOCALAPPDATA%\ztk\WebView2`.
//!   - The engine runs on a thread of its own, with COM in a single
//!     threaded apartment, a `DispatcherQueue`, and a loop of window
//!     messages. Each call of the main thread is a command that
//!     `PostMessageW` gives to a message window of the thread. A command
//!     owns its copies of the texts.
//!   - Each view is a composition controller (`ICoreWebView2Composition-
//!     Controller`) whose root visual is a `ContainerVisual` of
//!     Windows.UI.Composition, with a hidden window as its parent. No
//!     window shows on the screen. Windows.Graphics.Capture captures the
//!     visual (`GraphicsCaptureItem.CreateFromVisual`, Windows 10 1903
//!     and later) into a frame pool of Direct3D 11. A frame comes only
//!     when the page changes. The thread copies it through a staging
//!     texture into the frame of the view, with the colors of
//!     premultiplied BGRA turned into straight RGBA, and pushes one
//!     `.frame` message to the hub until the main thread copies the
//!     frame (`takeFrame`). On an Intel Core i7-1165G7 the capture gave
//!     55 frames a second of a page of 1600 by 1200 pixels that changes
//!     at each animation frame. `CapturePreview` gave 13 (PNG) to 21
//!     (JPEG) frames a second of the same page with 4 captures at a time,
//!     and it has no event of a change, so the engine does not use it.
//!   - Each event of WebView2 (the messages of the bridge, the load, the
//!     title, the URL, a navigation, a crash) goes to `hub.push`.
//!   - The pointer goes to the page with `SendMouseInput`. The keys go
//!     as `WM_KEYDOWN`, `WM_CHAR`, and `WM_KEYUP` to the input window
//!     that WebView2 makes in the hidden parent, with the state of the
//!     modifiers in the key state of the thread. The loop of the thread
//!     does not call `TranslateMessage`, so a key gives only the
//!     characters of its text.
//!
//! The page draws at the scale of ztk: the bounds are in device pixels
//! (`COREWEBVIEW2_BOUNDS_MODE_USE_RAW_PIXELS`), and the rasterization
//! scale is the scale of ztk, so a CSS pixel of the page is a logical
//! pixel of ztk.
//!
//! WebView2 has no deferral of a navigation. With `-navigate`, the
//! engine cancels each navigation of the main frame that it did not
//! start, pushes a `.navigate` message, and on an allow navigates to the
//! URL again. A navigation of `html` gets no `.navigate` message, since
//! its page cannot load again from a URL.
//!
//! The slots and the IDs follow `WebView2.h` of the WebView2 SDK
//! 1.0.4370.26 (BSD-3-Clause, docs/references/webview2.md), and
//! `windows.ui.composition.h`, `windows.graphics.capture.h`,
//! `windows.graphics.directx.direct3d11.interop.h`, `DispatcherQueue.h`,
//! and `d3d11.h` of the Windows SDK 10.0.26100.0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const hub = @import("hub.zig");
const pixels = @import("frame.zig");
const com = @import("../sys/com.zig");
const winkeys = @import("../platform/winkeys.zig");

pub const supported = builtin.os.tag == .windows and !builtin.cpu.arch.isWasm();

const gpa = std.heap.c_allocator;
const GUID = com.GUID;
const HRESULT = com.HRESULT;
const call = com.call;
const P = ?*anyopaque;
const HWND = ?*anyopaque;
const W = std.unicode.utf8ToUtf16LeStringLiteral;

// ---- The IDs ----

const IID_IUnknown = GUID.parse("00000000-0000-0000-c000-000000000046");
const IID_IAgileObject = GUID.parse("94ea2b94-e9cc-49e0-c0ff-ee64ca8f5b90");
const IID_EnvironmentCompleted = GUID.parse("4e8a3389-c9d8-4bd2-b6b5-124fee6cc14d");
const IID_CompositionControllerCompleted = GUID.parse("02fab84b-1428-4fb7-ad45-1b2e64736184");
const IID_ExecuteScriptCompleted = GUID.parse("49511172-cc67-4bca-9923-137112f4c4cc");
const IID_AddScriptCompleted = GUID.parse("b99369f3-9b11-47b5-bc6f-8e7895fcea17");
const IID_WebMessageReceived = GUID.parse("57213f19-00e6-49fa-8e07-898ea01ecbd2");
const IID_NavigationCompleted = GUID.parse("d33a35bf-1c49-4f98-93ab-006e0533fe1c");
const IID_DocumentTitleChanged = GUID.parse("f5f2b923-953e-4042-9f95-f3a118e1afd4");
const IID_SourceChanged = GUID.parse("3c067f9f-5388-4772-8b48-79f7ef1ab37c");
const IID_NavigationStarting = GUID.parse("9adbe429-f36d-432b-9ddc-f8881fbd76e3");
const IID_ProcessFailed = GUID.parse("79e0aea4-990b-42d9-aa1d-0fcc2e5bc7f1");
const IID_Environment3 = GUID.parse("80a22ae3-be7c-4ce2-afe1-5a50056cdeeb");
const IID_Controller = GUID.parse("4d00c0d1-9434-4eb6-8078-8697a560334f");
const IID_Controller2 = GUID.parse("c979903e-d4ca-4228-92eb-47ee3fa96eab");
const IID_Controller3 = GUID.parse("f9614724-5d2b-41dc-aef7-73d62b51543b");
const IID_ICompositor = GUID.parse("b403ca50-7f8c-4e83-985f-cc45060036d8");
const IID_IVisual = GUID.parse("117e202d-a859-4c89-873b-c2aa566788e3");
const IID_IGraphicsCaptureItemStatics = GUID.parse("a87ebea5-457c-5788-ab47-0cf1d3637e74");
const IID_IDirect3D11CaptureFramePoolStatics = GUID.parse("7784056a-67aa-4d53-ae54-1088d5a8ca21");
const IID_IDirect3DDevice = GUID.parse("a37624ab-8d5f-4650-9d3e-9eae3d9bc670");
const IID_IClosable = GUID.parse("30d5a829-7fa4-4026-83bb-d75bae4ea99e");
const IID_IDirect3DDxgiInterfaceAccess = GUID.parse("a9b3d012-3df2-4ee3-b8d1-8695f457d3c1");
const IID_IDXGIDevice = GUID.parse("54ec77fa-1377-44e6-8c32-88fd5f44c84c");
const IID_ID3D11Texture2D = GUID.parse("6f15aaf2-d208-4e89-9ab4-489535d34f9c");
/// TypedEventHandler<Direct3D11CaptureFramePool, IInspectable>
const IID_FrameArrived = GUID.parse("51a947f7-79cf-5a3e-a3a5-1289cfa6dfe8");

const E_NOINTERFACE: HRESULT = @bitCast(@as(u32, 0x80004002));

const slot = struct {
    // ICoreWebView2Environment
    const browser_version = 5;
    // ICoreWebView2Environment3
    const create_composition_controller = 9;
    // ICoreWebView2CompositionController
    const put_root_visual_target = 4;
    const send_mouse_input = 5;
    // ICoreWebView2Controller
    const put_is_visible = 4;
    const put_bounds = 6;
    const move_focus = 12;
    const close = 24;
    const get_core = 25;
    // ICoreWebView2Controller2
    const put_background = 27;
    // ICoreWebView2Controller3
    const put_rasterization_scale = 29;
    const put_detect_scale_changes = 31;
    const put_bounds_mode = 35;
    // ICoreWebView2
    const get_settings = 3;
    const get_source = 4;
    const navigate = 5;
    const navigate_to_string = 6;
    const add_navigation_starting = 7;
    const add_source_changed = 11;
    const add_navigation_completed = 15;
    const add_process_failed = 25;
    const add_script_on_document_created = 27;
    const execute_script = 29;
    const reload = 31;
    const add_web_message_received = 34;
    const go_back = 40;
    const go_forward = 41;
    const stop = 43;
    const add_document_title_changed = 46;
    const get_document_title = 48;
    // ICoreWebView2Settings
    const put_status_bar = 10;
    const put_dev_tools = 12;
    // ICoreWebView2NavigationStartingEventArgs
    const args_uri = 3;
    const args_put_cancel = 8;
    // ICoreWebView2WebMessageReceivedEventArgs
    const args_message_string = 5;
    // ICoreWebView2ProcessFailedEventArgs
    const args_failed_kind = 3;
    // ICompositor
    const create_container_visual = 9;
    // IVisual
    const put_size = 36;
    // IGraphicsCaptureItemStatics
    const create_from_visual = 6;
    // IDirect3D11CaptureFramePoolStatics
    const create_pool = 6;
    // IDirect3D11CaptureFramePool
    const recreate = 6;
    const try_get_next_frame = 7;
    const add_frame_arrived = 8;
    const create_capture_session = 10;
    // IGraphicsCaptureSession
    const start_capture = 6;
    // IDirect3D11CaptureFrame
    const get_surface = 6;
    const get_content_size = 8;
    // IClosable
    const close_closable = 6;
    // IDirect3DDxgiInterfaceAccess
    const get_interface = 3;
    // ID3D11Device
    const create_texture_2d = 5;
    // ID3D11Texture2D
    const get_desc = 10;
    // ID3D11DeviceContext
    const map = 14;
    const unmap = 15;
    const copy_resource = 47;
};

// ---- Windows ----

const WndClass = extern struct { size: u32 = @sizeOf(WndClass), style: u32 = 0, proc: *const fn (HWND, u32, usize, isize) callconv(.winapi) isize, cls: i32 = 0, wnd: i32 = 0, inst: P, icon: P = null, cursor: P = null, bg: P = null, menu: ?[*:0]const u16 = null, name: [*:0]const u16, small: P = null };
const Msg = extern struct { hwnd: HWND, message: u32, w: usize, l: isize, time: u32, x: i32, y: i32, priv: u32 };
const Rect = extern struct { l: i32, t: i32, r: i32, b: i32 };
const Point = extern struct { x: i32, y: i32 };
const Vec2 = extern struct { x: f32, y: f32 };
const SizeI = extern struct { w: i32, h: i32 };
const Color = extern struct { a: u8, r: u8, g: u8, b: u8 };
const Token = extern struct { value: i64 = 0 };
const DQOptions = extern struct { size: u32 = 12, thread: u32 = 2, apartment: u32 = 2 };
const Tex2DDesc = extern struct { w: u32, h: u32, mips: u32, array: u32, format: u32, samples: u32, quality: u32, usage: u32, bind: u32, cpu: u32, misc: u32 };
const Mapped = extern struct { data: ?[*]u8, row: u32, depth: u32 };

extern "kernel32" fn LoadLibraryExW(name: [*:0]const u16, file: P, flags: u32) callconv(.winapi) P;
extern "kernel32" fn GetProcAddress(lib: P, name: [*:0]const u8) callconv(.winapi) P;
extern "kernel32" fn GetModuleHandleW(name: ?[*:0]const u16) callconv(.winapi) P;
extern "kernel32" fn GetEnvironmentVariableW(name: [*:0]const u16, buf: ?[*]u16, size: u32) callconv(.winapi) u32;
extern "kernel32" fn CreateDirectoryW(path: [*:0]const u16, security: P) callconv(.winapi) i32;
extern "kernel32" fn GetFileAttributesW(path: [*:0]const u16) callconv(.winapi) u32;
extern "advapi32" fn RegGetValueW(key: usize, sub: ?[*:0]const u16, value: ?[*:0]const u16, flags: u32, typ: ?*u32, data: ?*anyopaque, len: ?*u32) callconv(.winapi) i32;
extern "ole32" fn CoInitializeEx(reserved: P, flags: u32) callconv(.winapi) HRESULT;
extern "ole32" fn CoTaskMemFree(p: P) callconv(.winapi) void;
extern "user32" fn RegisterClassExW(c: *const WndClass) callconv(.winapi) u16;
extern "user32" fn CreateWindowExW(ex: u32, cls: [*:0]const u16, name: [*:0]const u16, style: u32, x: i32, y: i32, w: i32, h: i32, parent: HWND, menu: P, inst: P, param: P) callconv(.winapi) HWND;
extern "user32" fn DestroyWindow(h: HWND) callconv(.winapi) i32;
extern "user32" fn DefWindowProcW(h: HWND, m: u32, w: usize, l: isize) callconv(.winapi) isize;
extern "user32" fn GetMessageW(m: *Msg, h: HWND, min: u32, max: u32) callconv(.winapi) i32;
extern "user32" fn DispatchMessageW(m: *const Msg) callconv(.winapi) isize;
extern "user32" fn PostMessageW(h: HWND, m: u32, w: usize, l: isize) callconv(.winapi) i32;
extern "user32" fn SendMessageW(h: HWND, m: u32, w: usize, l: isize) callconv(.winapi) isize;
extern "user32" fn GetWindow(h: HWND, cmd: u32) callconv(.winapi) HWND;
extern "user32" fn SetFocus(h: HWND) callconv(.winapi) HWND;
extern "user32" fn GetKeyboardState(state: *[256]u8) callconv(.winapi) i32;
extern "user32" fn SetKeyboardState(state: *const [256]u8) callconv(.winapi) i32;
extern "user32" fn MapVirtualKeyW(code: u32, kind: u32) callconv(.winapi) u32;
extern "user32" fn VkKeyScanW(c: u16) callconv(.winapi) i16;

const WM_APP = 0x8000;
const WM_KEYDOWN = 0x100;
const WM_KEYUP = 0x101;
const WM_CHAR = 0x102;
const WM_SYSKEYDOWN = 0x104;
const WM_SYSKEYUP = 0x105;
const HWND_MESSAGE: HWND = @ptrFromInt(@as(usize, @bitCast(@as(isize, -3))));
const HKEY_CURRENT_USER: usize = 0x80000001;
const HKEY_LOCAL_MACHINE: usize = 0x80000002;

// The functions of the DLLs that load at run time.
const CreateEnvFn = *const fn (i32, i32, ?[*:0]const u16, P, *Handler) callconv(.winapi) HRESULT;
var create_env: CreateEnvFn = undefined;
var WindowsCreateString: *const fn ([*]const u16, u32, *P) callconv(.winapi) HRESULT = undefined;
var WindowsDeleteString: *const fn (P) callconv(.winapi) HRESULT = undefined;
var RoActivateInstance: *const fn (P, *P) callconv(.winapi) HRESULT = undefined;
var RoGetActivationFactory: *const fn (P, *const GUID, *P) callconv(.winapi) HRESULT = undefined;
var CreateDispatcherQueueController: *const fn (DQOptions, *P) callconv(.winapi) HRESULT = undefined;
var D3D11CreateDevice: *const fn (P, u32, P, u32, P, u32, u32, *P, P, *P) callconv(.winapi) HRESULT = undefined;
var CreateDirect3D11DeviceFromDXGIDevice: *const fn (P, *P) callconv(.winapi) HRESULT = undefined;

// ---- The state of the engine ----

var state: enum { closed, failed, ready } = .closed;
/// The lookup of the DLL of the runtime. A test points it at no runtime or
/// at a DLL that does not exist.
pub var find: *const fn (*[1024]u16) ?[*:0]const u16 = runtimeDll;
var why: []const u8 = "";
var version_buf: [64]u8 = undefined;
var version_len: usize = 0;
var thread_state = std.atomic.Value(u8).init(0);
/// The message window of the thread: each command is a message to it.
var cmd_hwnd: HWND = null;

// The objects of the thread, made once.
var env: P = null;
var env3: P = null;
var compositor: P = null;
var d3d: P = null;
var d3d_ctx: P = null;
var winrt_device: P = null;
var item_statics: P = null;
var pool_statics: P = null;

const class_name = W("ztk-webview2");

/// Why `open` failed.
pub fn reason() []const u8 {
    return why;
}

/// The name and the version of the engine, after `open`.
pub fn name() []const u8 {
    return version_buf[0..version_len];
}

/// Finds the runtime, loads it, and starts the thread of WebView2. Safe
/// to call again.
pub fn open() error{Unavailable}!void {
    if (comptime !supported) {
        why = "no web view in this build";
        return error.Unavailable;
    }
    switch (state) {
        .ready => return,
        .failed => return error.Unavailable,
        .closed => {},
    }
    state = .failed;
    var path: [1024]u16 = undefined;
    const dll = find(&path) orelse {
        why = "no web view on this system (install the WebView2 Runtime)";
        return error.Unavailable;
    };
    const lib = LoadLibraryExW(dll, null, 0) orelse {
        why = "no web view: the WebView2 Runtime did not load";
        return error.Unavailable;
    };
    create_env = @ptrCast(@alignCast(GetProcAddress(lib, "CreateWebViewEnvironmentWithOptionsInternal") orelse {
        why = "no web view: the WebView2 Runtime has no CreateWebViewEnvironmentWithOptionsInternal";
        return error.Unavailable;
    }));
    if (!loadSystem()) {
        why = "no web view: Windows has no Windows.Graphics.Capture (Windows 10 1903 or later)";
        return error.Unavailable;
    }
    _ = std.Thread.spawn(.{}, loop, .{}) catch {
        why = "no thread for the web view";
        return error.Unavailable;
    };
    // The thread gives 1 when the environment is ready, and 2 with
    // `why` set when it is not.
    while (thread_state.load(.acquire) == 0) std.Thread.yield() catch {};
    if (thread_state.load(.acquire) != 1) return error.Unavailable;
    state = .ready;
}

/// The path of EmbeddedBrowserWebView.dll of the runtime, in `buf`, or
/// null when no runtime exists.
fn runtimeDll(buf: *[1024]u16) ?[*:0]const u16 {
    const arch = switch (builtin.cpu.arch) {
        .aarch64 => "arm64",
        .x86 => "x86",
        else => "x64",
    };
    var n = GetEnvironmentVariableW(W("WEBVIEW2_BROWSER_EXECUTABLE_FOLDER"), buf, 512);
    if (n > 0 and n < 512) {
        if (append(buf, n, "\\EBWebView\\" ++ arch ++ "\\EmbeddedBrowserWebView.dll")) |z| {
            if (exists(z)) return z;
        }
    }
    const client = W("SOFTWARE\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}");
    const client32 = W("SOFTWARE\\WOW6432Node\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}");
    const places = [_]struct { root: usize, sub: [*:0]const u16 }{
        .{ .root = HKEY_LOCAL_MACHINE, .sub = client32 },
        .{ .root = HKEY_LOCAL_MACHINE, .sub = client },
        .{ .root = HKEY_CURRENT_USER, .sub = client },
    };
    for (places) |p| {
        var pv: [64]u16 = undefined;
        var size: u32 = 1024;
        // RRF_RT_REG_SZ
        if (RegGetValueW(p.root, p.sub, W("location"), 0x2, null, buf, &size) != 0) continue;
        var pv_size: u32 = @sizeOf(@TypeOf(pv));
        if (RegGetValueW(p.root, p.sub, W("pv"), 0x2, null, &pv, &pv_size) != 0) continue;
        n = @intCast(std.mem.indexOfScalar(u16, buf, 0) orelse continue);
        const pv_len = std.mem.indexOfScalar(u16, &pv, 0) orelse continue;
        if (pv_len == 0 or n + 1 + pv_len >= 900) continue;
        buf[n] = '\\';
        @memcpy(buf[n + 1 ..][0..pv_len], pv[0..pv_len]);
        if (append(buf, @intCast(n + 1 + pv_len), "\\EBWebView\\" ++ arch ++ "\\EmbeddedBrowserWebView.dll")) |z| {
            if (exists(z)) return z;
        }
    }
    return null;
}

/// Appends the ASCII text `tail` at `at` and ends the path with 0.
fn append(buf: *[1024]u16, at: u32, comptime tail: []const u8) ?[*:0]const u16 {
    if (at + tail.len + 1 > buf.len) return null;
    for (tail, 0..) |c, i| buf[at + i] = c;
    buf[at + tail.len] = 0;
    return @ptrCast(buf);
}

fn exists(path: [*:0]const u16) bool {
    return GetFileAttributesW(path) != 0xFFFF_FFFF;
}

/// The functions of WinRT, the dispatcher queue, and Direct3D 11. False
/// when one is missing.
fn loadSystem() bool {
    const sys32: u32 = 0x800; // LOAD_LIBRARY_SEARCH_SYSTEM32
    const cb = LoadLibraryExW(W("combase.dll"), null, sys32) orelse return false;
    const cm = LoadLibraryExW(W("CoreMessaging.dll"), null, sys32) orelse return false;
    const d3 = LoadLibraryExW(W("d3d11.dll"), null, sys32) orelse return false;
    WindowsCreateString = @ptrCast(@alignCast(GetProcAddress(cb, "WindowsCreateString") orelse return false));
    WindowsDeleteString = @ptrCast(@alignCast(GetProcAddress(cb, "WindowsDeleteString") orelse return false));
    RoActivateInstance = @ptrCast(@alignCast(GetProcAddress(cb, "RoActivateInstance") orelse return false));
    RoGetActivationFactory = @ptrCast(@alignCast(GetProcAddress(cb, "RoGetActivationFactory") orelse return false));
    CreateDispatcherQueueController = @ptrCast(@alignCast(GetProcAddress(cm, "CreateDispatcherQueueController") orelse return false));
    D3D11CreateDevice = @ptrCast(@alignCast(GetProcAddress(d3, "D3D11CreateDevice") orelse return false));
    CreateDirect3D11DeviceFromDXGIDevice = @ptrCast(@alignCast(GetProcAddress(d3, "CreateDirect3D11DeviceFromDXGIDevice") orelse return false));
    return true;
}

fn fail(text: []const u8) void {
    why = text;
    thread_state.store(2, .release);
}

fn loop() void {
    if (!start()) return;
    thread_state.store(1, .release);
    var m: Msg = undefined;
    // No TranslateMessage: the keys of a view give only the characters
    // of their text (see `keyEvent`).
    while (GetMessageW(&m, null, 0, 0) > 0) _ = DispatchMessageW(&m);
}

/// Makes the objects of the thread and the environment of WebView2.
fn start() bool {
    // COINIT_APARTMENTTHREADED
    if (CoInitializeEx(null, 2) < 0) {
        fail("no web view: COM did not start");
        return false;
    }
    var dq: P = null;
    if (CreateDispatcherQueueController(.{}, &dq) < 0) {
        fail("no web view: no DispatcherQueue");
        return false;
    }
    compositor = activate("Windows.UI.Composition.Compositor", IID_ICompositor) orelse {
        fail("no web view: no Windows.UI.Composition");
        return false;
    };
    // D3D_DRIVER_TYPE_HARDWARE, then WARP, with D3D11_CREATE_DEVICE_BGRA_SUPPORT.
    if (D3D11CreateDevice(null, 1, null, 0x20, null, 0, 7, &d3d, null, &d3d_ctx) < 0 and
        D3D11CreateDevice(null, 5, null, 0x20, null, 0, 7, &d3d, null, &d3d_ctx) < 0)
    {
        fail("no web view: no Direct3D 11 device");
        return false;
    }
    const dxgi = query(d3d, &IID_IDXGIDevice) orelse {
        fail("no web view: no DXGI device");
        return false;
    };
    defer com.release(dxgi);
    var insp: P = null;
    if (CreateDirect3D11DeviceFromDXGIDevice(dxgi, &insp) < 0) {
        fail("no web view: no Direct3D device of WinRT");
        return false;
    }
    winrt_device = query(insp, &IID_IDirect3DDevice);
    com.release(insp.?);
    item_statics = factory("Windows.Graphics.Capture.GraphicsCaptureItem", IID_IGraphicsCaptureItemStatics);
    pool_statics = factory("Windows.Graphics.Capture.Direct3D11CaptureFramePool", IID_IDirect3D11CaptureFramePoolStatics);
    if (winrt_device == null or item_statics == null or pool_statics == null) {
        fail("no web view: Windows has no Windows.Graphics.Capture (Windows 10 1903 or later)");
        return false;
    }
    const inst = GetModuleHandleW(null);
    _ = RegisterClassExW(&.{ .proc = wndProc, .inst = inst, .name = class_name });
    cmd_hwnd = CreateWindowExW(0, class_name, W(""), 0, 0, 0, 0, 0, HWND_MESSAGE, null, inst, null) orelse {
        fail("no web view: no message window");
        return false;
    };
    var folder: [600]u16 = undefined;
    const udf = dataFolder(&folder);
    env_handler = .{ .vt = &Handler.vtable, .iid = &IID_EnvironmentCompleted, .kind = .environment };
    const hr = create_env(1, 1, udf, null, &env_handler);
    if (hr < 0) {
        fail("no web view: the WebView2 Runtime made no environment");
        return false;
    }
    var m: Msg = undefined;
    while (env == null and !env_failed) {
        if (GetMessageW(&m, null, 0, 0) <= 0) break;
        _ = DispatchMessageW(&m);
    }
    if (env == null) {
        fail("no web view: the WebView2 Runtime made no environment");
        return false;
    }
    env3 = query(env, &IID_Environment3) orelse {
        fail("no web view: the WebView2 Runtime is too old (no composition controller)");
        return false;
    };
    var v: ?[*:0]u16 = null;
    if (call(HRESULT, env.?, slot.browser_version, .{&v}) >= 0 and v != null) {
        defer CoTaskMemFree(v);
        const head = "webview2 ";
        @memcpy(version_buf[0..head.len], head);
        const n = std.unicode.utf16LeToUtf8(version_buf[head.len..], std.mem.span(v.?)[0..@min(std.mem.span(v.?).len, 40)]) catch 0;
        version_len = head.len + n;
    } else {
        const s = "webview2";
        @memcpy(version_buf[0..s.len], s);
        version_len = s.len;
    }
    return true;
}

var env_handler: Handler = undefined;
var env_failed = false;

/// `%LOCALAPPDATA%\ztk\WebView2`, made when it does not exist. Null
/// gives the folder of WebView2 next to the program.
fn dataFolder(buf: *[600]u16) ?[*:0]const u16 {
    const n = GetEnvironmentVariableW(W("LOCALAPPDATA"), buf, 500);
    if (n == 0 or n >= 500) return null;
    const parts = [_][]const u8{ "\\ztk", "\\WebView2" };
    var at: usize = n;
    for (parts) |p| {
        for (p, 0..) |c, i| buf[at + i] = c;
        at += p.len;
        buf[at] = 0;
        _ = CreateDirectoryW(@ptrCast(buf), null);
    }
    return @ptrCast(buf);
}

fn hstring(comptime s: []const u8) P {
    const w = W(s);
    var h: P = null;
    if (WindowsCreateString(w, w.len, &h) < 0) return null;
    return h;
}

fn activate(comptime class: []const u8, iid: GUID) P {
    const h = hstring(class) orelse return null;
    defer _ = WindowsDeleteString(h);
    var insp: P = null;
    if (RoActivateInstance(h, &insp) < 0 or insp == null) return null;
    defer com.release(insp.?);
    return query(insp, &iid);
}

fn factory(comptime class: []const u8, iid: GUID) P {
    const h = hstring(class) orelse return null;
    defer _ = WindowsDeleteString(h);
    var f: P = null;
    if (RoGetActivationFactory(h, &iid, &f) < 0) return null;
    return f;
}

fn query(obj: P, iid: *const GUID) P {
    const o = obj orelse return null;
    var out: P = null;
    if (call(HRESULT, o, 0, .{ iid, &out }) < 0) return null;
    return out;
}

fn release(p: *P) void {
    if (p.*) |o| com.release(o);
    p.* = null;
}

// ---- The handlers of the events ----

const HandlerKind = enum(u8) { environment, controller, noop, nav_starting, nav_completed, title, source, message, failed, frame };

/// A handler of WebView2 or of WinRT: IUnknown and an `Invoke` of two
/// arguments. A completed handler gets an HRESULT and an object, and an
/// event handler gets the sender and the arguments. A handler of a view
/// holds a reference to the view.
const Handler = extern struct {
    vt: *const VTable,
    iid: *const GUID,
    view: ?*View = null,
    kind: HandlerKind,

    const VTable = extern struct {
        query: *const fn (*Handler, *const GUID, *P) callconv(.winapi) HRESULT,
        add_ref: *const fn (*Handler) callconv(.winapi) u32,
        release: *const fn (*Handler) callconv(.winapi) u32,
        invoke: *const fn (*Handler, usize, P) callconv(.winapi) HRESULT,
    };
    const vtable: VTable = .{ .query = hQuery, .add_ref = hAddRef, .release = hRelease, .invoke = hInvoke };

    fn hQuery(h: *Handler, iid: *const GUID, out: *P) callconv(.winapi) HRESULT {
        if (std.mem.eql(u8, std.mem.asBytes(iid), std.mem.asBytes(h.iid)) or
            std.mem.eql(u8, std.mem.asBytes(iid), std.mem.asBytes(&IID_IUnknown)) or
            std.mem.eql(u8, std.mem.asBytes(iid), std.mem.asBytes(&IID_IAgileObject)))
        {
            out.* = h;
            _ = hAddRef(h);
            return 0;
        }
        out.* = null;
        return E_NOINTERFACE;
    }

    fn hAddRef(h: *Handler) callconv(.winapi) u32 {
        if (h.view) |v| v.retain();
        return 2;
    }

    fn hRelease(h: *Handler) callconv(.winapi) u32 {
        if (h.view) |v| v.unref();
        return 1;
    }

    fn hInvoke(h: *Handler, a: usize, b: P) callconv(.winapi) HRESULT {
        const hr: HRESULT = @bitCast(@as(u32, @truncate(a)));
        switch (h.kind) {
            .environment => {
                if (hr >= 0 and b != null) {
                    _ = call(u32, b.?, 1, .{});
                    env = b;
                } else env_failed = true;
            },
            .controller => if (h.view) |v| controllerReady(v, hr, b),
            .noop => {},
            .nav_starting => if (h.view) |v| onNavigationStarting(v, b),
            .nav_completed => if (h.view) |v| onNavigationCompleted(v),
            .title => if (h.view) |v| onTitle(v),
            .source => if (h.view) |v| onSource(v),
            .message => if (h.view) |v| onMessage(v, b),
            .failed => if (h.view) |v| onFailed(v, b),
            .frame => if (h.view) |v| onFrame(v),
        }
        return 0;
    }
};

// ---- The views ----

/// A view: its objects, which the thread owns, and the last frame, which
/// the lock guards.
pub const View = struct {
    id: u32,
    /// The references: one of the main thread until `destroy`, and one
    /// for each reference that WebView2 or WinRT holds to a handler.
    refs: u32 = 1,
    hwnd: HWND = null,
    container: P = null,
    visual: P = null,
    composition: P = null,
    controller: P = null,
    controller3: P = null,
    core: P = null,
    item: P = null,
    pool: P = null,
    session: P = null,
    staging: P = null,
    staging_w: u32 = 0,
    staging_h: u32 = 0,
    /// The size in device pixels and the scale.
    w: i32 = 1,
    h: i32 = 1,
    zoom: f64 = 1,
    intercept: bool = false,
    devtools: bool = false,
    bridge: [:0]const u16 = &.{},
    background: [4]u8 = .{ 255, 255, 255, 255 },
    /// The commands that came before the controller.
    waiting: std.ArrayListUnmanaged(*Cmd) = .empty,
    ready: bool = false,
    dead: bool = false,
    /// The URL that the next navigation may load with no question, after
    /// an allow of `-navigate`.
    pass: ?[]u8 = null,
    /// The navigations that wait for `decide`: the token and the URL.
    pending: std.ArrayListUnmanaged(Pending) = .empty,
    next_token: u64 = 1,
    /// The navigation of `html` that runs now: not asked.
    own_html: bool = false,
    /// The buttons that are down, as the MK_ bits of Windows.
    buttons: u32 = 0,
    handlers: [10]Handler = undefined,
    mutex: std.atomic.Mutex = .unlocked,
    /// The last frame in straight RGBA, `fw` by `fh`.
    frame: []u8 = &.{},
    fw: u32 = 0,
    fh: u32 = 0,
    frame_new: bool = false,
    frame_sent: bool = false,

    fn lock(v: *View) void {
        while (!v.mutex.tryLock()) std.atomic.spinLoopHint();
    }

    fn handler(v: *View, kind: HandlerKind) *Handler {
        return &v.handlers[@backingInt(kind)];
    }

    // The references change on the thread of WebView2 only.
    fn retain(v: *View) void {
        v.refs += 1;
    }

    fn unref(v: *View) void {
        v.refs -= 1;
        if (v.refs == 0) {
            gpa.free(v.frame);
            gpa.free(v.bridge);
            if (v.pass) |p| gpa.free(p);
            for (v.pending.items) |a| gpa.free(a.url);
            v.pending.deinit(gpa);
            v.waiting.deinit(gpa);
            gpa.destroy(v);
        }
    }
};

const Pending = struct { token: u64, url: []u8 };

pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
};

const Op = enum { create, destroy, resize, load, html, run, back, forward, reload, stop, intercept, devtools, decide, pointer, scroll, key, focus };

const Cmd = struct {
    v: *View,
    op: Op,
    a: [:0]u16 = @constCast(&[_:0]u16{}),
    b: [:0]u8 = @constCast(""),
    i: [6]i64 = @splat(0),
    x: f64 = 0,
    y: f64 = 0,
};

fn send(c: Cmd) void {
    const p = gpa.create(Cmd) catch return freeTexts(c);
    p.* = c;
    if (PostMessageW(cmd_hwnd, WM_APP, 0, @bitCast(@intFromPtr(p))) == 0) {
        freeTexts(c);
        gpa.destroy(p);
    }
}

fn freeTexts(c: Cmd) void {
    if (c.a.len > 0) gpa.free(c.a);
    if (c.b.len > 0) gpa.free(c.b);
}

fn wide(s: []const u8) [:0]u16 {
    return std.unicode.utf8ToUtf16LeAllocZ(gpa, s) catch @constCast(&[_:0]u16{});
}

/// A new view. The thread of WebView2 makes its objects, and the messages of
/// the view go to the hub with the id `id`.
pub fn create(id: u32, o: Options) !*View {
    const v = try gpa.create(View);
    v.* = .{ .id = id, .intercept = o.intercept, .devtools = o.devtools, .background = o.background };
    v.bridge = wide(o.bridge);
    send(.{ .v = v, .op = .create });
    return v;
}

/// Closes the view and frees it on the thread of WebView2. The caller does
/// not use `v` after.
pub fn destroy(v: *View) void {
    send(.{ .v = v, .op = .destroy });
}

/// The size of the page in device pixels, and the zoom (the scale of ztk).
pub fn resize(v: *View, w: u32, h: u32, zoom: f32) void {
    send(.{ .v = v, .op = .resize, .i = .{ @max(w, 1), @max(h, 1), 0, 0, 0, 0 }, .x = zoom });
}

pub fn load(v: *View, url: []const u8) void {
    send(.{ .v = v, .op = .load, .a = wide(url) });
}

/// Loads `text`. WebView2 has no base URL for a string: a `base` goes
/// into the page as a `<base>` element before the text.
pub fn html(v: *View, text: []const u8, base: []const u8) void {
    if (base.len == 0) return send(.{ .v = v, .op = .html, .a = wide(text) });
    const s = std.fmt.allocPrint(gpa, "<base href=\"{s}\">{s}", .{ base, text }) catch return;
    defer gpa.free(s);
    send(.{ .v = v, .op = .html, .a = wide(s) });
}

/// Runs a script in the page, with no answer. The bridge sends the answer.
pub fn run(v: *View, js: []const u8) void {
    send(.{ .v = v, .op = .run, .a = wide(js) });
}

pub fn back(v: *View) void {
    send(.{ .v = v, .op = .back });
}
pub fn forward(v: *View) void {
    send(.{ .v = v, .op = .forward });
}
pub fn reload(v: *View) void {
    send(.{ .v = v, .op = .reload });
}
pub fn stop(v: *View) void {
    send(.{ .v = v, .op = .stop });
}

/// True: each navigation of the main frame waits for `decide`.
pub fn setIntercept(v: *View, on: bool) void {
    send(.{ .v = v, .op = .intercept, .i = .{ @intFromBool(on), 0, 0, 0, 0, 0 } });
}

pub fn setDevtools(v: *View, on: bool) void {
    send(.{ .v = v, .op = .devtools, .i = .{ @intFromBool(on), 0, 0, 0, 0, 0 } });
}

/// The answer of `-navigate` for the request `token` of a `.navigate` message.
pub fn decide(v: *View, token: u64, allow: bool) void {
    send(.{ .v = v, .op = .decide, .i = .{ @bitCast(token), @intFromBool(allow), 0, 0, 0, 0 } });
}

pub const Mods = packed struct(u8) { shift: bool = false, lock: bool = false, control: bool = false, alt: bool = false, super: bool = false, _pad: u3 = 0 };
pub const PointerKind = enum(u8) { motion, press, release, enter, leave };

/// A pointer event at `x`, `y` in logical pixels of the page.
pub fn pointer(v: *View, kind: PointerKind, x: f32, y: f32, button: u8, count: u8, mods: Mods) void {
    send(.{ .v = v, .op = .pointer, .x = x, .y = y, .i = .{ @backingInt(kind), button, count, @as(u8, @bitCast(mods)), 0, 0 } });
}

/// A wheel or a touchpad scroll: `dx`, `dy` in steps of the wheel, down
/// and right positive.
pub fn scroll(v: *View, x: f32, y: f32, dx: f32, dy: f32, mods: Mods) void {
    send(.{ .v = v, .op = .scroll, .x = x, .y = y, .i = .{ @intFromFloat(dx * 1000), @intFromFloat(dy * 1000), @as(u8, @bitCast(mods)), 0, 0, 0 } });
}

/// A key: `keysym` is an X keysym, and `text` the characters of the key.
pub fn key(v: *View, press: bool, keysym: u32, text: []const u8, mods: Mods) void {
    send(.{ .v = v, .op = .key, .a = wide(text), .i = .{ @intFromBool(press), keysym, @as(u8, @bitCast(mods)), 0, 0, 0 } });
}

pub fn focus(v: *View, on: bool) void {
    send(.{ .v = v, .op = .focus, .i = .{ @intFromBool(on), 0, 0, 0, 0, 0 } });
}

/// Copies the last frame into `out` (resized to `w * h * 4`) when it is
/// new. Gives the size, or null when no new frame exists.
pub fn takeFrame(v: *View, out: *std.ArrayListUnmanaged(u8), alloc: std.mem.Allocator) ?[2]u32 {
    v.lock();
    defer v.mutex.unlock();
    v.frame_sent = false;
    if (!v.frame_new) return null;
    v.frame_new = false;
    out.resize(alloc, v.frame.len) catch return null;
    @memcpy(out.items, v.frame);
    return .{ v.fw, v.fh };
}

// ---- The thread of WebView2 ----

fn wndProc(h: HWND, m: u32, w: usize, l: isize) callconv(.winapi) isize {
    if (m == WM_APP and h == cmd_hwnd) {
        const c: *Cmd = @ptrFromInt(@as(usize, @bitCast(l)));
        onCmd(c);
        return 0;
    }
    return DefWindowProcW(h, m, w, l);
}

fn onCmd(c: *Cmd) void {
    const v = c.v;
    if (c.op == .create) {
        defer done(c);
        return makeView(v);
    }
    if (c.op == .destroy) {
        defer done(c);
        return closeView(v);
    }
    if (v.dead) return done(c);
    if (!v.ready) {
        // The controller comes later: the command waits for it.
        v.waiting.append(gpa, c) catch done(c);
        return;
    }
    defer done(c);
    run1(v, c);
}

fn done(c: *Cmd) void {
    freeTexts(c.*);
    gpa.destroy(c);
}

fn run1(v: *View, c: *Cmd) void {
    const core = v.core orelse return;
    switch (c.op) {
        .create, .destroy => {},
        .resize => {
            v.w = @intCast(c.i[0]);
            v.h = @intCast(c.i[1]);
            v.zoom = c.x;
            applySize(v);
        },
        .load => _ = call(HRESULT, core, slot.navigate, .{c.a.ptr}),
        .html => {
            v.own_html = true;
            _ = call(HRESULT, core, slot.navigate_to_string, .{c.a.ptr});
        },
        .run => _ = call(HRESULT, core, slot.execute_script, .{ c.a.ptr, v.handler(.noop) }),
        .back => _ = call(HRESULT, core, slot.go_back, .{}),
        .forward => _ = call(HRESULT, core, slot.go_forward, .{}),
        .reload => _ = call(HRESULT, core, slot.reload, .{}),
        .stop => _ = call(HRESULT, core, slot.stop, .{}),
        .intercept => v.intercept = c.i[0] != 0,
        .devtools => {
            v.devtools = c.i[0] != 0;
            setDevtoolsNow(v);
        },
        .decide => decideNow(v, @bitCast(c.i[0]), c.i[1] != 0),
        .pointer => pointerEvent(v, c),
        .scroll => scrollEvent(v, c),
        .key => keyEvent(v, c),
        .focus => focusEvent(v, c.i[0] != 0),
    }
}

fn makeView(v: *View) void {
    const kinds = [_]struct { HandlerKind, *const GUID }{
        .{ .environment, &IID_EnvironmentCompleted },
        .{ .controller, &IID_CompositionControllerCompleted },
        .{ .noop, &IID_ExecuteScriptCompleted },
        .{ .nav_starting, &IID_NavigationStarting },
        .{ .nav_completed, &IID_NavigationCompleted },
        .{ .title, &IID_DocumentTitleChanged },
        .{ .source, &IID_SourceChanged },
        .{ .message, &IID_WebMessageReceived },
        .{ .failed, &IID_ProcessFailed },
        .{ .frame, &IID_FrameArrived },
    };
    for (kinds) |k| v.handlers[@backingInt(k[0])] = .{ .vt = &Handler.vtable, .iid = k[1], .view = v, .kind = k[0] };
    // WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, and WS_POPUP. It never shows.
    v.hwnd = CreateWindowExW(0x0800_0080, class_name, W(""), 0x8000_0000, 0, 0, v.w, v.h, null, null, GetModuleHandleW(null), null);
    if (call(HRESULT, compositor.?, slot.create_container_visual, .{&v.container}) < 0) return;
    v.visual = query(v.container, &IID_IVisual);
    if (v.hwnd == null or v.visual == null) return;
    _ = call(HRESULT, v.visual.?, slot.put_size, .{Vec2{ .x = @floatFromInt(v.w), .y = @floatFromInt(v.h) }});
    _ = call(HRESULT, env3.?, slot.create_composition_controller, .{ v.hwnd, v.handler(.controller) });
}

fn controllerReady(v: *View, hr: HRESULT, obj: P) void {
    if (v.dead or hr < 0 or obj == null) {
        if (!v.dead) hub.push(v.id, .crashed, "no controller", 0);
        return;
    }
    _ = call(u32, obj.?, 1, .{});
    v.composition = obj;
    _ = call(HRESULT, obj.?, slot.put_root_visual_target, .{v.visual});
    v.controller = query(obj, &IID_Controller);
    v.controller3 = query(obj, &IID_Controller3);
    const ctl = v.controller orelse return;
    if (v.controller3) |c3| {
        _ = call(HRESULT, c3, slot.put_detect_scale_changes, .{@as(i32, 0)});
        // COREWEBVIEW2_BOUNDS_MODE_USE_RAW_PIXELS
        _ = call(HRESULT, c3, slot.put_bounds_mode, .{@as(i32, 0)});
    }
    if (query(obj, &IID_Controller2)) |c2| {
        const bg = v.background;
        _ = call(HRESULT, c2, slot.put_background, .{Color{ .a = 255, .r = bg[0], .g = bg[1], .b = bg[2] }});
        com.release(c2);
    }
    _ = call(HRESULT, ctl, slot.put_is_visible, .{@as(i32, 1)});
    _ = call(HRESULT, ctl, slot.get_core, .{&v.core});
    const core = v.core orelse return;
    var settings: P = null;
    if (call(HRESULT, core, slot.get_settings, .{&settings}) >= 0 and settings != null) {
        _ = call(HRESULT, settings.?, slot.put_status_bar, .{@as(i32, 0)});
        com.release(settings.?);
    }
    setDevtoolsNow(v);
    var t: Token = .{};
    _ = call(HRESULT, core, slot.add_script_on_document_created, .{ v.bridge.ptr, v.handler(.noop) });
    _ = call(HRESULT, core, slot.add_navigation_starting, .{ v.handler(.nav_starting), &t });
    _ = call(HRESULT, core, slot.add_navigation_completed, .{ v.handler(.nav_completed), &t });
    _ = call(HRESULT, core, slot.add_document_title_changed, .{ v.handler(.title), &t });
    _ = call(HRESULT, core, slot.add_source_changed, .{ v.handler(.source), &t });
    _ = call(HRESULT, core, slot.add_web_message_received, .{ v.handler(.message), &t });
    _ = call(HRESULT, core, slot.add_process_failed, .{ v.handler(.failed), &t });
    startCapture(v);
    applySize(v);
    v.ready = true;
    for (v.waiting.items) |c| {
        run1(v, c);
        done(c);
    }
    v.waiting.clearRetainingCapacity();
}

fn setDevtoolsNow(v: *View) void {
    const core = v.core orelse return;
    var settings: P = null;
    if (call(HRESULT, core, slot.get_settings, .{&settings}) < 0 or settings == null) return;
    _ = call(HRESULT, settings.?, slot.put_dev_tools, .{@as(i32, @intFromBool(v.devtools))});
    com.release(settings.?);
}

/// The capture of the visual into a frame pool of 2 buffers, whose
/// frames come to `onFrame` through the dispatcher queue of the thread.
fn startCapture(v: *View) void {
    if (call(HRESULT, item_statics.?, slot.create_from_visual, .{ v.visual, &v.item }) < 0) return;
    // DirectXPixelFormat_B8G8R8A8UIntNormalized
    if (call(HRESULT, pool_statics.?, slot.create_pool, .{ winrt_device, @as(i32, 87), @as(i32, 2), SizeI{ .w = v.w, .h = v.h }, &v.pool }) < 0) return;
    var t: Token = .{};
    _ = call(HRESULT, v.pool.?, slot.add_frame_arrived, .{ v.handler(.frame), &t });
    if (call(HRESULT, v.pool.?, slot.create_capture_session, .{ v.item, &v.session }) < 0) return;
    _ = call(HRESULT, v.session.?, slot.start_capture, .{});
}

fn applySize(v: *View) void {
    if (v.visual) |vis| _ = call(HRESULT, vis, slot.put_size, .{Vec2{ .x = @floatFromInt(v.w), .y = @floatFromInt(v.h) }});
    if (v.controller3) |c3| _ = call(HRESULT, c3, slot.put_rasterization_scale, .{v.zoom});
    if (v.controller) |ctl| _ = call(HRESULT, ctl, slot.put_bounds, .{Rect{ .l = 0, .t = 0, .r = v.w, .b = v.h }});
    if (v.pool) |pool| _ = call(HRESULT, pool, slot.recreate, .{ winrt_device, @as(i32, 87), @as(i32, 2), SizeI{ .w = v.w, .h = v.h } });
}

fn closeClosable(p: *P) void {
    if (p.*) |o| {
        if (query(o, &IID_IClosable)) |c| {
            _ = call(HRESULT, c, slot.close_closable, .{});
            com.release(c);
        }
    }
    release(p);
}

fn closeView(v: *View) void {
    v.dead = true;
    for (v.waiting.items) |c| done(c);
    v.waiting.clearRetainingCapacity();
    closeClosable(&v.session);
    closeClosable(&v.pool);
    release(&v.item);
    release(&v.staging);
    release(&v.core);
    if (v.controller) |ctl| _ = call(HRESULT, ctl, slot.close, .{});
    release(&v.controller3);
    release(&v.controller);
    release(&v.composition);
    release(&v.visual);
    release(&v.container);
    if (v.hwnd != null) _ = DestroyWindow(v.hwnd);
    v.hwnd = null;
    v.lock();
    gpa.free(v.frame);
    v.frame = &.{};
    v.mutex.unlock();
    v.unref();
}

// ---- The events ----

fn utf8(s: [*:0]const u16) ?[]u8 {
    return std.unicode.utf16LeToUtf8Alloc(gpa, std.mem.span(s)) catch null;
}

/// Gives a string of a getter of WebView2 to `hub.push`.
fn pushString(v: *View, kind: hub.Kind, obj: *anyopaque, comptime index: usize) void {
    var s: ?[*:0]u16 = null;
    if (call(HRESULT, obj, index, .{&s}) < 0 or s == null) return hub.push(v.id, kind, "", 0);
    defer CoTaskMemFree(s);
    const t = utf8(s.?) orelse return;
    defer gpa.free(t);
    hub.push(v.id, kind, t, 0);
}

fn onNavigationStarting(v: *View, args: P) void {
    const a = args orelse return;
    if (v.own_html) {
        v.own_html = false;
        return;
    }
    if (!v.intercept) return;
    var s: ?[*:0]u16 = null;
    if (call(HRESULT, a, slot.args_uri, .{&s}) < 0 or s == null) return;
    defer CoTaskMemFree(s);
    const url = utf8(s.?) orelse return;
    if (v.pass) |p| {
        defer gpa.free(p);
        v.pass = null;
        if (std.mem.eql(u8, p, url)) return gpa.free(url);
    }
    _ = call(HRESULT, a, slot.args_put_cancel, .{@as(i32, 1)});
    const token = v.next_token;
    v.next_token += 1;
    v.pending.append(gpa, .{ .token = token, .url = url }) catch return gpa.free(url);
    hub.push(v.id, .navigate, url, token);
}

fn decideNow(v: *View, token: u64, allow: bool) void {
    for (v.pending.items, 0..) |a, i| if (a.token == token) {
        _ = v.pending.orderedRemove(i);
        if (!allow) return gpa.free(a.url);
        if (v.pass) |p| gpa.free(p);
        v.pass = a.url;
        const u = wide(a.url);
        defer if (u.len > 0) gpa.free(u);
        _ = call(HRESULT, v.core.?, slot.navigate, .{u.ptr});
        return;
    };
}

fn onNavigationCompleted(v: *View) void {
    pushString(v, .loaded, v.core orelse return, slot.get_source);
}

fn onTitle(v: *View) void {
    pushString(v, .title, v.core orelse return, slot.get_document_title);
}

fn onSource(v: *View) void {
    pushString(v, .url, v.core orelse return, slot.get_source);
}

fn onMessage(v: *View, args: P) void {
    pushString(v, .message, args orelse return, slot.args_message_string);
}

fn onFailed(v: *View, args: P) void {
    var kind: i32 = 0;
    if (args) |a| _ = call(HRESULT, a, slot.args_failed_kind, .{&kind});
    // COREWEBVIEW2_PROCESS_FAILED_KIND_RENDER_PROCESS_UNRESPONSIVE
    hub.push(v.id, .crashed, if (kind == 2) "unresponsive" else "crash", 0);
}

/// Copies the newest frame of the pool into the frame of the view.
fn onFrame(v: *View) void {
    const pool = v.pool orelse return;
    var last: P = null;
    while (true) {
        var f: P = null;
        if (call(HRESULT, pool, slot.try_get_next_frame, .{&f}) < 0 or f == null) break;
        closeClosable(&last);
        last = f;
    }
    if (last == null) return;
    defer closeClosable(&last);
    if (v.dead) return;
    var content: SizeI = .{ .w = 0, .h = 0 };
    _ = call(HRESULT, last.?, slot.get_content_size, .{&content});
    var surface: P = null;
    if (call(HRESULT, last.?, slot.get_surface, .{&surface}) < 0 or surface == null) return;
    defer release(&surface);
    var access = query(surface, &IID_IDirect3DDxgiInterfaceAccess);
    defer release(&access);
    var tex: P = null;
    if (access == null or call(HRESULT, access.?, slot.get_interface, .{ &IID_ID3D11Texture2D, &tex }) < 0 or tex == null) return;
    defer release(&tex);
    var desc: Tex2DDesc = undefined;
    call(void, tex.?, slot.get_desc, .{&desc});
    if (v.staging == null or v.staging_w != desc.w or v.staging_h != desc.h) {
        release(&v.staging);
        var sd = desc;
        sd.mips = 1;
        sd.array = 1;
        sd.usage = 3; // D3D11_USAGE_STAGING
        sd.bind = 0;
        sd.cpu = 0x20000; // D3D11_CPU_ACCESS_READ
        sd.misc = 0;
        if (call(HRESULT, d3d.?, slot.create_texture_2d, .{ &sd, @as(P, null), &v.staging }) < 0) return;
        v.staging_w = desc.w;
        v.staging_h = desc.h;
    }
    call(void, d3d_ctx.?, slot.copy_resource, .{ v.staging, tex });
    var m: Mapped = undefined;
    // D3D11_MAP_READ
    if (call(HRESULT, d3d_ctx.?, slot.map, .{ v.staging, @as(u32, 0), @as(u32, 1), @as(u32, 0), &m }) < 0) return;
    defer call(void, d3d_ctx.?, slot.unmap, .{ v.staging, @as(u32, 0) });
    const px = m.data orelse return;
    const w: u32 = @min(@as(u32, @intCast(@max(content.w, 0))), desc.w, @as(u32, @intCast(v.w)));
    const h: u32 = @min(@as(u32, @intCast(@max(content.h, 0))), desc.h, @as(u32, @intCast(v.h)));
    if (w == 0 or h == 0) return;
    v.lock();
    defer v.mutex.unlock();
    const n = @as(usize, w) * h * 4;
    if (v.frame.len != n) {
        gpa.free(v.frame);
        v.frame = gpa.alloc(u8, n) catch {
            v.frame = &.{};
            return;
        };
    }
    v.fw = w;
    v.fh = h;
    var y: usize = 0;
    while (y < h) : (y += 1) {
        pixels.toRgba(v.frame[y * w * 4 ..][0 .. w * 4], px[y * m.row ..][0 .. w * 4]);
    }
    v.frame_new = true;
    if (!v.frame_sent) {
        v.frame_sent = true;
        hub.push(v.id, .frame, "", 0);
    }
}

// ---- Input ----

const MK_LBUTTON = 0x1;
const MK_RBUTTON = 0x2;
const MK_SHIFT = 0x4;
const MK_CONTROL = 0x8;
const MK_MBUTTON = 0x10;

fn mkState(v: *const View, mods: Mods) u32 {
    var s = v.buttons;
    if (mods.shift) s |= MK_SHIFT;
    if (mods.control) s |= MK_CONTROL;
    return s;
}

fn mouse(v: *View, kind: u32, keys: u32, data: u32, x: f64, y: f64) void {
    const cc = v.composition orelse return;
    const pt: Point = .{ .x = @intFromFloat(@round(x * v.zoom)), .y = @intFromFloat(@round(y * v.zoom)) };
    _ = call(HRESULT, cc, slot.send_mouse_input, .{ @as(i32, @intCast(kind)), @as(i32, @intCast(keys)), data, pt });
}

fn pointerEvent(v: *View, c: *const Cmd) void {
    const kind: PointerKind = @fromBackingInt(@intCast(c.i[0]));
    const button: u8 = @intCast(c.i[1]);
    const count = c.i[2];
    const mods: Mods = @bitCast(@as(u8, @intCast(c.i[3])));
    // The messages of the left, middle, and right buttons: down, up,
    // double click. Tk numbers them 1, 2, 3.
    const msgs = switch (button) {
        1 => [3]u32{ 0x201, 0x202, 0x203 },
        2 => [3]u32{ 0x207, 0x208, 0x209 },
        3 => [3]u32{ 0x204, 0x205, 0x206 },
        else => [3]u32{ 0, 0, 0 },
    };
    const bit: u32 = switch (button) {
        1 => MK_LBUTTON,
        2 => MK_MBUTTON,
        3 => MK_RBUTTON,
        else => 0,
    };
    switch (kind) {
        .motion, .enter => mouse(v, 0x200, mkState(v, mods), 0, c.x, c.y),
        // COREWEBVIEW2_MOUSE_EVENT_KIND_LEAVE
        .leave => mouse(v, 0x2A3, mkState(v, mods), 0, 0, 0),
        .press => if (msgs[0] != 0) {
            v.buttons |= bit;
            mouse(v, if (count == 2) msgs[2] else msgs[0], mkState(v, mods), 0, c.x, c.y);
        },
        .release => if (msgs[1] != 0) {
            v.buttons &= ~bit;
            mouse(v, msgs[1], mkState(v, mods), 0, c.x, c.y);
        },
    }
}

fn scrollEvent(v: *View, c: *const Cmd) void {
    const mods: Mods = @bitCast(@as(u8, @intCast(c.i[2])));
    const dx = @as(f64, @floatFromInt(c.i[0])) / 1000;
    const dy = @as(f64, @floatFromInt(c.i[1])) / 1000;
    // A wheel step of Windows is 120, and up and right are positive there.
    if (dy != 0) mouse(v, 0x20A, mkState(v, mods), @bitCast(@as(i32, @intFromFloat(@round(-dy * 120)))), c.x, c.y);
    if (dx != 0) mouse(v, 0x20E, mkState(v, mods), @bitCast(@as(i32, @intFromFloat(@round(dx * 120)))), c.x, c.y);
}

/// The input window that WebView2 makes in the hidden parent.
fn inputWindow(v: *const View) HWND {
    // GW_CHILD
    return GetWindow(v.hwnd, 5);
}

/// The virtual key of an X keysym, and whether the key needs Shift: the
/// map of `winkeys.zig` backwards, then the key of the character on the
/// keyboard layout.
fn virtualKey(keysym: u32) struct { u32, bool } {
    var vk: u32 = 1;
    while (vk < 256) : (vk += 1) {
        if (winkeys.keysym(vk, false, false) == keysym or winkeys.keysym(vk, true, false) == keysym) return .{ vk, false };
        if (winkeys.keysym(vk, false, true) == keysym) return .{ vk, true };
    }
    const cp: u32 = if (keysym >= 0x0100_0000) keysym - 0x0100_0000 else keysym;
    if (cp > 0 and cp < 0x10000) {
        const r: u16 = @bitCast(VkKeyScanW(@intCast(cp)));
        // The high byte has the state of the key: 1 is Shift.
        if (r != 0xFFFF) return .{ r & 0xFF, r & 0x100 != 0 };
    }
    return .{ 0, false };
}

fn keyEvent(v: *View, c: *const Cmd) void {
    const target = inputWindow(v) orelse return;
    const press = c.i[0] != 0;
    const mods: Mods = @bitCast(@as(u8, @intCast(c.i[2])));
    const vk, const shifted = virtualKey(@intCast(c.i[1]));
    const scan = MapVirtualKeyW(vk, 0);
    const flags: u32 = if (press) 0 else 0xC000_0000;
    const lparam: isize = @intCast(1 | (scan << 16) | flags);
    // The modifiers go in the key state of this thread, which owns the
    // input window, for the flags of the event of the page.
    var saved: [256]u8 = undefined;
    _ = GetKeyboardState(&saved);
    var ks = saved;
    ks[0x10] = if (mods.shift or shifted) 0x80 else 0;
    ks[0x11] = if (mods.control) 0x80 else 0;
    ks[0x12] = if (mods.alt) 0x80 else 0;
    ks[0x14] = if (mods.lock) 0x01 else 0;
    _ = SetKeyboardState(&ks);
    defer _ = SetKeyboardState(&saved);
    const down: u32 = if (mods.alt) WM_SYSKEYDOWN else WM_KEYDOWN;
    const up: u32 = if (mods.alt) WM_SYSKEYUP else WM_KEYUP;
    if (vk != 0) _ = SendMessageW(target, if (press) down else up, vk, lparam);
    if (press and !mods.control and !mods.alt) {
        for (c.a) |unit| _ = SendMessageW(target, WM_CHAR, unit, lparam);
    }
}

fn focusEvent(v: *View, on: bool) void {
    if (on) {
        // COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC
        if (v.controller) |ctl| _ = call(HRESULT, ctl, slot.move_focus, .{@as(i32, 0)});
    } else if (v.hwnd != null) {
        _ = SetFocus(v.hwnd);
    }
}

test "webview2: the virtual key of a keysym" {
    if (comptime !supported) return error.SkipZigTest;
    try std.testing.expectEqual(virtualKey(0xff0d), .{ 0x0D, false });
    try std.testing.expectEqual(virtualKey(0xff51), .{ 0x25, false });
    try std.testing.expectEqual(virtualKey('a'), .{ 'A', false });
    try std.testing.expectEqual(virtualKey('A'), .{ 'A', true });
    try std.testing.expectEqual(virtualKey(0xffbe), .{ 0x70, false });
}

/// Gives `open` its first state again, for a test that changed `find`.
/// Only for an engine that did not start: a started thread stays.
pub fn reset() void {
    if (state != .ready) state = .closed;
    find = runtimeDll;
}

fn noRuntime(_: *[1024]u16) ?[*:0]const u16 {
    return null;
}

fn missingDll(_: *[1024]u16) ?[*:0]const u16 {
    return W("C:\\ztk-test-no-such-folder\\EmbeddedBrowserWebView.dll");
}

test "webview2: no runtime and a DLL that does not load are clear errors" {
    if (comptime !supported) return error.SkipZigTest;
    if (state == .ready) return error.SkipZigTest;
    defer reset();
    reset();
    find = noRuntime;
    try std.testing.expectError(error.Unavailable, open());
    try std.testing.expectEqualStrings("no web view on this system (install the WebView2 Runtime)", reason());
    // A failed open stays failed, with the same reason.
    try std.testing.expectError(error.Unavailable, open());
    try std.testing.expectEqualStrings("no web view on this system (install the WebView2 Runtime)", reason());
    reset();
    find = missingDll;
    try std.testing.expectError(error.Unavailable, open());
    try std.testing.expectEqualStrings("no web view: the WebView2 Runtime did not load", reason());
}
