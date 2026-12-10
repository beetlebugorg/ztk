# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Writes src/webview/cef_capi_linux.zig (or cef_capi_macos.zig), the types of the C API of CEF for
# the Chromium engine of ztk::webview (src/webview/cef.zig, ztk#1871),
# from the headers of a minimal distribution of CEF:
#
#   ztk --headless --allow file,channels,exec tools/cef-capi.tcl CEF_DIR [OUT]
#
# CEF_DIR is the unpacked folder cef_binary_..._linux64_minimal. The tool
# runs `zig translate-c` on the headers of the C API with the version
# 15600 of the API, keeps the structs, the types, and the constants of
# CEF, and drops the functions, which cef.zig loads with dlopen. Then it
# compiles the result and drops each declaration with an error, until
# the file compiles. Run it again for a new version of CEF, with the
# version of the API in cef.zig.

if {[llength $argv] < 1} {
    puts stderr "usage: cef-capi.tcl CEF_DIR \[OUT\]"
    exit 2
}
set cef [lindex $argv 0]
set out [expr {[llength $argv] > 1 ? [lindex $argv 1] : "src/webview/cef_capi_linux.zig"}]
set api 15600
set work [file normalize [file join [file dirname $out] .cef-capi.tmp]]
file delete -force $work
file mkdir $work

set headers {app client browser render_handler v8 render_process_handler
    life_span_handler load_handler display_handler request_handler}
set h "#define CEF_API_VERSION $api\n"
foreach n $headers { append h "#include \"include/capi/cef_${n}_capi.h\"\n" }
append h "#include \"include/cef_api_hash.h\"\n"
set f [open $work/all.h w]; puts -nonewline $f $h; close $f
# For macOS (an OUT with "macos" in its name) the headers go through
# the libc of Linux with __APPLE__, so CEF takes its types of macOS: the
# libc of macOS has no uchar.h, and translate-c does not end on its
# headers. The two shims give char16_t, char32_t, and the targets of
# TargetConditionals.h. aarch64 Linux and macOS are both LP64, so the
# sizes of the types are the same.
set incs [list -I $cef]
if {[string match *macos* [file tail $out]]} {
    file mkdir $work/shim
    set f [open $work/shim/uchar.h w]
    puts $f "#include <stdint.h>\ntypedef uint_least16_t char16_t;\ntypedef uint_least32_t char32_t;"
    close $f
    set f [open $work/shim/TargetConditionals.h w]
    puts $f "#define TARGET_OS_MAC 1\n#define TARGET_OS_OSX 1\n#define TARGET_OS_IPHONE 0\n#define TARGET_OS_IOS 0"
    close $f
    set incs [list -target aarch64-linux-gnu -D__APPLE__ -D__MACH__ -I $work/shim -I $cef]
}
# The output goes to a file: on macOS, zig translate-c does not end when
# its standard output is a pipe.
exec zig translate-c {*}$incs -lc $work/all.h > $work/raw.zig
set f [open $work/raw.zig]; set raw [read $f]; close $f

# The declarations of the top level, each from its "pub const" line.
set decls [dict create]
set order {}
set seen_cef 0
foreach part [regexp -all -inline -line -- {^(?:pub |const |extern |export )[^\n]*(?:\n(?!(?:pub |const |extern |export ))[^\n]*)*} $raw] {
    if {![regexp {^pub (?:const|var) (\w+)} $part -> n]} continue
    set first [lindex [split $part \n] 0]
    set enum_value [expr {$seen_cef && [regexp {^pub const [A-Z][A-Z0-9_]*: c_(?:u)?int = -?[0-9]+;$} [string trim $part]]}]
    if {[string match *struct__cef* $part]} { set seen_cef 1 }
    if {!$enum_value && (![regexp {^(struct__cef|enum__cef|cef_|CEF_|union__cef)} $n] || [string match CEF_INCLUDE_* $n])} continue
    if {[string match {*extern fn*} $first] || [string match *__helpers* $part] || [string match *c_translation* $part]} continue
    regsub -all {\n    pub const \w+ = __root\.\w+;} [string trimright $part] {} part
    dict set decls $n $part
    lappend order $n
}

set head "const wchar_t = c_int;\nconst char16_t = u16;\nconst XEvent = anyopaque;\n\n"
for {set round 0} {$round < 40} {incr round} {
    set body $head
    set starts {}
    set sizes ""
    foreach n $order {
        if {![dict exists $decls $n]} continue
        set d [dict get $decls $n]
        lappend starts [expr {[llength [split $body \n]]}] $n
        append body $d "\n\n"
        if {[string match struct__* $n] && ![string match {*= opaque*} [lindex [split $d \n] 0]]} {
            append sizes "    _ = @sizeOf($n);\n"
        }
    }
    set f [open $work/t.zig w]
    puts -nonewline $f "$body\ntest {\n    @setEvalBranchQuota(100000);\n    @import(\"std\").testing.refAllDecls(@This());\n$sizes}\n"
    close $f
    if {![catch {exec zig test $work/t.zig 2>@1} msg]} break
    set drop {}
    foreach {- l} [regexp -all -inline {t\.zig:(\d+):\d+: error} $msg] {
        set best ""
        foreach {s n} $starts { if {$s <= $l} { set best $n } }
        if {$best ne ""} { lappend drop $best }
    }
    if {[llength $drop] == 0} {
        puts stderr "cef-capi: the file does not compile:\n$msg"
        exit 1
    }
    foreach n [lsort -unique $drop] { dict unset decls $n }
}

set f [open $out w]
puts $f "//! The types of the C API of CEF (API version $api) for [expr {[string match *macos* [file tail $out]] ? "macOS" : "Linux"}], for"
puts $f "//! the Chromium engine of `ztk::webview` (`cef.zig`, ztk#1871). Do not"
puts $f "//! edit: `tools/cef-capi.tcl` writes it from the headers of a minimal"
puts $f "//! distribution of CEF with `zig translate-c`, keeps the types, the"
puts $f "//! structs, and the constants of CEF, and drops the functions, which"
puts $f "//! `cef.zig` loads with `dlopen`."
puts $f "//!"
puts $f "//! The headers are Copyright (c) 2008-2020 Marshall A. Greenblatt, and portions"
puts $f "//! Copyright (c) 2006-2009 Google Inc., under the BSD 3-Clause license"
puts $f "//! (licenses/cef-license.txt)."
puts $f "//! SPDX-License-Identifier: BSD-3-Clause"
puts $f ""
puts -nonewline $f $body
close $f
file delete -force $work
puts "cef-capi: [dict size $decls] declarations in $out"
