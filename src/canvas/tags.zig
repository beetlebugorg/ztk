//! The `tagOrId` argument of the canvas: an item id, `all`, one tag, or
//! a tag expression with `!`, `&&`, `^`, `||`, and parentheses.
//!
//! A text is an expression when it has `&&`, `||`, `^`, or `!` outside a
//! pair of double quotes. Else it is one tag, also with a single `&`, a
//! single `|`, or parentheses in it, as in Tk.
//!
//! An expression goes through two steps. The scan, the rules of Tk, reads
//! it into tokens: a tag (with no quotes, or in double quotes with `\`
//! before a character to keep it), a `!` before a tag or a `(`, the open
//! and the close of parentheses, and the operators. It gives the errors of
//! Tk, with their words. A `)` at the top level ends the scan, and the end
//! of the text closes each open parenthesis. The parse then compiles the
//! tokens to a postfix program: `!` binds the tightest, then `&&`, then
//! `^`, then `||`, as in C.
//!
//! The scan follows `TagSearchScan` and `TagSearchScanExpr` of
//! generic/tkCanvas.c of Tk 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Op = union(enum) {
    tag: []const u8,
    not,
    @"and",
    xor,
    @"or",
};

pub const Query = union(enum) {
    all,
    id: u32,
    tag: []const u8,
    expr: []const Op,
};

pub const Error = error{
    MissingTag,
    BadOperator,
    MissingQuote,
    TooDeep,
    Unexpected,
    TooManyNot,
    EmptyQuote,
    SingleAnd,
    SingleOr,
    OutOfMemory,
};

/// The most levels of parentheses in one expression. The parser calls
/// itself for each level, so a text with no limit used the native stack
/// until the program ended.
pub const max_depth = 256;

pub fn message(e: Error) []const u8 {
    return switch (e) {
        error.MissingTag => "missing tag in tag search expression",
        error.BadOperator => "invalid boolean operator in tag search expression",
        error.MissingQuote => "missing endquote in tag search expression",
        error.TooDeep => "too many nested levels in tag search expression",
        error.Unexpected => "unexpected operator in tag search expression",
        error.TooManyNot => "too many '!' in tag search expression",
        error.EmptyQuote => "null quoted tag string in tag search expression",
        error.SingleAnd => "singleton '&' in tag search expression",
        error.SingleOr => "singleton '|' in tag search expression",
        error.OutOfMemory => "out of memory",
    };
}

/// The last word of the error code of Tk, after TK CANVAS SEARCH.
pub fn code(e: Error) []const u8 {
    return switch (e) {
        error.MissingTag => "NO_TAG",
        error.BadOperator => "BAD_OP",
        error.MissingQuote => "ENDQUOTE",
        error.TooDeep, error.TooManyNot => "COMPLEXITY",
        error.Unexpected => "UNEXPECTED",
        error.EmptyQuote => "EMPTY",
        error.SingleAnd, error.SingleOr => "INCOMPLETE_OP",
        error.OutOfMemory => "MEMORY",
    };
}

/// True when `text` is an expression: it has `&&`, `||`, `^`, or `!`
/// outside double quotes (TagSearchScan).
fn isExpr(text: []const u8) bool {
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (c == '"') {
            i += 1;
            while (i < text.len) : (i += 1) {
                if (text[i] == '\\') {
                    i += 1;
                    continue;
                }
                if (text[i] == '"') break;
            }
        } else if ((c == '&' and i + 1 < text.len and text[i + 1] == '&') or
            (c == '|' and i + 1 < text.len and text[i + 1] == '|') or c == '^' or c == '!') return true;
    }
    return false;
}

/// Parses a `tagOrId`. The tags point into `text` or into `a`.
pub fn parse(a: std.mem.Allocator, text: []const u8) Error!Query {
    if (text.len > 0 and std.ascii.isDigit(text[0])) {
        if (std.fmt.parseInt(u32, text, 10)) |id| return .{ .id = id } else |_| {}
    }
    if (std.mem.eql(u8, text, "all")) return .all;
    if (!isExpr(text)) return .{ .tag = text };
    var sc: Scanner = .{ .a = a, .s = text };
    try sc.scan(0);
    var p: Parser = .{ .a = a, .toks = sc.toks.items };
    try p.orExpr();
    return .{ .expr = try p.out.toOwnedSlice(a) };
}

const Tok = union(enum) {
    tag: []const u8,
    not,
    open,
    close,
    @"and",
    @"or",
    xor,
};

