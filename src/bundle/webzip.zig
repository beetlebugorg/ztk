//! The files of the zip of `ztk bundle --target web -o Name.zip`
//! (ztk#1025): a folder `Name/` that a web server serves as it is.
//!
//!     Name/Name.wasm     ztk.wasm with the app inside (--target wasm)
//!     Name/parts/        the parts of the module that the page loads at
//!                        their first use, when the web build has them
//!     Name/index.html    the launch page (`launch.html`), and the element
//!                        #app that fills the window
//!     Name/main.js       the start: downloads Name.wasm with the progress
//!                        of the page and mounts it on #app
//!     Name/manifest.webmanifest  the name, the colors, and the icon
//!     Name/ztk.js        the page module of the web build, and webgpu.js
//!     Name/fonts/        the fonts of the web build, with their licenses
//!     Name/icon.png      the icon of --icon, when there is one
//!     Name/README.txt    how to serve the folder
//!
//! This file makes the text of `index.html`, `main.js`, the manifest, and
//! `README.txt`. The name and the description go into the page as HTML
//! text, with `&`, `<`, `>`, and the quotes escaped.
//! `bundle.zig` reads the other files and writes the zip. The name of the
//! app is a file name, so it has only letters, digits, `.`, `_`, and `-`
//! (`validName`), and goes into the page and the script with no escape.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// The files of the parts of a module (ztk#845), from its custom section
/// `ztk.parts`: one name on each line. A name with other characters than
/// those of `validName` is not from tools/wasm-split.zig, and gives none.
pub fn partNames(a: std.mem.Allocator, module: []const u8) std.mem.Allocator.Error![]const []const u8 {
    var pos: usize = 8;
    while (pos < module.len) {
        const id = module[pos];
        pos += 1;
        const len = uleb(module, &pos) orelse return &.{};
        if (len > module.len - pos) return &.{};
        const body = module[pos..][0..len];
        pos += len;
        if (id != 0) continue;
        const mark = "\x09ztk.parts";
        if (!std.mem.startsWith(u8, body, mark)) continue;
        var list: std.ArrayList([]const u8) = .empty;
        var lines = std.mem.tokenizeScalar(u8, body[mark.len..], '\n');
        while (lines.next()) |name| {
            if (!validName(name)) return &.{};
            try list.append(a, name);
        }
        return list.items;
    }
    return &.{};
}

fn uleb(b: []const u8, pos: *usize) ?usize {
    var v: u64 = 0;
    for (0..5) |i| {
        if (pos.* >= b.len) return null;
        const x = b[pos.*];
        pos.* += 1;
        v |= @as(u64, x & 0x7f) << @intCast(7 * i);
        if (x & 0x80 == 0) return std.math.cast(usize, v);
    }
    return null;
}

test "the names of the parts of a module" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const head = "\x00asm\x01\x00\x00\x00";
    const other = "\x00\x03\x02ab";
    const got = try partNames(a, head ++ other ++ "\x00\x15\x09ztk.partsa-1.wasm\nb\n");
    try std.testing.expectEqual(2, got.len);
    try std.testing.expectEqualStrings("a-1.wasm", got[0]);
    try std.testing.expectEqualStrings("b", got[1]);
    try std.testing.expectEqual(0, (try partNames(a, head ++ other)).len);
    // A path, a section that is cut, and no module.
    try std.testing.expectEqual(0, (try partNames(a, head ++ "\x00\x0e\x09ztk.parts../b")).len);
    try std.testing.expectEqual(0, (try partNames(a, head ++ "\x00\x7f\x09ztk.partsa")).len);
    try std.testing.expectEqual(0, (try partNames(a, "")).len);
}

/// True when `name` can be the name of the folder and of the module.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or name.len > 100 or name[0] == '.' or name[0] == '-') return false;
    for (name) |c| if (!(std.ascii.isAlphanumeric(c) or c == '.' or c == '_' or c == '-')) return false;
    return true;
}

/// The text of the launch page: `launch.html` with the name, the
/// description, and the icon of the app.
const launch_page = @embedFile("launch.html");

/// The fields of the page.
pub const Page = struct {
    name: []const u8,
    /// The text of `--description`, or null for one from the name.
    description: ?[]const u8 = null,
    /// The file of the icon in the folder, such as `icon.png`, or null.
    icon: ?[]const u8 = null,
};

