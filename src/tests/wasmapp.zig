//! Tests of `ztk::wasm::run`: a WebAssembly module with the interface
//! `tk` runs as an app, its widgets are widgets of Tk, and an event of a
//! widget calls the module. A module that imports a family of the device
//! APIs gets it with the capability of the app, and its readings call
//! app_event.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "wasm app: the hello module makes its widgets and answers a click" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The module is a file: the test reads it from the folder of the repository.
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setRoot(&h.it, ".");
    try t.expectEqualStrings("wrong # args: should be \"ztk::wasm::run ?-in frame? ?-compute units? ?-interface {wit prefix}? ?-sandbox boolean? file|-data bytes\"", try h.evalError("ztk::wasm::run"));
    _ = try h.eval("ztk::wasm::run tests/wasm/hello.wasm; update");
    // The module made a label, an entry, and a button, with the names of set-id.
    try t.expectEqualStrings("Label Entry Button", try h.eval("list [winfo class [ztk::wasm::widget msg]] [winfo class [ztk::wasm::widget name]] [winfo class [ztk::wasm::widget greet]]"));
    try t.expectEqualStrings("Type a name.", try h.eval("[ztk::wasm::widget msg] cget -text"));
    try t.expectEqualStrings("Hello from Go", try h.eval("wm title ."));
    // A click of the button calls the module, which reads the entry and
    // writes the label.
    _ = try h.eval("[ztk::wasm::widget name] insert end Tk; [ztk::wasm::widget greet] invoke; update");
    try t.expectEqualStrings("Hello, Tk, from Go!", try h.eval("[ztk::wasm::widget msg] cget -text"));
    try t.expectEqualStrings("", h.err.items);
}

test "wasm app: two apps in one window, each in its frame (ztk#759)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setRoot(&h.it, ".");
    _ = try h.eval("frame .a; frame .b; pack .a .b; ztk::wasm::run -in .a tests/wasm/hello.wasm; ztk::wasm::run -in .b -compute 100000000 tests/wasm/hello.wasm; update");
    // Each app has its widgets in its frame, with its own handles and names.
    try t.expectEqualStrings(".a.w2 .b.w2", try h.eval("list [ztk::wasm::widget -in .a msg] [ztk::wasm::widget -in .b msg]"));
    try t.expectEqualStrings("Hello from Go", try h.eval("wm title ."));
    // A click in one app changes only its own label.
    _ = try h.eval("[ztk::wasm::widget -in .a name] insert end A; [ztk::wasm::widget -in .b name] insert end B; [ztk::wasm::widget -in .b greet] invoke; update");
    try t.expectEqualStrings("Type a name.|Hello, B, from Go!", try h.eval("return [[ztk::wasm::widget -in .a msg] cget -text]|[[ztk::wasm::widget -in .b msg] cget -text]"));
    _ = try h.eval("[ztk::wasm::widget -in .a greet] invoke; update");
    try t.expectEqualStrings("Hello, A, from Go!|Hello, B, from Go!", try h.eval("return [[ztk::wasm::widget -in .a msg] cget -text]|[[ztk::wasm::widget -in .b msg] cget -text]"));
    // The errors of the options and of a frame.
    try t.expectEqualStrings("\".a\" has a WebAssembly app", try h.evalError("ztk::wasm::run -in .a tests/wasm/hello.wasm"));
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::wasm::run -in .nope tests/wasm/hello.wasm"));
    try t.expectEqualStrings("no WebAssembly app in \".nope\"", try h.evalError("ztk::wasm::widget -in .nope msg"));
    try t.expectEqualStrings("bad option \"-x\": must be -in, -compute, -data, -interface, or -sandbox", try h.evalError("ztk::wasm::run -x 1 tests/wasm/hello.wasm"));
    try t.expectEqualStrings("expected a positive count of compute units but got \"0\"", try h.evalError("ztk::wasm::run -in .b -compute 0 tests/wasm/hello.wasm"));
    // A frame that goes away frees its path for a new app.
    _ = try h.eval("destroy .b; update; frame .b; pack .b; ztk::wasm::run -in .b tests/wasm/hello.wasm; update");
    try t.expectEqualStrings("Type a name.", try h.eval("[ztk::wasm::widget -in .b msg] cget -text"));
    // The first app of the window stays the app of `.`.
    _ = try h.eval("frame .c; pack .c; ztk::wasm::run tests/wasm/hello.wasm; update");
    try t.expectEqualStrings("Label", try h.eval("winfo class [ztk::wasm::widget msg]"));
}

