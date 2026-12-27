//! `ztk bundle`: writes a macOS app, a folder `Name.app`, from any host
//! and for the macOS target of `--target`, or with an output name that
//! has no `.app`, one program file of a target with the app in its slot
//! (`appbin.zig`). The ad hoc signature of the app comes from `codesign`
//! on macOS and from `machosign.zig` on the other hosts.
//!
//!   Name.app/Contents/Info.plist
//!   Name.app/Contents/MacOS/Name           a copy of a macOS ztk program
//!   Name.app/Contents/Resources/ztk.conf   the main script and the capabilities
//!   Name.app/Contents/Resources/app/       the scripts and the files
//!   Name.app/Contents/Resources/AppIcon.icns
//!   Name.app/Contents/Resources/ext.zip    the extensions of the project, if any
//!
//! The extensions of a project (the key `extensions`, ztcl#2379) are
//! modules of WebAssembly and their loader `ext/load.tcl`. A program file
//! has them in its payload, and its manifest runs the loader before the
//! main script. An app folder has them in `ext.zip`, with `ext=1` in
//! `ztk.conf`: the program mounts the zip read only at `//zipfs:/app`,
//! gives the app the capability embedded, as a program file has, and
//! runs the loader on the first line of the main script. The modules load
//! with no capability file, and nothing else of the disk opens up. An APK
//! has `assets/ext.zip` and `ext=1`, and mounts it the same way. A web
//! bundle has no extensions yet: the web build has no `ztcl::wasm`
//! (ztcl#2379), so the loader would stop there. The page is ready for
//! them: it runs `ext/load.tcl` of its payload before the main script.
//!
//! The program in the bundle is ztk itself. At the start, ztk looks for
//! `../Resources/ztk.conf` next to its folder when that folder is
//! `Something.app/Contents/MacOS`. With the file, ztk runs the main script
//! of the bundle with the capabilities of the file, the folder `app` as
//! its root, and each word of the command line as an argument of the
//! script, so a flag cannot add a capability.
//!
//! The icon set comes from one PNG, scaled to each size of an `.icns`
//! file up to the size of the PNG, or from one SVG, drawn at each size
//! (`IconSource`). Each image of the set is a PNG.
//! `--menu-bar-only` sets `LSUIElement`: the app has no Dock icon and no
//! menu bar of its own, for an app that lives in a tray.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const png = @import("base/png.zig");
const svg = @import("base/svg.zig");
const machopages = @import("bundle/machopages.zig");
const iosicon = @import("bundle/iosicon.zig");
const iosplist = @import("bundle/iosplist.zig");
const plistxml = @import("bundle/plist.zig");
const opentypes = @import("bundle/opentypes.zig");
const peres = @import("peres.zig");
const Image = @import("render/renderer.zig").Image;
const ztcl = @import("ztcl");
const runtimes = @import("bundle/runtimes.zig");
const mark = @import("bundle/mark.zig");
const Capability = ztcl.interp.Capability;
const TclVersion = ztcl.interp.TclVersion;
const appbin = @import("appbin.zig");
const machosign = @import("machosign.zig");
const pesign = @import("pesign.zig");
const apk = @import("bundle/apk.zig");
const apk_zip = @import("bundle/zipw.zig");
const apk_sign = @import("bundle/apksign.zig");

pub const usage =
    \\usage: ztk bundle -o Name.app [--target T] [options] main.tcl [file or folder ...]
    \\       ztk bundle -o app [--target T] [--runner FILE] [--allow CAPS] main.tcl [file or folder ...]
    \\       ztk bundle [-o app] [--target T] [options]   (in a folder with a ztcl.project)
    \\       ztk bundle --target web -o Name.zip [--force] [--serve] main.tcl [file or folder ...]
    \\       ztk bundle --target web --check main.tcl [file or folder ...]
    \\  -o FILE           with .app: a macOS app folder (with --target, x86_64-macos or
    \\                    aarch64-macos), or an iOS app folder (--target aarch64-ios,
    \\                    aarch64-ios-simulator, or x86_64-ios-simulator); without .app:
    \\                    one program file with the app in it
    \\  --target T        the target of one program file: x86_64-linux, aarch64-linux,
    \\                    x86_64-macos, aarch64-macos, x86_64-windows
    \\                    (default: this computer), or wasm: one ztk.wasm for the
    \\                    web with the app inside (-o app.wasm)
    \\  --target web     with -o Name.zip: the check below, then a zip with the
    \\                    folder Name/ that a web server serves as it is:
    \\                    Name.wasm, index.html, main.js, ztk.js, webgpu.js,
    \\                    fonts/, the icon of --icon (.png or .svg), and
    \\                    README.txt; ztk.js and the fonts come from the
    \\                    web build: web/ next to ztk, the folder of
    \\                    --runner, or the runtime web (ztk runtime), which
    \\                    downloads as the other runtimes do. With a
    \\                    finding it writes no zip.
    \\  --force           with --target web: write the zip with the findings
    \\  --split           with --target web: take the module in parts, so the page
    \\                    loads the terminal at its first use. It needs the
    \\                    runtime web (ztk runtime install web), or --runner
    \\                    with the ztk.wasm of zig build wasm-split
    \\  --serve           with --target web: then serve the folder of the zip on
    \\                    127.0.0.1, open it in the browser, and print the
    \\                    console of the page here, until Ctrl-C
    \\  --port N          the port of --serve (default 8000; a free one when
    \\                    8000 is in use, and with 0)
    \\  --no-open         with --serve: print the URL and open no browser
    \\  --target pi-zero2  with -o NAME.img: an SD card image for the Raspberry
    \\                    Pi Zero 2 W, which any card tool writes: one FAT32
    \\                    partition of 64 MiB with the kernel (the runtime
    \\                    pi-zero2, or --runner FILE), the app, and the boot
    \\                    files of the Pi firmware, which download once into
    \\                    the cache with consent (ZTK_PI_FIRMWARE=DIR: a
    \\                    folder with them)
    \\  --screen WxH      with --target pi-zero2: the mode of an HDMI panel,
    \\                    such as 800x480
    \\  --wifi DIR        with --target pi-zero2: a folder with the Wi-Fi of
    \\                    the card: ssid and pass (the network), and
    \\                    43430b0.bin, 43430b0.txt, 43430b0.clm_blob (the
    \\                    firmware of the chip); each file is optional
    \\  --target web --check  check the app for the web build: a scan of the
    \\                    scripts and a headless run of a few seconds with
    \\                    what a page has; it prints each finding with its
    \\                    file, its line, and the fix (docs/web-port.md), and
    \\                    exits with 1 when it finds something
    \\  --name NAME        the name of the app (default: the name of -o)
    \\  --id ID            the bundle identifier (default: org.ztk.NAME)
    \\  --version V        the version (default: 1.0)
    \\  --icon FILE       the icon: a square PNG of 1024 pixels or less, or an SVG
    \\                    drawn at each size (a Windows program: also a .ico, and a
    \\                    .png of 256 pixels or less; an iOS app: 1024
    \\                    pixels, put on white, compiled with actool of Xcode; an
    \\                    Android app: a legacy icon and an adaptive one; a web
    \\                    app: the launch page and the web manifest)
    \\  --description TEXT with --target web: the description of the page
    \\  --page FILE        with --target web: your index.html in place of the
    \\                    launch page; it needs the element #app (main.js)
    \\  --allow CAPS       the capabilities of the app, as for ztk --allow
    \\                    (mic adds the permission of the microphone:
    \\                    NSMicrophoneUsageDescription, RECORD_AUDIO)
    \\  --tcl 8.6|9.0|9.1  the Tcl and Tk release of the app (default: 9.1)
    \\  --threads N        the limit of threads of the app, as for ztk; each other
    \\                    limit flag of threads of ztk --help goes to the app too
    \\  --menu-bar-only    no Dock icon (LSUIElement), for an app with a tray
    \\  --background audio the sound of ztcl::audio goes on in the background, with
    \\                    --allow audio: UIBackgroundModes audio on iOS, a
    \\                    foreground service of mediaPlayback on Android; also
    \\                    from targets {ios {background audio}} of the project
    \\  --url-scheme NAME  a URL scheme of the app, such as cards for cards://...;
    \\                    a link opens the app with <<OpenURL>> (macOS, iOS,
    \\                    Android; one flag for each scheme)
    \\  --file-type EXT    a file extension of the app; the system opens such a
    \\                    file with the app, with <<OpenFile>> (macOS, iOS,
    \\                    Android, and Linux with --desktop; one flag for each type)
    \\  --runner FILE      the ztk program to copy (default: this program, or for one
    \\                    program file of another target lib/ztk/runtime/T/ next to it)
    \\  --desktop          with one program file of a Linux target: also write NAME.desktop
    \\                    and NAME.png (from --icon, 256 pixels) next to it, and with
    \\                    document types NAME-mime.xml for shared-mime-info
    \\  --yes              download a missing runtime of the target with no question
    \\                     (`ztk runtime`; ZTK_RUNTIME_DOWNLOAD=1 does the same)
    \\  --offline          download no runtime: use only the runtimes on this computer
    \\  --no-sign          leave the app folder unsigned (default: an ad hoc signature
    \\                    with the JIT entitlement, from codesign on macOS)
    \\  --mac-identity ID  sign a Mac app with this identity of codesign, such as
    \\                    "Developer ID Application: NAME (TEAM)", with the hardened
    \\                    runtime, a secure timestamp, and the JIT entitlement
    \\                    (default: ZTK_MAC_SIGN_IDENTITY)
    \\  --notarize PROFILE after --mac-identity: send the app to Apple with xcrun
    \\                    notarytool and this keychain profile, wait, and staple
    \\                    the ticket (xcrun notarytool store-credentials PROFILE)
    \\  --sign-dry-run     print the commands of --mac-identity and --notarize and
    \\                    run none, on any host; the app folder stays unsigned
    \\  --console          a Windows program with a console window (default: the GUI
    \\                    subsystem, with the console of the terminal that starts it)
    \\  --sign-cert FILE   sign a Windows program (Authenticode) or an Android app (APK
    \\                    v2): a PEM file with the certificate of the signer first,
    \\                    then the rest of its chain
    \\  --sign-key FILE    the private key of that certificate: a PEM file with no
    \\                    password, with a P-256, P-384, or RSA key
    \\
    \\  -o Name.ipa        an iOS app for a device (--target aarch64-ios), signed with
    \\                    --ios-identity and --ios-profile
    \\  --ios-plist FILE   keys to add to the Info.plist of an iOS app, such as the
    \\                    usage text of a permission (a plist in XML)
    \\  --bonjour TYPE     a DNS-SD type that an iOS app browses with ztcl::device
    \\                    services, such as _http._tcp: NSBonjourServices; again for more
    \\  --documents       the Files app shows the folder Documents of an iOS app
    \\                    (tk documents), and the file commands reach it
    \\  --ios-privacy FILE the privacy manifest of an iOS app (default: one that
    \\                    declares the file timestamps of the app container)
    \\  --ios-identity ID  the code signing identity of an iOS app for a device, as
    \\                    codesign names it (default: ZTK_IOS_SIGN_IDENTITY)
    \\  --ios-profile FILE the provisioning profile of that app (default: ZTK_IOS_PROFILE)
    \\  -o Name.apk        an Android app, with --target aarch64-linux-android or
    \\                    x86_64-linux-android: the ztk runtime libztk.so of
    \\                    lib/ztk/runtime/TARGET/ (or --runner) and the scripts;
    \\                    signed with --sign-cert and --sign-key, or with the
    \\                    debug key of this computer (made at the first use)
    \\  --version-code N   the version code of an Android app (default: 1)
    \\
    \\A program file of ztk bundle reads no flag of ztk: each word after the
    \\program goes to the script. The app reads these environment variables:
    \\  ZTK_HEADLESS=1     the headless backend, with no window or display, for
    \\                    the tests and the pictures of an app
    \\  ZTK_NO_ANIMATION=1 each transition and animation shows its end at once
    \\  ZTK_POPUPS=0       menus and lists draw in the window, not in a popup
    \\                    surface, so a snapshot of the window shows them
    \\  ZTK_FILE_DIALOGS=0 with the headless backend, the file dialogs are those
    \\                    that ztk draws, as with Tk on X11, in place of the fake
    \\                    dialog that cancels at once
    \\  ZTK_RENDERER=R     the output: cpu, vulkan, or auto on Wayland; cpu,
    \\                    d3d12, or warp on Windows
    \\  ZTK_FRAME_STATS=1  the time of each stage of a frame, on stderr at the exit
    \\  ZTK_SLOW_FRAME=0   no line on stderr for a frame over 100 ms
    \\  ZTK_RECORD=0       each widget paints each frame, with no picture of
    \\                    its last paint
    \\
;

pub const Options = struct {
    name: []const u8,
    id: []const u8,
    version: []const u8 = "1.0",
    menu_bar_only: bool = false,
    /// The PNG of `--icon` of an iOS app (`bundle/iosicon.zig`).
    ios_icon: ?[]const u8 = null,
    /// `--background audio`: `UIBackgroundModes` `audio` for an iOS app.
    /// An Android app has it in `AndroidOptions`.
    background_audio: bool = false,
    /// The keys of `--ios-plist` for the Info.plist of an iOS app.
    ios_plist_keys: []const u8 = "",
    /// The privacy manifest of `--ios-privacy`, or null for the default
    /// of `bundle/iosplist.zig`.
    ios_privacy: ?[]const u8 = null,
    /// The URL schemes and file types of `--url-scheme` and `--file-type`,
    /// and `--documents` of an iOS app.
    opens: opentypes.Opens = .{},
    /// The DNS-SD types of `--bonjour` of an iOS app (ztcl#2183).
    bonjour: []const []const u8 = &.{},
    /// The capability `mic` (`ztcl::audio listen`): the Info.plist of a
    /// macOS or iOS app has `NSMicrophoneUsageDescription`, which the
    /// system needs before it asks the user for the microphone.
    microphone: bool = false,
};

/// The words of `--allow`: the capabilities of ztcl, and the grants
/// `webview` and `hotkey` of ztk, as for `ztk --allow`.
pub const Grants = struct {
    caps: u64 = 0,
    webview: bool = false,
    hotkey: bool = false,
};

/// Reads a list of `--allow`, with commas. Null with an unknown name.
pub fn parseGrants(text: []const u8) ?Grants {
    var g: Grants = .{};
    var names = std.mem.tokenizeScalar(u8, text, ',');
    while (names.next()) |n| {
        if (std.mem.eql(u8, n, "webview")) {
            g.webview = true;
        } else if (std.mem.eql(u8, n, "hotkey")) {
            g.hotkey = true;
        } else {
            g.caps |= Capability.parse(n) orelse return null;
        }
    }
    return g;
}

/// The start of a program in a bundle: the main script and the root.
pub const Start = struct {
    main: []const u8,
    root: []const u8,
    /// The current folder of the file commands at the start, from the
    /// root, or "" for the root itself.
    cwd: []const u8 = "",
    /// The DNS-SD types of `ztcl::device services`, separated by commas.
    services: []const u8 = "",
    allow: u64,
    webview: bool,
    hotkey: bool,
    tcl: TclVersion,
    limits: []const u8,
    /// The variables that a program of `exec` gets, from the lines
    /// `exec_env=` (`envWords`). Null: it gets each one.
    exec_env: ?[]const []const u8 = null,
    /// The path of `ext.zip`, the extensions of the app, or null.
    ext: ?[]const u8 = null,
};

/// The start of the bundle that has this program, or null when the
/// program is not in a bundle with a `ztk.conf`.
pub fn start(io: Io, arena: std.mem.Allocator) ?Start {
    const dir = std.process.executableDirPathAlloc(io, arena) catch return null;
    // An iOS app is flat: the program, ztk.conf, and app/ in Name.app.
    const ios = @import("builtin").os.tag == .ios;
    if (!std.mem.endsWith(u8, dir, if (ios) ".app" else ".app/Contents/MacOS")) return null;
    const res = if (ios) dir else std.fs.path.join(arena, &.{ dir, "..", "Resources" }) catch return null;
    const conf_path = std.fs.path.join(arena, &.{ res, "ztk.conf" }) catch return null;
    const text = Io.Dir.cwd().readFileAlloc(io, conf_path, arena, .limited(1 << 16)) catch return null;
    const conf = parseConf(text) orelse return null;
    const root = if (ios) iosCopy(io, arena, res) orelse return null else std.fs.path.join(arena, &.{ res, "app" }) catch return null;
    // With `--documents` the root of the file commands is the container
    // of the iOS app, so the folder `Documents` is in it; the current
    // folder stays the folder of the app (ztk#2149).
    const home: []const u8 = if (ios and conf.documents) if (std.c.getenv("HOME")) |h| std.mem.span(h) else "" else "";
    const in_home = home.len > 0 and std.mem.startsWith(u8, root, home) and root.len > home.len and root[home.len] == '/';
    return .{
        .main = std.fs.path.join(arena, &.{ root, conf.main }) catch return null,
        .root = if (in_home) home else root,
        .cwd = if (in_home) root[home.len + 1 ..] else "",
        .services = conf.services,
        .allow = conf.allow,
        .webview = conf.webview,
        .hotkey = conf.hotkey,
        .tcl = conf.tcl,
        .limits = conf.limits,
        .exec_env = envWords(arena, text) catch return null,
        .ext = if (conf.ext) std.fs.path.join(arena, &.{ res, ext_zip }) catch return null else null,
    };
}

/// The name of the zip of the extensions in an app folder, next to
/// `ztk.conf`.
pub const ext_zip = "ext.zip";

/// The modules and the loader of the extensions of the project (`ext/`,
/// ztcl#2379). A program file has them in its payload, and the manifest
/// runs the loader before the main script. An app folder has them in
/// `ext.zip` next to `ztk.conf`: the program mounts the zip read only at
/// `//zipfs:/app`, so the modules load with no capability file, as in
/// a program file, and nothing else of the disk opens up.
var ext_files: []const appbin.File = &.{};

/// The words of the key `exec_env` of the project, or null without the
/// key (ztk#2477).
var exec_env: ?[]const []const u8 = null;

/// The lines of `ztk.conf` for `exec_env`, one for each word, or "". A
/// word with a line end could add a line such as `allow=exec`, so it gives
/// `error.BadName`, and so does a word that `envWords` reads as another list.
fn envLine(a: std.mem.Allocator) ![]const u8 {
    const words = exec_env orelse return "";
    if (words.len == 0) return "exec_env=\n";
    var out: std.ArrayList(u8) = .empty;
    for (words) |w| {
        const name = std.mem.indexOfScalar(u8, w, '=') == null;
        if (w.len == 0 or std.mem.indexOfAny(u8, w, "\r\n\x00") != null or (name and std.mem.indexOfScalar(u8, w, ' ') != null)) return error.BadName;
        try out.print(a, "exec_env={s}\n", .{w});
    }
    return out.items;
}

/// The words of the `exec_env=` lines of `text`, a `ztk.conf`, or null
/// with no such line. A value with a `=` is one word. A value with none
/// has names with spaces between them, as an older bundle wrote them.
fn envWords(a: std.mem.Allocator, text: []const u8) !?[]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var given = false;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const value = std.mem.cutPrefix(u8, line, "exec_env=") orelse continue;
        given = true;
        if (std.mem.indexOfScalar(u8, value, '=') != null) {
            try out.append(a, value);
            continue;
        }
        var names = std.mem.tokenizeScalar(u8, value, ' ');
        while (names.next()) |n| try out.append(a, n);
    }
    return if (given) out.items else null;
}

/// The zip of `ext_files` and the line of `ztk.conf`, or "" with no
/// extension.
fn writeExt(io: Io, a: std.mem.Allocator, dir: Io.Dir, sub: []const u8) ![]const u8 {
    if (ext_files.len == 0) return "";
    var entries: std.ArrayList(ztcl.zipwrite.Entry) = .empty;
    for (ext_files) |f| try entries.append(a, .{ .name = f.name, .data = f.data });
    try dir.writeFile(io, .{ .sub_path = sub, .data = try ztcl.zipwrite.write(a, entries.items, false) });
    return "ext=1\n";
}

