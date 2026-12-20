# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Writes src/osk/data/pinyin.txt, the table of the pinyin input method of
# the on-screen keyboard (ztk#2431), from the Unihan database of Unicode.
#
#   tclsh tools/unihan-pinyin.tcl DIR
#
# DIR has the files of Unihan.zip of the Unicode Character Database
# (https://www.unicode.org/Public/UCD/latest/ucd/Unihan.zip). The table has
# the 3500 characters of level 1 of the Table of General Standard Chinese
# Characters (kTGH 2013, from 1 to 3500), the common characters, each
# with its reading of kMandarin. A line is a syllable of pinyin with no
# tone, with v for ü, a tab, and its characters: the commonest first, by
# the rank of the list `common` below, then the others in the order of
# kTGH.

set dir [lindex $argv 0]
if {$dir eq ""} { puts stderr "usage: tclsh tools/unihan-pinyin.tcl DIR"; exit 2 }
set root [file dirname [file dirname [file normalize [info script]]]]

proc readField {file field} {
    set out {}
    set f [open $file r]
    fconfigure $f -encoding utf-8
    while {[gets $f l] >= 0} {
        if {[string index $l 0] eq "#" || $l eq ""} continue
        lassign [split $l \t] cp name value
        if {$name eq $field} { dict set out $cp $value }
    }
    close $f
    return $out
}

