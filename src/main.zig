//! The `ztk` program. `ztk [flags] script.tcl [arguments]` runs a script
//! in a ztcl interpreter with the Tk commands of ztk. The program turns
//! on no capability of ztcl, so a script has the sandbox of ztcl. It
//! connects to Wayland on Linux and uses AppKit on macOS, or uses the
//! headless backend with `--headless`.
//! After the script it runs the event loop until `.` is deleted, or
//! until the number of frames of `--exit-after-frames` is drawn.
//! `ztk [flags] code claude ...` runs the script of
//! `library/code_claude.tcl` in place of a file: Claude Code in the
//! harness of ztcl, with the capabilities of `claude_caps`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const themes = @import("ztk").themes;
const builtin = @import("builtin");

/// libghostty-vt logs the sequences that it does not handle, each with a
/// scope of its own. The program writes only the log of the default scope.
pub const std_options: std.Options = .{ .logFn = logFn };

fn logFn(comptime level: std.log.Level, comptime scope: @EnumLiteral(), comptime format: []const u8, args: anytype) void {
    if (scope != .default) return;
    std.log.defaultLog(level, scope, format, args);
}
const Io = std.Io;
const ztcl = @import("ztcl");
const ztk = @import("ztk");

const usage =
    \\usage: ztk [flags] script.tcl [arguments]
    \\       ztk [flags]                                         on a terminal: an empty window and the shell of ztcl, with Tk
    \\       ztk [flags] < commands                              with no terminal: the commands come on stdin, as in wish
    \\       ztk [flags] app.wasm                                a WebAssembly app with the interface tk
    \\       ztk [flags] https://HOST/app.wasm                   the same from a URL, in a sandbox with no capability
    \\       ztk bundle -o Name.app [options] main.tcl [files]   (ztk bundle for its options)
    \\       ztk runtime list|install|update|remove|prune|path   the runtimes of ztk bundle (ztk runtime --help)
    \\       ztk get NAME[@VERSION]|list|update|remove|path      the packages of ztk, such as chromium (ztk get --help)
    \\       ztk sdk install|path|env                            the SDK of libztk for C, Go, and Rust (ztk sdk --help)
    \\       ztk image list|write IMAGE [DEVICE]                 write a disk image to an SD card (ztk image --help)
    \\       ztk --android [--device SERIAL] [--yes] main.tcl [files]   run as an app on an Android emulator or device, with its log here
    \\       ztk --ios [--device NAME] [--yes] main.tcl [files]         on macOS: run as an app in the iOS Simulator, with its output here
    \\       ztk --ios [--device NAME] [--yes] run [ARG...]             the same with the project of this folder; ztk run --ios [ARG...] too
    \\       ztk [flags] code claude [options] [-- claude-arg ...]   (Claude Code in the harness of ztcl)
    \\       ztk [flags] top PID|ADDRESS                         the observe panel of a program that runs with --observe
    \\       ztk run [FOLDER] [flags] [--] [ARG...]              run the project of FOLDER or of this folder (ztcl.project), with its capabilities
    \\       ztk doc NAME | -all                                  the reference entry of a Tcl command, or the page of a ztk command
    \\       ztk help [COMMAND]                                  the usage of ztk, or of run, test, bundle, runtime, get, or sdk
    \\       ztk test [--allow NAMES] [FILE...]                  run the tests of the project of this folder headless, with tcltest
    \\       ztk direct list                                     list the screens and the input devices for --direct, with a command for each screen
    \\       ztk direct perf [options]                           time the scroll and drag scenes on --direct and print a report
    \\  --headless               use the headless backend and the CPU renderer; on Linux, the apps with the same
    \\                           folder in ZTK_HEADLESS_DISPLAY share one display: selections, send, and winfo interps
    \\  --mcp                    run the script headless, then serve the MCP tools of ztk::debug on stdin and stdout
    \\  --mcp-window             show the window (empty with no script) and serve the same tools on stdin and stdout
    \\  --observe[=ADDRESS]      serve the observe panel (ztk top) on a local socket of the user
    \\  --cpu                    use the CPU renderer on Wayland
    \\  --net POLICY             the network policy of socket: loopback (the default), any, or allow=LIST of hosts, ranges, and ports
    \\  --exit-after-frames N    exit with status 0 after N frames; an idle window draws again after each second of the clock
    \\  --screenshot FILE.png    with --headless: write the last frame at the exit (a WebP for FILE.webp), also at `exit`; with no --exit-after-frames, the run ends after 60 s of the clock with no change
    \\  --time MS               with --headless: draw the first frame, then move the clock to MS
    \\  --clock virtual|real    with --headless: the clock of the timers. real (the default) waits, as in a window; virtual (the default of --screenshot, --exit-after-frames, --time, and --mcp) fires each timer at once
    \\  --scale N                with --headless or --direct: the scale of the window (--direct: from the size of the display by default)
    \\  --touch                  with --headless: a touch screen (tk touchscreen gives 1)
    \\  --fake-native ios|android  with --headless: fake native views in ztk::ios or ztk::android, for tests
    \\  --look NAME              with --headless: the look of a platform: linux (the default), windows, or macos
    \\  --size WxH               with --headless: the size of the screen and of the window of .
    \\  --direct                 needs --direct-unsafe-test-device (the VT is not fully owned yet)
    \\  --direct-unsafe-test-device  with --direct: run on a device that is free to lose its console
    \\  --fb DEVICE              with --direct: the framebuffer (default /dev/fb0)
    \\  --rotate 0|90|180|270    with --direct: the rotation of the panel
    \\  --touch-debounce MS      with --direct: the debounce time of a touch panel (default: 150 for a panel with one touch, 0 for multitouch)
    \\  --touch-rotate 0|90|180|270  with --direct: the turn of the touch panel against the display, added to --rotate (for a touch layer mounted turned)
    \\  --tty DEVICE             with --direct: the VT, for example /dev/tty1 (default: the terminal of the input), or none to leave the VT to another ztk on another screen
    \\  --input DEVICE           with --direct: an input device, as /dev/input/event3 or a link in /dev/input/by-id; give it again for more (default: all of them)
    \\  --output NAME            with --direct: auto (kms, else framebuffer), kms, framebuffer, or vulkan (kms, where the GPU draws into the images that the screen shows)
    \\  --renderer NAME          with --direct: auto (the GPU when the KMS screen shows its images, else the CPU renderer), cpu, or vulkan (the GPU, with a read back where the screen does not show its images; the CPU renderer draws when Vulkan cannot start)
    \\  --connector NAME         with --direct: the display for kms, as HDMI-A-1 or DSI-2 (default: the first connected)
    \\  --splash ART             with --direct: the splash at the start: lamplighter (the default), none, or a PNG or SVG file
    \\  --frame-clock NAME       with --direct and kms: vblank (start each frame just before the blank that shows it) or timer
    \\  --dark                   the dark color scheme
    \\  --test-commands          for the test files of Tk only: the test commands of the Tk test binary that need ztk, such as testembed (never in a bundled app)
    \\  --theme NAME             the look: ember (the default), modern, classic, or another name of ztk::style themes
    \\  --windowingsystem NAME   the result of tk windowingsystem: x11, win32, aqua, or ztk
    \\  --allow a,b              more capabilities of ztcl, with the names of the ztcl runner (file, channels, and clock are on), and the grants hotkey, webview, and chromium of ztk
    \\  --root DIR               the folder of the file commands (default: the paths of the host)
++ "\n" ++ ztcl.limitflags.usage ++
    \\  --tcl 8.6|9.0|9.1        the Tcl and Tk release that the script follows (default 9.1, or ZTCL_TCL)
    \\  --device SERIAL          with --android: the device (default: ANDROID_SERIAL, or the one device of adb devices)
    \\  --device NAME            with --ios: the simulator, a name or a UDID (default: ZTK_IOS_SIMULATOR, a booted iPhone, or the newest iPhone)
    \\  --gpu-info               open Vulkan with no window, print the device, and exit; the status is 1 when no device opens
    \\  version, --version       print the version, the Tcl release, the target, the build mode, and the commit
    \\  --help, -h               print this text
    \\  -name NAME               the name of the app (tk appname) and of the class of ".", as in wish
    \\  -geometry GEOMETRY       the geometry of ".", as in wish
    \\  -encoding NAME FILE      read the script FILE in the encoding NAME, as in wish
    \\  -help                    print the options of Tk's command line and stop, as wish does
    \\  -WORD [ARG...]           another word with one dash: no script, and the words go to $argv, as in wish
    \\
;

/// Prints the line of `ztk version`, in the form of `ztcl version`: the
/// version of build.zig.zon, the default Tcl release, the target, the
/// build mode, and the commit of `-Dcommit`.
fn printVersion(out: *std.Io.Writer) !void {
    const mode = switch (builtin.mode) {
        .Debug => "debug",
        .ReleaseSafe => "safe",
        .ReleaseFast => "fast",
        .ReleaseSmall => "small",
    };
    try out.print("ztk {s} ({s}) {s}-{s}-{s} {s}", .{ ztk.version, ztcl.interp.TclVersion.host_default.patchLevel(), @tagName(builtin.cpu.arch), @tagName(builtin.os.tag), @tagName(builtin.abi), mode });
    if (ztk.commit.len > 0) try out.print(" {s}", .{ztk.commit});
    try out.writeAll("\n");
}

var alsa_out: if (@hasDecl(ztcl, "alsa")) ztcl.alsa.HostOutput else void = undefined;
var coreaudio_out: ztcl.coreaudio.HostOutput = undefined;
var wasapi_out: if (@hasDecl(ztcl, "wasapi")) ztcl.wasapi.HostOutput else void = undefined;

/// The sound output of macOS and iOS for `ztcl::audio configure -device
/// default`: the output unit of CoreAudio (ztcl#1140), in the table of
/// the battery and the rest. The functions of that table do not read its
/// context, so the output takes it.
fn appleSound(table: *ztcl.device.Host, gpa: std.mem.Allocator) void {
    if (comptime !ztcl.coreaudio.supported) return;
    coreaudio_out = .{ .gpa = gpa };
    coreaudio_out.fill(table);
}

fn linuxSound(it: *ztcl.Interp, gpa: std.mem.Allocator) void {
    // A static program has no dlopen: ztcl loads libasound.so.2, for the
    // sound output and the microphone, with the ELF loader of ztk
    // (ztcl#2563, docs/dev/elf-loader.md).
    if (comptime ztk.elfload.supported and @hasDecl(ztcl, "dynlib") and @hasDecl(ztcl.dynlib, "setLoader")) {
        ztcl.dynlib.setLoader(.{ .open = ztk.elfload.dlOpen, .sym = ztk.elfload.dlSym, .close = ztk.elfload.dlClose });
    }
    if (comptime @hasDecl(ztcl, "alsa") and ztcl.alsa.supported) {
        alsa_out = .{ .gpa = gpa };
        var table: ztcl.device.Host = .{};
        alsa_out.fill(&table);
        it.hosts.device = table;
    }
}

/// The sound output of Windows for `ztcl::audio` (WASAPI in shared mode),
/// and the microphone of `ztcl::audio listen` with a ztcl that has it
/// (ztcl#2008).
fn windowsSound(it: *ztcl.Interp, gpa: std.mem.Allocator) void {
    if (comptime @hasDecl(ztcl, "wasapi") and ztcl.wasapi.supported) {
        wasapi_out = .{ .gpa = gpa };
        var table: ztcl.device.Host = .{};
        wasapi_out.fill(&table);
        it.hosts.device = table;
    }
}

/// The capabilities of `ztk code claude`, as in `ztcl code claude`
/// (src/cli/codecmd.zig of ztcl): the files of the host, `exec`, the
/// thread of the harness, and the event loop of its window.
const claude_caps = [_][]const u8{ "exec", "clock", "socket", "env", "thread", "event", "vm" };

/// The network policy of `ztk code claude`: the loopback addresses and
/// the hosts of Claude Code, for the NAT of a guest of `-isolation vm`.
/// A program on a host PTY reaches the network as the user.
const claude_net = "allow=127.0.0.0/8,::1,api.anthropic.com:443,*.anthropic.com:443,claude.ai:443,*.claude.ai:443,claude.com:443,*.claude.com:443";

/// The script of the window of `ztk code claude`.
const claude_script = @embedFile("library/code_claude.tcl");

/// The script of `ztk top`: the charts, then the panel. main sets the
/// stylesheet in `::ztk::priv::top_css` first.
const top_script = @embedFile("library/top/charts.tcl") ++ "\n" ++ @embedFile("library/top/top.tcl");
const top_css = @embedFile("library/top/top.css");

/// Gives the built-in text path a fallback face with color emoji: the
/// file of `ZTK_EMOJI_FONT`, or the emoji font of the system. An empty
/// `ZTK_EMOJI_FONT` turns it off. With a text engine of the system (Core
/// Text in a window of macOS), a font of the system gets its emoji from
/// the system, but the faces of the package (Inter, JetBrains Mono) draw
/// on the built-in path, so they need this face too: without it, an emoji
/// in Inter drew as a box in a window and in color headless (ztk#773).
/// The file is mapped, and the map stays until the program ends: the
/// emoji font of macOS has 190 MB, and a run reads only the pages of the
/// glyphs that it draws. A file that the font parser does not read is
/// left out with no message.
fn loadEmojiFont(io: Io, app: *ztk.App, from_env: ?[]const u8) void {
    // The file of Noto Color Emoji in the packages of Debian and Ubuntu,
    // Arch, and Fedora.
    const linux_files = [_][]const u8{
        "/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf",
        "/usr/share/fonts/noto/NotoColorEmoji.ttf",
        "/usr/share/fonts/google-noto-color-emoji-fonts/NotoColorEmoji.ttf",
        "/usr/share/fonts/google-noto-emoji/NotoColorEmoji.ttf",
    };
    const files: []const []const u8 = if (from_env) |p| &.{p} else switch (@import("builtin").os.tag) {
        .macos => &.{"/System/Library/Fonts/Apple Color Emoji.ttc"},
        .linux => &linux_files,
        else => return,
    };
    for (files) |path| {
        if (mapEmojiFont(io, app, path)) return;
    }
}

/// Maps one font file as a fallback face. False when the file is not
/// there or the font parser does not read it.
fn mapEmojiFont(io: Io, app: *ztk.App, path: []const u8) bool {
    if (path.len == 0 or !std.fs.path.isAbsolute(path)) return false;
    const file = Io.Dir.openFileAbsolute(io, path, .{}) catch return false;
    const len = if (file.stat(io)) |st| std.math.cast(usize, st.size) orelse 0 else |_| 0;
    if (len > 0) {
        if (file.createMemoryMap(io, .{ .len = len, .protection = .{ .read = true, .write = false }, .populate = false })) |m| {
            var map = m;
            if (app.fonts.addFallback(map.memory, 0)) |_| return true else |_| map.destroy(io);
        } else |_| {}
    }
    file.close(io);
    return false;
}

fn write(ctx: ?*anyopaque, bytes: []const u8) void {
    const w: *Io.Writer = @ptrCast(@alignCast(ctx.?));
    w.writeAll(bytes) catch {};
    // In the shell, the output of `puts` shows at once.
    if (shell_mode or stdin_mode) w.flush() catch {};
}

/// `puts stderr`: the standard error of the process, after the text of
/// `puts stdout` before it, so the two keep their order on one terminal
/// (ztk#750).
fn writeErr(ctx: ?*anyopaque, bytes: []const u8) void {
    if (out_for_err) |o| o.flush() catch {};
    const w: *Io.Writer = @ptrCast(@alignCast(ctx.?));
    w.writeAll(bytes) catch {};
    w.flush() catch {};
}

