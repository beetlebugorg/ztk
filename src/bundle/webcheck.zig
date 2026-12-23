//! The check of an app for the web build (`ztk bundle --target web`,
//! ztk#1025): the parts of the app that a page does not have.
//!
//! `rules` is the table of the check: the commands, what the web build
//! does in their place, and the fix. The same table is in
//! `docs/web-port.md`, and a test checks that each rule is a row of it.
//!
//! `scan` reads each script for the words of the rules at the place of
//! a command: the start of a line, after `;` or `[`, and after `{` when
//! the brace starts a script (the body of a command, or the value of an
//! option such as `-command`, but not of `-text`). The braces of the
//! value of `set`, `variable`, `list`, `lappend`, `dict`, `array`, and
//! `string`, and of an option that is no script, hold text, also in the
//! braces and brackets inside them. `foreach`, `lmap`, `proc`, and
//! `dict for`, `map`, `update`, and `with` have one script, their last
//! word: their other braces hold data (`scriptByPlace`, ztk#2467). In
//! `switch`, only the bodies are scripts, in the braced list and in the
//! form with no braces (`switchPlace`); the patterns are data. A
//! word in a comment is no finding.
//! The braces of an expression (`if`, `elseif`, `while`, `expr`) hold
//! text in their inner braces, and a script in their brackets.
//! `$env(` and `::env` are findings at any place. For `file`, the second
//! word decides: the web build has the path forms of `file`. `clock` is
//! no finding: the page gives the time and the zone (ztk#1057). For
//! `open`, the arguments decide: the web build opens the files of the app to read
//! (ztk#1047), so a pipe and a mode that writes are findings.
//!
//! The check also runs the app (`run` of `bundle.zig`). The run gives
//! each error with its stack as a record, and `parseRun` makes a finding
//! of each. The file and the line come from the innermost frame of the
//! stack with a place in the app: `(file "//zipfs:/app/NAME" line N)`,
//! or `(procedure "NAME" line N)` with the line of `proc NAME` in a file
//! of the app. A finding of the run at the line of a finding of the scan
//! is the same finding.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Rule = struct {
    /// The command words, as the scan finds them.
    words: []const []const u8,
    /// For `file`: the second words that are findings, or,
    /// with `allowed`, the second words that are no finding.
    subs: []const []const u8 = &.{},
    allowed: bool = false,
    /// For `open`: the arguments decide (`openFinds`).
    args: ?*const fn (text: []const u8, after: usize) bool = null,
    /// The cells of the row of `docs/web-port.md`.
    uses: []const u8,
    does: []const u8,
    fix: []const u8,
};

pub const rules = [_]Rule{
    .{
        .words = &.{"open"},
        .args = openFinds,
        .uses = "`open` of a file to write, `open |COMMAND`",
        .does = "An error: `open` reads the files of the app, with the mode `r` or `rb`.",
        .fix = "Keep what the app writes in a variable, which the page can get with `app.eval`. Do the work of a pipe in the page.",
    },
    .{
        .words = &.{ "seek", "tell", "fconfigure", "fcopy", "fblocked", "fileevent", "flush", "chan" },
        .uses = "`fconfigure`, `seek`, `tell`, `flush`, `chan`, and the other commands of channels",
        .does = "Not there: a channel has `read`, `gets`, `eof`, and `close`.",
        .fix = "Read the file with `read`, and work on its text. `puts` goes to the page at once, with no `flush`.",
    },
    .{
        .words = &.{ "glob", "pwd", "cd" },
        .uses = "`glob`, `pwd`, `cd`",
        .does = "Not there: the web build has no file system.",
        .fix = "Name the files of the app in the script, and make their paths from `[file dirname [info script]]`.",
    },
    .{
        .words = &.{"file"},
        .subs = &.{ "dirname", "tail", "join", "split", "extension", "rootname", "exists", "isfile" },
        .allowed = true,
        .uses = "`file normalize`, `file readable`, `file mtime`, and the other forms of `file` that read the disk",
        .does = "Not there: `file` has `dirname`, `tail`, `join`, `split`, `extension`, `rootname`, and `exists` and `isfile` for the files of the app.",
        .fix = "Use `[file dirname [info script]]` for the folder of the app.",
    },
    .{
        .words = &.{ "exec", "socket" },
        .uses = "`exec`, `socket`",
        .does = "Not there: a page runs no process and opens no socket.",
        .fix = "Do the work in the page, and give the result to the app with `app.eval`.",
    },
    .{
        .words = &.{"env"},
        .uses = "`env`, `$env(NAME)`, `::env`",
        .does = "Not there: a page has no environment.",
        .fix = "Give each setting to the app with the option `script` of `mount`.",
    },
    .{
        .words = &.{ "tk_getOpenFile", "tk_getSaveFile", "tk_chooseDirectory" },
        .uses = "`tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory`",
        .does = "With no capability `file`, the error `the file dialogs need the file capability`.",
        .fix = "Give the app the capability `file`: `--allow file,channels` of `ztk bundle`, or `allow: [\"file\"]` of `mount`.",
    },
    .{
        .words = &.{"toplevel"},
        .uses = "`toplevel`",
        .does = "No canvas: the page shows only the window of `.`.",
        .fix = "Show the content in a frame of `.`, or in a dialog of ztk.",
    },
};

