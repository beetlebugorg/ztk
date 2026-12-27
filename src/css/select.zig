//! Selector matching. A selector matches a widget (or a part of it) when
//! its last compound matches the widget and each earlier compound
//! matches the parent (child combinator) or an ancestor (descendant
//! combinator). The type is the Tk class of the widget, the id is the
//! last part of its path, and a class is an entry of its style classes.
//! The pseudo-classes read the state bits of the widget.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const parse = @import("parse.zig");
const widget = @import("../widget.zig");
const Widget = widget.Widget;

fn pseudoMatches(p: parse.Pseudo, w: *const Widget) bool {
    return switch (p) {
        .hover => w.state.hover,
        .active => w.state.pressed,
        .focus => w.state.focus,
        .focus_visible => w.state.focus_visible,
        .disabled => w.state.disabled,
        .checked => w.state.selected,
        .read_only => w.state.readonly,
        .invalid => w.state.invalid,
        .indeterminate => w.state.alternate,
        .window_inactive => w.state.background,
        // A window with a scheme of its own is a root too, so the
        // variables of `:root` have the values of its scheme.
        .root => w.parent == null or w.own_dark != null,
        .scrolling => w.state.scrolling,
        .placeholder_shown => w.state.placeholder,
        .default => w.state.default_button,
        .scheme_dark => w.dark(),
        .scheme_light => !w.dark(),
    };
}

/// The state bit of a `ttk` state name. An unknown name matches nothing.
fn stateMatches(name: []const u8, w: *const Widget) bool {
    if (name.len > 0 and name[0] == '!') return !stateMatches(name[1..], w);
    const s = w.state;
    if (std.mem.eql(u8, name, "hover")) return s.hover;
    if (name.len == 5 and std.mem.startsWith(u8, name, "user") and name[4] >= '1' and name[4] <= '6') {
        return w.ttk_user & (@as(u8, 1) << @intCast('6' - name[4])) != 0;
    }
    if (std.mem.eql(u8, name, "active")) return s.hover;
    if (std.mem.eql(u8, name, "pressed")) return s.pressed;
    if (std.mem.eql(u8, name, "focus")) return s.focus;
    if (std.mem.eql(u8, name, "disabled")) return s.disabled;
    if (std.mem.eql(u8, name, "selected")) return s.selected;
    if (std.mem.eql(u8, name, "readonly")) return s.readonly;
    if (std.mem.eql(u8, name, "invalid")) return s.invalid;
    if (std.mem.eql(u8, name, "alternate")) return s.alternate;
    if (std.mem.eql(u8, name, "background")) return s.background;
    return false;
}

/// True when the type, the id, the classes, and the states of `c` match `w` itself.
pub fn compoundMatches(c: *const parse.Compound, w: *const Widget) bool {
    if (c.type_name) |t| if (!std.mem.eql(u8, t, w.styleType()) and !std.mem.eql(u8, t, w.class.css_base)) return false;
    if (c.id) |id| if (!std.mem.eql(u8, id, w.name())) return false;
    for (c.classes) |cl| if (!w.hasClass(cl)) return false;
    for (c.pseudos) |p| if (!pseudoMatches(p, w)) return false;
    for (c.states) |s| if (!stateMatches(s, w)) return false;
    return true;
}

/// `exhausted` is a failure that no other ancestor of the widget can
/// repair: the compounds before `idx` need more ancestors than there are.
const Result = enum { match, fail, exhausted };

/// Matches the compounds up to `idx` with `w` and its ancestors. A
/// descendant combinator tries the nearest ancestor first, and stops at
/// `exhausted`, as a search from a higher ancestor sees a part of the
/// same ancestors. So the work is at most one walk to the root for each
/// compound, and not one for each choice of ancestors.
fn matchFrom(compounds: []const parse.Compound, idx: usize, w: *const Widget) Result {
    if (!compoundMatches(&compounds[idx], w)) return .fail;
    if (idx == 0) return .match;
    switch (compounds[idx].combinator) {
        .child => {
            const p = w.parent orelse return .exhausted;
            return matchFrom(compounds, idx - 1, p);
        },
        .descendant => {
            var a = w.parent;
            while (a) |x| : (a = x.parent) {
                const r = matchFrom(compounds, idx - 1, x);
                if (r != .fail) return r;
            }
            return .exhausted;
        },
        .none => return .match,
    }
}

/// A selector with a part matches only when `part` is that name. A
/// selector with no part matches only when `part` is null.
pub fn matches(sel: *const parse.Selector, w: *const Widget, part: ?[]const u8) bool {
    if (sel.part) |sp| {
        const p = part orelse return false;
        if (!std.mem.eql(u8, sp, p)) return false;
    } else if (part != null) return false;
    return matchFrom(sel.compounds, sel.compounds.len - 1, w) == .match;
}
