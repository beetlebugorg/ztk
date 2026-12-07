# Messages: the list of the inbox. A selection shows the message in the
# preview.
oo::class create Messages {
    variable t preview
    constructor {w pv} {
        set t $w
        set preview $pv
        ttk::treeview $t -columns {from subject date} -show headings -height 5 -selectmode browse
        foreach {c title width} {from From 130 subject Subject 300 date Date 80} {
            $t heading $c -text $title -anchor w
            $t column $c -width $width -anchor w
        }
        foreach m $::mail::messages {
            $t insert {} end -values [lrange $m 0 2]
        }
        bind $t <<TreeviewSelect>> [list [self] show]
    }
    method select {i} {
        $t selection set [lindex [$t children {}] $i]
        my show
    }
    method show {} {
        set i [$t index [lindex [$t selection] 0]]
        $preview show [lindex $::mail::messages $i]
    }
}