/// The writer of `puts stdout`, for the flush of `writeErr`.
var out_for_err: ?*Io.Writer = null;

/// True when ztk runs the shell: no script, and a terminal.
var shell_mode = false;

/// The shell of ztcl with the window: the keys go to the line editor of
/// the shell, and between them the event loop of ztk runs, so the window
/// draws and its callbacks run while the prompt waits. Ends at Ctrl-D on
/// an empty line, at `exit`, at the end of the input, or when the window
/// closes.
fn runShell(app: *ztk.App, it: *ztcl.Interp, io: Io, env: *const std.process.Environ.Map, out: *Io.Writer) !void {
    var sh = ztcl.shell.Shell.init(std.heap.smp_allocator, it, .{
        .io = io,
        .home = env.get("HOME") orelse env.get("USERPROFILE"),
        .no_color = env.get("NO_COLOR") != null,
        .editor_cmd = env.get("VISUAL") orelse env.get("EDITOR"),
        .provider = ztk.complete.provider,
    });
    defer sh.deinit();
    if (!sh.term.enableRaw()) return error.NoTerminal;
    defer sh.term.restore();
    try sh.begin();
    defer sh.term.write("\x1b[?2004l\x1b[0 q");
    var buf: [4096]u8 = undefined;
    while (app.root != null) {
        // The events that wait, with no block: the window stays live.
        var n_events: usize = 0;
        while (n_events < 64 and try app.doOneEvent(false)) n_events += 1;
        out.flush() catch {};
        if (app.root == null) break;
        // A key, or 16 ms, a frame of 60 Hz.
        const n = sh.term.read(&buf, if (sh.decoder.pending()) 30 else 16) orelse break;
        if (n == 0 and !sh.decoder.pending()) continue;
        if (!try sh.feed(buf[0..n], n == 0)) break;
    }
    if (app.root == null) sh.term.write("\r\nztk: the window closed\r\n");
}

/// True when ztk reads its commands on stdin: no script, and no terminal.
var stdin_mode = false;

/// The commands on stdin, as wish reads them with no script: each
/// complete command runs at the global level, an error goes to stderr,
/// and the event loop runs between the reads. Ends at the end of the
/// input or when `.` is gone.
fn runStdin(app: *ztk.App, it: *ztcl.Interp, err: *Io.Writer) !void {
    var cmd: std.ArrayList(u8) = .empty;
    defer cmd.deinit(app.gpa);
    var buf: [4096]u8 = undefined;
    while (app.root != null) {
        var n_events: usize = 0;
        while (n_events < 64 and try app.doOneEvent(false)) n_events += 1;
        if (app.root == null) break;
        const ms: i32 = if (app.shared_display != null) 5 else 16;
        const n = (try readStdin(&buf, ms)) orelse continue;
        if (n == 0) break;
        try cmd.appendSlice(app.gpa, buf[0..n]);
        // An event that came while the poll waited came before the
        // command: it runs first, as the event loop of wish takes its
        // sources in turn.
        n_events = 0;
        while (n_events < 64 and try app.doOneEvent(false)) n_events += 1;
        if (app.root == null) break;
        // Each line that ends a complete command runs it.
        var start: usize = 0;
        var i: usize = 0;
        while (i < cmd.items.len) : (i += 1) {
            if (cmd.items[i] != '\n') continue;
            const part = cmd.items[start .. i + 1];
            const q = try ztcl.value.newList(it.alloc(), &.{ .{ .str = "info" }, .{ .str = "complete" }, .{ .str = part } });
            const done = it.eval(try it.str(q)) catch continue;
            if (!std.mem.eql(u8, try it.str(done), "1")) continue;
            start = i + 1;
            app.runScript(part) catch |e| {
                const msg = if (e == error.TclError) it.str(it.result) catch "error" else @errorName(e);
                err.print("{s}\n", .{msg}) catch {};
                err.flush() catch {};
            };
            if (app.root == null) return;
        }
        std.mem.copyForwards(u8, cmd.items, cmd.items[start..]);
        cmd.shrinkRetainingCapacity(cmd.items.len - start);
    }
}

/// Waits at most `ms` for stdin, and reads it: null when no input came,
/// 0 at its end. The calls of POSIX on macOS and Linux: the system calls
/// of Linux read nothing on macOS (ztk#1851). Windows keeps the calls of
/// Linux, as before.
fn readStdin(buf: []u8, ms: i32) !?usize {
    // Windows has no poll of stdin: src/platform/winstdin.zig waits on a pipe, a
    // console, or a file (#2419).
    if (comptime builtin.os.tag == .windows) {
        const w = ztk.winstdin;
        return w.read(w.stdin() orelse return 0, buf, ms);
    }
    var pfd = [1]std.posix.pollfd{.{ .fd = 0, .events = std.posix.POLL.IN, .revents = 0 }};
    if (try std.posix.poll(&pfd, ms) == 0 or pfd[0].revents == 0) return null;
    return std.posix.read(0, buf) catch error.ReadFailed;
}

/// The class of "." for the name of -name: the name with a capital
/// first letter, as in Tk.
fn className(a: std.mem.Allocator, name: []const u8) ![]const u8 {
    const c = try a.dupe(u8, name);
    if (c.len > 0) c[0] = std.ascii.toUpper(c[0]);
    return c;
}

fn fail(err: *Io.Writer, comptime fmt: []const u8, args: anytype) noreturn {
    err.print(fmt, args) catch {};
    err.flush() catch {};
    ztk.console.restoreNow();
    std.process.exit(1);
}

/// The panic handler gives the text console back, and then does what Zig does.
/// The MCP server of `--mcp`: one JSON-RPC message on each line of
/// stdin, and each answer on one line of stdout. The procs of
/// `src/library/debug.tcl` answer. The app runs only inside the calls.
fn serveMcp(io: Io, it: *ztcl.Interp, app: *ztk.App, out: *Io.Writer) !void {
    var in_buf: [1 << 20]u8 = undefined;
    var in_r: Io.File.Reader = .init(.stdin(), io, &in_buf);
    const in = &in_r.interface;
    // The trace is on from the start, so ui_ran has the events of each call.
    _ = it.eval("ztk::debug trace start") catch {};
    while (true) {
        const line = in.takeDelimiterExclusive('\n') catch |e| switch (e) {
            error.EndOfStream => return,
            else => return e,
        };
        _ = in.take(1) catch {};
        const call = try ztcl.value.newList(it.alloc(), &.{ .{ .str = "::ztk::priv::dbg::mcp" }, .{ .str = line } });
        const answer = it.eval(try it.str(call)) catch |e| {
            const msg = if (e == error.TclError) it.str(it.result) catch "error" else @errorName(e);
            std.debug.print("ztk: --mcp: {s}\n", .{msg});
            continue;
        };
        const text = try it.str(answer);
        if (text.len > 0) {
            try out.writeAll(text);
            try out.writeAll("\n");
            try out.flush();
        }
        _ = app.maybeCompact();
        if (app.root == null) return;
    }
}

/// What the MCP client of `--mcp-window` learns of the window at the
/// start. The client is Claude Code in `ztk code claude`.
const mcp_window_instructions =
    \\This server is a live ztk window on the screen of the person, empty at the start. Build the user interface that the person asks for in it: run Tcl and Tk code with tcl_eval (widgets, pack, grid, bindings, ttk and the styles of ztk); what it makes stays in the window until it closes, and the person sees each change at once. Look at the result with ui_snapshot and ui_tree, explain a layout with ui_explain and ui_geometry, and try the app with ui_click and ui_type. Keep the code that you run in a file of the project too, so the person can run the app again with `ztk FILE`.
;

/// The MCP server of `--mcp-window`: the same calls as `serveMcp`, with
/// the window live. Between the lines of stdin the event loop runs, so
/// the window draws and its callbacks run while the client thinks; a
/// line runs when it is whole. Ends at the end of stdin, or when the
/// window closes.
fn serveMcpLive(it: *ztcl.Interp, app: *ztk.App, out: *Io.Writer) !void {
    if (comptime @import("builtin").os.tag == .windows) return error.NotOnWindowsYet;
    _ = it.eval("ztk::debug trace start") catch {};
    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(std.heap.smp_allocator);
    var chunk: [65536]u8 = undefined;
    while (app.root != null) {
        var n_events: usize = 0;
        while (n_events < 64 and try app.doOneEvent(false)) n_events += 1;
        if (app.root == null) return;
        var fds = [_]std.posix.pollfd{.{ .fd = 0, .events = std.posix.POLL.IN, .revents = 0 }};
        if (try std.posix.poll(&fds, 16) == 0) continue;
        const n = std.posix.read(0, &chunk) catch return;
        if (n == 0) return;
        try buf.appendSlice(std.heap.smp_allocator, chunk[0..n]);
        if (buf.items.len > 64 << 20) return error.LineTooLong;
        while (std.mem.indexOfScalar(u8, buf.items, '\n')) |nl| {
            const line = std.mem.trimEnd(u8, buf.items[0..nl], "\r");
            if (line.len > 0) {
                const call = try ztcl.value.newList(it.alloc(), &.{ .{ .str = "::ztk::priv::dbg::mcp" }, .{ .str = try it.alloc().dupe(u8, line) } });
                if (it.eval(try it.str(call))) |answer| {
                    const text = try it.str(answer);
                    if (text.len > 0) {
                        try out.writeAll(text);
                        try out.writeAll("\n");
                        try out.flush();
                    }
                } else |e| {
                    const msg = if (e == error.TclError) it.str(it.result) catch "error" else @errorName(e);
                    std.debug.print("ztk: --mcp-window: {s}\n", .{msg});
                }
            }
            const rest = buf.items.len - nl - 1;
            std.mem.copyForwards(u8, buf.items[0..rest], buf.items[nl + 1 ..]);
            buf.shrinkRetainingCapacity(rest);
            _ = app.maybeCompact();
            if (app.root == null) return;
        }
    }
}

pub const panic = std.debug.FullPanic(onPanic);

fn onPanic(msg: []const u8, first_trace_addr: ?usize) noreturn {
    ztk.console.restoreNow();
    std.debug.defaultPanic(msg, first_trace_addr);
}

/// The Io of the clock and event hosts of ztcl, set at the start of main.
var host_io: Io = undefined;

fn hostNow(_: ?*anyopaque) i64 {
    const t = Io.Clock.real.now(host_io);
    return @intCast(@divFloor(t.toNanoseconds(), 1000));
}

fn hostTicks(_: ?*anyopaque) i64 {
    const t = Io.Clock.awake.now(host_io);
    return @intCast(@divFloor(t.toNanoseconds(), 1000));
}

fn hostSleep(_: ?*anyopaque, micros: i64) void {
    Io.sleep(host_io, .fromNanoseconds(micros * 1000), .awake) catch {};
}

/// The TZif data of a zone for `clock` (`sys/timezone.zig`).
fn hostZone(_: ?*anyopaque, name: []const u8, a: std.mem.Allocator) ?[]const u8 {
    return ztk.timezone.named(host_io, name, a);
}

/// The TZif data of the zone of the system, the local zone of `clock`.
fn hostLocal(_: ?*anyopaque, a: std.mem.Allocator) ?[]const u8 {
    return ztk.timezone.system(host_io, a);
}

var exit_out: ?*Io.Writer = null;
var exit_err: ?*Io.Writer = null;

/// The state of `--screenshot`, for `writeScreenshot` at `exit` and at
/// the end of mainHost. Set only with `--screenshot`, after `App.init`.
var shot_file: ?[]const u8 = null;
var shot_app: ?*ztk.App = null;
var shot_head: ?*ztk.headless.Headless = null;
var shot_gpa: ?std.mem.Allocator = null;
var shot_io: ?Io = null;
/// True when the end of mainHost prints the `frames: N` line.
var shot_frames = false;
/// True after the first call of `writeScreenshot`.
var shot_done: bool = false;

fn flushOutput() void {
    if (exit_out) |o| o.flush() catch {};
}

/// The environment of the process, for the address and the token of
/// --observe.
var env_map: ?*const std.process.Environ.Map = null;

fn envGet(name: []const u8) ?[]const u8 {
    const m = env_map orelse return null;
    return m.get(name);
}

/// Parses the WIDTHxHEIGHT of --size, each from 1 to 16384.
fn parseSize(text: []const u8) ?ztk.geom.Size {
    const x = std.mem.indexOfScalar(u8, text, 'x') orelse return null;
    const w = std.fmt.parseInt(i32, text[0..x], 10) catch return null;
    const h = std.fmt.parseInt(i32, text[x + 1 ..], 10) catch return null;
    if (w < 1 or h < 1 or w > 16384 or h > 16384) return null;
    return .{ .w = w, .h = h };
}

test "main: parseSize" {
    try std.testing.expectEqual(ztk.geom.Size{ .w = 390, .h = 844 }, parseSize("390x844").?);
    try std.testing.expect(parseSize("390") == null);
    try std.testing.expect(parseSize("0x844") == null);
    try std.testing.expect(parseSize("390x+") == null);
    try std.testing.expect(parseSize("20000x10") == null);
}

const DataEnv = struct { home: ?[]const u8 = null, xdg_data_home: ?[]const u8 = null, appdata: ?[]const u8 = null, saved_games: ?[]const u8 = null, xdg_documents_dir: ?[]const u8 = null, documents: ?[]const u8 = null };

/// The documents folder of the user on a desktop (`tk documents`,
/// ztk#2149): the known folder Documents on Windows, `~/Documents` on
/// macOS, and `$XDG_DOCUMENTS_DIR` or `~/Documents` on Linux and the BSDs.
/// A relative XDG_DOCUMENTS_DIR is ignored. Null when the system gives no
/// folder. The folder is not made here.
fn documentsDir(a: std.mem.Allocator, os: std.Target.Os.Tag, env: DataEnv) !?[]const u8 {
    switch (os) {
        .windows => return env.documents,
        .ios, .freestanding, .wasi => return null,
        else => {
            if (os != .macos) if (env.xdg_documents_dir) |x| if (x.len > 0 and x[0] == '/') return x;
            const home = env.home orelse return null;
            if (home.len == 0) return null;
            return try std.fmt.allocPrint(a, "{s}/Documents", .{home});
        },
    }
}

test "main: documentsDir gives the documents folder of each system" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const eq = std.testing.expectEqualStrings;
    try eq("/h/u/Documents", (try documentsDir(a, .linux, .{ .home = "/h/u" })).?);
    try eq("/x/docs", (try documentsDir(a, .linux, .{ .home = "/h/u", .xdg_documents_dir = "/x/docs" })).?);
    try eq("/h/u/Documents", (try documentsDir(a, .linux, .{ .home = "/h/u", .xdg_documents_dir = "rel" })).?);
    try eq("/u/me/Documents", (try documentsDir(a, .macos, .{ .home = "/u/me", .xdg_documents_dir = "/x" })).?);
    try eq("C:\\Users\\u\\Documents", (try documentsDir(a, .windows, .{ .documents = "C:\\Users\\u\\Documents" })).?);
    try std.testing.expect((try documentsDir(a, .windows, .{ .home = "/h/u" })) == null);
    try std.testing.expect((try documentsDir(a, .linux, .{})) == null);
}

