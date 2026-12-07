# Folders: the tree of the mail folders, with the count of the unread
# messages in a second column.
oo::class create Folders {
    variable t
    constructor {w} {
        set t $w
        ttk::treeview $t -columns n -selectmode browse
        $t heading #0 -text Folders -anchor w
        $t heading n -text ""
        $t column #0 -width 150
        $t column n -width 34 -anchor e
        foreach {id name n parent} $::mail::folders {
            $t insert $parent end -id $id -text $name -values [list $n] -open 1
        }
        $t selection set inbox
    }
}
