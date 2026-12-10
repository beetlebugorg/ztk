//! Treeview: a tree of items with columns (`ttk::treeview`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Treeview = @import("../Handle.zig").Handle("ttk::treeview", spec.Options("ttk::treeview", struct {
    a11y: t.A11y = .{},
}));