/// The folder of the saves of a game on a desktop (`game save`, ztk#946):
/// the folder of `tk appdata` on Linux, the BSDs, and macOS, and the known
/// folder Saved Games on Windows, each with the name of the app. With no
/// such folder, the error gives the cause.
fn gameDataDir(a: std.mem.Allocator, os: std.Target.Os.Tag, env: DataEnv, name: []const u8) !union(enum) { dir: []const u8, missing: []const u8 } {
    if (os == .windows) {
        const base = env.saved_games orelse return .{ .missing = "the system gives no folder Saved Games" };
        if (base.len == 0) return .{ .missing = "the system gives no folder Saved Games" };
        const stem = name[0 .. name.len - std.fs.path.extension(name).len];
        return .{ .dir = try std.fmt.allocPrint(a, "{s}\\{s}", .{ base, if (stem.len == 0) name else stem }) };
    }
    if (try appDataDir(a, os, env, name)) |d| return .{ .dir = d };
    return .{ .missing = "HOME is not set, so the data folder of the user is not known" };
}

test "main: gameDataDir gives the folder of the saves of a game" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const eq = std.testing.expectEqualStrings;
    try eq("/x/data/jumper", (try gameDataDir(a, .linux, .{ .home = "/h/u", .xdg_data_home = "/x/data" }, "jumper.tcl")).dir);
    try eq("/h/u/.local/share/jumper", (try gameDataDir(a, .linux, .{ .home = "/h/u" }, "jumper.tcl")).dir);
    try eq("/h/u/Library/Application Support/jumper", (try gameDataDir(a, .macos, .{ .home = "/h/u" }, "jumper")).dir);
    try eq("C:\\Users\\u\\Saved Games\\jumper", (try gameDataDir(a, .windows, .{ .appdata = "C:\\Users\\u\\AppData\\Roaming", .saved_games = "C:\\Users\\u\\Saved Games" }, "jumper.tcl")).dir);
    try eq("HOME is not set, so the data folder of the user is not known", (try gameDataDir(a, .linux, .{}, "jumper")).missing);
    try eq("the system gives no folder Saved Games", (try gameDataDir(a, .windows, .{ .appdata = "C:\\x" }, "jumper")).missing);
}

/// The data folder of the user for the app `name` (`tk appdata` on a
/// desktop): `$XDG_DATA_HOME/NAME`, or `~/.local/share/NAME`, on Linux and
/// the BSDs, `~/Library/Application Support/NAME` on macOS, and
/// `%APPDATA%\NAME` on Windows. NAME is the name of the app with no
/// extension, so `notes.tcl` keeps its data in `notes`. A relative
/// XDG_DATA_HOME is ignored, as the base directory specification says.
/// Null when the variables are not set. The folder is not made here.
fn appDataDir(a: std.mem.Allocator, os: std.Target.Os.Tag, env: DataEnv, name: []const u8) !?[]const u8 {
    const stem = name[0 .. name.len - std.fs.path.extension(name).len];
    const n = if (stem.len == 0) name else stem;
    switch (os) {
        .windows => {
            const base = env.appdata orelse return null;
            if (base.len == 0) return null;
            return try std.fmt.allocPrint(a, "{s}\\{s}", .{ base, n });
        },
        .macos => {
            const home = env.home orelse return null;
            if (home.len == 0) return null;
            return try std.fmt.allocPrint(a, "{s}/Library/Application Support/{s}", .{ home, n });
        },
        .ios, .freestanding, .wasi => return null,
        else => {
            if (env.xdg_data_home) |x| if (x.len > 0 and x[0] == '/') return try std.fmt.allocPrint(a, "{s}/{s}", .{ x, n });
            const home = env.home orelse return null;
            if (home.len == 0) return null;
            return try std.fmt.allocPrint(a, "{s}/.local/share/{s}", .{ home, n });
        },
    }
}

test "main: appDataDir gives the data folder of each system" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const eq = std.testing.expectEqualStrings;
    try eq("/x/data/notes", (try appDataDir(a, .linux, .{ .home = "/h/u", .xdg_data_home = "/x/data" }, "notes.tcl")).?);
    try eq("/h/u/.local/share/notes", (try appDataDir(a, .linux, .{ .home = "/h/u" }, "notes.tcl")).?);
    try eq("/h/u/.local/share/notes", (try appDataDir(a, .linux, .{ .home = "/h/u", .xdg_data_home = "rel" }, "notes")).?);
    try eq("/u/me/Library/Application Support/notes", (try appDataDir(a, .macos, .{ .home = "/u/me" }, "notes.tcl")).?);
    try eq("C:\\Users\\u\\AppData\\Roaming\\notes", (try appDataDir(a, .windows, .{ .appdata = "C:\\Users\\u\\AppData\\Roaming" }, "notes")).?);
    try eq("/h/u/.local/share/ztk", (try appDataDir(a, .freebsd, .{ .home = "/h/u" }, "ztk")).?);
    try std.testing.expect((try appDataDir(a, .linux, .{}, "notes")) == null);
    try std.testing.expect((try appDataDir(a, .windows, .{ .home = "/h/u" }, "notes")) == null);
}

/// The shared display of the app, which `exit` closes.
var exit_display: ?*ztk.hdisplay.Display = null;

fn exitNow(code: u8) noreturn {
    ztk.observe.stop();
    // The end of mainHost prints the frames line and writes the picture
    // before it calls exitNow for a status. Here the draws stop first, as
    // at the end of mainHost, so the count includes the last frame.
    finishShot();
    if (exit_out) |o| o.flush() catch {};
    if (exit_err) |e| e.flush() catch {};
    // `exit` skips the defers of main, so the console goes back here,
    // and the app leaves the shared display.
    ztk.console.restoreNow();
    if (exit_display) |d| d.close();
    std.process.exit(code);
}

/// Writes the picture of `--screenshot` and the `frames: N` line once.
/// `exit` calls it before it destroys the windows (`App.before_exit`),
/// and `exitNow` calls it after.
fn finishShot() void {
    if (shot_done) return;
    writeScreenshot();
    if (shot_frames) if (shot_app) |app| {
        if (exit_err) |e| e.print("frames: {d}\n", .{app.frames}) catch {};
    };
}

/// The app that a stop signal ends, for `watchStop`. Null after the end
/// of the app.
var stop_app: std.atomic.Value(?*ztk.App) = .init(null);
/// Set by `onStopSignal`.
var stop_flag: std.atomic.Value(bool) = .init(false);

/// The count of stop signals.
var stop_count: std.atomic.Value(u8) = .init(0);

/// SIGTERM and SIGINT with `ZTK_FRAME_STATS`: the event loop ends as at
/// the close of the last window, so the table of the frames prints. The
/// handler only sets a flag. `watchStop` wakes the loop. A tool such as
/// `timeout` sends a signal to the process and to its group, so the
/// second signal also only sets the flag. The third ends the process.
fn onStopSignal(sig: std.posix.SIG) callconv(.c) void {
    stop_flag.store(true, .release);
    if (stop_count.fetchAdd(1, .monotonic) < 2) return;
    const code: u8 = @intCast(128 + @backingInt(sig));
    if (comptime builtin.os.tag == .linux) std.os.linux.exit_group(code) else std.c._exit(code);
}

/// Wakes the wait of the main thread after a stop signal. A signal
/// handler cannot call the wake of each backend safely, so this thread
/// looks at the flag each 20 ms.
fn watchStop(io: Io) void {
    while (!stop_flag.load(.acquire)) Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
    const app = stop_app.load(.acquire) orelse return;
    app.stop_signal.store(true, .release);
    app.platform.wake();
}

