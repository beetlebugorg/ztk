//! The CSS parser. It reads a stylesheet into rules, selectors,
//! declarations, and media conditions. It never fails on bad input. It
//! drops the bad part and records a diagnostic with a line number, as
//! CSS error recovery does: an invalid selector drops its rule, an
//! unknown property drops its declaration, and an unsupported at-rule
//! drops the rule. A sheet owns one arena that holds a copy of the
//! source and all slices. A block that the input leaves open at the end
//! counts as closed.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const tok = @import("token.zig");
const support = @import("support.zig");
const Token = tok.Token;

pub const Combinator = enum { none, descendant, child };

pub const Pseudo = enum {
    hover,
    active,
    focus,
    focus_visible,
    disabled,
    checked,
    read_only,
    invalid,
    indeterminate,
    window_inactive,
    root,
    /// ztk: a scrollbar or a view that scrolled a moment ago.
    scrolling,
    /// An entry with no text and a placeholder.
    placeholder_shown,
    /// A button with `-default active`: the default button of a dialog.
    default,
    /// ztk: `:scheme(dark)` and `:scheme(light)`, the color scheme that the
    /// window of the widget shows.
    scheme_dark,
    scheme_light,
};

pub const Compound = struct {
    /// How it joins the compound before it.
    combinator: Combinator = .none,
    /// Null for "*" or no type.
    type_name: ?[]const u8 = null,
    id: ?[]const u8 = null,
    classes: []const []const u8 = &.{},
    pseudos: []const Pseudo = &.{},
    /// The names of :state(name).
    states: []const []const u8 = &.{},
};

pub const Selector = struct {
    /// From left to right.
    compounds: []const Compound,
    /// The name after "::".
    part: ?[]const u8 = null,
    /// ids << 16 | classes << 8 | types
    specificity: u32,
};

pub const Prop = enum {
    color,
    background_color,
    background,
    border,
    border_width,
    border_color,
    border_radius,
    corner_shape,
    border_style,
    padding,
    padding_top,
    padding_right,
    padding_bottom,
    padding_left,
    font_family,
    font_size,
    font_weight,
    font_style,
    font_variant_numeric,
    width_hold,
    layout_animation,
    opacity,
    translate,
    scale,
    rotate,
    transform,
    transform_origin,
    box_shadow,
    outline,
    outline_offset,
    outline_color,
    outline_width,
    border_top_width,
    border_right_width,
    border_bottom_width,
    border_left_width,
    corner_flare,
    min_width,
    min_height,
    transition,
    animation,
    caret_color,
    cursor,
    text_align,
    text_overflow,
    text_decoration,
    backdrop,
    backdrop_filter,
    letter_spacing,
    line_height,
    display,
    flex_direction,
    flex_wrap,
    flex_flow,
    justify_content,
    align_items,
    align_content,
    align_self,
    gap,
    row_gap,
    column_gap,
    flex,
    flex_grow,
    flex_shrink,
    flex_basis,
    order,
    margin,
    margin_top,
    margin_right,
    margin_bottom,
    margin_left,
    width,
    height,
    max_width,
    max_height,
    overflow,
    overflow_x,
    overflow_y,
    grid_template_columns,
    grid_template_rows,
    grid_auto_columns,
    grid_auto_rows,
    grid_column,
    grid_row,
    grid_column_start,
    grid_column_end,
    grid_row_start,
    grid_row_end,
    grid_template_areas,
    grid_area,
    grid_auto_flow,
    justify_items,
    justify_self,
    aspect_ratio,
    container_type,
    container_name,
    container,
    custom,
};

pub const Decl = struct {
    prop: Prop,
    /// The property name. For `custom` it starts with "--".
    name: []const u8,
    /// The tokens of the value, with no outer white space.
    value: []const Token,
    line: u32,
};

/// `reduce` is true and `no-preference` is false.
fn reduceValue(v: []const u8) ?bool {
    if (std.ascii.eqlIgnoreCase(v, "reduce")) return true;
    if (std.ascii.eqlIgnoreCase(v, "no-preference")) return false;
    return null;
}

pub const Media = struct {
    /// prefers-color-scheme: dark is true, light is false.
    dark: ?bool = null,
    /// -ztk-platform
    platform: ?[]const u8 = null,
    /// min-width and max-width, in logical pixels: the width of the
    /// toplevel of the widget.
    min_width: ?f32 = null,
    max_width: ?f32 = null,
    /// min-height and max-height, in logical pixels: the height of the
    /// toplevel of the widget.
    min_height: ?f32 = null,
    max_height: ?f32 = null,
    /// pointer: coarse is true (a touch screen), fine is false.
    coarse: ?bool = null,
    /// -ztk-scrollbars: always is true (the scroll bars of the system
    /// always show), overlay is false.
    legacy_scrollbars: ?bool = null,
    /// prefers-contrast: more is true, no-preference is false.
    more_contrast: ?bool = null,
    /// prefers-reduced-transparency and prefers-reduced-motion: reduce is
    /// true, no-preference is false.
    less_transparency: ?bool = null,
    less_motion: ?bool = null,
    /// The rule stands in `@starting-style`: it is for the first frame of a
    /// widget only, as the start of its transition.
    starting: bool = false,
};

