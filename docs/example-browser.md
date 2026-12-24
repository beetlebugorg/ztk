# Example: a browser window

`examples/browser/` is the window of a web browser, made with ztk:
tabs in the title bar, an address bar with suggestions, a toolbar
that the user can arrange, and a bar of bookmarks. The pages are text,
with made-up sites on `.example` addresses, and the example loads nothing
from the network. It is a model for an app with a tab strip, a toolbar,
or a bar that has more items than room.

![The browser example in the light scheme, with five tabs](site/shots/example-browser-light.png)

![The same window in the dark scheme](site/shots/example-browser-dark.png)

```sh
cd examples/browser
ztk main.tcl
```

## What it shows

- **Tabs in the title bar.** [`ztk::titlebar`](commands/titlebar.md)
  puts the tab strip next to the window buttons of macOS, before the
  caption buttons of Windows, and in the top row of the page on the web.
  On other systems the strip is the first row of the window, with the
  same code. Each tab has a close button, and a drag changes their order.
  When the tabs do not fit, each keeps its smallest width, and a list
  button gives all of them.
- **Titles that end with an ellipsis.** The style
  `text-overflow: ellipsis` ([Stylesheet reference](stylesheet.md)) shortens a long
  title to the width of its tab.
- **An address bar with suggestions.** A list under the field has the
  search for the text and the pages that match. When the text starts an
  address, that page is first, so Return opens it.
- **A toolbar that the user arranges.** In the customize mode a palette
  has the items that are not in the toolbar, and a drag moves an item in,
  out, or to another place. The layout is saved in `tk appdata`.
- **A bar of bookmarks with overflow.** The bookmarks that do not fit go
  in the menu of the » button, and the menu changes with the width of
  the window.
- **Icons that follow the theme.** Each icon is an image of the type
  `icon` (`image create icon`), which takes the color of the
  text of its widget.
- **Ember.** `browser.css` uses only the tokens of the theme, so the
  light and the dark scheme both work.

Each part is a module in its own file. The
[README of the example](https://github.com/beetlebugorg/ztk/tree/main/examples/browser)
lists them, with the keys and the options.

## The test

`tests/browser-example.sh` runs the example in `ztk --headless`, in the
light and the dark scheme, and checks it with input as a user gives it
(`ztk::inject`): tabs, the address bar, the toolbar, the bookmarks, and
the window at its smallest size.

## On the web

```sh
cd examples/browser
ztk bundle --target web -o browser.zip main.tcl data.tcl icons.tcl tabs.tcl address.tcl toolbar.tcl bookmarks.tcl browser.css
```

The folder in the zip file is a page for any web server
([Put an app on the web](web-port.md)).
