//! Tests of selector matching, the cascade, variables, and the commands
//! `ztk::style` and `ztk::class`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const Harness = @import("../testing.zig").Harness;
const style_mod = @import("../style.zig");
const build_options = @import("build_options");
const t = std.testing;

fn styleOf(h: *Harness, path: []const u8) *const style_mod.Style {
    const w = h.app.find(path).?;
    h.app.ensureStyle(w);
    return &w.style;
}

fn bgHex(h: *Harness, path: []const u8, buf: *[7]u8) []const u8 {
    return styleOf(h, path).background.formatTk(buf);
}

fn expectBg(h: *Harness, path: []const u8, want: []const u8) !void {
    var buf: [7]u8 = undefined;
    try t.expectEqualStrings(want, bgHex(h, path, &buf));
}

test "select: :default matches a button with -default active" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Button { background-color: #000001 } Button:default { background-color: #000002 }}");
    _ = try h.eval("button .a -default active; button .b; ttk::button .c -default active; ttk::button .d -default normal");
    try expectBg(&h, ".a", "#000002");
    try expectBg(&h, ".b", "#000001");
    try expectBg(&h, ".c", "#000002");
    try expectBg(&h, ".d", "#000001");
    // A change of -default changes the match.
    _ = try h.eval(".a configure -default normal; .b configure -default active");
    try expectBg(&h, ".a", "#000001");
    try expectBg(&h, ".b", "#000002");
}

test "select: a type rule sets the background" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Frame { background-color: #112233 }}; frame .f");
    try expectBg(&h, ".f", "#112233");
}

test "select: @media (-ztk-platform) follows the windowing system of Tk (ztk#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {@media (-ztk-platform: windows) { Frame { background-color: #000001 } } @media (-ztk-platform: macos) { Frame { background-color: #000002 } } @media (-ztk-platform: linux) { Frame { background-color: #000003 } }}");
    for ([_][2][]const u8{ .{ "win32", "#000001" }, .{ "aqua", "#000002" }, .{ "x11", "#000003" } }) |c| {
        var buf: [128]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "destroy {{*}}[winfo children .]; set ::ztk::priv::windowingsystem {s}; frame .f", .{c[0]}));
        try expectBg(&h, ".f", c[1]);
    }
}

test "select: the specificity and the order decide" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; ztk::class .f add card");
    _ = try h.eval("ztk::style add {Frame { background-color: #000001 } .card { background-color: #000002 } Frame.card { background-color: #000003 } #f { background-color: #000004 }}");
    try expectBg(&h, ".f", "#000004");
    _ = try h.eval("frame .g; ztk::class .g add card");
    try expectBg(&h, ".g", "#000003");
    _ = try h.eval("frame .h");
    try expectBg(&h, ".h", "#000001");
    // A later rule of equal specificity wins.
    _ = try h.eval("ztk::style add {Frame { background-color: #000009 }}");
    try expectBg(&h, ".h", "#000009");
}

test "select: the child and descendant combinators" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .a; frame .a.b; frame .a.b.c; ztk::class .a add top");
    _ = try h.eval("ztk::style add {.top > Frame { background-color: #010101 } .top Frame { color: #020202 }}");
    try expectBg(&h, ".a.b", "#010101");
    try expectBg(&h, ".a.b.c", "#f5f5f7");
    var buf: [7]u8 = undefined;
    try t.expectEqualStrings("#020202", styleOf(&h, ".a.b.c").color.formatTk(&buf));
    try t.expectEqualStrings("#020202", styleOf(&h, ".a.b").color.formatTk(&buf));
}

test "style: corner-shape step gives stairs of 2 pixels or of its length" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .a; frame .b; frame .c; ztk::class .b add big; ztk::class .c add soft");
    _ = try h.eval("ztk::style add {Frame { corner-shape: step } Frame.big { corner-shape: step 4px } Frame.soft { corner-shape: squircle }}");
    try t.expectEqual(@as(f32, 2), styleOf(&h, ".a").corner_step);
    try t.expectEqual(@as(f32, 4), styleOf(&h, ".b").corner_step);
    try t.expectEqual(@as(f32, 0), styleOf(&h, ".c").corner_step);
    try t.expect(styleOf(&h, ".c").corner_smooth);
}

test "style: an option of the widget wins over each sheet" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {#f { background-color: #112233 }}; frame .f -bg red");
    try expectBg(&h, ".f", "#ff0000");
    try t.expectEqualStrings("red", try h.eval(".f cget -background"));
}

test "style: cget of an option that is not set gives the computed color" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {#f { background-color: #123456; border-width: 3px }}; frame .f");
    try t.expectEqualStrings("#123456", try h.eval(".f cget -background"));
    try t.expectEqualStrings("3", try h.eval(".f cget -borderwidth"));
}

test "style: variables" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {:root { --c: #010203 } Frame { background-color: var(--c) } #own { --c: #0a0b0c } }");
    _ = try h.eval("frame .own; frame .own.kid; frame .sib");
    try expectBg(&h, ".sib", "#010203");
    try expectBg(&h, ".own", "#0a0b0c");
    // The variable of #own changes its children, and not its siblings.
    var buf: [7]u8 = undefined;
    try t.expectEqualStrings("#0a0b0c", bgHex(&h, ".own.kid", &buf));
}

test "style: a fallback, a missing variable, and a cycle" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {#a { background-color: var(--nosuch, #040506) } #b { background-color: var(--nosuch) } #c { --x: var(--y); --y: var(--x); background-color: var(--x) }}");
    _ = try h.eval("frame .a; frame .b; frame .c");
    try expectBg(&h, ".a", "#040506");
    // No fallback: the declaration is invalid, so the base rule of the theme stays.
    try expectBg(&h, ".b", "#f5f5f7");
    try expectBg(&h, ".c", "#f5f5f7");
}

test "style: color inherits and a type rule overrides it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {#p { color: blue } Label { color: red }}");
    _ = try h.eval("frame .p; frame .p.l -class Label; frame .p.f");
    var buf: [7]u8 = undefined;
    try t.expectEqualStrings("#ff0000", styleOf(&h, ".p.l").color.formatTk(&buf));
    try t.expectEqualStrings("#0000ff", styleOf(&h, ".p.f").color.formatTk(&buf));
}

