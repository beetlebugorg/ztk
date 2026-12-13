//! The batch of the C ABI: `ztk_batch` runs a list of calls in one call
//! into libztk, so a binding that pays for each crossing into C, as cgo
//! does, pays once for many calls.
//!
//! Each call that gives no result has a number, its op: the `_set` of
//! each kind, then each call of `api.call_groups` with no result and no
//! callback argument, in that order. The list of a batch is 64-bit words:
//! for each call its op, then its arguments, one word each (a handle, a
//! pointer, an int, or the bits of a double). The header
//! (bindings/c/ztk/batch.h, from templates/c/batch.h.hbs) and the
//! numbers for Go (bindings/go/batch_gen.go) come from one list. The dispatch of libztk
//! (src/abi_export.zig) lists the ops in the same order.
//!
//! A call that gives a result, an int, a float, a bool, or a text, and
//! has no callback argument has an op too, after the ops with no
//! result, so their numbers stay. Its arguments end with one more word,
//! the index of its slot in the array of results of `ztk_batch_run`. The
//! call writes its result there: an int, the bits of a double, 0 or 1,
//! or for a text two words, its address and its length. The text is a
//! copy that lives until the next `ztk_batch_run` of the same app. So a
//! binding can run a list of calls with results in one call into C, and
//! run the same list again with new argument words (a prepared batch).
//! Rust gets the numbers in bindings/rust/src/batch_gen.rs, from
//! templates/rust/batch_gen.rs.hbs.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const common = @import("common.zig");
const calls = @import("calls.zig");

const api = common.api;
const Gen = common.Gen;
const Writer = common.Writer;
const kindName = common.kindName;

/// The type of an argument of an op.
const Arg = enum { handle, ptr, int, float, boolean, enumeration };

/// The type of the result of an op: none, or the type of its slot.
pub const Res = enum { none, int, float, boolean, text };

/// An op: the name of its C function without `ztk_`, its arguments
/// after the ui, its result, and the old names of its call.
const Op = struct { name: []const u8, args: []const Arg, res: Res = .none, old: []const []const u8 = &.{} };

/// The ops, in the order of their numbers.
pub const ops: []const Op = blk: {
    @setEvalBranchQuota(400_000);
    var list: []const Op = &.{};
    for (api.kinds) |k| list = list ++ [_]Op{.{ .name = kindName(k) ++ "_set", .args = &.{ .handle, .ptr } }};
    for (api.call_groups) |G| {
        for (G.calls) |c| {
            if (batchable(c)) list = list ++ [_]Op{.{ .name = c.name, .args = argsOf(c), .old = c.old }};
        }
    }
    // The calls with a result, after the others.
    for (api.call_groups) |G| {
        for (G.calls) |c| {
            if (resultOp(c)) list = list ++ [_]Op{.{ .name = c.name, .args = argsOf(c), .res = resOf(c), .old = c.old }};
        }
    }
    break :blk list;
};

/// True when the call `c` gives a result and has no callback argument:
/// it has an op that writes its result into a slot.
pub fn resultOp(comptime c: type) bool {
    if (c.Result == void) return false;
    return !calls.hasPos(c, .callback);
}

pub fn resOf(comptime c: type) Res {
    return switch (c.Result) {
        i64 => .int,
        f64 => .float,
        bool => .boolean,
        []const u8 => .text,
        else => unreachable,
    };
}

/// The words of the slot of a result.
pub fn slotWords(r: Res) usize {
    return switch (r) {
        .none => 0,
        .text => 2,
        else => 1,
    };
}

/// True when the call `c` can go in a batch: it gives no result and has
/// no callback argument.
pub fn batchable(comptime c: type) bool {
    if (c.Result != void) return false;
    return !calls.hasPos(c, .callback);
}

fn argsOf(comptime c: type) []const Arg {
    var a: []const Arg = &.{};
    if (calls.onWidget(c)) a = a ++ [_]Arg{.handle};
    if (c.index) a = a ++ [_]Arg{.int};
    for (calls.posNames(c)) |n| {
        a = a ++ [_]Arg{switch (calls.kindOf(@FieldType(c.Options, n))) {
            .string => .ptr,
            .int => .int,
            .float => .float,
            .boolean => .boolean,
            .widget => .handle,
            .enumeration => .enumeration,
            else => unreachable,
        }};
    }
    if (calls.hasOpts(c)) a = a ++ [_]Arg{.ptr};
    return a;
}

