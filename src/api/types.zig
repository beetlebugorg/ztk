//! The types that the parts of the Zig API share: the error set,
//! callbacks, accessibility, the enums of the options, and the options of
//! the geometry managers.
//!
//! An enum has the Tk words as its tags, so `@tagName` gives the word.
//! A field of an options struct is optional with a null default: a null
//! field gives no word, so a call changes only the fields that it names.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const Widget = @import("Widget.zig");

pub const Error = error{
    /// The widget of the handle was destroyed.
    Destroyed,
    /// Tk refused a call: `Ui.lastError` gives the message.
    Refused,
    OutOfMemory,
};

/// A function and its context, called on an event.
pub fn Callback(comptime Event: type) type {
    return struct {
        f: *const fn (ctx: ?*anyopaque, ev: Event) void,
        ctx: ?*anyopaque = null,

        /// A callback that calls `method(state, ev)`.
        pub fn from(state: anytype, comptime method: fn (@TypeOf(state), Event) void) @This() {
            const S = @TypeOf(state);
            return .{ .ctx = @ptrCast(state), .f = struct {
                fn call(ctx: ?*anyopaque, ev: Event) void {
                    method(@as(S, @ptrCast(@alignCast(ctx.?))), ev);
                }
            }.call };
        }
    };
}

/// The event of a button press: the widget that has it.
pub const Press = struct { widget: Widget };

/// What a screen reader says about a widget. A widget with text needs no
/// name: the reader says its text.
pub const A11y = struct {
    /// The name, when the widget shows no text, such as a button with
    /// only an icon.
    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
};

pub const Side = enum { top, bottom, left, right };
pub const Fill = enum { none, x, y, both };
pub const Anchor = enum { n, ne, e, se, s, sw, w, nw, center };
pub const Relief = enum { flat, raised, sunken, groove, ridge, solid };
/// The state of a widget that the user can use: `disabled` takes no
/// input and shows grayed out.
pub const State = enum { normal, active, disabled };
/// The state of an entry: `readonly` shows the text and lets the user
/// select it, but not edit it.
pub const EntryState = enum { normal, disabled, readonly };
/// Where the lines of a text sit in the width of the widget.
pub const Justify = enum { left, center, right };
/// The state of a listbox or a text: `disabled` takes no input.
pub const EditState = enum { normal, disabled };
/// How many items of a listbox the user selects, and how.
pub const SelectMode = enum { browse, single, multiple, extended };
/// Where a text breaks a line that is too long.
pub const Wrap = enum { none, char, word };
/// The direction of a scale or a scrollbar.
pub const Orient = enum { horizontal, vertical };

/// The options of `pack`.
pub const Pack = struct {
    side: ?Side = null,
    fill: ?Fill = null,
    expand: ?bool = null,
    anchor: ?Anchor = null,
    padx: ?i32 = null,
    pady: ?i32 = null,
    ipadx: ?i32 = null,
    ipady: ?i32 = null,
};

/// The options of `grid`.
pub const Grid = struct {
    row: ?i32 = null,
    column: ?i32 = null,
    rowspan: ?i32 = null,
    columnspan: ?i32 = null,
    /// The sides that the widget sticks to, such as "nsew".
    sticky: ?[]const u8 = null,
    padx: ?i32 = null,
    pady: ?i32 = null,
};