/// Installs `onStopSignal` for SIGTERM and SIGINT on Linux and macOS.
fn stopOnSignal(app: *ztk.App, io: Io) void {
    if (comptime !(builtin.os.tag == .linux or builtin.os.tag.isDarwin())) return;
    stop_app.store(app, .release);
    const t = std.Thread.spawn(.{}, watchStop, .{io}) catch return;
    t.detach();
    const act: std.posix.Sigaction = .{
        .handler = .{ .handler = onStopSignal },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    std.posix.sigaction(.TERM, &act, null);
    std.posix.sigaction(.INT, &act, null);
}

/// Writes the last frame to the file of `--screenshot`. `exitNow` and the
/// end of mainHost call it. The first call writes, and the later calls
/// return.
fn writeScreenshot() void {
    if (shot_done) return;
    shot_done = true;
    const file = shot_file orelse return;
    const app = shot_app orelse return;
    const h = shot_head orelse return;
    const gpa = shot_gpa orelse return;
    const io = shot_io orelse return;
    app.render.flush();
    // The render thread draws the held frame of an animation again into
    // the image of the window. The screenshot reads that image, so the
    // draws stop first. At the end of mainHost, this is a second call.
    app.stopRenders();
    const win = app.window orelse return;
    const img = (h.composite(gpa, win) catch |e| return shotError(e)) orelse return;
    defer gpa.free(img.pixels);
    // A file name that ends with .webp gets a lossless WebP, else a PNG.
    const bytes = (if (std.ascii.endsWithIgnoreCase(file, ".webp")) ztk.webp.encode(gpa, img) else ztk.png.encode(gpa, img)) catch |e| return shotError(e);
    defer gpa.free(bytes);
    Io.Dir.cwd().writeFile(io, .{ .sub_path = file, .data = bytes }) catch |e| return shotError(e);
}

/// Prints an error of `writeScreenshot` and returns.
fn shotError(e: anyerror) void {
    if (exit_err) |err| err.print("ztk: --screenshot: {s}\n", .{@errorName(e)}) catch {};
}

/// On iOS, the start code of Zig 0.17 cannot make the `Threaded` Io of
/// `main(init)`, because `Threaded` does not compile for iOS. `mainIos`
/// gets the arguments, and UIKit runs the body with the libc `Io` of
/// ztcl.
pub const main = if (builtin.os.tag == .ios) mainIos else mainHost;

/// The `Io` of `std.debug`: the libc `Io` on iOS, and the default elsewhere.
pub const std_options_debug_io: Io = if (builtin.os.tag == .ios) ztcl.procio.libc_io else std.Options.debug_threaded_io.?.io();

var ios_minimal: std.process.Init.Minimal = undefined;

/// The start of the iOS app. The app of `ztk bundle` has the main script
/// in `ztk.conf` next to the program (`bundle.start`).
fn mainIos(minimal: std.process.Init.Minimal) void {
    ios_minimal = minimal;
    ztk.uikit.run(iosBody);
}

fn iosBody() u8 {
    const gpa = std.heap.c_allocator;
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    var environ_map = std.process.Environ.createMap(ios_minimal.environ, gpa) catch return 1;
    defer environ_map.deinit();
    mainHost(.{
        .minimal = ios_minimal,
        .arena = &arena,
        .gpa = gpa,
        .io = ztcl.procio.libc_io,
        .environ_map = &environ_map,
        .preopens = .empty,
    }) catch return 1;
    return 0;
}

/// The folders where a later load of a DLL looks, on Windows: only the
/// folder of the system. A DLL that ztk or ztcl loads at its first use
/// (Direct3D 12, the hypervisor of `ztcl::vm`) and each DLL that a library
/// of the system loads by name then never come from the current folder,
/// the folder of the program, or PATH. The DLLs of the import table load
/// before `main`, and each one is in each Windows (tools/pe-imports.tcl of
/// ztcl checks the list in CI).
extern "kernel32" fn SetDefaultDllDirectories(flags: u32) callconv(.winapi) i32;

/// The script that sources the scripts of an app that run before its
/// main, then the main script.
fn sourceAll(it: *ztcl.Interp, a: std.mem.Allocator, before: []const []const u8, main_path: []const u8) ![]const u8 {
    var text: std.ArrayList(u8) = .empty;
    for (before) |b| {
        try text.appendSlice(a, try it.str(try ztcl.value.newList(a, &.{ .{ .str = "source" }, .{ .str = b } })));
        try text.append(a, '\n');
    }
    try text.appendSlice(a, try it.str(try ztcl.value.newList(a, &.{ .{ .str = "source" }, .{ .str = main_path } })));
    return text.items;
}

fn mainHost(init: std.process.Init) !void {
    if (comptime builtin.os.tag == .windows) _ = SetDefaultDllDirectories(0x800);
    // The first thing: the start time, for the time to the first frame.
    const start_us = ztk.loop.system_clock.now(null);
    const arena = init.arena.allocator();
    const io = init.io;
    // In a Debug build the allocator of std records a stack trace for each
    // allocation and checks each free. The interpreter allocates often, so
    // that made a Debug app many times slower and larger than a release
    // build. A Debug build uses the fast allocator of release builds, and
    // ZTK_DEBUG_ALLOC=1 gives the checks of std back, for a hunt of a leak
    // or of a double free.
    const gpa = if (builtin.mode == .debug and !std.mem.eql(u8, init.environ_map.get("ZTK_DEBUG_ALLOC") orelse "", "1"))
        std.heap.smp_allocator
    else
        init.gpa;
    const args = try init.minimal.args.toSlice(arena);
    // A subprocess of the Chromium engine of ztk::webview (ztk#1871): the
    // renderer and the services of Chromium are this program.
    if (ztk.webview_cef.subprocessMain(args)) |code| std.process.exit(code);
    // The child process of an isolated thread (`thread::create -isolation
    // process`): `--iso-fd N`, or `--iso-handle 0x...` on Windows, as for
    // the ztcl runner. ztk is the runner of its isolated threads, and the
    // child is a ztcl interpreter with no Tk.
    if (comptime ztcl.isothread.supported) {
        const flag = if (builtin.os.tag == .windows) "--iso-handle" else "--iso-fd";
        if (args.len == 3 and std.mem.eql(u8, args[1], flag)) {
            const fd: ztcl.isothread.Fd = if (comptime builtin.os.tag == .windows)
                @ptrFromInt(std.fmt.parseInt(usize, args[2], 0) catch std.process.exit(2))
            else
                std.fmt.parseInt(i32, args[2], 10) catch std.process.exit(2);
            host_io = io;
            std.process.exit(ztcl.isothread.childProcess(gpa, fd, .{
                .clock = .{ .now = hostNow, .zone = hostZone },
                .event = .{ .now = hostTicks, .sleep = hostSleep },
                .sandbox = true,
            }));
        }
    }
    if (comptime builtin.os.tag == .windows) attachConsole();
    host_io = io;

    var err_buf: [1024]u8 = undefined;
    // Streaming writers: a positional write to a pipe fails on Windows.
    var err_w: Io.File.Writer = .initStreaming(.stderr(), io, &err_buf);
    const err = &err_w.interface;
    var out_buf: [1 << 16]u8 = undefined;
    var out_w: Io.File.Writer = .initStreaming(.stdout(), io, &out_buf);
    const out = &out_w.interface;
    defer out.flush() catch {};
    defer err.flush() catch {};
    exit_out = out;
    exit_err = err;

    var headless = false;
    var mcp = false;
    var mcp_window = false;
    // The address of --observe=ADDRESS, empty for the default, or null.
    var observe_flag: ?[]const u8 = null;
    var dark = false;
    var theme: ?[]const u8 = null;
    // The options of the command line of wish: -name and -geometry.
    var tk_name: ?[]const u8 = null;
    var tk_geometry: ?[]const u8 = null;
    var windowing: ?[]const u8 = null;
    // The file commands and the file channels (open, read, puts to a file)
    // are on by default (decision of the user,
    // 2026-11-26). --allow turns on more.
    // The capabilities with no flag: the files and the channels, and the
    // clock, as a script of `wish` has them.
    var thread_limits: ztcl.thread.Limits = .{};
    var allow_bits: u64 = @backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels) | @backingInt(ztcl.interp.Capability.clock);
    var root_dir: ?[]const u8 = null;
    // The DNS-SD types of a bundled app, for `Interp.hosts.services_allow`.
    var services_allow: []const []const u8 = &.{};
    _ = &services_allow;
    // True after --allow or --root: an app from a URL takes neither.
    var grant_given = false;
    var hotkeys = false;
    var webview = false;
    var chromium = false;
    var direct_on = false;
    var splash_art: ztk.splash.Art = .lamplighter;
    var direct_opts: ztk.direct.Options = .{};
    var direct_inputs: [8][]const u8 = undefined;
    var direct_input_n: usize = 0;
    var max_frames: ?u64 = null;
    var screenshot: ?[]const u8 = null;
    var time_ms: ?i64 = null;
    var scale: f32 = 1;
    var scale_set = false;
    var touch = false;
    var real_clock: ?bool = null;
    var fake_native: ?[]const u8 = null;
    var look: ?[]const u8 = null;
    var screen_size: ?ztk.geom.Size = null;
    var script: ?[]const u8 = null;
    var app_before: []const []const u8 = &.{};
    var rest: []const [:0]const u8 = &.{};
    // `-encoding NAME FILE`, as in wish: the encoding of the main script.
    var source_encoding: ?[]const u8 = null;
    var harness = false;
    var top_mode = false;
    // A program with an app in its slot (`ztk bundle` with a target) runs
    // the app, reads no flag, and gives each word to the script.
    const own_app = ztk.appbin.own(io, arena) catch |e| fail(err, "ztk: cannot read the app in this program: {s}\n", .{@errorName(e)});
    if (own_app != null) rest = args[1..];
    // A program in a macOS or iOS app runs the main script of the app, and
    // each word of the command line is an argument of the script: `run`,
    // `test`, and the other words of ztk go to the script too (ztk#1921).
    const in_bundle = if (own_app == null) ztk.bundle.start(io, arena) else null;
    const plain = own_app == null and in_bundle == null;
    // `ztk run [flags] [ARG...]`: the project of this folder, as the
    // payload of a bundled app (runproject.zig).
    var run_payload: ?[]u8 = null;
    var run_net: ?[]const u8 = null;
    var run_prep: ?ztk.runproject.Prepared = null;
    // `ztk help [COMMAND]`: the usage of ztk or of one command
    // (ztk#2353). A file named help in this folder is the script, as
    // before.
    if (plain and args.len > 1 and args.len < 4 and std.mem.eql(u8, args[1], "help") and if (Io.Dir.cwd().access(io, "help", .{})) |_| false else |_| true) {
        const name = if (args.len == 3) args[2] else "";
        const text: []const u8 = if (name.len == 0) usage else if (std.mem.eql(u8, name, "run")) ztk.runproject.usage else if (std.mem.eql(u8, name, "test")) ztk.testproject.usage else if (std.mem.eql(u8, name, "bundle")) ztk.bundle.usage else if (std.mem.eql(u8, name, "runtime")) ztk.runtimecmd.usage else if (std.mem.eql(u8, name, "get")) ztk.getcmd.usage else if (std.mem.eql(u8, name, "sdk")) ztk.sdkcmd.usage else if (std.mem.eql(u8, name, "image")) ztk.imagecmd.usage else {
            err.print("ztk help: no command {s}: run, test, bundle, runtime, get, or sdk\n", .{name}) catch {};
            err.flush() catch {};
            std.process.exit(2);
        };
        try out.writeAll(text);
        try out.flush();
        std.process.exit(0);
    }
    // `ztk doc NAME` prints the reference entry of a Tcl command, and
    // `ztk doc -all` lists the entries, as `ztcl doc` does (ztk#2358).
    // A ztk or Tk command gets the address of its page. A file named
    // doc in this folder is the script, as before.
    if (plain and args.len == 3 and std.mem.eql(u8, args[1], "doc") and if (Io.Dir.cwd().access(io, "doc", .{})) |_| false else |_| true) {
        const name = args[2];
        if (std.mem.eql(u8, name, "-all")) {
            for (try ztcl.reftable.allNames(arena)) |n| try out.print("{s}\n", .{n});
            try out.flush();
            std.process.exit(0);
        }
        if (try ztcl.reftable.page(arena, name)) |text| {
            try out.writeAll(text);
            try out.flush();
            std.process.exit(0);
        }
        const base = if (std.mem.startsWith(u8, name, "ztk::")) name[5..] else name;
        try out.print("{s}: see https://beetlebug.org/ztk/commands/{s}/\n", .{ name, base });
        try out.flush();
        std.process.exit(0);
    }
    // `ztk run FOLDER [ARG...]` runs the project of FOLDER (ztk#2033).
    var run_skip: usize = 0;
    if (plain and args.len > 1 and std.mem.eql(u8, args[1], "run")) {
        // `ztk run --help` and `-h` before a -- print the usage of run.
        for (args[2..]) |a| {
            if (std.mem.eql(u8, a, "--")) break;
            if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
                try out.writeAll(ztk.runproject.usage);
                try out.flush();
                std.process.exit(0);
            }
        }
        var dir = Io.Dir.cwd();
        if (args.len > 2 and args[2].len > 0 and args[2][0] != '-') {
            if (Io.Dir.cwd().openDir(io, args[2], .{})) |d| {
                if (d.access(io, "ztcl.project", .{})) |_| {
                    dir = d;
                    run_skip = 1;
                } else |_| {}
            } else |_| {}
        }
        // `--build-extensions` among the flags lets the run build the
        // commands in Rust and Go of the project.
        const build_ext = for (args[2 + run_skip ..]) |a| {
            if (a.len == 0 or a[0] != '-' or std.mem.eql(u8, a, "--")) break false;
            if (std.mem.eql(u8, a, "--build-extensions")) break true;
        } else false;
        const prep = (ztk.runproject.prepare(io, arena, dir, init.environ_map, build_ext, err) catch |e| fail(err, "ztk run: {s}\n", .{@errorName(e)})) orelse {
            err.flush() catch {};
            std.process.exit(1);
        };
        run_payload = prep.payload;
        run_net = prep.net;
        run_prep = prep;
    }
    if (plain and args.len == 3 and std.mem.eql(u8, args[1], "direct") and std.mem.eql(u8, args[2], "list")) {
        ztk.direct.list(gpa, out) catch |e| fail(err, "ztk direct list: {s}\n", .{@errorName(e)});
        try out.flush();
        std.process.exit(0);
    }
    // `ztk direct perf` exists only where the direct backend is built
    // (Linux). Elsewhere --help still gives the usage, and a run says why
    // it cannot start, so "direct" is never taken for a script file.
    if (plain and !ztk.direct_enabled and args.len >= 3 and std.mem.eql(u8, args[1], "direct") and std.mem.eql(u8, args[2], "perf")) {
        for (args[3..]) |a| if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            try out.writeAll("usage: ztk direct perf [options]\n\nMeasures the scroll and drag scenes on the direct backend of Linux.\nThis build has no direct backend.\n");
            try out.flush();
            std.process.exit(0);
        };
        fail(err, "ztk direct perf: this build has no direct backend (Linux only)\n", .{});
    }
    if (plain and ztk.direct_enabled and args.len >= 3 and std.mem.eql(u8, args[1], "direct") and std.mem.eql(u8, args[2], "perf")) {
        const code = ztk.direct_perf.run(gpa, arena, io, init.environ_map, args[0], args[3..], out, err) catch |e| fail(err, "ztk direct perf: {s}\n", .{@errorName(e)});
        out.flush() catch {};
        err.flush() catch {};
        std.process.exit(code);
    }
    if (plain and args.len > 1 and std.mem.eql(u8, args[1], "test")) {
        for (args[2..]) |a| if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            try out.writeAll(ztk.testproject.usage);
            try out.flush();
            std.process.exit(0);
        };
        const code = ztk.testproject.run(io, gpa, arena, Io.Dir.cwd(), init.environ_map, args[2..], out, err) catch |e| fail(err, "ztk test: {s}\n", .{@errorName(e)});
        out.flush() catch {};
        err.flush() catch {};
        std.process.exit(code);
    }
    // `ztk --web-check-run PAYLOAD MS [flags]`: the run of the check of
    // `ztk bundle --target web` (ztk#1025). The app of the payload runs
    // with the commands of the web build (`bundle/webapp.zig`) and no
    // capability for MS milliseconds. Each error goes to stderr with its
    // stack, after `webcheck.record_mark`.
    var web_check_ms: ?u32 = null;
    if (plain and run_payload == null and args.len > 3 and std.mem.eql(u8, args[1], "--web-check-run")) {
        run_payload = Io.Dir.cwd().readFileAlloc(io, args[2], arena, .limited(256 << 20)) catch |e| fail(err, "ztk: {s}: {s}\n", .{ args[2], @errorName(e) });
        web_check_ms = std.fmt.parseInt(u32, args[3], 10) catch fail(err, "ztk: --web-check-run: bad time \"{s}\"\n", .{args[3]});
    }
    if (plain and args.len > 1 and std.mem.eql(u8, args[1], "runtime")) {
        for (args[2..]) |a| if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            try out.writeAll(ztk.runtimecmd.usage);
            try out.flush();
            std.process.exit(0);
        };
        const code = ztk.runtimecmd.run(io, arena, init.environ_map, args[2..], out, err) catch |e| fail(err, "ztk runtime: {s}\n", .{@errorName(e)});
        out.flush() catch {};
        err.flush() catch {};
        std.process.exit(code);
    }
    // `ztk get`: the packages of ztk, such as the Chromium engine of
    // ztk::webview (bundle/getcmd.zig, ztk#1871).
    if (plain and args.len > 1 and std.mem.eql(u8, args[1], "get")) {
        for (args[2..]) |a| if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            try out.writeAll(ztk.getcmd.usage);
            try out.flush();
            std.process.exit(0);
        };
        const code = ztk.getcmd.run(io, arena, init.environ_map, args[2..], out, err) catch |e| fail(err, "ztk get: {s}\n", .{@errorName(e)});
        out.flush() catch {};
        err.flush() catch {};
        std.process.exit(code);
    }
    // `ztk image`: a disk image to a removable disk (bundle/imagecmd.zig).
    if (plain and args.len > 1 and std.mem.eql(u8, args[1], "image")) {
        for (args[2..]) |a| if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            try out.writeAll(ztk.imagecmd.usage);
            try out.flush();
            std.process.exit(0);
        };
        const code = ztk.imagecmd.run(io, arena, init.environ_map, args[2..], out, err) catch |e| fail(err, "ztk image: {s}\n", .{@errorName(e)});
        out.flush() catch {};
        err.flush() catch {};
        std.process.exit(code);
    }
    // `ztk sdk`: the SDK of libztk for C, Go, and Rust (bundle/sdkcmd.zig).
    if (plain and args.len > 1 and std.mem.eql(u8, args[1], "sdk")) {
        for (args[2..]) |a| if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            try out.writeAll(ztk.sdkcmd.usage);
            try out.flush();
            std.process.exit(0);
        };
        const code = ztk.sdkcmd.run(io, arena, init.environ_map, args[2..], out, err) catch |e| fail(err, "ztk sdk: {s}\n", .{@errorName(e)});
        out.flush() catch {};
        err.flush() catch {};
        std.process.exit(code);
    }
    if (plain and args.len > 1 and std.mem.eql(u8, args[1], "bundle")) {
        // `ztk bundle --help` and `-h`: the options of bundle, with the
        // exit code 0.
        for (args[2..]) |a| if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            try out.writeAll(ztk.bundle.usage);
            try out.flush();
            std.process.exit(0);
        };
        const code = ztk.bundle.run(io, arena, init.environ_map, args[2..], err) catch |e| fail(err, "ztk bundle: {s}\n", .{@errorName(e)});
        err.flush() catch {};
        std.process.exit(code);
    }
    if (in_bundle) |b| {
        script = b.main;
        root_dir = b.root;
        allow_bits = b.allow;
        webview = b.webview;
        hotkeys = b.hotkey;
        rest = args[1..];
        // ztk.conf checked the line (`bundle.parseConf`).
        ztcl.limitflags.parseText(&thread_limits, b.limits) catch {};
        // The DNS-SD types of --bonjour (ztcl#2183).
        if (comptime @hasField(@FieldType(ztcl.Interp, "hosts"), "services_allow")) if (b.services.len > 0) {
            var list: std.ArrayList([]const u8) = .empty;
            var parts = std.mem.tokenizeScalar(u8, b.services, ',');
            while (parts.next()) |part| try list.append(arena, part);
            services_allow = list.items;
        };
    }
    var force_cpu = false;
    // The Tcl release of the script: --tcl, else ZTCL_TCL, else 9.1, as
    // in the ztcl runner. A bundled app gives its own (`appbin.mount`).
    var tcl_release: ?ztcl.interp.TclVersion = null;
    // `--android` and `--ios`: the script runs as an app on an Android
    // device (src/bundle/android_run.zig) or in the iOS Simulator
    // (src/bundle/iosrun.zig), with the words of --device, --allow, and --tcl.
    var android = false;
    var ios_sim = false;
    var device: ?[]const u8 = null;
    var allow_text: ?[]const u8 = null;
    var tcl_text: ?[]const u8 = null;
    var run_yes = false;
    // `--net POLICY`: the network policy of socket (ztk#758). The default
    // is loopback, as in ztcl.
    var net_text: ?[]const u8 = null;
    var i: usize = if (web_check_ms != null) 4 else if (run_payload != null) 2 + run_skip else 1;
    while (in_bundle == null and own_app == null and i < args.len) : (i += 1) {
        const a: []const u8 = args[i];
        // After `run`, the first word that is no flag starts the words
        // of the script.
        if (run_payload != null and (a.len == 0 or a[0] != '-')) {
            rest = args[i..];
            break;
        }
        if (run_payload != null and std.mem.eql(u8, a, "--build-extensions")) {
            // Read by `ztk run` above.
        } else if (std.mem.eql(u8, a, "--headless")) {
            headless = true;
        } else if (std.mem.eql(u8, a, "--android")) {
            android = true;
        } else if (std.mem.eql(u8, a, "--device")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            device = args[i];
        } else if (std.mem.eql(u8, a, "--mcp")) {
            mcp = true;
        } else if (std.mem.eql(u8, a, "--mcp-window") and script == null) {
            mcp = true;
            mcp_window = true;
        } else if (std.mem.eql(u8, a, "--observe") or std.mem.startsWith(u8, a, "--observe=")) {
            if (comptime !ztk.observe.supported) fail(err, "ztk: --observe is not in this build\n", .{});
            observe_flag = a["--observe".len..];
            if (observe_flag.?.len > 0) observe_flag = observe_flag.?[1..];
        } else if (std.mem.eql(u8, a, "--ios")) {
            ios_sim = true;
        } else if (std.mem.eql(u8, a, "--yes") and (ios_sim or android)) {
            // A missing runtime of --ios or --android downloads with no
            // question (`bundle/runtimes.zig`).
            run_yes = true;
        } else if (std.mem.eql(u8, a, "--cpu")) {
            force_cpu = true;
        } else if (std.mem.eql(u8, a, "--net")) {
            if (i + 1 >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            i += 1;
            net_text = args[i];
            _ = (try ztcl.sock.parsePolicy(arena, args[i])) orelse fail(err, "ztk: bad network policy \"{s}\": use loopback, any, or allow=LIST\n", .{args[i]});
        } else if (std.mem.eql(u8, a, "--allow") or std.mem.eql(u8, a, "--root")) {
            if (i + 1 >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            i += 1;
            grant_given = true;
            if (a[2] == 'a') allow_text = args[i];
            if (a[2] == 'r') {
                root_dir = args[i];
            } else {
                // `hotkey`, `webview`, and `chromium` are grants of ztk. The other names are capabilities of ztcl.
                var names = std.mem.tokenizeScalar(u8, args[i], ',');
                while (names.next()) |n| {
                    if (std.mem.eql(u8, n, "hotkey")) {
                        hotkeys = true;
                        continue;
                    }
                    if (std.mem.eql(u8, n, "webview")) {
                        webview = true;
                        continue;
                    }
                    // The Chromium engine of ztk::webview (ztk#1871).
                    if (std.mem.eql(u8, n, "chromium")) {
                        webview = true;
                        chromium = true;
                        continue;
                    }
                    allow_bits |= ztcl.interp.Capability.parse(n) orelse fail(err, "ztk: unknown capability in \"{s}\"\n", .{args[i]});
                }
            }
        } else if (ztcl.limitflags.isFlag(a)) {
            // The limits of threads: the parser and the ranges of ztcl (#791).
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            ztcl.limitflags.parse(&thread_limits, a, args[i]) catch fail(err, "ztk: {s} needs a number: \"{s}\"\n", .{ a, args[i] });
        } else if (std.mem.eql(u8, a, "--dark")) {
            dark = true;
        } else if (std.mem.eql(u8, a, "--test-commands")) {
            // The test commands of the Tk test binary, for the test files
            // of Tk only. A bundled app reads no flag, so it never has them.
            ztk.testcmds.on = true;
        } else if (script == null and (std.mem.eql(u8, a, "-name") or std.mem.eql(u8, a, "-geometry"))) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            if (a[1] == 'n') tk_name = args[i] else tk_geometry = args[i];
        } else if (std.mem.eql(u8, a, "--theme")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            const v: []const u8 = args[i];
            if (!themes.valid(v)) fail(err, "ztk: bad theme \"{s}\": must be {s}\n", .{ v, themes.choices });
            theme = v;
        } else if (std.mem.eql(u8, a, "--windowingsystem")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            const v: []const u8 = args[i];
            if (!std.mem.eql(u8, v, "x11") and !std.mem.eql(u8, v, "win32") and !std.mem.eql(u8, v, "aqua") and !std.mem.eql(u8, v, "ztk"))
                fail(err, "ztk: bad windowing system \"{s}\": must be x11, win32, aqua, or ztk\n", .{v});
            windowing = v;
        } else if (std.mem.eql(u8, a, "--direct")) {
            direct_on = true;
        } else if (std.mem.eql(u8, a, "--direct-unsafe-test-device")) {
            direct_opts.unsafe_test_device = true;
        } else if (std.mem.eql(u8, a, "--tcl")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            tcl_release = ztcl.interp.TclVersion.parse(args[i]) orelse fail(err, "ztk: --tcl needs 8.6, 9.0, or 9.1\n", .{});
            tcl_text = args[i];
        } else if (std.mem.eql(u8, a, "--gpu-info")) {
            const ok = try ztk.vulkan.deviceInfo(gpa, out);
            try out.flush();
            if (!ok) std.process.exit(1);
            return;
        } else if (std.mem.eql(u8, a, "--version") or (std.mem.eql(u8, a, "version") and script == null and args.len == 2)) {
            try printVersion(out);
            return;
        } else if (std.mem.eql(u8, a, "--help") or std.mem.eql(u8, a, "-h")) {
            try out.writeAll(usage);
            return;
        } else if (std.mem.eql(u8, a, "--fb") or std.mem.eql(u8, a, "--rotate") or std.mem.eql(u8, a, "--touch-debounce") or std.mem.eql(u8, a, "--output") or std.mem.eql(u8, a, "--renderer") or std.mem.eql(u8, a, "--tty") or std.mem.eql(u8, a, "--connector") or std.mem.eql(u8, a, "--frame-clock") or std.mem.eql(u8, a, "--splash") or std.mem.eql(u8, a, "--input") or std.mem.eql(u8, a, "--touch-rotate")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            const v: []const u8 = args[i];
            if (std.mem.eql(u8, a, "--fb")) {
                direct_opts.fb_device = v;
            } else if (std.mem.eql(u8, a, "--input")) {
                if (direct_input_n == direct_inputs.len) fail(err, "ztk: at most {d} --input devices\n", .{direct_inputs.len});
                direct_inputs[direct_input_n] = v;
                direct_input_n += 1;
                direct_opts.input = direct_inputs[0..direct_input_n];
            } else if (std.mem.eql(u8, a, "--tty")) {
                direct_opts.tty = v;
            } else if (std.mem.eql(u8, a, "--connector")) {
                direct_opts.connector = v;
            } else if (std.mem.eql(u8, a, "--frame-clock")) {
                direct_opts.frame_clock = std.meta.stringToEnum(ztk.direct.FrameClock, v) orelse fail(err, "ztk: the frame clock is vblank or timer\n", .{});
            } else if (std.mem.eql(u8, a, "--rotate") or std.mem.eql(u8, a, "--touch-rotate")) {
                const deg = std.fmt.parseInt(u16, v, 10) catch fail(err, "ztk: bad rotation \"{s}\"\n", .{v});
                const rot: ztk.direct.Rotation = switch (deg) {
                    0 => .r0,
                    90 => .r90,
                    180 => .r180,
                    270 => .r270,
                    else => fail(err, "ztk: the rotation is 0, 90, 180, or 270\n", .{}),
                };
                if (std.mem.eql(u8, a, "--rotate")) direct_opts.rotation = rot else direct_opts.touch_rotation = rot;
            } else if (std.mem.eql(u8, a, "--splash")) {
                splash_art = ztk.splash.Art.parse(v);
            } else if (std.mem.eql(u8, a, "--touch-debounce")) {
                direct_opts.touch_debounce_ms = std.fmt.parseInt(u32, v, 10) catch fail(err, "ztk: bad debounce time \"{s}\"\n", .{v});
            } else if (std.mem.eql(u8, a, "--renderer")) {
                direct_opts.renderer = std.meta.stringToEnum(ztk.direct.Renderer, v) orelse fail(err, "ztk: the renderer is auto, cpu, or vulkan\n", .{});
            } else {
                direct_opts.output = std.meta.stringToEnum(ztk.direct.Output, v) orelse fail(err, "ztk: the output is auto, vulkan, kms, or framebuffer\n", .{});
            }
        } else if (std.mem.eql(u8, a, "--clock")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            if (std.mem.eql(u8, args[i], "real")) {
                real_clock = true;
            } else if (std.mem.eql(u8, args[i], "virtual")) {
                real_clock = false;
            } else fail(err, "ztk: bad clock \"{s}\": must be virtual or real\n", .{args[i]});
        } else if (std.mem.eql(u8, a, "--touch")) {
            touch = true;
        } else if (std.mem.eql(u8, a, "--fake-native")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            const v: []const u8 = args[i];
            if (!std.mem.eql(u8, v, "ios") and !std.mem.eql(u8, v, "android")) fail(err, "ztk: bad fake native \"{s}\": must be ios or android\n", .{v});
            fake_native = v;
        } else if (std.mem.eql(u8, a, "--look")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            const v: []const u8 = args[i];
            if (std.mem.eql(u8, v, "linux")) {
                look = null;
            } else if (std.mem.eql(u8, v, "windows") or std.mem.eql(u8, v, "macos")) {
                look = v;
            } else fail(err, "ztk: bad look \"{s}\": must be linux, windows, or macos\n", .{v});
        } else if (std.mem.eql(u8, a, "--size")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            screen_size = parseSize(args[i]) orelse fail(err, "ztk: bad size \"{s}\": the size is WIDTHxHEIGHT, each from 1 to 16384\n", .{args[i]});
        } else if (std.mem.eql(u8, a, "--time")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            time_ms = std.fmt.parseInt(i64, args[i], 10) catch fail(err, "ztk: bad time \"{s}\"\n", .{args[i]});
            if (time_ms.? < 0) fail(err, "ztk: the time is 0 or more\n", .{});
        } else if (std.mem.eql(u8, a, "--exit-after-frames") or std.mem.eql(u8, a, "--screenshot") or std.mem.eql(u8, a, "--scale")) {
            i += 1;
            if (i >= args.len) fail(err, "ztk: {s} needs a value\n", .{a});
            const v: []const u8 = args[i];
            if (std.mem.eql(u8, a, "--screenshot")) {
                screenshot = v;
            } else if (std.mem.eql(u8, a, "--scale")) {
                scale = std.fmt.parseFloat(f32, v) catch fail(err, "ztk: bad scale \"{s}\"\n", .{v});
                scale_set = true;
                if (!(scale >= 0.25 and scale <= 16)) fail(err, "ztk: the scale is from 0.25 to 16\n", .{});
            } else {
                max_frames = std.fmt.parseInt(u64, v, 10) catch fail(err, "ztk: bad frame count \"{s}\"\n", .{v});
            }
        } else if (std.mem.eql(u8, a, "code") and script == null) {
            // `ztk code claude ...`: the words after the word go to
            // `ztcl::code::claude::start`.
            if (i + 1 >= args.len or !std.mem.eql(u8, args[i + 1], "claude")) fail(err, "ztk: usage: ztk [flags] code claude [options] [-- claude-arg ...]\n", .{});
            harness = true;
            for (claude_caps) |n| allow_bits |= ztcl.interp.Capability.parse(n).?;
            script = "code_claude.tcl";
            rest = args[i + 2 ..];
            break;
        } else if (std.mem.eql(u8, a, "top") and script == null) {
            // `ztk top PID|ADDRESS`: the observe panel (library/top/).
            top_mode = true;
            script = "ztk-top.tcl";
            rest = args[i + 1 ..];
            break;
        } else if (std.mem.eql(u8, a, "--") and script == null and run_payload != null) {
            // After `run`, a -- ends the flags of ztk and is not a word of
            // the script, as in tclsh and wish (ztk#2352).
            rest = args[i + 1 ..];
            break;
        } else if (a.len > 1 and a[0] == '-' and script == null and run_payload != null) {
            // After `run`, a flag that ztk does not know is the first word
            // of the script, such as -demo.
            rest = args[i..];
            break;
        } else if (script == null and std.mem.eql(u8, a, "-encoding") and i + 2 < args.len and !std.mem.startsWith(u8, args[i + 2], "-")) {
            // `-encoding NAME FILE`, as in Tk_MainEx: the script is read
            // in the encoding NAME.
            source_encoding = args[i + 1];
            script = args[i + 2];
            rest = args[i + 3 ..];
            break;
        } else if (script == null and ztk.tkload.isHelp(a)) {
            // `-help`, as in wish: the options of Tk, then the end.
            err.print("application-specific initialization failed: {s}\n", .{ztk.tkload.options_help}) catch {};
            err.flush() catch {};
            std.process.exit(1);
        } else if (a.len > 1 and a[0] == '-' and a[1] != '-' and script == null and !std.mem.eql(u8, a, "-h")) {
            // A word with one dash that ztk and Tk do not know, as in
            // wish: there is no script, and the word and the words after
            // it are the arguments, in $argv.
            rest = args[i..];
            break;
        } else if (a.len > 1 and a[0] == '-' and script == null) {
            // A usage error has the exit code 2.
            err.print("ztk: unknown flag {s}\n{s}", .{ a, usage }) catch {};
            err.flush() catch {};
            std.process.exit(2);
        } else {
            script = a;
            rest = args[i + 1 ..];
            break;
        }
    }
    if (ios_sim) {
        // `ztk --ios`, `ztk --ios run [ARG ...]`, and `ztk run --ios [ARG
        // ...]` run the project of this folder (ztk#1921). A file named
        // run in the folder is the script, as before.
        const project = run_payload != null or script == null or
            (std.mem.eql(u8, script.?, "run") and if (Io.Dir.cwd().access(io, "run", .{})) |_| false else |_| true);
        const opts: ztk.iosrun.Options = if (project)
            .{ .script = null, .args = rest, .device = device, .allow = allow_text, .tcl = tcl_text, .yes = run_yes }
        else
            .{ .script = script.?, .files = rest, .device = device, .allow = allow_text, .tcl = tcl_text, .yes = run_yes };
        const code = ztk.iosrun.run(io, arena, init.environ_map, opts, err) catch |e| fail(err, "ztk --ios: {s}\n", .{@errorName(e)});
        err.flush() catch {};
        std.process.exit(code);
    }
    if (android) {
        const main_script = script orelse fail(err, "ztk: --android needs a script\n", .{});
        const code = ztk.android_run.run(io, arena, init.environ_map, .{ .script = main_script, .files = rest, .device = device, .allow = allow_text, .tcl = tcl_text, .yes = run_yes }, err) catch |e| fail(err, "ztk --android: {s}\n", .{@errorName(e)});
        err.flush() catch {};
        std.process.exit(code);
    }
    var it: ztcl.Interp = undefined;
    try it.init(gpa);
    defer it.deinit();
    // The program itself starts the child processes of isolated threads.
    if (comptime ztcl.isothread.supported) it.iso_runner = std.process.executablePathAlloc(io, arena) catch null;
    const env_release = if (init.environ_map.get("ZTCL_TCL")) |v|
        ztcl.interp.TclVersion.parse(v) orelse fail(err, "ztk: ZTCL_TCL needs 8.6, 9.0, or 9.1\n", .{})
    else
        null;
    const bundle_release: ?ztcl.interp.TclVersion = if (in_bundle) |b| b.tcl else null;
    try it.setTclVersion(bundle_release orelse tcl_release orelse env_release orelse ztcl.interp.TclVersion.host_default);
    if (own_app) |bytes| {
        const app = ztk.appbin.mount(&it, arena, bytes) catch |e| fail(err, "ztk: the app in this program: {s}\n", .{@errorName(e)});
        ztcl.limitflags.parseText(&thread_limits, app.limits) catch fail(err, "ztk: the app in this program: a bad limits line \"{s}\"\n", .{app.limits});
        script = app.main;
        app_before = app.before;
        allow_bits = app.allow;
        root_dir = app.root;
    }
    // The extensions of an app folder: its zip, mounted read only as the
    // payload of a program file, and the loader before the main script,
    // on its first line so that the lines of the script keep their
    // numbers. The main script stays on disk.
    var bundle_ext = false;
    if (in_bundle) |b| if (b.ext) |zip_path| {
        const bytes = Io.Dir.cwd().readFileAlloc(io, zip_path, arena, .limited(1 << 30)) catch |e| fail(err, "ztk: {s}: {s}\n", .{ zip_path, @errorName(e) });
        ztcl.vfs.mountBytes(&it, "app", "", bytes) catch |e| fail(err, "ztk: {s}: {s}\n", .{ zip_path, @errorName(e) });
        bundle_ext = true;
        // As in a program file: `source` and the file commands for the
        // mount, and a path outside it still needs file or channels.
        allow_bits |= @backingInt(ztcl.interp.Capability.embedded);
    };
    if (run_payload != null and net_text != null and !std.mem.eql(u8, net_text.?, run_net orelse "loopback")) {
        fail(err, "ztk run: the network policy comes from net of ztcl.project: --net must give the same policy\n", .{});
    }
    // The policy of --net is the answer in advance of the question.
    const cli_net = net_text;
    if (run_net) |n| net_text = n;
    // `--allow` of `ztk run` answers the question of the capabilities in
    // advance, as in `ztcl run`. The run still gets only the `allow` of
    // the project file.
    var run_given_allow: u64 = 0;
    if (run_payload) |bytes| {
        // The capabilities are the `allow` of the project file, and no other.
        if (allow_text) |t| {
            var names = std.mem.tokenizeScalar(u8, t, ',');
            while (names.next()) |n| run_given_allow |= ztcl.interp.Capability.parse(n) orelse 0;
        }
        const app = ztk.appbin.mount(&it, arena, bytes) catch |e| fail(err, "ztk run: {s}\n", .{@errorName(e)});
        script = app.main;
        app_before = app.before;
        allow_bits = app.allow;
        if (app.root) |r| root_dir = r;
    }
    if (mcp and !mcp_window) headless = true;
    // ZTK_HEADLESS=1 is the headless switch of a bundled app, which reads
    // no flag. It works for each run of ztk.
    if (init.environ_map.get("ZTK_HEADLESS")) |v| {
        if (std.mem.eql(u8, v, "1")) headless = true;
    }
    // No script on a terminal: an empty window and the shell.
    if (script == null and !mcp and !harness and own_app == null and in_bundle == null and
        ztcl.shell_term.interactive(io, init.environ_map.get("TERM"))) shell_mode = true;
    // No script and no terminal: the commands come on stdin, as in wish.
    if (script == null and !shell_mode and !mcp and !mcp_window and !harness and !top_mode and own_app == null and in_bundle == null and
        run_payload == null and !(Io.File.stdin().isTty(io) catch false)) stdin_mode = true;
    const path = script orelse if (shell_mode or mcp_window or stdin_mode) "" else {
        try err.writeAll(usage);
        err.flush() catch {};
        std.process.exit(2);
    };
    // An app from a URL is the code of a stranger. It gets no capability
    // and no folder, and the module runs in the sandbox of wasmapp.zig.
    const from_url = !shell_mode and !mcp_window and own_app == null and in_bundle == null and ztk.wasmapp.isUrl(path);
    if (from_url) {
        if (grant_given) fail(err, "ztk: an app from a URL runs with no capability: --allow and --root do not apply\n", .{});
        const url = try ztk.wasmapp.rawUrl(arena, path);
        ztk.wasmapp.remote = ztk.wasmapp.fetch(io, arena, url) catch |e| switch (e) {
            error.NotHttps => fail(err, "ztk: {s}: only an https URL can be an app\n", .{path}),
            error.Status => fail(err, "ztk: {s}: the server gave no file\n", .{url}),
            error.TooLarge => fail(err, "ztk: {s}: the file has more than {d} MB\n", .{ url, ztk.wasmapp.max_remote >> 20 }),
            error.NotWasm => fail(err, "ztk: {s}: the file is no WebAssembly module\n", .{url}),
            error.Network => fail(err, "ztk: {s}: the download failed\n", .{url}),
            error.OutOfMemory => return error.OutOfMemory,
        };
        allow_bits = 0;
        root_dir = null;
        try err.print("ztk: {s} runs in a sandbox: no files, no network, no processes, and its own clipboard\n", .{url});
        err.flush() catch {};
    }
    // A fatal signal from here on is an error in ztk or ztcl: the
    // handler tells the user so before the program ends.
    // A Debug build keeps the handler of Zig, which prints the source
    // lines of the stack.
    if (@import("builtin").mode != .debug) ztk.crash.install(ztk.version, path);
    // The script of an app comes from its mount through `source`.
    const text = if (shell_mode or stdin_mode or (mcp_window and script == null))
        ""
    else if (harness)
        claude_script
    else if (top_mode)
        top_script
    else if (web_check_ms) |ms|
        try webCheckDriver(arena, try sourceAll(&it, arena, app_before, path), ms)
    else if (own_app != null or run_payload != null)
        try sourceAll(&it, arena, app_before, path)
    else if (source_encoding) |e|
        // A copy: the string of the interp goes away when --allow sets
        // the capabilities of the interp (#2420).
        try arena.dupe(u8, try it.str(try ztcl.value.newList(arena, &.{ .{ .str = "source" }, .{ .str = "-encoding" }, .{ .str = e }, .{ .str = path } })))
    else if (from_url)
        ztk.wasmapp.launch_remote
    else if (!shell_mode and path.len > 0 and ztk.wasmapp.isModule(path))
        // A WebAssembly app: the module is the app, with the interface tk.
        ztk.wasmapp.launch_script
    else blk: {
        const body = Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(64 << 20)) catch |e| {
            fail(err, "ztk: {s}: {s}\n", .{ path, @errorName(e) });
        };
        break :blk if (bundle_ext) try std.mem.concat(arena, u8, &.{ "source //zipfs:/app/" ++ ztcl.extensions.loader_name ++ "; ", body }) else body;
    };
    // `info script` gives the file, as in wish. The app of a macOS app
    // folder has that folder as its root, so its script has the path
    // inside the root: a file next to the script is at
    // `[file dirname [info script]]`, as with each other way to run.
    const script_name = if (in_bundle) |b| path[b.root.len..] else path;
    if (own_app == null and !harness) it.script_name = script_name;
    // With --mcp, stdout has only the answers, so the output of the script goes to stderr.
    // `puts stderr` goes to stderr in each mode.
    out_for_err = if (mcp) null else out;
    it.output = .{ .ctx = if (mcp) err else out, .write = write, .err = writeErr, .err_ctx = err };
    // The capabilities of the program: the file commands by default, as a
    // desktop program needs them, and more from --allow.
    it.hosts.clock = .{ .now = hostNow, .zone = hostZone, .local = hostLocal };
    // iOS has no program that opens a URL: UIKit opens it for ztcl::open.
    if (comptime ztk.uikit_enabled) it.hosts.launch = .{ .open = ztk.ios_open.open };
    // The battery, the network state, and haptics for ztcl::device.
    if (comptime ztk.uikit_enabled or ztk.appkit_enabled) {
        var table = ztk.apple_device.host();
        appleSound(&table, gpa);
        // DNS-SD of ztcl::device services, with the dns_sd of the system
        // (ztcl#2183).
        if (comptime @hasDecl(ztcl, "dnssd_darwin")) ztcl.dnssd_darwin.fill(&table);
        // ztcl::screen capture -command: the screen of the app (ztcl#2378).
        // macOS takes its pictures in ztcl.
        if (comptime ztk.uikit_enabled) {
            ztk.snapshot.host_interp = &it;
            table.screenshot = ztk.snapshot.screenshot;
        }
        it.hosts.device = table;
    }
    // The sound output of Linux for `ztcl::audio` (ALSA through dlopen,
    // ztcl#1612), with a ztcl that has it.
    linuxSound(&it, gpa);
    // The sound output and input of Windows (WASAPI).
    windowsSound(&it, gpa);
    it.hosts.event = .{ .now = hostTicks, .sleep = hostSleep };
    // ztcl has no file layer for iOS yet (ztcl#541), so there the
    // default grant has no files and no file channels.
    if (comptime !ztcl.fsroot.supported) {
        if (!grant_given) allow_bits &= ~(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    }
    ztcl.thread.setLimits(&it, thread_limits);
    // The page gives the web build a clock (ztk#1057), so the check has one.
    if (web_check_ms != null) allow_bits |= @backingInt(ztcl.interp.Capability.clock);
    // The environment of the process, as in the ztcl program: the array
    // env, and the environment and the PATH of each program of exec.
    // The capability exec includes env (ztcl#1179).
    it.hosts.env = try envPairs(arena, init.environ_map);
    // `ztk run`: the capabilities of the project turn on after the
    // consent below; before it, only those of --allow.
    const granted = if (run_payload != null) allow_bits & run_given_allow else allow_bits;
    try it.allow(granted);
    // ztcl turns `clock` on in each new interpreter (ztcl#2556). A grant
    // with no clock, such as the empty grant of an app from a URL, turns
    // it off: only a flag of this program gives a capability.
    const clock_bit = @backingInt(ztcl.interp.Capability.clock);
    if (granted & clock_bit == 0 and it.capabilities & clock_bit != 0) {
        try it.deny(clock_bit);
        // The script of ztcl that removes `clock` runs at the global level
        // and leaves its loop variables `c` and `n` there. The script of
        // the app starts with no global of its own.
        _ = it.eval("unset -nocomplain ::c ::n") catch {};
    }
    if (net_text) |n| it.hosts.net = (try ztcl.sock.parsePolicy(arena, n)).?;
    if (web_check_ms != null) {
        // The commands of the files are the ones of the web build.
        try ztk.webapp.register(&it, path, .replace);
    }
    // msgcat starts in the locale of the environment, else of the settings of
    // the user, as in wish, also with no array env (ztk#1068).
    var locale_buf: [96]u8 = undefined;
    if (ztk.locale.ofSystem(&locale_buf, init.environ_map)) |l| ztk.locale.apply(&it, l);
    // `info nameofexecutable` gives the path of this program, as in wish;
    // `ztk code claude` starts its window with it.
    it.exe_name = std.process.executablePathAlloc(io, arena) catch "";
    if (harness) try setupClaude(&it, arena, init.environ_map);
    // With `thread`, `thread::create -isolation process` starts this
    // program as the child (`--iso-fd`).
    const thread_on = allow_bits & @backingInt(ztcl.interp.Capability.thread) != 0;
    if (comptime ztcl.isothread.supported) {
        if (thread_on) it.iso_runner = std.process.executablePathAlloc(io, arena) catch null;
    }
    if (comptime @hasField(@FieldType(ztcl.Interp, "hosts"), "services_allow")) it.hosts.services_allow = services_allow;
    const fs_bits = @backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels);
    // The file commands use the real paths of the host, as in wish, and
    // --root keeps them in one folder.
    if (allow_bits & fs_bits != 0) {
        if (root_dir) |dir| {
            ztcl.fsroot.setRoot(&it, dir) catch fail(err, "ztk: cannot open the root folder \"{s}\"\n", .{dir});
            // An iOS app with --documents: the root is the container, and
            // the current folder is the folder of the app (ztk#2149).
            if (in_bundle) |b| if (b.cwd.len > 0) {
                it.fs.cwd = try it.alloc().dupe(u8, b.cwd);
            };
        } else {
            ztcl.fsroot.setHost(&it) catch fail(err, "ztk: this system has no host mode for the file commands\n", .{});
            // Host mode gives the real values of `tcl_platform`, as wish
            // does and as the `ztcl` program does in host mode (ztcl#1692),
            // so `platform::identify` names the host. --root and the
            // sandbox keep the fixed values `ztcl` and `generic`.
            const user = init.environ_map.get("USER") orelse init.environ_map.get("USERNAME") orelse "";
            ztcl.hostplatform.set(&it, user) catch {};
        }
    }

    if (fake_native != null and !headless) fail(err, "ztk: --fake-native needs --headless\n", .{});
    if (look != null and !headless) fail(err, "ztk: --look needs --headless\n", .{});
    var head: ?*ztk.headless.Headless = null;
    var wl: if (ztk.wayland_enabled) ?*ztk.wayland.Wayland else void = if (ztk.wayland_enabled) null else {};
    var xc: if (ztk.wayland_enabled) ?*ztk.x11.X11 else void = if (ztk.wayland_enabled) null else {};
    var mac: if (ztk.appkit_enabled) ?*ztk.appkit.AppKit else void = if (ztk.appkit_enabled) null else {};
    var platform: ztk.platform.Platform = undefined;
    var direct_be: ?*ztk.direct.Direct = null;
    var win_be: if (ztk.windows_enabled) ?*ztk.windows.Win32 else void = if (ztk.windows_enabled) null else {};
    if (direct_on) {
        if (!direct_opts.unsafe_test_device) {
            fail(err, "ztk: --direct does not own the VT yet: no keyboard mode, no termios, and no VT switch. Add --direct-unsafe-test-device only on a device that is free to lose its console.\n", .{});
        }
        direct_opts.scale = scale;
        direct_opts.scale_auto = !scale_set;
        direct_opts.session = .{
            .wayland_display = init.environ_map.get("WAYLAND_DISPLAY"),
            .x_display = init.environ_map.get("DISPLAY"),
            .session_type = init.environ_map.get("XDG_SESSION_TYPE"),
        };
        direct_be = ztk.direct.Direct.init(gpa, direct_opts) catch |e| {
            fail(err, "ztk: cannot use the display or the input devices: {s}. Run on an active VT with no display server. The device files belong to a group such as video and input.\n", .{@errorName(e)});
        };
        if (direct_be.?.gpu_note.len > 0) err.print("ztk: --renderer vulkan: {s}; the CPU renderer draws\n", .{direct_be.?.gpu_note}) catch {};
        platform = direct_be.?.platform();
    } else if (headless) {
        head = try ztk.headless.Headless.init(gpa);
        // A headless app follows the real clock, so a timer that sets
        // itself again sleeps as in a window (ztk#2258). A capture
        // (--screenshot, --exit-after-frames, --time) and --mcp keep the
        // virtual clock, which moves to each timer at once. A thread works
        // in real time, as the program of the harness of `ztk code claude`
        // does. --clock gives the clock by name.
        const capture = screenshot != null or max_frames != null or time_ms != null or mcp;
        const real = real_clock orelse !capture;
        if (real or thread_on or shell_mode or stdin_mode or mcp_window) head.?.real_clock = true;
        head.?.touch_screen = touch;
        head.?.fake_native = fake_native;
        head.?.native_look = look;
        if (screen_size) |s| head.?.screen = .{ .w = s.w, .h = s.h };
        // ZTK_POPUPS=0 draws the menus and the lists in the window, as the
        // web build does, so `ztk::snapshot .` shows a posted menu.
        if (init.environ_map.get("ZTK_POPUPS")) |v| {
            if (std.mem.eql(u8, v, "0")) head.?.popups = false;
        }
        // ZTK_FILE_DIALOGS=0 drops the fake file dialog of the platform, so
        // the file dialogs are those that ztk draws, as Tk has them on X11.
        // tools/tksuite.tcl sets it for the tests of the file dialogs of Tk.
        if (init.environ_map.get("ZTK_FILE_DIALOGS")) |v| {
            if (std.mem.eql(u8, v, "0")) head.?.file_dialogs = false;
        }
        // ZTK_FRAME=1 has the core draw the frame of each window, title
        // bar and buttons, as on Wayland with no frame of the system, so a
        // picture of the docs shows the window in its frame of the theme.
        if (init.environ_map.get("ZTK_FRAME")) |v| {
            if (std.mem.eql(u8, v, "1")) head.?.decor.client = true;
        }
        platform = head.?.platform();
    } else if (ztk.uikit_enabled) {
        const ui = ztk.uikit.UIKit.init(gpa) catch |e| fail(err, "ztk: cannot use UIKit: {s}\n", .{@errorName(e)});
        platform = ui.platform();
    } else if (ztk.appkit_enabled) {
        if (run_prep) |p| ztk.appkit.app_title = p.name;
        mac = ztk.appkit.AppKit.init(gpa) catch |e| fail(err, "ztk: cannot use AppKit: {s}\n", .{@errorName(e)});
        // With a window, the crash message also shows as an alert.
        ztk.crash.dialog = true;
        platform = mac.?.platform();
    } else if (ztk.wayland_enabled and init.environ_map.get("WAYLAND_DISPLAY") == null and init.environ_map.get("DISPLAY") != null) {
        // No Wayland compositor: the X server of DISPLAY.
        var auth_buf: [4096]u8 = undefined;
        const authority = init.environ_map.get("XAUTHORITY") orelse if (init.environ_map.get("HOME")) |h| std.fmt.bufPrint(&auth_buf, "{s}/.Xauthority", .{h}) catch null else null;
        xc = ztk.x11.X11.init(gpa, .{
            .display = init.environ_map.get("DISPLAY").?,
            .authority = authority,
            .app_id = if (own_app != null) std.fs.path.basename(args[0]) else "ztk",
            .cursor_theme = init.environ_map.get("XCURSOR_THEME"),
            .cursor_size = if (init.environ_map.get("XCURSOR_SIZE")) |s| std.fmt.parseInt(u32, s, 10) catch null else null,
            .cursor_path = init.environ_map.get("XCURSOR_PATH"),
            .home = init.environ_map.get("HOME"),
        }) catch |e| fail(err, "ztk: cannot use the X display: {s}\n", .{@errorName(e)});
        platform = xc.?.platform();
    } else if (ztk.wayland_enabled) {
        if (init.environ_map.get("WAYLAND_DISPLAY") == null) {
            fail(err, "ztk: no Wayland or X display. Use --headless or ZTK_HEADLESS=1, or run in a desktop session.\n", .{});
        }
        wl = ztk.wayland.Wayland.init(gpa, .{
            .runtime_dir = init.environ_map.get("XDG_RUNTIME_DIR"),
            .display = init.environ_map.get("WAYLAND_DISPLAY"),
            .no_input_thread = if (init.environ_map.get("ZTK_NO_INPUT_THREAD")) |v| std.mem.eql(u8, v, "1") else false,
            .debug = if (init.environ_map.get("ZTK_WAYLAND_DEBUG")) |v| std.mem.eql(u8, v, "1") else false,
            .client_decorations = if (init.environ_map.get("ZTK_WAYLAND_CSD")) |v| std.mem.eql(u8, v, "1") else false,
            // ZTK_RENDERER=cpu, vulkan, or auto. The default is auto: Vulkan when the compositor accepts its dma-bufs.
            .bus_address = init.environ_map.get("DBUS_SESSION_BUS_ADDRESS"),
            .accessibility = if (init.environ_map.get("ZTK_ACCESSIBILITY")) |v| std.mem.eql(u8, v, "1") else false,
            // The .desktop file of `ztk bundle --desktop` has the name of the program file.
            .app_id = if (own_app != null) std.fs.path.basename(args[0]) else "ztk",
            .renderer = if (force_cpu) .cpu else if (init.environ_map.get("ZTK_RENDERER")) |v| std.meta.stringToEnum(ztk.wayland.Renderer, v) orelse fail(err, "ztk: ZTK_RENDERER is cpu, vulkan, or auto\n", .{}) else .auto,
        }) catch |e| fail(err, "ztk: cannot use the Wayland display: {s}\n", .{@errorName(e)});
        platform = wl.?.platform();
    } else if (ztk.windows_enabled) {
        // ZTK_RENDERER=cpu, d3d12, or warp picks the output. The default is Direct3D 12, and the CPU without a device.
        var wopts: ztk.windows.Options = .{};
        if (init.environ_map.get("ZTK_RENDERER")) |v| {
            if (std.mem.eql(u8, v, "warp")) {
                wopts.renderer = .d3d12;
                wopts.warp = true;
            } else wopts.renderer = std.meta.stringToEnum(ztk.windows.Renderer, v) orelse fail(err, "ztk: ZTK_RENDERER is cpu, d3d12, or warp\n", .{});
        }
        win_be = ztk.windows.Win32.init(gpa, wopts) catch |e| fail(err, "ztk: cannot use the Win32 backend: {s}\n", .{@errorName(e)});
        platform = win_be.?.platform();
    } else {
        fail(err, "{s}", .{ztk.noBackendText(@import("builtin").os.tag)});
    }
    defer if (head) |h| h.deinit();
    defer if (direct_be) |dbe| dbe.deinit();
    defer if (ztk.windows_enabled) {
        if (win_be) |b| b.deinit();
    };
    defer if (ztk.appkit_enabled) {
        if (mac) |m| m.deinit();
    };
    defer if (ztk.wayland_enabled) {
        if (wl) |w| w.deinit();
        if (xc) |x| x.deinit();
    };

    // The folder of the script is the root of `ztk::style load`.
    const style_root = if (web_check_ms != null) "//zipfs:/app" else if (path.len == 0) "." else std.fs.path.dirname(path) orelse ".";
    // The class of `.` is the name of the app with a capital first
    // letter, as in wish: `App.tcl` for a script `app.tcl` (#1109).
    const app_name = tk_name orelse if (run_prep) |p| p.name else ztk.app.nameOf(path);
    const app = try ztk.App.init(gpa, &it, .{ .platform = platform, .dark = dark, .style_root = style_root, .app_name = app_name, .root_class = try className(arena, app_name), .io = io, .on_exit = exitNow, .hotkeys = hotkeys, .webview = webview, .chromium = chromium, .render_mode = .threaded, .animations = init.environ_map.get("ZTK_NO_ANIMATION") == null, .record = recordMode(init.environ_map), .start_us = start_us });
    if (direct_on) app.splash_art = splash_art;
    // ZTK_HEADLESS_DISPLAY: a folder that headless apps share as one
    // display, for the selections, `send`, and `winfo interps`.
    var shared: ?*ztk.hdisplay.Display = null;
    if (headless and ztk.hdisplay.supported) if (init.environ_map.get("ZTK_HEADLESS_DISPLAY")) |dir| {
        shared = ztk.hdisplay.Display.open(gpa, dir, app.sharedHost()) catch |e|
            fail(err, "ztk: ZTK_HEADLESS_DISPLAY {s}: {s}\n", .{ dir, @errorName(e) });
        app.shared_display = shared.?.shared();
        exit_display = shared;
        _ = it.eval("tk appname [tk appname]") catch {};
    };
    // This runs after `app.deinit` (a defer below), so it does not touch
    // the app.
    defer if (shared) |d| {
        exit_display = null;
        d.close();
    };
    if (tk_geometry) |g| {
        const cmd = try ztcl.value.newList(arena, &.{ .{ .str = "wm" }, .{ .str = "geometry" }, .{ .str = "." }, .{ .str = g } });
        _ = it.eval(try it.str(cmd)) catch fail(err, "ztk: bad -geometry \"{s}\"\n", .{g});
    }
    if (theme) |name| {
        var tbuf: [32]u8 = undefined;
        _ = it.eval(try std.fmt.bufPrint(&tbuf, "ztk::style theme {s}", .{name})) catch {};
    }
    if (screenshot) |file| {
        shot_file = file;
        shot_app = app;
        shot_head = head;
        shot_gpa = gpa;
        shot_io = io;
        shot_frames = own_app == null and !shell_mode and !mcp_window;
        app.before_exit = finishShot;
    }
    loadEmojiFont(io, app, init.environ_map.get("ZTK_EMOJI_FONT"));
    // On Linux with a window, a family name of a script selects an
    // installed font. The headless backend keeps the built-in faces, so
    // its output is the same on each machine.
    const linux = @import("builtin").os.tag == .linux;
    var sys_fonts: ?*ztk.linux_fonts.SystemFonts = null;
    if (linux and head == null and app.fonts.system == null) {
        sys_fonts = ztk.linux_fonts.SystemFonts.init(gpa, io, init.environ_map.get("HOME"), init.environ_map.get("XDG_DATA_HOME")) catch null;
        if (sys_fonts) |s| app.fonts.finder = s.finder();
    }
    defer if (linux) {
        if (sys_fonts) |s| s.deinit();
    };
    const want_stats = init.environ_map.get("ZTK_FRAME_STATS") != null;
    // ZTK_SLOW_FRAME=0 keeps the line of a slow frame off stderr, for a
    // test that fails on any line there (ztk#1537).
    const slow_off = if (init.environ_map.get("ZTK_SLOW_FRAME")) |v| std.mem.eql(u8, v, "0") else false;
    app.stats.slow_out = if (slow_off) null else err;
    defer app.deinit();
    app.max_frames = max_frames;
    if (max_frames != null or screenshot != null) app.startCapture();
    if (want_stats) stopOnSignal(app, io);
    // Before `app.deinit`: the watcher thread leaves a freed app alone.
    defer stop_app.store(null, .release);
    // `tk appdata` and the folder of `game save` on a desktop: the data
    // folders of the user, with the name of the app. A phone backend
    // gives its own folder. An app from a URL gets no folder of the host,
    // and in the jail of --root the data folder is the root, "/" to the
    // script, and the saves of a game go to the root or to memory. The
    // name of the app picks no folder of the host there.
    if (platform.app_data.len == 0 and from_url) {
        // None: `tk appdata` is empty, and the saves stay in memory.
    } else if (platform.app_data.len == 0 and root_dir != null) {
        app.desktop_data = Io.Dir.cwd().realPathFileAlloc(io, root_dir.?, arena) catch "";
    } else if (platform.app_data.len == 0) {
        const env = init.environ_map;
        const os = @import("builtin").os.tag;
        const saved_games: ?[]const u8 = if (comptime ztk.windows_enabled) ztk.windows.savedGamesDir(arena) else null;
        const documents: ?[]const u8 = if (comptime ztk.windows_enabled) ztk.windows.documentsDir(arena) else null;
        const denv: DataEnv = .{ .home = env.get("HOME"), .xdg_data_home = env.get("XDG_DATA_HOME"), .appdata = env.get("APPDATA"), .saved_games = saved_games, .xdg_documents_dir = env.get("XDG_DOCUMENTS_DIR"), .documents = documents };
        app.desktop_data = try appDataDir(arena, os, denv, ztk.app.nameOf(path)) orelse "";
        if (platform.documents.len == 0) app.desktop_documents = try documentsDir(arena, os, denv) orelse "";
        switch (try gameDataDir(arena, os, denv, ztk.app.nameOf(path))) {
            .dir => |d| app.game_data = d,
            .missing => |m| app.game_data_missing = m,
        }
    }
    app.flush_output = flushOutput;
    if (head) |h| {
        if (app.window) |win| {
            win.scale = scale;
            _ = h;
        }
        // A phone: the screen and the window of "." have the size of
        // --size. A script can still change the window.
        if (screen_size) |s| {
            app.screen_size = s;
            var buf: [64]u8 = undefined;
            _ = it.eval(try std.fmt.bufPrint(&buf, "wm geometry . {d}x{d}", .{ s.w, s.h })) catch {};
        }
    }

    // --direct: the screen is the display, unless --size gives one.
    if (direct_be) |d| {
        if (app.screen_size == null) app.screen_size = d.logical;
    }

    // The arguments of the script.
    const list = try arena.alloc(ztcl.Value, rest.len);
    for (rest, list) |a, *slot| slot.* = .{ .str = a };
    const argv_value = try ztcl.value.wrapList(arena, list);
    try it.setVar("argv", argv_value);
    try it.setVar("argc", .{ .int = @intCast(rest.len) });
    try it.setVar("argv0", .{ .str = if (own_app != null) args[0] else if (harness) "ztk code claude" else path });
    // `info script` gives the path of the main script, as in wish.
    if (own_app == null and !harness) it.script_name = script_name;

    // `tk windowingsystem` gives the name of --windowingsystem, for a Tk
    // app that tests for x11, win32, or aqua.
    if (windowing) |v| try it.setVar("::ztk::priv::windowingsystem", .{ .str = v });

    if (top_mode) {
        try it.setVar("::ztk::priv::top_css", .{ .str = top_css });
        try it.register("ztk::priv::observe::parse", ztk.observedata.cmdParse);
        try it.register("ztk::priv::observe::snapshot", ztk.topclient.cmdSnapshot);
        env_map = init.environ_map;
        ztk.topclient.env = envGet;
    }
    // The observe service starts before the script, so the panel sees
    // the interpreters that the script makes.
    if (observe_flag) |flag| {
        env_map = init.environ_map;
        const at = ztk.observe.start(&it, app, flag, std.fs.path.basename(if (path.len == 0) "ztk" else path), envGet, arena) catch |e|
            fail(err, "ztk: --observe: no service: {s}\n", .{@errorName(e)});
        // At once, so a person or a tool can open the panel now.
        err.print("ztk: observe at {s}\n", .{at}) catch {};
        err.flush() catch {};
    }
    defer ztk.observe.stop();

    // The Io of iOS (ztcl procio.libc_io) has no isTty: the std default
    // is unreachable, and an app has no terminal.
    const color_err = builtin.os.tag != .ios and init.environ_map.get("NO_COLOR") == null and (Io.File.stderr().isTty(io) catch false);
    // `ztk run`: the capabilities and the network policy of the project
    // need the consent of the user (runperm.zig). A window asks in a
    // dialog; a run with no window asks on the terminal.
    if (run_prep) |prep| {
        const home = init.environ_map.get(if (builtin.os.tag == .windows) "USERPROFILE" else "HOME");
        const given_net = cli_net;
        if (!headless and !mcp) {
            if (try ztk.runperm.pending(io, arena, home, .{ .folder = prep.folder, .confine = ztcl.scriptallow.confinement(root_dir) }, prep.allow & ~run_given_allow, prep.grants & ~givenGrants(app), prep.net, given_net, prep.code)) |p| {
                _ = try it.eval(ztk.runperm.dialog_script);
                _ = try it.eval(try ztk.runperm.showCommand(arena, prep.name, p));
                app.runScript("tkwait variable ::ztk::priv::perm::answer\n::ztk::priv::perm::done") catch {};
                const answer = it.str(it.getVarPlain("::ztk::priv::perm::answer") catch .{ .str = "no" }) catch "no";
                if (std.mem.eql(u8, answer, "always")) {
                    if (!(ztk.runperm.save(io, arena, home, p) catch false))
                        err.writeAll("the answer is not stored: the file of the answers cannot be written\n") catch {};
                } else if (!std.mem.eql(u8, answer, "once")) {
                    err.writeAll("not run: the permissions were not given\n") catch {};
                    err.flush() catch {};
                    std.process.exit(1);
                }
            }
            // A grant of the key `allow` with the answer, or with a
            // stored answer (ztk#2386).
            setGrants(app, prep.grants);
        } else {
            var in_buf: [256]u8 = undefined;
            var in = Io.File.stdin().reader(io, &in_buf);
            var names: std.ArrayList(u8) = .empty;
            inline for (@typeInfo(ztcl.interp.Capability).@"enum".field_names, @typeInfo(ztcl.interp.Capability).@"enum".field_values) |f_name, f_value| {
                if (prep.allow & f_value != 0) {
                    if (names.items.len > 0) try names.append(arena, ',');
                    try names.appendSlice(arena, f_name);
                }
            }
            const outcome = try ztcl.consent.askProject(
                .{ .io = io, .a = arena, .in = &in.interface, .out = err, .home = home, .cmd = "ztk run" },
                .{ .allow = names.items, .net = prep.net, .code = prep.code },
                .{ .allow = run_given_allow, .net = given_net },
            );
            if (outcome != .run) {
                err.flush() catch {};
                std.process.exit(outcome.status());
            }
            const left = prep.grants & ~givenGrants(app);
            if (left != 0) {
                if (!try askGrants(io, arena, home, &in.interface, err, left, prep.code)) {
                    err.flush() catch {};
                    std.process.exit(1);
                }
                setGrants(app, left);
            }
        }
        try it.allow(allow_bits);
    }
    // A run with a window asks for a capability at its first use
    // (capask.zig). A script gets the capabilities of its lines in the
    // store of "Always allow" at the start.
    if (!headless and !shell_mode and !mcp and !mcp_window and own_app == null and in_bundle == null and !harness and !top_mode and web_check_ms == null and !from_url) {
        const home = init.environ_map.get(if (builtin.os.tag == .windows) "USERPROFILE" else "HOME");
        var store: ztk.capask.Store = .none;
        if (run_prep) |p| {
            store = .{ .project = p.code };
        } else if (run_payload == null and path.len > 0 and !ztk.wasmapp.isModule(path)) {
            if (Io.Dir.cwd().realPathFileAlloc(io, path, arena)) |real| {
                const key = ztcl.scriptallow.hash(real, text);
                store = .{ .script = key };
                const bits = ztk.capask.storedScript(io, arena, home, &key, ztcl.scriptallow.confinement(root_dir));
                if (bits != 0) try it.allow(bits);
            } else |_| {}
        }
        const name = if (run_prep) |p| p.name else std.fs.path.basename(if (path.len == 0) "the script" else path);
        const where: ztk.runperm.Where = .{ .folder = if (run_prep) |p| p.folder else null, .confine = ztcl.scriptallow.confinement(root_dir) };
        try ztk.capask.install(app, .{ .io = io, .home = home, .name = name, .store = store, .where = where });
    }
    defer ztk.capask.deinit(app);
    var status: u8 = 0;
    if (app.runScript(text)) |_| {
        if (time_ms) |ms| if (head) |h| {
            // The first frame starts the animations at the time 0. The frames that follow are at MS.
            app.flush() catch {};
            app.render.flush();
            h.now_us = ms * 1000;
            if (app.root) |r| r.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
            if (app.max_frames) |m| app.max_frames = m + app.frames;
            if (app.capture) app.startCapture();
        };
        if (stdin_mode) {
            runStdin(app, &it, err) catch |e| {
                err.print("ztk: stdin: {s}\n", .{@errorName(e)}) catch {};
                status = 1;
            };
        } else if (shell_mode) {
            runShell(app, &it, io, init.environ_map, out) catch |e| {
                err.print("ztk: the shell: {s}\n", .{@errorName(e)}) catch {};
                status = 1;
            };
        } else if (mcp_window) {
            try it.setVar("::ztk::priv::dbg::instructions", .{ .str = mcp_window_instructions });
            serveMcpLive(&it, app, out) catch |e| {
                err.print("ztk: --mcp-window: {s}\n", .{@errorName(e)}) catch {};
                status = 1;
            };
        } else if (mcp) {
            serveMcp(io, &it, app, out) catch |e| {
                err.print("ztk: --mcp: {s}\n", .{@errorName(e)}) catch {};
                status = 1;
            };
        } else app.run() catch |e| {
            scriptError(&it, err, e, args, path, color_err);
            status = 1;
        };
    } else |e| {
        out.flush() catch {};
        // A window app that needs a capability that is off asks the user.
        // Allow runs the program again with the capability.
        if (e == error.TclError and !headless and !shell_mode and !mcp and !mcp_window and own_app == null) {
            // The sealed dialog of capask.zig asks: no Tcl runs after the
            // script, so the script cannot give the answer.
            if (ztk.capask.approveAfterError(app, it.str(it.result) catch "")) |cap| {
                var again: std.ArrayList([]const u8) = .empty;
                try withCapability(arena, &again, args, cap);
                err.flush() catch {};
                const r = std.process.replace(io, .{ .argv = again.items });
                err.print("ztk: cannot run again: {s}\n", .{@errorName(r)}) catch {};
            }
        }
        scriptError(&it, err, e, args, path, color_err);
        status = 1;
    }
    app.render.flush();
    // The render thread draws the held frame of an animation again into
    // the image of the window. The screenshot reads that image, so the
    // draws stop first: a copy during a draw has a part of the old image.
    if (screenshot != null) app.stopRenders();
    // After `destroy .` the app ends with no line, as wish (window.test 2.12).
    if (own_app == null and !shell_mode and !stdin_mode and !mcp_window and app.root != null) try err.print("frames: {d}\n", .{app.frames});
    if (want_stats) {
        app.stats.report(err) catch {};
        const rt = app.render;
        const ds = rt.drawTimes();
        const pc = ztk.stats.percentileOf;
        err.print("draw: count {d}, replaced {d}, p50 {d} us, p99 {d} us, max {d} us\n", .{ rt.draw_count, rt.replaced.load(.monotonic), pc(ds, 50), pc(ds, 99), pc(ds, 100) }) catch {};
        err.print("glyphs: rasterized {d}, atlas restarts {d}, shelves dropped {d}, dropped {d}\n", .{ app.atlas.rasterized, app.atlas.restarts -% app.atlas.evictions, app.atlas.evictions, app.atlas.dropped }) catch {};
        // The engine Chromium of ztk::webview (ztk#2402).
        const cp = ztk.webview_cef.paint_stats;
        if (cp.paints > 0) err.print("chromium: paints {d}, bytes {d}\n", .{ cp.paints, cp.bytes }) catch {};
        if (ztk.webview_cef.pumpStats()) |ps| if (ps.works > 0)
            err.print("chromium pump: works {d}, asks now {d}, asks dropped {d}, stale {d}, wakes {d}\n", .{ ps.works, ps.asks_now, ps.asks_dropped, ps.stale, ps.wakes }) catch {};
        const is = rt.inputTimes();
        err.print("input to draw: count {d}, p50 {d} us, p99 {d} us, max {d} us\n", .{ rt.input_count, pc(is, 50), pc(is, 99), pc(is, 100) }) catch {};
        if (direct_be) |dbe| if (dbe.kms) |k| {
            const sh = k.shown_us[0..@min(k.shown_count, k.shown_us.len)];
            err.print("input to vblank: count {d}, p50 {d} us, p99 {d} us, max {d} us; period {d} us, lead {d} us, flip timeouts {d}\n", .{ k.shown_count, pc(sh, 50), pc(sh, 99), pc(sh, 100), k.period_us.load(.monotonic), dbe.lead_us.load(.monotonic), k.flip_timeouts }) catch {};
        };
        if (direct_be) |dbe| {
            const n = @min(dbe.part_count, dbe.part_us[0].len);
            const r = dbe.part_us[0][0..n];
            const w = dbe.part_us[1][0..n];
            const o = dbe.part_us[2][0..n];
            err.print("direct draw: cpu render p50 {d} us, p99 {d} us; wait for a flip p50 {d} us, p99 {d} us; write p50 {d} us, p99 {d} us\n", .{ pc(r, 50), pc(r, 99), pc(w, 50), pc(w, 99), pc(o, 50), pc(o, 99) }) catch {};
        }
        if (direct_be) |dbe| err.print("output: {s} {s}, renderer {s}, rows for each frame: {d}, frames shown with no copy: {d}\n", .{ dbe.outputName(), if (dbe.kms) |k| k.name() else "", dbe.rendererName(), if (dbe.frames > 0) dbe.rows_sum / dbe.frames else 0, dbe.scan_frames }) catch {};
    }
    writeScreenshot();
    out.flush() catch {};
    err.flush() catch {};
    if (status != 0) exitNow(status);
}