/// The folder of an iOS app is read-only, so the program copies the
/// files of `app/` that `ztk.files` lists to `Library/Application
/// Support/app` of the container, the folder of `tk appdata`, and runs
/// them there. Gives that folder, or null when a copy fails.
fn iosCopy(io: Io, arena: std.mem.Allocator, res: []const u8) ?[]const u8 {
    const home = std.c.getenv("HOME") orelse return null;
    const dest = std.fmt.allocPrint(arena, "{s}/Library/Application Support/app", .{std.mem.span(home)}) catch return null;
    const list_path = std.fs.path.join(arena, &.{ res, "ztk.files" }) catch return null;
    const list = Io.Dir.cwd().readFileAlloc(io, list_path, arena, .limited(1 << 20)) catch return null;
    var lines = std.mem.tokenizeScalar(u8, list, '\n');
    while (lines.next()) |rel| {
        if (!safeRelative(rel)) continue;
        const from = std.fs.path.join(arena, &.{ res, "app", rel }) catch return null;
        const to = std.fs.path.join(arena, &.{ dest, rel }) catch return null;
        const bytes = Io.Dir.cwd().readFileAlloc(io, from, arena, .limited(256 << 20)) catch return null;
        writeWithLibc(arena, to, bytes) catch return null;
    }
    return dest;
}

/// Writes `bytes` to `path` with libc, and makes its folders. The `Io` of
/// iOS has no functions that make a file or a folder.
fn writeWithLibc(arena: std.mem.Allocator, path: []const u8, bytes: []const u8) !void {
    var k: usize = 1;
    while (std.mem.indexOfScalarPos(u8, path, k, '/')) |slash| : (k = slash + 1) {
        const dir = try arena.dupeSentinel(u8, path[0..slash], 0);
        if (std.c.mkdir(dir, 0o755) != 0 and std.c._errno().* != @backingInt(std.c.E.EXIST)) return error.MakeFolder;
    }
    const z = try arena.dupeSentinel(u8, path, 0);
    const fd = std.c.open(z, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, @as(std.c.mode_t, 0o644));
    if (fd < 0) return error.OpenFile;
    defer _ = std.c.close(fd);
    var off: usize = 0;
    while (off < bytes.len) {
        const n = std.c.write(fd, bytes[off..].ptr, bytes.len - off);
        if (n <= 0) return error.WriteFile;
        off += @intCast(n);
    }
}

pub const Conf = struct {
    main: []const u8,
    allow: u64,
    /// The grants of ztk in `allow=`.
    webview: bool = false,
    hotkey: bool = false,
    tcl: TclVersion = TclVersion.host_default,
    /// The limit flags of threads and their values, as for `ztk`
    /// (`ztcl.limitflags.parseText`).
    limits: []const u8 = "",
    /// `background=audio`: the app starts the service `org.ztk.Playback`
    /// while the audio engine plays (Android, ztcl#1141).
    background_audio: bool = false,
    /// `documents=1`: the Files app shows the folder `Documents` of an iOS
    /// app, and the root folder of the file commands is the container of
    /// the app (ztk#2149).
    documents: bool = false,
    /// `services=T,T`: the DNS-SD types of `--bonjour`, which the app gives
    /// to `Interp.hosts.services_allow` of ztcl (ztcl#2183).
    services: []const u8 = "",
    /// `ext=1`: the app has the extensions of its project in `ext.zip`
    /// next to `ztk.conf` (ztcl#2379).
    ext: bool = false,
};

/// Reads `main=`, `allow=`, `tcl=`, `limits=`, and `background=` lines. Null without a
/// main script, with an unknown capability or release, with a bad limit
/// flag, or with a main path that leaves the folder.
pub fn parseConf(text: []const u8) ?Conf {
    var main: ?[]const u8 = null;
    var allow: Grants = .{};
    var tcl: TclVersion = TclVersion.host_default;
    var limits: []const u8 = "";
    var background_audio = false;
    var documents = false;
    var services: []const u8 = "";
    var ext = false;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const key = line[0..eq];
        const value = line[eq + 1 ..];
        if (std.mem.eql(u8, key, "main")) main = value;
        if (std.mem.eql(u8, key, "allow") and value.len > 0) allow = parseGrants(value) orelse return null;
        if (std.mem.eql(u8, key, "tcl")) tcl = TclVersion.parse(value) orelse return null;
        if (std.mem.eql(u8, key, "background")) background_audio = std.mem.eql(u8, value, "audio");
        if (std.mem.eql(u8, key, "documents")) documents = std.mem.eql(u8, value, "1");
        if (std.mem.eql(u8, key, "services")) services = value;
        if (std.mem.eql(u8, key, "ext")) ext = std.mem.eql(u8, value, "1");
        if (std.mem.eql(u8, key, "limits")) {
            var check: ztcl.thread.Limits = .{};
            ztcl.limitflags.parseText(&check, value) catch return null;
            limits = value;
        }
    }
    const m = main orelse return null;
    if (!safeRelative(m)) return null;
    return .{ .main = m, .allow = allow.caps, .webview = allow.webview, .hotkey = allow.hotkey, .tcl = tcl, .limits = limits, .background_audio = background_audio, .documents = documents, .services = services, .ext = ext };
}

/// Adds the document type of a dict of the key `documents` of the project,
/// or prints its fault and gives false.
fn addDocType(a: std.mem.Allocator, err: *Io.Writer, list: *std.ArrayList(opentypes.DocType), pairs: anytype) !bool {
    switch (try opentypes.parseDocType(a, pairs)) {
        .ok => |doc| try list.append(a, doc),
        .err => |m| {
            try err.print("ztk bundle: ztcl.project: documents: {s}\n", .{m});
            return false;
        },
    }
    return true;
}

/// A relative path with no `..` part.
fn safeRelative(p: []const u8) bool {
    if (p.len == 0 or std.fs.path.isAbsolute(p)) return false;
    var parts = std.mem.tokenizeAny(u8, p, "/\\");
    while (parts.next()) |part| if (std.mem.eql(u8, part, "..")) return false;
    return true;
}

// ---- Info.plist ----

pub fn plist(gpa: std.mem.Allocator, o: Options, has_icon: bool) ![]u8 {
    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const w = &out.writer;
    try w.writeAll(
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        \\<plist version="1.0">
        \\<dict>
        \\
    );
    try plistxml.key(w, "CFBundleName", o.name);
    try plistxml.key(w, "CFBundleDisplayName", o.name);
    try plistxml.key(w, "CFBundleIdentifier", o.id);
    try plistxml.key(w, "CFBundleExecutable", o.name);
    try plistxml.key(w, "CFBundlePackageType", "APPL");
    try plistxml.key(w, "CFBundleShortVersionString", o.version);
    try plistxml.key(w, "CFBundleVersion", o.version);
    try plistxml.key(w, "CFBundleInfoDictionaryVersion", "6.0");
    try plistxml.key(w, "LSMinimumSystemVersion", "13.0");
    try plistxml.key(w, "NSPrincipalClass", "NSApplication");
    if (has_icon) try plistxml.key(w, "CFBundleIconFile", "AppIcon");
    try w.writeAll("\t<key>NSHighResolutionCapable</key>\n\t<true/>\n");
    if (o.menu_bar_only) try w.writeAll("\t<key>LSUIElement</key>\n\t<true/>\n");
    if (o.microphone) try plistxml.key(w, "NSMicrophoneUsageDescription", iosplist.mic_text);
    const open_keys = try opentypes.appleKeys(gpa, o.id, o.opens);
    defer gpa.free(open_keys);
    try w.writeAll(open_keys);
    try w.writeAll("</dict>\n</plist>\n");
    return out.toOwnedSlice();
}

/// True for a target of an iOS app.
fn isIosTarget(target: []const u8) bool {
    return std.mem.endsWith(u8, target, "-ios") or std.mem.endsWith(u8, target, "-ios-simulator");
}

/// Writes an iOS app folder: Name.app with the ztk program of the target
/// as Name, Info.plist, ztk.conf, and the scripts and files in app/. On
/// macOS, codesign signs it ad hoc, which the simulator accepts. A device
/// needs the signature of a developer: that is the .ipa step (ztk#306).
fn iosApp(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, out_path: []const u8, target: []const u8, runner: ?[]const u8, opts: Options, allow: []const u8, tcl: TclVersion, limits: []const u8, files: []const []const u8, sign: ?IosSign) !u8 {
    const cwd = Io.Dir.cwd();
    const runner_path = try runtimePath(io, a, target, "ztk", runner);
    const exe = cwd.readFileAlloc(io, runner_path, a, .limited(512 << 20)) catch |e| {
        try err.print("ztk bundle: {s}: {s}. Install it with `ztk runtime install {s}`, or give it with --runner.\n", .{ runner_path, @errorName(e), target });
        return 1;
    };
    if (!isMachO(exe)) {
        try err.print("ztk bundle: {s} is no iOS program. Give a ztk of {s} with --runner.\n", .{ runner_path, target });
        return 1;
    }
    // An iPhone refuses a program whose segments are not whole pages
    // (ztk#1926), so the program gets them before it is signed.
    if (!std.mem.endsWith(u8, target, "-simulator")) {
        _ = machopages.pad(exe) catch |e| {
            try err.print("ztk bundle: {s}: cannot give its segments whole pages: {s}\n", .{ runner_path, @errorName(e) });
            return 1;
        };
    }
    if (!try clearApp(io, err, out_path)) return 1;
    try cwd.createDirPath(io, out_path);
    var app = try cwd.openDir(io, out_path, .{});
    defer app.close(io);
    try app.createDirPath(io, "app");
    try app.writeFile(io, .{ .sub_path = opts.name, .data = exe, .flags = .{ .permissions = exe_permissions } });
    const names = try layout(io, a, files);
    try cwd.copyFile(files[0], app, try std.fs.path.join(a, &.{ "app", names[0] }), io, .{ .make_path = true });
    for (files[1..], names[1..]) |f, n| try copyTree(io, a, f, app, try std.fs.path.join(a, &.{ "app", n }));
    const ext_line = try writeExt(io, a, app, ext_zip);
    const conf = try std.fmt.allocPrint(a, "main={s}\nallow={s}\ntcl={s}\nlimits={s}\n{s}{s}{s}", .{ names[0], allow, tcl.version(), limits, if (opts.opens.documents) "documents=1\n" else "", ext_line, try envLine(a) });
    const conf_all = if (opts.bonjour.len > 0) try std.fmt.allocPrint(a, "{s}services={s}\n", .{ conf, try std.mem.join(a, ",", opts.bonjour) }) else conf;
    try app.writeFile(io, .{ .sub_path = "ztk.conf", .data = conf_all });
    // The list of the files of app/, which the program copies to its data
    // folder at the start (`iosCopy`).
    var list: Io.Writer.Allocating = .init(a);
    var app_dir = try app.openDir(io, "app", .{ .iterate = true });
    defer app_dir.close(io);
    var walker = try app_dir.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        try list.writer.print("{s}\n", .{entry.path});
    }
    try app.writeFile(io, .{ .sub_path = "ztk.files", .data = list.written() });
    const simulator = std.mem.endsWith(u8, target, "-simulator");
    var icon_keys: []const u8 = "";
    if (opts.ios_icon) |icon_png| {
        icon_keys = try iosicon.compile(io, a, env, err, icon_png, out_path, simulator) orelse return 1;
    }
    try app.writeFile(io, .{ .sub_path = "Info.plist", .data = try iosplist.info(a, .{ .name = opts.name, .id = opts.id, .version = opts.version, .background_audio = opts.background_audio, .microphone = opts.microphone, .bonjour = opts.bonjour }, simulator, icon_keys, try std.mem.concat(a, u8, &.{ opts.ios_plist_keys, try opentypes.appleKeys(a, opts.id, opts.opens) })) });
    try app.writeFile(io, .{ .sub_path = "PrivacyInfo.xcprivacy", .data = opts.ios_privacy orelse iosplist.privacy_manifest });
    const how = sign orelse return 0;
    if (@import("builtin").os.tag != .macos) {
        try err.print("ztk bundle: an iOS app is signed with codesign on macOS; this app is not signed\n", .{});
        return 0;
    }
    const identity = how.identity orelse {
        // An ad hoc signature: the simulator accepts it, a device does not.
        if (!std.mem.endsWith(u8, target, "-simulator")) try err.print("ztk bundle: the app has an ad hoc signature, which a device refuses: give --ios-identity and --ios-profile\n", .{});
        return codesign(io, a, err, &.{ "codesign", "--force", "--sign", "-", out_path });
    };
    const profile_path = how.profile orelse {
        try err.print("ztk bundle: --ios-identity needs --ios-profile\n", .{});
        return 1;
    };
    const profile_bytes = cwd.readFileAlloc(io, profile_path, a, .limited(1 << 20)) catch |e| {
        try err.print("ztk bundle: {s}: {s}\n", .{ profile_path, @errorName(e) });
        return 1;
    };
    try app.writeFile(io, .{ .sub_path = "embedded.mobileprovision", .data = profile_bytes });
    // The plist in the profile, which `security cms` reads from its CMS envelope.
    const r = std.process.run(a, io, .{ .argv = &.{ "security", "cms", "-D", "-i", profile_path } }) catch |e| {
        try err.print("ztk bundle: security cms: {s}\n", .{@errorName(e)});
        return 1;
    };
    if (r.term != .exited or r.term.exited != 0) {
        try err.print("ztk bundle: {s} is no provisioning profile\n", .{profile_path});
        return 1;
    }
    const ents = profileEntitlements(a, r.stdout, opts.id) catch |e| {
        try err.print("ztk bundle: {s}: {s}\n", .{ profile_path, switch (e) {
            error.NoEntitlements => "the profile has no entitlements",
            error.WrongAppId => "the application identifier of the profile does not match the bundle identifier (--id)",
            else => @errorName(e),
        } });
        return 1;
    };
    const ents_path = try std.fmt.allocPrint(a, "{s}.entitlements", .{out_path});
    try cwd.writeFile(io, .{ .sub_path = ents_path, .data = ents });
    defer cwd.deleteFile(io, ents_path) catch {};
    return codesign(io, a, err, &.{ "codesign", "--force", "--sign", identity, "--entitlements", ents_path, "--timestamp=none", out_path });
}

/// The signature of an iOS app: an identity of the keychain and the
/// provisioning profile that allows it on a device. Null fields: an ad
/// hoc signature.
pub const IosSign = struct {
    identity: ?[]const u8 = null,
    profile: ?[]const u8 = null,
};

fn codesign(io: Io, a: std.mem.Allocator, err: *Io.Writer, argv: []const []const u8) !u8 {
    const r = std.process.run(a, io, .{ .argv = argv }) catch |e| {
        try err.print("ztk bundle: codesign: {s}; the app is not signed\n", .{@errorName(e)});
        return 1;
    };
    if (r.term != .exited or r.term.exited != 0) {
        try err.print("ztk bundle: codesign failed: {s}", .{r.stderr});
        return 1;
    }
    return 0;
}

/// The entitlements of the app, from the dictionary `Entitlements` of the
/// plist of a provisioning profile. The `application-identifier` of the
/// profile is the team prefix and a pattern: `PREFIX.*`, `PREFIX.org.x.*`,
/// or `PREFIX.ID`. The app gets `PREFIX.ID` for its bundle identifier
/// `id`, and an error when the pattern does not match `id`.
pub fn profileEntitlements(a: std.mem.Allocator, plist_text: []const u8, id: []const u8) ![]u8 {
    const key = "<key>Entitlements</key>";
    const at = std.mem.indexOf(u8, plist_text, key) orelse return error.NoEntitlements;
    const open = std.mem.indexOfPos(u8, plist_text, at + key.len, "<dict>") orelse return error.NoEntitlements;
    // The end of the dictionary: the `</dict>` at depth 0.
    var depth: usize = 0;
    var k = open;
    const end = while (k < plist_text.len) : (k += 1) {
        if (std.mem.startsWith(u8, plist_text[k..], "<dict>")) depth += 1;
        if (std.mem.startsWith(u8, plist_text[k..], "</dict>")) {
            depth -= 1;
            if (depth == 0) break k + "</dict>".len;
        }
    } else return error.NoEntitlements;
    const dict = plist_text[open..end];
    const app_key = "<key>application-identifier</key>";
    const ak = std.mem.indexOf(u8, dict, app_key) orelse return error.NoEntitlements;
    const so = (std.mem.indexOfPos(u8, dict, ak, "<string>") orelse return error.NoEntitlements) + "<string>".len;
    const se = std.mem.indexOfPos(u8, dict, so, "</string>") orelse return error.NoEntitlements;
    const value = dict[so..se];
    const dot = std.mem.indexOfScalar(u8, value, '.') orelse return error.WrongAppId;
    const pattern = value[dot + 1 ..];
    const matches = if (std.mem.endsWith(u8, pattern, "*")) std.mem.startsWith(u8, id, pattern[0 .. pattern.len - 1]) else std.mem.eql(u8, pattern, id);
    if (!matches) return error.WrongAppId;
    return std.fmt.allocPrint(a,
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        \\<plist version="1.0">
        \\{s}{s}.{s}{s}
        \\</plist>
        \\
    , .{ dict[0..so], value[0..dot], id, dict[se..] });
}

/// Writes `Name.ipa`: a zip of `Payload/Name.app`, the signed app for a
/// device.
fn iosIpa(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, out_path: []const u8, target: []const u8, runner: ?[]const u8, opts: Options, allow: []const u8, tcl: TclVersion, limits: []const u8, files: []const []const u8, sign: IosSign) !u8 {
    if (@import("builtin").os.tag != .macos) {
        try err.print("ztk bundle: an .ipa is signed with codesign, which runs only on macOS\n", .{});
        return 1;
    }
    const work = try std.fmt.allocPrint(a, "{s}.d", .{out_path});
    const cwd = Io.Dir.cwd();
    cwd.deleteTree(io, work) catch {};
    defer cwd.deleteTree(io, work) catch {};
    const app_path = try std.fmt.allocPrint(a, "{s}/Payload/{s}.app", .{ work, opts.name });
    const status = try iosApp(io, a, env, err, app_path, target, runner, opts, allow, tcl, limits, files, sign);
    if (status != 0) return status;
    cwd.deleteFile(io, out_path) catch {};
    const payload = try std.fmt.allocPrint(a, "{s}/Payload", .{work});
    const r = std.process.run(a, io, .{ .argv = &.{ "ditto", "-c", "-k", "--keepParent", payload, out_path } }) catch |e| {
        try err.print("ztk bundle: ditto: {s}\n", .{@errorName(e)});
        return 1;
    };
    if (r.term != .exited or r.term.exited != 0) {
        try err.print("ztk bundle: ditto failed: {s}", .{r.stderr});
        return 1;
    }
    return 0;
}

// ---- The icon set ----

/// Reads the files of `--ios-plist` and `--ios-privacy` into `opts`.
/// False after an error, which goes to `err`.
fn iosFiles(io: Io, a: std.mem.Allocator, err: *Io.Writer, opts: *Options, plist_path: ?[]const u8, privacy_path: ?[]const u8) !bool {
    const cwd = Io.Dir.cwd();
    if (plist_path) |p| {
        const text = cwd.readFileAlloc(io, p, a, .limited(1 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ p, @errorName(e) });
            return false;
        };
        const inside = plistxml.keys(text) orelse {
            try err.print("ztk bundle: {s}: no dictionary: --ios-plist is a plist in XML with the keys to add\n", .{p});
            return false;
        };
        if (iosplist.checkExtra(inside)) |k| {
            try err.print("ztk bundle: {s}: ztk bundle writes the key {s} itself\n", .{ p, k });
            return false;
        }
        opts.ios_plist_keys = inside;
    }
    if (privacy_path) |p| {
        const text = cwd.readFileAlloc(io, p, a, .limited(1 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ p, @errorName(e) });
            return false;
        };
        if (plistxml.keys(text) == null) {
            try err.print("ztk bundle: {s}: no dictionary: --ios-privacy is a privacy manifest in XML\n", .{p});
            return false;
        }
        opts.ios_privacy = text;
    }
    return true;
}