/// The condition of one `@container` rule (CSS Conditional Rules Level 5,
/// section 5.4): the name of the container, and limits in logical pixels
/// of its content box.
pub const Container = struct {
    name: ?[]const u8 = null,
    min_width: ?f32 = null,
    max_width: ?f32 = null,
    min_height: ?f32 = null,
    max_height: ?f32 = null,

    pub fn eql(a: *const Container, b: *const Container) bool {
        if ((a.name == null) != (b.name == null)) return false;
        if (a.name) |n| if (!std.mem.eql(u8, n, b.name.?)) return false;
        return std.meta.eql([4]?f32{ a.min_width, a.max_width, a.min_height, a.max_height }, [4]?f32{ b.min_width, b.max_width, b.min_height, b.max_height });
    }
};

pub const Rule = struct {
    selectors: []const Selector,
    decls: []const Decl,
    media: Media = .{},
    /// The conditions of the `@container` rules around the rule. Each one
    /// picks its own container, and all must hold.
    containers: []const Container = &.{},
    /// The position in the sheet.
    order: u32,
};

pub const Diagnostic = struct { line: u32, message: []const u8 };

/// One stop of a `@keyframes` rule: the offset from 0 to 1 and its declarations.
pub const KeyStop = struct { offset: f32, decls: []const Decl };

/// A `@keyframes` rule. The stops are sorted by offset.
pub const Keyframes = struct { name: []const u8, stops: []const KeyStop };

/// A `@font-face` rule: a family, the urls of `src` in their order, and
/// the weight and the slant when the rule gives them.
pub const FontFace = struct {
    family: []const u8,
    srcs: []const []const u8,
    weight: ?u16 = null,
    italic: ?bool = null,
    /// `font-smooth: never`: a pixel font. Each glyph draws with whole
    /// pixels, on whole pixels, and with no anti-aliasing.
    pixel: bool = false,
    line: u32,
};

pub const Sheet = struct {
    rules: []const Rule,
    keyframes: []const Keyframes = &.{},
    font_faces: []const FontFace = &.{},
    diagnostics: []const Diagnostic,
    arena: std.heap.ArenaAllocator,

    pub fn deinit(s: *Sheet) void {
        s.arena.deinit();
    }
};

const prop_names = [_]struct { []const u8, Prop }{
    .{ "color", .color },
    .{ "background-color", .background_color },
    .{ "background", .background },
    .{ "border", .border },
    .{ "border-width", .border_width },
    .{ "border-color", .border_color },
    .{ "border-radius", .border_radius },
    .{ "corner-shape", .corner_shape },
    .{ "border-style", .border_style },
    .{ "padding", .padding },
    .{ "padding-top", .padding_top },
    .{ "padding-right", .padding_right },
    .{ "padding-bottom", .padding_bottom },
    .{ "padding-left", .padding_left },
    .{ "font-family", .font_family },
    .{ "font-size", .font_size },
    .{ "font-weight", .font_weight },
    .{ "font-style", .font_style },
    .{ "font-variant-numeric", .font_variant_numeric },
    .{ "width-hold", .width_hold },
    .{ "layout-animation", .layout_animation },
    .{ "opacity", .opacity },
    .{ "translate", .translate },
    .{ "scale", .scale },
    .{ "rotate", .rotate },
    .{ "transform", .transform },
    .{ "transform-origin", .transform_origin },
    .{ "box-shadow", .box_shadow },
    .{ "outline", .outline },
    .{ "outline-offset", .outline_offset },
    .{ "outline-color", .outline_color },
    .{ "outline-width", .outline_width },
    .{ "border-top-width", .border_top_width },
    .{ "border-right-width", .border_right_width },
    .{ "border-bottom-width", .border_bottom_width },
    .{ "border-left-width", .border_left_width },
    .{ "corner-flare", .corner_flare },
    .{ "min-width", .min_width },
    .{ "min-height", .min_height },
    .{ "transition", .transition },
    .{ "animation", .animation },
    .{ "caret-color", .caret_color },
    .{ "cursor", .cursor },
    .{ "text-align", .text_align },
    .{ "text-overflow", .text_overflow },
    .{ "text-decoration", .text_decoration },
    .{ "text-decoration-line", .text_decoration },
    .{ "backdrop", .backdrop },
    .{ "backdrop-filter", .backdrop_filter },
    .{ "letter-spacing", .letter_spacing },
    .{ "line-height", .line_height },
    .{ "display", .display },
    .{ "flex-direction", .flex_direction },
    .{ "flex-wrap", .flex_wrap },
    .{ "flex-flow", .flex_flow },
    .{ "justify-content", .justify_content },
    .{ "align-items", .align_items },
    .{ "align-content", .align_content },
    .{ "align-self", .align_self },
    .{ "gap", .gap },
    .{ "row-gap", .row_gap },
    .{ "column-gap", .column_gap },
    .{ "flex", .flex },
    .{ "overflow", .overflow },
    .{ "overflow-x", .overflow_x },
    .{ "overflow-y", .overflow_y },
    .{ "grid-template-columns", .grid_template_columns },
    .{ "grid-template-rows", .grid_template_rows },
    .{ "grid-auto-columns", .grid_auto_columns },
    .{ "grid-auto-rows", .grid_auto_rows },
    .{ "grid-column", .grid_column },
    .{ "grid-row", .grid_row },
    .{ "grid-column-start", .grid_column_start },
    .{ "grid-column-end", .grid_column_end },
    .{ "grid-row-start", .grid_row_start },
    .{ "grid-row-end", .grid_row_end },
    .{ "grid-template-areas", .grid_template_areas },
    .{ "grid-area", .grid_area },
    .{ "grid-auto-flow", .grid_auto_flow },
    .{ "justify-items", .justify_items },
    .{ "justify-self", .justify_self },
    .{ "flex-grow", .flex_grow },
    .{ "flex-shrink", .flex_shrink },
    .{ "flex-basis", .flex_basis },
    .{ "order", .order },
    .{ "margin", .margin },
    .{ "margin-top", .margin_top },
    .{ "margin-right", .margin_right },
    .{ "margin-bottom", .margin_bottom },
    .{ "margin-left", .margin_left },
    .{ "width", .width },
    .{ "height", .height },
    .{ "max-width", .max_width },
    .{ "max-height", .max_height },
    .{ "aspect-ratio", .aspect_ratio },
    .{ "container-type", .container_type },
    .{ "container-name", .container_name },
    .{ "container", .container },
};

