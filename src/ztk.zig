//! The root of the ztk module. It names the parts of the toolkit.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

/// The version of ztk, from build.zig.zon.
pub const version: []const u8 = @import("build_options").version;
/// The commit of `-Dcommit`, or the empty string.
pub const commit: []const u8 = @import("build_options").commit;
comptime {
    // The mark of the build, in each program of ztk.
    _ = @import("bundle/mark.zig");
}
pub const geom = @import("base/geom.zig");
pub const tkload = @import("tkload.zig");
/// The reader of stdin of `ztk` on Windows (#2419).
pub const winstdin = @import("platform/winstdin.zig");
pub const app = @import("app.zig");
pub const complete = @import("complete.zig");
pub const options = @import("options.zig");
pub const locale = @import("locale.zig");
pub const loop = @import("loop.zig");
pub const event = @import("base/event.zig");
pub const keysym = @import("base/keysym.zig");
pub const platform = @import("platform/platform.zig");
pub const headless = @import("platform/headless.zig");
/// The shared display of headless apps on Linux (ZTK_HEADLESS_DISPLAY).
pub const hdisplay = @import("platform/hdisplay.zig");
/// True on the one system that has the framebuffer and the event devices.
pub const direct_enabled = @import("builtin").os.tag == .linux;
pub const fbdev = if (direct_enabled) @import("platform/fbdev.zig") else struct {};
pub const kms = if (direct_enabled) @import("platform/kms.zig") else struct {};
pub const evdev = if (direct_enabled) @import("platform/evdev.zig") else struct {};
pub const console = if (direct_enabled) @import("platform/console.zig") else @import("platform/console_off.zig");
pub const stopsignal = @import("stopsignal.zig");
pub const touch = @import("platform/touch.zig");
pub const keymap = @import("platform/keymap.zig");
pub const direct = if (direct_enabled) @import("platform/direct.zig") else @import("platform/direct_off.zig");
pub const direct_perf = if (direct_enabled) @import("platform/direct_perf.zig") else struct {};
pub const vkdisplay = if (@import("build_options").vulkan) @import("platform/vkdisplay.zig") else struct {};
pub const wayland_enabled = @import("build_options").wayland;
pub const appkit_enabled = @import("build_options").appkit;
pub const clihint = @import("clihint.zig");
pub const userdirs = @import("userdirs.zig");
pub const uikit_enabled = @import("build_options").uikit;
pub const objc = if (appkit_enabled or uikit_enabled) @import("sys/objc.zig") else struct {};
/// The time zones of `clock` (`sys/timezone.zig`).
pub const timezone = @import("sys/timezone.zig");
/// `ztcl::open` on iOS (`platform/ios/openurl.zig`).
pub const ios_open = if (uikit_enabled) @import("platform/ios/openurl.zig") else struct {};
pub const apple_device = if (uikit_enabled or appkit_enabled) @import("platform/apple/device.zig") else struct {};
/// `ztk::snapshot`, and the screenshot of the app for `ztcl::screen` on iOS.
pub const snapshot = @import("snapshot.zig");
pub const metal = if (appkit_enabled or uikit_enabled) @import("render/metal.zig") else @import("render/metal_off.zig");
pub const appkit = if (appkit_enabled) @import("platform/macos/appkit.zig") else struct {};
pub const uikit = if (uikit_enabled) @import("platform/ios/uikit.zig") else struct {};
pub const android_enabled = @import("build_options").android;
pub const android = if (android_enabled) @import("platform/android.zig") else struct {};
pub const android_sys = if (android_enabled) @import("sys/android.zig") else struct {};
/// The host of `ztcl::device` on Android.
pub const android_device = if (android_enabled) @import("platform/android/device.zig") else struct {};
pub const android_playback = if (android_enabled) @import("platform/android/playback.zig") else struct {};
/// The error of the `ztk` program when the build has no display backend
/// for the system `os`, such as a macOS build with `-Dbackends=headless`.
pub fn noBackendText(comptime os: @import("std").Target.Os.Tag) []const u8 {
    return "ztk: this build has no display backend for " ++ @tagName(os) ++ ". Use --headless.\n";
}

test "the error of a build with no display backend names the system" {
    const t = @import("std").testing;
    try t.expectEqualStrings("ztk: this build has no display backend for macos. Use --headless.\n", noBackendText(.macos));
    try t.expectEqualStrings("ztk: this build has no display backend for freebsd. Use --headless.\n", noBackendText(.freebsd));
}

