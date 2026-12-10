# Toolbar: the actions on the left and the search field on the right.
oo::class create Toolbar {
    constructor {w} {
        ttk::frame $w -padding {16 12}
        ttk::button $w.new -text Compose -style Primary.TButton
        ttk::button $w.reply -text Reply
        ttk::button $w.archive -text Archive
        ttk::entry $w.find -width 24
        $w.find insert 0 "Search mail"
        pack $w.new $w.reply $w.archive -side left -padx {0 6}
        pack $w.find -side right
    }
}