test "style: em depends on the font size of the parent" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {#p { font-size: 10px } #p > Frame { font-size: 2em; padding: 1em }}");
    _ = try h.eval("frame .p; frame .p.c");
    try t.expectEqual(@as(f32, 10), styleOf(&h, ".p").font.size);
    try t.expectEqual(@as(f32, 20), styleOf(&h, ".p.c").font.size);
    // 1em of the widget itself.
    try t.expectEqual(@as(i32, 20), styleOf(&h, ".p.c").padding.left);
}

test "style: the dark scheme applies only with Env.dark" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {@media (prefers-color-scheme: dark) { Frame { background-color: #111111 } }}; frame .f");
    try expectBg(&h, ".f", "#f5f5f7");
    h.app.env.dark = true;
    h.app.styles.generation += 1;
    try expectBg(&h, ".f", "#111111");
}

test "style: a width media query follows a resize of the window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  @media (max-width: 400px) { Frame { background-color: #111111 } }
        \\  @media (min-width: 401px) { Frame { background-color: #222222 } }
        \\}
        \\frame .f; pack .f
        \\toplevel .t; frame .t.f; pack .t.f
        \\wm geometry . 300x200; wm geometry .t 600x200; update
    );
    try expectBg(&h, ".f", "#111111");
    try expectBg(&h, ".t.f", "#222222");
    _ = try h.eval("wm geometry . 500x200; update");
    try expectBg(&h, ".f", "#222222");
    // The other toplevel keeps its own width.
    try expectBg(&h, ".t.f", "#222222");
    _ = try h.eval("wm geometry . 400x200; wm geometry .t 200x100; update");
    try expectBg(&h, ".f", "#111111");
    try expectBg(&h, ".t.f", "#111111");
}

test "style: a width media query lays the window out at the same resize" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {@media (max-width: 300px) { .wide { display: none } .small { font-size: 40px } }}
        \\frame .a -width 400 -height 10
        \\label .b -text wide; ztk::class .b add wide
        \\label .c -text small; ztk::class .c add small
        \\frame .f; label .f.l -text wide; ztk::class .f.l add wide; pack .f.l
        \\pack .a .b .c .f
        \\update
        \\proc say {} { list [winfo width .] [winfo ismapped .b] [winfo ismapped .f.l] [expr {[winfo height .c] > 40}] }
    );
    // The window starts with the width that its widgets ask for.
    try t.expectEqualStrings("400 1 1 0", try h.eval("say"));
    try t.expectEqualStrings("280 0 0 1", try h.eval("wm geometry . 280x300; update; say"));
    try t.expectEqualStrings("500 1 1 0", try h.eval("wm geometry . 500x300; update; say"));
    try t.expectEqualStrings("300 0 0 1", try h.eval("wm geometry . 300x300; update; say"));
    try t.expectEqualStrings("400 1 1 0", try h.eval("wm geometry . {}; update; say"));
}

test "style: a width media query that changes the width of the window comes to an end" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // At 400 the rule hides the wide frame, and with no wide frame the
    // window has 100 and the rule does not match.
    _ = try h.eval(
        \\ztk::style add {@media (min-width: 300px) { .wide { display: none } }}
        \\frame .a -width 100 -height 10; frame .b -width 400 -height 10; ztk::class .b add wide
        \\pack .a .b; update; update
    );
    try t.expectEqualStrings("1 1", try h.eval("list [winfo ismapped .a] [expr {[winfo width .] in {100 400}}]"));
}

test "style: a height media query follows a resize of the window (#835)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  @media (max-height: 200px) { Frame { background-color: #111111 } }
        \\  @media (min-height: 201px) { Frame { background-color: #222222 } }
        \\  @media (min-height: 201px) and (max-width: 300px) { Frame { background-color: #333333 } }
        \\}
        \\frame .f; pack .f
        \\toplevel .t; frame .t.f; pack .t.f
        \\wm geometry . 400x200; wm geometry .t 400x300; update
    );
    try expectBg(&h, ".f", "#111111");
    try expectBg(&h, ".t.f", "#222222");
    // The width stays, and only the height crosses the limit.
    _ = try h.eval("wm geometry . 400x201; update");
    try expectBg(&h, ".f", "#222222");
    _ = try h.eval("wm geometry . 300x201; update");
    try expectBg(&h, ".f", "#333333");
    _ = try h.eval("wm geometry . 300x150; update");
    try expectBg(&h, ".f", "#111111");
    try expectBg(&h, ".t.f", "#222222");
}

test "style: pointer coarse follows the touch screen of the backend" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {@media (pointer: coarse) { Frame { background-color: #333333 } }}; frame .f; pack .f; update");
    try expectBg(&h, ".f", "#f5f5f7");
    h.app.platform.touch = true;
    _ = try h.eval("event generate . <Configure>; update");
    try expectBg(&h, ".f", "#333333");
}

test "style: ztk::class" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f; ztk::style add {.card { background-color: #0000aa }}");
    try t.expectEqualStrings("", try h.eval("ztk::class .f"));
    _ = try h.eval("ztk::class .f add card extra");
    try t.expectEqualStrings("card extra", try h.eval("ztk::class .f"));
    try expectBg(&h, ".f", "#0000aa");
    _ = try h.eval("ztk::class .f remove card");
    try t.expectEqualStrings("extra", try h.eval("ztk::class .f"));
    try expectBg(&h, ".f", "#f5f5f7");
    _ = try h.eval("ztk::class .f set a b");
    try t.expectEqualStrings("a b", try h.eval("ztk::class .f"));
    try t.expectEqualStrings("bad window path name \".no\"", try h.evalError("ztk::class .no"));
}

test "style: add and remove put the style back" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f");
    try expectBg(&h, ".f", "#f5f5f7");
    const id = try h.eval("ztk::style add {Frame { background-color: #aabbcc }}");
    try t.expectEqualStrings("style4", id);
    try expectBg(&h, ".f", "#aabbcc");
    _ = try h.eval("ztk::style remove style4");
    try expectBg(&h, ".f", "#f5f5f7");
    try t.expectEqualStrings("modern", try h.eval("ztk::style theme"));
}

test "style: diagnostics of a sheet" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set id [ztk::style add {Frame { bogus: 1 }}]");
    try t.expectEqualStrings("1", try h.eval("llength [ztk::style diagnostics $id]"));
    try t.expectEqualStrings("1", try h.eval("lindex [lindex [ztk::style diagnostics $id] 0] 0"));
}

test "style: a value with no effect gives a diagnostic (#771)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set id [ztk::style add {
        \\button { colr: red; padding: wide; color: nocolor; border-radius: 4qq; }
        \\.x { opacity: lots; }
        \\.y { color: red; padding: 4px 2px; opacity: 1; font-weight: 400; display: flex; color: currentColor; background: var(--a); border: 1px solid red; }
        \\}]
    );
    try t.expectEqualStrings("{2 {unknown property colr}} {2 {padding: wide is not a length}} {2 {bad value nocolor for color}} {2 {bad value 4qq for border-radius}} {3 {bad value lots for opacity}}", try h.eval("ztk::style diagnostics $id"));
    // A declaration with a bad value changes nothing, as in CSS.
    _ = try h.eval("button .b; update");
    try t.expectEqualStrings("", h.err.items);
}

