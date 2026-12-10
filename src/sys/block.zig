//! Blocks of Objective-C, made in Zig, for the APIs of Apple that take a
//! handler, such as the actions of `UIAlertController`.
//!
//! A block is a structure of the block ABI of Clang: a class pointer
//! (`isa`), flags, a pointer to the function of the block (`invoke`), and
//! a descriptor with the size and the type signature, followed by the
//! data of the block. The function gets the block itself as its first
//! argument, so it finds the data there.
//!
//! `create` and `make` give global blocks: `isa` is
//! `_NSConcreteGlobalBlock` and the flags have `BLOCK_IS_GLOBAL`. A copy
//! of a global block (`Block_copy`, which UIKit does for a handler) gives
//! the same pointer, and a release does nothing. So the block lives in
//! memory of the caller, who frees it when no API can call it any more.
//!
//! A heap block (`createHeap`) is for an API that can release the block
//! after the caller is done with it, such as a `UIAction` of a menu that
//! the autorelease pool frees later: `isa` is `_NSConcreteMallocBlock`
//! with `BLOCK_NEEDS_FREE` and a count of one reference, in memory of
//! malloc. `Block_copy` counts one more, and the last `Block_release`
//! frees it, so the caller gives up its reference with `release`.
//!
//! `call` runs a block of the system, such as the completion handler of a
//! swipe action, through its `invoke`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

extern "c" var _NSConcreteGlobalBlock: [32]?*anyopaque;
extern "c" var _NSConcreteMallocBlock: [32]?*anyopaque;
extern "c" fn _Block_release(b: *const anyopaque) void;

const block_is_global: c_int = 1 << 28;
const block_needs_free: c_int = 1 << 24;
/// The count of references of a heap block is in the flags, in steps of 2.
const block_one_reference: c_int = 2;
const block_has_signature: c_int = 1 << 30;

/// The descriptor of a block with a signature and no copy helpers.
pub const Descriptor = extern struct {
    reserved: c_ulong = 0,
    size: c_ulong,
    signature: [*:0]const u8,
};

/// The type of a block with the data `Data` and the function `Invoke`.
/// `Invoke` is a C function whose first parameter is a pointer to the
/// block.
pub fn Block(comptime Data: type, comptime Invoke: type) type {
    return extern struct {
        isa: *anyopaque,
        flags: c_int,
        reserved: c_int = 0,
        invoke: *const Invoke,
        descriptor: *const Descriptor,
        data: Data,

        const Self = @This();

        /// Makes a global block in memory of `gpa`. `descriptor` must
        /// live as long as the block: a constant of the caller.
        pub fn create(gpa: std.mem.Allocator, invoke: *const Invoke, descriptor: *const Descriptor, data: Data) !*Self {
            const b = try gpa.create(Self);
            b.* = make(invoke, descriptor, data);
            return b;
        }

        /// A global block as a value, for memory that lives as long as
        /// the program, such as a global variable.
        pub fn make(invoke: *const Invoke, descriptor: *const Descriptor, data: Data) Self {
            return .{
                .isa = @ptrCast(&_NSConcreteGlobalBlock),
                .flags = block_is_global | block_has_signature,
                .invoke = invoke,
                .descriptor = descriptor,
                .data = data,
            };
        }

        /// Makes a heap block with one reference, in memory of malloc.
        pub fn createHeap(invoke: *const Invoke, descriptor: *const Descriptor, data: Data) !*Self {
            const b: *Self = @ptrCast(@alignCast(std.c.malloc(@sizeOf(Self)) orelse return error.OutOfMemory));
            b.* = .{
                .isa = @ptrCast(&_NSConcreteMallocBlock),
                .flags = block_needs_free | block_has_signature | block_one_reference,
                .invoke = invoke,
                .descriptor = descriptor,
                .data = data,
            };
            return b;
        }

        /// Gives up the reference of `createHeap`. The block runtime
        /// frees the block when no API holds it.
        pub fn release(b: *Self) void {
            _Block_release(b);
        }

        /// The block as an object pointer, for an argument of a method.
        pub fn id(b: *Self) *anyopaque {
            return @ptrCast(b);
        }
    };
}

/// The head of each block, to run a block of the system.
const Head = extern struct {
    isa: ?*anyopaque,
    flags: c_int,
    reserved: c_int,
    invoke: *const anyopaque,
};

/// Runs a block of the system with the arguments `args`. `Ret` is the
/// result type of the block.
pub fn call(comptime Ret: type, blk: *anyopaque, args: anytype) Ret {
    const head: *const Head = @ptrCast(@alignCast(blk));
    const Fn = switch (args.len) {
        0 => fn (*anyopaque) callconv(.c) Ret,
        1 => fn (*anyopaque, @TypeOf(args[0])) callconv(.c) Ret,
        else => @compileError("call takes up to one argument"),
    };
    const f: *const Fn = @ptrCast(@alignCast(head.invoke));
    return @call(.auto, f, .{blk} ++ args);
}