/// The property of a CSS name in any case, or null. A variable is no property here.
pub fn propOf(name: []const u8) ?Prop {
    for (prop_names) |pn| if (std.ascii.eqlIgnoreCase(pn[0], name)) return pn[1];
    return null;
}

/// False for the words that cannot be the name of a container.
pub fn nameOk(name: []const u8) bool {
    for ([_][]const u8{ "none", "and", "not", "or", "inherit", "initial" }) |w| if (std.ascii.eqlIgnoreCase(name, w)) return false;
    return true;
}

const pseudo_names = [_]struct { []const u8, Pseudo }{
    .{ "hover", .hover },
    .{ "active", .active },
    .{ "focus", .focus },
    .{ "focus-visible", .focus_visible },
    .{ "disabled", .disabled },
    .{ "checked", .checked },
    .{ "read-only", .read_only },
    .{ "invalid", .invalid },
    .{ "indeterminate", .indeterminate },
    .{ "window-inactive", .window_inactive },
    .{ "root", .root },
    .{ "scrolling", .scrolling },
    .{ "placeholder-shown", .placeholder_shown },
    .{ "default", .default },
};

const Err = std.mem.Allocator.Error;

/// The most `@media` blocks inside each other. Each level is a call on
/// the native stack and a scan of the block for its end.
const max_media_depth = 32;