test "style: load needs a style folder and stays inside it" {
    var h: Harness = .unset;
    try h.init();
    try t.expectEqualStrings("ztk::style load is not allowed", try h.evalError("ztk::style load x.css"));
    h.deinit();
    var h2: Harness = .unset;
    const root = build_options.repo_root ++ "/tests/fixtures";
    try h2.initWith(root);
    defer h2.deinit();
    try t.expectEqualStrings("file \"../x.css\" is outside the style folder", try h2.evalError("ztk::style load ../x.css"));
    try t.expectEqualStrings("file \"/etc/passwd\" is outside the style folder", try h2.evalError("ztk::style load /etc/passwd"));
    // A network share is outside, on each system. A backslash is a
    // separator only on Windows: elsewhere it is a byte of a name.
    try t.expectEqualStrings("file \"//host/share/a.css\" is outside the style folder", try h2.evalError("ztk::style load //host/share/a.css"));
    if (comptime @import("builtin").os.tag == .windows) try t.expectEqualStrings("file \"\\\\host\\share\\a.css\" is outside the style folder", try h2.evalError("ztk::style load {\\\\host\\share\\a.css}"));
    _ = try h2.eval("ztk::style load x.css; frame .f");
    try expectBg(&h2, ".f", "#0a0b0c");
    // ztk#952: the full path of a file of the folder, as a script makes
    // it from `info script`, finds the same file.
    const full = try std.Io.Dir.cwd().realPathFileAlloc(t.io, root, t.allocator);
    defer t.allocator.free(full);
    const repo = try std.Io.Dir.cwd().realPathFileAlloc(t.io, build_options.repo_root ++ "/build.zig", t.allocator);
    defer t.allocator.free(repo);
    // A script names a file of Windows with slashes, as `file normalize`
    // gives it: a backslash in the script is an escape of Tcl.
    std.mem.replaceScalar(u8, full, '\\', '/');
    std.mem.replaceScalar(u8, repo, '\\', '/');
    var cmd: [1024]u8 = undefined;
    var want: [1024]u8 = undefined;
    try t.expect(std.mem.startsWith(u8, try h2.eval(try std.fmt.bufPrint(&cmd, "ztk::style load {s}/x.css", .{full})), "style"));
    // A full path with "..", and a file of the repository outside the folder.
    try t.expectEqualStrings(try std.fmt.bufPrint(&want, "file \"{s}/../x.css\" is outside the style folder", .{full}), try h2.evalError(try std.fmt.bufPrint(&cmd, "ztk::style load {s}/../x.css", .{full})));
    try t.expectEqualStrings(try std.fmt.bufPrint(&want, "file \"{s}\" is outside the style folder", .{repo}), try h2.evalError(try std.fmt.bufPrint(&cmd, "ztk::style load {s}", .{repo})));
}

test "style: load accepts a path under the style folder (ztk#1023)" {
    var h: Harness = .unset;
    const root = build_options.repo_root ++ "/tests/fixtures";
    try h.initWith(root);
    defer h.deinit();
    // The path of [file join [file dirname [info script]] x.css].
    _ = try h.eval("ztk::style load " ++ root ++ "/x.css; frame .f");
    try expectBg(&h, ".f", "#0a0b0c");
    try t.expectEqualStrings("file \"" ++ root ++ "/../x.css\" is outside the style folder", try h.evalError("ztk::style load " ++ root ++ "/../x.css"));
    // A bundled app, on the desktop and on the web, has its files here.
    try t.expectEqualStrings("a.css", style_mod.loadName("web", "//zipfs:/app/a.css"));
    try t.expectEqualStrings("css/a.css", style_mod.loadName("//zipfs:/app", "//zipfs:/app/css/a.css"));
    try t.expectEqualStrings("css/a.css", style_mod.loadName("app", "app/css/a.css"));
    try t.expectEqualStrings("/etc/a.css", style_mod.loadName("app", "/etc/a.css"));
    try t.expectEqualStrings("application/a.css", style_mod.loadName("app", "application/a.css"));
}

test "style: a hover computes one style" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .a; frame .b; ztk::style add {Frame:hover { background-color: #0000ff }}");
    h.app.restyle();
    const before = h.app.styles.compute_calls;
    h.app.find(".a").?.state.hover = true;
    h.app.find(".a").?.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
    h.app.restyle();
    try t.expectEqual(before + 1, h.app.styles.compute_calls);
    try expectBg(&h, ".a", "#0000ff");
    try expectBg(&h, ".b", "#f5f5f7");
}

test "style: the embedded sheets have no diagnostics" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    for ([_]u32{ 1, 2, 3 }) |id| try t.expectEqual(@as(usize, 0), h.app.styles.diagnostics(id).len);
    // The sheets that a look or a platform adds in place of those.
    const others = [_][]const u8{ @embedFile("../themes/classic.css"), @embedFile("../themes/aqua-macos.css"), @embedFile("../themes/fluent-windows.css") };
    for (others) |src| {
        const id = try h.app.styles.add(.app, "other", src);
        defer h.app.styles.remove(id);
        try t.expectEqual(@as(usize, 0), h.app.styles.diagnostics(id).len);
    }
}