/// The index of the rule of the errors of the run.
pub const run_rule: usize = rules.len;

pub const Finding = struct {
    file: []const u8,
    line: u32,
    /// The source line, with no space at the ends.
    source: []const u8,
    /// The command word, or the first line of the error of the run.
    what: []const u8,
    /// An index of `rules`, or `run_rule`.
    rule: usize,
    /// The stack of an error of the run.
    stack: []const u8 = "",
};

/// The options whose value is a script.
const script_options = [_][]const u8{ "-command", "-xscrollcommand", "-yscrollcommand", "-validatecommand", "-invalidcommand", "-postcommand", "-tearoffcommand" };

fn isWordChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == ':';
}

/// The word that starts at `text[i]`, up to a space or a Tcl special.
fn wordAt(text: []const u8, i: usize) []const u8 {
    var j = i;
    while (j < text.len and isWordChar(text[j])) j += 1;
    return text[i..j];
}

/// The word before the brace at `i`, or "".
fn wordBefore(text: []const u8, i: usize) []const u8 {
    var j = i;
    while (j > 0 and (text[j - 1] == ' ' or text[j - 1] == '\t')) j -= 1;
    const end = j;
    while (j > 0 and !std.ascii.isWhitespace(text[j - 1]) and text[j - 1] != '[' and text[j - 1] != ';') j -= 1;
    return text[j..end];
}

/// True when the brace at `i` starts a script: after an option of a
/// script, or after a word that is no option.
fn braceStartsScript(text: []const u8, i: usize) bool {
    const before = wordBefore(text, i);
    if (before.len == 0) return true;
    if (before[0] == '-') {
        for (script_options) |o| if (std.mem.eql(u8, before, o)) return true;
        return false;
    }
    return true;
}

/// True when the brace at `i` holds an expression: the condition of
/// `if`, `elseif`, and `while`, and the argument of `expr`.
fn isExprBrace(text: []const u8, i: usize) bool {
    const w = wordBefore(text, i);
    const name = if (std.mem.startsWith(u8, w, "::")) w[2..] else w;
    for ([_][]const u8{ "if", "elseif", "while", "expr" }) |x| if (std.mem.eql(u8, name, x)) return true;
    return false;
}

/// The commands whose only script is their last word: the body of
/// `foreach`, `lmap`, `proc`, and `dict for`, `dict map`, `dict update`,
/// and `dict with`. Their other braces hold data, such as the list of
/// `foreach w {{do you know} {tell me}} {...}` (ztk#2467). True when the
/// brace at `i` is the last word of such a command, false for another
/// word of it, and null for each other command.
fn scriptByPlace(text: []const u8, cmd_start: usize, cmd_word: []const u8, i: usize) ?bool {
    if (i <= cmd_start or cmd_word.len == 0) return null;
    const w = if (std.mem.startsWith(u8, cmd_word, "::")) cmd_word[2..] else cmd_word;
    const last_only = for ([_][]const u8{ "foreach", "lmap", "proc" }) |x| {
        if (std.mem.eql(u8, w, x)) break true;
    } else if (std.mem.eql(u8, w, "dict")) blk: {
        var j = cmd_start + cmd_word.len;
        while (j < text.len and (text[j] == ' ' or text[j] == '\t')) j += 1;
        const s = wordAt(text, j);
        for ([_][]const u8{ "for", "map", "update", "with" }) |x| if (std.mem.eql(u8, s, x)) break :blk true;
        break :blk false;
    } else false;
    if (!last_only) return null;
    return isLastWord(text, i);
}

/// True when the word at `i` ends its command: after it come only
/// spaces and then the end of a line, `;`, `]`, `}`, or the end.
fn isLastWord(text: []const u8, i: usize) bool {
    var j = wordEnd(text, i);
    while (j < text.len) {
        if (text[j] == ' ' or text[j] == '\t' or text[j] == '\r') {
            j += 1;
        } else if (text[j] == '\\' and j + 1 < text.len and text[j + 1] == '\n') {
            j += 2;
        } else break;
    }
    return j >= text.len or text[j] == '\n' or text[j] == ';' or text[j] == ']' or text[j] == '}';
}

/// The commands whose braces hold a value, such as `set NAME {...}`.
const data_commands = [_][]const u8{ "set", "variable", "list", "lappend", "dict", "array", "string" };

