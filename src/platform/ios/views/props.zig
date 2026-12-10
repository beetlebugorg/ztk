//! The properties of the native views of `ztk::ios`: `set` and `get` of
//! the low-level command. Each kind has a fixed list of properties, and
//! each property has one setter of UIKit. The properties of each view:
//! `hidden`, `accessibilityLabel`, and `accessibilityHint`; of each
//! control: `enabled`. A button keeps its title in its configuration, so
//! a change of the title or the style makes a new configuration.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");
const choice = @import("choice.zig");
const values = @import("values.zig");
const msg = @import("msg.zig");
const Entry = @import("kinds.zig").Entry;
const list = @import("list.zig");
const search = @import("search.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;
const send = msg.send;
const eql = msg.eql;
const fail = msg.fail;

/// Sets the property `prop` of a view. Gives false with the message in
/// `out` for an unknown property or a bad value.
pub fn set(gpa: std.mem.Allocator, e: Entry, prop: []const u8, value: []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
    const o = e.obj;
    // The properties of each view.
    if (!e.kind.isController()) {
        if (eql(prop, "hidden")) {
            const b = values.parseBool(value) orelse return badBool(gpa, out, value);
            send(o, "setHidden:", .{b});
            return true;
        }
        if (eql(prop, "accessibilityLabel") or eql(prop, "accessibilityHint")) {
            const s = objc.nsString(value);
            defer objc.release(s);
            if (eql(prop, "accessibilityLabel")) send(o, "setAccessibilityLabel:", .{s}) else send(o, "setAccessibilityHint:", .{s});
            return true;
        }
    }
    if (e.kind.isControl() and eql(prop, "enabled")) {
        const b = values.parseBool(value) orelse return badBool(gpa, out, value);
        send(o, "setEnabled:", .{b});
        return true;
    }
    switch (e.kind) {
        .alert, .photos => {},
        .tabs => if (eql(prop, "selected")) {
            const n = std.fmt.parseInt(usize, value, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{value});
            const tabs = objc.call(fn (Id, Sel) callconv(.c) ?Id, o, "viewControllers", .{});
            const count: usize = if (tabs) |t| objc.call(fn (Id, Sel) callconv(.c) usize, t, "count", .{}) else 0;
            if (n >= count) return fail(gpa, out, "no tab {d}: the tab screen has {d} tabs", .{ n, count });
            send(o, "setSelectedIndex:", .{n});
            return true;
        },
        .list => {
            if (eql(prop, "search")) {
                const b = values.parseBool(value) orelse return badBool(gpa, out, value);
                search.set(o, @ptrCast(@alignCast(e.data.?)), b);
                return true;
            }
            if (eql(prop, "editing")) {
                const b = values.parseBool(value) orelse return badBool(gpa, out, value);
                objc.call(fn (Id, Sel, bool, bool) callconv(.c) void, e.stack.?, "setEditing:animated:", .{ b, true });
                return true;
            }
            if (eql(prop, "title")) {
                const s = objc.nsString(value);
                defer objc.release(s);
                send(o, "setTitle:", .{s});
                return true;
            }
        },
        .screen, .tkscreen => if (eql(prop, "title")) {
            const s = objc.nsString(value);
            defer objc.release(s);
            send(o, "setTitle:", .{s});
            return true;
        },
        .navigation => if (eql(prop, "largeTitles")) {
            const b = values.parseBool(value) orelse return badBool(gpa, out, value);
            send(objc.call(fn (Id, Sel) callconv(.c) Id, o, "navigationBar", .{}), "setPrefersLargeTitles:", .{b});
            return true;
        },
        .label => {
            if (eql(prop, "text")) return setText(o, value);
            if (eql(prop, "font")) {
                const style = values.textStyle(value) orelse return fail(gpa, out, "bad font \"{s}\": must be body, callout, caption, caption2, footnote, headline, largeTitle, subheadline, title, title2, or title3", .{value});
                values.setFont(o, style);
                return true;
            }
            if (eql(prop, "color")) {
                const c = values.color(value) orelse return fail(gpa, out, "bad color \"{s}\": must be a color of the system, such as label or systemBlue, or #RRGGBB", .{value});
                send(o, "setTextColor:", .{c});
                return true;
            }
            if (eql(prop, "lines")) {
                const n = std.fmt.parseInt(isize, value, 10) catch return fail(gpa, out, "expected integer but got \"{s}\"", .{value});
                send(o, "setNumberOfLines:", .{n});
                return true;
            }
            if (eql(prop, "align")) {
                // NSTextAlignment: left 0, center 1, right 2, natural 4.
                const a: isize = if (eql(value, "natural")) 4 else if (eql(value, "left")) 0 else if (eql(value, "center")) 1 else if (eql(value, "right")) 2 else return fail(gpa, out, "bad align \"{s}\": must be center, left, natural, or right", .{value});
                send(o, "setTextAlignment:", .{a});
                return true;
            }
        },
        .button => {
            if (eql(prop, "text")) {
                const config = buttonConfig(o);
                const s = objc.nsString(value);
                defer objc.release(s);
                send(config, "setTitle:", .{s});
                send(o, "setConfiguration:", .{config});
                return true;
            }
            if (eql(prop, "style")) {
                const sel: [*:0]const u8 = if (eql(value, "filled")) "filledButtonConfiguration" else if (eql(value, "tinted")) "tintedButtonConfiguration" else if (eql(value, "gray")) "grayButtonConfiguration" else if (eql(value, "plain")) "plainButtonConfiguration" else if (eql(value, "bordered")) "borderedButtonConfiguration" else return fail(gpa, out, "bad style \"{s}\": must be bordered, filled, gray, plain, or tinted", .{value});
                const title = objc.call(fn (Id, Sel) callconv(.c) ?Id, buttonConfig(o), "title", .{});
                const config = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIButtonConfiguration").?, sel, .{});
                if (title) |t| send(config, "setTitle:", .{t});
                send(o, "setConfiguration:", .{config});
                return true;
            }
        },
        .datepicker => {
            if (eql(prop, "date")) {
                const secs = std.fmt.parseFloat(f64, value) catch return fail(gpa, out, "expected a number of seconds but got \"{s}\"", .{value});
                const date = objc.call(fn (Class, Sel, f64) callconv(.c) Id, objc.class("NSDate").?, "dateWithTimeIntervalSince1970:", .{secs});
                objc.call(fn (Id, Sel, Id, bool) callconv(.c) void, o, "setDate:animated:", .{ date, false });
                return true;
            }
            if (eql(prop, "mode")) {
                // UIDatePickerMode: time 0, date 1, dateAndTime 2.
                const m: isize = if (eql(value, "time")) 0 else if (eql(value, "date")) 1 else if (eql(value, "dateAndTime")) 2 else return fail(gpa, out, "bad mode \"{s}\": must be date, dateAndTime, or time", .{value});
                send(o, "setDatePickerMode:", .{m});
                return true;
            }
            if (eql(prop, "style")) {
                // UIDatePickerStyle: automatic 0, wheels 1, compact 2, inline 3.
                const st: isize = if (eql(value, "compact")) 2 else if (eql(value, "inline")) 3 else if (eql(value, "wheels")) 1 else if (eql(value, "automatic")) 0 else return fail(gpa, out, "bad style \"{s}\": must be automatic, compact, inline, or wheels", .{value});
                send(o, "setPreferredDatePickerStyle:", .{st});
                return true;
            }
        },
        .image => if (@import("image.zig").set(gpa, o, prop, value, out)) |r| return r,
        .segmented => if (choice.setSegmented(gpa, o, prop, value, out)) |r| return r,
        .picker => if (choice.setPicker(gpa, @ptrCast(@alignCast(e.data.?)), prop, value, out)) |r| return r,
        .slider => {
            // UISlider keeps floats, and clamps the value to its range.
            const sel: ?[*:0]const u8 = if (eql(prop, "from")) "setMinimumValue:" else if (eql(prop, "to")) "setMaximumValue:" else null;
            if (sel != null or eql(prop, "value")) {
                const x = std.fmt.parseFloat(f32, value) catch return fail(gpa, out, "expected floating-point number but got \"{s}\"", .{value});
                if (sel) |name| {
                    objc.call(fn (Id, Sel, f32) callconv(.c) void, o, name, .{x});
                } else objc.call(fn (Id, Sel, f32, bool) callconv(.c) void, o, "setValue:animated:", .{ x, false });
                return true;
            }
        },
        .@"switch" => if (eql(prop, "on")) {
            const b = values.parseBool(value) orelse return badBool(gpa, out, value);
            objc.call(fn (Id, Sel, bool, bool) callconv(.c) void, o, "setOn:animated:", .{ b, false });
            return true;
        },
        .textview => {
            if (eql(prop, "text")) return setText(o, value);
            if (eql(prop, "font")) {
                const style = values.textStyle(value) orelse return fail(gpa, out, "bad font \"{s}\": must be body, callout, caption, caption2, footnote, headline, largeTitle, subheadline, title, title2, or title3", .{value});
                values.setFont(o, style);
                return true;
            }
            if (eql(prop, "editable")) {
                const b = values.parseBool(value) orelse return badBool(gpa, out, value);
                send(o, "setEditable:", .{b});
                return true;
            }
        },
        .textfield => {
            if (eql(prop, "text")) return setText(o, value);
            if (eql(prop, "placeholder")) {
                const s = objc.nsString(value);
                defer objc.release(s);
                send(o, "setPlaceholder:", .{s});
                return true;
            }
            if (eql(prop, "secure")) {
                const b = values.parseBool(value) orelse return badBool(gpa, out, value);
                send(o, "setSecureTextEntry:", .{b});
                return true;
            }
            if (eql(prop, "keyboard")) {
                const k = keyboardKind(value) orelse return fail(gpa, out, "bad keyboard \"{s}\": must be decimal, email, number, text, or url", .{value});
                send(o, "setKeyboardType:", .{k.type});
                // An address needs no capital and no correction.
                const plain = k.type == 7 or k.type == 3;
                // UITextAutocapitalizationTypeNone 0, Sentences 2; UITextAutocorrectionTypeNo 1, Default 0.
                send(o, "setAutocapitalizationType:", .{@as(isize, if (plain) 0 else 2)});
                send(o, "setAutocorrectionType:", .{@as(isize, if (plain) 1 else 0)});
                // A field that has the keyboard shows the new one.
                send(o, "reloadInputViews", .{});
                return true;
            }
        },
        .stack => {
            if (eql(prop, "axis")) {
                const vertical = if (eql(value, "vertical")) true else if (eql(value, "horizontal")) false else return fail(gpa, out, "bad axis \"{s}\": must be horizontal or vertical", .{value});
                send(o, "setAxis:", .{@as(isize, if (vertical) 1 else 0)});
                return true;
            }
            if (eql(prop, "spacing")) {
                const n = std.fmt.parseFloat(f64, value) catch return fail(gpa, out, "expected number but got \"{s}\"", .{value});
                send(o, "setSpacing:", .{n});
                return true;
            }
            if (eql(prop, "alignment")) {
                // UIStackViewAlignment: fill 0, leading 1, center 3, trailing 4.
                const a: isize = if (eql(value, "fill")) 0 else if (eql(value, "leading")) 1 else if (eql(value, "center")) 3 else if (eql(value, "trailing")) 4 else return fail(gpa, out, "bad alignment \"{s}\": must be center, fill, leading, or trailing", .{value});
                send(o, "setAlignment:", .{a});
                return true;
            }
        },
    }
    return fail(gpa, out, "unknown property \"{s}\" of a {s}", .{ prop, @tagName(e.kind) });
}

/// Gives the property `prop` of a view in `out`. Only the properties
/// that the user can change, and the titles, can be read.
pub fn get(gpa: std.mem.Allocator, e: Entry, prop: []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
    const o = e.obj;
    const str: ?Id = switch (e.kind) {
        .screen, .list, .tkscreen => if (eql(prop, "title")) objc.call(fn (Id, Sel) callconv(.c) ?Id, o, "title", .{}) else null,
        .label, .textfield, .textview => if (eql(prop, "text")) objc.call(fn (Id, Sel) callconv(.c) ?Id, o, "text", .{}) else if (e.kind == .textfield and eql(prop, "placeholder")) objc.call(fn (Id, Sel) callconv(.c) ?Id, o, "placeholder", .{}) else null,
        .button => if (eql(prop, "text")) objc.call(fn (Id, Sel) callconv(.c) ?Id, buttonConfig(o), "title", .{}) else null,
        else => null,
    };
    if (str) |s| {
        out.appendSlice(gpa, objc.utf8(s)) catch return false;
        return true;
    }
    const known_text = (e.kind.isScreen() and eql(prop, "title")) or ((e.kind == .label or e.kind == .textfield or e.kind == .textview or e.kind == .button) and eql(prop, "text")) or (e.kind == .textfield and eql(prop, "placeholder"));
    if (known_text) return true;
    const b: ?bool = if (e.kind == .@"switch" and eql(prop, "on"))
        objc.call(fn (Id, Sel) callconv(.c) bool, o, "isOn", .{})
    else if (!e.kind.isController() and eql(prop, "hidden"))
        objc.call(fn (Id, Sel) callconv(.c) bool, o, "isHidden", .{})
    else if (e.kind.isControl() and eql(prop, "enabled"))
        objc.call(fn (Id, Sel) callconv(.c) bool, o, "isEnabled", .{})
    else
        null;
    if (e.kind == .list and eql(prop, "searchText")) {
        out.appendSlice(gpa, search.text(@ptrCast(@alignCast(e.data.?)))) catch return false;
        return true;
    }
    if (e.kind == .list and eql(prop, "rows")) return @import("rows.zig").counts(gpa, e.stack.?, out);
    if (e.kind == .list and eql(prop, "editing")) {
        const on = objc.call(fn (Id, Sel) callconv(.c) bool, e.stack.?, "isEditing", .{});
        out.appendSlice(gpa, if (on) "1" else "0") catch return false;
        return true;
    }
    if (e.kind == .datepicker and eql(prop, "date")) {
        const date = objc.call(fn (Id, Sel) callconv(.c) Id, o, "date", .{});
        const secs = objc.call(fn (Id, Sel) callconv(.c) f64, date, "timeIntervalSince1970", .{});
        out.print(gpa, "{d}", .{@as(i64, @intFromFloat(@floor(secs)))}) catch return false;
        return true;
    }
    if (e.kind == .image) {
        if (@import("image.zig").get(gpa, o, prop, out)) |r| return r;
    }
    if (e.kind == .textfield and eql(prop, "keyboard")) {
        const t = objc.call(fn (Id, Sel) callconv(.c) isize, o, "keyboardType", .{});
        for (keyboards) |k| if (k.type == t) {
            out.appendSlice(gpa, k.name) catch return false;
            return true;
        };
        return true;
    }
    if (e.kind == .slider and eql(prop, "value")) {
        out.print(gpa, "{d}", .{objc.call(fn (Id, Sel) callconv(.c) f32, o, "value", .{})}) catch return false;
        return true;
    }
    if ((e.kind == .segmented or e.kind == .picker) and eql(prop, "selected")) return choice.getSelected(gpa, o, e.kind == .picker, out);
    if (e.kind == .tabs and eql(prop, "selected")) {
        out.print(gpa, "{d}", .{objc.call(fn (Id, Sel) callconv(.c) usize, o, "selectedIndex", .{})}) catch return false;
        return true;
    }
    if (b) |x| {
        out.appendSlice(gpa, if (x) "1" else "0") catch return false;
        return true;
    }
    return fail(gpa, out, "property \"{s}\" of a {s} cannot be read", .{ prop, @tagName(e.kind) });
}

/// The kinds of keyboard of `-keyboard` and their `UIKeyboardType`:
/// default 0, URL 3, numberPad 4, emailAddress 7, decimalPad 8.
const keyboards = [_]struct { name: []const u8, type: isize }{
    .{ .name = "text", .type = 0 },
    .{ .name = "number", .type = 4 },
    .{ .name = "decimal", .type = 8 },
    .{ .name = "email", .type = 7 },
    .{ .name = "url", .type = 3 },
};

fn keyboardKind(name: []const u8) ?@TypeOf(keyboards[0]) {
    for (keyboards) |k| if (eql(k.name, name)) return k;
    return null;
}

fn badBool(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8), value: []const u8) bool {
    return fail(gpa, out, "expected boolean value but got \"{s}\"", .{value});
}

fn setText(o: Id, value: []const u8) bool {
    const s = objc.nsString(value);
    defer objc.release(s);
    send(o, "setText:", .{s});
    return true;
}

/// A copy of the configuration of a button, for a change.
fn buttonConfig(button: Id) Id {
    const c = objc.call(fn (Id, Sel) callconv(.c) Id, button, "configuration", .{});
    const copy = objc.call(fn (Id, Sel) callconv(.c) Id, c, "copy", .{});
    return objc.call(fn (Id, Sel) callconv(.c) Id, copy, "autorelease", .{});
}