/// The scan of Tk: tags and operators in turn, with its errors.
const Scanner = struct {
    a: std.mem.Allocator,
    s: []const u8,
    i: usize = 0,
    toks: std.ArrayListUnmanaged(Tok) = .empty,

    fn white(c: u8) bool {
        return c == ' ' or c == '\t' or c == '\n' or c == '\r';
    }

    /// Reads to the end of the text, or to the `)` of a level that
    /// `depth` is more than 0 for (TagSearchScanExpr).
    fn scan(sc: *Scanner, depth: u32) Error!void {
        if (depth > max_depth) return error.TooDeep;
        var looking: u8 = 1;
        var found = false;
        while (sc.i < sc.s.len) {
            const c = sc.s[sc.i];
            sc.i += 1;
            if (looking > 0) switch (c) {
                ' ', '\t', '\n', '\r' => {},
                '!' => {
                    if (looking > 1) return error.TooManyNot;
                    looking += 1;
                    try sc.toks.append(sc.a, .not);
                },
                '(' => {
                    try sc.toks.append(sc.a, .open);
                    try sc.scan(depth + 1);
                    looking = 0;
                    found = true;
                },
                '"' => {
                    var tag: std.ArrayListUnmanaged(u8) = .empty;
                    var ended = false;
                    while (sc.i < sc.s.len) {
                        var ch = sc.s[sc.i];
                        sc.i += 1;
                        if (ch == '\\' and sc.i < sc.s.len) {
                            ch = sc.s[sc.i];
                            sc.i += 1;
                        } else if (ch == '"') {
                            ended = true;
                            break;
                        }
                        try tag.append(sc.a, ch);
                    }
                    if (!ended) return error.MissingQuote;
                    if (tag.items.len == 0) return error.EmptyQuote;
                    try sc.toks.append(sc.a, .{ .tag = tag.items });
                    looking = 0;
                    found = true;
                },
                '&', '|', '^', ')' => return error.Unexpected,
                else => {
                    const start = sc.i - 1;
                    while (sc.i < sc.s.len) : (sc.i += 1) switch (sc.s[sc.i]) {
                        '!', '&', '|', '^', '(', ')', '"' => break,
                        else => {},
                    };
                    var stop = sc.i;
                    while (stop > start and white(sc.s[stop - 1])) stop -= 1;
                    try sc.toks.append(sc.a, .{ .tag = sc.s[start..stop] });
                    looking = 0;
                    found = true;
                },
            } else switch (c) {
                ' ', '\t', '\n', '\r' => {},
                '&', '|' => {
                    if (sc.i >= sc.s.len or sc.s[sc.i] != c) return if (c == '&') error.SingleAnd else error.SingleOr;
                    sc.i += 1;
                    try sc.toks.append(sc.a, if (c == '&') .@"and" else .@"or");
                    looking = 1;
                },
                '^' => {
                    try sc.toks.append(sc.a, .xor);
                    looking = 1;
                },
                ')' => {
                    try sc.toks.append(sc.a, .close);
                    // At the top level, a close ends the scan, as in Tk.
                    if (depth == 0) sc.i = sc.s.len;
                    break;
                },
                else => return error.BadOperator,
            }
        }
        if (!(found and looking == 0)) return error.MissingTag;
    }
};

/// Compiles the tokens of a scan, which has checked their order, to a
/// postfix program.
const Parser = struct {
    a: std.mem.Allocator,
    toks: []const Tok,
    i: usize = 0,
    out: std.ArrayListUnmanaged(Op) = .empty,

    fn at(p: *Parser, t: std.meta.Tag(Tok)) bool {
        return p.i < p.toks.len and p.toks[p.i] == t;
    }

    fn orExpr(p: *Parser) Error!void {
        try p.xorExpr();
        while (p.at(.@"or")) {
            p.i += 1;
            try p.xorExpr();
            try p.out.append(p.a, .@"or");
        }
    }

    fn xorExpr(p: *Parser) Error!void {
        try p.andExpr();
        while (p.at(.xor)) {
            p.i += 1;
            try p.andExpr();
            try p.out.append(p.a, .xor);
        }
    }

    fn andExpr(p: *Parser) Error!void {
        try p.unary();
        while (p.at(.@"and")) {
            p.i += 1;
            try p.unary();
            try p.out.append(p.a, .@"and");
        }
    }

    fn unary(p: *Parser) Error!void {
        if (p.i >= p.toks.len) return error.MissingTag;
        const t = p.toks[p.i];
        p.i += 1;
        switch (t) {
            .not => {
                try p.unary();
                try p.out.append(p.a, .not);
            },
            .open => {
                try p.orExpr();
                if (p.at(.close)) p.i += 1;
            },
            .tag => |s| try p.out.append(p.a, .{ .tag = s }),
            else => return error.MissingTag,
        }
    }
};