pub const crash = @import("sys/crash.zig");
pub const wasmapp = @import("wasmapp.zig");
pub const bundle = @import("bundle.zig");
/// `ztk runtime`: the runtimes of `ztk bundle` in the cache of the user.
pub const runtimecmd = @import("bundle/runtimecmd.zig");
pub const imagecmd = @import("bundle/imagecmd.zig");
pub const getcmd = @import("bundle/getcmd.zig");
pub const webview_cef = @import("webview/cef.zig");
pub const packages = @import("bundle/packages.zig");
pub const sdkcmd = @import("bundle/sdkcmd.zig");
pub const android_run = @import("bundle/android_run.zig");
pub const iosrun = @import("bundle/iosrun.zig");
pub const elfload = @import("sys/elf/loader.zig");
pub const appbin = @import("appbin.zig");
pub const webapp = @import("bundle/webapp.zig");
pub const webcheck = @import("bundle/webcheck.zig");
pub const piimage = @import("bundle/piimage.zig");
pub const pifirmware = @import("bundle/pifirmware.zig");

/// The error report of the `ztk` program: the stack, and the fix of a
/// capability that is off.
pub const errreport = @import("errreport.zig");
pub const wayland = if (@import("build_options").wayland) @import("platform/wayland.zig") else struct {};
/// The X11 client, with the Wayland backend: for a desktop with no Wayland compositor.
pub const x11 = if (@import("build_options").wayland) @import("platform/x11.zig") else struct {};
/// True on Windows, where the Win32 backend exists.
pub const windows_enabled = @import("builtin").os.tag == .windows;
pub const windows = if (windows_enabled) @import("platform/windows.zig") else struct {};
pub const scene = @import("scene.zig");
pub const render_thread = @import("render/thread.zig");
/// The drawing API: paths, pictures, paints, strokes, and transforms
/// (docs/dev/drawing-api.md).
pub const draw = @import("draw/draw.zig");
pub const record = @import("record.zig");
pub const png = @import("base/png.zig");
pub const webp = @import("base/webp.zig");
pub const image = @import("image.zig");
pub const cpu = @import("render/cpu.zig");
pub const gpu = @import("render/gpu/device.zig");
pub const cores = @import("render/cores.zig");
pub const cpuframe = @import("render/cpuframe.zig");
pub const renderer = @import("render/renderer.zig");
pub const vulkan = if (@import("build_options").vulkan) @import("render/vulkan.zig") else @import("render/vulkan_off.zig");
pub const ttf = @import("text/ttf.zig");
pub const raster = @import("text/raster.zig");
pub const font = @import("text/font.zig");
pub const fontdir = @import("text/fontdir.zig");
/// The installed fonts of Linux for the built-in text path.
pub const linux_fonts = if (@import("builtin").os.tag == .linux) @import("platform/linux/fonts.zig") else struct {
    pub const SystemFonts = void;
};
pub const shape = @import("text/shape.zig");
pub const atlas = @import("text/atlas.zig");
/// Images with a texture of their own, also a texture of the program.
pub const external = @import("text/external.zig");
pub const style = @import("style.zig");
pub const themes = @import("themes/themes.zig");
pub const select = @import("css/select.zig");
pub const widget = @import("widget.zig");
/// The base of the native C ABI of libztk (`ztk_*`).
pub const abi = @import("abi.zig");
pub const anim = @import("anim.zig");
pub const checks = @import("checks.zig");
pub const stats = @import("stats.zig");
pub const splash = @import("splash.zig");
pub const observe = @import("observe.zig");
pub const runproject = @import("runproject.zig");
pub const runperm = @import("runperm.zig");
pub const capask = @import("capask.zig");
/// The Zig API: the main entry point (docs/dev/zig-api.md). Its names
/// are also at the root, so an app writes `ztk.Button.create`. A test
/// below checks that each public name of `api` is here too.
pub const api = @import("api.zig");
/// The backend of the system, for libztk and the Zig API.
pub const backend = @import("backend.zig");
pub const Ui = api.Ui;
pub const Widget = api.Widget;
pub const Handle = api.Handle;
pub const Base = api.Base;
pub const Var = api.Var;
pub const Error = api.Error;
pub const Callback = api.Callback;
pub const Press = api.Press;
pub const Id = api.Id;
pub const AfterIdle = api.AfterIdle;
pub const After = api.After;
pub const TextArg = api.TextArg;
pub const Geometry = api.Geometry;
pub const Title = api.Title;
pub const ChooseDirectory = api.ChooseDirectory;
pub const FileDialog = api.FileDialog;
pub const ChooseColor = api.ChooseColor;
pub const MessageBox = api.MessageBox;
pub const Popup = api.Popup;
pub const Feature = api.Feature;
pub const Toast = api.Toast;
pub const Bind = api.Bind;
pub const EventGenerate = api.EventGenerate;
pub const Event = api.Event;
pub const Validate = api.Validate;
pub const Data = api.Data;
pub const Action = api.Action;
pub const Path = api.Path;
pub const Scroll = api.Scroll;
pub const View = api.View;
pub const ViewAction = api.ViewAction;
pub const ScrollUnit = api.ScrollUnit;
pub const A11y = api.A11y;
pub const Side = api.Side;
pub const Stretch = api.Stretch;
pub const DocumentChangeKind = api.DocumentChangeKind;
pub const SnapshotFormat = api.SnapshotFormat;
pub const binding_enums = api.binding_enums;
pub const Fill = api.Fill;
pub const Anchor = api.Anchor;
pub const Relief = api.Relief;
pub const State = api.State;
pub const EntryState = api.EntryState;
pub const Justify = api.Justify;
pub const Orient = api.Orient;
pub const EditState = api.EditState;
pub const DrawCap = api.DrawCap;
pub const DrawJoin = api.DrawJoin;
pub const SelectMode = api.SelectMode;
pub const Wrap = api.Wrap;
pub const Pack = api.Pack;
pub const Grid = api.Grid;
pub const Place = api.Place;
pub const GridLine = api.GridLine;
pub const BorderMode = api.BorderMode;
pub const call_decls = api.call_decls;
pub const natives = api.natives;
pub const calls = api.calls;
pub const call_groups = api.call_groups;
pub const CallTarget = api.CallTarget;
pub const Frame = api.Frame;
pub const Label = api.Label;
pub const Button = api.Button;
pub const Entry = api.Entry;
pub const Checkbutton = api.Checkbutton;
pub const Radiobutton = api.Radiobutton;
pub const Scale = api.Scale;
pub const Spinbox = api.Spinbox;
pub const Listbox = api.Listbox;
pub const Text = api.Text;
pub const Notebook = api.Notebook;
pub const Menu = api.Menu;
pub const Scrollbar = api.Scrollbar;
pub const Canvas = api.Canvas;
pub const Labelframe = api.Labelframe;
pub const Message = api.Message;
pub const Panedwindow = api.Panedwindow;
pub const Menubutton = api.Menubutton;
pub const Toplevel = api.Toplevel;
pub const TtkFrame = api.TtkFrame;
pub const TtkLabel = api.TtkLabel;
pub const TtkButton = api.TtkButton;
pub const TtkCheckbutton = api.TtkCheckbutton;
pub const Toggleswitch = api.Toggleswitch;
pub const Chart = api.Chart;
pub const TtkRadiobutton = api.TtkRadiobutton;
pub const TtkEntry = api.TtkEntry;
pub const Combobox = api.Combobox;
pub const TtkSpinbox = api.TtkSpinbox;
pub const TtkScale = api.TtkScale;
pub const TtkScrollbar = api.TtkScrollbar;
pub const Progressbar = api.Progressbar;
pub const Separator = api.Separator;
pub const Sizegrip = api.Sizegrip;
pub const TtkLabelframe = api.TtkLabelframe;
pub const TtkPanedwindow = api.TtkPanedwindow;
pub const TtkMenubutton = api.TtkMenubutton;
pub const Treeview = api.Treeview;
pub const Terminal = api.Terminal;
pub const Badge = api.Badge;
pub const Webview = api.Webview;
pub const kinds = api.kinds;
pub const testproject = @import("testproject.zig");
pub const entropy = @import("entropy.zig");
pub const observedata = @import("observedata.zig");
pub const topclient = @import("topclient.zig");
pub const layout = @import("layout.zig");
pub const grid = @import("grid.zig");
pub const paint = @import("paint.zig");
pub const wm = @import("wm.zig");
pub const bind = @import("bind.zig");
pub const num = @import("base/num.zig");
pub const appclass = @import("base/appclass.zig");
pub const dispatch = @import("dispatch.zig");
pub const focus = @import("focus.zig");
pub const testcmds = @import("testcmds.zig");
pub const testing = @import("testing.zig");
pub const damaged = @import("tests/damaged.zig");
pub const App = app.App;