/// The hosts of `ztk code claude`, as in `ztcl code claude`: the policy
/// of `socket` and the environment of each program of `exec`.
/// `::ztcl_code_exe` stays
/// unset: the MCP server of the harness is `ztcl debug --mcp`, and the
/// harness looks for `ztcl` on PATH.
fn setupClaude(it: *ztcl.Interp, arena: std.mem.Allocator, env: *std.process.Environ.Map) !void {
    it.hosts.net = (try ztcl.sock.parsePolicy(arena, claude_net)).?;
    if (@hasField(@TypeOf(it.hosts.exec), "env")) it.hosts.exec.env = try envPairs(arena, env);
}

/// The variables of an environment as `NAME=value` strings, the form of
/// `Interp.hosts.env` and `hosts.exec.env`.
fn envPairs(arena: std.mem.Allocator, env: *const std.process.Environ.Map) ![]const [:0]const u8 {
    var list: std.ArrayList([:0]const u8) = .empty;
    var iter = env.iterator();
    while (iter.next()) |e| try list.append(arena, try std.fmt.allocPrintSentinel(arena, "{s}={s}", .{ e.key_ptr.*, e.value_ptr.* }, 0));
    return list.items;
}

/// A program of the GUI subsystem (`ztk bundle` for Windows) starts with
/// no console. When a terminal started it, the program attaches to the
/// console of the terminal, and stdout and stderr with no handle go to
/// it, so `puts` and the errors show there. A handle that the parent gave,
/// such as a pipe or a file, stays.
fn attachConsole() void {
    const W = struct {
        extern "kernel32" fn GetConsoleWindow() callconv(.winapi) ?*anyopaque;
        extern "kernel32" fn AttachConsole(pid: u32) callconv(.winapi) i32;
        extern "kernel32" fn GetStdHandle(n: u32) callconv(.winapi) ?*anyopaque;
        extern "kernel32" fn SetStdHandle(n: u32, h: ?*anyopaque) callconv(.winapi) i32;
        extern "kernel32" fn CreateFileW(name: [*:0]const u16, access: u32, share: u32, security: ?*anyopaque, disposition: u32, flags: u32, template: ?*anyopaque) callconv(.winapi) ?*anyopaque;
    };
    // A console program has its console already.
    if (W.GetConsoleWindow() != null) return;
    // ATTACH_PARENT_PROCESS
    if (W.AttachConsole(0xffff_ffff) == 0) return;
    // STD_OUTPUT_HANDLE and STD_ERROR_HANDLE
    for ([_]u32{ @bitCast(@as(i32, -11)), @bitCast(@as(i32, -12)) }) |n| {
        const h = W.GetStdHandle(n);
        if (h != null and @intFromPtr(h) != ~@as(usize, 0)) continue;
        // GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, OPEN_EXISTING
        const con = W.CreateFileW(std.unicode.utf8ToUtf16LeStringLiteral("CONOUT$"), 0xC000_0000, 0x3, null, 3, 0, null);
        if (@intFromPtr(con) == ~@as(usize, 0)) return;
        _ = W.SetStdHandle(n, con);
    }
}

