//! Canvas: a surface of items such as lines, shapes, text, images, and
//! widgets.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Canvas = @import("../Handle.zig").Handle("canvas", spec.Options("canvas", struct {
    a11y: t.A11y = .{},
}));