// A run with -Dtest-filter=TEXT fails when no test has the text in its
// name: with no test to run, the run passes and proves nothing. This test
// has no name, so it runs with each filter. The tests of the rasterizer
// are in a program of their own, so their names come from the source.
test {
    const t = @import("std").testing;
    const has = @import("std").mem.indexOf;
    next: for (@import("build_options").test_filters) |filter| {
        for (@import("builtin").test_functions) |f| if (has(u8, f.name, filter) != null) continue :next;
        for ([_][]const u8{ "raster", "lower", "prim" }) |name| {
            const path = try @import("std").fmt.allocPrint(t.allocator, "{s}/src/render/raster/{s}.zig", .{ @import("build_options").repo_root, name });
            defer t.allocator.free(path);
            const text = try @import("std").Io.Dir.cwd().readFileAlloc(t.io, path, t.allocator, .limited(1 << 22));
            defer t.allocator.free(text);
            var lines = @import("std").mem.splitScalar(u8, text, '\n');
            while (lines.next()) |l| if (has(u8, l, "test \"") == 0 and has(u8, l, filter) != null) continue :next;
        }
        @import("std").debug.print("no test has the text of -Dtest-filter in its name: {s}\n", .{filter});
        return error.NoTestMatches;
    }
}

// Each file with tests. `zig build test -Dtest-area=NAME` compiles only the
// tests of the files of an area (src/tests/areas.txt), with filters.
test {
    // Each file with tests is here by name, also when other code imports
    // it: the tests of one area reach less code than all the tests.
    _ = @import("debug.zig");
    _ = @import("errreport.zig");
    _ = @import("bundle/imagecmd.zig");
    _ = @import("bundle/pifirmware.zig");
    _ = @import("bundle/piimage.zig");
    _ = @import("bundle/runtimecmd.zig");
    _ = @import("bundle/mark.zig");
    _ = @import("bundle/webapp.zig");
    _ = @import("bundle/webcheck.zig");
    _ = @import("bundle/webserve.zig");
    _ = @import("bundle/webzip.zig");
    _ = @import("runproject.zig");
    _ = @import("clihint.zig");
    _ = @import("userdirs.zig");
    _ = @import("platform/apple/location.zig");
    _ = @import("platform/apple/network.zig");
    _ = @import("platform/ios/battery.zig");
    _ = @import("platform/ios/motion.zig");
    _ = @import("grid_solve.zig");
    _ = @import("imagefile.zig");
    _ = @import("locale.zig");
    _ = @import("machosign.zig");
    _ = @import("paint.zig");
    _ = @import("photo_ops.zig");
    _ = @import("runperm.zig");
    _ = @import("tkload.zig");
    _ = @import("osk/keyboard.zig");
    _ = @import("css/value.zig");
    _ = @import("render/renderer.zig");
    _ = @import("bundle/getjob.zig");
    _ = @import("text/arabic.zig");
    _ = @import("text/atlas.zig");
    _ = @import("text/color.zig");
    _ = @import("text/font.zig");
    _ = @import("text/shape.zig");
    _ = @import("tests/gradband.zig");
    _ = @import("widgets/textlines.zig");
    _ = @import("tests/combobox_list.zig");
    _ = @import("draw/earcut.zig");
    _ = @import("draw/stroke.zig");
    _ = @import("base/codecs/heif.zig");
    _ = @import("testproject.zig");
    _ = packages;
    _ = @import("splash.zig");
    _ = num;
    _ = geom;
    _ = app;
    _ = widget;
    _ = @import("cmds.zig");
    _ = @import("base/gif.zig");
    _ = @import("base/deflate.zig");
    _ = @import("base/webp.zig");
    _ = @import("base/atoms.zig");
    _ = @import("base/svg.zig");
    _ = @import("platform/cursor_art.zig");
    _ = @import("base/tkcolors.zig");
    _ = @import("optiondb.zig");
    _ = @import("fontcmd.zig");
    _ = @import("widgets/frame.zig");
    _ = @import("widgets/chart/scale.zig");
    _ = @import("widgets/chart/chart.zig");
    _ = options;
    _ = keysym;
    _ = png;
    _ = style;
    _ = @import("tests/style.zig");
    _ = @import("css/colors.zig");
    _ = @import("tests/css.zig");
    _ = @import("tests/text.zig");
    _ = @import("tests/cff.zig");
    _ = @import("tests/keyboard.zig");
    _ = @import("osk/layouts.zig");
    _ = @import("osk/hangul.zig");
    _ = @import("osk/pinyin.zig");
    _ = @import("osk/kana.zig");
    _ = @import("osk/emoji.zig");
    _ = @import("text/vary.zig");
    _ = @import("text/morx.zig");
    _ = @import("tests/scene.zig");
    _ = @import("tests/record.zig");
    _ = @import("render/cpu.zig");
    _ = @import("render/gpu/device.zig");
    _ = @import("render/gpu/kept.zig");
    _ = @import("tests/prim_qpu.zig");
    _ = @import("render/cpuframe.zig");
    _ = @import("tests/headless.zig");
    _ = @import("tests/cursor.zig");
    _ = @import("tests/titlebar.zig");
    _ = @import("tests/titlebar_content.zig");
    _ = @import("titlebar.zig");
    _ = @import("tests/sysclip.zig");
    _ = @import("tests/ime.zig");
    _ = @import("tests/mobile.zig");
    _ = @import("game/game.zig");
    _ = @import("game/input.zig");
    _ = @import("game/store.zig");
    _ = @import("game/game_tests.zig");
    _ = @import("tests/gesture.zig");
    _ = @import("tests/splash.zig");
    _ = @import("tests/phone.zig");
    _ = @import("tests/appearance.zig");
    _ = @import("tests/mackeys.zig");
    _ = @import("tests/winkeys.zig");
    _ = @import("tests/spell.zig");
    _ = @import("tests/materials.zig");
    _ = @import("tests/inset_shadow.zig");
    _ = @import("tests/fluent_login.zig");
    _ = @import("tests/corner_flare.zig");
    _ = @import("tests/badge.zig");
    _ = @import("tests/tray.zig");
    _ = @import("tests/dnd.zig");
    _ = @import("tests/aqua_look.zig");
    _ = @import("tests/aqua_pixels.zig");
    _ = @import("tests/density.zig");
    _ = @import("tests/native_choice.zig");
    _ = @import("tests/svgphoto.zig");
    _ = @import("tests/damaged.zig");
    _ = @import("base/budget.zig");
    _ = @import("tests/wasmapp.zig");
    _ = @import("tests/native_views.zig");
    _ = @import("wasmapp.zig");
    _ = @import("tests/iconphoto.zig");
    _ = @import("tests/filedialog.zig");
    _ = @import("tests/taskbar.zig");
    _ = @import("tests/recent.zig");
    _ = @import("tests/share.zig");
    _ = @import("tests/hotkey.zig");
    _ = @import("shortcut.zig");
    _ = @import("tests/shortcut.zig");
    _ = @import("tests/document.zig");
    _ = @import("recents.zig");
    _ = @import("recovery.zig");
    _ = @import("hotkey.zig");
    _ = @import("tests/dialogs.zig");
    _ = @import("tests/capask.zig");
    _ = @import("tests/locale.zig");
    _ = @import("a11y.zig");
    _ = @import("tests/a11y.zig");
    _ = @import("tests/a11y_json.zig");
    _ = @import("tests/a11y_keys.zig");
    _ = @import("textinput.zig");
    _ = @import("peres.zig");
    _ = @import("tests/peres.zig");
    _ = @import("pesign.zig");
    _ = @import("bundle/zipw.zig");
    _ = @import("bundle/iosicon.zig");
    _ = @import("bundle/machopages.zig");
    _ = @import("bundle/iosplist.zig");
    _ = @import("bundle/opentypes.zig");
    _ = @import("bundle/runtimes.zig");
    _ = @import("bundle/sdkcmd.zig");
    _ = @import("bundle/sdkbuild.zig");
    _ = @import("bundle/plist.zig");
    _ = @import("bundle/axml.zig");
    _ = @import("bundle/apksign.zig");
    _ = @import("bundle/apk.zig");
    _ = @import("bundle/dex.zig");
    _ = @import("bundle/dexztk.zig");
    _ = @import("bundle/arsc.zig");
    _ = @import("bundle/apkicon.zig");
    _ = @import("native/command.zig");
    _ = @import("platform/android/views/views.zig");
    _ = @import("platform/android/views/list.zig");
    _ = @import("platform/android/views/tabs.zig");
    _ = @import("platform/android/views/photos.zig");
    _ = @import("platform/android/motion.zig");
    _ = @import("platform/android/location.zig");
    _ = @import("platform/android/opened.zig");
    _ = @import("platform/android/share.zig");
    _ = @import("bundle/android_run.zig");
    _ = iosrun;
    _ = @import("platform/android_keys.zig");
    _ = @import("platform/textdoc.zig");
    _ = @import("tests/pesign.zig");
    _ = @import("tests/tree.zig");
    _ = @import("tests/options.zig");
    _ = @import("tests/optnorm.zig");
    _ = @import("tests/palette.zig");
    _ = @import("base/appclass.zig");
    _ = @import("tests/tkwords.zig");
    _ = @import("tests/tkacts.zig");
    _ = @import("tests/loop.zig");
    _ = grid;
    _ = fbdev;
    if (direct_enabled) _ = @import("platform/pi_fb.zig");
    _ = kms;
    _ = evdev;
    _ = console;
    _ = stopsignal;
    if (direct_enabled) _ = @import("tests/stopsignal.zig");
    _ = touch;
    _ = keymap;
    _ = @import("platform/macos/mackeys.zig");
    _ = @import("platform/macos/machotkey.zig");
    _ = @import("platform/macos/macime.zig");
    _ = bundle;
    _ = elfload;
    _ = appbin;
    _ = direct;
    _ = vkdisplay;
    _ = @import("sys/host.zig");
    _ = @import("sys/crash.zig");
    _ = @import("sys/wake.zig");
    _ = @import("chanwake.zig");
    if (appkit_enabled) _ = objc;
    _ = metal;
    if (appkit_enabled) _ = @import("tests/metal.zig");
    if (appkit_enabled) _ = @import("tests/appkit.zig");
    if (appkit_enabled) _ = @import("tests/mac_access.zig");
    if (appkit_enabled) _ = appkit;
    if (appkit_enabled) _ = @import("platform/macos/pasteboard.zig");
    if (appkit_enabled) _ = @import("platform/macos/nsmenu.zig");
    if (appkit_enabled) _ = @import("platform/macos/mactray.zig");
    if (appkit_enabled) _ = @import("platform/macos/macdialog.zig");
    if (appkit_enabled) _ = @import("platform/macos/coretext.zig");
    if (appkit_enabled) _ = @import("platform/macos/macdrag.zig");
    if (appkit_enabled or uikit_enabled) _ = @import("base/codecs/heif_apple.zig");
    if (direct_enabled) {
        _ = @import("platform/direct_perf.zig");
        _ = @import("sys/linux.zig");
        _ = @import("tests/direct.zig");
    }
    if (@import("builtin").os.tag == .windows) {
        _ = @import("platform/win32.zig");
        _ = @import("tests/win32.zig");
        _ = @import("render/d3d12_api.zig");
        _ = @import("sys/com.zig");
        _ = @import("tests/d3d12.zig");
        _ = @import("platform/windows.zig");
        _ = @import("tests/windows.zig");
        _ = @import("platform/windialog.zig");
        _ = @import("platform/windark.zig");
        _ = @import("platform/winbox.zig");
        _ = @import("platform/winstate.zig");
        _ = @import("platform/winspell.zig");
        _ = @import("platform/winjump.zig");
        _ = @import("platform/winuia.zig");
        _ = @import("platform/winassoc.zig");
        _ = @import("platform/windrag.zig");
        _ = @import("platform/tsf.zig");
        _ = @import("tests/tsf.zig");
        _ = @import("platform/winkeys.zig");
        _ = @import("platform/winstdin.zig");
        _ = @import("platform/winmenu.zig");
        _ = @import("platform/wintray.zig");
        _ = @import("platform/winicon.zig");
        _ = @import("platform/dwrite.zig");
        _ = @import("tests/dwrite_look.zig");
        _ = @import("tests/fluent_look.zig");
        _ = @import("platform/wintaskbar.zig");
        _ = @import("platform/winrecent.zig");
        _ = @import("platform/winshare.zig");
        _ = @import("platform/winhotkey.zig");
        _ = @import("platform/windrop.zig");
        _ = @import("sys/wic.zig");
    }
    _ = anim;
    _ = checks;
    _ = @import("tests/demo.zig");
    _ = stats;
    _ = observe;
    _ = observedata;
    _ = topclient;
    _ = @import("tests/anim.zig");
    _ = wm;
    _ = @import("tests/bind.zig");
    _ = @import("tests/focus.zig");
    _ = @import("tests/focus_visible.zig");
    _ = @import("tests/button.zig");
    _ = @import("tests/photo.zig");
    _ = @import("tests/external.zig");
    _ = @import("text/external.zig");
    _ = @import("tests/renderthread.zig");
    _ = @import("text/edit.zig");
    _ = vulkan;
    if (@import("build_options").vulkan) _ = @import("tests/vulkan.zig");
    if (@import("builtin").os.tag == .linux) {
        _ = @import("platform/dbus.zig");
        _ = @import("platform/portal.zig");
        _ = @import("platform/udisks.zig");
        _ = @import("platform/hdisplay.zig");
        _ = @import("platform/sni.zig");
        _ = @import("platform/dbusmenu.zig");
        _ = @import("platform/launcher.zig");
        _ = @import("platform/atspi.zig");
        _ = @import("platform/shortcuts.zig");
        _ = @import("platform/linux/fonts.zig");
        if (@import("build_options").wayland) _ = @import("platform/x11.zig");
        // The tests of the Wayland client, its wire format, and its dma-buf list.
        if (@import("build_options").wayland) _ = @import("platform/wayland.zig");
        if (@import("build_options").wayland) _ = @import("platform/wl/decor.zig");
        if (@import("build_options").wayland) _ = @import("platform/wl/dmabuf.zig");
        if (@import("build_options").wayland) _ = @import("platform/wl/wire.zig");
        if (@import("build_options").wayland) _ = @import("platform/wl/xkb.zig");
        _ = @import("webview/cef.zig");
    }
    _ = @import("text/fontdir.zig");
    _ = @import("chrome.zig");
    _ = @import("platform/linux/xcursor.zig");
    _ = @import("text/fontrender.zig");
    _ = @import("text/hint.zig");
    _ = @import("text/lcd.zig");
    _ = @import("platform/linux/xft.zig");
    _ = @import("platform/linux/xdnd.zig");
    _ = @import("platform/linux/xdndsrc.zig");
    _ = @import("tests/entry.zig");
    _ = @import("tests/entry2.zig");
    _ = @import("tests/spinbox.zig");
    _ = @import("tests/ttk.zig");
    _ = @import("tests/ttk2.zig");
    _ = @import("tests/ttk_elements.zig");
    _ = @import("ttk/layoutsize.zig");
    _ = @import("tests/frame.zig");
    _ = @import("tests/grid.zig");
    _ = @import("tests/pack.zig");
    _ = @import("tests/fuzz.zig");
    _ = @import("tests/flex.zig");
    _ = @import("flex_solve.zig");
    _ = @import("tests/resize.zig");
    _ = @import("tests/anim2.zig");
    _ = @import("tests/label_spans.zig");
    _ = @import("tests/lamplight.zig");
    _ = @import("tests/fluid.zig");
    _ = @import("tests/check.zig");
    _ = @import("tests/segments.zig");
    _ = @import("tests/icon.zig");
    _ = @import("tests/toplevel.zig");
    _ = @import("tests/hub.zig");
    _ = @import("tests/childapp.zig");
    _ = @import("tests/guest.zig");
    _ = @import("tests/xembed.zig");
    _ = @import("tests/testcmds.zig");
    _ = @import("tests/chart.zig");
    _ = @import("tests/scale.zig");
    _ = @import("tests/paned.zig");
    _ = @import("tests/notebook.zig");
    _ = @import("tests/treeview.zig");
    _ = @import("tests/scrollbar.zig");
    _ = @import("tests/complete.zig");
    _ = @import("tests/listbox.zig");
    _ = @import("text_widget/buffer.zig");
    _ = @import("text_widget/index.zig");
    _ = @import("text_widget/tags.zig");
    _ = @import("text_widget/undo.zig");
    _ = @import("tests/textw.zig");
    _ = @import("tests/textwords.zig");
    _ = @import("term/core.zig");
    _ = @import("term/keys.zig");
    _ = @import("term/boxdraw.zig");
    _ = @import("tests/terminal.zig");
    _ = @import("webview/hub.zig");
    _ = @import("webview/frame.zig");
    if (@import("webview/gtk.zig").supported) _ = @import("webview/gtk.zig");
    if (@import("webview/webview2.zig").supported) _ = @import("webview/webview2.zig");
    _ = @import("webview/widget.zig");
    _ = @import("webview/engines.zig");
    _ = @import("tests/webview.zig");
    _ = @import("tests/snapshot.zig");
    _ = @import("tests/api.zig");
    _ = @import("tests/scenecmd.zig");
    _ = @import("tests/drawcmd.zig");
    _ = @import("tests/pdfview.zig");
    _ = @import("tests/align.zig");
    _ = @import("tests/underline.zig");
    _ = @import("tests/entry_look.zig");
    _ = @import("tests/button_look.zig");
    _ = @import("tests/grapheme.zig");
    _ = @import("cluster.zig");
    _ = @import("tests/debug.zig");
    _ = @import("debugtrace.zig");
    _ = @import("tests/inject.zig");
    _ = @import("tests/menu.zig");
    _ = @import("tests/popover.zig");
    _ = @import("tests/canvas.zig");
    _ = @import("tests/postscript.zig");
    _ = @import("tests/along.zig");
    _ = @import("canvas/along.zig");
    _ = @import("canvas/spans.zig");
    _ = @import("canvas/psitem.zig");
    _ = @import("tests/canvas_path.zig");
    _ = @import("canvas/pathedit.zig");
    _ = @import("tests/canvas_items.zig");
    _ = @import("canvas/tags.zig");
    _ = @import("canvas/items.zig");
    _ = @import("canvas/tkps.zig");
    _ = @import("canvas/store.zig");
    _ = @import("canvas/coords.zig");
    _ = @import("canvas/styles.zig");
    _ = @import("canvas/tagsets.zig");
    _ = @import("canvas/tagindex.zig");
    _ = @import("canvas/spatial.zig");
    _ = @import("canvas/xform.zig");
    _ = @import("draw/pathdata.zig");
    _ = @import("draw/boolean.zig");
    _ = @import("draw/crossings.zig");
    _ = @import("draw/svg.zig");
    _ = @import("draw/ps.zig");
    _ = @import("draw/pdf.zig");
    _ = @import("draw/glyphs.zig");
    _ = @import("draw/svgread.zig");
    _ = @import("draw/sweep.zig");
    _ = @import("draw/pdfpage.zig");
    _ = @import("draw/snap.zig");
    _ = @import("draw/smartguide.zig");
    _ = @import("draw/lineguide.zig");
    _ = @import("canvas/rulers.zig");
    _ = @import("draw/draw.zig");
    _ = @import("render/meshgpu.zig");
    _ = @import("canvas/paints.zig");
    _ = @import("canvas/paintlist.zig");
    _ = @import("canvas/order.zig");
    _ = @import("canvas/lod.zig");
    _ = @import("path.zig");
    _ = @import("base/easing.zig");
    _ = @import("tests/review.zig");
    _ = @import("tests/lifetime.zig");
    _ = @import("tests/callback.zig");
    _ = @import("tests/badglyph.zig");
    _ = @import("tests/ttf.zig");
    _ = @import("tests/stress.zig");
    _ = @import("tests/review3.zig");
    _ = @import("tests/review4.zig");
    _ = @import("tests/jscall.zig");
    _ = @import("tests/api2.zig");
}

test "ztk: each public name of the Zig API is at the root" {
    inline for (@typeInfo(api).@"struct".decl_names) |n| {
        if (!@hasDecl(@This(), n)) @compileError("add `pub const " ++ n ++ " = api." ++ n ++ ";` to src/ztk.zig");
        if (@TypeOf(@field(api, n)) == type) {
            if (@field(@This(), n) != @field(api, n)) @compileError("ztk." ++ n ++ " is not api." ++ n);
        }
    }
}