fn isDataCommand(word: []const u8) bool {
    const w = if (std.mem.startsWith(u8, word, "::")) word[2..] else word;
    for (data_commands) |d| if (std.mem.eql(u8, d, w)) return true;
    return false;
}

fn ruleOf(word: []const u8) ?usize {
    const w = if (std.mem.startsWith(u8, word, "::")) word[2..] else word;
    for (rules, 0..) |r, k| for (r.words) |x| if (std.mem.eql(u8, x, w)) return k;
    return null;
}

/// True when the command at `i` with the rule `k` is a finding: the
/// second word decides for `file`.
fn subFinds(text: []const u8, after: usize, k: usize) bool {
    const r = rules[k];
    if (r.args) |f| return f(text, after);
    if (r.subs.len == 0) return true;
    var j = after;
    while (j < text.len and (text[j] == ' ' or text[j] == '\t')) j += 1;
    const sub = wordAt(text, j);
    // A second word that the scan cannot read, such as a variable.
    if (sub.len == 0) return false;
    for (r.subs) |s| if (std.mem.eql(u8, s, sub)) return !r.allowed;
    return r.allowed;
}

/// The end of the word at `i`: braces, brackets, and quotes nest.
fn wordEnd(text: []const u8, i: usize) usize {
    var depth: usize = 0;
    var quote = false;
    var j = i;
    while (j < text.len) : (j += 1) {
        const c = text[j];
        if (c == '\\') {
            j += 1;
            continue;
        }
        if (depth == 0 and !quote and (c == ' ' or c == '\t' or c == '\n' or c == ';' or c == ']')) break;
        switch (c) {
            '{', '[' => depth += 1,
            '}' => depth -|= 1,
            ']' => depth -|= 1,
            '"' => if (depth == 0) {
                quote = !quote;
            },
            else => {},
        }
    }
    return j;
}

/// True for `open` with a pipe, or with a literal mode that writes: the
/// web build reads the files of the app only. A mode that the scan cannot
/// read, such as `$mode`, is no finding: the run finds it.
fn openFinds(text: []const u8, after: usize) bool {
    var j = after;
    while (j < text.len and (text[j] == ' ' or text[j] == '\t')) j += 1;
    if (j < text.len and text[j] == '|') return true;
    if (j + 1 < text.len and (text[j] == '"' or text[j] == '{') and text[j + 1] == '|') return true;
    j = wordEnd(text, j);
    while (j < text.len and (text[j] == ' ' or text[j] == '\t')) j += 1;
    if (j >= text.len or text[j] == '\n' or text[j] == ';' or text[j] == ']') return false;
    var mode = text[j..wordEnd(text, j)];
    if (mode.len >= 2 and ((mode[0] == '{' and mode[mode.len - 1] == '}') or (mode[0] == '"' and mode[mode.len - 1] == '"'))) mode = mode[1 .. mode.len - 1];
    if (std.mem.indexOfAny(u8, mode, "$[\\") != null) return false;
    if (std.mem.eql(u8, mode, "r") or std.mem.eql(u8, mode, "rb")) return false;
    var rdonly = false;
    var words = std.mem.tokenizeAny(u8, mode, " \t");
    while (words.next()) |w| {
        if (std.mem.eql(u8, w, "RDONLY")) rdonly = true else if (!std.mem.eql(u8, w, "BINARY")) return true;
    }
    return !rdonly;
}

fn lineAt(text: []const u8, i: usize) struct { n: u32, text: []const u8 } {
    var n: u32 = 1;
    var start: usize = 0;
    for (text[0..i], 0..) |c, k| if (c == '\n') {
        n += 1;
        start = k + 1;
    };
    const end = std.mem.indexOfScalarPos(u8, text, i, '\n') orelse text.len;
    return .{ .n = n, .text = std.mem.trim(u8, text[start..end], " \t\r") };
}

/// A level of braces or brackets: the command around it, and whether a
/// guard is around it.
const Level = struct { guarded: bool, data: bool, expr: bool, cmd_start: usize, cmd_word: []const u8, sw: bool, sw_n: usize };

/// The place of a brace in a command `switch ?options? value ...`:
/// the list of patterns and bodies of the braced form (the only word
/// after the value), a pattern, which is data, or a body, which is a
/// script (ztk#2467).
const SwitchPlace = enum { list, pattern, body };

