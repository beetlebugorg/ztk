//! Tests of `ztk::webview` on the headless backend: the grant, the
//! placeholder, the commands of `bind` and `on`, and the errors that need
//! no engine. tests/webview.sh runs the contract with WebKitGTK or WebView2.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "webview: no grant is an error with a code" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("ztk::webview: the web view needs a grant of the embedder (ztk --allow webview)", try h.evalError("ztk::webview .w"));
    try t.expectEqualStrings("ZTK WEBVIEW GRANT", try h.eval("set errorCode"));
    try t.expectEqualStrings("", try h.eval("winfo exists .w; info commands .w"));
}

test "webview: the placeholder of the headless backend" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.webview_allowed = true;
    _ = try h.eval("ztk::webview .w -url https://example.org/ -width 200 -height 120; pack .w; update");
    try t.expectEqualStrings("none", try h.eval(".w engine"));
    try t.expectEqualStrings("https://example.org/", try h.eval(".w url"));
    try t.expectEqualStrings("Webview 200 120", try h.eval("list [winfo class .w] [winfo width .w] [winfo height .w]"));
    _ = try h.eval(".w load https://example.com/a");
    try t.expectEqualStrings("https://example.com/a", try h.eval(".w url"));
    _ = try h.eval(".w html {<p>x</p>} https://example.com/base/");
    try t.expectEqualStrings("https://example.com/base/", try h.eval(".w url"));
    try t.expectEqualStrings("ztk::webview: the placeholder runs no JavaScript", try h.evalError(".w eval 1"));
    try t.expectEqualStrings("ZTK WEBVIEW NOENGINE", try h.eval("set errorCode"));
    try t.expectEqualStrings("ZTK WEBVIEW NOENGINE", try h.eval("catch {.w call app.f 1} m o; dict get $o -errorcode"));
    // The commands of the page stay with the widget.
    _ = try h.eval(".w bind add {expr}; .w on tick {puts}");
    try t.expectEqualStrings("expr", try h.eval(".w bind add"));
    try t.expectEqualStrings("puts", try h.eval(".w on tick"));
    _ = try h.eval(".w bind add {}");
    try t.expectEqualStrings("", try h.eval(".w bind add"));
    try t.expectEqualStrings("ztk::webview: bad JSON text \"{x}\" (ZTK WEBVIEW JSON)", try h.eval("catch {.w emit -json e {{x}} } m o; string cat $m { (} [dict get $o -errorcode] {)}"));
    try t.expectStringStartsWith(try h.evalError(".w nope"), "bad option \"nope\": must be");
    _ = try h.eval("destroy .w");
}

extern "kernel32" fn SetEnvironmentVariableA(name: [*:0]const u8, value: ?[*:0]const u8) callconv(.winapi) i32;

fn noRuntime(_: *[1024]u16) ?[*:0]const u16 {
    return null;
}

test "webview: with no WebView2 Runtime the create is an error, and the placeholder still works" {
    const webview2 = @import("../webview/webview2.zig");
    if (comptime !webview2.supported) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.webview_allowed = true;
    webview2.reset();
    defer webview2.reset();
    webview2.find = noRuntime;
    // ZTK_WEBVIEW_ENGINE=1 opens the engine on the headless backend.
    _ = SetEnvironmentVariableA("ZTK_WEBVIEW_ENGINE", "1");
    try t.expectEqualStrings("ztk::webview: no web view on this system (install the WebView2 Runtime)", try h.evalError("ztk::webview .w"));
    try t.expectEqualStrings("ZTK WEBVIEW UNAVAILABLE", try h.eval("set errorCode"));
    try t.expectEqualStrings("0", try h.eval("winfo exists .w"));
    // With no engine asked for, the widget is the placeholder.
    _ = SetEnvironmentVariableA("ZTK_WEBVIEW_ENGINE", null);
    _ = try h.eval("ztk::webview .w -url https://example.org/; pack .w; update");
    try t.expectEqualStrings("none https://example.org/", try h.eval("list [.w engine] [.w url]"));
    try t.expectEqualStrings("ZTK WEBVIEW NOENGINE", try h.eval("catch {.w eval 1} m o; dict get $o -errorcode"));
    _ = try h.eval("destroy .w");
}

test "webview: -engine chromium needs its own grant, and a bad engine is an error (ztk#1871)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.webview_allowed = true;
    try t.expectEqualStrings("ztk::webview: bad engine \"blink\": must be system, chromium, or webkit", try h.evalError("ztk::webview .bad -engine blink"));
    try t.expectEqualStrings("ZTK WEBVIEW ENGINE", try h.eval("set errorCode"));
    _ = try h.eval("ztk::webview .w -engine chromium");
    try t.expectEqualStrings("chromium", try h.eval(".w cget -engine"));
    try t.expectEqualStrings("the Chromium engine needs a grant of the embedder (ztk --allow chromium)", try h.eval(".w engine -reason"));
    _ = try h.eval("ztk::webview .s");
    try t.expectEqualStrings("", try h.eval(".s engine -reason"));
    try t.expectEqualStrings("none", try h.eval(".s engine"));
    try t.expectStringStartsWith(try h.evalError(".s engine x"), "wrong # args: should be \".s engine ?-reason?\"");
    // `-engine webkit` is the web view of the system where that is
    // WebKit, and falls back to it elsewhere (ztk#2033).
    _ = try h.eval("ztk::webview .k -engine webkit");
    try t.expectEqualStrings("webkit", try h.eval(".k cget -engine"));
    try t.expectEqualStrings(if (@import("../webview/engines.zig").system_is_webkit) "" else "WebKit is not the web view of this platform", try h.eval(".k engine -reason"));
}
