# The flex layout: a toolbar, cards that wrap, and a page with a header,
# a footer, and three columns. The stylesheet lays out each frame with a
# class. The toolbar uses the command `flex`.
# ztk only: it uses ztk::style and ztk::class, which Tk does not have. tests/shots.sh does not run it in wish.
ztk::style load flex-demo.css
wm title . "Flex layout"
# The word `narrow` makes the window narrow, so each line has one card.
wm geometry . [expr {"narrow" in $argv ? "560x860" : "820x560"}]

frame .page
ztk::class .page add page
pack .page -fill both -expand 1

# The header: buttons, a space that grows, and a search field.
frame .page.bar
ztk::class .page.bar add bar
flex container .page.bar -gap 8 -align center
ttk::button .page.bar.new -text "New"
ttk::button .page.bar.open -text "Open"
ttk::button .page.bar.save -text "Save"
frame .page.bar.space -height 1
ttk::entry .page.bar.search -width 18
.page.bar.search insert 0 "Search"
flex .page.bar.new .page.bar.open .page.bar.save -shrink 0
flex .page.bar.space -grow 1
flex .page.bar.search -basis 180

# The three columns.
frame .page.main
ztk::class .page.main add main
frame .page.main.nav
ztk::class .page.main.nav add nav
foreach {name text} {inbox Inbox drafts Drafts sent Sent archive Archive} {
    label .page.main.nav.$name -text $text -anchor w
}
ztk::class .page.main.nav.inbox add here

frame .page.main.content
ztk::class .page.main.content add content
label .page.main.content.title -text "Projects" -anchor w
ztk::class .page.main.content.title add heading
frame .page.main.content.cards
ztk::class .page.main.content.cards add cards
set n 0
foreach {title text} {
    Website "Pages and the blog"
    Mobile "The phone app"
    Desktop "Windows, macOS, Linux"
    Docs "Guides and reference"
    Billing "Plans and invoices"
    Support "Open questions"
} {
    set c .page.main.content.cards.c[incr n]
    frame $c
    ztk::class $c add card
    label $c.title -text $title
    ztk::class $c.title add title
    label $c.text -text $text
    ztk::class $c.text add muted
    button $c.go -text "Open"
}

frame .page.main.aside
ztk::class .page.main.aside add aside
label .page.main.aside.head -text "Details" -anchor w
ztk::class .page.main.aside.head add heading
label .page.main.aside.a -text "6 projects" -anchor w
label .page.main.aside.b -text "2 open questions" -anchor w
ztk::class .page.main.aside.b add muted

# The footer: two labels at the two ends.
frame .page.foot
ztk::class .page.foot add foot
label .page.foot.left -text "Flex layout in ztk"
label .page.foot.right -text "Resize the window: the cards wrap"
