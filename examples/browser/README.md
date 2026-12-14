# Browser

The window of a web browser, made with ztk: tabs in the title bar, an
address bar with suggestions, a toolbar that the user can arrange, and a
bar of bookmarks. The pages are text from `data.tcl`, with made-up sites
on `.example` addresses. The example loads nothing from the network.

![The browser example in the light scheme, with five tabs](../../docs/site/shots/example-browser-light.png)

Run it from this folder:

```sh
ztk main.tcl
```

## Real pages

With the grant of the web view, each tab shows real pages in a
`ztk::webview`:

```sh
ztk --allow webview main.tcl
ztk --allow chromium main.tcl -engine chromium
ztk run examples/browser -engine chromium
```

The views use WebKit by default: WebKitGTK on Linux and WKWebView on
macOS and iOS. On a platform with another web view, `-engine webkit`
gives that web view. `-engine system` and `-engine chromium` choose the
other engines.

Each tab has its own view, so a tab keeps its page and its history.
The new-tab page has a search field and a tile for each bookmark. The
bookmarks have folders. A middle click opens a bookmark in a new tab, and
the right button gives Open, Open in new tab, Edit, and Delete. The star
adds the page and takes it off again. The bookmarks (`bookmarks.txt`) and
the history (`history.txt`) stay in `tk appdata`, and the address bar
suggests from that history. With no grant, the example shows the made-up
pages and loads nothing.

With `-engine chromium`, Command-Option-I (Control-Alt-I on the other
systems) opens the Network panel below the page: a row for each request
of the page, with its status, type, size, and time. A new page of the tab
starts a new list, and Clear empties it.

## The parts

Each part of the window is a module with a small interface, in its own
file. `main.tcl` joins them: the history of each tab, the page view, the
keys, and the theme.

| File | What it does |
|---|---|
| `tabs.tcl` | The tab strip: a tab for each page, with a close button, the + button, and a drag to change the order. When the tabs do not fit, each one keeps its smallest width, the strip shows the tabs around the current one, and a list button gives all of them. A long title ends with an ellipsis. |
| `address.tcl` | The address bar and its suggestions: the search for the text, and the pages of the history and the sites that match. When the text starts an address, that page is first, so Return opens it. Up and Down choose a row, and Escape closes the list. |
| `toolbar.tcl` | The toolbar. Its menu has "Customize toolbar": a palette shows the items that are not in the toolbar, and a drag moves an item into the toolbar, to another place in it, or back to the palette. The layout is saved in `toolbar.txt` of `tk appdata`, and Reset gives the first layout again. |
| `bookmarks.tcl` | The bar of bookmarks. The bookmarks that do not fit go in the menu of the » button. The star of the toolbar adds the page. |
| `icons.tcl` | The icons: an image of the type `icon` for each one, a path on a grid of 24. An icon takes the color of the text of its widget, so it follows the scheme, a hover, and a disabled button. |
| `network.tcl` | The Network panel of the Chromium engine: the requests of the page of the current tab, with the status, the type, the size, and the time of each one. |
| `web.tcl` | The web views: one for each tab, the new-tab page, and a copy of the history of each tab for the back and forward buttons. |
| `data.tcl` | The sites, the bookmarks, the history, and the text of each page. |
| `browser.css` | The look, on the tokens of Ember. It has no color of its own, so the light and the dark scheme both work. |

The tab strip is in the title bar where the platform puts widgets there
(`ztk::titlebar`): on macOS after the window buttons, on Windows before
the caption buttons, and on the web in the top row of the page. Elsewhere
it is the first row of the window, with the same code.

## Keys

The keys use Command on macOS and Control on the other systems.

| Key | Action |
|---|---|
| Command-T | A new tab |
| Command-W | Closes the tab |
| Command-L | The address bar |
| Command-R | Loads the page again |
| Command-[ and Command-] | Back and forward |
| Control-Tab | The next tab |
| Command-Option-I | Opens and closes the Network panel, with `-engine chromium` |

## Options

| Option | What it does |
|---|---|
| `-size WxH` | The size of the window, 960x600 by default. |
| `-scheme NAME` | `light`, `dark`, or `system` (the default). |
| `-tabs N` | Opens N tabs at the start. |
| `-layout FILE` | The file of the toolbar layout, in place of `toolbar.txt` of `tk appdata`. |
| `-customize` | Starts in the customize mode of the toolbar. |
| `-type TEXT` | Types TEXT in the address bar, to show the suggestions. |
| `-test FILE` | Sources FILE after the start. |

## The test

`tests/browser-example.sh` runs `tests/browser-example.tcl` in
`ztk --headless`, in the light and the dark scheme. The test uses
input as a user gives it (`ztk::inject`): it opens, drags, and closes
tabs, types in the address bar, moves toolbar items, and makes the
window narrow and wide.

```sh
sh tests/browser-example.sh
```

## On the web

```sh
ztk bundle --target web -o browser.zip main.tcl data.tcl icons.tcl tabs.tcl address.tcl toolbar.tcl bookmarks.tcl browser.css
```

The folder in the zip file is a page. Serve it with any web server.