test "wasm app: a module of a URL runs with no capability and without the host commands" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const wasmapp = @import("../wasmapp.zig");
    // The runner gives the bytes of the download. The interpreter of the
    // test has no capability, as the runner gives none for a URL.
    const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, "tests/wasm/hello.wasm", t.allocator, .limited(1 << 20));
    defer t.allocator.free(bytes);
    wasmapp.remote = bytes;
    defer wasmapp.remote = null;
    // ztcl turns clock on in a new interpreter (ztcl#2556); the runner
    // turns it off for a URL, as here.
    try h.it.deny(@backingInt(ztcl.interp.Capability.clock));
    try t.expectEqual(@as(u64, 0), h.it.capabilities);
    _ = try h.eval("ztk::wasm::run -remote; update");
    // The app works: the click reads the entry and writes the label.
    _ = try h.eval("[ztk::wasm::widget name] insert end Tk; [ztk::wasm::widget greet] invoke; update");
    try t.expectEqualStrings("Hello, Tk, from Go!", try h.eval("[ztk::wasm::widget msg] cget -text"));
    // No command that reaches outside the window is left, for the import
    // `call` and for a script of a widget.
    try t.expectEqualStrings("", try h.eval(
        \\set left {}
        \\foreach c {send interp package zipfs source open file exec socket glob cd pwd encoding clock
        \\    tk_getOpenFile tk_getSaveFile tk_chooseDirectory
        \\    ztk::hotkey ztk::tray ztk::recent ztk::taskbar ztk::dnd ztk::toast ztk::terminal ztk::webview
        \\    ztk::inject ztk::snapshot ztk::debug} {
        \\    if {[llength [info commands $c]]} { lappend left $c }
        \\}
        \\set left
    ));
    try t.expectEqualStrings("", try h.eval("concat [info commands ::ztk::mac::*] [info commands ::ztk::win::*]"));
    // The commands that keep data of the host, the helpers of the shared
    // display, and the folders of the host are gone too.
    try t.expectEqualStrings("", try h.eval(
        \\set left {}
        \\foreach c {ztk::game ztk::documents ztk::document ztk::get ztk::shortcut ztk::share::sheet
        \\    ztk::priv::display ztk::priv::spell ztk::priv::get_ci ztk::priv::documents_argv} {
        \\    if {[llength [info commands $c]]} { lappend left $c }
        \\}
        \\set left
    ));
    try t.expectEqualStrings("", try h.eval("tk appdata"));
    try t.expectEqualStrings("", try h.eval("tk documents"));
    // The widgets work with the helpers that stay.
    try t.expectEqualStrings("ok", try h.eval("ttk::combobox .c -values {a b}; entry .e; listbox .l; scale .s; destroy .c .e .l .s; set _ ok"));
    try t.expectEqualStrings("invalid command name \"interp\"", try h.evalError("ztk::wasm::tk::call {interp create}"));
    // The clipboard is the store of the app, and the memory has a limit.
    try t.expect(h.app.sandboxed);
    _ = try h.eval("clipboard clear; clipboard append secret");
    try t.expectEqualStrings("secret", try h.eval("clipboard get"));
    try t.expect(h.it.mem_limit <= wasmapp.remote_mem_limit);
    try t.expectEqualStrings("", h.err.items);
}