fn switchPlace(text: []const u8, cmd_start: usize, cmd_word: []const u8, i: usize) ?SwitchPlace {
    const w = if (std.mem.startsWith(u8, cmd_word, "::")) cmd_word[2..] else cmd_word;
    if (!std.mem.eql(u8, w, "switch") or i <= cmd_start) return null;
    // The words between the command word and the brace.
    var j = cmd_start + cmd_word.len;
    var options = true;
    var value = false;
    var k: usize = 0;
    while (true) {
        while (j < i and (text[j] == ' ' or text[j] == '\t' or (text[j] == '\\' and j + 1 < text.len and text[j + 1] == '\n'))) j += if (text[j] == '\\') 2 else 1;
        if (j >= i) break;
        const e = wordEnd(text, j);
        const word = text[j..e];
        if (options and word.len > 1 and word[0] == '-') {
            if (std.mem.eql(u8, word, "--")) options = false;
            // These options take a variable name.
            if (std.mem.eql(u8, word, "-matchvar") or std.mem.eql(u8, word, "-indexvar")) {
                j = e;
                while (j < i and (text[j] == ' ' or text[j] == '\t')) j += 1;
                j = wordEnd(text, j);
                continue;
            }
        } else if (!value) {
            options = false;
            value = true;
        } else k += 1;
        j = e;
    }
    // The brace is the value itself.
    if (!value) return .pattern;
    if (k == 0 and isLastWord(text, i)) return .list;
    return if (k % 2 == 0) .pattern else .body;
}

/// True when the command `word`, from `cmd_start` to `i`, guards the
/// script of the brace or bracket at `i`: `catch` and `try`, and `if`
/// with `info exists` or `info commands` in its text, as in
/// `if {[info exists ::app_css]} {...} else {open ...}`.
fn guards(text: []const u8, cmd_start: usize, i: usize, word: []const u8) bool {
    if (std.mem.eql(u8, word, "catch") or std.mem.eql(u8, word, "try")) return true;
    if (!std.mem.eql(u8, word, "if")) return false;
    const head = text[cmd_start..i];
    return std.mem.indexOf(u8, head, "info exists") != null or std.mem.indexOf(u8, head, "info commands") != null;
}

/// The findings of the scan of one script, in the order of the text.
/// One finding for each line and rule. A word in the script of a guard
/// (`guards`) is no finding.
pub fn scan(a: std.mem.Allocator, file: []const u8, text: []const u8, out: *std.ArrayList(Finding)) !void {
    var levels: std.ArrayList(Level) = .empty;
    defer levels.deinit(a);
    var guarded = false;
    // In braces that start no script: text, also in nested braces.
    var data = false;
    // In the braces of an expression: braces in it hold text, and
    // brackets in it hold a script (ztk#2356).
    var expr = false;
    var cmd_start: usize = 0;
    var cmd_word: []const u8 = "";
    // In the braced list of `switch`: the words alternate, a pattern
    // (data) and a body (a script, or `-`). `sw_n` counts them.
    var sw = false;
    var sw_n: usize = 0;
    var i: usize = 0;
    var at_command = true;
    var last_line: u32 = 0;
    var last_rule: usize = std.math.maxInt(usize);
    while (i < text.len) {
        const c = text[i];
        if (c == '\\' and i + 1 < text.len) {
            i += 2;
            at_command = false;
            continue;
        }
        if (sw) {
            // A word of the list of switch, at its top.
            if (c == ' ' or c == '\t' or c == '\r' or c == '\n') {
                i += 1;
                continue;
            }
            if (c == '}') {} else if (c == '{') {
                const body = sw_n % 2 == 1;
                sw_n += 1;
                try levels.append(a, .{ .guarded = guarded, .data = data, .expr = expr, .cmd_start = cmd_start, .cmd_word = cmd_word, .sw = true, .sw_n = sw_n });
                sw = false;
                data = !body;
                expr = false;
                at_command = body;
                cmd_word = "";
                cmd_start = i + 1;
                i += 1;
                continue;
            } else {
                // A bare pattern, or `-` as a body: no script.
                sw_n += 1;
                i = @max(wordEnd(text, i), i + 1);
                continue;
            }
        }
        if (c == '{' or c == '[') {
            try levels.append(a, .{ .guarded = guarded, .data = data, .expr = expr, .cmd_start = cmd_start, .cmd_word = cmd_word, .sw = sw, .sw_n = sw_n });
            const place: ?SwitchPlace = if (!data and c == '{') switchPlace(text, cmd_start, cmd_word, i) else null;
            guarded = guarded or guards(text, cmd_start, i, cmd_word);
            if (!data) {
                data = c == '{' and (expr or !braceStartsScript(text, i) or isDataCommand(cmd_word));
                if (c == '{' and !expr) {
                    if (scriptByPlace(text, cmd_start, cmd_word, i)) |script| data = !script;
                }
                if (place) |p| data = p == .pattern;
            }
            expr = !data and c == '{' and isExprBrace(text, i);
            sw = place == .list;
            sw_n = 0;
            at_command = !data and !expr and !sw;
            cmd_word = "";
            cmd_start = i + 1;
            i += 1;
            continue;
        }
        if (c == '}' or c == ']') {
            if (levels.pop()) |l| {
                guarded = l.guarded;
                data = l.data;
                expr = l.expr;
                cmd_start = l.cmd_start;
                cmd_word = l.cmd_word;
                sw = l.sw;
                sw_n = l.sw_n;
            }
            at_command = false;
            i += 1;
            continue;
        }
        if (c == '\n' or c == ';') {
            at_command = !data;
            i += 1;
            continue;
        }
        if (c == ' ' or c == '\t' or c == '\r') {
            i += 1;
            continue;
        }
        if (at_command and c == '#') {
            // A comment, to the end of the line.
            while (i < text.len and text[i] != '\n') i += 1;
            continue;
        }
        if (data) {
            i += 1;
            continue;
        }
        if (c == '$' or c == ':') {
            // $env(NAME), $::env(NAME), and ::env at any place.
            const from = if (c == '$') i + 1 else i;
            const w = wordAt(text, from);
            const name = if (std.mem.startsWith(u8, w, "::")) w[2..] else w;
            const end = from + w.len;
            if (at_command and c == ':') {
                cmd_start = i;
                cmd_word = w;
            }
            if (!guarded and std.mem.eql(u8, name, "env") and (c == '$' or std.mem.startsWith(u8, w, "::")) and (end >= text.len or text[end] == '(' or text[end] == ' ' or text[end] == ']' or text[end] == '\n')) {
                try add(a, out, file, text, i, "env", ruleOf("env").?, &last_line, &last_rule);
            } else if (at_command and c == ':') {
                if (ruleOf(w)) |k| if (!guarded and subFinds(text, end, k)) {
                    try add(a, out, file, text, i, w, k, &last_line, &last_rule);
                };
            }
            i = @max(end, i + 1);
            at_command = false;
            continue;
        }
        if (at_command and isWordChar(c)) {
            const w = wordAt(text, i);
            cmd_start = i;
            cmd_word = w;
            if (ruleOf(w)) |k| if (!guarded and subFinds(text, i + w.len, k)) {
                try add(a, out, file, text, i, w, k, &last_line, &last_rule);
            };
            i += @max(w.len, 1);
            at_command = false;
            continue;
        }
        at_command = false;
        i += 1;
    }
}