/// Appends TEXT with `&`, `<`, `>`, `"`, and `'` as HTML entities.
fn escape(a: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    for (text) |c| switch (c) {
        '&' => try out.appendSlice(a, "&amp;"),
        '<' => try out.appendSlice(a, "&lt;"),
        '>' => try out.appendSlice(a, "&gt;"),
        '"' => try out.appendSlice(a, "&quot;"),
        '\'' => try out.appendSlice(a, "&#39;"),
        else => try out.append(a, c),
    };
}

/// The page (ztk#1185): a launch screen with the icon, the name, and the
/// progress of the download of the module, a fade to the app at its
/// first frame, and an error with a short cause, the details, and Try
/// again. Light and dark come from `prefers-color-scheme`, with the
/// colors of the modern theme. The CSS and the script are inline, and
/// `main.js` calls the object `ztkLaunch` of the page.
pub fn indexHtml(a: std.mem.Allocator, p: Page) ![]u8 {
    var desc_buf: [160]u8 = undefined;
    const desc = p.description orelse try std.fmt.bufPrint(&desc_buf, "{s}, an app made with ztk", .{p.name});
    var head: std.ArrayList(u8) = .empty;
    defer head.deinit(a);
    if (p.icon) |file| try head.print(a,
        \\
        \\<link rel="icon" href="{0s}">
        \\<link rel="apple-touch-icon" href="{0s}">
        \\<meta property="og:image" content="{0s}">
    , .{file});
    try head.appendSlice(a, "\n<link rel=\"manifest\" href=\"manifest.webmanifest\">");
    var icon: std.ArrayList(u8) = .empty;
    defer icon.deinit(a);
    if (p.icon) |file| try icon.print(a, "\n<img src=\"{s}\" alt=\"\">", .{file});
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    var rest: []const u8 = launch_page;
    while (std.mem.indexOfScalar(u8, rest, '@')) |i| {
        try out.appendSlice(a, rest[0..i]);
        rest = rest[i..];
        const fields = [_]struct { []const u8, []const u8, bool }{
            .{ "@NAME@", p.name, true },
            .{ "@DESC@", desc, true },
            .{ "@HEAD@", head.items, false },
            .{ "@ICON@", icon.items, false },
        };
        var hit = false;
        for (fields) |f| {
            if (!std.mem.startsWith(u8, rest, f[0])) continue;
            if (f[2]) try escape(a, &out, f[1]) else try out.appendSlice(a, f[1]);
            rest = rest[f[0].len..];
            hit = true;
            break;
        }
        if (!hit) {
            try out.append(a, '@');
            rest = rest[1..];
        }
    }
    try out.appendSlice(a, rest);
    return out.toOwnedSlice(a);
}

/// The web manifest: the name, the colors of the launch screen, and the
/// icon, so a phone can add the app to its home screen.
pub fn manifest(a: std.mem.Allocator, p: Page) ![]u8 {
    var icons: std.ArrayList(u8) = .empty;
    defer icons.deinit(a);
    if (p.icon) |file| {
        const kind = if (std.mem.endsWith(u8, file, ".svg")) "image/svg+xml" else "image/png";
        try icons.print(a, ",\n  \"icons\": [{{ \"src\": \"{s}\", \"type\": \"{s}\", \"sizes\": \"any\" }}]", .{ file, kind });
    }
    return std.fmt.allocPrint(a,
        \\{{
        \\  "name": "{0s}",
        \\  "short_name": "{0s}",
        \\  "start_url": ".",
        \\  "display": "standalone",
        \\  "background_color": "#f5f5f7",
        \\  "theme_color": "#f5f5f7"{1s}
        \\}}
        \\
    , .{ p.name, icons.items });
}

/// The start of the app: the download of the module with the progress of
/// the page, then `mount` of ztk.js.
pub fn mainJs(a: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(a,
        \\// The start of the app {0s}: the page downloads {0s}.wasm with its
        \\// progress bar, and ztk.js runs it on the element #app. To give the
        \\// app data, such as the text of a file or a setting, add the option
        \\// `script` with Tcl that sets a variable before the app starts
        \\// (docs/web-port.md of ztk, step 5). A page of your own (--page)
        \\// needs #app and the object ztkLaunch, or a start of its own.
        \\import {{ mount }} from "./ztk.js";
        \\
        \\const launch = window.ztkLaunch;
        \\const el = document.getElementById("app");
        \\try {{
        \\  const module = launch ? await launch.load("{0s}.wasm") : undefined;
        \\  await mount(el, {{
        \\    module,
        \\    wasm: "{0s}.wasm",
        \\    size: "fill",
        \\    log: (text) => console.log(text),
        \\  }});
        \\  launch?.done();
        \\}} catch (e) {{
        \\  console.error(e);
        \\  if (launch) launch.fail(e);
        \\  else document.body.textContent = String(e && e.message ? e.message : e);
        \\}}
        \\
    , .{name});
}

