# SPDX-License-Identifier: BSD-2-Clause
#! The models of ztcl::speech, as the app shows them. `ztcl::speech models`
#! gives the catalog: the name, the family, the size, and the state in the
#! cache. This file adds what a person needs to choose: a title, a note,
#! a speed and an accuracy from 1 to 4, and the languages. A model that
#! a later catalog adds gets its name as its title and no dots.
#!
#! models::find FILTER TEXT gives the models that the chips (all,
#! downloaded, small) and the search text keep, in the order of the
#! catalog. The search looks at the title, the name, the family, and the
#! note.

namespace eval models {
    variable meta {
        whisper-tiny {
            title "Whisper Tiny" speed 4 accuracy 1
            note "The fastest. Good for short notes on any computer."
        }
        whisper-base {
            title "Whisper Base" speed 3 accuracy 2
            note "Fast, and a good first choice."
        }
        whisper-small {
            title "Whisper Small" speed 2 accuracy 3
            note "More accurate. Wants a recent computer."
        }
        cohere-transcribe-2.0-nano {
            title "Cohere Transcribe 2 nano" speed 2 accuracy 4
            note "Punctuation and capitals. The best for live text."
        }
    }
    # Under this size a model counts as small for the chip.
    variable small [expr {400 * 1000 * 1000}]
}

# The models of the catalog, each a dict of the catalog with the keys of
# meta and a key languages.
proc models::all {} {
    variable meta
    set out {}
    foreach m [ztcl::speech models] {
        set name [dict get $m name]
        set d [dict merge {title "" speed 0 accuracy 0 note ""} $m]
        if {[dict exists $meta $name]} { set d [dict merge $d [dict get $meta $name]] }
        if {[dict get $d title] eq ""} { dict set d title $name }
        dict set d languages [expr {[dict get $d family] eq "whisper" ? "99 languages" : "Multilingual"}]
        lappend out $d
    }
    return $out
}

proc models::get {name} {
    foreach m [all] { if {[dict get $m name] eq $name} { return $m } }
    return {}
}

proc models::title {name} {
    set m [get $name]
    expr {$m eq "" ? $name : [dict get $m title]}
}

proc models::cached {name} {
    set m [get $name]
    expr {$m ne "" && [dict get $m cached]}
}

proc models::downloaded {} {
    set out {}
    foreach m [all] { if {[dict get $m cached]} { lappend out [dict get $m name] } }
    return $out
}

proc models::find {filter text} {
    variable small
    set text [string tolower [string trim $text]]
    set out {}
    foreach m [all] {
        switch -- $filter {
            downloaded { if {![dict get $m cached]} continue }
            small { if {[dict get $m bytes] >= $small} continue }
        }
        if {$text ne ""} {
            set hay [string tolower [join [dict values [dict filter $m key title name family note]]]]
            if {[string first $text $hay] < 0} continue
        }
        lappend out $m
    }
    return $out
}

# A size in bytes as a person reads it: 151 MB, 1.0 GB.
proc models::size {bytes} {
    if {$bytes >= 1e9} { return [format "%.1f GB" [expr {$bytes / 1e9}]] }
    return [format "%.0f MB" [expr {$bytes / 1e6}]]
}

# N of 4 dots: ●●●○.
proc models::dots {n} {
    if {$n <= 0} { return "" }
    string cat [string repeat "●" $n] [string repeat "○" [expr {4 - $n}]]
}

# The names of the common languages; a code with no name here shows as
# the code.
namespace eval models {
    variable langNames {
        auto "Detect language" en English zh Chinese de German es Spanish ru Russian
        ko Korean fr French ja Japanese pt Portuguese tr Turkish pl Polish
        ca Catalan nl Dutch ar Arabic sv Swedish it Italian id Indonesian
        hi Hindi fi Finnish vi Vietnamese he Hebrew uk Ukrainian el Greek
        ms Malay cs Czech ro Romanian da Danish hu Hungarian ta Tamil
        no Norwegian th Thai
    }
}
proc models::langName {code} {
    variable langNames
    if {[dict exists $langNames $code]} { return [dict get $langNames $code] }
    return $code
}