fn add(a: std.mem.Allocator, out: *std.ArrayList(Finding), file: []const u8, text: []const u8, i: usize, word: []const u8, k: usize, last_line: *u32, last_rule: *usize) !void {
    const l = lineAt(text, i);
    if (l.n == last_line.* and k == last_rule.*) return;
    last_line.* = l.n;
    last_rule.* = k;
    const w = if (std.mem.startsWith(u8, word, "::")) word[2..] else word;
    try out.append(a, .{ .file = file, .line = l.n, .source = l.text, .what = w, .rule = k });
}

/// The separator of the records of the run.
pub const record_mark = "\x1eztk-webcheck\n";

/// The files of the app, by name, for the lines of the findings of the
/// run.
pub const Source = struct { name: []const u8, text: []const u8 };

/// The findings of the output of the run: each record is an error with
/// its stack.
pub fn parseRun(a: std.mem.Allocator, output: []const u8, files: []const Source, out: *std.ArrayList(Finding)) !void {
    var parts = std.mem.splitSequence(u8, output, record_mark);
    _ = parts.next();
    while (parts.next()) |rec| {
        const stack = std.mem.trimEnd(u8, rec, "\n\x1e");
        if (stack.len == 0) continue;
        const first = std.mem.sliceTo(stack, '\n');
        var f: Finding = .{ .file = "", .line = 0, .source = "", .what = first, .rule = run_rule, .stack = stack };
        // The innermost frame of the stack that has a place in the app:
        // `(procedure "NAME" line N)`, with the line of `proc NAME` in a
        // file, or `(file "//zipfs:/app/NAME" line N)`.
        const key = "(file \"" ++ "//zipfs:/app/";
        const at_file = std.mem.indexOf(u8, stack, key);
        const at_proc = std.mem.indexOf(u8, stack, "(procedure \"");
        const proc_first = at_proc != null and (at_file == null or at_proc.? < at_file.?);
        if (proc_first) if (procLine(stack[at_proc.?..], files)) |pl| {
            f.file = pl.file;
            f.line = pl.line;
        };
        if (f.line == 0) if (at_file) |p| {
            const name_start = p + key.len;
            if (std.mem.indexOfScalarPos(u8, stack, name_start, '"')) |q| {
                const rest = stack[q + 1 ..];
                if (std.mem.startsWith(u8, rest, " line ")) {
                    var n: u32 = 0;
                    for (rest[6..]) |d| {
                        if (!std.ascii.isDigit(d)) break;
                        n = n * 10 + (d - '0');
                    }
                    f.file = stack[name_start..q];
                    f.line = n;
                }
            }
        };
        if (f.line > 0) for (files) |s| if (std.mem.eql(u8, s.name, f.file)) {
            var it = std.mem.splitScalar(u8, s.text, '\n');
            var k: u32 = 1;
            while (it.next()) |l| : (k += 1) if (k == f.line) {
                f.source = std.mem.trim(u8, l, " \t\r");
                break;
            };
        };
        // The same error as a finding of the scan at that line.
        const same = for (out.items) |o| {
            if (o.rule != run_rule and o.line == f.line and std.mem.eql(u8, o.file, f.file)) break true;
        } else false;
        if (!same) try out.append(a, f);
    }
}

