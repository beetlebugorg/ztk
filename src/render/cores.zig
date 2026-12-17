//! The cores of the CPU renderer: a hook that a platform with more than
//! one core sets, so that `cpu.zig` draws the bands of a frame at once.
//! `run(ctx, job, count)` calls `job(ctx, i)` for each i below count, on
//! the cores of the platform, and returns when each call ended. The Pi
//! with no OS sets it to the pool of `ztcl.pi.smp`, which each core with
//! no other work helps. A job draws one band and does not allocate.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

pub const Job = *const fn (ctx: *anyopaque, index: u32) void;
pub const Run = *const fn (ctx: *anyopaque, job: Job, count: u32) void;

/// The pool of the platform, or null for one core.
pub var run: ?Run = null;
/// The bands of a frame: more bands than cores, so that a core with a
/// light band takes another.
pub var bands: u32 = 1;
/// The clock of the platform in microseconds, for the split of a frame
/// between the GPU and the cores, or null.
pub var now_us: ?*const fn () i64 = null;