/// The PNG of the icon of an iOS app from the file `path`: 1024 pixels,
/// on white, with no alpha (`bundle/iosicon.zig`). Null after an error.
fn iosIconPng(io: Io, a: std.mem.Allocator, err: *Io.Writer, path: []const u8) !?[]const u8 {
    const bytes = Io.Dir.cwd().readFileAlloc(io, path, a, .limited(64 << 20)) catch |e| {
        try err.print("ztk bundle: {s}: {s}\n", .{ path, @errorName(e) });
        return null;
    };
    const src = iconSource(a, bytes) catch |e| {
        try err.print("ztk bundle: {s}: {s}: {s}\n", .{ path, @errorName(e), icon_kinds_text });
        return null;
    };
    if (src.biggest() < 1024) try err.print("ztk bundle: {s}: {d} pixels; the App Store wants an icon of 1024 pixels, so ztk scales it up\n", .{ path, src.biggest() });
    const img = try src.at(a, 1024);
    iosicon.flatten(img.pixels);
    return try png.encode(a, img);
}

/// The kinds of an `.icns` file and their sizes in pixels.
const icon_kinds = [_]struct { *const [4]u8, u32 }{
    .{ "icp4", 16 },  .{ "icp5", 32 },  .{ "ic11", 32 },   .{ "icp6", 64 },
    .{ "ic12", 64 },  .{ "ic07", 128 }, .{ "ic08", 256 },  .{ "ic13", 256 },
    .{ "ic09", 512 }, .{ "ic14", 512 }, .{ "ic10", 1024 },
};

/// The text of an error of `--icon`.
const icon_kinds_text = "the icon is an 8-bit RGBA PNG or an SVG file";

/// The image of `--icon`: a PNG, scaled to each size, or an SVG, drawn
/// at each size so each one is sharp.
pub const IconSource = union(enum) {
    raster: Image,
    svg: []const u8,

    /// The biggest size of the source: the side of a PNG, and 1024 for
    /// an SVG, the biggest icon of a target.
    pub fn biggest(s: IconSource) u32 {
        return switch (s) {
            .raster => |r| @max(r.width, r.height),
            .svg => 1024,
        };
    }

    /// A square image of `size` pixels with the source in the middle.
    pub fn at(s: IconSource, gpa: std.mem.Allocator, size: u32) !Image {
        switch (s) {
            .raster => |r| return scale(gpa, r, size),
            .svg => |bytes| {
                // The longer side of the drawing gets `size`; `scale` then
                // puts it in the middle of the square.
                const probe = try svg.decode(gpa, bytes, .{ .scale_to_width = 1 });
                gpa.free(probe.pixels);
                const opts: svg.Options = if (probe.height > probe.width) .{ .scale_to_height = size } else .{ .scale_to_width = size };
                const img = try svg.decode(gpa, bytes, opts);
                if (img.width == size and img.height == size) return img;
                defer gpa.free(img.pixels);
                return scale(gpa, img, size);
            },
        }
    }

    pub fn deinit(s: IconSource, gpa: std.mem.Allocator) void {
        if (s == .raster) gpa.free(s.raster.pixels);
    }
};

/// Reads the bytes of `--icon`: an SVG file, or else a PNG.
pub fn iconSource(gpa: std.mem.Allocator, bytes: []const u8) !IconSource {
    if (svg.isSvg(bytes)) {
        // A drawing that does not decode is an error here, before a size.
        const img = try svg.decode(gpa, bytes, .{ .scale_to_width = 16 });
        gpa.free(img.pixels);
        return .{ .svg = bytes };
    }
    return .{ .raster = try png.decode(gpa, bytes) };
}

/// An `.icns` file of PNG images from one PNG or SVG, for each size up to
/// the size of the source.
pub fn icns(gpa: std.mem.Allocator, icon_bytes: []const u8) ![]u8 {
    const src = try iconSource(gpa, icon_bytes);
    defer src.deinit(gpa);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, "icns\x00\x00\x00\x00");
    const big = src.biggest();
    for (icon_kinds) |k| {
        if (k[1] > big and k[1] != 16) continue;
        const img = try src.at(gpa, k[1]);
        defer gpa.free(img.pixels);
        const data = try png.encode(gpa, img);
        defer gpa.free(data);
        try out.appendSlice(gpa, k[0]);
        var len: [4]u8 = undefined;
        std.mem.writeInt(u32, &len, @intCast(data.len + 8), .big);
        try out.appendSlice(gpa, &len);
        try out.appendSlice(gpa, data);
    }
    std.mem.writeInt(u32, out.items[4..8], @intCast(out.items.len), .big);
    return out.toOwnedSlice(gpa);
}

/// A square image of `size` pixels: the source fits in it with its shape,
/// in the middle, with the mean of the source pixels under each target
/// pixel. The colors are weighted by alpha.
pub fn scale(gpa: std.mem.Allocator, src: Image, size: u32) !Image {
    const px = try gpa.alloc(u8, @as(usize, size) * size * 4);
    @memset(px, 0);
    const big: f64 = @floatFromInt(@max(src.width, src.height));
    const f: f64 = big / @as(f64, @floatFromInt(size));
    // The offset of the source in a square of side `big`.
    const ox = (big - @as(f64, @floatFromInt(src.width))) / 2;
    const oy = (big - @as(f64, @floatFromInt(src.height))) / 2;
    var y: u32 = 0;
    while (y < size) : (y += 1) {
        var x: u32 = 0;
        while (x < size) : (x += 1) {
            const x0 = @as(f64, @floatFromInt(x)) * f - ox;
            const y0 = @as(f64, @floatFromInt(y)) * f - oy;
            var acc: [4]f64 = @splat(0);
            var n: f64 = 0;
            const sx0: i64 = @intFromFloat(@floor(x0));
            const sy0: i64 = @intFromFloat(@floor(y0));
            const sx1: i64 = @max(sx0 + 1, @as(i64, @intFromFloat(@ceil(x0 + f))));
            const sy1: i64 = @max(sy0 + 1, @as(i64, @intFromFloat(@ceil(y0 + f))));
            var sy = sy0;
            while (sy < sy1) : (sy += 1) {
                var sx = sx0;
                while (sx < sx1) : (sx += 1) {
                    n += 1;
                    if (sx < 0 or sy < 0 or sx >= src.width or sy >= src.height) continue;
                    const i: usize = (@as(usize, @intCast(sy)) * src.width + @as(usize, @intCast(sx))) * 4;
                    const a: f64 = @floatFromInt(src.pixels[i + 3]);
                    for (0..3) |c| acc[c] += @as(f64, @floatFromInt(src.pixels[i + c])) * a;
                    acc[3] += a;
                }
            }
            const o: usize = (@as(usize, y) * size + x) * 4;
            if (acc[3] > 0) {
                for (0..3) |c| px[o + c] = @intFromFloat(@round(acc[c] / acc[3]));
                px[o + 3] = @intFromFloat(@round(acc[3] / n));
            }
        }
    }
    return .{ .width = size, .height = size, .pixels = px };
}

// ---- The command ----

fn isMachO(bytes: []const u8) bool {
    if (bytes.len < 4) return false;
    const m = std.mem.readInt(u32, bytes[0..4], .little);
    // MH_MAGIC_64, and FAT_MAGIC as the file stores it (big-endian).
    return m == 0xfeedfacf or m == 0xbebafeca;
}

/// The default bundle identifier: org.ztk. and the letters and digits of
/// the name in lower case.
/// A new folder `PREFIX-HEX` in the temporary folder `tmp`, with a
/// random name, made by this call alone (it fails when the name exists)
/// and open only to the user. Another user of a shared /tmp cannot put
/// a link or a file in its place before the build writes to it.
pub fn privateTemp(io: std.Io, a: std.mem.Allocator, tmp: []const u8, prefix: []const u8) ![]const u8 {
    const perm: std.Io.Dir.Permissions = if (@import("builtin").os.tag == .windows) .default_dir else .fromMode(0o700);
    var tries: u32 = 0;
    while (true) : (tries += 1) {
        var raw: [8]u8 = undefined;
        io.random(&raw);
        const path = try std.fmt.allocPrint(a, "{s}{c}{s}-{x}", .{ tmp, std.fs.path.sep, prefix, &raw });
        std.Io.Dir.cwd().createDir(io, path, perm) catch |e| switch (e) {
            error.PathAlreadyExists => if (tries < 8) continue else return e,
            else => return e,
        };
        return path;
    }
}

test "privateTemp: a new folder of the user only" {
    const io = std.testing.io;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", arena.allocator());
    const one = try privateTemp(io, arena.allocator(), base, "ztk-x");
    const two = try privateTemp(io, arena.allocator(), base, "ztk-x");
    try std.testing.expect(!std.mem.eql(u8, one, two));
    if (@import("builtin").os.tag != .windows) {
        const st = try std.Io.Dir.cwd().statFile(io, one, .{});
        try std.testing.expectEqual(@as(std.posix.mode_t, 0o700), st.permissions.toMode() & 0o777);
    }
}

pub fn defaultId(a: std.mem.Allocator, name: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "org.ztk.");
    for (name) |c| if (std.ascii.isAlphanumeric(c)) try out.append(a, std.ascii.toLower(c));
    if (out.items.len == 8) try out.appendSlice(a, "app");
    return out.toOwnedSlice(a);
}

fn copyTree(io: Io, a: std.mem.Allocator, src: []const u8, dest_root: Io.Dir, dest: []const u8) !void {
    const cwd = Io.Dir.cwd();
    var dir = cwd.openDir(io, src, .{ .iterate = true }) catch |e| switch (e) {
        error.NotDir => {
            try cwd.copyFile(src, dest_root, dest, io, .{ .make_path = true });
            return;
        },
        else => return e,
    };
    defer dir.close(io);
    var walker = try dir.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const to = try std.fs.path.join(a, &.{ dest, entry.path });
        try dir.copyFile(entry.path, dest_root, to, io, .{ .make_path = true });
    }
}

/// The names in `app/` of the main script and of each other file or
/// folder. The names are relative to the deepest folder that has the
/// folder of the main script and each file and folder, so a path relative
/// to the main script in the source tree is the same path in the app. A
/// folder that is that root gives the name "" (its files go in at the
/// top). A path on another Windows drive gets its last part.
fn layout(io: Io, a: std.mem.Allocator, paths: []const []const u8) ![]const []const u8 {
    const cwd_path = try std.process.currentPathAlloc(io, a);
    const abs = try a.alloc([]const u8, paths.len);
    for (paths, abs) |p, *slot| slot.* = try std.fs.path.resolve(a, &.{ cwd_path, p });
    // The folder of each entry: the parent of a file, a folder itself.
    var root: []const u8 = std.fs.path.dirname(abs[0]) orelse abs[0];
    for (abs[1..]) |p| {
        const dir = if (isDir(io, p)) p else std.fs.path.dirname(p) orelse p;
        root = commonDir(root, dir);
    }
    const names = try a.alloc([]const u8, paths.len);
    for (abs, names, paths) |p, *slot, given| {
        const rel = try std.fs.path.relativeAlloc(a, cwd_path, null, root, p);
        const clean = try std.mem.replaceOwned(u8, a, rel, "\\", "/");
        slot.* = if (clean.len == 0 or safeRelative(clean)) clean else std.fs.path.basename(std.mem.trimEnd(u8, given, "/\\"));
    }
    return names;
}

fn isDir(io: Io, p: []const u8) bool {
    var d = Io.Dir.cwd().openDir(io, p, .{}) catch return false;
    d.close(io);
    return true;
}

/// The longest folder path that is a prefix of `x` and of `y` at a
/// separator. Both paths are absolute and resolved.
fn commonDir(x: []const u8, y: []const u8) []const u8 {
    var end: usize = 0;
    var k: usize = 0;
    while (k < x.len and k < y.len and x[k] == y[k]) : (k += 1) {
        if (std.fs.path.isSep(x[k])) end = k;
    }
    // The whole of the shorter path is a folder when the other path goes on with a separator there.
    if ((k == x.len and (k == y.len or std.fs.path.isSep(y[k]))) or (k == y.len and std.fs.path.isSep(x[k]))) end = k;
    // A root ("/" or "C:\") keeps its separator.
    if (end == 0 or (end == 2 and x.len > 2 and x[1] == ':')) end += 1;
    return x[0..@min(end, x.len)];
}

/// Runs `ztk bundle`. `args` are the words after `bundle`. Gives the exit code.
pub fn run(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, args: []const [:0]const u8, err: *Io.Writer) !u8 {
    return runWords(io, a, env, args, err) catch |e| switch (e) {
        // `sameBuild` has printed the message.
        error.OtherBuild => 1,
        else => e,
    };
}