/// The file and the line of the first `(procedure "NAME" line N)` of
/// `stack`: the line of `proc NAME` in a file of the app, plus N - 1.
fn procLine(stack: []const u8, files: []const Source) ?struct { file: []const u8, line: u32 } {
    const key = "(procedure \"";
    const p = std.mem.indexOf(u8, stack, key) orelse return null;
    const name_start = p + key.len;
    const q = std.mem.indexOfScalarPos(u8, stack, name_start, '"') orelse return null;
    const full = stack[name_start..q];
    const name = if (std.mem.startsWith(u8, full, "::")) full[2..] else full;
    const rest = stack[q + 1 ..];
    if (!std.mem.startsWith(u8, rest, " line ")) return null;
    var n: u32 = 0;
    for (rest[6..]) |d| {
        if (!std.ascii.isDigit(d)) break;
        n = n * 10 + (d - '0');
    }
    if (n == 0) return null;
    for (files) |s| {
        var it = std.mem.splitScalar(u8, s.text, '\n');
        var k: u32 = 1;
        while (it.next()) |l| : (k += 1) {
            const line = std.mem.trimStart(u8, l, " \t");
            if (!std.mem.startsWith(u8, line, "proc ")) continue;
            var w = std.mem.tokenizeAny(u8, line[5..], " \t");
            const pn = w.next() orelse continue;
            const bare = if (std.mem.startsWith(u8, pn, "::")) pn[2..] else pn;
            if (std.mem.eql(u8, bare, name)) return .{ .file = s.name, .line = k + n - 1 };
        }
    }
    return null;
}

/// Writes the findings, grouped by file in the order of `files`, and the
/// count line. `wrote` is the path of the zip, or null when none goes
/// out.
pub fn report(w: anytype, findings: []const Finding, files: []const Source, wrote: ?[]const u8) !void {
    var n_files: usize = 0;
    for (files) |s| {
        var any = false;
        for (findings) |f| if (std.mem.eql(u8, f.file, s.name)) {
            any = true;
            try one(w, f);
        };
        if (any) n_files += 1;
    }
    // Errors of the run with no file of the app.
    for (findings) |f| if (f.file.len == 0) try one(w, f);
    const n = findings.len;
    if (n == 0) {
        try w.print("no findings{s}{s}\n", .{ if (wrote != null) ": wrote " else "", wrote orelse "" });
        return;
    }
    try w.print("{d} finding{s} in {d} file{s}; {s}{s}\n", .{ n, if (n == 1) "" else "s", n_files, if (n_files == 1) "" else "s", if (wrote != null) "wrote " else "no zip written", wrote orelse "" });
}

fn one(w: anytype, f: Finding) !void {
    const indent = "              ";
    var head_buf: [256]u8 = undefined;
    const head = if (f.file.len == 0) "(the run)" else std.fmt.bufPrint(&head_buf, "{s}:{d}", .{ f.file, f.line }) catch f.file;
    try w.print("{s}", .{head});
    if (head.len < indent.len) try w.splatByteAll(' ', indent.len - head.len) else try w.writeAll("  ");
    try w.print("{s}\n", .{f.source});
    if (f.rule == run_rule) {
        try wrap(w, indent, "", try std.fmt.bufPrint(&plain_buf, "the run of the app: {s}", .{f.what[0..@min(f.what.len, 400)]}));
        // The stack after the message, as Tcl gives it.
        var lines = std.mem.splitScalar(u8, f.stack, '\n');
        _ = lines.next();
        var n: usize = 0;
        while (lines.next()) |l| : (n += 1) {
            if (n == 12) {
                try w.print("{s}    ...\n", .{indent});
                break;
            }
            try w.print("{s}{s}\n", .{ indent, l });
        }
        try w.print("{s}fix: see the table of step 2 of docs/web-port.md.\n\n", .{indent});
        return;
    }
    const r = rules[f.rule];
    try wrap(w, indent, "", try plainBuf(f.what, r.does));
    try wrap(w, indent, "fix: ", r.fix);
    try w.writeAll("\n");
}

var plain_buf: [512]u8 = undefined;

fn plainBuf(what: []const u8, does: []const u8) ![]const u8 {
    return std.fmt.bufPrint(&plain_buf, "{s}: {s}", .{ what, does });
}