/// Runs a compiled expression. `has` tells if the item has a tag.
pub fn eval(prog: []const Op, ctx: anytype, comptime has: fn (@TypeOf(ctx), []const u8) bool) bool {
    var stack: [64]bool = undefined;
    var n: usize = 0;
    for (prog) |op| switch (op) {
        .tag => |t| {
            if (n == stack.len) return false;
            stack[n] = has(ctx, t);
            n += 1;
        },
        .not => {
            if (n < 1) return false;
            stack[n - 1] = !stack[n - 1];
        },
        else => {
            if (n < 2) return false;
            const b = stack[n - 1];
            const x = stack[n - 2];
            n -= 1;
            stack[n - 1] = switch (op) {
                .@"and" => x and b,
                .@"or" => x or b,
                .xor => x != b,
                else => unreachable,
            };
        },
    };
    return n == 1 and stack[0];
}

const testing = std.testing;

fn hasIn(set: []const []const u8, t: []const u8) bool {
    for (set) |x| if (std.mem.eql(u8, x, t)) return true;
    return false;
}

test "canvas tags: expressions" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const item: []const []const u8 = &.{ "foo", "bar" };
    const cases = [_]struct { []const u8, bool }{
        .{ "foo&&bar", true },        .{ "foo&&!bar", false },          .{ "foo^bar", false },
        .{ "foo^baz", true },         .{ "!(foo||baz)", false },        .{ "baz||bar", true },
        .{ "(baz||foo)&&bar", true }, .{ "baz || bar && !foo", false }, .{ "\"foo\"&&bar", true },
    };
    for (cases) |c| {
        const q = try parse(a, c[0]);
        try testing.expectEqual(c[1], eval(q.expr, item, hasIn));
    }
    try testing.expectError(error.MissingTag, parse(a, "a &&"));
    try testing.expectError(error.MissingTag, parse(a, "!"));
    try testing.expectError(error.SingleAnd, parse(a, "a && b & c"));
    try testing.expectError(error.SingleOr, parse(a, "a || b | c"));
    try testing.expectError(error.Unexpected, parse(a, "&&c"));
    try testing.expectError(error.TooManyNot, parse(a, "!!c"));
    try testing.expectError(error.EmptyQuote, parse(a, "d&&\"\""));
    try testing.expectError(error.BadOperator, parse(a, "a&&\"x y\"z"));
    // A single `&` or `|`, and parentheses, with no operator of an
    // expression: one tag, as in Tk.
    try testing.expectEqual(Query{ .tag = "a & b" }, try parse(a, "a & b"));
    try testing.expectEqual(Query{ .tag = "t(x&y|z)" }, try parse(a, "t(x&y|z)"));
    // A `)` at the top level ends the scan.
    const q = try parse(a, "foo) && x");
    try testing.expectEqual(true, eval(q.expr, item, hasIn));
    try testing.expectEqual(Query{ .id = 12 }, try parse(a, "12"));
}

test "canvas tags: an expression has at most max_depth levels" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const item: []const []const u8 = &.{"foo"};
    // The limit of levels, with `!` before each parenthesis: a text with
    // parentheses and no operator is one tag.
    for ([_][]const u8{"(!"}) |unit| {
        var ok: std.ArrayListUnmanaged(u8) = .empty;
        for (0..max_depth / unit.len) |_| try ok.appendSlice(a, unit);
        try ok.appendSlice(a, "foo");
        const q = try parse(a, ok.items);
        // An even count of `!` keeps the tag, and 128 is even.
        try testing.expectEqual(true, eval(q.expr, item, hasIn));
        var deep: std.ArrayListUnmanaged(u8) = .empty;
        for (0..max_depth + 1) |_| try deep.appendSlice(a, unit);
        try deep.appendSlice(a, "foo");
        try testing.expectError(error.TooDeep, parse(a, deep.items));
    }
    // A text of 100,000 levels: an error, and no use of the native stack
    // for each one. Two `!` in a row are an error of Tk.
    var long: std.ArrayListUnmanaged(u8) = .empty;
    for (0..100_000) |_| try long.appendSlice(a, "(!");
    try testing.expectError(error.TooDeep, parse(a, long.items));
    @memset(long.items, '!');
    try testing.expectError(error.TooManyNot, parse(a, long.items));
    // Open parentheses with no operator: one tag.
    @memset(long.items, '(');
    try testing.expectEqual(Query{ .tag = long.items }, try parse(a, long.items));
    // A long expression with no nesting has no limit.
    var flat: std.ArrayListUnmanaged(u8) = .empty;
    for (0..5000) |_| try flat.appendSlice(a, "bar||");
    try flat.appendSlice(a, "foo");
    const q = try parse(a, flat.items);
    try testing.expectEqual(true, eval(q.expr, item, hasIn));
    try testing.expectEqualStrings("too many nested levels in tag search expression", message(error.TooDeep));
}
