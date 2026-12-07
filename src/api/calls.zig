//! The calls of the API on a widget that are not options of a kind: the
//! geometry managers. tools/api-gen writes the C function, the Go method,
//! and the Rust method of each one from this list, as it writes the
//! kinds from `api.kinds`.
//!
//! A call has the Tk words before the path of the widget (`head`), the
//! name of its function in each language (`name`, in snake case), and
//! the options struct of its pairs (`Options`, or void for none). With
//! `index`, an int follows the path (the column of `grid
//! columnconfigure`).
//!
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("types.zig");

pub fn Call(comptime name_: []const u8, comptime head_: []const []const u8, comptime index_: bool, comptime O: type, comptime doc_: []const u8) type {
    return struct {
        pub const name = name_;
        pub const head = head_;
        pub const index = index_;
        pub const Options = O;
        pub const doc = doc_;
    };
}

pub const list = .{
    Call("pack", &.{ "pack", "configure" }, false, t.Pack, "Packs the widget in its container (pack configure)."),
    Call("pack_forget", &.{ "pack", "forget" }, false, void, "Takes the widget out of the packing of its container (pack forget)."),
    Call("grid", &.{ "grid", "configure" }, false, t.Grid, "Puts the widget in the grid of its container (grid configure)."),
    Call("grid_forget", &.{ "grid", "forget" }, false, void, "Takes the widget out of the grid of its container (grid forget)."),
    Call("grid_columnconfigure", &.{ "grid", "columnconfigure" }, true, t.GridLine, "Sets the column index of the grid of this container (grid columnconfigure)."),
    Call("grid_rowconfigure", &.{ "grid", "rowconfigure" }, true, t.GridLine, "Sets the row index of the grid of this container (grid rowconfigure)."),
    Call("place", &.{ "place", "configure" }, false, t.Place, "Places the widget in its container (place configure)."),
    Call("place_forget", &.{ "place", "forget" }, false, void, "Takes the widget out of the placing of its container (place forget)."),
};