/// The script of `--web-check-run`: it removes the commands of the files
/// and the channels that the web build does not have, sources the scripts
/// of the app (the loader of its extensions first, then the main script), and writes each error, also of a binding or a timer, with its
/// stack after the mark of a record, then ends the run after `ms`.
fn webCheckDriver(a: std.mem.Allocator, sources: []const u8, ms: u32) ![]const u8 {
    return std.fmt.allocPrint(a,
        \\proc ::ztk_webcheck_report {{info}} {{ puts stderr "\x1eztk-webcheck\n$info" }}
        \\interp bgerror {{}} [list apply {{{{msg opts}} {{
        \\    set info [dict get $opts -errorinfo]
        \\    if {{![string match *\n* $info] && [info exists ::errorInfo]}} {{ set info $::errorInfo }}
        \\    ::ztk_webcheck_report $info
        \\}}}}]
        \\# The commands of the files and the channels that the page does
        \\# not have. `open`, `read`, `gets`, `eof`, and `close` are the
        \\# ones of webapp.zig.
        \\foreach c {{cd chan encoding fblocked fconfigure fcopy flush glob pwd seek tell zipfs}} {{
        \\    catch {{rename $c {{}}}}
        \\}}
        \\after {d} {{exit 0}}
        \\if {{[catch {{
        \\{s}
        \\}} msg opts]}} {{
        \\    ::ztk_webcheck_report [dict get $opts -errorinfo]
        \\    exit 0
        \\}}
    , .{ ms, sources });
}