fn runWords(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, args: []const [:0]const u8, err: *Io.Writer) !u8 {
    rt = .{ .env = env, .err = err, .consent = runtimes.consentOf(env, false) };
    var strip: ztcl.stripbuild.Flags = .{};
    var output: ?[]const u8 = null;
    var name: ?[]const u8 = null;
    var id: ?[]const u8 = null;
    var version_flag: ?[]const u8 = null;
    var icon: ?[]const u8 = null;
    var description: ?[]const u8 = null;
    var page: ?[]const u8 = null;
    var allow_flag: ?[]const u8 = null;
    var tcl_flag: ?TclVersion = null;
    var limits: []const u8 = "";
    var menu_bar_only = false;
    var background_audio = false;
    var documents = false;
    var bonjour: std.ArrayList([]const u8) = .empty;
    var runner: ?[]const u8 = null;
    var sign_cert: ?[]const u8 = null;
    var sign_key: ?[]const u8 = null;
    var sign_identity: ?[]const u8 = null;
    var profile: ?[]const u8 = null;
    var ios_plist: ?[]const u8 = null;
    var ios_privacy: ?[]const u8 = null;
    var target: ?[]const u8 = null;
    var sign = true;
    var mac_identity: ?[]const u8 = null;
    var notary: ?[]const u8 = null;
    var sign_dry = false;
    var console = false;
    var desktop = false;
    var force = false;
    var split = false;
    var serve = false;
    var open_browser = true;
    var port: ?u16 = null;
    var screen: ?piimage.Screen = null;
    var wifi_dir: ?[]const u8 = null;
    var version_code: u32 = 1;
    var schemes: std.ArrayList([]const u8) = .empty;
    var file_types: std.ArrayList([]const u8) = .empty;
    // The document types of --file-type and of the project (ztk#2346).
    var doc_types: std.ArrayList(opentypes.DocType) = .empty;
    var files: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg: []const u8 = args[i];
        const value: ?[]const u8 = if (i + 1 < args.len) args[i + 1] else null;
        if (try strip.parse(a, args, &i)) continue;
        const slot: ?*?[]const u8 = if (std.mem.eql(u8, arg, "-o")) &output else if (std.mem.eql(u8, arg, "--target")) &target else if (std.mem.eql(u8, arg, "--name")) &name else if (std.mem.eql(u8, arg, "--id")) &id else if (std.mem.eql(u8, arg, "--icon")) &icon else if (std.mem.eql(u8, arg, "--description")) &description else if (std.mem.eql(u8, arg, "--page")) &page else if (std.mem.eql(u8, arg, "--runner")) &runner else if (std.mem.eql(u8, arg, "--sign-cert")) &sign_cert else if (std.mem.eql(u8, arg, "--sign-key")) &sign_key else if (std.mem.eql(u8, arg, "--ios-identity")) &sign_identity else if (std.mem.eql(u8, arg, "--ios-profile")) &profile else if (std.mem.eql(u8, arg, "--ios-plist")) &ios_plist else if (std.mem.eql(u8, arg, "--ios-privacy")) &ios_privacy else if (std.mem.eql(u8, arg, "--mac-identity")) &mac_identity else if (std.mem.eql(u8, arg, "--notarize")) &notary else null;
        if (slot) |s| {
            s.* = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            i += 1;
        } else if (std.mem.eql(u8, arg, "--version") or std.mem.eql(u8, arg, "--allow")) {
            const v = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            if (arg[2] == 'v') version_flag = v else allow_flag = v;
            i += 1;
        } else if (std.mem.eql(u8, arg, "--tcl")) {
            const v = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            tcl_flag = TclVersion.parse(v) orelse return usageError(err, "ztk bundle: --tcl needs 8.6, 9.0, or 9.1\n", .{});
            i += 1;
        } else if (std.mem.eql(u8, arg, "--background")) {
            const v = value orelse return usageError(err, "ztk bundle: --background needs a value\n", .{});
            if (!std.mem.eql(u8, v, "audio")) return usageError(err, "ztk bundle: bad background \"{s}\": must be audio\n", .{v});
            background_audio = true;
            i += 1;
        } else if (std.mem.eql(u8, arg, "--bonjour")) {
            const v = value orelse return usageError(err, "ztk bundle: --bonjour needs a value\n", .{});
            if (!checkServiceType(v)) return usageError(err, "ztk bundle: bad service type \"{s}\": must be _NAME._tcp or _NAME._udp\n", .{v});
            try bonjour.append(a, v);
            i += 1;
        } else if (std.mem.eql(u8, arg, "--documents")) {
            documents = true;
        } else if (std.mem.eql(u8, arg, "--menu-bar-only")) {
            menu_bar_only = true;
        } else if (std.mem.eql(u8, arg, "--yes")) {
            if (rt.consent != .never) rt.consent = .yes;
        } else if (std.mem.eql(u8, arg, "--offline")) {
            rt.consent = .never;
        } else if (std.mem.eql(u8, arg, "--no-sign")) {
            sign = false;
        } else if (std.mem.eql(u8, arg, "--sign-dry-run")) {
            sign_dry = true;
        } else if (std.mem.eql(u8, arg, "--console")) {
            console = true;
        } else if (std.mem.eql(u8, arg, "--desktop")) {
            desktop = true;
        } else if (std.mem.eql(u8, arg, "--url-scheme") or std.mem.eql(u8, arg, "--file-type")) {
            const v = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            if (arg[2] == 'u') {
                if (!opentypes.checkScheme(v)) return usageError(err, "ztk bundle: bad URL scheme \"{s}\": lowercase letters, digits, +, -, and ., from a letter\n", .{v});
                try schemes.append(a, v);
            } else {
                if (!opentypes.checkType(v)) return usageError(err, "ztk bundle: bad file type \"{s}\": an extension of letters and digits, with no dot\n", .{v});
                try file_types.append(a, v);
                try doc_types.append(a, try opentypes.DocType.ofExt(a, v));
            }
            i += 1;
        } else if (std.mem.eql(u8, arg, "--force")) {
            force = true;
        } else if (std.mem.eql(u8, arg, "--split")) {
            split = true;
        } else if (std.mem.eql(u8, arg, "--serve")) {
            serve = true;
        } else if (std.mem.eql(u8, arg, "--no-open")) {
            open_browser = false;
        } else if (std.mem.eql(u8, arg, "--wifi")) {
            wifi_dir = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            i += 1;
        } else if (std.mem.eql(u8, arg, "--screen")) {
            const v = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            screen = parseScreen(v) orelse return usageError(err, "ztk bundle: --screen needs WIDTHxHEIGHT, such as 800x480\n", .{});
            i += 1;
        } else if (std.mem.eql(u8, arg, "--port")) {
            const v = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            port = std.fmt.parseInt(u16, v, 10) catch return usageError(err, "ztk bundle: --port needs a number from 0 to 65535\n", .{});
            i += 1;
        } else if (std.mem.eql(u8, arg, "--version-code")) {
            const v = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            version_code = std.fmt.parseInt(u32, v, 10) catch return usageError(err, "ztk bundle: --version-code needs a number from 1 to 2100000000\n", .{});
            if (version_code == 0 or version_code > 2100000000) return usageError(err, "ztk bundle: --version-code needs a number from 1 to 2100000000\n", .{});
            i += 1;
        } else if (ztcl.limitflags.isFlag(arg)) {
            // A limit flag of threads, for the app: the manifest or
            // ztk.conf has it.
            const v = value orelse return usageError(err, "ztk bundle: {s} needs a value\n", .{arg});
            var check: ztcl.thread.Limits = .{};
            ztcl.limitflags.parse(&check, arg, v) catch return usageError(err, "ztk bundle: {s} needs a number: \"{s}\"\n", .{ arg, v });
            limits = if (limits.len == 0) try std.fmt.allocPrint(a, "{s} {s}", .{ arg, v }) else try std.fmt.allocPrint(a, "{s} {s} {s}", .{ limits, arg, v });
            i += 1;
        } else if (arg.len > 1 and arg[0] == '-') {
            return usageError(err, "ztk bundle: unknown flag {s}\n", .{arg});
        } else try files.append(a, arg);
    }
    // With no script, the project file of the current folder gives the
    // script, the files, and the values that no flag gave (ztk#906).
    if (files.items.len == 0) {
        Io.Dir.cwd().access(io, "ztcl.project", .{}) catch return usageError(err, "ztk bundle: needs a main script, or a ztcl.project in this folder\n", .{});
        const proj = try ztcl.runcmd.readProject(io, a, Io.Dir.cwd(), "ztk bundle", err) orelse return 1;
        if (proj.kind == .library) return usageError(err, "ztk bundle: a library has no main script\n", .{});
        const m = proj.main orelse return usageError(err, "ztk bundle: the project file has no main\n", .{});
        try files.append(a, m);
        try files.appendSlice(a, proj.files);
        try files.appendSlice(a, proj.data);
        if (name == null) name = proj.name;
        if (id == null) id = proj.id;
        if (icon == null) icon = proj.icon;
        if (version_flag == null) version_flag = proj.version;
        if (tcl_flag == null) tcl_flag = proj.tcl;
        if (allow_flag == null) allow_flag = try std.mem.join(a, ",", proj.allow);
        if (proj.exec_env) |words| exec_env = words;
        var exts: std.ArrayList(ztcl.runcmd.File) = .empty;
        if (!try @import("runproject.zig").addExtensions(io, a, Io.Dir.cwd(), "ztk bundle", proj, env, true, &exts, err)) return 1;
        if (exts.items.len > 0) {
            const list = try a.alloc(appbin.File, exts.items.len);
            for (exts.items, list) |e, *f| f.* = .{ .name = e.name, .data = e.data };
            ext_files = list;
        }
        // The background of the target of this bundle.
        const ios = (if (target) |tg| isIosTarget(tg) else false) or std.mem.endsWith(u8, output orelse "", ".ipa");
        const android = (if (target) |tg| apk.abiOf(tg) != null else false) or std.mem.endsWith(u8, output orelse "", ".apk");
        for (proj.targets) |pt| if ((pt.platform == .ios and ios) or (pt.platform == .android and android)) {
            for (pt.background) |w| if (std.mem.eql(u8, w, "audio")) {
                background_audio = true;
            };
        };
        // The document types: the key documents of the project, then the
        // key documents of the target of this bundle. A ztcl that reads
        // only the key of a target has no field documents in Project.
        // A ztcl with documentsOf: the list of a target takes the place of
        // the list of the project.
        if (comptime @hasDecl(ztcl.project, "documentsOf")) {
            const list = if (ios) ztcl.project.documentsOf(proj, .ios) else if (android) ztcl.project.documentsOf(proj, .android) else proj.documents;
            for (list) |d| if (!try addDocType(a, err, &doc_types, d)) return 1;
        } else {
            if (@hasField(@TypeOf(proj), "documents")) for (proj.documents) |d| {
                if (!try addDocType(a, err, &doc_types, d)) return 1;
            };
            for (proj.targets) |pt| if ((pt.platform == .ios and ios) or (pt.platform == .android and android)) {
                for (pt.documents) |d| if (!try addDocType(a, err, &doc_types, d)) return 1;
            };
        }
    }
    const allow = allow_flag orelse "file,channels,clock";
    if (ext_files.len > 0 and (if (target) |tg| std.mem.eql(u8, tg, "web") else false))
        return usageError(err, "ztk bundle: the extensions of a project are not in a web bundle yet\n", .{});
    if (documents and !((if (target) |tg| isIosTarget(tg) else false) or std.mem.endsWith(u8, output orelse "", ".ipa")))
        return usageError(err, "ztk bundle: --documents is for an iOS app: give --target aarch64-ios or an iOS simulator target\n", .{});
    if (bonjour.items.len > 0) {
        if (!((if (target) |tg| isIosTarget(tg) else false) or std.mem.endsWith(u8, output orelse "", ".ipa")))
            return usageError(err, "ztk bundle: --bonjour is for an iOS app: give --target aarch64-ios or an iOS simulator target\n", .{});
        const caps = (parseGrants(allow) orelse Grants{}).caps;
        if (caps & @backingInt(Capability.device) == 0) return usageError(err, "ztk bundle: --bonjour needs the capability device in --allow\n", .{});
    }
    if (background_audio) {
        const ios = (if (target) |tg| isIosTarget(tg) else false) or std.mem.endsWith(u8, output orelse "", ".ipa");
        const android = (if (target) |tg| apk.abiOf(tg) != null else false) or std.mem.endsWith(u8, output orelse "", ".apk");
        if (!ios and !android)
            return usageError(err, "ztk bundle: --background is for an iOS app or an Android app: give an iOS or Android --target\n", .{});
        var caps = std.mem.tokenizeScalar(u8, allow, ',');
        const has = while (caps.next()) |c| {
            if (std.mem.eql(u8, std.mem.trim(u8, c, " "), "audio")) break true;
        } else false;
        if (!has) return usageError(err, "ztk bundle: --background audio needs the capability audio in --allow\n", .{});
    }
    const version = version_flag orelse "1.0";
    const tcl = tcl_flag orelse TclVersion.host_default;
    if (if (target) |tg| std.mem.eql(u8, tg, "pi-zero2") else false) {
        if (files.items.len == 0) return usageError(err, "ztk bundle: needs a main script\n", .{});
        if (exec_env != null) return usageError(err, "ztk bundle: the key exec_env of ztcl.project is not in a card of --target pi-zero2 yet\n", .{});
        const o = output orelse return usageError(err, "ztk bundle: --target pi-zero2 needs -o NAME.img\n", .{});
        if (parseGrants(allow) == null) return usageError(err, "ztk bundle: unknown capability in \"{s}\"\n", .{allow});
        return piCard(io, a, env, err, .{ .out_path = o, .runner = runner, .allow = allow, .screen = screen, .wifi_dir = wifi_dir, .paths = files.items });
    }
    if (if (target) |tg| std.mem.eql(u8, tg, "web") else false) {
        if (files.items.len == 0) return usageError(err, "ztk bundle: needs a main script\n", .{});
        if (strip.on) return usageError(err, "ztk bundle: --strip has no web target yet\n", .{});
        if (output) |o| return webZip(io, a, env, err, .{ .out_path = o, .runner = runner, .name = name, .icon = icon, .description = description, .page = page, .force = force, .split = split, .allow = allow, .tcl = tcl, .limits = limits, .paths = files.items, .serve = if (serve) .{ .port = port orelse 8000, .open = if (open_browser) webserve.openCommand(@import("builtin").os.tag) else null } else null });
        if (serve) return usageError(err, "ztk bundle: --serve needs -o Name.zip\n", .{});
        if (!strip.check) return usageError(err, "ztk bundle: --target web needs -o Name.zip, or --check\n", .{});
        return webCheck(io, a, env, err, tcl, limits, files.items);
    }
    // With no -o, the name of the project or of --name gives the output:
    // Name.app for macOS and iOS, name.apk for Android, and the program
    // file for the other targets.
    const out_path = output orelse try defaultOut(a, name, target) orelse return usageError(err, "ztk bundle: needs -o Name.app, or --name, or a ztcl.project with a name\n", .{});
    if (parseGrants(allow) == null) return usageError(err, "ztk bundle: unknown capability in \"{s}\"\n", .{allow});
    if (std.mem.endsWith(u8, out_path, ".apk")) {
        if (strip.on) return usageError(err, "ztk bundle: --strip has no Android target yet\n", .{});
        return androidApp(io, a, env, err, .{
            .out_path = out_path,
            .target = target,
            .runner = runner,
            .name = name,
            .id = id,
            .version = version,
            .version_code = version_code,
            .allow = allow,
            .tcl = tcl,
            .limits = limits,
            .background_audio = background_audio,
            .files = files.items,
            .sign_cert = sign_cert,
            .sign_key = sign_key,
            .sign = sign,
            .icon = icon,
            .schemes = schemes.items,
            .types = doc_types.items,
        });
    }
    const ios_sign: IosSign = .{
        .identity = sign_identity orelse env.get("ZTK_IOS_SIGN_IDENTITY"),
        .profile = profile orelse env.get("ZTK_IOS_PROFILE"),
    };
    if (std.mem.endsWith(u8, out_path, ".ipa")) {
        const tg = target orelse "aarch64-ios";
        if (!std.mem.eql(u8, tg, "aarch64-ios")) return usageError(err, "ztk bundle: an .ipa is for the target aarch64-ios, and the target is {s}\n", .{tg});
        if (ios_sign.identity == null or ios_sign.profile == null) return usageError(err, "ztk bundle: an .ipa needs --ios-identity and --ios-profile, or ZTK_IOS_SIGN_IDENTITY and ZTK_IOS_PROFILE\n", .{});
        const base = std.fs.path.basename(out_path);
        const app_name = name orelse base[0 .. base.len - 4];
        if (app_name.len == 0) return usageError(err, "ztk bundle: bad name \"{s}\"\n", .{app_name});
        var opts: Options = .{ .name = app_name, .id = id orelse try defaultId(a, app_name), .version = version, .background_audio = background_audio, .microphone = wantsMic(allow), .opens = .{ .schemes = schemes.items, .types = doc_types.items, .documents = documents }, .bonjour = bonjour.items };
        if (icon) |p| opts.ios_icon = try iosIconPng(io, a, err, p) orelse return 1;
        if (!try iosFiles(io, a, err, &opts, ios_plist, ios_privacy)) return 1;
        return iosIpa(io, a, env, err, out_path, tg, runner, opts, allow, tcl, limits, files.items, ios_sign);
    }
    if ((ios_plist != null or ios_privacy != null) and !(if (target) |tg| isIosTarget(tg) else false))
        return usageError(err, "ztk bundle: --ios-plist and --ios-privacy are for an iOS app: give --target aarch64-ios or an iOS simulator target\n", .{});
    if ((schemes.items.len > 0 or (file_types.items.len > 0 and !desktop)) and (!std.mem.endsWith(u8, std.mem.trimEnd(u8, out_path, "/"), ".app") or (if (target) |tg| std.mem.eql(u8, tg, "wasm") else false)))
        return usageError(err, "ztk bundle: --url-scheme and --file-type are for a macOS app (Name.app), an iOS app, or an Android app (.apk)\n", .{});
    if (force or split or serve or port != null or !open_browser) return usageError(err, "ztk bundle: --force, --split, --serve, --port, and --no-open are for --target web\n", .{});
    if (if (target) |tg| std.mem.eql(u8, tg, "wasm") else false) {
        if (strip.on) return usageError(err, "ztk bundle: --strip has no wasm target yet\n", .{});
        return wasmBundle(io, a, err, out_path, runner, allow, tcl, limits, files.items);
    }
    const is_app = std.mem.endsWith(u8, std.mem.trimEnd(u8, out_path, "/"), ".app");
    if (!is_app) {
        const tg = target orelse ztcl.buildnative.hostTarget();
        if (desktop and !std.mem.endsWith(u8, tg, "-linux")) return usageError(err, "ztk bundle: --desktop is for a Linux target, and the target is {s}\n", .{tg});
        if ((sign_cert == null) != (sign_key == null)) return usageError(err, "ztk bundle: --sign-cert and --sign-key go together\n", .{});
        if (sign_cert != null and !std.mem.endsWith(u8, tg, "-windows")) return usageError(err, "ztk bundle: --sign-cert is for a Windows target, and the target is {s}\n", .{tg});
        const win: WinOpts = .{ .name = name, .version = version, .icon = icon, .console = console, .sign_cert = sign_cert, .sign_key = sign_key };
        if (strip.on) {
            if ((strip.check or strip.profile) and !std.mem.eql(u8, tg, ztcl.buildnative.hostTarget()))
                return usageError(err, "ztk bundle: --check and --profile run the program, so they need the target of this computer\n", .{});
            runner = try stripRuntime(io, a, env, &strip, tg, runner, allow, tcl, limits, files.items, win, err) orelse return 1;
        } else if (strip.check or strip.profile or strip.keep.items.len > 0 or strip.drop.items.len > 0 or strip.trust) {
            return usageError(err, "ztk bundle: --keep, --drop-module, --trust-scan, --check, and --profile need --strip\n", .{});
        }
        const status = try single(io, a, err, out_path, tg, runner, allow, tcl, limits, files.items, win);
        if (status != 0 or !desktop) return status;
        const program = std.fs.path.basename(out_path);
        return desktopFiles(io, a, err, out_path, name, icon, id orelse try defaultId(a, name orelse program), doc_types.items);
    }
    if (strip.on) return usageError(err, "ztk bundle: --strip makes one program file: leave out .app\n", .{});
    const mac_sign: MacSign = .{ .identity = mac_identity orelse env.get("ZTK_MAC_SIGN_IDENTITY"), .notary = notary, .dry = sign_dry };
    if (mac_sign.identity != null or notary != null or sign_dry) {
        if (target) |tg| if (isIosTarget(tg)) return usageError(err, "ztk bundle: --mac-identity, --notarize, and --sign-dry-run are for a Mac app; an iOS app has --ios-identity\n", .{});
        if (!sign) return usageError(err, "ztk bundle: --no-sign leaves the app unsigned, so it goes with no --mac-identity, --notarize, or --sign-dry-run\n", .{});
        if (mac_sign.identity == null) return usageError(err, "ztk bundle: --notarize and --sign-dry-run need --mac-identity (or ZTK_MAC_SIGN_IDENTITY)\n", .{});
        if (!sign_dry and @import("builtin").os.tag != .macos) return usageError(err, "ztk bundle: --mac-identity runs codesign, which only macOS has; --sign-dry-run prints the commands\n", .{});
    }
    if (target) |tg| if (!std.mem.endsWith(u8, tg, "-macos") and !isIosTarget(tg)) {
        return usageError(err, "ztk bundle: a .app folder is for a macOS or an iOS target. Leave out .app for one program file of {s}.\n", .{tg});
    };
    const base = std.fs.path.basename(std.mem.trimEnd(u8, out_path, "/"));
    const app_name = name orelse (if (std.mem.endsWith(u8, base, ".app")) base[0 .. base.len - 4] else base);
    if (app_name.len == 0 or std.mem.indexOfAny(u8, app_name, "/\\") != null) return usageError(err, "ztk bundle: bad name \"{s}\"\n", .{app_name});
    var opts: Options = .{ .name = app_name, .id = id orelse try defaultId(a, app_name), .version = version, .menu_bar_only = menu_bar_only, .background_audio = background_audio, .microphone = wantsMic(allow), .opens = .{ .schemes = schemes.items, .types = doc_types.items, .documents = documents }, .bonjour = bonjour.items };
    if (target) |tg| if (isIosTarget(tg)) {
        if (icon) |p| opts.ios_icon = try iosIconPng(io, a, err, p) orelse return 1;
        if (!try iosFiles(io, a, err, &opts, ios_plist, ios_privacy)) return 1;
        if (ios_sign.identity != null and std.mem.endsWith(u8, tg, "-simulator")) return usageError(err, "ztk bundle: --ios-identity is for the device target aarch64-ios\n", .{});
        return iosApp(io, a, env, err, out_path, tg, runner, opts, allow, tcl, limits, files.items, if (sign) ios_sign else null);
    };

    // The program to copy: a macOS ztk.
    const cwd = Io.Dir.cwd();
    const runner_path = if (target) |tg| try runtimePath(io, a, tg, "ztk", runner) else runner orelse try std.process.executablePathAlloc(io, a);
    const exe = cwd.readFileAlloc(io, runner_path, a, .limited(512 << 20)) catch |e| {
        try err.print("ztk bundle: {s}: {s}\n", .{ runner_path, @errorName(e) });
        return 1;
    };
    if (!isMachO(exe)) {
        try err.print("ztk bundle: {s} is no macOS program. Give a macOS ztk with --runner.\n", .{runner_path});
        return 1;
    }

    // The icon set, before the first write, so a bad icon leaves no half app.
    var icon_set: ?[]const u8 = null;
    if (icon) |p| {
        const bytes = cwd.readFileAlloc(io, p, a, .limited(64 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ p, @errorName(e) });
            return 1;
        };
        icon_set = icns(a, bytes) catch |e| {
            try err.print("ztk bundle: {s}: {s}: {s}\n", .{ p, @errorName(e), icon_kinds_text });
            return 1;
        };
    }

    if (!try clearApp(io, err, out_path)) return 1;
    try cwd.createDirPath(io, out_path);
    var app = try cwd.openDir(io, out_path, .{});
    defer app.close(io);
    try app.createDirPath(io, "Contents/MacOS");
    try app.createDirPath(io, "Contents/Resources/app");
    const exe_path = try std.fs.path.join(a, &.{ "Contents/MacOS", app_name });
    try app.writeFile(io, .{ .sub_path = exe_path, .data = exe, .flags = .{ .permissions = exe_permissions } });

    const names = try layout(io, a, files.items);
    const main_name = names[0];
    try cwd.copyFile(files.items[0], app, try std.fs.path.join(a, &.{ "Contents/Resources/app", main_name }), io, .{ .make_path = true });
    for (files.items[1..], names[1..]) |f, n| {
        try copyTree(io, a, f, app, try std.fs.path.join(a, &.{ "Contents/Resources/app", n }));
    }
    const ext_line = try writeExt(io, a, app, "Contents/Resources/" ++ ext_zip);
    const conf = try std.fmt.allocPrint(a, "main={s}\nallow={s}\ntcl={s}\nlimits={s}\n{s}{s}", .{ main_name, allow, tcl.version(), limits, ext_line, try envLine(a) });
    try app.writeFile(io, .{ .sub_path = "Contents/Resources/ztk.conf", .data = conf });

    if (icon_set) |set| try app.writeFile(io, .{ .sub_path = "Contents/Resources/AppIcon.icns", .data = set });
    try app.writeFile(io, .{ .sub_path = "Contents/Info.plist", .data = try plist(a, opts, icon != null) });
    try app.writeFile(io, .{ .sub_path = "Contents/PkgInfo", .data = "APPL????" });
    // The program has the ad hoc signature of the linker, which expects a
    // signed bundle around it. An ad hoc signature of the whole app seals
    // the resources. macOS signs with codesign. The other hosts sign with
    // `machosign.zig`, which writes the same parts.
    if (!sign) return 0;
    if (mac_sign.identity) |identity| return macSign(io, a, err, out_path, identity, mac_sign);
    if (@import("builtin").os.tag != .macos) {
        signApp(io, a, app, exe_path, exe, opts.id) catch |e| {
            try err.print("ztk bundle: {s}: the signature: {s}\n", .{ runner_path, @errorName(e) });
            return 1;
        };
        return 0;
    }
    // The entitlement of the JIT, which MAP_JIT needs under a
    // signature with the hardened runtime.
    const ents_path = try std.fmt.allocPrint(a, "{s}.entitlements", .{out_path});
    try cwd.writeFile(io, .{ .sub_path = ents_path, .data = entitlements });
    defer cwd.deleteFile(io, ents_path) catch {};
    const r = std.process.run(a, io, .{ .argv = &.{ "codesign", "--force", "--sign", "-", "--entitlements", ents_path, out_path } }) catch |e| {
        try err.print("ztk bundle: codesign: {s}; the app is not signed\n", .{@errorName(e)});
        return 0;
    };
    if (r.term != .exited or r.term.exited != 0) {
        try err.print("ztk bundle: codesign failed: {s}", .{r.stderr});
        return 1;
    }
    return 0;
}

