//! The test runner of `./dev test` (tools/dev.tcl). The one of Zig runs
//! each test of the program, or needs a new compile for another filter.
//! This one takes the texts of its command line: it runs each test whose
//! name has one of them. An argument `-part I/N` runs only each Nth test,
//! so that N processes share the work. It prints a line for each test that
//! fails, and one line with the counts.
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const testing = std.testing;

pub const std_options: std.Options = .{ .logFn = log };

var log_errors: usize = 0;

/// A test that logs an error fails, as with the runner of Zig.
fn log(comptime level: std.log.Level, comptime scope: @EnumLiteral(), comptime format: []const u8, args: anytype) void {
    if (level == .err) log_errors += 1;
    if (@backingInt(level) <= @backingInt(testing.log_level)) std.debug.print("[" ++ @tagName(scope) ++ "] (" ++ @tagName(level) ++ "): " ++ format ++ "\n", args);
}

pub fn main(init: std.process.Init.Minimal) !void {
    var buf: [64 * 1024]u8 = undefined;
    var fixed: std.heap.FixedBufferAllocator = .init(&buf);
    const args = try init.args.toSlice(fixed.allocator());
    var part: usize = 0;
    var parts: usize = 1;
    var texts = args[1..];
    if (texts.len > 1 and std.mem.eql(u8, texts[0], "-part")) {
        const cut = std.mem.indexOfScalar(u8, texts[1], '/') orelse return error.BadPart;
        part = try std.fmt.parseInt(usize, texts[1][0..cut], 10);
        parts = @max(try std.fmt.parseInt(usize, texts[1][cut + 1 ..], 10), 1);
        texts = texts[2..];
    }
    var n: usize = 0;
    var passed: usize = 0;
    var skipped: usize = 0;
    var failed: usize = 0;
    for (builtin.test_functions) |f| {
        const wanted = texts.len == 0 or for (texts) |text| {
            if (std.mem.indexOf(u8, f.name, text) != null) break true;
        } else false;
        if (!wanted) continue;
        n += 1;
        if (n % parts != part) continue;
        testing.allocator_instance = .init(std.heap.page_allocator, .{ .canary = 0xc3a701ba, .check_write_after_free = true });
        testing.io_instance = .init(testing.allocator, .{ .argv0 = .init(init.args), .environ = init.environ });
        testing.environ = init.environ;
        testing.log_level = .warn;
        log_errors = 0;
        const result = f.func();
        const trace = @errorReturnTrace();
        testing.io_instance.deinit();
        const leaks = testing.allocator_instance.deinit();
        if (result) |_| {
            if (leaks == 0 and log_errors == 0) {
                passed += 1;
                continue;
            }
            std.debug.print("FAIL {s}: {s}\n", .{ f.name, if (leaks != 0) "it leaks memory" else "it logged an error" });
        } else |err| {
            if (err == error.SkipZigTest) {
                skipped += 1;
                continue;
            }
            std.debug.print("FAIL {s}: {t}\n", .{ f.name, err });
            if (trace) |t| std.debug.dumpErrorReturnTrace(t);
        }
        failed += 1;
    }
    std.debug.print("{d} passed, {d} skipped, {d} failed\n", .{ passed, skipped, failed });
    if (failed != 0) std.process.exit(1);
}
