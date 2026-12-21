# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The code of the options of a widget in each language of the native API
# (C, Zig, Go, and Rust), from the rows of bindings/langs.json: the
# options at the create, a change after the create, and a read. The
# build of the site (docs/site/fm/ztk.tcl) writes the block "Set and get"
# of each option of a widget page with these procs (ztk#1868), and the
# pane of the search panel (docs/site/search-ext.tcl) writes the same
# block from the same procs, in the language of the menu.
#
# A row of an option is the list {-option field Go zigType cType goType
# rustType} of langs.json. A widget is a dict with the keys command,
# kind, type, zig, c, c_options, go, go_options, rust, and rust_options.

namespace eval ztk::langopt {}

# TEXT with the characters of HTML as entities.
proc ztk::langopt::esc {text} { string map {& &amp; < &lt; > &gt; \" &quot;} $text }

# The type of the field O (a row of the options of langs.json) in LANG.
proc ztk::langopt::type {lang o} {
    lassign $o - field go zigT cT goT rustT
    switch -- $lang {
        zig { return $zigT }
        c { return [lindex [split $cT ,] 0] }
        go { return $goT }
        rust { return $rustT }
    }
}

# The kind of the type of a field: string, int, float, bool, enum, or ""
# (a callback, a variable, or the accessibility record).
proc ztk::langopt::kind {type} {
    switch -exact -- $type {
        {?[]const u8} { return string }
        ?i32 { return int }
        ?f64 { return float }
        ?bool { return bool }
    }
    if {[regexp {^\?[A-Z][A-Za-z]*$} $type]} { return enum }
    return ""
}

# A camel name such as EntryState as ENTRY_STATE.
proc ztk::langopt::upper {name} { string toupper [regsub -all {([a-z])([A-Z])} $name {\1_\2}] }

# The value V of the field O (a row of the options of langs.json) in LANG,
# or "" when V has no form of the field.
proc ztk::langopt::value {lang o v} {
    lassign $o - field go zigT cT goT rustT
    set kind [ztk::langopt::kind $zigT]
    switch -- $kind {
        string { return [expr {$lang eq "rust" ? "\"[string map {\\ \\\\ \" \\\"} $v]\".into()" : "\"[string map {\\ \\\\ \" \\\"} $v]\""}] }
        int { if {![string is integer -strict $v]} { return "" }; return $v }
        float {
            if {![string is double -strict $v]} { return "" }
            # Go and Rust take no integer literal for a float64 or an f64
            # field: 2 is 2.0 there.
            if {$lang in {go rust} && [string is integer -strict $v]} { return $v.0 }
            return $v
        }
        bool { if {![string is boolean -strict $v]} { return "" }; return [expr {$v ? "true" : "false"}] }
        enum {
            if {![regexp {^[a-z]+$} $v]} { return "" }
            set T [string range $zigT 1 end]
            set cap [string toupper [string index $v 0]][string range $v 1 end]
            switch -- $lang {
                zig { return .$v }
                go { return ztk.$T$cap }
                rust { return ${T}::$cap }
                c { return ZTK_[ztk::langopt::upper $T]_[string toupper $v] }
            }
        }
    }
    return ""
}

# The setting of a field in a struct of options in LANG, or "".
proc ztk::langopt::field {lang o v} {
    lassign $o - field go zigT cT goT rustT
    set val [ztk::langopt::value $lang $o $v]
    if {$val eq ""} { return "" }
    switch -- $lang {
        zig { return ".$field = $val" }
        go { return "$go: [expr {[string match {\**} $goT] ? "ztk.Ptr($val)" : $val}]" }
        rust { return "$field: Some($val)" }
        c { return [expr {[string match *,* $cT] ? ".$field = $val, .set_$field = true" : ".$field = $val"}] }
    }
}

proc ztk::langopt::create {lang w var sets fails msg} {
    set t [dict get $w type]
    set end [expr {$fails ? "  // fails: $msg" : ""}]
    switch -- $lang {
        zig {
            if {$fails} { return [list "_ = ztk.$t.create(&ui, parent, .{ [join $sets {, }] }) catch |e| e;$end"] }
            return [list "const $var = try [dict get $w zig](&ui, parent, .{ [join $sets {, }] });"]
        }
        go { return [list "$var, err := [dict get $w go](parent, [dict get $w go_options]{[join $sets {, }]})$end"] }
        rust {
            if {$fails} { return [list "let r = [dict get $w rust](&parent, [dict get $w rust_options] { [join $sets {, }], ..Default::default() });$end"] }
            return [list "let $var = [dict get $w rust](&parent, [dict get $w rust_options] { [join $sets {, }], ..Default::default() })?;"]
        }
        c {
            set end [expr {$fails ? "  /* fails: $msg */" : ""}]
            return [list "[dict get $w c_options] opts = { [join $sets {, }] };" "ztk_widget $var;" "int rc = [dict get $w c](ui, parent, &opts, &$var);$end"]
        }
    }
}

proc ztk::langopt::setLine {lang w var sets} {
    switch -- $lang {
        zig { return "try $var.set(.{ [join $sets {, }] });" }
        go { return "err = $var.Set([dict get $w go_options]{[join $sets {, }]})" }
        rust { return "$var.set([dict get $w rust_options] { [join $sets {, }], ..Default::default() })?;" }
        c { return "rc = ztk_[dict get $w kind]_set(ui, $var, &([dict get $w c_options]){ [join $sets {, }] });" }
    }
}

proc ztk::langopt::getLines {lang w var o res} {
    lassign $o - field go zigT cT goT rustT
    set kind [ztk::langopt::kind $zigT]
    # The getters of C and Rust have the name of the option: class, not
    # the field class_.
    set name [string trimright $field _]
    if {$kind eq ""} { return [list "// $field has no getter"] }
    switch -- $lang {
        zig { return [list "const v = try $var.get(.$field); // $res"] }
        go { return [list "v, err := $var.Get${go}() // $res"] }
        rust { return [list "let v = $var.get_${name}()?; // $res"] }
        c {
            set g "ztk_[dict get $w kind]_get_$name"
            switch -- $kind {
                string { return [list "const char *v; size_t n;" "rc = ${g}(ui, $var, &v, &n); /* $res */"] }
                int { return [list "int64_t v;" "rc = ${g}(ui, $var, &v); /* $res */"] }
                float { return [list "double v;" "rc = ${g}(ui, $var, &v); /* $res */"] }
                bool { return [list "bool v;" "rc = ${g}(ui, $var, &v); /* $res */"] }
                enum { return [list "int v;" "rc = ${g}(ui, $var, &v); /* $res */"] }
            }
        }
    }
}

# The value V as Tk gives it back with cget: the list of the value, and
# the result of cget when the example of the page reads it back.
proc ztk::langopt::readBack {kind v} {
    set v [lindex $v end]
    if {$kind eq "bool" && [string is boolean -strict $v]} { return [expr {$v ? 1 : 0}] }
    return $v
}

# The options that Tk sets only at the create.
proc ztk::langopt::createOnly {o} { expr {$o in {-class -colormap -container -screen -use -visual}} }

# The path of the widget W in the blocks: .b for button and ttk::button.
proc ztk::langopt::path {w} { return .[string index [namespace tail [dict get $w command]] 0] }

# The value of an option when the examples of its page give none that
# the block can use. A scale rounds -to to its -resolution, so 0.5 reads
# back as 1.0. A text drops an -endline past its last line, so a block
# with a new text needs a line that exists.
proc ztk::langopt::fixed {command o} {
    set d {scale,-to 50 text,-endline 2}
    return [expr {[dict exists $d $command,$o] ? [list [dict get $d $command,$o]] : ""}]
}

# A value of an option of the kind KIND (ztk::langopt::kind) and the Zig type
# TYPE, for an option with no value in its section.
proc ztk::langopt::default {kind type} {
    switch -- $kind {
        string { return [list Save] }
        int { return [list 4] }
        float { return [list 0.5] }
        bool { return [list 1] }
        enum { return [list ""] }
    }
    if {[string match ?Callback* $type]} { return [list {puts done}] }
    return [list v]
}

# The lines of the Tcl block of the option O of the widget W with the
# value V (a list of one value), as a list of a mark and a text: the mark
# is "%" for the create, ">" for a command, "#" for a comment, and "" for
# a result.
proc ztk::langopt::tcl {w o v} {
    set p [path $w]
    set val [lindex $v 0]
    set out [list % [list [dict get $w command] $p $o $val]]
    if {[createOnly $o]} {
        lappend out # "# $o can be set only at the create"
    } else {
        lappend out > [list $p configure $o $val]
    }
    lappend out > [list $p cget $o] "" [lindex $v end]
    return $out
}

# The block of the option ROW of the widget W in LANG (c, zig, go, or
# rust) with the value V: the list {pre CODE ""} with the code, or
# {note HTML GAP} with a line that says why the block has no code. GAP is
# the gap of the binding, or "" when the binding has none.
proc ztk::langopt::code {lang w row v} {
    lassign $row o field go zigT cT goT rustT
    set name [dict get {c C zig Zig go Go rust Rust} $lang]
    set k [kind $zigT]
    set val [lindex $v 0]
    if {$k eq ""} {
        set what [expr {[string match ?Callback* $zigT] ? "a callback" : "a variable"}]
        return [list note "In [esc $name], the field <code>[esc $field]</code> gets $what at the create and with <code>set</code>, and the binding has no getter for it: <code>cget</code> of Tcl gives its value." "no getter for $what"]
    }
    set f [field $lang $row $val]
    if {$f eq ""} {
        return [list note "In [esc $name], the value <code>[esc $val]</code> has no form of the field <code>[esc $field]</code>, of the type <code>[esc [type $lang $row]]</code>." ""]
    }
    set t [dict get $w type]
    set var [string tolower [string index $t 0]][string range $t 1 end]
    # A variable of Rust is in snake case: ttk_scrollbar.
    if {$lang eq "rust"} { set var [string tolower [regsub -all {([a-z])([A-Z])} $var {\1_\2}]] }
    set lines [create $lang $w $var [list $f] 0 ""]
    set c [expr {$lang eq "c" ? "/* %s */" : "// %s"}]
    if {[createOnly $o]} {
        lappend lines [format $c "$field can be set only at the create"]
    } else {
        lappend lines [setLine $lang $w $var [list $f]]
    }
    set res [value $lang $row [readBack $k $v]]
    if {$lang eq "rust" && $k eq "string"} { set res [string range $res 0 end-7] }
    lappend lines {*}[getLines $lang $w $var $row $res]
    return [list pre [join $lines \n] ""]
}

# The row of the option O in the short form of the pane of the search
# panel: {field go zigType cSet goPointer}, with "" for a field that is
# the name of the option and for a Go name that is the field with a
# capital letter. unpack makes the row again, with the parts of the C and
# Go types that the procs read.
proc ztk::langopt::pack {row} {
    lassign $row o field go zigT cT goT
    list [expr {$field eq [string range $o 1 end] ? "" : $field}] \
        [expr {$go eq [string totitle [string trimright $field _]] ? "" : $go}] \
        $zigT [string match *,* $cT] [string match {\**} $goT]
}

proc ztk::langopt::unpack {o packed} {
    lassign $packed field go zigT cSet goPtr
    if {$field eq ""} { set field [string range $o 1 end] }
    if {$go eq ""} { set go [string totitle [string trimright $field _]] }
    list $o $field $go $zigT [expr {$cSet ? "x, set_$field" : "x"}] [expr {$goPtr ? "*x" : "x"}] ""
}

# The tab "Tk C API" of the block of the option O with the value V (a list
# of one value): the call of the Tk C API that parses the value of the
# option, as a widget written in C does, with the name that Tk gives back
# in a comment, or "" when no call of the Tk C API matches the option.
# tools/tkapi-check.tcl -langopt runs each form on Tk.
namespace eval ztk::langopt {
    variable tkc {
        color {-background -bg -foreground -fg -activebackground -activeforeground
            -disabledforeground -highlightbackground -highlightcolor -insertbackground
            -selectbackground -selectforeground -troughcolor -selectcolor
            -readonlybackground -disabledbackground -buttonbackground}
        relief {-relief -overrelief -sashrelief -offrelief -buttonuprelief -buttondownrelief}
        anchor {-anchor -labelanchor}
        justify {-justify}
        cursor {-cursor}
        font {-font}
        bitmap {-bitmap}
        pixels {-borderwidth -bd -highlightthickness -padx -pady -insertwidth
            -insertborderwidth -selectborderwidth -activeborderwidth -sashwidth -sashpad
            -handlesize -sliderlength -wraplength}
    }
    # A value of each kind for an option with no plain value.
    variable tkcDefault {color red relief raised anchor center justify left cursor watch font {Helvetica 12} bitmap info pixels 2}
}

# The kind of the call of the Tk C API of the option O, or "".
proc ztk::langopt::tkcKind {o} {
    variable tkc
    dict for {kind names} $tkc { if {$o in $names} { return $kind } }
    return ""
}

proc ztk::langopt::tkcode {o v} {
    variable tkcDefault
    set kind [tkcKind $o]
    if {$kind eq ""} { return "" }
    set val [lindex $v 0]
    if {$val eq "" || [regexp {[$\[\\"]} $val] || ($kind eq "pixels" && ![string is integer -strict $val])} {
        set val [dict get $tkcDefault $kind]
    }
    set q "\"$val\""
    return [tkcForm $kind $o $q $val]
}

# The C lines of the kind KIND for the option O and the C string Q of
# the value VAL.
proc ztk::langopt::tkcForm {kind o q val} {
    switch -- $kind {
        color { return "/* $o: a color, as a widget in C parses it. */\nXColor *color = Tk_GetColor(interp, tkwin, $q);\nprintf(\"%s\\n\", Tk_NameOfColor(color)); /* $val */\nTk_FreeColor(color);" }
        relief { return "/* $o: a relief. */\nint relief;\nTk_GetRelief(interp, $q, &relief);\nprintf(\"%s\\n\", Tk_NameOfRelief(relief)); /* $val */" }
        anchor { return "/* $o: an anchor. */\nTk_Anchor anchor;\nTk_GetAnchor(interp, $q, &anchor);\nprintf(\"%s\\n\", Tk_NameOfAnchor(anchor)); /* $val */" }
        justify { return "/* $o: a justification. */\nTk_Justify justify;\nTk_GetJustify(interp, $q, &justify);\nprintf(\"%s\\n\", Tk_NameOfJustify(justify)); /* $val */" }
        cursor { return "/* $o: a cursor. */\nTk_Cursor cursor = Tk_GetCursor(interp, tkwin, $q);\nprintf(\"%s\\n\", Tk_NameOfCursor(Tk_Display(tkwin), cursor)); /* $val */\nTk_FreeCursor(Tk_Display(tkwin), cursor);" }
        font { return "/* $o: a font. */\nTk_Font font = Tk_GetFont(interp, tkwin, $q);\nprintf(\"%s\\n\", Tk_NameOfFont(font)); /* $val */\nTk_FreeFont(font);" }
        bitmap { return "/* $o: a bitmap. */\nPixmap bitmap = Tk_GetBitmap(interp, tkwin, $q);\nprintf(\"%s\\n\", Tk_NameOfBitmap(Tk_Display(tkwin), bitmap)); /* $val */\nTk_FreeBitmap(Tk_Display(tkwin), bitmap);" }
        pixels { return "/* $o: a screen distance, in pixels. */\nint pixels;\nTk_GetPixels(interp, tkwin, $q, &pixels);\nprintf(\"%d\\n\", pixels); /* $val */" }
    }
    return ""
}