test "style: the modern sheet has colors only in variable blocks" {
    const src = @embedFile("../themes/modern.css");
    var line_it = std.mem.splitScalar(u8, src, '\n');
    while (line_it.next()) |line| {
        if (std.mem.indexOf(u8, line, "#") != null) {
            // A color literal must be on a line that declares a variable.
            try t.expect(std.mem.indexOf(u8, line, "--") != null);
        }
    }
}

test "style-speed: a pass over 1000 widgets" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("for {set i 0} {$i < 10} {incr i} { frame .g$i; for {set j 0} {$j < 99} {incr j} { frame .g$i.f$j } }");
    const t0 = std.Io.Clock.awake.now(t.io);
    h.app.restyle();
    const ns = t0.untilNow(t.io, .awake).toNanoseconds();
    const ms = @as(f64, @floatFromInt(ns)) / 1e6;
    tst.note("style-speed: {d:.2} ms for {d} widgets ({s})", .{ ms, h.app.widgets.count(), @tagName(@import("builtin").mode) });
    if (@import("builtin").mode == .fast) try t.expect(ms < 3.0);
}

test "style-cache: equal widgets share rules, and a change of class or variable shows" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {:root { --c: #0a0a0a } .v { color: var(--c) } .a Frame { background-color: #030303 } Frame.hot { background-color: #040404 }}");
    _ = try h.eval("frame .a; ztk::class .a add a; frame .a.x; frame .a.y; frame .b; frame .b.x");
    try expectBg(&h, ".a.x", "#030303");
    try expectBg(&h, ".a.y", "#030303");
    try expectBg(&h, ".b.x", "#f5f5f7");
    try t.expect(h.app.styles.cache_hits > 0);
    _ = try h.eval("ztk::class .b.x add hot");
    try expectBg(&h, ".b.x", "#040404");
    _ = try h.eval("ztk::class .b.x remove hot");
    try expectBg(&h, ".b.x", "#f5f5f7");
    // A variable of a nearer ancestor changes what a cached rule gives.
    _ = try h.eval("frame .p; ztk::class .p add v; frame .p.k; ztk::class .p.k add v; frame .q; ztk::class .q add v");
    var buf: [7]u8 = undefined;
    try t.expectEqualStrings("#0a0a0a", styleOf(&h, ".p.k").color.formatTk(&buf));
    _ = try h.eval("ztk::style add {#q { --c: #0b0b0b }}");
    _ = try h.eval("frame .q.k; ztk::class .q.k add v");
    try t.expectEqualStrings("#0b0b0b", styleOf(&h, ".q.k").color.formatTk(&buf));
    try t.expectEqualStrings("#0a0a0a", styleOf(&h, ".p.k").color.formatTk(&buf));
}

// The selected text of each widget with a selection reads on the color
// of the selection: a contrast of 4.5 to 1 or more (WCAG 2), in the
// light and the dark scheme of each native look and of the classic look
// (ztk#813). A selection color with alpha lies on the field.
test "style: selected text has a contrast of 4.5 on the selection" {
    const checks = @import("../checks.zig");
    const geom = @import("../base/geom.zig");
    const looks = [_]?[]const u8{ null, "macos", "windows" };
    const paths = [_][]const u8{ ".e", ".s", ".t", ".l", ".te", ".tc", ".tv" };
    for (looks) |look| for ([_]bool{ false, true }) |dark| for ([_]bool{ false, true }) |classic| {
        var h: Harness = .unset;
        h.dark = dark;
        try h.initFull(null, look, null);
        defer h.deinit();
        if (classic) try h.app.setLook(.classic, null);
        _ = try h.eval("entry .e; spinbox .s; text .t; listbox .l; ttk::entry .te; ttk::combobox .tc; ttk::treeview .tv");
        for (paths) |p| {
            const w = h.app.find(p).?;
            h.app.ensureStyle(w);
            const sel = h.app.styles.compute(w, "selection", &w.style, h.app.env);
            const field = w.style.background;
            const a: u32 = sel.background.a;
            const bg: geom.Color = .{
                .r = @intCast((@as(u32, sel.background.r) * a + @as(u32, field.r) * (255 - a)) / 255),
                .g = @intCast((@as(u32, sel.background.g) * a + @as(u32, field.g) * (255 - a)) / 255),
                .b = @intCast((@as(u32, sel.background.b) * a + @as(u32, field.b) * (255 - a)) / 255),
            };
            const c = checks.contrast(sel.color, bg);
            if (c < 4.5) {
                std.debug.print("{s} {s} dark={} classic={}: contrast {d:.2}\n", .{ look orelse "linux", p, dark, classic, c });
                return error.LowContrast;
            }
        }
    };
}

fn expectGradient(h: *Harness, value: []const u8, from: []const u8, to: []const u8, angle: f32) !void {
    const script = try std.fmt.allocPrint(t.allocator, "catch {{destroy .f}}; ztk::style add {{#f {{ background: {s} }}}}; frame .f", .{value});
    defer t.allocator.free(script);
    _ = try h.eval(script);
    try expectBg(h, ".f", from);
    var buf: [7]u8 = undefined;
    try t.expectEqualStrings(to, styleOf(h, ".f").background2.?.formatTk(&buf));
    try t.expectEqual(angle, styleOf(h, ".f").gradient_angle_deg);
}

test "style: a gradient with three stops keeps each stop" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectGradient(&h, "linear-gradient(90deg, #ff0000, #00ff00, #0000ff)", "#ff0000", "#0000ff", 90);
    try expectStops(&h, &.{ .{ 0, "#ff0000" }, .{ 0.5, "#00ff00" }, .{ 1, "#0000ff" } });
    // Positions, a stop with two positions, and the ends that CSS adds.
    try expectGradient(&h, "linear-gradient(#ff0000 20%, #00ff00 40% 60%, #0000ff 80%)", "#ff0000", "#0000ff", 180);
    try expectStops(&h, &.{ .{ 0, "#ff0000" }, .{ 0.2, "#ff0000" }, .{ 0.4, "#00ff00" }, .{ 0.6, "#00ff00" }, .{ 0.8, "#0000ff" }, .{ 1, "#0000ff" } });
    // A stop with no position shares the space; a smaller offset takes the one before it.
    try expectGradient(&h, "linear-gradient(#ff0000, #00ff00, #ffffff 80%, #000000 50%)", "#ff0000", "#000000", 180);
    try expectStops(&h, &.{ .{ 0, "#ff0000" }, .{ 0.4, "#00ff00" }, .{ 0.8, "#ffffff" }, .{ 0.8, "#000000" }, .{ 1, "#000000" } });
    // Two colors with no position: the plain gradient.
    try expectGradient(&h, "linear-gradient(#ff0000, #0000ff)", "#ff0000", "#0000ff", 180);
    try t.expectEqual(@as(u8, 0), styleOf(&h, ".f").grad_n);
}