/// The signature of a Mac app with an identity: `--mac-identity`,
/// `--notarize`, and `--sign-dry-run` (#954).
const MacSign = struct {
    identity: ?[]const u8 = null,
    notary: ?[]const u8 = null,
    dry: bool = false,
};

/// The commands that sign the app `app` with `identity` and, with a
/// keychain profile, notarize it: codesign with the hardened runtime, a
/// secure timestamp, and the entitlements `ents`; then a zip by ditto,
/// `notarytool submit --wait`, and `stapler staple`. Gatekeeper opens an
/// app from another Mac only with all of them.
fn macSignSteps(a: std.mem.Allocator, app: []const u8, identity: []const u8, ents: []const u8, zip: []const u8, notary: ?[]const u8) ![]const []const []const u8 {
    var steps: std.ArrayList([]const []const u8) = .empty;
    try steps.append(a, try a.dupe([]const u8, &.{ "codesign", "--force", "--options", "runtime", "--timestamp", "--entitlements", ents, "--sign", identity, app }));
    if (notary) |profile| {
        try steps.append(a, try a.dupe([]const u8, &.{ "ditto", "-c", "-k", "--keepParent", app, zip }));
        try steps.append(a, try a.dupe([]const u8, &.{ "xcrun", "notarytool", "submit", zip, "--keychain-profile", profile, "--wait" }));
        try steps.append(a, try a.dupe([]const u8, &.{ "xcrun", "stapler", "staple", app }));
    }
    return steps.items;
}

/// Runs the steps of `macSignSteps`, or with `dry` prints them, one line
/// each, quoted for a shell. A dry run keeps the entitlements file next
/// to the app, so the lines run as they are.
fn macSign(io: Io, a: std.mem.Allocator, err: *Io.Writer, out_path: []const u8, identity: []const u8, ms: MacSign) !u8 {
    const app = std.mem.trimEnd(u8, out_path, "/");
    const ents = try std.fmt.allocPrint(a, "{s}.entitlements", .{app});
    const zip = try std.fmt.allocPrint(a, "{s}.zip", .{app[0 .. app.len - ".app".len]});
    const cwd = Io.Dir.cwd();
    try cwd.writeFile(io, .{ .sub_path = ents, .data = entitlements });
    const steps = try macSignSteps(a, app, identity, ents, zip, ms.notary);
    if (ms.dry) {
        for (steps) |argv| {
            for (argv, 0..) |w, k| {
                if (k > 0) try err.writeByte(' ');
                try shellWord(err, w);
            }
            try err.writeByte('\n');
        }
        return 0;
    }
    defer cwd.deleteFile(io, ents) catch {};
    defer if (ms.notary != null) cwd.deleteFile(io, zip) catch {};
    for (steps) |argv| {
        const r = std.process.run(a, io, .{ .argv = argv }) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ argv[0], @errorName(e) });
            return 1;
        };
        if (r.term != .exited or r.term.exited != 0) {
            try err.print("ztk bundle: {s} {s} failed:\n{s}{s}", .{ argv[0], argv[1], r.stdout, r.stderr });
            return 1;
        }
    }
    return 0;
}

/// Writes `w` as one word of a POSIX shell: bare when it has only safe
/// characters, else in single quotes.
fn shellWord(out: *Io.Writer, w: []const u8) !void {
    const safe = w.len > 0 and for (w) |c| {
        if (!(std.ascii.isAlphanumeric(c) or std.mem.indexOfScalar(u8, "-_./=:@+,", c) != null)) break false;
    } else true;
    if (safe) return out.writeAll(w);
    try out.writeByte('\'');
    for (w) |c| if (c == '\'') try out.writeAll("'\\''") else try out.writeByte(c);
    try out.writeByte('\'');
}

/// Signs the app in `app` with `machosign`: writes
/// `Contents/_CodeSignature/CodeResources` and the signed program.
pub fn signApp(io: Io, a: std.mem.Allocator, app: Io.Dir, exe_path: []const u8, exe: []const u8, id: []const u8) !void {
    var res: std.ArrayList(machosign.Resource) = .empty;
    var contents = try app.openDir(io, "Contents", .{ .iterate = true });
    defer contents.close(io);
    var walker = try contents.walk(a);
    defer walker.deinit();
    const exe_rel = exe_path["Contents/".len..];
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const rel = try std.mem.replaceOwned(u8, a, entry.path, "\\", "/");
        if (std.mem.eql(u8, rel, exe_rel) or std.mem.eql(u8, rel, "Info.plist") or std.mem.eql(u8, rel, "PkgInfo")) continue;
        if (std.mem.startsWith(u8, rel, "_CodeSignature/")) continue;
        try res.append(a, .{ .path = rel, .data = try contents.readFileAlloc(io, entry.path, a, .limited(512 << 20)) });
    }
    const code_res = try machosign.codeResources(a, res.items);
    try app.createDirPath(io, "Contents/_CodeSignature");
    try app.writeFile(io, .{ .sub_path = "Contents/_CodeSignature/CodeResources", .data = code_res });
    const info = try app.readFileAlloc(io, "Contents/Info.plist", a, .limited(1 << 20));
    const signed = try machosign.sign(a, exe, .{ .ident = id, .info_plist = info, .code_resources = code_res, .entitlements = &.{"com.apple.security.cs.allow-jit"} });
    try app.writeFile(io, .{ .sub_path = exe_path, .data = signed, .flags = .{ .permissions = exe_permissions } });
}

/// The entitlements plist of an app.
const entitlements =
    \\<?xml version="1.0" encoding="UTF-8"?>
    \\<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    \\<plist version="1.0">
    \\<dict>
    \\    <key>com.apple.security.cs.allow-jit</key>
    \\    <true/>
    \\</dict>
    \\</plist>
    \\
;

/// The mode of the program in the app. Windows has no mode bits, so a
/// bundle from Windows gets its mode on the Mac, from the archive or from
/// `chmod +x`.
const exe_permissions: Io.File.Permissions = if (@import("builtin").os.tag == .windows) .default_file else .fromMode(0o755);

/// Reads the files of an app for `appbin`, each below its name from
/// `layout`.
fn collect(io: Io, a: std.mem.Allocator, paths: []const []const u8) ![]appbin.File {
    const cwd = Io.Dir.cwd();
    var out: std.ArrayList(appbin.File) = .empty;
    const names = try layout(io, a, paths);
    for (paths, names) |p, name| {
        var dir = cwd.openDir(io, p, .{ .iterate = true }) catch |e| switch (e) {
            error.NotDir => {
                try out.append(a, .{ .name = name, .data = try cwd.readFileAlloc(io, p, a, .limited(256 << 20)) });
                continue;
            },
            else => return e,
        };
        defer dir.close(io);
        var walker = try dir.walk(a);
        defer walker.deinit();
        while (try walker.next(io)) |entry| {
            if (entry.kind != .file) continue;
            const rel = try std.mem.replaceOwned(u8, a, entry.path, "\\", "/");
            const full = if (name.len == 0) rel else try std.fmt.allocPrint(a, "{s}/{s}", .{ name, rel });
            try out.append(a, .{ .name = full, .data = try dir.readFileAlloc(io, entry.path, a, .limited(256 << 20)) });
        }
    }
    try out.appendSlice(a, ext_files);
    return out.items;
}

const webcheck = @import("bundle/webcheck.zig");
const webzip = @import("bundle/webzip.zig");
const webserve = @import("bundle/webserve.zig");

const strip_tool: ztcl.stripbuild.Tool = .{
    .name = "ztk bundle",
    .src_env = "ZTK_SRC",
    .manifest = "ztk-strip.txt",
    .program = "ztk",
    .ztk = true,
    .extra = &@import("features.zig").table,
};

/// The binaries of `--check` and `--profile`.
const TestCtx = struct {
    io: Io,
    a: std.mem.Allocator,
    target: []const u8,
    runner: ?[]const u8,
    allow: []const u8,
    tcl: TclVersion,
    limits: []const u8,
    win: WinOpts,
    err: *Io.Writer,

    fn build(c: TestCtx, runtime: ?[]const u8, entries: []const ztcl.wasmbundle.Entry, path: []const u8) anyerror!bool {
        var files: std.ArrayList(appbin.File) = .empty;
        // The first script runs: the main script of the app.
        for (entries) |e| if (e.kind == .script) try files.append(c.a, .{ .name = e.name, .data = e.data });
        for (entries) |e| if (e.kind != .script) try files.append(c.a, .{ .name = e.name, .data = e.data });
        var discard: Io.Writer.Allocating = .init(c.a);
        const code = try singleFiles(c.io, c.a, &discard.writer, path, c.target, runtime orelse c.runner, c.allow, c.tcl, c.limits, files.items, c.win);
        if (code != 0) try c.err.writeAll(discard.written());
        return code == 0;
    }
};

/// Builds the stripped ztk program of `target` (`docs/strip.md`) and
/// gives its path, or null after a message.
fn stripRuntime(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, strip: *ztcl.stripbuild.Flags, target: []const u8, runner: ?[]const u8, allow: []const u8, tcl: TclVersion, limits: []const u8, paths: []const []const u8, win: WinOpts, err: *Io.Writer) !?[]const u8 {
    const files = try collect(io, a, paths);
    var entries: std.ArrayList(ztcl.wasmbundle.Entry) = .empty;
    for (files, 0..) |f, k| try entries.append(a, .{ .kind = if (k == 0) .script else .file, .name = f.name, .data = f.data });
    const bn = ztcl.buildnative;
    var file: []const u8 = "ztk";
    for (bn.targets) |tg| if (std.mem.eql(u8, tg.name, target)) {
        if (std.mem.endsWith(u8, tg.file, ".exe")) file = "ztk.exe";
    };
    const full = try runtimePath(io, a, target, file, runner);
    const ctx: TestCtx = .{ .io = io, .a = a, .target = target, .runner = runner, .allow = allow, .tcl = tcl, .limits = limits, .win = win, .err = err };
    const r = try ztcl.stripbuild.run(strip_tool, io, a, env, strip, .{ .target = target, .wasm = false, .allow = allow, .jit = true, .full_runtime = full }, entries.items, ctx, TestCtx.build, err) orelse return null;
    return r.runtime;
}

/// The context of `runtimePath` for one `run`: the environment, the
/// output of the messages, and the consent to a download
/// (`runtimes.zig`).
const RuntimeCtx = struct {
    env: ?*const std.process.Environ.Map = null,
    err: ?*Io.Writer = null,
    consent: runtimes.Consent = .ask,
    /// The runtime of another build that a message has named already.
    named: ?[]const u8 = null,
};
var rt: RuntimeCtx = .{};

/// The ztk program of `target`: `runner`, else
/// `lib/ztk/runtime/TARGET/FILE` next to this program, else this program
/// for the target of this computer, else the runtime of the cache of the
/// user, downloaded first with the consent of the user
/// (`runtimes.obtain`). With none, the path next to this program, and its
/// error names the ways to get the runtime.
///
/// A runtime next to this program that is of another build is not used:
/// the app would run on an old engine. Only the file of `runner` goes in
/// with no check, because the user chose it. The runtimes of the cache are
/// in a folder of their version, and `runtimes` checks them.
fn runtimePath(io: Io, a: std.mem.Allocator, target: []const u8, file: []const u8, runner: ?[]const u8) ![]const u8 {
    if (runner) |r| return r;
    const shipped = try std.fs.path.join(a, &.{ try std.process.executableDirPathAlloc(io, a), "..", "lib", "ztk", "runtime", target, file });
    const host = std.mem.eql(u8, target, ztcl.buildnative.hostTarget());
    const there = if (Io.Dir.cwd().access(io, shipped, .{})) |_| true else |_| false;
    if (there and try sameBuild(io, a, shipped, host)) return shipped;
    if (host) return std.process.executablePathAlloc(io, a);
    if (rt.env) |env| if (runtimes.find(target)) |rtt| if (std.mem.eql(u8, rtt.file, file)) {
        const cached = try runtimes.cachedPath(a, env, rtt);
        if (runtimes.exists(io, cached)) return cached;
        if (rt.err) |w| if (runtimes.obtain(io, a, env, target, rt.consent, w)) |p| return p;
    };
    return if (there) error.OtherBuild else shipped;
}

/// True when the runtime `path` is of the build of this program. Else a
/// message says of which build it is, one time for each path.
fn sameBuild(io: Io, a: std.mem.Allocator, path: []const u8, host: bool) !bool {
    // A file that can not be read gives its error where it is used.
    const bytes = Io.Dir.cwd().readFileAlloc(io, path, a, .limited(512 << 20)) catch return true;
    defer a.free(bytes);
    const mine = mark.mine();
    const found = mark.find(bytes);
    if (found) |m| if (m.same(mine)) return true;
    const w = rt.err orelse return false;
    if (rt.named) |n| if (std.mem.eql(u8, n, path)) return false;
    rt.named = try a.dupe(u8, path);
    try w.print("ztk bundle: the runtime {s} is ", .{path});
    if (found) |m| try printMark(w, m) else try w.writeAll("of an older ztk, which does not say its version");
    try w.writeAll(", and this ztk is ");
    try printMark(w, mine);
    try w.writeAll(if (host) ". This ztk goes in instead.\n" else ". It is not used. Build the runtimes again (`zig build runtimes`), delete this one, or give a runtime with --runner.\n");
    return false;
}

fn printMark(w: *Io.Writer, m: mark.Mark) !void {
    try w.print("ztk {s}", .{m.version});
    if (m.commit.len > 0) try w.print(" {s}", .{m.commit});
    try w.print(" with ztcl {s}", .{m.ztcl});
}

/// Writes one program file: a copy of the ztk program of `target` with
/// the app in its slot (`appbin.zig`).
/// The numbers of a version such as `1.2.3`, with 0 for the parts that
/// it does not have.
fn versionParts(v: []const u8) [4]u16 {
    var out: [4]u16 = .{ 0, 0, 0, 0 };
    var it = std.mem.splitScalar(u8, v, '.');
    var k: usize = 0;
    while (it.next()) |p| : (k += 1) {
        if (k == 4) break;
        out[k] = std.fmt.parseInt(u16, p, 10) catch 0;
    }
    return out;
}

/// The ztk program of Windows with the resources of the app: the icon of
/// `--icon` (`.ico`, or a `.png` of 256 pixels or less), the manifest of
/// `peres.defaultManifest`, and the version of `--name` and `--version`.
/// The subsystem is GUI unless `--console`, so the app opens no console
/// window, and the program attaches to the console of a terminal that
/// starts it.
fn windowsProgram(io: Io, a: std.mem.Allocator, runtime: []const u8, out_path: []const u8, win: WinOpts) ![]u8 {
    const base = std.fs.path.stem(out_path);
    const name = win.name orelse base;
    const ver = versionParts(win.version);
    var icons: []const peres.Icon = &.{};
    if (win.icon) |p| {
        const bytes = try Io.Dir.cwd().readFileAlloc(io, p, a, .limited(16 << 20));
        icons = if (std.ascii.endsWithIgnoreCase(p, ".ico")) try peres.iconsFromIco(a, bytes) else if (svg.isSvg(bytes)) try svgIcons(a, bytes) else &.{try peres.iconFromPng(bytes)};
    }
    const exe_name = std.fs.path.basename(out_path);
    const out = try peres.add(a, runtime, .{
        .icons = icons,
        .manifest = try peres.defaultManifest(a, name, ver),
        .version = .{ .file = ver, .product = ver, .product_name = name, .description = name, .internal_name = base, .original_filename = exe_name },
    });
    try peres.setSubsystem(out, !win.console);
    return out;
}
/// The sizes of the icon of a Windows program from an SVG.
const windows_icon_sizes = [_]u32{ 16, 20, 24, 32, 40, 48, 64, 256 };

/// The icons of a Windows program from an SVG: a PNG at each size, which
/// Windows reads since Vista.
fn svgIcons(a: std.mem.Allocator, bytes: []const u8) ![]const peres.Icon {
    const src: IconSource = .{ .svg = bytes };
    const out = try a.alloc(peres.Icon, windows_icon_sizes.len);
    for (windows_icon_sizes, out) |n, *ic| {
        const img = try src.at(a, n);
        ic.* = try peres.iconFromPng(try png.encode(a, img));
    }
    return out;
}

/// The resources of a Windows program of `single`.
const WinOpts = struct { name: ?[]const u8, version: []const u8, icon: ?[]const u8, console: bool, sign_cert: ?[]const u8 = null, sign_key: ?[]const u8 = null };

fn single(io: Io, a: std.mem.Allocator, err: *Io.Writer, out_path: []const u8, target: []const u8, runner: ?[]const u8, allow: []const u8, tcl: TclVersion, limits: []const u8, paths: []const []const u8, win: WinOpts) !u8 {
    return singleFiles(io, a, err, out_path, target, runner, allow, tcl, limits, try collect(io, a, paths), win);
}

fn singleFiles(io: Io, a: std.mem.Allocator, err: *Io.Writer, out_path: []const u8, target: []const u8, runner: ?[]const u8, allow: []const u8, tcl: TclVersion, limits: []const u8, files: []const appbin.File, win: WinOpts) !u8 {
    const bn = ztcl.buildnative;
    var file: ?[]const u8 = null;
    for (bn.targets) |tg| if (std.mem.eql(u8, tg.name, target)) {
        file = if (std.mem.endsWith(u8, tg.file, ".exe")) "ztk.exe" else "ztk";
    };
    if (file == null) return usageError(err, "ztk bundle: unknown target \"{s}\"\n", .{target});
    const cwd = Io.Dir.cwd();
    const rt_path = try runtimePath(io, a, target, file.?, runner);
    const runtime = cwd.readFileAlloc(io, rt_path, a, .limited(512 << 20)) catch |e| {
        try err.print("ztk bundle: the ztk program of {s}: {s}: {s}. Give it with --runner.\n", .{ target, rt_path, @errorName(e) });
        return 1;
    };
    // A Windows program gets its icon, its manifest, and its version as
    // resources, and the GUI subsystem unless --console, before the app
    // goes in its slot.
    const program = if (std.mem.eql(u8, file.?, "ztk.exe")) windowsProgram(io, a, runtime, out_path, win) catch |e| {
        try err.print("ztk bundle: the resources of {s}: {s}\n", .{ out_path, @errorName(e) });
        return 1;
    } else runtime;
    const unsigned = appbin.buildFor(a, program, files, allow, null, std.fs.path.basename(out_path), tcl, limits, exec_env) catch |e| {
        try err.print("ztk bundle: {s}: {s}\n", .{ rt_path, appbin.describe(e) });
        return 1;
    };
    // The signature comes last: it covers the app in its slot.
    const bin = if (win.sign_cert) |cert_path| signed: {
        const cert = cwd.readFileAlloc(io, cert_path, a, .limited(1 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ cert_path, @errorName(e) });
            return 1;
        };
        const key = cwd.readFileAlloc(io, win.sign_key.?, a, .limited(1 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ win.sign_key.?, @errorName(e) });
            return 1;
        };
        break :signed pesign.sign(a, unsigned, cert, key) catch |e| {
            try err.print("ztk bundle: the signature of {s}: {s}\n", .{ out_path, pesign.describe(e) });
            return 1;
        };
    } else unsigned;
    if (!try makeParent(io, err, out_path)) return 1;
    try cwd.writeFile(io, .{ .sub_path = out_path, .data = bin, .flags = .{ .permissions = exe_permissions } });
    try err.print("{s}: {d} bytes ({s} runtime: {d} bytes)\n", .{ out_path, bin.len, target, runtime.len });
    return 0;
}