const Parser = struct {
    a: std.mem.Allocator,
    toks: []const Token,
    lines: []const u32,
    pos: usize = 0,
    rules: std.ArrayListUnmanaged(Rule) = .empty,
    keyframes: std.ArrayListUnmanaged(Keyframes) = .empty,
    font_faces: std.ArrayListUnmanaged(FontFace) = .empty,
    diags: std.ArrayListUnmanaged(Diagnostic) = .empty,
    order: u32 = 0,
    /// The count of `@media` blocks around `pos`.
    media_depth: u32 = 0,
    /// The conditions of the `@container` rules around the position.
    containers: []const Container = &.{},

    fn diag(p: *Parser, line: u32, comptime fmt: []const u8, args: anytype) !void {
        const msg = try std.fmt.allocPrint(p.a, fmt, args);
        try p.diags.append(p.a, .{ .line = line, .message = msg });
    }

    fn lineAt(p: *const Parser, i: usize) u32 {
        return if (i < p.lines.len) p.lines[i] else if (p.lines.len > 0) p.lines[p.lines.len - 1] else 1;
    }

    fn skipWs(p: *Parser) void {
        while (p.pos < p.toks.len and p.toks[p.pos] == .whitespace) p.pos += 1;
    }

    /// The index after the token that closes the block that opens at `open`
    /// (a `{`). An unclosed block ends at the end of the input.
    fn blockEnd(p: *const Parser, open: usize) usize {
        var depth: usize = 0;
        var i = open;
        while (i < p.toks.len) : (i += 1) {
            switch (p.toks[i]) {
                .lbrace => depth += 1,
                .rbrace => {
                    depth -= 1;
                    if (depth == 0) return i + 1;
                },
                else => {},
            }
        }
        return p.toks.len;
    }

    fn parseSheet(p: *Parser) !void {
        try p.parseRules(.{}, p.toks.len);
    }

    fn parseRules(p: *Parser, media: Media, end: usize) Err!void {
        while (true) {
            p.skipWs();
            if (p.pos >= end) return;
            switch (p.toks[p.pos]) {
                .at_keyword => |name| try p.atRule(name, media, end),
                .rbrace, .semicolon => p.pos += 1,
                else => try p.styleRule(media, end),
            }
        }
    }

    fn atRule(p: *Parser, name: []const u8, media: Media, end: usize) Err!void {
        const line = p.lineAt(p.pos);
        p.pos += 1;
        const start = p.pos;
        // The prelude runs to a `{` or a `;`.
        while (p.pos < end and p.toks[p.pos] != .lbrace and p.toks[p.pos] != .semicolon) p.pos += 1;
        const prelude = p.toks[start..p.pos];
        const has_block = p.pos < end and p.toks[p.pos] == .lbrace;
        const block_end = if (has_block) @min(p.blockEnd(p.pos), end) else p.pos;
        const block_open = p.pos;
        if (has_block) {
            p.pos = block_end;
        } else if (p.pos < end) p.pos += 1;
        if (std.ascii.eqlIgnoreCase(name, "keyframes")) {
            if (!has_block) return p.diag(line, "@keyframes has no block", .{});
            const inner_end = if (block_end > block_open + 1 and p.toks[block_end - 1] == .rbrace) block_end - 1 else block_end;
            return p.keyframesRule(trimWs(prelude), block_open + 1, inner_end, line);
        }
        if (std.ascii.eqlIgnoreCase(name, "font-face")) {
            if (!has_block) return p.diag(line, "@font-face has no block", .{});
            const inner_end = if (block_end > block_open + 1 and p.toks[block_end - 1] == .rbrace) block_end - 1 else block_end;
            return p.fontFaceRule(block_open + 1, inner_end, line);
        }
        if (std.ascii.eqlIgnoreCase(name, "starting-style")) {
            // The rules of the block give the style from which a new widget
            // starts. Its `transition` then moves it to its true style.
            if (!has_block) return p.diag(line, "@starting-style has no block", .{});
            if (trimWs(prelude).len != 0) return p.diag(line, "@starting-style takes no condition", .{});
            if (p.media_depth == max_media_depth) return p.diag(line, "@media blocks are nested more than {d} levels deep", .{max_media_depth});
            var m = media;
            m.starting = true;
            const inner_end = if (block_end > block_open + 1 and p.toks[block_end - 1] == .rbrace) block_end - 1 else block_end;
            const saved = p.pos;
            p.pos = block_open + 1;
            p.media_depth += 1;
            defer p.media_depth -= 1;
            try p.parseRules(m, inner_end);
            p.pos = saved;
            return;
        }
        const query = std.ascii.eqlIgnoreCase(name, "container");
        if (!query and !std.ascii.eqlIgnoreCase(name, "media")) {
            return p.diag(line, "unsupported at-rule @{s}", .{name});
        }
        if (!has_block) return p.diag(line, "@{s} has no block", .{if (query) "container" else "media"});
        if (p.media_depth == max_media_depth) return p.diag(line, "@media blocks are nested more than {d} levels deep", .{max_media_depth});
        var m = media;
        const around = p.containers;
        defer p.containers = around;
        if (query) {
            const c = containerCondition(trimWs(prelude)) orelse return p.diag(line, "unsupported container condition", .{});
            p.containers = try std.mem.concat(p.a, Container, &.{ around, &.{c} });
        } else if (!try p.mediaCondition(prelude, &m)) {
            return p.diag(line, "unsupported media condition", .{});
        }
        // Parse the rules inside the block.
        const inner_end = if (block_end > block_open + 1 and p.toks[block_end - 1] == .rbrace) block_end - 1 else block_end;
        const saved = p.pos;
        p.pos = block_open + 1;
        p.media_depth += 1;
        defer p.media_depth -= 1;
        try p.parseRules(m, inner_end);
        p.pos = saved;
    }

    /// `@font-face { font-family: F; src: url(f.ttf), url(f.otf); font-weight: bold; font-style: italic }`
    fn fontFaceRule(p: *Parser, start: usize, end: usize, line: u32) Err!void {
        var face: FontFace = .{ .family = "", .srcs = &.{}, .line = line };
        var srcs: std.ArrayListUnmanaged([]const u8) = .empty;
        var i = start;
        while (i < end) {
            var stop = i;
            while (stop < end and p.toks[stop] != .semicolon) stop += 1;
            const decl = trimWs(p.toks[i..stop]);
            const dline = p.lineAt(i);
            i = stop + 1;
            if (decl.len == 0) continue;
            const after = if (decl.len > 1) trimWs(decl[1..]) else decl[0..0];
            if (decl[0] != .ident or after.len == 0 or after[0] != .colon) {
                try p.diag(dline, "bad declaration in @font-face", .{});
                continue;
            }
            const prop = decl[0].ident;
            const value = trimWs(after[1..]);
            if (std.ascii.eqlIgnoreCase(prop, "font-family")) {
                if (value.len == 1 and value[0] == .string) {
                    face.family = value[0].string;
                } else {
                    // An unquoted family is its words with one space between.
                    var words: std.ArrayListUnmanaged(u8) = .empty;
                    for (value) |t| switch (t) {
                        .ident => |w| {
                            if (words.items.len > 0) try words.append(p.a, ' ');
                            try words.appendSlice(p.a, w);
                        },
                        .whitespace => {},
                        else => {
                            words.clearRetainingCapacity();
                            break;
                        },
                    };
                    face.family = words.items;
                }
            } else if (std.ascii.eqlIgnoreCase(prop, "src")) {
                var k: usize = 0;
                while (k < value.len) : (k += 1) switch (value[k]) {
                    .string => |s| try srcs.append(p.a, s),
                    .function => |f| if (std.ascii.eqlIgnoreCase(f, "url")) {
                        var j = k + 1;
                        while (j < value.len and value[j] == .whitespace) j += 1;
                        if (j < value.len and value[j] == .string) try srcs.append(p.a, value[j].string);
                        while (j < value.len and value[j] != .rparen) j += 1;
                        k = j;
                    } else {
                        // `format(...)` and `local(...)`: the url before it counts.
                        while (k < value.len and value[k] != .rparen) k += 1;
                    },
                    else => {},
                };
            } else if (std.ascii.eqlIgnoreCase(prop, "font-weight")) {
                face.weight = if (value.len == 1) switch (value[0]) {
                    .number => |n| if (n >= 1 and n <= 1000) @intFromFloat(n) else null,
                    .ident => |w| if (std.ascii.eqlIgnoreCase(w, "bold")) 700 else if (std.ascii.eqlIgnoreCase(w, "normal")) 400 else null,
                    else => null,
                } else null;
                if (face.weight == null) try p.diag(dline, "bad font-weight in @font-face", .{});
            } else if (std.ascii.eqlIgnoreCase(prop, "font-style")) {
                face.italic = if (value.len == 1 and value[0] == .ident) (if (std.ascii.eqlIgnoreCase(value[0].ident, "italic") or std.ascii.eqlIgnoreCase(value[0].ident, "oblique")) true else if (std.ascii.eqlIgnoreCase(value[0].ident, "normal")) false else null) else null;
                if (face.italic == null) try p.diag(dline, "bad font-style in @font-face", .{});
            } else if (std.ascii.eqlIgnoreCase(prop, "font-smooth")) {
                const never = value.len == 1 and value[0] == .ident and std.ascii.eqlIgnoreCase(value[0].ident, "never");
                const auto = value.len == 1 and value[0] == .ident and (std.ascii.eqlIgnoreCase(value[0].ident, "auto") or std.ascii.eqlIgnoreCase(value[0].ident, "always"));
                if (!never and !auto) try p.diag(dline, "bad font-smooth in @font-face: must be auto, always, or never", .{});
                face.pixel = never;
            } else {
                try p.diag(dline, "unsupported property {s} in @font-face", .{prop});
            }
        }
        if (face.family.len == 0) return p.diag(line, "@font-face has no font-family", .{});
        if (srcs.items.len == 0) return p.diag(line, "@font-face has no url in src", .{});
        face.srcs = srcs.items;
        try p.font_faces.append(p.a, face);
    }

    /// `@keyframes name { from { ... } 50% { ... } to { ... } }`
    fn keyframesRule(p: *Parser, prelude: []const Token, start: usize, end: usize, line: u32) Err!void {
        if (prelude.len != 1 or (prelude[0] != .ident and prelude[0] != .string)) return p.diag(line, "@keyframes needs one name", .{});
        const kname = if (prelude[0] == .ident) prelude[0].ident else prelude[0].string;
        var stops: std.ArrayListUnmanaged(KeyStop) = .empty;
        var i = start;
        while (i < end) {
            while (i < end and p.toks[i] == .whitespace) i += 1;
            if (i >= end) break;
            const sel_start = i;
            while (i < end and p.toks[i] != .lbrace) i += 1;
            if (i >= end) break;
            const open = i;
            const close = @min(p.blockEnd(open), end);
            const inner = if (close > open + 1 and p.toks[close - 1] == .rbrace) close - 1 else close;
            const decls = try p.declarations(p.toks[open + 1 .. inner], p.lines[@min(open + 1, p.lines.len)..@min(inner, p.lines.len)]);
            // The selector is a list of `from`, `to`, and percentages.
            for (p.toks[sel_start..open]) |t| {
                const off: ?f32 = switch (t) {
                    .ident => |n| if (std.ascii.eqlIgnoreCase(n, "from")) 0 else if (std.ascii.eqlIgnoreCase(n, "to")) 1 else null,
                    .percentage => |v| std.math.clamp(v / 100, 0, 1),
                    else => null,
                };
                if (off) |o| try stops.append(p.a, .{ .offset = o, .decls = decls });
            }
            i = close;
        }
        sort.stable(KeyStop, stops.items, {}, struct {
            fn less(_: void, a: KeyStop, b: KeyStop) bool {
                return a.offset < b.offset;
            }
        }.less);
        try p.keyframes.append(p.a, .{ .name = kname, .stops = stops.items });
    }

    /// The limit of a size feature in `m`, or null for another feature.
    fn sizeFeature(m: anytype, feature: []const u8) ?*?f32 {
        const eq = std.ascii.eqlIgnoreCase;
        if (eq(feature, "min-width")) return &m.min_width;
        if (eq(feature, "max-width")) return &m.max_width;
        if (eq(feature, "min-height")) return &m.min_height;
        if (eq(feature, "max-height")) return &m.max_height;
        return null;
    }

    /// The value of a size feature: a length in px, or 0 with no unit.
    fn pxValue(value: Token) ?f32 {
        const v: f32 = switch (value) {
            .dimension => |d| if (std.ascii.eqlIgnoreCase(d.unit, "px")) d.value else return null,
            .number => |n| if (n == 0) 0 else return null,
            else => return null,
        };
        return if (std.math.isFinite(v) and v >= 0) v else null;
    }

    /// The feature `( name : value )` at `i`. Moves `i` past its ")".
    fn featureAt(prelude: []const Token, i: *usize) ?struct { name: []const u8, value: Token } {
        var part: [5]Token = undefined;
        var n: usize = 0;
        var j = i.*;
        while (n < 5) : (j += 1) {
            if (j >= prelude.len) return null;
            if (prelude[j] == .whitespace) continue;
            part[n] = prelude[j];
            n += 1;
        }
        if (part[0] != .lparen or part[1] != .ident or part[2] != .colon or part[4] != .rparen) return null;
        i.* = j;
        return .{ .name = part[1].ident, .value = part[3] };
    }

    /// The condition of `@container`: a name, size features joined by
    /// `and`, or both. Null for a condition outside this subset.
    fn containerCondition(prelude: []const Token) ?Container {
        var c: Container = .{};
        var i: usize = 0;
        if (prelude.len > 0 and prelude[0] == .ident) {
            if (!nameOk(prelude[0].ident)) return null;
            c.name = prelude[0].ident;
            i = 1;
        }
        var any = false;
        while (true) {
            while (i < prelude.len and prelude[i] == .whitespace) i += 1;
            if (i >= prelude.len) return if (any or c.name != null) c else null;
            if (any) {
                if (prelude[i] != .ident or !std.ascii.eqlIgnoreCase(prelude[i].ident, "and")) return null;
                i += 1;
            }
            const f = featureAt(prelude, &i) orelse return null;
            const slot = sizeFeature(&c, f.name) orelse return null;
            slot.* = pxValue(f.value) orelse return null;
            any = true;
        }
    }

    fn mediaCondition(p: *Parser, prelude: []const Token, m: *Media) !bool {
        _ = p;
        var i: usize = 0;
        var any = false;
        while (true) {
            while (i < prelude.len and prelude[i] == .whitespace) i += 1;
            if (i >= prelude.len) return any;
            if (any) {
                if (prelude[i] != .ident or !std.ascii.eqlIgnoreCase(prelude[i].ident, "and")) return false;
                i += 1;
                while (i < prelude.len and prelude[i] == .whitespace) i += 1;
            }
            const f = featureAt(prelude, &i) orelse return false;
            const feature = f.name;
            const value_tok = f.value;
            if (sizeFeature(m, feature)) |slot| {
                slot.* = pxValue(value_tok) orelse return false;
                any = true;
                continue;
            }
            if (value_tok != .ident) return false;
            const value = value_tok.ident;
            if (std.ascii.eqlIgnoreCase(feature, "pointer")) {
                if (std.ascii.eqlIgnoreCase(value, "coarse")) m.coarse = true else if (std.ascii.eqlIgnoreCase(value, "fine")) m.coarse = false else return false;
                any = true;
                continue;
            }
            if (std.ascii.eqlIgnoreCase(feature, "prefers-color-scheme")) {
                if (std.ascii.eqlIgnoreCase(value, "dark")) m.dark = true else if (std.ascii.eqlIgnoreCase(value, "light")) m.dark = false else return false;
            } else if (std.ascii.eqlIgnoreCase(feature, "prefers-contrast")) {
                if (std.ascii.eqlIgnoreCase(value, "more")) m.more_contrast = true else if (std.ascii.eqlIgnoreCase(value, "no-preference")) m.more_contrast = false else return false;
            } else if (std.ascii.eqlIgnoreCase(feature, "prefers-reduced-transparency")) {
                m.less_transparency = reduceValue(value) orelse return false;
            } else if (std.ascii.eqlIgnoreCase(feature, "prefers-reduced-motion")) {
                m.less_motion = reduceValue(value) orelse return false;
            } else if (std.ascii.eqlIgnoreCase(feature, "-ztk-platform")) {
                m.platform = value;
            } else if (std.ascii.eqlIgnoreCase(feature, "-ztk-scrollbars")) {
                if (std.ascii.eqlIgnoreCase(value, "always")) m.legacy_scrollbars = true else if (std.ascii.eqlIgnoreCase(value, "overlay")) m.legacy_scrollbars = false else return false;
            } else return false;
            any = true;
        }
    }

    fn styleRule(p: *Parser, media: Media, end: usize) !void {
        const line = p.lineAt(p.pos);
        const start = p.pos;
        while (p.pos < end and p.toks[p.pos] != .lbrace) p.pos += 1;
        if (p.pos >= end) {
            try p.diag(line, "a rule has no block", .{});
            return;
        }
        const prelude = p.toks[start..p.pos];
        const open = p.pos;
        const close = @min(p.blockEnd(open), end);
        p.pos = close;
        const inner_end = if (close > open + 1 and p.toks[close - 1] == .rbrace) close - 1 else close;
        const body = p.toks[open + 1 .. inner_end];
        const body_lines = p.lines[@min(open + 1, p.lines.len)..@min(inner_end, p.lines.len)];
        const sels = (try p.selectorList(prelude, line)) orelse return;
        const decls = try p.declarations(body, body_lines);
        try p.rules.append(p.a, .{ .selectors = sels, .decls = decls, .media = media, .containers = p.containers, .order = p.order });
        p.order += 1;
    }

    // ---- selectors ----

    fn selectorList(p: *Parser, prelude: []const Token, line: u32) !?[]const Selector {
        var list: std.ArrayListUnmanaged(Selector) = .empty;
        var start: usize = 0;
        var i: usize = 0;
        while (i <= prelude.len) : (i += 1) {
            if (i == prelude.len or prelude[i] == .comma) {
                const sel = (try p.selector(prelude[start..i], line)) orelse return null;
                try list.append(p.a, sel);
                start = i + 1;
            }
        }
        return list.items;
    }

    fn trimWs(t: []const Token) []const Token {
        var a: usize = 0;
        var b = t.len;
        while (a < b and t[a] == .whitespace) a += 1;
        while (b > a and t[b - 1] == .whitespace) b -= 1;
        return t[a..b];
    }

    fn selector(p: *Parser, raw: []const Token, line: u32) !?Selector {
        const t = trimWs(raw);
        if (t.len == 0) {
            try p.diag(line, "empty selector", .{});
            return null;
        }
        var compounds: std.ArrayListUnmanaged(Compound) = .empty;
        var classes: std.ArrayListUnmanaged([]const u8) = .empty;
        var pseudos: std.ArrayListUnmanaged(Pseudo) = .empty;
        var states: std.ArrayListUnmanaged([]const u8) = .empty;
        var cur: Compound = .{};
        var have_any = false;
        var part: ?[]const u8 = null;
        var combinator: Combinator = .none;
        var ids: u32 = 0;
        var cls: u32 = 0;
        var types: u32 = 0;
        var i: usize = 0;
        while (i < t.len) {
            if (part != null) {
                try p.diag(line, "a part must be last in a selector", .{});
                return null;
            }
            switch (t[i]) {
                .whitespace => {
                    // End of the compound.
                    if (!have_any) return null;
                    try p.finish(&compounds, &cur, &classes, &pseudos, &states, combinator);
                    have_any = false;
                    combinator = .descendant;
                    i += 1;
                    while (i < t.len and t[i] == .whitespace) i += 1;
                    if (i < t.len and t[i] == .delim and t[i].delim == '>') {
                        combinator = .child;
                        i += 1;
                        while (i < t.len and t[i] == .whitespace) i += 1;
                    }
                    if (i >= t.len) {
                        try p.diag(line, "a selector ends in a combinator", .{});
                        return null;
                    }
                },
                .delim => |d| {
                    if (d == '*' and !have_any) {
                        have_any = true;
                        i += 1;
                    } else if (d == '.' and i + 1 < t.len and t[i + 1] == .ident) {
                        try classes.append(p.a, t[i + 1].ident);
                        cls += 1;
                        have_any = true;
                        i += 2;
                    } else if (d == '>') {
                        if (!have_any) {
                            try p.diag(line, "a selector starts with a combinator", .{});
                            return null;
                        }
                        try p.finish(&compounds, &cur, &classes, &pseudos, &states, combinator);
                        have_any = false;
                        combinator = .child;
                        i += 1;
                        while (i < t.len and t[i] == .whitespace) i += 1;
                        if (i >= t.len) {
                            try p.diag(line, "a selector ends in a combinator", .{});
                            return null;
                        }
                    } else {
                        try p.diag(line, "unsupported selector syntax", .{});
                        return null;
                    }
                },
                .ident => |name| {
                    if (have_any) {
                        try p.diag(line, "unsupported selector syntax", .{});
                        return null;
                    }
                    cur.type_name = name;
                    types += 1;
                    have_any = true;
                    i += 1;
                },
                .hash => |name| {
                    if (cur.id != null) {
                        try p.diag(line, "two ids in one compound", .{});
                        return null;
                    }
                    cur.id = name;
                    ids += 1;
                    have_any = true;
                    i += 1;
                },
                .colon => {
                    if (i + 1 >= t.len) return null;
                    switch (t[i + 1]) {
                        .colon => {
                            if (i + 2 >= t.len or t[i + 2] != .ident) {
                                try p.diag(line, "a part needs a name", .{});
                                return null;
                            }
                            part = t[i + 2].ident;
                            types += 1;
                            have_any = true;
                            i += 3;
                        },
                        .ident => |name| {
                            const ps = for (pseudo_names) |pn| {
                                if (std.ascii.eqlIgnoreCase(pn[0], name)) break pn[1];
                            } else {
                                try p.diag(line, "unknown pseudo-class :{s}", .{name});
                                return null;
                            };
                            try pseudos.append(p.a, ps);
                            cls += 1;
                            have_any = true;
                            i += 2;
                        },
                        .function => |name| {
                            if (std.ascii.eqlIgnoreCase(name, "scheme")) {
                                const word: []const u8 = if (i + 3 < t.len and t[i + 2] == .ident and t[i + 3] == .rparen) t[i + 2].ident else "";
                                const dark = std.ascii.eqlIgnoreCase(word, "dark");
                                if (!dark and !std.ascii.eqlIgnoreCase(word, "light")) {
                                    try p.diag(line, ":scheme() takes dark or light", .{});
                                    return null;
                                }
                                try pseudos.append(p.a, if (dark) .scheme_dark else .scheme_light);
                                cls += 1;
                                have_any = true;
                                i += 4;
                                continue;
                            }
                            // `:state(!name)` matches a widget without the state.
                            const neg = i + 3 < t.len and t[i + 2] == .delim and t[i + 2].delim == '!';
                            const k = i + 2 + @intFromBool(neg);
                            if (!std.ascii.eqlIgnoreCase(name, "state") or k + 2 > t.len or t[k] != .ident or t[k + 1] != .rparen) {
                                try p.diag(line, "unknown functional pseudo-class :{s}()", .{name});
                                return null;
                            }
                            try states.append(p.a, if (neg) try std.fmt.allocPrint(p.a, "!{s}", .{t[k].ident}) else t[k].ident);
                            cls += 1;
                            have_any = true;
                            i = k + 2;
                        },
                        else => {
                            try p.diag(line, "bad pseudo-class", .{});
                            return null;
                        },
                    }
                },
                else => {
                    try p.diag(line, "unsupported selector syntax", .{});
                    return null;
                },
            }
        }
        if (!have_any) return null;
        try p.finish(&compounds, &cur, &classes, &pseudos, &states, combinator);
        return .{
            .compounds = compounds.items,
            .part = part,
            .specificity = (ids << 16) | (@as(u32, @min(cls, 255)) << 8) | @as(u32, @min(types, 255)),
        };
    }

    fn finish(
        p: *Parser,
        compounds: *std.ArrayListUnmanaged(Compound),
        cur: *Compound,
        classes: *std.ArrayListUnmanaged([]const u8),
        pseudos: *std.ArrayListUnmanaged(Pseudo),
        states: *std.ArrayListUnmanaged([]const u8),
        combinator: Combinator,
    ) !void {
        cur.combinator = combinator;
        cur.classes = classes.items;
        cur.pseudos = pseudos.items;
        cur.states = states.items;
        try compounds.append(p.a, cur.*);
        cur.* = .{};
        classes.* = .empty;
        pseudos.* = .empty;
        states.* = .empty;
    }

    // ---- declarations ----

    fn declarations(p: *Parser, body: []const Token, lines: []const u32) ![]const Decl {
        var out: std.ArrayListUnmanaged(Decl) = .empty;
        var start: usize = 0;
        var depth: usize = 0;
        var i: usize = 0;
        while (i <= body.len) : (i += 1) {
            if (i < body.len) {
                switch (body[i]) {
                    .lparen, .lbracket, .lbrace => depth += 1,
                    .rparen, .rbracket, .rbrace => depth -|= 1,
                    else => {},
                }
            }
            if (i == body.len or (body[i] == .semicolon and depth == 0)) {
                var first = start;
                while (first < i and body[first] == .whitespace) first += 1;
                const line: u32 = if (first < lines.len) lines[first] else if (lines.len > 0) lines[lines.len - 1] else 1;
                try p.declaration(&out, trimWs(body[start..i]), line);
                start = i + 1;
            }
        }
        return out.items;
    }

    fn declaration(p: *Parser, out: *std.ArrayListUnmanaged(Decl), t: []const Token, line: u32) !void {
        if (t.len == 0) return;
        if (t[0] != .ident) {
            try p.diag(line, "a declaration has no name", .{});
            return;
        }
        const name = t[0].ident;
        var i: usize = 1;
        while (i < t.len and t[i] == .whitespace) i += 1;
        if (i >= t.len or t[i] != .colon) {
            try p.diag(line, "a declaration of {s} has no colon", .{name});
            return;
        }
        const value = trimWs(t[i + 1 ..]);
        // `!important` is not supported: the declaration gets a diagnostic.
        if (value.len >= 2) {
            var k = value.len;
            while (k > 0 and value[k - 1] == .whitespace) k -= 1;
            if (k >= 2 and value[k - 1] == .ident and std.ascii.eqlIgnoreCase(value[k - 1].ident, "important")) {
                var j = k - 1;
                while (j > 0 and value[j - 1] == .whitespace) j -= 1;
                if (j > 0 and value[j - 1] == .delim and value[j - 1].delim == '!') {
                    try p.diag(line, "!important is not supported ({s})", .{name});
                    return;
                }
            }
        }
        var prop: ?Prop = null;
        if (std.mem.startsWith(u8, name, "--")) {
            prop = .custom;
        } else prop = propOf(name);
        const pr = prop orelse {
            try p.diag(line, "unknown property {s}", .{name});
            return;
        };
        // A value that ztk does not support keeps its declaration, so an
        // earlier value does not win in its place.
        var buf: [160]u8 = undefined;
        if (support.check(&buf, name, pr, value)) |msg| try p.diag(line, "{s}", .{msg});
        try out.append(p.a, .{ .prop = pr, .name = name, .value = value, .line = line });
    }
};

pub fn parse(gpa: std.mem.Allocator, src: []const u8) std.mem.Allocator.Error!Sheet {
    var arena = std.heap.ArenaAllocator.init(gpa);
    errdefer arena.deinit();
    const a = arena.allocator();
    const copy = try a.dupe(u8, src);
    var tz: tok.Tokenizer = .{ .src = copy, .alloc = a };
    var toks: std.ArrayListUnmanaged(Token) = .empty;
    var lines: std.ArrayListUnmanaged(u32) = .empty;
    while (true) {
        const line = tz.line;
        const t = tz.next();
        if (t == .eof) break;
        try toks.append(a, t);
        try lines.append(a, line);
    }
    var p: Parser = .{ .a = a, .toks = toks.items, .lines = lines.items };
    try p.parseSheet();
    return .{ .rules = p.rules.items, .keyframes = p.keyframes.items, .font_faces = p.font_faces.items, .diagnostics = p.diags.items, .arena = arena };
}