fn expectStops(h: *Harness, want: []const struct { f32, []const u8 }) !void {
    const st = styleOf(h, ".f");
    try t.expectEqual(want.len, st.grad_n);
    var buf: [7]u8 = undefined;
    for (want, st.grad_stops[0..st.grad_n]) |w, s| {
        try t.expectApproxEqAbs(w[0], s.offset, 1e-5);
        try t.expectEqualStrings(w[1], s.color.formatTk(&buf));
    }
}

test "style: picture of a gradient with three colors" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 220x220; ztk::style add {#f { background: linear-gradient(90deg, #ff0000, #00ff00, #0000ff); border: 2px solid #000000 }}; frame .f -width 200 -height 200; place .f -x 0 -y 0");
    try h.update();
    const img = h.head.image(h.win).?;
    const at = struct {
        fn px(i: anytype, x: usize) [3]u8 {
            return i.pixels[(100 * i.width + x) * 4 ..][0..3].*;
        }
    }.px;
    const left = at(img, 4);
    const mid = at(img, 100);
    const right = at(img, 195);
    const edge = at(img, 120);
    try t.expect(left[0] > 220 and left[1] < 30 and left[2] < 30);
    try t.expect(mid[1] > 220 and mid[0] < 30 and mid[2] < 30);
    try t.expect(right[2] > 220 and right[0] < 30 and right[1] < 30);
    // Between green and blue: no red.
    try t.expect(edge[0] < 10 and edge[1] > 100 and edge[2] > 30);
    // The border of the first part stays on top: a later part does not paint over it.
    try t.expectEqual([3]u8{ 0, 0, 0 }, at(img, 1));
    try t.expectEqual([3]u8{ 0, 0, 0 }, at(img, 198));
}

test "style: a gradient with stop positions draws" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectGradient(&h, "linear-gradient(90deg, #ff0000 0%, #0000ff 100%)", "#ff0000", "#0000ff", 90);
    // A position in px counts as no position.
    try expectGradient(&h, "linear-gradient(#ff0000 0px, #0000ff 50px)", "#ff0000", "#0000ff", 180);
    try expectGradient(&h, "linear-gradient(to right, rgb(255, 0, 0) 0% 10%, #0000ff)", "#ff0000", "#0000ff", 90);
}

test "style: picture of a gradient with stop positions" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 220x220; ztk::style add {#f { background: linear-gradient(90deg, #ff0000 0%, #0000ff 100%) }}; frame .f -width 200 -height 200; place .f -x 0 -y 0");
    try h.update();
    const img = h.head.image(h.win).?;
    const at = struct {
        fn px(i: anytype, x: usize) [3]u8 {
            return i.pixels[(100 * i.width + x) * 4 ..][0..3].*;
        }
    }.px;
    const left = at(img, 3);
    const right = at(img, 196);
    try t.expect(left[0] > 200 and left[2] < 30);
    try t.expect(right[2] > 200 and right[0] < 30);
}

test "style: -highlightthickness 0 turns off the focus ring (#1493)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("text .a; text .b -highlightthickness 0; entry .c -highlightthickness 0; pack .a .b .c");
    for ([_][]const u8{ ".a", ".b", ".c" }) |p| {
        const script = try std.fmt.allocPrint(t.allocator, "focus -force {s}", .{p});
        defer t.allocator.free(script);
        _ = try h.eval(script);
        try h.update();
        const ring = styleOf(&h, p).outline_width > 0;
        try t.expectEqual(std.mem.eql(u8, p, ".a"), ring);
    }
}

test "style: digits of changing text get one width, and font-variant-numeric sets it (ztk#1938)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The widths of a label for each text, after a frame.
    _ = try h.eval(
        \\proc widths {w texts} {
        \\    set r {}
        \\    foreach s $texts { $w configure -text $s; update; lappend r [winfo reqwidth $w] }
        \\    return $r
        \\}
        \\proc same {l} { expr {[llength [lsort -unique $l]] == 1} }
        \\set nums {11.1% 47.3% 00.0%}
    );
    // A label that the script never changed keeps proportional digits.
    try t.expectEqualStrings("1", try h.eval("label .s -text 11.1%; label .z -text 00.0%; pack .s .z; update; expr {[winfo reqwidth .s] < [winfo reqwidth .z]}"));
    // A -text that changes after the first frame gets one width.
    try t.expectEqualStrings("1", try h.eval("label .a -text 0; pack .a; update; same [widths .a $nums]"));
    // So does the text of a -textvariable.
    try t.expectEqualStrings("1", try h.eval(
        \\set v 11.1%; ttk::label .b -textvariable v; pack .b; update
        \\set r {}
        \\foreach x $nums { set v $x; update; lappend r [winfo reqwidth .b] }
        \\same $r
    ));
    // The style turns it off, and on for any label.
    _ = try h.eval("ztk::style add {#c { font-variant-numeric: proportional-nums } #d { font-variant-numeric: tabular-nums } #e { font-variant-numeric: tabular-nums }}");
    try t.expectEqualStrings("0", try h.eval("label .c -text 0; pack .c; update; same [widths .c $nums]"));
    try t.expectEqualStrings("1", try h.eval("label .d -text 11.1%; label .e -text 00.0%; pack .d .e; update; expr {[winfo reqwidth .d] == [winfo reqwidth .e]}"));
    try t.expect(styleOf(&h, ".d").font.numeric == .tabular);
    _ = try h.eval("ttk::progressbar .p; pack .p; update");
    try t.expect(styleOf(&h, ".p").font.numeric == .tabular);
    try t.expect(styleOf(&h, ".s").font.numeric == .auto);
}