test "wasm app: the sandbox in a program with each right has none, and these commands only" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const C = ztcl.interp.Capability;
    try h.it.allow(@backingInt(C.interp) | @backingInt(C.file) | @backingInt(C.channels) | @backingInt(C.exec) | @backingInt(C.socket) | @backingInt(C.env));
    _ = try h.eval(
        \\set ::env(SECRET) 1
        \\frame .f -container 1; pack .f; update
        \\interp create p
        \\p eval [list set argv [list -use [winfo id .f]]]
        \\load {} Tk p
        \\p eval {catch {ztk::wasm::run -sandbox 1 -data x}}
    );
    // A new command fails this test until somebody looks at what it reaches.
    _ = try h.eval(
        \\set known {
        \\    . after append apply array bell bgerror binary bind bindtags break button canvas
        \\    case catch checkbutton clipboard clock concat continue coroutine destroy dict entry
        \\    error eval event exit expr flex focus font for foreach format frame global grab grid
        \\    if image incr info join label labelframe lappend lassign lindex linsert list listbox
        \\    llength lmap lower lrange lrepeat lreplace lreverse lsearch lset lsort menu
        \\    menubutton message namespace noise3 option pack panedwindow place proc puts
        \\    radiobutton raise regexp regsub rename return scale scan scrollbar selection set
        \\    spinbox split string subst switch tailcall tcl_endOfWord tcl_startOfNextWord
        \\    tcl_startOfPreviousWord tcl_wordBreakAfter tcl_wordBreakBefore text throw time
        \\    timerate tk tk_bisque tk_focusFollowsMouse tk_focusNext tk_focusPrev tk_optionMenu
        \\    tk_popup tk_setPalette tk_textCopy tk_textCut tk_textPaste trace try unknown unset
        \\    update uplevel upvar variable while winfo wm yield yieldto zlib
        \\}
    );
    try t.expectEqualStrings("", try h.eval("lmap c [p eval {info commands}] { if {$c in $known} continue; set c }"));
    try t.expectEqualStrings("0", try h.eval("p eval {info exists ::env}"));
    // The environment of the program is as it was.
    try t.expectEqualStrings("1", try h.eval("set ::env(SECRET)"));
    // With no right to read files an image has none either.
    try t.expectEqualStrings("1", try h.eval("p eval {catch {image create photo -file tests/wasm/plugin.wasm}}"));
}

test "wasm app: run -remote with no module of a URL is an error" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("ztk::wasm::run -remote: the program has no module of a URL", try h.evalError("ztk::wasm::run -remote"));
}

test "wasm app: the native module of a desktop gives none, and each view is an error" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setRoot(&h.it, ".");
    // The module asks the platform and makes no view on a desktop.
    _ = try h.eval("ztk::wasm::run tests/wasm/native.wasm; update");
    try t.expectEqualStrings("", h.err.items);
    try t.expectEqualStrings("none 0 0", try h.eval("list [ztk::wasm::native::platform] [ztk::wasm::native::glue::platform] [ztk::wasm::native::has screen]"));
    try t.expectEqualStrings("no native screens on this platform", try h.evalError("ztk::wasm::native::screen Plants"));
    try t.expectEqualStrings("no native screens on this platform", try h.evalError("ztk::wasm::native::alert Saved {} 0"));
    // The glue keeps the message of a failed call for last-error.
    try t.expectEqualStrings("0", try h.eval("ztk::wasm::native::glue::navigation 1"));
    try t.expectEqualStrings("no native screens on this platform", try h.eval("ztk::wasm::native::last_error"));
    _ = try h.eval("ztk::wasm::native::glue::has 0");
    try t.expectEqualStrings("", try h.eval("ztk::wasm::native::last_error"));
}

