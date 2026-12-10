//! Badge: a short label that states a fact, with a tone of neutral,
//! accent, warning, or danger (`ztk::badge`).
//! Its options are the options of its class (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Badge = @import("../Handle.zig").Handle("ztk::badge", spec.Options("ztk::badge", struct {
    a11y: t.A11y = .{},
}));
