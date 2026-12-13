//! The typed functions of the calls of pack, grid, place, raise, and
//! lower that have no typed core of their own (src/api/calls.zig,
//! ztk#2250). Each one calls the native command of its manager with the
//! words of the call as values: no text of Tcl, no lookup of a command,
//! and the checks and the messages of the command. The C ABI and the
//! bindings run them through the adapter (src/api/adapt.zig).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const pack = @import("../pack.zig");
const grid = @import("../grid.zig");
const place = @import("../place.zig");
const cmds = @import("../cmds.zig");

const Value = ztcl.Value;
const Error = ztcl.Error;
const Native = fn (*ztcl.Interp, []const Value, ?*ztcl.interp.Cmd) Error!Value;

fn s(word: []const u8) Value {
    return .{ .str = word };
}

fn run(comptime f: Native, w: *Widget, words: []const Value) Error!void {
    _ = try f(w.app.it, words, null);
}

/// The result as text, in the arena of the interpreter.
fn text(comptime f: Native, w: *Widget, words: []const Value) Error![]const u8 {
    const it = w.app.it;
    return it.str(try f(it, words, null));
}

pub fn packForget(w: *Widget) Error!void {
    return run(pack.command, w, &.{ s("pack"), s("forget"), s(w.path) });
}
pub fn packUnpack(w: *Widget) Error!void {
    return run(pack.command, w, &.{ s("pack"), s("unpack"), s(w.path) });
}
pub fn packInfo(w: *Widget) Error![]const u8 {
    return text(pack.command, w, &.{ s("pack"), s("info"), s(w.path) });
}
pub fn packSlaves(w: *Widget) Error![]const u8 {
    return text(pack.command, w, &.{ s("pack"), s("slaves"), s(w.path) });
}
pub fn packContent(w: *Widget) Error![]const u8 {
    return text(pack.command, w, &.{ s("pack"), s("content"), s(w.path) });
}
pub fn packSetPropagate(w: *Widget, flag: bool) Error!void {
    return run(pack.command, w, &.{ s("pack"), s("propagate"), s(w.path), .{ .int = @intFromBool(flag) } });
}
pub fn packAppend(w: *Widget, other: *Widget) Error!void {
    return run(pack.command, w, &.{ s("pack"), s("append"), s(w.path), s(other.path) });
}
pub fn packBefore(w: *Widget, other: *Widget) Error!void {
    return run(pack.command, w, &.{ s("pack"), s("before"), s(w.path), s(other.path) });
}
pub fn packAfter(w: *Widget, other: *Widget) Error!void {
    return run(pack.command, w, &.{ s("pack"), s("after"), s(w.path), s(other.path) });
}

pub fn gridForget(w: *Widget) Error!void {
    return run(grid.command, w, &.{ s("grid"), s("forget"), s(w.path) });
}
pub fn gridRemove(w: *Widget) Error!void {
    return run(grid.command, w, &.{ s("grid"), s("remove"), s(w.path) });
}
pub fn gridInfo(w: *Widget) Error![]const u8 {
    return text(grid.command, w, &.{ s("grid"), s("info"), s(w.path) });
}
pub fn gridSlaves(w: *Widget) Error![]const u8 {
    return text(grid.command, w, &.{ s("grid"), s("slaves"), s(w.path) });
}
pub fn gridContent(w: *Widget) Error![]const u8 {
    return text(grid.command, w, &.{ s("grid"), s("content"), s(w.path) });
}
pub fn gridSize(w: *Widget) Error![]const u8 {
    return text(grid.command, w, &.{ s("grid"), s("size"), s(w.path) });
}
pub fn gridBbox(w: *Widget) Error![]const u8 {
    return text(grid.command, w, &.{ s("grid"), s("bbox"), s(w.path) });
}
pub fn gridLocation(w: *Widget, x: i32, y: i32) Error![]const u8 {
    return text(grid.command, w, &.{ s("grid"), s("location"), s(w.path), .{ .int = x }, .{ .int = y } });
}
pub fn gridSetAnchor(w: *Widget, value: []const u8) Error!void {
    return run(grid.command, w, &.{ s("grid"), s("anchor"), s(w.path), s(value) });
}
pub fn gridSetPropagate(w: *Widget, flag: bool) Error!void {
    return run(grid.command, w, &.{ s("grid"), s("propagate"), s(w.path), .{ .int = @intFromBool(flag) } });
}

pub fn placeForget(w: *Widget) Error!void {
    return run(place.command, w, &.{ s("place"), s("forget"), s(w.path) });
}
pub fn placeInfo(w: *Widget) Error![]const u8 {
    return text(place.command, w, &.{ s("place"), s("info"), s(w.path) });
}
pub fn placeSlaves(w: *Widget) Error![]const u8 {
    return text(place.command, w, &.{ s("place"), s("slaves"), s(w.path) });
}
pub fn placeContent(w: *Widget) Error![]const u8 {
    return text(place.command, w, &.{ s("place"), s("content"), s(w.path) });
}

pub fn raise(w: *Widget) Error!void {
    return run(cmds.cmdRaise, w, &.{ s("raise"), s(w.path) });
}
pub fn lower(w: *Widget) Error!void {
    return run(cmds.cmdLower, w, &.{ s("lower"), s(w.path) });
}