/// Writes `text` after `first` at `indent`, in lines of 72 columns.
fn wrap(w: anytype, indent: []const u8, first: []const u8, text: []const u8) !void {
    const width = 72;
    var col: usize = 0;
    var words = std.mem.tokenizeScalar(u8, text, ' ');
    var start = true;
    while (words.next()) |word| {
        if (start) {
            try w.print("{s}{s}{s}", .{ indent, first, word });
            col = indent.len + first.len + word.len;
            start = false;
            continue;
        }
        if (col + 1 + word.len > width) {
            try w.print("\n{s}", .{indent});
            try w.splatByteAll(' ', first.len);
            try w.writeAll(word);
            col = indent.len + first.len + word.len;
        } else {
            try w.print(" {s}", .{word});
            col += 1 + word.len;
        }
    }
    try w.writeAll("\n");
}

const t = std.testing;

fn scanText(text: []const u8) ![]const u8 {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    const a = arena.allocator();
    var out: std.ArrayList(Finding) = .empty;
    try scan(a, "main.tcl", text, &out);
    var buf: std.ArrayList(u8) = .empty;
    for (out.items) |f| try buf.print(t.allocator, "{d}:{s} ", .{ f.line, f.what });
    arena.deinit();
    return buf.toOwnedSlice(t.allocator);
}

fn expectScan(text: []const u8, want: []const u8) !void {
    const got = try scanText(text);
    defer t.allocator.free(got);
    try t.expectEqualStrings(want, std.mem.trimEnd(u8, got, " "));
}

test "webcheck: the commands at the place of a command" {
    try expectScan("set f [open x.txt w]\nfconfigure $f -translation binary", "1:open 2:fconfigure");
    try expectScan("glob *\npwd\ncd /", "1:glob 2:pwd 3:cd");
    // One finding for each rule in a line.
    try expectScan("glob *; pwd; exec ls", "1:glob 1:exec");
    try expectScan("proc p {} {\n    exec ls\n}", "2:exec");
    try expectScan("button .b -command {socket localhost 80}", "1:socket");
    try expectScan("::open x a", "1:open");
    try expectScan("toplevel .t\ntk_getOpenFile", "1:toplevel 2:tk_getOpenFile");
}

test "webcheck: a word that is no command is no finding" {
    try expectScan("button .b -text {open the file}", "");
    try expectScan("label .l -text open", "");
    try expectScan("set open 1; puts $open", "");
    try expectScan("# open a file\n  # exec too", "");
    try expectScan("set x \"glob\"", "");
    try expectScan("proc read_tokens {} {}", "");
}

test "webcheck: a list in an expression is no finding (ztk#2356)" {
    try expectScan("if {$state in {open doing}} { label .l }", "");
    try expectScan("while {$x ni {exec glob}} {}", "");
    try expectScan("if {$x} {} elseif {$y in {open}} {}", "");
    try expectScan("set n [expr {$s eq {open} ? 1 : 0}]", "");
    try expectScan("if {[exec ls] in {a b}} {}", "1:exec");
    try expectScan("if {$x in {a}} {exec ls}", "1:exec");
}

test "webcheck: the second word of file, and clock" {
    try expectScan("set d [file dirname [info script]]\nfile join a b\nfile exists x", "");
    try expectScan("set d [file normalize x]\nfile mtime y", "1:file 2:file");
    try expectScan("clock seconds\nclock format [clock seconds]\nclock add 0 1 day", "");
    try expectScan("file $sub x", "");
}

test "webcheck: open of a file of the app to read is no finding" {
    try expectScan("set f [open [file join $here app.css]]\nset d [read $f]\ngets $f line\nclose $f", "");
    try expectScan("open x r\nopen x rb\nopen x {RDONLY BINARY}\nopen x $mode\nopen \"a b\" r", "");
    try expectScan("open x w\nopen x {WRONLY CREAT}\nopen |ls\nopen \"|ls -l\"\nopen [file join a b] a+", "1:open 2:open 3:open 4:open 5:open");
}

test "webcheck: the text in braces of data is no finding" {
    try expectScan("set src {\n    p {\n        \"if {[chan eof $s]} {}\"\n        \"set f [open x w]\"\n    }\n}\nflush stdout", "7:flush");
    try expectScan("set x {$env(HOME)}", "");
}

test "webcheck: the environment" {
    try expectScan("puts $env(HOME)\nputs $::env(PATH)\narray get ::env", "1:env 2:env 3:env");
    try expectScan("set environment 1; puts $envx", "");
}

test "webcheck: a guard of the script is no finding" {
    try expectScan("if {[info exists ::app_css]} {\n    set css $::app_css\n} else {\n    set f [open app.css w]\n    puts $f $css\n}", "");
    try expectScan("catch {exec ls}\nif {[catch {open x w} f]} {}", "");
    try expectScan("if {[info commands exec] ne \"\"} { exec ls }", "");
    try expectScan("if {$x} {\n    open y w\n}\nopen z w", "2:open 4:open");
    try expectScan("if {[info exists a]} {}\nopen z w", "2:open");
}