// ---- letter-spacing, line-height, and backdrop-filter (#755) ----

test "style: letter-spacing widens a label by the space after each character" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Label.a { padding: 0; border-width: 0; } Label.b { padding: 0; border-width: 0; letter-spacing: 3px; } Label.c { padding: 0; border-width: 0; letter-spacing: 0.5em; font-size: 10px; }}");
    _ = try h.eval("label .a -text Hello; label .b -text Hello; label .c -text Hello; ztk::class .a add a; ztk::class .b add b; ztk::class .c add c; pack .a .b .c; update");
    const a = try std.fmt.parseInt(i32, try h.eval("winfo reqwidth .a"), 10);
    const b = try std.fmt.parseInt(i32, try h.eval("winfo reqwidth .b"), 10);
    try std.testing.expectEqual(a + 5 * 3, b);
    try std.testing.expectEqual(@as(f32, 5), styleOf(&h, ".c").font.tracking);
    // The children inherit it.
    _ = try h.eval("ztk::style add {.sp { letter-spacing: 3px; }}; frame .f; ztk::class .f add sp; label .f.l -text x; pack .f .f.l; update");
    try std.testing.expectEqual(@as(f32, 3), styleOf(&h, ".f.l").font.tracking);
}

test "style: line-height sets the height of each line of a label" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Label { padding: 0; border-width: 0; font-size: 10px; } Label.n { line-height: 2; } Label.p { line-height: 30px; } Label.q { line-height: 150%; }}");
    _ = try h.eval("foreach w {n p q} { label .$w -text \"one\\ntwo\"; ztk::class .$w add $w; pack .$w }; update");
    try std.testing.expectEqualStrings("40", try h.eval("winfo reqheight .n"));
    try std.testing.expectEqualStrings("60", try h.eval("winfo reqheight .p"));
    try std.testing.expectEqualStrings("30", try h.eval("winfo reqheight .q"));
    // A factor stays a factor in a child with another font size.
    _ = try h.eval("ztk::style add {Frame.k { line-height: 2; } Frame.k > Label { font-size: 20px; }}; frame .k; ztk::class .k add k; label .k.l -text x; pack .k .k.l; update");
    try std.testing.expectEqualStrings("40", try h.eval("winfo reqheight .k.l"));
}

test "style: backdrop-filter blur is the popover material, with a note" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const d = try h.eval("set id [ztk::style add {Frame.glass { backdrop-filter: blur(12px); }}]; ztk::style diagnostics $id");
    try std.testing.expect(std.mem.indexOf(u8, d, "popover") != null);
    _ = try h.eval("frame .g; ztk::class .g add glass; pack .g; update");
    try std.testing.expectEqual(@import("../scene.zig").Material.popover, styleOf(&h, ".g").backdrop);
    try std.testing.expectEqualStrings("{1 {backdrop-filter: only blur() is supported}}", try h.eval("ztk::style diagnostics [ztk::style add {Frame { backdrop-filter: brightness(50%); }}]"));
    try std.testing.expectEqualStrings("", try h.eval("ztk::style diagnostics [ztk::style add {Frame { backdrop-filter: none; letter-spacing: normal; line-height: 1.4; }}]"));
}

test "style: border-style dashed, dotted, double, and none (#2435)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cases = [_][2][]const u8{
        // A dash of 3 widths, then a gap of 2 widths.
        .{ "dashed", "136 136 136 136 136 136 136 136 136 255 255 255 255 255 255 136" },
        .{ "dotted", "136 136 136 255 255 255 136 136 136 255 255 255 136 136 136 255" },
        // Two lines of one pixel: row 1 is the gap between them, and the
        // left side crosses it at x 0 and 2.
        .{ "double", "136 255 136 255 255 255 255 255 255 255 255 255 255 255 255 255" },
        .{ "none", "255 255 255 255 255 255 255 255 255 255 255 255 255 255 255 255" },
    };
    for (cases, 0..) |c, i| {
        var buf: [600]u8 = undefined;
        const s = try std.fmt.bufPrint(&buf,
            \\set id [ztk::style add {{Frame.d{d} {{ background: #ffffff; border-width: 3px; border-style: {s}; border-color: #888888; }}}}]
            \\frame .f{d} -width 200 -height 120; ztk::class .f{d} add d{d}; pack .f{d}; update
            \\set p [image create photo -data [ztk::snapshot .f{d}]]
            \\set row {{}}; for {{set x 0}} {{$x < 16}} {{incr x}} {{lappend row [lindex [$p get $x 1] 0]}}
            \\list [ztk::style diagnostics $id] $row
        , .{ i, c[0], i, i, i, i, i });
        var want: [200]u8 = undefined;
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&want, "{{}} {{{s}}}", .{c[1]}), try h.eval(s));
    }
}

test "style: a negative letter-spacing in percent of the font size" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Label { font-size: 20px } #a { letter-spacing: -10% } #b { letter-spacing: -2px }}");
    try t.expectEqualStrings("1 1", try h.eval("foreach w {.a .b .c} {label $w -text AAAAAAAA}; pack .a .b .c; update; list [expr {[winfo reqwidth .a] == [winfo reqwidth .b]}] [expr {[winfo reqwidth .a] < [winfo reqwidth .c]}]"));
}

test "style: a var() that expands past the limit is invalid" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each level repeats the level below it 10 times, also with no token
    // at the end, and with a fallback.
    _ = try h.eval(
        \\proc nest {first fb n} {
        \\  set css "--v0: $first;"
        \\  for {set i 1} {$i <= $n} {incr i} { append css "--v$i: [string repeat "var(--v[expr {$i-1}]$fb) " 10];" }
        \\  return $css
        \\}
        \\set a [ztk::style add "#a { [nest 1px {} 12] background-color: #010203; background-color: var(--v12) }"]
        \\ztk::style add "#b { [nest var(--none,) {} 12] background-color: #010203; background-color: var(--v12, #040506) }"
        \\ztk::style add "#c { [nest var(--none) {, 1px} 12] background-color: #010203; background-color: var(--v12) }"
        \\ztk::style add "#d { [nest 1px {} 3] --k: #0a0b0c; background-color: var(--k) }"
        \\foreach w {.a .b .c .d} {frame $w}
    );
    try expectBg(&h, ".a", "#010203");
    try expectBg(&h, ".b", "#010203");
    try expectBg(&h, ".c", "#010203");
    try expectBg(&h, ".d", "#0a0b0c");
    try t.expectEqualStrings("{1 {background-color: var() reads more than 65536 tokens}}", try h.eval("ztk::style diagnostics $a"));
}