/// How to serve the folder.
pub fn readme(a: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(a,
        \\{0s}: a ztk app for the web
        \\
        \\A browser runs this app only from a web server: a page from file:
        \\does not load the module. To try it on this computer, run in this
        \\folder:
        \\
        \\    python3 -m http.server --bind 127.0.0.1 8000
        \\
        \\and open http://127.0.0.1:8000/index.html.
        \\
        \\On a server, serve the folder as it is, and send .wasm files with
        \\the type application/wasm, so that the browser compiles the module
        \\while it downloads. A server that compresses .wasm files sends
        \\about a third of the size of {0s}.wasm.
        \\
        \\The files:
        \\
        \\    index.html   the page
        \\    main.js      the start of the app; give the app data here
        \\    {0s}.wasm    ztk with the app inside
        \\    ztk.js       the page module of ztk, and webgpu.js
        \\    fonts/       the fonts of ztk, with their licenses
        \\    ztcl-thread-worker.mjs, ztcl-async.wasm
        \\                 the threads of an app with `allow thread`
        \\
        \\The guide "Put an app on the web" of ztk has each step.
        \\
    , .{name});
}

const t = std.testing;

test "webzip: a name is a file name" {
    try t.expect(validName("Observe"));
    try t.expect(validName("my-app_2.1"));
    try t.expect(!validName(""));
    try t.expect(!validName(".hidden"));
    try t.expect(!validName("-x"));
    try t.expect(!validName("a b"));
    try t.expect(!validName("a/b"));
    try t.expect(!validName("<x>"));
}

test "webzip: the page and the start name the app" {
    const page = try indexHtml(t.allocator, .{ .name = "Observe", .icon = "icon.png" });
    defer t.allocator.free(page);
    try t.expect(std.mem.indexOf(u8, page, "<title>Observe</title>") != null);
    try t.expect(std.mem.indexOf(u8, page, "<link rel=\"icon\" href=\"icon.png\">") != null);
    try t.expect(std.mem.indexOf(u8, page, "<link rel=\"apple-touch-icon\" href=\"icon.png\">") != null);
    try t.expect(std.mem.indexOf(u8, page, "<img src=\"icon.png\" alt=\"\">") != null);
    try t.expect(std.mem.indexOf(u8, page, "content=\"Observe, an app made with ztk\"") != null);
    try t.expect(std.mem.indexOf(u8, page, "<progress id=\"bar\"") != null);
    try t.expect(std.mem.indexOf(u8, page, "aria-live=\"polite\"") != null);
    try t.expect(std.mem.indexOf(u8, page, "<script type=\"module\" src=\"main.js\"></script>") != null);
    try t.expect(std.mem.indexOf(u8, page, "@NAME@") == null and std.mem.indexOf(u8, page, "@HEAD@") == null);
    // One file under 8 KB, with no request outside the folder.
    try t.expect(page.len < 8 * 1024);
    try t.expect(std.mem.indexOf(u8, page, "http") == null);
    const plain = try indexHtml(t.allocator, .{ .name = "Observe" });
    defer t.allocator.free(plain);
    try t.expect(std.mem.indexOf(u8, plain, "rel=\"icon\"") == null);
    try t.expect(std.mem.indexOf(u8, plain, "<img") == null);
    const js = try mainJs(t.allocator, "Observe");
    defer t.allocator.free(js);
    try t.expect(std.mem.indexOf(u8, js, "launch.load(\"Observe.wasm\")") != null);
    const m = try manifest(t.allocator, .{ .name = "Observe", .icon = "icon.svg" });
    defer t.allocator.free(m);
    try t.expect(std.mem.indexOf(u8, m, "\"type\": \"image/svg+xml\"") != null);
    const text = try readme(t.allocator, "Observe");
    defer t.allocator.free(text);
    try t.expect(std.mem.startsWith(u8, text, "Observe: a ztk app for the web\n"));
}

test "webzip: the page escapes the description" {
    const page = try indexHtml(t.allocator, .{ .name = "A.b", .description = "Tom & Jerry <say> \"hi\" 'x'" });
    defer t.allocator.free(page);
    try t.expect(std.mem.indexOf(u8, page, "content=\"Tom &amp; Jerry &lt;say&gt; &quot;hi&quot; &#39;x&#39;\"") != null);
    try t.expect(std.mem.indexOf(u8, page, "<say>") == null);
}
