- **wm iconbadge checks ::tk::icons::base_icon with --windowingsystem x11.** As in Tk 9.1 on X11, the badge needs a photo in `::tk::icons::base_icon(WINDOW)`, and the namespace `::tk::icons` exists at Tk 9.1. The native backends still show a badge with no photo.
<!-- area: Compatibility -->