test "style: a selector of many descendant combinators in a deep tree" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // With a search of each choice of ancestors, this is 24 over 12 steps
    // (2.7 million) for each selector and each widget.
    _ = try h.eval(
        \\ztk::style add "Nope [string repeat {* } 12]Label { color: #010203 }"
        \\ztk::style add "#f0 > #f1 Frame > * #f9 [string repeat {* } 10]Label { background-color: #040506 }"
        \\ztk::style add "#f0 > #f2 Frame Label { background-color: #070809 }"
        \\set p {}; for {set i 0} {$i < 24} {incr i} { append p .f$i; frame $p }
        \\label $p.l; update
    );
    try t.expectEqualStrings("#040506", try h.eval("$p.l cget -background"));
    const sel = @import("../css/select.zig");
    var s = try @import("../css/parse.zig").parse(t.allocator, "#f1 > #f2 > * * > Label {} #f1 #f3 > #f4 Label {} #f3 #f1 Label {} #f1 > #f3 Label {}");
    defer s.deinit();
    const l = h.app.find(try h.eval("set p $p.l")).?;
    for ([_]bool{ true, true, false, false }, s.rules) |want, r| try t.expectEqual(want, sel.matches(&r.selectors[0], l, null));
}

// The children got a new style only when the style of their parent changed. A
// class of the window that only changes a variable did nothing to its widgets.
test "style: a class of a parent changes its children, also when the parent stays the same" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\    :root { --size: 20px; }
        \\    :root.wide { --size: 60px; }
        \\    Label.a { font-size: var(--size); }
        \\    Label.b { font-size: 20px; }
        \\    :root.wide Label.b { font-size: 60px; }
        \\}
        \\frame .f; frame .f.g
        \\foreach c {a b} { label .f.g.$c -text Ay; ztk::class .f.g.$c add $c; pack .f.g.$c }
        \\pack .f.g; pack .f; update
        \\proc sizes {} { lmap c {a b} { expr {[winfo reqheight .f.g.$c] > 50} } }
    );
    try t.expectEqualStrings("0 0", try h.eval("sizes"));
    try t.expectEqualStrings("1 1", try h.eval("ztk::class . add wide; update; sizes"));
    try t.expectEqualStrings("0 0", try h.eval("ztk::class . remove wide; update; sizes"));
}

test "style: a state of a parent restyles its children only when a rule reaches them" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\    :root { --size: 20px; }
        \\    Frame.big:hover { --size: 60px; }
        \\    Frame.row:hover Label { font-size: 60px; }
        \\    Label { font-size: var(--size); }
        \\}
        \\foreach f {none row big} {
        \\    frame .$f; frame .$f.g; ztk::class .$f add $f
        \\    for {set i 0} {$i < 20} {incr i} { label .$f.g.$i -text Ay; pack .$f.g.$i }
        \\    pack .$f.g; pack .$f
        \\}
        \\update
        \\proc big f { expr {[winfo reqheight .$f.g.7] > 50} }
    );
    const state: @import("../widget.zig").Dirty = .{ .style = true, .measure = false, .layout = false, .paint = true };
    for ([_][]const u8{ ".none", ".row", ".big" }, [_]bool{ false, true, true }) |name, reaches| {
        for ([_]bool{ true, false }) |on| {
            const w = h.app.find(name).?;
            w.state.hover = on;
            w.invalidate(state);
            const before = h.app.styles.compute_calls;
            h.app.restyle();
            const n = h.app.styles.compute_calls - before;
            // The frame, the frame inside it, and the 20 labels.
            if (reaches) try t.expect(n >= 22) else try t.expectEqual(@as(u64, 1), n);
            try h.update();
            var buf: [32]u8 = undefined;
            const big = try h.eval(try std.fmt.bufPrint(&buf, "big {s}", .{name[1..]}));
            try t.expectEqualStrings(if (reaches and on) "1" else "0", big);
        }
    }
    // The window has a variable of its own, and it stays the same.
    const root = h.app.root.?;
    root.state.hover = true;
    root.invalidate(state);
    const before = h.app.styles.compute_calls;
    h.app.restyle();
    try t.expectEqual(before + 1, h.app.styles.compute_calls);
}

