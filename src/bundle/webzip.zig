//! The files of the zip of `ztk bundle --target web -o Name.zip`
//! (ztk#1025): a folder `Name/` that a web server serves as it is.
//!
//!     Name/Name.wasm     ztk.wasm with the app inside (--target wasm)
//!     Name/index.html    a page with one element that fills the window
//!     Name/main.js       the start: mounts Name.wasm on that element
//!     Name/ztk.js        the page module of the web build, and webgpu.js
//!     Name/fonts/        the fonts of the web build, with their licenses
//!     Name/icon.png      the icon of --icon, when there is one
//!     Name/README.txt    how to serve the folder
//!
//! This file makes the text of `index.html`, `main.js`, and `README.txt`.
//! `bundle.zig` reads the other files and writes the zip. The name of the
//! app is a file name, so it has only letters, digits, `.`, `_`, and `-`
//! (`validName`), and goes into the page and the script with no escape.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// True when `name` can be the name of the folder and of the module.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or name.len > 100 or name[0] == '.' or name[0] == '-') return false;
    for (name) |c| if (!(std.ascii.isAlphanumeric(c) or c == '.' or c == '_' or c == '-')) return false;
    return true;
}

/// The page: the title and the icon of the app, and one element that
/// fills the window.
pub fn indexHtml(a: std.mem.Allocator, name: []const u8, icon: ?[]const u8) ![]u8 {
    var link_buf: [64]u8 = undefined;
    const link = if (icon) |file| try std.fmt.bufPrint(&link_buf, "\n<link rel=\"icon\" href=\"{s}\">", .{file}) else "";
    return std.fmt.allocPrint(a,
        \\<!DOCTYPE html>
        \\<html lang="en">
        \\<head>
        \\<meta charset="utf-8">
        \\<meta name="viewport" content="width=device-width, initial-scale=1">
        \\<title>{s}</title>{s}
        \\<style>
        \\html, body, #app {{ margin: 0; width: 100%; height: 100%; overflow: hidden; }}
        \\#error {{ position: fixed; inset: 1rem; margin: 0; font: 14px/1.4 monospace; white-space: pre-wrap; }}
        \\</style>
        \\</head>
        \\<body>
        \\<div id="app"></div>
        \\<noscript>This app needs JavaScript and WebAssembly.</noscript>
        \\<script type="module" src="main.js"></script>
        \\</body>
        \\</html>
        \\
    , .{ name, link });
}

/// The start of the app: `mount` of ztk.js with the module of the app.
pub fn mainJs(a: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(a,
        \\// The start of the app {0s}: ztk.js runs {0s}.wasm on the element #app.
        \\// To give the app data, such as the text of a file or a setting, add
        \\// the option `script` with Tcl that sets a variable before the app
        \\// starts (docs/web-port.md of ztk, step 5).
        \\import {{ mount }} from "./ztk.js";
        \\
        \\const el = document.getElementById("app");
        \\try {{
        \\  await mount(el, {{
        \\    wasm: "{0s}.wasm",
        \\    size: "fill",
        \\    log: (text) => console.log(text),
        \\  }});
        \\}} catch (e) {{
        \\  // An error of the script ends the app: show it in the page.
        \\  const pre = document.createElement("pre");
        \\  pre.id = "error";
        \\  pre.textContent = String(e && e.message ? e.message : e);
        \\  el.replaceWith(pre);
        \\  console.error(e);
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
    const page = try indexHtml(t.allocator, "Observe", "icon.png");
    defer t.allocator.free(page);
    try t.expect(std.mem.indexOf(u8, page, "<title>Observe</title>\n<link rel=\"icon\" href=\"icon.png\">") != null);
    try t.expect(std.mem.indexOf(u8, page, "<script type=\"module\" src=\"main.js\"></script>") != null);
    const plain = try indexHtml(t.allocator, "Observe", null);
    defer t.allocator.free(plain);
    try t.expect(std.mem.indexOf(u8, plain, "rel=\"icon\"") == null);
    const js = try mainJs(t.allocator, "Observe");
    defer t.allocator.free(js);
    try t.expect(std.mem.indexOf(u8, js, "wasm: \"Observe.wasm\",") != null);
    const text = try readme(t.allocator, "Observe");
    defer t.allocator.free(text);
    try t.expect(std.mem.startsWith(u8, text, "Observe: a ztk app for the web\n"));
}