/// The desktop entry of a program file. The file name, `Icon`, and
/// `StartupWMClass` are the name of the program, which is the app id of
/// its Wayland toplevel. `Exec` has no folder: the program goes in a
/// folder of PATH. With MIME types of document types (ztk#2346), `Exec`
/// gets `%F`, the files that the desktop opens with the app, and
/// `MimeType` lists them.
pub fn desktopEntry(gpa: std.mem.Allocator, program: []const u8, name: []const u8, has_icon: bool, mimes: []const []const u8) ![]u8 {
    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const w = &out.writer;
    try w.print("[Desktop Entry]\nType=Application\nName={s}\nExec={s}{s}\nTerminal=false\nCategories=Utility;\nStartupWMClass={s}\n", .{ name, program, if (mimes.len > 0) " %F" else "", program });
    if (has_icon) try w.print("Icon={s}\n", .{program});
    if (mimes.len > 0) {
        try w.writeAll("MimeType=");
        for (mimes) |m| try w.print("{s};", .{m});
        try w.writeAll("\n");
    }
    return out.toOwnedSlice();
}

/// Writes NAME.desktop and, with an icon, NAME.png next to a program file.
/// With document types of the app `id`, it writes NAME-mime.xml too, the
/// types for shared-mime-info (`xdg-mime install`).
fn desktopFiles(io: Io, a: std.mem.Allocator, err: *Io.Writer, out_path: []const u8, name: ?[]const u8, icon: ?[]const u8, id: []const u8, types: []const opentypes.DocType) !u8 {
    const cwd = Io.Dir.cwd();
    const program = std.fs.path.basename(out_path);
    const dir = std.fs.path.dirname(out_path) orelse ".";
    if (icon) |p| {
        const bytes = cwd.readFileAlloc(io, p, a, .limited(64 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ p, @errorName(e) });
            return 1;
        };
        const src = iconSource(a, bytes) catch |e| {
            try err.print("ztk bundle: {s}: {s}: {s}\n", .{ p, @errorName(e), icon_kinds_text });
            return 1;
        };
        const img = try src.at(a, @min(256, src.biggest()));
        const icon_path = try std.fmt.allocPrint(a, "{s}/{s}.png", .{ dir, program });
        try cwd.writeFile(io, .{ .sub_path = icon_path, .data = try png.encode(a, img) });
        try err.print("{s}: {d} pixels\n", .{ icon_path, img.width });
    }
    var mimes: std.ArrayList([]const u8) = .empty;
    for (types) |doc| if (doc.role != .none) try mimes.append(a, try doc.mimeOf(a));
    if (try opentypes.sharedMimeInfo(a, id, types)) |xml| {
        const xml_path = try std.fmt.allocPrint(a, "{s}/{s}-mime.xml", .{ dir, program });
        try cwd.writeFile(io, .{ .sub_path = xml_path, .data = xml });
        try err.print("{s}\n", .{xml_path});
    }
    const entry_path = try std.fmt.allocPrint(a, "{s}/{s}.desktop", .{ dir, program });
    try cwd.writeFile(io, .{ .sub_path = entry_path, .data = try desktopEntry(a, program, name orelse program, icon != null, mimes.items) });
    try err.print("{s}\n", .{entry_path});
    return 0;
}

test "the entitlements of an iOS app come from its profile, with its bundle identifier" {
    const tt = std.testing;
    const profile =
        \\<plist version="1.0"><dict><key>Name</key><string>x</string>
        \\<key>Entitlements</key>
        \\<dict>
        \\    <key>application-identifier</key>
        \\    <string>ABCDE12345.*</string>
        \\    <key>get-task-allow</key>
        \\    <true/>
        \\</dict>
        \\<key>TeamName</key><string>y</string></dict></plist>
    ;
    const ents = try profileEntitlements(tt.allocator, profile, "org.ztk.snake");
    defer tt.allocator.free(ents);
    try tt.expect(std.mem.indexOf(u8, ents, "<string>ABCDE12345.org.ztk.snake</string>") != null);
    try tt.expect(std.mem.indexOf(u8, ents, "<key>get-task-allow</key>") != null);
    try tt.expect(std.mem.indexOf(u8, ents, "TeamName") == null);
    const exact = try std.mem.replaceOwned(u8, tt.allocator, profile, "ABCDE12345.*", "ABCDE12345.org.ztk.moon");
    defer tt.allocator.free(exact);
    try tt.expectError(error.WrongAppId, profileEntitlements(tt.allocator, exact, "org.ztk.snake"));
    try tt.expectError(error.NoEntitlements, profileEntitlements(tt.allocator, "<plist/>", "org.ztk.snake"));
}

test "bundle: the desktop entry of a program" {
    const e = try desktopEntry(std.testing.allocator, "notes", "My Notes", true, &.{});
    defer std.testing.allocator.free(e);
    try std.testing.expectEqualStrings("[Desktop Entry]\nType=Application\nName=My Notes\nExec=notes\nTerminal=false\nCategories=Utility;\nStartupWMClass=notes\nIcon=notes\n", e);
    // The MIME types of the document types (ztk#2346).
    const d = try desktopEntry(std.testing.allocator, "vector", "Vector", false, &.{ "application/x-vector-drawing", "image/svg+xml" });
    defer std.testing.allocator.free(d);
    try std.testing.expectEqualStrings("[Desktop Entry]\nType=Application\nName=Vector\nExec=vector %F\nTerminal=false\nCategories=Utility;\nStartupWMClass=vector\nMimeType=application/x-vector-drawing;image/svg+xml;\n", d);
}

const AndroidOptions = struct {
    out_path: []const u8,
    target: ?[]const u8,
    runner: ?[]const u8,
    name: ?[]const u8,
    id: ?[]const u8,
    version: []const u8,
    version_code: u32,
    allow: []const u8,
    tcl: TclVersion,
    limits: []const u8,
    files: []const []const u8,
    sign_cert: ?[]const u8,
    sign_key: ?[]const u8,
    sign: bool,
    /// The PNG of `--icon`.
    icon: ?[]const u8 = null,
    schemes: []const []const u8 = &.{},
    types: []const opentypes.DocType = &.{},
    /// `--background audio`: the service `org.ztk.Playback` and
    /// `background=audio` in ztk.conf.
    background_audio: bool = false,
};

/// True when `b` is an ELF shared library for the ABI folder `abi`.
fn isElfLib(b: []const u8, abi: []const u8) bool {
    if (b.len < 20 or !std.mem.eql(u8, b[0..4], "\x7fELF") or b[4] != 2) return false;
    if (std.mem.readInt(u16, b[16..18], .little) != 3) return false;
    const machine = std.mem.readInt(u16, b[18..20], .little);
    return machine == (if (std.mem.eql(u8, abi, "x86_64")) @as(u16, 62) else 183);
}

/// Keeps the first entry of each name. A file can come twice, as the main
/// script and in a folder that holds it (`ztk bundle -o A.apk main.tcl .`),
/// and Android refuses an APK with a name twice (#2591).
fn dropTwice(a: std.mem.Allocator, list: *std.ArrayList(apk_zip.Entry)) !void {
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    defer seen.deinit(a);
    var kept: usize = 0;
    for (list.items) |e| {
        if ((try seen.getOrPut(a, e.name)).found_existing) continue;
        list.items[kept] = e;
        kept += 1;
    }
    list.shrinkRetainingCapacity(kept);
}

test "bundle: an APK has each file once, also the main script in a folder that is given (#2591)" {
    const a = std.testing.allocator;
    var list: std.ArrayList(apk_zip.Entry) = .empty;
    defer list.deinit(a);
    try list.appendSlice(a, &.{
        .{ .name = "assets/app/main.tcl", .data = "first" },
        .{ .name = "assets/app/a.tcl", .data = "a" },
        .{ .name = "assets/app/main.tcl", .data = "second" },
    });
    try dropTwice(a, &list);
    try std.testing.expectEqual(2, list.items.len);
    try std.testing.expectEqualStrings("first", list.items[0].data);
    try std.testing.expectEqualStrings("assets/app/a.tcl", list.items[1].name);
}

/// Adds the file `src`, or each file below the folder `src`, to `list`
/// under the zip path `dest`.
fn addTree(io: Io, a: std.mem.Allocator, src: []const u8, dest: []const u8, list: *std.ArrayList(apk_zip.Entry)) !void {
    const cwd = Io.Dir.cwd();
    var dir = cwd.openDir(io, src, .{ .iterate = true }) catch |e| switch (e) {
        error.NotDir => {
            try list.append(a, .{ .name = dest, .data = try cwd.readFileAlloc(io, src, a, .limited(1 << 30)) });
            return;
        },
        else => return e,
    };
    defer dir.close(io);
    var walker = try dir.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const rel = try std.mem.replaceOwned(u8, a, entry.path, "\\", "/");
        const name = try std.fmt.allocPrint(a, "{s}/{s}", .{ std.mem.trimEnd(u8, dest, "/"), rel });
        try list.append(a, .{ .name = name, .data = try dir.readFileAlloc(io, entry.path, a, .limited(1 << 30)) });
    }
}

/// The file of the debug key of Android apps on this computer:
/// %APPDATA%\ztk\android-debug.pem on Windows, else
/// $XDG_CONFIG_HOME/ztk/android-debug.pem or ~/.config/ztk/android-debug.pem.
fn debugKeyPath(a: std.mem.Allocator, env: *const std.process.Environ.Map) !?[]const u8 {
    if (@import("builtin").os.tag == .windows) {
        const appdata = env.get("APPDATA") orelse return null;
        return try std.fs.path.join(a, &.{ appdata, "ztk", "android-debug.pem" });
    }
    if (env.get("XDG_CONFIG_HOME")) |x| if (x.len > 0) return try std.fs.path.join(a, &.{ x, "ztk", "android-debug.pem" });
    const home = env.get("HOME") orelse return null;
    return try std.fs.path.join(a, &.{ home, ".config", "ztk", "android-debug.pem" });
}

/// The permissions of the Android manifest for the capabilities `caps`:
/// `INTERNET` for `socket`, for `device` (ztcl::device) `VIBRATE` and
/// `ACCESS_NETWORK_STATE`, and for `location` `ACCESS_FINE_LOCATION` and
/// `ACCESS_COARSE_LOCATION`. Android grants the normal permissions at the
/// install; the user answers the ones of the location in a dialog of the
/// system (`org.ztk.Permit`).
fn androidPermissions(a: std.mem.Allocator, caps: u64, out: *std.ArrayList([]const u8)) !void {
    if (caps & @backingInt(Capability.socket) != 0) try out.append(a, "android.permission.INTERNET");
    if (caps & @backingInt(Capability.device) != 0) try out.appendSlice(a, &.{ "android.permission.VIBRATE", "android.permission.ACCESS_NETWORK_STATE" });
    if (caps & @backingInt(Capability.location) != 0) try out.appendSlice(a, &.{ "android.permission.ACCESS_FINE_LOCATION", "android.permission.ACCESS_COARSE_LOCATION" });
    if (caps & @backingInt(Capability.mic) != 0) try out.append(a, "android.permission.RECORD_AUDIO");
}

/// True when the capabilities of `allow` have `mic`, so the app needs the
/// permission of the microphone.
/// True for a DNS-SD service type `_NAME._tcp` or `_NAME._udp`, where
/// NAME has 1 to 15 letters, digits, and hyphens, as ztcl checks it.
fn checkServiceType(ty: []const u8) bool {
    const proto_len = 5;
    if (!(std.mem.endsWith(u8, ty, "._tcp") or std.mem.endsWith(u8, ty, "._udp"))) return false;
    const head = ty[0 .. ty.len - proto_len];
    if (head.len < 2 or head.len > 16 or head[0] != '_') return false;
    const name = head[1..];
    if (name[0] == '-' or name[name.len - 1] == '-') return false;
    for (name) |c| if (!(std.ascii.isAlphanumeric(c) or c == '-')) return false;
    return true;
}

test "bundle: the check of a service type of --bonjour" {
    try std.testing.expect(checkServiceType("_stemstudio._tcp"));
    try std.testing.expect(checkServiceType("_a-b._udp"));
    try std.testing.expect(!checkServiceType("stemstudio._tcp"));
    try std.testing.expect(!checkServiceType("_x._sctp"));
    try std.testing.expect(!checkServiceType("_abcdefghijklmnop._tcp"));
    try std.testing.expect(!checkServiceType("_x y._tcp"));
}

fn wantsMic(allow: []const u8) bool {
    const caps = (parseGrants(allow) orelse return false).caps;
    return caps & @backingInt(Capability.mic) != 0;
}

test "the capabilities give the permissions of the Android manifest" {
    const a = std.testing.allocator;
    var p: std.ArrayList([]const u8) = .empty;
    defer p.deinit(a);
    try androidPermissions(a, Capability.parse("file,channels,clock").?, &p);
    try std.testing.expectEqual(@as(usize, 0), p.items.len);
    try androidPermissions(a, Capability.parse("socket,device,location,mic").?, &p);
    const all = try std.mem.join(a, " ", p.items);
    defer a.free(all);
    try std.testing.expectEqualStrings("android.permission.INTERNET android.permission.VIBRATE android.permission.ACCESS_NETWORK_STATE android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION android.permission.RECORD_AUDIO", all);
}

/// Writes an Android app (`apk.zig`).
fn androidApp(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, o: AndroidOptions) !u8 {
    const tg = o.target orelse return usageError(err, "ztk bundle: an .apk needs --target aarch64-linux-android or x86_64-linux-android\n", .{});
    const abi = apk.abiOf(tg) orelse return usageError(err, "ztk bundle: an .apk is for an Android target, and the target is {s}\n", .{tg});
    if ((o.sign_cert == null) != (o.sign_key == null)) return usageError(err, "ztk bundle: --sign-cert and --sign-key go together\n", .{});
    // The ztk runtime of the target: lib/ztk/runtime/TARGET/libztk.so next
    // to this program, the cache of the user, or --runner.
    const runner = try runtimePath(io, a, tg, "libztk.so", o.runner);
    const cwd = Io.Dir.cwd();
    const lib = cwd.readFileAlloc(io, runner, a, .limited(512 << 20)) catch |e| {
        try err.print("ztk bundle: {s}: {s}: install the runtime with `ztk runtime install {s}`, or give --runner\n", .{ runner, @errorName(e), tg });
        return 1;
    };
    if (!isElfLib(lib, abi)) {
        try err.print("ztk bundle: {s} is no shared library for {s}\n", .{ runner, tg });
        return 1;
    }
    const base = std.fs.path.basename(o.out_path);
    const app_name = o.name orelse base[0 .. base.len - 4];
    if (app_name.len == 0 or std.mem.indexOfAny(u8, app_name, "/\\") != null) return usageError(err, "ztk bundle: bad name \"{s}\"\n", .{app_name});

    // The scripts and the files in assets/app, as in Resources/app of a
    // macOS app, and the main script and the capabilities in ztk.conf.
    var entries: std.ArrayList(apk_zip.Entry) = .empty;
    const names = try layout(io, a, o.files);
    for (o.files, names) |f, n| {
        const dest = if (n.len == 0) "assets/app" else try std.fmt.allocPrint(a, "assets/app/{s}", .{n});
        try addTree(io, a, f, dest, &entries);
    }
    try dropTwice(a, &entries);
    const conf = try std.fmt.allocPrint(a, "main={s}\nallow={s}\ntcl={s}\nlimits={s}\n{s}{s}{s}", .{ names[0], o.allow, o.tcl.version(), o.limits, if (o.background_audio) "background=audio\n" else "", if (ext_files.len > 0) "ext=1\n" else "", try envLine(a) });
    // The list of the files of assets/app, one path on each line: the
    // asset manager of Android lists no subfolder, so the runtime copies
    // the app with this list.
    var list: std.ArrayList(u8) = .empty;
    for (entries.items) |e| {
        try list.appendSlice(a, e.name["assets/app/".len..]);
        try list.append(a, '\n');
    }
    try entries.append(a, .{ .name = "assets/ztk.conf", .data = conf });
    try entries.append(a, .{ .name = "assets/ztk.files", .data = list.items });
    // The extensions of the project: one zip, which the app mounts read
    // only (ztcl#2379). It is not in `ztk.files`, so it is not copied.
    if (ext_files.len > 0) {
        var ext_entries: std.ArrayList(ztcl.zipwrite.Entry) = .empty;
        for (ext_files) |f| try ext_entries.append(a, .{ .name = f.name, .data = f.data });
        try entries.append(a, .{ .name = "assets/" ++ ext_zip, .data = try ztcl.zipwrite.write(a, ext_entries.items, false) });
    }

    // The permissions of the capabilities.
    var permissions: std.ArrayList([]const u8) = .empty;
    try androidPermissions(a, parseGrants(o.allow).?.caps, &permissions);

    // The Java classes of the listeners of the native views (`dexztk.zig`).
    const dex_bytes = @import("bundle/dexztk.zig").bytes(a) catch return error.OutOfMemory;
    const app_id = o.id orelse try defaultId(a, app_name);
    // The icon of `--icon`: a legacy icon and an adaptive one (`apkicon.zig`).
    var icon: ?apk.Icon = null;
    if (o.icon) |path| {
        const bytes = Io.Dir.cwd().readFileAlloc(io, path, a, .limited(64 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ path, @errorName(e) });
            return 1;
        };
        const src = iconSource(a, bytes) catch |e| {
            try err.print("ztk bundle: {s}: {s}: {s}\n", .{ path, @errorName(e), icon_kinds_text });
            return 1;
        };
        icon = try @import("bundle/apkicon.zig").make(a, app_id, src);
    }
    const opts: apk.Options = .{
        .dex = dex_bytes,
        .icon = icon,
        .schemes = o.schemes,
        .types = o.types,
        .label = app_name,
        .id = app_id,
        .version_name = o.version,
        .version_code = o.version_code,
        .abi = abi,
        .lib = lib,
        .permissions = permissions.items,
        .background_audio = o.background_audio,
        .debuggable = o.sign_cert == null,
        .files = entries.items,
    };
    const bytes = if (!o.sign) (try apk.zip(a, opts)).bytes else signed: {
        var cert_pem: []const u8 = undefined;
        var key_pem: []const u8 = undefined;
        if (o.sign_cert) |c| {
            cert_pem = cwd.readFileAlloc(io, c, a, .limited(1 << 20)) catch |e| {
                try err.print("ztk bundle: {s}: {s}\n", .{ c, @errorName(e) });
                return 1;
            };
            key_pem = cwd.readFileAlloc(io, o.sign_key.?, a, .limited(1 << 20)) catch |e| {
                try err.print("ztk bundle: {s}: {s}\n", .{ o.sign_key.?, @errorName(e) });
                return 1;
            };
        } else {
            const path = try debugKeyPath(a, env) orelse {
                try err.print("ztk bundle: no folder for the debug key (no HOME or APPDATA): give --sign-cert and --sign-key\n", .{});
                return 1;
            };
            const text = cwd.readFileAlloc(io, path, a, .limited(1 << 20)) catch |e| switch (e) {
                error.FileNotFound => made: {
                    const pem_text = try apk_sign.debugPem(a, io);
                    if (std.fs.path.dirname(path)) |d| try cwd.createDirPath(io, d);
                    try cwd.writeFile(io, .{ .sub_path = path, .data = pem_text, .flags = .{ .permissions = if (@import("builtin").os.tag == .windows) .default_file else .fromMode(0o600) } });
                    try err.print("ztk bundle: made the debug key {s}\n", .{path});
                    break :made pem_text;
                },
                else => {
                    try err.print("ztk bundle: {s}: {s}\n", .{ path, @errorName(e) });
                    return 1;
                },
            };
            cert_pem = text;
            key_pem = text;
        }
        break :signed apk.build(a, opts, cert_pem, key_pem) catch |e| {
            try err.print("ztk bundle: the signature of {s}: {s}\n", .{ o.out_path, @errorName(e) });
            return 1;
        };
    };
    if (!try makeParent(io, err, o.out_path)) return 1;
    try cwd.writeFile(io, .{ .sub_path = o.out_path, .data = bytes });
    return 0;
}