test "wasm app: the native module drives the fake views of iOS" {
    var h: Harness = undefined;
    try h.initNative("ios");
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setRoot(&h.it, ".");
    const log = &h.head.native.?.log;
    _ = try h.eval("ztk::wasm::run tests/wasm/native.wasm; update");
    try t.expectEqualStrings("ios 1 1", try h.eval("list [ztk::wasm::native::platform] [ztk::wasm::native::glue::platform] [ztk::wasm::native::has tk_screen]"));
    // app_init: a list screen in a navigation stack over the Tk window.
    try t.expectEqualStrings(
        \\new list insetGrouped
        \\set 1 title Plants
        \\new navigation 1
        \\root 2
        \\
    , log.items);
    // A reload asks the module for the rows and the cells.
    log.clearRetainingCapacity();
    _ = try h.eval("[ztk::wasm::view plants] reload");
    try t.expectEqualStrings(
        \\reload 1
        \\cell 1 text Basil
        \\cell 1 accessory disclosure
        \\cell 1 text Fern
        \\cell 1 accessory disclosure
        \\cell 1 text Mint
        \\cell 1 accessory disclosure
        \\
    , log.items);
    // A tap on the row Fern pushes its screen.
    log.clearRetainingCapacity();
    _ = try h.eval("[ztk::wasm::view plants] invoke 0 1; update");
    try t.expectEqualStrings(
        \\select 1 0 1
        \\new screen
        \\set 3 title Fern
        \\new label
        \\get 4 text
        \\add 3 4
        \\set 4 text Water this plant each day
        \\new switch
        \\get 5 on
        \\add 3 5
        \\new button
        \\get 6 text
        \\add 3 6
        \\set 6 text Save
        \\push 2 3
        \\
    , log.items);
    // The switch turns on, and Save reads it and shows an alert.
    log.clearRetainingCapacity();
    _ = try h.eval("[ztk::wasm::view water] invoke; update; [ztk::wasm::view save] invoke; update");
    try t.expectEqualStrings(
        \\send 5 quiet
        \\send 6 quiet
        \\get 5 on
        \\new alert alert Saved Water each day.
        \\button 7 OK default
        \\present 7
        \\
    , log.items);
    // A tap on OK runs the module, which pops the screen. Then the alert
    // is free, and the stack frees the screen with its views.
    log.clearRetainingCapacity();
    _ = try h.eval("[lindex [info class instances ztk::ios::Alert] 0] invoke 0; update");
    try t.expectEqualStrings(
        \\press 7 0
        \\pop 2
        \\destroy 7
        \\destroy 4
        \\destroy 5
        \\destroy 6
        \\destroy 3
        \\
    , log.items);
    try t.expectEqualStrings("no view with the handle 7", try h.evalError("ztk::wasm::native::O 7"));
    try t.expectEqualStrings("", h.err.items);
}

test "wasm app: a question of a list while the module runs gets the default, and a reload after" {
    var h: Harness = undefined;
    try h.initNative("ios");
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setRoot(&h.it, ".");
    _ = try h.eval("ztk::wasm::run tests/wasm/native.wasm; update");
    const log = &h.head.native.?.log;
    log.clearRetainingCapacity();
    // depth 1 is a call of the module in progress.
    try t.expectEqualStrings("0", try h.eval("incr ::ztk::wasm::depth; set r [ztk::ios::_query 1 rows 0]; incr ::ztk::wasm::depth -1; set r"));
    try t.expectEqualStrings("3", try h.eval("ztk::ios::_query 1 rows 0"));
    _ = try h.eval("ztk::wasm::native::Flush");
    try t.expect(std.mem.startsWith(u8, log.items, "reload 1\ncell 1 text Basil\n"));
}

test "wasm app: the native module on Android has the photo picker and no Tk screen" {
    var h: Harness = undefined;
    try h.initNative("android");
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setRoot(&h.it, ".");
    _ = try h.eval("ztk::wasm::run tests/wasm/native.wasm; update");
    try t.expectEqualStrings("android 2", try h.eval("list [ztk::wasm::native::platform] [ztk::wasm::native::glue::platform]"));
    try t.expectEqualStrings("0 1 1 1", try h.eval("lmap k {tk_screen photos list switch} {ztk::wasm::native::has $k}"));
    try t.expectEqualStrings("android has no view of the kind tk-screen", try h.evalError("ztk::wasm::native::tk_screen T"));
    // The picker of Android (#559) is a view of the module, as on iOS.
    try t.expect((try h.eval("ztk::wasm::native::photos 1 images png 9")).len > 0);
    // The classes of ztk::android make the views of the module.
    try t.expectEqualStrings("1", try h.eval("info object isa typeof [ztk::wasm::view plants] ztk::android::ListScreen"));
    try t.expectEqualStrings("", h.err.items);
}