test "webcheck: one finding for each line and rule" {
    try expectScan("set a [open x w]; set b [open y w]", "1:open");
}

test "webcheck: a finding of the run gets the line of the app" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var out: std.ArrayList(Finding) = .empty;
    const files = [_]Source{.{ .name = "lib/a.tcl", .text = "proc p {} {\n    file normalize x\n}" }};
    const output = "noise\n" ++ record_mark ++ "bad option \"normalize\"\n    while executing\n\"file normalize x\"\n    (procedure \"p\" line 2)\n    (file \"//zipfs:/app/lib/a.tcl\" line 2)\n" ++ record_mark ++ "boom\n";
    try parseRun(a, output, &files, &out);
    try t.expectEqual(@as(usize, 2), out.items.len);
    try t.expectEqualStrings("lib/a.tcl", out.items[0].file);
    try t.expectEqual(@as(u32, 2), out.items[0].line);
    try t.expectEqualStrings("file normalize x", out.items[0].source);
    try t.expectEqualStrings("bad option \"normalize\"", out.items[0].what);
    try t.expectEqualStrings("", out.items[1].file);
    // The same line as a finding of the scan.
    var out2: std.ArrayList(Finding) = .empty;
    try scan(a, "lib/a.tcl", files[0].text, &out2);
    try parseRun(a, output, &files, &out2);
    try t.expectEqual(@as(usize, 2), out2.items.len);
    try t.expectEqualStrings("file", out2.items[0].what);
}

test "webcheck: the report" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var out: std.ArrayList(Finding) = .empty;
    const files = [_]Source{.{ .name = "main.tcl", .text = "set here [file dirname [info script]]\nset f [open [file join $here app.css] w]" }};
    try scan(a, "main.tcl", files[0].text, &out);
    var buf: std.Io.Writer.Allocating = .init(a);
    try report(&buf.writer, out.items, &files, null);
    try t.expectEqualStrings(
        \\main.tcl:2    set f [open [file join $here app.css] w]
        \\              open: An error: `open` reads the files of the app, with
        \\              the mode `r` or `rb`.
        \\              fix: Keep what the app writes in a variable, which the
        \\                   page can get with `app.eval`. Do the work of a pipe
        \\                   in the page.
        \\
        \\1 finding in 1 file; no zip written
        \\
    , buf.written());
}

test "webcheck: each rule is a row of the table of docs/web-port.md" {
    const doc = try std.Io.Dir.cwd().readFileAlloc(t.io, @import("build_options").repo_root ++ "/docs/web-port.md", t.allocator, .limited(1 << 20));
    defer t.allocator.free(doc);
    for (rules) |r| {
        const row = try std.fmt.allocPrint(t.allocator, "| {s} | {s} | {s} |", .{ r.uses, r.does, r.fix });
        defer t.allocator.free(row);
        if (std.mem.indexOf(u8, doc, row) == null) {
            std.debug.print("docs/web-port.md has no row:\n{s}\n", .{row});
            return error.TestUnexpectedResult;
        }
    }
}

test "webcheck: the list of foreach and lmap is data, and their body is a script (ztk#2467)" {
    try expectScan("foreach phrase {{do you know} {tell me}} {\n    puts $phrase\n}", "");
    try expectScan("set r [lmap {a b} {seek 1 tell 2} {list $a $b}]", "");
    try expectScan("foreach w {tell seek} {\n    tell $f\n}", "2:tell");
    try expectScan("foreach a {x} b {y} {seek $f 0}", "1:seek");
    try expectScan("proc p {tell seek} {\n    flush stdout\n}", "2:flush");
    try expectScan("dict for {tell v} $d {\n    tell $f\n}", "2:tell");
    try expectScan("dict set d tell {seek}", "");
    try expectScan("foreach x {a b} \\\n    {tell $f}", "2:tell");
    // A real call still is a finding.
    try expectScan("set f [open x.txt]\nputs [tell $f]", "2:tell");
}

test "webcheck: the patterns of switch are data, and its bodies are scripts (ztk#2467)" {
    try expectScan("switch $x {\n    {tell me} {puts hi}\n    seek -\n    default {}\n}", "");
    try expectScan("switch -exact -- $x {\n    {tell me} {\n        tell $f\n    }\n}", "3:tell");
    try expectScan("switch $x {tell} {puts a} {seek x} {seek $f 0}", "1:seek");
    try expectScan("switch -matchvar m -regexp $x {\n    {tell (.*)} {flush $f}\n}", "2:flush");
    try expectScan("switch {tell} {a {puts a}}", "");
}