/// An app that `ztk bundle` writes again goes away first, so no file of
/// the old app stays in it, and codesign seals only the new files
/// (ztk#1921). A folder at the path with no Info.plist is no app, and
/// gives an error. Gives false after an error.
fn clearApp(io: Io, err: *Io.Writer, out_path: []const u8) !bool {
    const cwd = Io.Dir.cwd();
    var dir = cwd.openDir(io, out_path, .{ .iterate = true }) catch |e| switch (e) {
        error.FileNotFound => return true,
        else => {
            try err.print("ztk bundle: {s}: {s}\n", .{ out_path, @errorName(e) });
            return false;
        },
    };
    defer dir.close(io);
    const is_app = for ([_][]const u8{ "Contents/Info.plist", "Info.plist" }) |f| {
        if (dir.access(io, f, .{})) |_| break true else |_| {}
    } else false;
    if (!is_app) {
        var walk = dir.iterate();
        if (try walk.next(io) == null) return true;
        try err.print("ztk bundle: {s} is a folder with no Info.plist, so it is no app: give another -o\n", .{out_path});
        return false;
    }
    cwd.deleteTree(io, out_path) catch |e| {
        try err.print("ztk bundle: cannot remove the old app {s}: {s}\n", .{ out_path, @errorName(e) });
        return false;
    };
    return true;
}

/// The output path of `ztk bundle` with no -o: the app name as the
/// project writes it, and `.app` for macOS (the host or the --target),
/// `-ios.app` or `-ios-simulator.app` for iOS, so the apps of each target
/// have their own folder (ztk#1921), the name and `.apk` for Android,
/// else the name as it is.
fn defaultOut(a: std.mem.Allocator, name: ?[]const u8, target: ?[]const u8) !?[]const u8 {
    const n = name orelse return null;
    if (n.len == 0) return null;
    const tg = target orelse "";
    const apple = std.mem.indexOf(u8, tg, "macos") != null or std.mem.indexOf(u8, tg, "ios") != null or
        (tg.len == 0 and @import("builtin").os.tag == .macos);
    if (std.mem.indexOf(u8, tg, "android") != null) return try std.fmt.allocPrint(a, "{s}.apk", .{n});
    if (!apple) return n;
    if (std.mem.endsWith(u8, tg, "-ios-simulator")) return try std.fmt.allocPrint(a, "{s}-ios-simulator.app", .{n});
    if (std.mem.endsWith(u8, tg, "-ios")) return try std.fmt.allocPrint(a, "{s}-ios.app", .{n});
    return try std.fmt.allocPrint(a, "{s}.app", .{n});
}

test "bundle: the output with no -o comes from the name" {
    const a = std.testing.allocator;
    const mac = try defaultOut(a, "workhorse", "aarch64-macos");
    defer a.free(mac.?);
    try std.testing.expectEqualStrings("workhorse.app", mac.?);
    const sim = try defaultOut(a, "click-pocket", "aarch64-ios-simulator");
    defer a.free(sim.?);
    try std.testing.expectEqualStrings("click-pocket-ios-simulator.app", sim.?);
    const phone = try defaultOut(a, "click-pocket", "aarch64-ios");
    defer a.free(phone.?);
    try std.testing.expectEqualStrings("click-pocket-ios.app", phone.?);
    const android = try defaultOut(a, "workhorse", "aarch64-linux-android");
    defer a.free(android.?);
    try std.testing.expectEqualStrings("workhorse.apk", android.?);
    try std.testing.expectEqualStrings("workhorse", (try defaultOut(a, "workhorse", "x86_64-linux")).?);
    try std.testing.expect((try defaultOut(a, null, null)) == null);
}

fn usageError(err: *Io.Writer, comptime fmt: []const u8, args: anytype) !u8 {
    try err.print(fmt, args);
    try err.writeAll(usage);
    return 2;
}

const t = std.testing;

test "bundle: the conf file gives the main script and the capabilities" {
    const c = parseConf("main=demo.tcl\nallow=file,channels\n").?;
    try t.expectEqualStrings("demo.tcl", c.main);
    try t.expectEqual(Capability.parse("file,channels").?, c.allow);
    try t.expect(parseConf("allow=file\n") == null);
    try t.expect(parseConf("main=../x.tcl\n") == null);
    try t.expect(parseConf("main=/etc/x.tcl\n") == null);
    try t.expect(parseConf("main=a.tcl\nallow=root\n") == null);
    const g = parseConf("main=a.tcl\nallow=file,webview,hotkey\n").?;
    try t.expect(g.webview and g.hotkey);
    try t.expectEqual(Capability.parse("file").?, g.allow);
    try t.expectEqual(@as(u64, 0), parseConf("main=a.tcl\r\n").?.allow);
    try t.expect(parseConf("main=a.tcl\next=1\n").?.ext);
    try t.expect(!parseConf("main=a.tcl\n").?.ext);
    // The Tcl release: 9.1 by default, or the one of a tcl= line.
    try t.expectEqual(TclVersion.v9_1, parseConf("main=a.tcl\n").?.tcl);
    try t.expectEqual(TclVersion.v8_6, parseConf("main=a.tcl\ntcl=8.6\n").?.tcl);
    try t.expect(parseConf("main=a.tcl\ntcl=7.0\n") == null);
    try t.expectEqualStrings("", parseConf("main=a.tcl\n").?.limits);
    try t.expectEqualStrings("--threads 16 --threads-process 2", parseConf("main=a.tcl\nlimits=--threads 16 --threads-process 2\n").?.limits);
    try t.expect(parseConf("main=a.tcl\nlimits=--threads x\n") == null);
    // The key exec_env: no line, a list, and an empty list (ztk#2477).
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try t.expect(try envWords(a, "main=a.tcl\n") == null);
    try t.expectEqual(0, (try envWords(a, "main=a.tcl\nexec_env=\n")).?.len);
    try t.expectEqualDeep(@as([]const []const u8, &.{ "PATH", "LANG" }), (try envWords(a, "exec_env=PATH LANG\n")).?);
    // A value with spaces comes back, and no value adds a line.
    defer exec_env = null;
    exec_env = &.{ "PATH", "A=b c" };
    try t.expectEqualDeep(exec_env.?, (try envWords(a, try envLine(a))).?);
    for ([_][]const u8{ "A=b\nallow=exec", "", "a b" }) |w| {
        exec_env = &.{w};
        try t.expectError(error.BadName, envLine(a));
    }
}

test "bundle: Info.plist has the keys of the app" {
    const text = try plist(t.allocator, .{ .name = "A & B", .id = "org.ztk.ab", .menu_bar_only = true }, true);
    defer t.allocator.free(text);
    try t.expect(std.mem.indexOf(u8, text, "<string>A &amp; B</string>") != null);
    try t.expect(std.mem.indexOf(u8, text, "<key>LSUIElement</key>\n\t<true/>") != null);
    try t.expect(std.mem.indexOf(u8, text, "<key>CFBundleIconFile</key>\n\t<string>AppIcon</string>") != null);
    const mic = try plist(t.allocator, .{ .name = "A", .id = "x", .microphone = true }, false);
    defer t.allocator.free(mic);
    try t.expect(std.mem.indexOf(u8, mic, "<key>NSMicrophoneUsageDescription</key>") != null);
    try t.expect(wantsMic("file,mic") and !wantsMic("file,channels"));
    const plain = try plist(t.allocator, .{ .name = "A", .id = "x" }, false);
    defer t.allocator.free(plain);
    try t.expect(std.mem.indexOf(u8, plain, "LSUIElement") == null);
}

test "bundle: a scaled icon keeps its color and its shape" {
    // A 4 by 2 red bar: in a square of 2, the bar fills the middle row band.
    var px: [4 * 2 * 4]u8 = undefined;
    var k: usize = 0;
    while (k < px.len) : (k += 4) px[k..][0..4].* = .{ 255, 0, 0, 255 };
    const img = try scale(t.allocator, .{ .width = 4, .height = 2, .pixels = &px }, 4);
    defer t.allocator.free(img.pixels);
    // The top row is empty, the middle rows are red.
    try t.expectEqual(@as(u8, 0), img.pixels[3]);
    const mid = (1 * 4 + 1) * 4;
    try t.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, img.pixels[mid .. mid + 4]);
}

test "bundle: an icns file has a PNG for each size up to the source" {
    var px: [32 * 32 * 4]u8 = @splat(200);
    const src = try png.encode(t.allocator, .{ .width = 32, .height = 32, .pixels = &px });
    defer t.allocator.free(src);
    const set = try icns(t.allocator, src);
    defer t.allocator.free(set);
    try t.expectEqualStrings("icns", set[0..4]);
    try t.expectEqual(@as(u32, @intCast(set.len)), std.mem.readInt(u32, set[4..8], .big));
    // icp4 (16), icp5 (32), ic11 (32): three entries.
    var n: usize = 0;
    var at: usize = 8;
    while (at < set.len) : (n += 1) at += std.mem.readInt(u32, set[at + 4 ..][0..4], .big);
    try t.expectEqual(@as(usize, 3), n);
    try t.expectEqualStrings("icp4", set[8..12]);
}

const test_svg =
    \\<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 50">
    \\<rect width="100" height="50" fill="#ff0000"/>
    \\</svg>
;

test "bundle: an SVG icon is drawn at each size, in the middle of a square" {
    const src = try iconSource(t.allocator, test_svg);
    defer src.deinit(t.allocator);
    try t.expect(src == .svg);
    try t.expectEqual(@as(u32, 1024), src.biggest());
    for ([_]u32{ 16, 48, 1024 }) |n| {
        const img = try src.at(t.allocator, n);
        defer t.allocator.free(img.pixels);
        try t.expectEqual(n, img.width);
        try t.expectEqual(n, img.height);
        // The drawing of 2:1 fills the middle half: red there, clear above.
        const mid = (@as(usize, n / 2) * n + n / 2) * 4;
        try t.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, img.pixels[mid..][0..4]);
        try t.expectEqual(@as(u8, 0), img.pixels[(n / 2) * 4 + 3]);
    }
}

test "bundle: an icns file from an SVG has each size" {
    const set = try icns(t.allocator, test_svg);
    defer t.allocator.free(set);
    var n: usize = 0;
    var at: usize = 8;
    while (at < set.len) : (n += 1) at += std.mem.readInt(u32, set[at + 4 ..][0..4], .big);
    try t.expectEqual(icon_kinds.len, n);
}

test "bundle: the Windows icons of an SVG are PNG images of each size" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const icons = try svgIcons(arena.allocator(), test_svg);
    try t.expectEqual(windows_icon_sizes.len, icons.len);
    for (icons, windows_icon_sizes) |ic, n| try t.expectEqual(@as(u16, @intCast(n)), ic.width);
}

test "bundle: an icon that is no PNG and no SVG is an error" {
    try t.expectError(error.BadImage, iconSource(t.allocator, "<svg><rect"));
    try t.expect(std.meta.isError(iconSource(t.allocator, "GIF89a")));
}

test "bundle: names and paths" {
    const id = try defaultId(t.allocator, "My App 2");
    defer t.allocator.free(id);
    try t.expectEqualStrings("org.ztk.myapp2", id);
    try t.expectEqualStrings("/a/b", commonDir("/a/b/c", "/a/b/d"));
    try t.expectEqualStrings("/a", commonDir("/a/bc", "/a/bd"));
    try t.expectEqualStrings("/a/b", commonDir("/a/b", "/a/b/c"));
    try t.expectEqualStrings("/a/b", commonDir("/a/b/c", "/a/b"));
    try t.expectEqualStrings("/", commonDir("/x", "/y"));
    try t.expect(isMachO(&.{ 0xcf, 0xfa, 0xed, 0xfe }));
    try t.expect(!isMachO("\x7fELF"));
}

test "bundle: each file keeps its path relative to the main script" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const io = t.io;
    try tmp.dir.createDirPath(io, "a/css");
    try tmp.dir.createDirPath(io, "b");
    for ([_][]const u8{ "a/main.tcl", "a/x.css", "a/css/y.css", "b/z.tcl" }) |p| try tmp.dir.writeFile(io, .{ .sub_path = p, .data = "" });
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const base = try tmp.dir.realPathFileAlloc(io, ".", a);
    const p = struct {
        fn f(al: std.mem.Allocator, root: []const u8, rel: []const u8) []const u8 {
            return std.fs.path.join(al, &.{ root, rel }) catch unreachable;
        }
    }.f;
    const one = try layout(io, a, &.{ p(a, base, "a/main.tcl"), p(a, base, "a/x.css"), p(a, base, "a/css") });
    try t.expectEqualStrings("main.tcl", one[0]);
    try t.expectEqualStrings("x.css", one[1]);
    try t.expectEqualStrings("css", one[2]);
    const two = try layout(io, a, &.{ p(a, base, "a/main.tcl"), p(a, base, "b/z.tcl") });
    try t.expectEqualStrings("a/main.tcl", two[0]);
    try t.expectEqualStrings("b/z.tcl", two[1]);
    // The folder of the main script as a folder argument: its files go in at the top.
    const three = try layout(io, a, &.{ p(a, base, "a/main.tcl"), p(a, base, "a") });
    try t.expectEqualStrings("", three[1]);
}

test {
    _ = machosign;
}

/// Makes the folder of the output file `path` and its parents, as the
/// folder of an app bundle is made (ztk#1024). False, after an error
/// that names the folder, when it cannot be made.
fn makeParent(io: Io, err: *Io.Writer, path: []const u8) !bool {
    const dir = std.fs.path.dirname(path) orelse return true;
    Io.Dir.cwd().createDirPath(io, dir) catch |e| {
        try err.print("ztk bundle: cannot make the folder {s} of {s}: {s}\n", .{ dir, path, @errorName(e) });
        return false;
    };
    return true;
}

/// The time of the run of the web check, in milliseconds.
const web_check_ms = 3000;

/// `ztk bundle --target web --check main.tcl [files]` (ztk#1025): the
/// scan of the scripts and a run of the app (`bundle/webcheck.zig`).
/// The run is a child `ztk --web-check-run PAYLOAD MS --headless` of the
/// payload of the app with no capability. Gives 1 when it finds
/// something.
fn webCheck(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, tcl: TclVersion, limits: []const u8, paths: []const []const u8) !u8 {
    const files = try collect(io, a, paths);
    const c = try webFindings(io, a, env, err, tcl, limits, files) orelse return 1;
    try webcheck.report(err, c.findings, c.sources, null);
    return if (c.findings.len == 0) 0 else 1;
}

const Checked = struct { findings: []const webcheck.Finding, sources: []const webcheck.Source };

/// The findings of the scan and of the run of the files of an app, or
/// null after an error.
fn webFindings(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, tcl: TclVersion, limits: []const u8, files: []const appbin.File) !?Checked {
    var sources: std.ArrayList(webcheck.Source) = .empty;
    var findings: std.ArrayList(webcheck.Finding) = .empty;
    for (files, 0..) |f, k| {
        if (k != 0 and !std.mem.endsWith(u8, f.name, ".tcl") and !std.mem.endsWith(u8, f.name, ".tm")) continue;
        try sources.append(a, .{ .name = f.name, .text = f.data });
        try webcheck.scan(a, f.name, f.data, &findings);
    }
    const zip = appbin.payloadFor(a, files, "", null, tcl, limits, exec_env) catch |e| {
        try err.print("ztk bundle: {s}\n", .{appbin.describe(e)});
        return null;
    };
    const tmp_dir = env.get("TMPDIR") orelse env.get("TEMP") orelse "/tmp";
    var seed: [8]u8 = undefined;
    io.random(&seed);
    const tmp = try std.fmt.allocPrint(a, "{s}/ztk-webcheck-{x}.zip", .{ std.mem.trimEnd(u8, tmp_dir, "/\\"), std.mem.readInt(u64, &seed, .little) });
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = tmp, .data = zip });
    defer Io.Dir.cwd().deleteFile(io, tmp) catch {};
    const exe = try std.process.executablePathAlloc(io, a);
    var ms_buf: [16]u8 = undefined;
    const ms = try std.fmt.bufPrint(&ms_buf, "{d}", .{web_check_ms});
    const r = std.process.run(a, io, .{
        .argv = &.{ exe, "--web-check-run", tmp, ms, "--headless" },
        .timeout = .{ .duration = .{ .raw = .fromMilliseconds(web_check_ms + 30_000), .clock = .awake } },
    }) catch |e| {
        try err.print("ztk bundle: the run of the check: {s}\n", .{@errorName(e)});
        return null;
    };
    try webcheck.parseRun(a, r.stderr, sources.items, &findings);
    return .{ .findings = findings.items, .sources = sources.items };
}

const WebZip = struct {
    out_path: []const u8,
    runner: ?[]const u8,
    name: ?[]const u8,
    icon: ?[]const u8,
    /// The text of the description of the page (--description).
    description: ?[]const u8 = null,
    /// A page of the user in place of the launch page (--page).
    page: ?[]const u8 = null,
    force: bool,
    /// Take the module in parts (--split, ztk#845).
    split: bool = false,
    allow: []const u8,
    tcl: TclVersion,
    limits: []const u8,
    paths: []const []const u8,
    /// After the zip: serve its folder (--serve).
    serve: ?webserve.Options = null,
};

const piimage = @import("bundle/piimage.zig");
const pifirmware = @import("bundle/pifirmware.zig");

/// `WIDTHxHEIGHT` of `--screen`.
fn parseScreen(v: []const u8) ?piimage.Screen {
    const x = std.mem.indexOfScalar(u8, v, 'x') orelse return null;
    const w = std.fmt.parseInt(u32, v[0..x], 10) catch return null;
    const h = std.fmt.parseInt(u32, v[x + 1 ..], 10) catch return null;
    if (w < 64 or h < 64 or w > 4096 or h > 4096) return null;
    return .{ .w = w, .h = h };
}

const PiCard = struct {
    out_path: []const u8,
    runner: ?[]const u8,
    allow: []const u8,
    screen: ?piimage.Screen,
    wifi_dir: ?[]const u8 = null,
    paths: []const []const u8,
};

/// The files of `--wifi DIR` on the card: the network as `WIFI.TXT`, and
/// the firmware of the chip under the names that `src/pi.zig` reads. The
/// password goes only into `WIFI.TXT`: it is never in an error text.
fn piWifi(io: Io, a: std.mem.Allocator, err: *Io.Writer, dir: []const u8) !?[]ztcl.image.fat.File {
    var out: std.ArrayList(ztcl.image.fat.File) = .empty;
    const read = struct {
        fn f(io2: Io, a2: std.mem.Allocator, dir2: []const u8, name: []const u8, max: usize) ?[]u8 {
            const path = std.fs.path.join(a2, &.{ dir2, name }) catch return null;
            return Io.Dir.cwd().readFileAlloc(io2, path, a2, .limited(max)) catch null;
        }
    }.f;
    for (piimage.wifi_chip_files) |c| {
        if (read(io, a, dir, c.source, 8 << 20)) |data| try out.append(a, .{ .path = c.card, .data = data });
    }
    if (read(io, a, dir, "ssid", 256)) |ssid| {
        const pass = read(io, a, dir, "pass", 256) orelse "";
        const text = piimage.wifiText(std.mem.trim(u8, ssid, " \r\n"), std.mem.trim(u8, pass, " \r\n")) orelse {
            try err.print("ztk bundle: {s}: the name of the network has 1 to {d} bytes and the password at most {d}\n", .{ dir, piimage.max_ssid, piimage.max_pass });
            return null;
        };
        try out.append(a, .{ .path = piimage.wifi_file, .data = try a.dupe(u8, &text) });
    }
    if (out.items.len == 0) {
        try err.print("ztk bundle: --wifi {s}: the folder has none of ssid, 43430b0.bin, 43430b0.txt, 43430b0.clm_blob\n", .{dir});
        return null;
    }
    return try out.toOwnedSlice(a);
}