set tgh [readField [file join $dir Unihan_OtherMappings.txt] kTGH]
set man [readField [file join $dir Unihan_Readings.txt] kMandarin]
set version ""
set f [open [file join $dir Unihan_Readings.txt] r]
while {[gets $f l] >= 0} { if {[regexp {^# Unicode Version (\S+)} $l -> version]} break }
close $f

# The tone marks of pinyin, as the letters with no tone.
set plain [list \u0101 a \u00e1 a \u01ce a \u00e0 a \u0113 e \u00e9 e \u011b e \u00e8 e \u012b i \u00ed i \u01d0 i \u00ec i \u014d o \u00f3 o \u01d2 o \u00f2 o \u016b u \u00fa u \u01d4 u \u00f9 u \u01d6 v \u01d8 v \u01da v \u01dc v \u00fc v \u0144 n \u0148 n \u01f9 n \u1e3f m]

set chars {}
dict for {cp v} $tgh {
    if {![regexp {^2013:(\d+)$} $v -> n] || $n > 3500} continue
    if {![dict exists $man $cp]} continue
    set py [string map $plain [lindex [dict get $man $cp] 0]]
    if {![regexp {^[a-z]+$} $py]} continue
    lappend chars [list $n [format %c [scan [string range $cp 2 end] %x]] $py]
}
# The commonest characters, by hand, the most common first: they come
# before the others of their syllable, which keep the order of kTGH.
# The list is a choice by hand of the common characters of Chinese
# text. No count of a text in this repository measured it.
set common "\u7684\u4e00\u662f\u4e0d\u4e86\u4eba\u6211\u5728\u6709\u4ed6\u8fd9\u4e2d\u5927\u6765\u4e0a\u4e2a\u56fd\u5230\u8bf4\u4eec\u4e3a\u5b50\u548c\u4f60\u5730\u51fa\u9053\u4e5f\u65f6\u5e74\u5f97\u5c31\u90a3\u8981\u4e0b\u4ee5\u751f\u4f1a\u81ea\u7740\u53bb\u4e4b\u8fc7\u5bb6\u5b66\u5bf9\u53ef\u5979\u91cc\u540e\u5c0f\u4e48\u5fc3\u591a\u5929\u800c\u80fd\u597d\u90fd\u7136\u6ca1\u65e5\u4e8e\u8d77\u8fd8\u53d1\u6210\u4e8b\u53ea\u4f5c\u5f53\u60f3\u770b\u6587\u65e0\u5f00\u624b\u5341\u7528\u4e3b\u884c\u65b9\u53c8\u5982\u524d\u6240\u672c\u89c1\u7ecf\u5934\u9762\u516c\u540c\u4e09\u5df2\u8001\u4ece\u52a8\u4e24\u957f\u77e5\u6c11\u6837\u73b0\u5206\u5c06\u5916\u4f46\u8eab\u4e9b\u4e0e\u9ad8\u610f\u8fdb\u628a\u6cd5\u6b64\u5b9e\u56de\u4e8c\u7406\u7f8e\u70b9\u6708\u660e\u5176\u79cd\u58f0\u5168\u5de5\u5df1\u8bdd\u513f\u8005\u5411\u60c5\u90e8\u6b63\u540d\u5b9a\u5973\u95ee\u529b\u673a\u7ed9\u7b49\u51e0\u5f88\u4e1a\u6700\u95f4\u65b0\u4ec0\u6253\u4fbf\u4f4d\u56e0\u91cd\u88ab\u8d70\u7535\u56db\u7b2c\u95e8\u76f8\u6b21\u4e1c\u653f\u6d77\u53e3\u4f7f\u6559\u897f\u518d\u5e73\u771f\u542c\u4e16\u6c14\u4fe1\u5317\u5c11\u5173\u5e76\u5185\u52a0\u5316\u7531\u5374\u4ee3\u519b\u4ea7\u5165\u5148\u5c71\u4e94\u592a\u6c34\u4e07\u5e02\u773c\u4f53\u522b\u5904\u603b\u624d\u573a\u5e08\u4e66\u6bd4\u4f4f\u5458\u4e5d\u7b11\u6027\u901a\u76ee\u534e\u62a5\u7acb\u9a6c\u547d\u5f20\u6d3b\u96be\u795e\u6570\u4ef6\u5b89\u8868\u539f\u8f66\u767d\u5e94\u8def\u671f\u53eb\u6b7b\u5e38\u63d0\u611f\u91d1\u4f55\u66f4\u53cd\u5408\u653e\u505a\u7cfb\u8ba1\u6216\u53f8\u5229\u53d7\u5149\u738b\u679c\u4eb2\u754c\u53ca\u4eca\u4eac\u52a1\u5236\u89e3\u5404\u4efb\u81f3\u6e05\u7269\u53f0\u8c61\u8bb0\u8fb9\u5171\u98ce\u6218\u5e72\u63a5\u5b83\u8bb8\u516b\u7279\u89c9\u671b\u76f4\u670d\u6bdb\u6797\u9898\u5efa\u5357\u5ea6\u7edf\u8272\u5b57\u8bf7\u4ea4\u7231\u8ba9\u8ba4\u7b97\u8bba\u767e\u5403\u4e49\u79d1\u600e\u5143\u793e\u672f\u7ed3\u516d\u529f\u6307\u601d\u975e\u6d41\u6bcf\u9752\u7ba1\u592b\u8fde\u8fdc\u8d44\u961f\u8ddf\u5e26\u82b1\u5feb\u6761\u9662\u53d8\u8054\u8a00\u6743\u5f80\u5c55\u8be5\u9886\u4f20\u8fd1\u7559\u7ea2\u6cbb\u51b3\u5468\u4fdd\u8fbe\u529e\u8fd0\u6b66\u534a\u5019\u4e03\u5fc5\u57ce\u7236\u5f3a\u6b65\u5b8c\u9769\u6df1\u533a\u5373\u6c42\u54c1\u58eb\u8f6c\u91cf\u7a7a\u751a\u4f17\u6280\u8f7b\u7a0b\u544a\u6c5f\u8bed\u82f1\u57fa\u6d3e\u6ee1\u5f0f\u674e\u606f\u5199\u5462\u8bc6\u6781\u4ee4\u9ec4\u5fb7\u6536\u8138\u94b1\u515a\u5012\u672a\u6301\u53d6\u8bbe\u59cb\u7248\u53cc\u5386\u8d8a\u53f2\u5546\u5343\u7247\u5bb9\u7814\u50cf\u627e\u53cb\u5b69\u7ad9\u5e7f\u6539\u8bae\u5f62\u59d4\u65e9\u623f\u97f3\u706b\u9645\u5219\u9996\u5355\u636e\u5bfc\u5f71\u5931\u62ff\u7f51\u9999\u4f3c\u65af\u4e13\u77f3\u82e5\u5175\u5f1f\u8c01\u6821\u5fd7\u98de\u89c2\u4e89\u7a76\u5305\u7ec4\u9020\u843d\u89c6\u6d4e\u559c\u79bb\u867d\u5750\u96c6\u7f16\u5b9d\u8c08\u5e9c\u62c9\u9ed1\u4e14\u968f\u683c\u5c3d\u5251\u8bb2\u5e03\u6740\u5fae\u6015\u6bcd\u8c03\u5c40\u6839\u66fe\u51c6\u56e2\u6bb5\u7ec8\u4e50\u5207\u7ea7\u514b\u7cbe\u54ea\u5b98\u793a\u51b7\u57df"
set rank {}
set i 0
foreach ch [split $common ""] { dict set rank $ch [incr i] }
set keyed {}
foreach c $chars {
    lassign $c n ch py
    set r [expr {[dict exists $rank $ch] ? [dict get $rank $ch] : 1000 + $n}]
    lappend keyed [list $r $ch $py]
}
set chars $keyed
set table {}
foreach c [lsort -integer -index 0 $chars] {
    lassign $c n ch py
    dict lappend table $py $ch
}
set out [open [file join $root src osk data pinyin.txt] w]
fconfigure $out -encoding utf-8 -translation lf
puts $out "# The pinyin of the common Chinese characters: Unihan $version, kTGH 2013 level 1 and kMandarin."
puts $out "# Written by tools/unihan-pinyin.tcl. Each line: pinyin with no tone, a tab, the characters."
foreach py [lsort [dict keys $table]] {
    puts $out "$py\t[join [dict get $table $py] {}]"
}
close $out
puts "[llength $chars] characters, [dict size $table] syllables"