test "class: a class that changes nothing asks for no frame" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {.warn { background: #ff0000; }}; frame .f -width 40 -height 30; pack .f; ztk::class .f add warn; update");
    const before = h.app.frames;
    // An app that says the state again at each tick, as a clock does.
    _ = try h.eval("ztk::class .f add warn; ztk::class .f remove calm; ztk::class .f set warn; update");
    try t.expectEqual(before, h.app.frames);
    try t.expectEqualStrings("warn", try h.eval("ztk::class .f"));
    // A real change draws, in each of the three forms.
    _ = try h.eval("ztk::class .f remove warn; update");
    try t.expectEqual(before + 1, h.app.frames);
    _ = try h.eval("ztk::class .f add warn; update");
    try t.expectEqual(before + 2, h.app.frames);
    _ = try h.eval("ztk::class .f set; update");
    try t.expectEqual(before + 3, h.app.frames);
    _ = try h.eval("ztk::class .f set warn calm; update");
    try t.expectEqual(before + 4, h.app.frames);
    // The same names in another order are another list.
    _ = try h.eval("ztk::class .f set calm warn; update");
    try t.expectEqual(before + 5, h.app.frames);
    try t.expectEqualStrings("calm warn", try h.eval("ztk::class .f"));
}

test "style: ztk::style get gives a variable and a computed property (#624)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\    :root { --ink: #112233; --line: rgba(255, 0, 0, 0.5); --gap: 8px; --copy: var(--ink); --bad: var(--none); }
        \\    Frame.side { --ink: #445566; }
        \\    Frame.side Label { color: var(--ink); font-size: 20px; }
        \\    Frame.side { container: side / inline-size; aspect-ratio: 16 / 9; }
        \\    Label { font-size: 10px; border: 2px dashed var(--line); padding: 1px 2px 3px; border-radius: 50%; }
        \\    @media (prefers-color-scheme: dark) { :root { --ink: #aabbcc; } }
        \\}
        \\frame .f; ztk::class .f add side; label .f.l -text x; label .m -text y
    );
    const cases = [_][2][]const u8{
        .{ ". --ink", "#112233" },
        // The nearest ancestor with the variable, and the other values.
        .{ ".f.l --ink", "#445566" },
        .{ ".m --ink", "#112233" },
        .{ ".m --copy", "#112233" },
        .{ ".m --line", "#ff000080" },
        .{ ".m --gap", "8px" },
        .{ ".m --bad", "" },
        .{ ".m --no-such", "" },
        .{ ".f.l color", "#445566" },
        .{ ".f.l font-size", "20" },
        .{ ".m font-size", "10" },
        .{ ".m border", "2 dashed #ff000080" },
        .{ ".m BORDER-color", "#ff000080" },
        .{ ".m padding", "1 2 3 2" },
        .{ ".m padding-bottom", "3" },
        .{ ".m border-radius", "50% 50% 50% 50%" },
        .{ ".m display", "block" },
        .{ ".m transition", "none" },
        .{ ".f aspect-ratio", "16 / 9" },
        .{ ".f container", "side / inline-size" },
        .{ ".f container-type", "inline-size" },
        .{ ".m container-name", "none" },
        .{ ".m aspect-ratio", "auto" },
    };
    // The widgets have no geometry manager, and no `update` ran.
    for (cases) |c| {
        var buf: [80]u8 = undefined;
        try t.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, "ztk::style get {s}", .{c[0]})));
    }
    // An option of the widget wins, and a new class and a new scheme show with no `update`.
    try t.expectEqualStrings("#ff0000", try h.eval(".m configure -foreground red; ztk::style get .m color"));
    try t.expectEqualStrings("#112233", try h.eval("ztk::class .f remove side; ztk::style get .f.l --ink"));
    try t.expectEqualStrings("#aabbcc", try h.eval("ztk::style scheme dark; ztk::style get .f.l --copy"));
    // A canvas takes the color as it is.
    try t.expectEqualStrings("#ff000080", try h.eval("canvas .c; .c itemcget [.c create rectangle 0 0 9 9 -fill [ztk::style get .c --line]] -fill"));
    try t.expectEqualStrings("bad property \"colour\": must be a CSS property or a variable --name", try h.evalError("ztk::style get .m colour"));
    try t.expectEqualStrings("bad window path name \".zz\"", try h.evalError("ztk::style get .zz color"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::style get pathName property\"", try h.evalError("ztk::style get .m"));
}

test "style: each property of ztk::style get reads back as the same style (#624)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The value of the sheet, and the value that the command gives.
    const cases = [_][3][]const u8{
        .{ "background", "linear-gradient(90deg, #ff0000, #0000ff)", "linear-gradient(90deg, #ff0000 0%, #0000ff 100%)" },
        .{ "background", "linear-gradient(#ff0000, #00ff00 25%, #0000ff)", "linear-gradient(180deg, #ff0000 0%, #00ff00 25%, #0000ff 100%)" },
        .{ "border-style", "raised", "outset" },
        .{ "border-width", "1px 2px 3px 4px", "1 2 3 4" },
        .{ "corner-shape", "step 3px", "step 3" },
        .{ "padding", "10% 4px", "10% 4 10% 4" },
        .{ "margin", "4px -2px", "4 -2 4 -2" },
        .{ "font-family", "\"Press Start 2P\"", "Press Start 2P" },
        .{ "font-weight", "bold", "700" },
        .{ "font-style", "italic", "italic" },
        .{ "letter-spacing", "0.5px", "0.5" },
        .{ "line-height", "20px", "20" },
        .{ "opacity", "40%", "0.4" },
        .{ "translate", "3px 4px", "3 4" },
        .{ "scale", "1.5", "1.5 1.5" },
        .{ "rotate", "0.25turn", "90deg" },
        .{ "transform", "translate(3px, 4px) rotate(45deg)", "translate(3, 4) rotate(45deg)" },
        .{ "transform-origin", "left 5px", "0% 5" },
        .{ "box-shadow", "inset 0 1px 2px #00000040", "inset 0 1 2 0 #00000040" },
        .{ "outline", "2px solid #010203", "2 solid #010203" },
        .{ "text-align", "center", "center" },
        .{ "text-decoration", "line-through underline", "underline line-through" },
        .{ "width", "50%", "50%" },
        .{ "max-width", "none", "none" },
        .{ "min-height", "12px", "12" },
        .{ "display", "grid", "grid" },
        .{ "flex", "2", "2 1 0" },
        .{ "flex-flow", "column-reverse wrap", "column-reverse wrap" },
        .{ "justify-content", "space-between", "space-between" },
        .{ "gap", "4px 10%", "4 10%" },
        .{ "overflow", "auto hidden", "auto hidden" },
        .{ "grid-template-columns", "10px repeat(2, 1fr) minmax(20px, auto) fit-content(50%)", "10 1fr 1fr minmax(20, auto) fit-content(50%)" },
        .{ "grid-column", "2 / span 3", "2 / span 3" },
        .{ "grid-auto-flow", "column dense", "column dense" },
        .{ "transition", "color 120ms linear", "color 120ms linear" },
        .{ "backdrop-filter", "blur(4px)", "blur(4px)" },
    };
    _ = try h.eval("frame .f; label .f.l -text x");
    for (cases) |c| {
        var buf: [400]u8 = undefined;
        const got = try h.eval(try std.fmt.bufPrint(&buf, "set id [ztk::style add {{#l {{ {s}: {s} }}}}]; set v [ztk::style get .f.l {s}]; ztk::style remove $id; set v", .{ c[0], c[1], c[0] }));
        try t.expectEqualStrings(c[2], got);
    }
}
