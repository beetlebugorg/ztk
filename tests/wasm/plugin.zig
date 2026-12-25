//! The module of the tests of `run -interface` (src/tests/wasmapp.zig): a panel
//! that shows a value of the host program, as a plugin does. The host gives the
//! interface `boat`, and it runs the module in the sandbox of a child app.
//!
//!   zig build-exe tests/wasm/plugin.zig -target wasm32-freestanding \
//!     -fno-entry -rdynamic -O ReleaseSmall -femit-bin=tests/wasm/plugin.wasm
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

extern "tk" fn root() i32;
extern "tk" fn label(parent: i32) i32;
extern "tk" fn button(parent: i32) i32;
extern "tk" fn set_str(w: i32, o: i32, ptr: [*]const u8, len: u32) void;
extern "tk" fn set_id(w: i32, ptr: [*]const u8, len: u32) void;
extern "tk" fn on_command(w: i32, cb: i32) void;
extern "tk" fn pack(w: i32, side: i32, fill: i32, expand: i32, padx: i32, pady: i32) void;

extern "boat" fn value(path: [*]const u8, len: u32) f64;
extern "boat" fn health_of(path: [*]const u8, len: u32) i32;
extern "boat" fn ship_name(mmsi: f64, out: [*]u8, cap: u32) i32;
extern "boat" fn ships(out: [*]f64, cap: u32) i32;
extern "boat" fn watch(paths: [*]const u8, len: u32, cb: i32) i32;
extern "boat" fn send(data: [*]const u8, len: u32) i32;
extern "boat" fn last_error(out: [*]u8, cap: u32) i32;

const text_opt = 0;
const speed = "speed";
var show: i32 = 0;
var buf: [64]u8 = undefined;

fn say(s: []const u8) void {
    set_str(show, text_opt, s.ptr, @intCast(s.len));
}

export fn app_init() void {
    show = label(root());
    set_id(show, "show", 4);
    pack(show, 0, 0, 0, 0, 0);
    // One button for each thing that a press does. The callback is its number.
    for ([_][]const u8{ "spin", "ship", "wrong" }, 2..) |name, cb| {
        const b = button(root());
        set_id(b, name.ptr, @intCast(name.len));
        set_str(b, text_opt, name.ptr, @intCast(name.len));
        on_command(b, @intCast(cb));
        pack(b, 0, 0, 0, 0, 0);
    }
    // One word of a list: its length and its bytes.
    const list = [_]u8{ speed.len, 0, 0, 0 } ++ speed.*;
    _ = watch(&list, list.len, 1);
}

/// The part with no window, for `ztk::wasm::worker`. Its event is 5.
export fn work_init() void {
    if (root() != 0) return;
    const list = [_]u8{ speed.len, 0, 0, 0 } ++ speed.*;
    _ = watch(&list, list.len, 5);
}

export fn app_event(cb: i32) void {
    switch (cb) {
        1 => {
            buf[0] = '0' + @as(u8, @intFromFloat(value(speed, speed.len)));
            buf[1] = if (health_of(speed, speed.len) == 1) '!' else '.';
            say(buf[0..2]);
        },
        2 => while (true) {
            // An access that the compiler keeps, so the loop has no end.
            @as(*volatile u8, &buf[0]).* +%= 1;
        },
        3 => {
            var list: [4]f64 = undefined;
            const n = ships(&list, list.len);
            say(buf[0..@intCast(ship_name(list[@intCast(n - 1)], &buf, buf.len))]);
        },
        5 => _ = ship_name(value(speed, speed.len) + 1, &buf, buf.len),
        else => {
            // Two bytes that are no text, and the reason of the error.
            _ = send(&.{ 0xff, 0 }, 2);
            const none = value("nothing", 7);
            if (none == none) return say("a number");
            say(buf[0..@intCast(last_error(&buf, buf.len))]);
        },
    }
}