/// `ztk bundle --target pi-zero2 -o NAME.img main.tcl [files]`
/// (ztk#2446): the SD card image of `bundle/piimage.zig` for the
/// Raspberry Pi Zero 2 W. The kernel is `--runner`, or the runtime
/// `pi-zero2` (`ztk.img`). The app is `APP.ZIP`: its files and the
/// manifest `.ztcl/manifest` of `tools/pi-app.tcl`. The boot files of the
/// firmware come from `bundle/pifirmware.zig`.
fn piCard(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, o: PiCard) !u8 {
    if (!std.mem.endsWith(u8, o.out_path, ".img")) return usageError(err, "ztk bundle: --target pi-zero2 writes a card image: give -o NAME.img\n", .{});
    const kernel_path = try runtimePath(io, a, "pi-zero2", "ztk.img", o.runner);
    const kernel = Io.Dir.cwd().readFileAlloc(io, kernel_path, a, .limited(piimage.next_size)) catch |e| {
        try err.print("ztk bundle: {s}: {s}: the kernel of the Pi is the runtime pi-zero2, or --runner FILE (the kernel8.img of zig build pi)\n", .{ kernel_path, @errorName(e) });
        return 1;
    };
    const app_files = try collect(io, a, o.paths);
    const main_name = app_files[0].name;
    var entries: std.ArrayList(ztcl.zipwrite.Entry) = .empty;
    for (app_files) |f| try entries.append(a, .{ .name = f.name, .data = f.data });
    const caps = if (o.allow.len > 0) o.allow else "clock,event";
    try entries.append(a, .{ .name = ".ztcl/manifest", .data = try std.fmt.allocPrint(a, "script {s}\nallow {s}\nztk\n", .{ main_name, caps }) });
    const app = try ztcl.zipwrite.write(a, entries.items, true);
    const wifi: []const ztcl.image.fat.File = if (o.wifi_dir) |w| (try piWifi(io, a, err, w)) orelse return 1 else &.{};
    const fw = pifirmware.obtain(io, a, env, rt.consent, err) orelse return 1;
    var fw_files: [pifirmware.files.len]ztcl.image.fat.File = undefined;
    for (pifirmware.files, fw, &fw_files) |f, data, *slot| slot.* = .{ .path = f.name, .data = data };
    const img = try piimage.write(a, .{ .firmware = &fw_files, .kernel = kernel, .app = app, .screen = o.screen, .wifi = wifi });
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = o.out_path, .data = img });
    var d: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(img, &d, .{});
    try err.print("ztk bundle: {s}: {d} MiB, sha256 {s}\n", .{ o.out_path, img.len >> 20, std.fmt.bytesToHex(d, .lower) });
    return 0;
}

/// `ztk bundle --target web -o Name.zip main.tcl [files]` (ztk#1025):
/// the check, then a zip with the folder of `bundle/webzip.zig`. With a
/// finding it writes no zip, unless `--force`.
fn webZip(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, o: WebZip) !u8 {
    if (!std.mem.endsWith(u8, o.out_path, ".zip")) return usageError(err, "ztk bundle: --target web writes a zip: give -o Name.zip\n", .{});
    const base_name = std.fs.path.basename(o.out_path);
    const name = o.name orelse base_name[0 .. base_name.len - 4];
    if (!webzip.validName(name)) return usageError(err, "ztk bundle: bad name \"{s}\": the name of a web app has only letters, digits, '.', '_', and '-' (--name)\n", .{name});
    const icon_ext: ?[]const u8 = if (o.icon) |p| blk: {
        const ext = std.fs.path.extension(p);
        if (!std.ascii.eqlIgnoreCase(ext, ".png") and !std.ascii.eqlIgnoreCase(ext, ".svg")) return usageError(err, "ztk bundle: the icon of a web app is a .png or an .svg: {s}\n", .{p});
        break :blk if (std.ascii.eqlIgnoreCase(ext, ".png")) "png" else "svg";
    } else null;
    const files = try collect(io, a, o.paths);
    const c = try webFindings(io, a, env, err, o.tcl, o.limits, files) orelse return 1;
    if (c.findings.len > 0 and !o.force) {
        try webcheck.report(err, c.findings, c.sources, null);
        try err.writeAll("give --force to write the zip with the findings\n");
        return 1;
    }
    const m = try wasmModule(io, a, err, o.runner, o.allow, o.tcl, o.limits, files, if (o.split) .parts else .folder) orelse return 1;
    const dir = m.dir;
    var entries: std.ArrayList(ztcl.zipwrite.Entry) = .empty;
    const at = struct {
        fn f(al: std.mem.Allocator, n: []const u8, file: []const u8) ![]const u8 {
            return std.fmt.allocPrint(al, "{s}/{s}", .{ n, file });
        }
    }.f;
    try entries.append(a, .{ .name = try at(a, name, try std.fmt.allocPrint(a, "{s}.wasm", .{name})), .data = m.bytes });
    const icon_file: ?[]const u8 = if (icon_ext) |ext| try std.fmt.allocPrint(a, "icon.{s}", .{ext}) else null;
    const page_info: webzip.Page = .{ .name = name, .description = o.description, .icon = icon_file };
    const index = if (o.page) |pp| Io.Dir.cwd().readFileAlloc(io, pp, a, .limited(4 << 20)) catch |e| {
        try err.print("ztk bundle: --page {s}: {s}\n", .{ pp, @errorName(e) });
        return 1;
    } else try webzip.indexHtml(a, page_info);
    try entries.append(a, .{ .name = try at(a, name, "index.html"), .data = index });
    try entries.append(a, .{ .name = try at(a, name, "main.js"), .data = try webzip.mainJs(a, name) });
    try entries.append(a, .{ .name = try at(a, name, "manifest.webmanifest"), .data = try webzip.manifest(a, page_info) });
    try entries.append(a, .{ .name = try at(a, name, "README.txt"), .data = try webzip.readme(a, name) });
    for ([_][]const u8{ "ztk.js", "webgpu.js" }) |js| {
        const from = try std.fs.path.join(a, &.{ dir, js });
        const bytes = Io.Dir.cwd().readFileAlloc(io, from, a, .limited(16 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}: the web build has it next to ztk.wasm (zig-out/web, or the npm package @beetlebug/ztk)\n", .{ from, @errorName(e) });
            return 1;
        };
        try entries.append(a, .{ .name = try at(a, name, js), .data = bytes });
    }
    // The threads of an app with `allow thread` (ztk#2262), and the
    // modules of ztcl that ztk.js imports for a grant `dom` or `web:`
    // (ztk#2465). A runner of an older build has none.
    for (web_optional) |file| {
        const from = try std.fs.path.join(a, &.{ dir, file });
        const bytes = Io.Dir.cwd().readFileAlloc(io, from, a, .limited(16 << 20)) catch |e| switch (e) {
            error.FileNotFound => continue,
            else => |x| return x,
        };
        try entries.append(a, .{ .name = try at(a, name, file), .data = bytes });
    }
    // The parts of the module, which the page loads at their first use.
    for (m.parts) |file| {
        const from = try std.fs.path.join(a, &.{ std.fs.path.dirname(m.base_path) orelse ".", "parts", file });
        const bytes = Io.Dir.cwd().readFileAlloc(io, from, a, .limited(16 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}: a part of the module\n", .{ from, @errorName(e) });
            return 1;
        };
        try entries.append(a, .{ .name = try at(a, name, try std.fmt.allocPrint(a, "parts/{s}", .{file})), .data = bytes });
    }
    for (web_fonts) |font| {
        const from = try std.fs.path.join(a, &.{ dir, "fonts", font });
        // A runner of an older build has its fonts inside.
        const bytes = Io.Dir.cwd().readFileAlloc(io, from, a, .limited(16 << 20)) catch |e| switch (e) {
            error.FileNotFound => continue,
            else => |x| return x,
        };
        try entries.append(a, .{ .name = try std.fmt.allocPrint(a, "{s}/fonts/{s}", .{ name, font }), .data = bytes });
    }
    if (o.icon) |p| {
        const bytes = Io.Dir.cwd().readFileAlloc(io, p, a, .limited(16 << 20)) catch |e| {
            try err.print("ztk bundle: {s}: {s}\n", .{ p, @errorName(e) });
            return 1;
        };
        try entries.append(a, .{ .name = try at(a, name, icon_file.?), .data = bytes });
    }
    const zip = try ztcl.zipwrite.write(a, entries.items, true);
    if (std.fs.path.dirname(o.out_path)) |d| Io.Dir.cwd().createDirPath(io, d) catch |e| {
        try err.print("ztk bundle: cannot make the folder {s} of {s}: {s}\n", .{ d, o.out_path, @errorName(e) });
        return 1;
    };
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = o.out_path, .data = zip });
    try webcheck.report(err, c.findings, c.sources, o.out_path);
    try err.print("{s}: {d} bytes, the folder {s}/ ({s}.wasm: {d} bytes)\n", .{ o.out_path, zip.len, name, name, m.bytes.len });
    if (o.serve) |so| {
        // The files of the folder, by their path in it.
        const served = try a.alloc(webserve.File, entries.items.len);
        for (entries.items, served) |e, *f| f.* = .{ .path = e.name[name.len + 1 ..], .data = e.data };
        try err.flush();
        webserve.serve(io, a, err, served, so) catch |e| {
            try err.print("ztk bundle: --serve: {s}\n", .{@errorName(e)});
            return 1;
        };
    }
    return 0;
}

/// The files of the web build that a zip of `--target web` takes when
/// the runner has them: the threads of ztcl, `ztcl.mjs` (the DomHost of
/// a grant `dom`), and `ztcl-web.mjs` with its table `webidl-table.mjs`
/// (a grant `web:`). `ztk.js` imports them from its own folder.
pub const web_optional = [_][]const u8{ "ztcl-thread-worker.mjs", "ztcl-async.wasm", "ztcl.mjs", "ztcl-web.mjs", "webidl-table.mjs" };

/// `ztk bundle --target wasm -o app.wasm main.tcl [files]`: a copy of the
/// ztk web build (`ztk.wasm`) with the app in its bundle slot. The
/// payload of the slot (the form of `ztcl.wasmbundle`) has one file, the
/// zip and the manifest of the app as in a program of `ztk bundle`; the
/// page mounts it at `//zipfs:/app` (src/web.zig, web/ztk.js). The base
/// is `--runner`, or the `ztk.wasm` of the web build next to this
/// program (`webDirs`).
///
/// `dir` has the other files of the web build. With the module in parts
/// (ztk#845), `parts` has the paths of their files, in `parts/` next to
/// the module.
const WasmModule = struct { bytes: []u8, base_path: []const u8, dir: []const u8, parts: []const []const u8 };

/// The folders where the web build of ztk (`ztk.wasm`, `ztk.js`,
/// `webgpu.js`, and `fonts/`) can be, from the folder of this program:
/// `web/` next to it, as in a release archive (also Scoop and winget);
/// `../web/`, as `zig build wasm` writes `zig-out/web`; and
/// `../share/ztk/web/`, as the formula of Homebrew installs it (ztk#1329).
pub fn webDirs(a: std.mem.Allocator, exe_dir: []const u8) ![3][]const u8 {
    return .{
        try std.fs.path.join(a, &.{ exe_dir, "web" }),
        try std.fs.path.join(a, &.{ exe_dir, "..", "web" }),
        try std.fs.path.join(a, &.{ exe_dir, "..", "share", "ztk", "web" }),
    };
}

/// `ztk.wasm` of the installed runtime `web` that has the module in parts
/// next to it: lib/ztk/runtime/web/, or the cache of the user. It starts
/// no download.
fn splitRuntime(io: Io, a: std.mem.Allocator) !?[]const u8 {
    const exe = try std.process.executableDirPathAlloc(io, a);
    var list: [2]?[]const u8 = .{ try std.fs.path.join(a, &.{ exe, "..", "lib", "ztk", "runtime", "web", "ztk.wasm" }), null };
    if (rt.env) |env| if (runtimes.find("web")) |web| {
        list[1] = try runtimes.cachedPath(a, env, web);
    };
    for (list) |entry| {
        const p = entry orelse continue;
        const split = try std.fs.path.join(a, &.{ std.fs.path.dirname(p) orelse ".", "split", "ztk.wasm" });
        if (runtimes.exists(io, p) and runtimes.exists(io, split)) return p;
    }
    return null;
}

/// `ztk.wasm` of `runner`, of the first folder of `webDirs` that has
/// one of this build, or of the runtime `web`, with the app of `files` in its bundle
/// slot. Null after an error. With the form `parts` (`--split`), it takes
/// the module in parts, `split/ztk.wasm`, of the installed runtime `web`
/// (ztk#845): a release archive has only the one file. `folder` and
/// `parts` accept a `runner` in parts, as the zip has room for them.
fn wasmModule(io: Io, a: std.mem.Allocator, err: *Io.Writer, runner: ?[]const u8, allow: []const u8, tcl: TclVersion, limits: []const u8, files: []const appbin.File, form: enum { one_file, folder, parts }) !?WasmModule {
    const wb = ztcl.wasmbundle;
    // The web build next to this program, then the runtime `web`
    // (`runtimePath`): lib/ztk/runtime/web/, the cache of the user, or a
    // download (ztk#1370).
    const whole = runner orelse blk: {
        if (form == .parts) if (try splitRuntime(io, a)) |p| break :blk p;
        for (try webDirs(a, try std.process.executableDirPathAlloc(io, a))) |d| {
            const p = try std.fs.path.join(a, &.{ d, "ztk.wasm" });
            Io.Dir.cwd().access(io, p, .{}) catch continue;
            if (try sameBuild(io, a, p, false)) break :blk p;
        }
        break :blk try runtimePath(io, a, "web", "ztk.wasm", null);
    };
    const dir = std.fs.path.dirname(whole) orelse ".";
    const base_path = blk: {
        if (runner != null or form != .parts) break :blk whole;
        const p = try std.fs.path.join(a, &.{ dir, "split", "ztk.wasm" });
        Io.Dir.cwd().access(io, p, .{}) catch {
            try err.writeAll("ztk bundle: --split needs the web build in parts: install it with `ztk runtime install web`, or give the ztk.wasm of `zig build wasm-split` with --runner\n");
            return null;
        };
        break :blk p;
    };
    const base = Io.Dir.cwd().readFileAlloc(io, base_path, a, .limited(64 << 20)) catch |e| {
        if (runner == null) {
            if (rt.consent == .never) {
                try err.print("ztk bundle: no web build of ztk (ztk.wasm) on this computer, and --offline stops its download from the release of ztk {s} on GitHub. Run the command with no --offline, or give a ztk.wasm with --runner.\n", .{runtimes.version});
            } else {
                try err.writeAll("ztk bundle: this ztk has no web build (ztk.wasm). Install it with `ztk runtime install web`, or give it with --runner.\n");
            }
        } else {
            try err.print("ztk bundle: {s}: {s}: give the ztk.wasm of the web build of ztk with --runner\n", .{ base_path, @errorName(e) });
        }
        return null;
    };
    const names = try webzip.partNames(a, base);
    if (names.len == 0 and form == .parts) {
        try err.print("ztk bundle: {s}: this module is one file, and --split needs one in parts\n", .{base_path});
        return null;
    }
    if (names.len > 0 and form == .one_file) {
        try err.print("ztk bundle: {s}: this module is in parts, and --target wasm writes one file: give the whole ztk.wasm with --runner\n", .{base_path});
        return null;
    }
    const zip = appbin.payloadFor(a, files, allow, null, tcl, limits, exec_env) catch |e| {
        try err.print("ztk bundle: {s}\n", .{appbin.describe(e)});
        return null;
    };
    const payload = try wb.encode(a, &.{.{ .kind = .file, .name = appbin.wasm_entry, .data = zip }});
    const module = wb.patch(a, base, payload) catch |e| {
        try err.print("ztk bundle: {s}: {s}\n", .{ base_path, switch (e) {
            error.NotWasm, error.BadModule => "not a ztk.wasm module",
            error.NoSlot => "no bundle slot: use the ztk.wasm of the web build of this version of ztk (`ztk runtime install web`)",
            error.AlreadyBundle => "the module is a bundle already",
            error.TooLarge => "the bundle is too large",
            error.OutOfMemory => "out of memory",
        } });
        return null;
    };
    return .{ .bytes = module, .base_path = base_path, .dir = dir, .parts = names };
}

fn wasmBundle(io: Io, a: std.mem.Allocator, err: *Io.Writer, out_path: []const u8, runner: ?[]const u8, allow: []const u8, tcl: TclVersion, limits: []const u8, paths: []const []const u8) !u8 {
    const files = try collect(io, a, paths);
    const m = try wasmModule(io, a, err, runner, allow, tcl, limits, files, .one_file) orelse return 1;
    const base_path = m.base_path;
    const module = m.bytes;
    if (!try makeParent(io, err, out_path)) return 1;
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = out_path, .data = module });
    // The module has no font of its own (ztk#845): web/ztk.js fetches the
    // files of the folder fonts/ next to it. A runner of an older build
    // has its fonts inside and no such folder.
    const from_dir = try std.fs.path.join(a, &.{ std.fs.path.dirname(base_path) orelse ".", "fonts" });
    const to_dir = try std.fs.path.join(a, &.{ std.fs.path.dirname(out_path) orelse ".", "fonts" });
    if (!std.mem.eql(u8, from_dir, to_dir)) for (web_fonts) |name| {
        const from = try std.fs.path.join(a, &.{ from_dir, name });
        const bytes = Io.Dir.cwd().readFileAlloc(io, from, a, .limited(16 << 20)) catch |e| switch (e) {
            error.FileNotFound => continue,
            else => |x| return x,
        };
        try Io.Dir.cwd().createDirPath(io, to_dir);
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ to_dir, name }), .data = bytes });
    };
    return 0;
}

/// The font files of the web build, which `ztk bundle --target wasm`
/// copies next to the module, with their licenses.
const web_fonts = [_][]const u8{ "InterVariable.ttf", "JetBrainsMonoVariable.ttf", "LICENSE-Inter.txt", "LICENSE-JetBrainsMono.txt" };

test "the signature of a Mac app with an identity: codesign, then notarytool and stapler (#954)" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const only = try macSignSteps(a, "Notes.app", "Developer ID Application: A (T)", "Notes.app.entitlements", "Notes.zip", null);
    try std.testing.expectEqual(@as(usize, 1), only.len);
    try std.testing.expectEqualDeep(@as([]const []const u8, &.{ "codesign", "--force", "--options", "runtime", "--timestamp", "--entitlements", "Notes.app.entitlements", "--sign", "Developer ID Application: A (T)", "Notes.app" }), only[0]);
    const all = try macSignSteps(a, "Notes.app", "X", "Notes.app.entitlements", "Notes.zip", "notary");
    try std.testing.expectEqual(@as(usize, 4), all.len);
    try std.testing.expectEqualDeep(@as([]const []const u8, &.{ "ditto", "-c", "-k", "--keepParent", "Notes.app", "Notes.zip" }), all[1]);
    try std.testing.expectEqualDeep(@as([]const []const u8, &.{ "xcrun", "notarytool", "submit", "Notes.zip", "--keychain-profile", "notary", "--wait" }), all[2]);
    try std.testing.expectEqualDeep(@as([]const []const u8, &.{ "xcrun", "stapler", "staple", "Notes.app" }), all[3]);
}

test "the web build is next to the program, in ../web, or in ../share/ztk/web (ztk#1329)" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const ds = try webDirs(arena.allocator(), "ztk-1.0");
    const s = std.fs.path.sep_str;
    try std.testing.expectEqualStrings("ztk-1.0" ++ s ++ "web", ds[0]);
    try std.testing.expectEqualStrings("ztk-1.0" ++ s ++ ".." ++ s ++ "web", ds[1]);
    try std.testing.expectEqualStrings("ztk-1.0" ++ s ++ ".." ++ s ++ "share" ++ s ++ "ztk" ++ s ++ "web", ds[2]);
}

test "a word of a dry run is quoted for a shell" {
    var buf: [128]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    for ([_][]const u8{ "Notes.app", "Developer ID Application: A (T)", "it's", "" }) |x| {
        try shellWord(&w, x);
        try w.writeByte('|');
    }
    try std.testing.expectEqualStrings("Notes.app|'Developer ID Application: A (T)'|'it'\\''s'|''|", w.buffered());
}