test "wasm app: a module gets the device APIs of the app, and their events" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const Cap = ztcl.interp.Capability;
    try h.it.allow(@backingInt(Cap.file) | @backingInt(Cap.channels) | @backingInt(Cap.device) | @backingInt(Cap.location));
    try ztcl.fsroot.setRoot(&h.it, ".");
    h.it.hosts.device = ztcl.device_fake.host;
    // The loop of ztcl serves the readings, and it needs a clock, as the
    // runner and the apps of ztk give.
    const clock = struct {
        fn now(_: ?*anyopaque) i64 {
            return 0;
        }
        fn sleep(_: ?*anyopaque, _: i64) void {}
    };
    h.it.hosts.event = .{ .now = clock.now, .sleep = clock.sleep };
    // app_init watches the battery (three readings) and asks for one
    // position: four events reach app_event.
    _ = try h.eval("ztk::wasm::run tests/wasm/device.wasm; update");
    try t.expectEqualStrings("4 82.0 42.3314", try h.eval("set w $ztk::wasm::inst; list [ztcl::wasm call $w count] [ztcl::wasm call $w last_level] [ztcl::wasm call $w last_lat]"));
    try t.expectEqualStrings("", h.err.items);
}

test "wasm app: the log of a module prints no control character" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const wasmapp = @import("../wasmapp.zig");
    const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, "tests/wasm/hello.wasm", t.allocator, .limited(1 << 20));
    defer t.allocator.free(bytes);
    wasmapp.remote = bytes;
    defer wasmapp.remote = null;
    _ = try h.eval("ztk::wasm::run -remote; update");
    try t.expectEqualStrings("a\\x1b]52;c;eA==\\x07b\tc\\x9b", try h.eval("ztk::wasm::tk::visible \"a\\x1b\\]52;c;eA==\\x07b\\tc\\u009b\""));
}

/// The interface that the host of the test gives, and the program around it.
const boat =
    \\set wit {
    \\    package test:boat;
    \\    // A comment with "x: func" in it is no function.
    \\    interface boat {
    \\        type callback = s32;
    \\        enum health { good, old, none }
    \\        value: func(path: string) -> f64;
    \\        health-of: func(path: string) -> health;
    \\        ships: func() -> list<f64>;
    \\        ship-name: func(mmsi: f64) -> string;
    \\        watch: func(paths: list<string>, c: callback) -> s32;
    \\        send: func(data: list<u8>) -> bool;
    \\        last-error: func() -> string;
    \\    }
    \\}
    \\proc Boat {plugin what args} {
    \\    lappend ::asked $what $args
    \\    switch -- $what {
    \\        value     { if {$args ne "speed"} { error "no value \"$args\"" }; return 7 }
    \\        health-of { return old }
    \\        ships     { return {11 22} }
    \\        ship-name { return "Mir\u00f3 [expr {int($args)}]" }
    \\        watch     { set ::watching [lindex $args 1]; return 1 }
    \\        send      { return [string equal $args \xff\x00] }
    \\    }
    \\}
    \\set asked {}
    \\frame .f -container 1 -width 200 -height 200; pack .f; update
    \\interp create p
    \\p eval [list set argv [list -use [winfo id .f]]]
    \\load {} Tk p
    \\interp alias p boat {} Boat first
    \\p eval [list ztk::wasm::run -sandbox 1 -compute 1000000 -interface [list $wit boat] -data $module]
    \\update
;

