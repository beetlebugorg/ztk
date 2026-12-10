//! The module of the test of the device APIs in a ztk app
//! (src/tests/wasmapp.zig): app_init watches the battery and asks for one
//! position, and app_event keeps the count of the events and the last
//! level and latitude, which the test reads with `ztcl::wasm call`.
//!
//!   zig build-exe tests/wasm/device.zig -target wasm32-freestanding \
//!     -fno-entry -rdynamic -O ReleaseSmall -femit-bin=tests/wasm/device.wasm
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

extern "info" fn watch(what: i32, cb: i32) i32;
extern "info" fn event_f64(ptr: [*]const u8, len: u32) f64;
extern "location" fn get(acc: i32, timeout: u32, cb: i32) i32;

const BATTERY: i32 = 1;
const FIX: i32 = 2;

var events: i32 = 0;
var level: f64 = 0;
var lat: f64 = 0;

fn number(key: []const u8) f64 {
    return event_f64(key.ptr, key.len);
}

export fn app_init() void {
    _ = watch(0, BATTERY);
    _ = get(0, 0, FIX);
}

export fn app_event(cb: i32) void {
    events += 1;
    if (cb == BATTERY) level = number("level");
    if (cb == FIX) lat = number("latitude");
}

export fn count() i32 {
    return events;
}

export fn last_level() f64 {
    return level;
}

export fn last_lat() f64 {
    return lat;
}