/// Prints the error report of the main script (`errreport.zig`): the
/// message, the stack of `::errorInfo`, and the fix of a capability that is
/// off, with the full command.
fn scriptError(it: *ztcl.Interp, err: *Io.Writer, e: anyerror, args: []const []const u8, path: []const u8, color: bool) void {
    if (e != error.TclError) {
        err.print("ztk: {s}\n", .{@errorName(e)}) catch {};
        return;
    }
    const msg = it.str(it.result) catch "error";
    const info = it.getVarPlain("::errorInfo") catch it.result;
    const text = it.str(info) catch "";
    ztk.errreport.write(err, .{ .msg = msg, .info = text, .args = args, .script = path, .color = color }) catch {};
}

/// `args` with `cap` added to the first `--allow`, or with `--allow cap`
/// after the program name.
fn withCapability(a: std.mem.Allocator, out: *std.ArrayList([]const u8), args: []const []const u8, cap: []const u8) !void {
    var has_allow = false;
    for (args) |x| {
        if (std.mem.eql(u8, x, "--allow")) has_allow = true;
    }
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        try out.append(a, args[i]);
        if (i == 0 and !has_allow) {
            try out.append(a, "--allow");
            try out.append(a, cap);
        }
        if (std.mem.eql(u8, args[i], "--allow") and i + 1 < args.len) {
            i += 1;
            try out.append(a, try std.fmt.allocPrint(a, "{s},{s}", .{ args[i], cap }));
        }
    }
}