test "wasm app: a plugin in the sandbox of a guest, with an interface of the host" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, "tests/wasm/plugin.wasm", t.allocator, .limited(1 << 20));
    defer t.allocator.free(bytes);
    _ = try h.it.callWords(&.{ .{ .str = "set" }, .{ .str = "module" }, .{ .str = try ztcl.more.fromBytes(&h.it, bytes) } });
    _ = try h.eval(boat);
    try t.expectEqualStrings("watch {speed 1}", try h.eval("set asked"));
    // An event of the host: the plugin reads a number and a case of an enum.
    _ = try h.eval("p eval [list ztk::wasm::event $watching]; update");
    try t.expectEqualStrings("7!", try h.eval("p eval {[ztk::wasm::widget show] cget -text}"));
    // A list of numbers and a text, by a press of its button.
    _ = try h.eval("p eval {[ztk::wasm::widget ship] invoke}; update");
    try t.expectEqualStrings("Mir\u{f3} 22", try h.eval("p eval {[ztk::wasm::widget show] cget -text}"));
    try t.expectEqualStrings("", h.err.items);
    // A function that fails gives NaN, and last-error gives the reason.
    _ = try h.eval("set asked {}; p eval {[ztk::wasm::widget wrong] invoke}; update");
    try t.expectEqualStrings("no value \"nothing\"", try h.eval("p eval {[ztk::wasm::widget show] cget -text}"));
    try t.expectEqualStrings("1", try h.eval("string equal [lindex $asked 1] \\xff\\x00"));
    // A loop with no end stops at the limit of one call, and the plugin goes on.
    _ = try h.eval("catch {p eval {[ztk::wasm::widget spin] invoke}}; p eval {[ztk::wasm::widget ship] invoke}; update");
    try t.expectEqualStrings("Mir\u{f3} 22", try h.eval("p eval {[ztk::wasm::widget show] cget -text}"));
    // The plugin has its window and the interface, and nothing else of the program.
    try t.expectEqualStrings("", try h.eval("p eval {concat [info commands interp] [info commands open] [info commands exec] [info commands ztcl::fs]}"));
    try t.expectEqualStrings("1", try h.eval("winfo exists .f"));
}

test "wasm app: a module in a thread, with an interface of the host and no window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.allow(@backingInt(ztcl.interp.Capability.thread) | @backingInt(ztcl.interp.Capability.channels));
    const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, "tests/wasm/plugin.wasm", t.allocator, .limited(1 << 20));
    defer t.allocator.free(bytes);
    _ = try h.it.callWords(&.{ .{ .str = "set" }, .{ .str = "module" }, .{ .str = try ztcl.more.fromBytes(&h.it, bytes) } });
    _ = try h.eval(boat);
    _ = try h.eval(
        \\set asked {}
        \\set worker [thread::create "[ztk::wasm::worker]
        \\    proc Boat args { thread::send [list [thread::id]] \[list Boat second {*}\$args\] }
        \\    thread::wait"]
        \\thread::send $worker [list ztk::wasm::run -start work_init -compute 1000000 -interface [list $wit Boat] -data $module]
    );
    // `root` of the module `tk` failed, so the part went on.
    try t.expectEqualStrings("watch {speed 5}", try h.eval("set asked"));
    _ = try h.eval("set asked {}; thread::send $worker [list ztk::wasm::event $watching]");
    try t.expectEqualStrings("value speed ship-name 8.0", try h.eval("set asked"));
    // A loop with no end stops at the limit, and the part goes on.
    try t.expectEqualStrings("wasm trap: compute limit reached", try h.evalError("thread::send $worker {ztk::wasm::event 2}"));
    _ = try h.eval("set asked {}; thread::send $worker {ztk::wasm::event 5}");
    try t.expectEqualStrings("value speed ship-name 8.0", try h.eval("set asked"));
    try t.expectEqualStrings("bad option \"-in\": must be -compute, -data, -interface, or -start", try h.evalError("thread::send $worker {ztk::wasm::run -in .f}"));
    _ = try h.eval("thread::release -wait $worker");
}

test "wasm app: the errors of -interface, -data, and -sandbox" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("expected the text of a WIT file and a command prefix for -interface", try h.evalError("ztk::wasm::run -interface x -data y"));
    try t.expectEqualStrings("expected boolean value but got \"maybe\"", try h.evalError("ztk::wasm::run -sandbox maybe -data y"));
    try t.expect(std.mem.startsWith(u8, try h.evalError("frame .f; ztk::wasm::run -in .f -sandbox 1 -data y"), "-sandbox is for the whole interpreter"));
    // The first call read the host scripts, so the parser is there.
    _ = try h.eval("catch {ztk::wasm::run -data y}");
    try t.expectEqualStrings("the WIT text has no interface", try h.evalError("ztk::wasm::wit::define {package a:b;} x"));
    try t.expectEqualStrings("ztk has no type \"u64\" for an interface", try h.evalError("ztk::wasm::wit::define {interface a { b: func(c: u64); }} x"));
    try t.expectEqualStrings("a function of the interface a has a form that ztk does not read", try h.evalError("ztk::wasm::wit::define {interface a { b: func(c: list<list<f64>>) -> tuple<f64, f64>; }} x"));
}
