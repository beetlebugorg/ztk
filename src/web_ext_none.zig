//! The extensions module of a build with no package: no native
//! command. A package gives its own module to `webWasm` or to
//! `androidRuntime` of build.zig.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

pub fn register(it: anytype) !void {
    _ = it;
}