/// The widgets paint through their pictures unless `ZTK_RECORD=0`, and
/// `ZTK_RECORD_CHECK=1` checks each replay of a picture
/// (docs/dev/widget-recording.md).
fn recordMode(env: *const std.process.Environ.Map) ztk.record.Mode {
    if (env.get("ZTK_RECORD_CHECK")) |v| if (std.mem.eql(u8, v, "1")) return .check;
    if (env.get("ZTK_RECORD")) |v| if (std.mem.eql(u8, v, "0")) return .off;
    return .on;
}

/// The grants of ztk that the command line gave (`runperm.Grant` bits).
fn givenGrants(app: *ztk.App) u8 {
    const G = ztk.runperm.Grant;
    var g: u8 = 0;
    if (app.webview_allowed) g |= @backingInt(G.webview);
    if (app.chromium_allowed) g |= @backingInt(G.chromium);
    if (app.hotkeys_allowed) g |= @backingInt(G.hotkey);
    return g;
}

fn setGrants(app: *ztk.App, g: u8) void {
    const G = ztk.runperm.Grant;
    if (g & @backingInt(G.webview) != 0) app.webview_allowed = true;
    if (g & @backingInt(G.chromium) != 0) app.chromium_allowed = true;
    if (g & @backingInt(G.hotkey) != 0) app.hotkeys_allowed = true;
}

/// The terminal question for the grants of ztk `g` of a project, with no
/// window. True to run. The answer "always" goes in the store.
fn askGrants(io: Io, a: std.mem.Allocator, home: ?[]const u8, in: *Io.Reader, err: *Io.Writer, g: u8, code: [64]u8) !bool {
    const folder = Io.Dir.cwd().realPathFileAlloc(io, ".", a) catch return false;
    const key = ztk.runperm.grantKey(folder);
    const q = ztk.runperm.asker(io, a, home);
    const store = ztcl.consent.readStore(q);
    if (try ztk.runperm.grantsLeft(a, store.text, &key, g, &code) == 0) return true;
    if (!(Io.File.stdin().isTty(io) catch false)) {
        try err.print("ztcl.project asks for the grants of ztk {s}. With no terminal for a question, give them on the command line: --allow {s}\n", .{ try ztk.runperm.grantNames(a, g, ", "), try ztk.runperm.grantNames(a, g, ",") });
        return false;
    }
    try err.print("ztcl.project asks for the grants of ztk: {s}.\nRun it with them? y: yes  a: always  n: no\n> ", .{try ztk.runperm.grantNames(a, g, ", ")});
    try err.flush();
    const line = in.takeDelimiterInclusive('\n') catch return false;
    const ans = std.mem.trim(u8, line, " \t\r\n");
    if (std.mem.eql(u8, ans, "a")) {
        const path = store.path orelse return true;
        const all = try ztcl.scriptallow.netStore(a, store.text, &key, try ztk.runperm.grantNames(a, g, ","), &code);
        if (!ztcl.consent.saveStore(q, path, all)) err.writeAll("the answer is not stored: the file of the answers cannot be written\n") catch {};
        return true;
    }
    return std.mem.eql(u8, ans, "y");
}
