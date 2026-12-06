# Changelog

## Unreleased

## v1.0.0-beta.11 (2026-12-06)

Touch screens on Wayland and in `--direct` through KMS, peers of a `text` with `-startline` and `-endline`, styles that follow the settings of accessibility on Linux, Windows, and macOS, the backdrop of Windows 11, the keys of a text box of Windows, the web build in the release archives, and ztcl v1.0.0-beta.11

- **New:** `ZTK_FRAME_STATS=1` prints `input to draw`, the time from an input event to the end of the draw of the first frame that shows it, p50 and p99, so the latency of a drag or a key can be measured (#1298). See [Slow frames](docs/debug/frames.md).
- **New:** `ztk::inject top touch down|move|up|cancel id x y` gives one event of a finger of a touch screen, as a backend does, so a test or an agent can tap and drag on Linux, Windows, and macOS too: the core makes the pointer, the tap, and the pan of a view from it (#1298).
- **Fixes:** each peer of a `text` has its own embedded windows, as in Tk: `-window` belongs to the peer that sets it, and `-create` runs in each peer, also in a peer made later, with `%W` the path of that peer. The destroy of a text destroys its embedded windows (#1205).
- **The documentation and the website use CC BY-NC-SA 4.0** (`LICENSE-docs`): no commercial use, such as a printed copy for sale. The code, and each code example of the documentation, stay BSD-2-Clause. The mascot keeps its own license.
- **New:** `-startline` and `-endline` of a `text` show a part of the lines of its content, numbered from `1.0`, as in Tk: a peer can show one section of a document. An edit moves them, `cget` gives where they are, and `tag ranges`, marks, and `search` keep to the lines of the view (#1205).
- **Fixes:** `text replace` is one action of the undo stack, and one `edit undo` puts back the text before it (#1205).
- **Fixes:** `-activebackground` and `-activeforeground` win over `-background` and `-foreground` under the pointer and with `-state active`, and `-disabledforeground` wins over `-foreground` while disabled, as in Tk. Before, a `-background` of the script hid `-activebackground` (#1320).
- **Tools:** `zig build bench -- canvas` runs `canvas-scale`: create, pan, zoom, change one item, and hit test on a canvas of 10,000, 100,000, and 1,000,000 items, with the bytes of one item (#1232).
- **New:** the release archives have the web build of ztk in `web/` next to the program, and the formula of Homebrew installs it, so `ztk bundle --target web` and `--target wasm` of an installed `ztk` need no `--runner`. `docs/web-port.md` starts with `ztk bundle --target web` (#1329).
- **Fixes:** a widget with a `-background` of the script and no text color of the script (no `-foreground`, and no `color` from a rule of `ztk::style`, `ttk::style`, or the option database) keeps text that can be read on it: when the text color of the theme has less than 4.5 to 1 on that fill, as the light text of the dark scheme on `#fde68a`, the text is black or white, whichever has more contrast. A disabled widget keeps 3 to 1 with a part of its fade, and the placeholder of an entry keeps 4.5 to 1 (#1315).
- **New:** on Linux (Wayland), a touch screen works: the backend reads `wl_touch`, so each finger gives `<<TouchBegan>>`, `<<TouchMoved>>`, and `<<TouchEnded>>`, and the first finger is the pointer and button 1, as on Android and iOS. A cancel of the compositor ends each finger (#1297).
- **Fixes:** the headings of a `ttk::treeview` draw no divider after the last column. The right edge of that column still resizes it (#1317).
- **Windows:** `ztk::style load` takes the full path of a file of the style folder with a drive, such as `C:/app/look.css` from `info script`, and refuses one outside the folder, as it does on the other systems (#1219).
- **macOS:** VoiceOver gets a role for the progress bar (AXProgressIndicator), the tree view (AXOutline), the separator (AXSplitter), and the canvas (AXGroup) in place of AXUnknown. A test checks the role, the label, and the enabled state of the element of each widget of Tk and ttk (#1227).
- **Fixes:** on each platform, a `text` with `-state disabled` has the state `disabled`, as the other widgets do: the rule `Text:disabled` of the theme and any other `:disabled` rule apply, a screen reader gets the text as not enabled, and Tab skips it, as the option `-takefocus` of Tk describes for a disabled widget (#1227).
- **Windows:** under a contrast theme, the Fluent look draws with the colors of the theme, such as Desert or Dusk, in place of black and white. The styles get them as `--system-canvas`, `--system-canvas-text`, and the other system colors of CSS (#1308).
- **Fixes:** in the macOS look, the strip of the tabs of `ttk::notebook` has the opaque fill of `NSTabView` (light `#ececec`, dark `#333333`, captured on macOS 27), so the stroke of the pane no longer shows through it in dark (#1304).
- **New:** `ztk::style scheme light` or `dark` sets the color scheme from a script, and keeps it at a change of the system; `ztk::style scheme system` follows the system again. The "Dark mode" switch of `examples/gallery.tcl` uses it, and `::tk::colorscheme` in Tk on Wayland (#1212).
- **New:** `text` has peers: `peer create` makes a text that shares the content, the tags, the marks, and the undo stack, with its own `insert`, `current`, and selection, and `peer names` gives the other peers (#1205).

- **Windows:** the CSS property `backdrop` shows the backdrop of the system on Windows 11: Mica for the materials of a window, and Acrylic for those of a menu, a popover, or a tooltip. Direct3D 12 erases each hole, and the window sets its DWM backdrop from the materials of the frame. The Fluent sheet puts Mica behind each toplevel and dialog, with clear frames, labels, and the notebook (#1078).
- **New:** on Linux (Wayland), the styles follow High contrast (`prefers-contrast: more`) and the fonts follow the text scale of GNOME (`text-scaling-factor`), from the settings portal, at the start and at each change (#1226).
- **Windows:** the styles follow the settings of accessibility of Windows while the app runs: a high contrast theme (`prefers-contrast: more`, with the scheme of its window color and strokes in the text color in the Fluent theme), Transparency effects (`prefers-reduced-transparency`), and Text size (the fonts grow with it, up to 225 %). `ztk::has` gives 1 for each `system-` feature (#1226).
- **New:** the styles follow the settings of accessibility of macOS and iOS while the app runs: `@media (prefers-contrast: more)`, `(prefers-reduced-transparency: reduce)`, and `(prefers-reduced-motion: reduce)`, with stronger text and strokes in the macOS theme for Increase contrast. `ztk::style system` gives each setting, `ztk::has system-contrast` and the other `system-` features tell which ones the backend reads, and `.` gets `<<AccessibilityChanged>>` (#1226).
- **msgcat starts in the language of the user on macOS and in a browser** (ztk#1068). With no LC_ALL, LC_MESSAGES, or LANG, as for an app that the Finder starts, ztk takes the first preferred language of macOS or iOS. A web page gives `navigator.languages[0]`. So `mcload` loads `en.msg` on an English system, as wish does.
- **msgcat** starts in the locale of the user (#1068). ztk gives msgcat the first of `LC_ALL`, `LC_MESSAGES`, and `LANG` of the environment, also with no capability `env`, and on Windows with none of them the language of the user (`GetUserDefaultLocaleName`, `en-US` gives `en_us`). So `mcload` of a folder with `en.msg` loads it on an English system.
- **Spell check on Windows**: `entry`, `ttk::entry`, and `text` have `-spellcheck` (default 0) and `-spelllanguage`. With the spell check of Windows, a misspelled word gets a red wavy line, and the menu of text offers the suggestions, Add to dictionary, and Ignore (#1080).
- **Windows:** the entry, the spinbox, the combobox, and the text have the keys of a text box of Windows (#1080). Control-A selects all, Control-Shift with an arrow selects by a word, Control-Backspace and Control-Delete delete a word, and Control-Insert, Shift-Delete, and Shift-Insert copy, cut, and paste. A right click, Shift-F10, or the Menu key shows the menu of text of Windows: Undo, Cut, Copy, Paste, Delete, and Select All.
- **wm iconify** minimizes the window (#1096). On Windows, `wm iconify` and `wm state . iconic` minimize the window, and `wm deiconify` and `wm state . normal` put it back, maximized if it was. `wm state`, `winfo ismapped`, and `winfo viewable` follow a window that the user minimizes or puts back with the taskbar. On Wayland with the title bar of ztk, `wm iconify` asks the compositor to minimize the window; Wayland has no request to put it back.
- **Speed:** a canvas item takes about 1,300 bytes, from 1,530: the items live in slots, the coordinates in one pool, and only a text item has a text cache (#1234).
- **Speed:** canvas items with equal options share one style: 1,000,000 rectangles with one fill take about 210 bytes each, from 1,300 (#1235).
- **A raise, a lower, a delete, and `find above` of one canvas item no longer scan all the items** (ztk#1236). The display order is a list of chunks of 512 items, and each item knows its chunk. With 100,000 items, a raise of 20,000 items by their IDs takes 3 ms, from 381 ms, and 20,000 deletes take 3 ms, from 407 ms.
- **Fixed:** with `--direct`, a finger on a touch panel scrolls a view, and a tap no longer presses a button at the start of a drag (#1337). The panel gives the `touch` events of each finger, as on Wayland, so the core makes the tap, the pan, and the glide. A multitouch panel (the Raspberry Pi Touch Display 2, and the USB panels of protocol B) gives one finger for each slot, where before its fingers were one point that jumped between them.
- **Fixed:** with `--direct`, a slow drag on a resistive touch panel scrolls (#1337). Such a panel loses the contact for about 100 ms during a slow drag, so the drag came as many short touches. A panel with one touch and no slots now has a debounce of 150 ms by default, which joins the pieces into one touch; a multitouch panel keeps 0, so its tap ends at once. `--touch-debounce` sets it for each panel.
- **Windows:** the latency `input to draw` of `ZTK_FRAME_STATS` counts from the key or the click (#1344). It counted from about 20 ms before it, since the time of a message of the system is on the tick count, which steps by 15.6 ms and runs behind the clock of ztk. The time of an event, `%t`, is now on the clock of ztk too.
- **Fixes:** `winfo rootx`, `winfo rooty`, `%X`, `%Y`, and `winfo pointerx` give places on the screen, as in Tk, and `menu post`, `tk_popup`, `winfo containing`, and `event generate -rootx` take them. On macOS they follow the window after a move or a tile, and `wm geometry` gives the place of the frame. A backend that does not know the place of a window, as Wayland, uses the place of `wm geometry +X+Y` (#1345).
- **Faster:** `--direct` draws only what changed in a frame (#1346): the quads that changed since the last frame and those that read a changed patch of the atlas, as the Wayland backend does, on several threads when the change is large. A frame with no change writes nothing and flips nothing. On a Pi 5 with an 800x480 HDMI panel, the CPU render of a frame of a finger scroll went from 4.5 ms to 1.5 ms (p50). `ZTK_FRAME_STATS=1` prints the parts of each draw as `direct draw`.
- **New:** `--direct` draws through KMS (#1346): on any connector of any DRM card, as the HDMI ports of a Raspberry Pi 5 (which have no `/dev/fbN`) as well as its DSI panel. `--connector HDMI-A-1` picks the display, else the first connected. It flips two buffers at the vertical blank, so a frame never tears, writes only the rows that changed, and puts back the mode of the console at the end. `--output auto` tries KMS first and then the framebuffer; `--output kms` and `--output framebuffer` choose one. Each frame starts just before the blank that shows it, which took the time from a finger to the screen from 26.5 ms to 21.5 ms (p50) on a Pi 5 with an HDMI panel; `--frame-clock timer` keeps the old timer. `ZTK_FRAME_STATS=1` prints `input to vblank`. See [Slow frames](docs/debug/frames.md).
- **Speed:** a canvas item takes about 120 bytes at 1,000,000 rectangles, from 210: the items with the same tags share one list, and only a text, image, bitmap, or window item has the fields of its own place and size (#1351).
- **Windows:** `wm geometry +X+Y` moves the window to that place, and `wm geometry` gives the place of its frame (#1357). `winfo rootx`, `winfo rooty`, `%X`, and `%Y` give places on the screen, so `tk_popup` opens its menu at the pointer. A place from the right or the bottom edge, such as `-0+0`, keeps the place of the system for now.
- **The header of the site matches the one of ztcl** (owner request). The shared links keep one place, the switch of the two sites opens the same part of the other site, and the font of the header loads before the first paint.
- **The web build is a runtime**: `ztk runtime install web` downloads the web build of the release (`ztk.wasm`, `ztk.js`, `webgpu.js`, and the fonts), and `ztk bundle --target web` uses it when no web build is next to the program, as the other targets do. `zig build runtimes -Druntime-targets=web` builds it into `lib/ztk/runtime/web/` (#1370).
- The thumb of a scrollbar keeps a contrast of 3 to 1 on a `-background` of the script, as text does. In the dark scheme it was almost white on a light fill (ztk#1374).
- **Fixed:** `--direct` no longer takes the CEC input of an HDMI port for a mouse (#1380). A mouse needs relative axes and a left button, as in libinput. On a Raspberry Pi it drew a pointer at the corner of the panel.
- **Fixed:** a finger drag on a canvas moves the widgets of its window items (#1381), so a list of widgets in a canvas scrolls on a touch panel.
- **Added:** `--direct` shows a splash at the start (#1383). The lamplighter walks in, lights a street lamp, and its light runs over the words "powered by ztk"; after 2 seconds the splash fades into the app. A key or a touch skips it. `--splash none` turns it off, and `--splash FILE` shows a PNG or an SVG of the app. With `--allow audio` and a sound device, a short jingle plays.
- **Added:** `ztcl::audio` plays on Linux through ALSA, so the splash of `--direct` plays its jingle with `--allow audio` (#1383). ztk pins ztcl at the merge of ztcl#1616, which loads `libasound.so.2` at run time; with no library, no permission, or no device the sound is silent.

## v1.0.0-beta.10 (2026-12-05)

`ztk::photo` and `PHOTO data`, canvas `postscript` and `image`, `wm manage`, variable Inter weights, the network policy of `socket`, a signed Mac app from `ztk bundle`, trackpad scroll in pixels, the share sheet, and fixes for Wayland, macOS, Windows, iOS, and Android

- **New:** `PATHNAME postscript` of a canvas gives a page of Encapsulated PostScript with the comments of DSC 3.0, or writes it with `-file` or `-channel`, with the options of the manual page of Tk (#853).
- **New:** `PATHNAME image IMAGENAME ?SUBSAMPLE? ?ZOOM?` of a canvas draws the items into a photo, as in Tk 9 (#853).
- **New:** `wm manage FRAME` gives a frame or a labelframe a window of the platform, and `wm forget` makes a managed frame or a toplevel a frame of its parent again, as in wish 8.6 (#1092).
- **New:** `ztk --net POLICY` and the key `net` of `ztcl.project` set the network policy of `socket`: `loopback` (the default), `any`, or an allowlist. A policy other than `loopback` from the project needs the consent of the user (#758).
- **New:** `ztk bundle` with no script reads `ztcl.project` of the current folder, as `ztk run` does. A flag replaces its key.
- **New:** `pack` has the old syntax of Tk 3 that Tk 8.6 still has: `pack append`, `pack before`, `pack after`, and `pack unpack`, with lists of words such as `{top padx 20 expand fill}` (#1192). oldpack.test of the Tk suite passes in full.
- **New:** `event generate -warp 1` moves the pointer that `winfo pointerxy` gives to the place of the event, and the window `{}` is the screen (#1195). bind.test of the Tk suite runs to its end.
- **New:** on macOS, a right click or a Control-click on an entry, a spinbox, a combobox, or a text shows the menu of text of macOS (#1075): Look Up with the word under the pointer, Cut, Copy, Paste, and Select All. `ztk::mac::lookup` shows the popover of Look Up for a word at its place in the window.
- **New:** on macOS, the Services menu has the services of text for the selection of an entry, a spinbox, a combobox, or a text (#1075): a service gets the selected text, and the text of a service such as Convert Text replaces the selection.
- **New:** on macOS, the entry, the spinbox, the combobox, and the text widget have the keys of the text system of Cocoa (#1075): Command-C, X, V, Z, Shift-Z, and A; Command and Option with the arrows, with Shift to select; Option-Delete, Command-Delete, and Option-Forward Delete; and the keys of Emacs Control-F, B, N, P, D, H, and K. Command-C and the other Command keys did nothing in a text field before, outside a menu.
- **New:** the macOS look moves a progress bar to a new value in 0.5 s with `ease-in-out`, as the width animation of AppKit (#1074). A sheet gives the bar its timing with a transition of `min-width` on `TProgressbar::bar`; with none, the bar eases in 0.2 s, as before.
- **New:** the macOS look draws the scroll bar as the NSScroller of macOS 27 (#1074): a track of 11 points with round ends and a knob as wide as the track, in the colors of a capture, light and dark. With "Show scroll bars: Always" in the settings, the scroll bar always shows, as the legacy scroller does; else the track and the knob show while the view scrolls and on hover, and fade out after. The media feature `@media (-ztk-scrollbars: always)` gives a style sheet the setting.
- **New:** a list, a text, a tree, and a canvas stretch past an end under a trackpad on macOS and spring back, as the elastic edge of AppKit does (#1074): the pixels past the end show as a band that grows slower than the fingers and never reaches the length of the window, and the band springs back 80 ms after the last step, in 300 ms. Only the pixels of a trackpad stretch a view; `yview scroll` from a script stops at the end. Reduce motion turns it off.
- **New:** the web build has `clock`, with the time and the time zone of the page, and the IANA zone data of the build for `-timezone` (#1057). The check of `ztk bundle --target web` no longer reports `clock`. The module grows by 71 KB, which is the zone data.
- **New:** an app of the web build reads its own files with `open`, `read`, `gets`, `eof`, and `close` (#1047). `open` reads with the mode `r` or `rb`; a mode that writes and a pipe give an error. The check of `ztk bundle --target web` finds only those, and `examples/observe-mock` reads `app.css` on the web as on the desktop.
- **New:** `ztk bundle --target web -o Name.zip main.tcl [files]` checks the app, then writes a zip with the folder `Name/` that a web server serves as it is: the module with the app, `index.html`, a `main.js` that starts it, `ztk.js`, `webgpu.js`, the fonts, the icon of `--icon`, and a README (#1025). With a finding it writes no zip, unless `--force`.
- **New:** `--serve` of `ztk bundle --target web` serves the folder of the zip on `127.0.0.1`, opens it in the browser, and prints the console of the page in the terminal (#1025). `--port N` and `--no-open` change the port and keep the browser closed.
- **New:** `ztk bundle --target web --check main.tcl [files]` checks an app for the web build (#1025): a scan of the scripts for the commands that a page does not have, and a run of a few seconds with no capability and the commands of the web build. It prints each finding with its file, its line, and the fix from the table of [Put an app on the web](docs/web-port.md), and exits with 1 when it finds something.
- **New:** `picture(path)` and `widgets(path)` of `ztk.js` give a page the PNG of `ztk::snapshot` and the rows of `ztk::tree` (#798). `tests/web-snapshot.sh` checks that `ztk::snapshot`, `ztk::tree`, and `ztk::debug` give the same answers on the desktop, with each renderer of the web build, and in a web worker.
- **New:** the macOS look draws the rest of the controls as AppKit on macOS 27 (#1071): the pop-up and pull-down buttons (`ttk::menubutton`, `menubutton`, `tk_optionMenu`) on the bezel fill, the combo box with its arrow button, the stepper of a spinbox, the segmented control (`ttk::radiobutton` with the class `segmented`; a parent frame with the class `segmented` draws one track, and the selected cell stays inside it with its own round corners), the track of the progress bar, and the table (`ttk::treeview`, `listbox`) with no stroke, a header of 11 points, and the gray selection of a view without the focus. macOS draws no size grip. `tools/native-ref/macos/controls.swift` shows the same controls in a real AppKit window for a capture.
- **New:** the macOS look draws `ttk::notebook` as the tab view of AppKit: the tabs are a segmented control centered on the top edge of a rounded pane. `ttk::labelframe` and `labelframe` are the group box of AppKit, and labels and check boxes draw no background. The default button (`-default active`, of Tk or of ttk) has the accent fill in each look, from the new pseudo-class `:default` (#1071). `zig build native-ref` measures the tab view, the box, the combo box, the pull-down button, the scroller, and the spinner too.
- **New:** `ztk::mac::titlebar` sets the title bar of a window on macOS (#1073): the toolbar style of AppKit (`-style automatic|expanded|preference|unified|compact`), a transparent title bar, content that fills the window under the title bar (`-fullsize`), and the title. It gives the height of the title bar over the content. See [ztk::mac::titlebar](docs/commands/mac/titlebar.md).
- **New:** the CSS property `backdrop` puts a material of the system in place of the background of a widget (#1073): on macOS the NSVisualEffectView materials (`sidebar`, `menu`, `popover`, `titlebar`, `header`, `sheet`, `hud`, `tooltip`, and others), with the blending of the window behind, the state of the key window, and Reduce transparency. Elsewhere the background shows. The sidebars of the macOS look (`Listbox.sidebar`, `Treeview.sidebar`) use the sidebar material. See [Materials of the system](docs/styling.md#materials-of-the-system).
- **`ztk bundle` signs a Mac app for other Macs** (#954): `--mac-identity` signs with a Developer ID, the hardened runtime, a secure timestamp, and the JIT entitlement, and `--notarize PROFILE` sends the app to Apple with `notarytool`, waits, and staples the ticket. `--sign-dry-run` prints the commands on any host, for a CI job with no certificate. The macOS docs say how a user opens an app with an ad hoc signature.
- **Fonts:** Inter draws from its variable font, so a weight from 100 to 900 draws as that weight: a style sheet can give 500 or 600 (#892).
- **Games:** `game save` on a desktop writes to the data folder of games of each platform, with the name of the app, in place of the current folder (#946).
- **iOS, Android:** a `ListScreen` has `insertRows` and `deleteRows`: after a change of the data, the rows come and go with the animation of the system on iOS, and with fades on Android (#915).
- **iOS, Android:** `$screen add image -image PHOTO` shows a Tk photo in a native image view of a screen or a stack (`UIImageView`, `ImageView`), at the width of the column or at `-height`, with `-fit` `fit`, `fill`, or `stretch` (#919).
- **iOS, Android:** a native text field has `-keyboard text|number|decimal|email|url` (#917).
- **iOS, Android:** `$screen add segmented` and `$screen add picker` choose one item of `-items`: a segmented control, and a pop-up button on iOS or a drop-down list on Android (#916).
- **Mobile and macOS:** `ztk bundle --url-scheme NAME --file-type EXT` makes an app of macOS, iOS, or Android own a URL scheme and a file type. A link or a file that the system opens in the app gives `<<OpenURL>>` or `<<OpenFile>>` on `.` with the URL or the path in `%d`, at the launch and while the app runs. A file from out of the root folder of the app is copied to `/ztk-opened`. `ztk::inject . url|file` sends the same events in a test (#904).
- **Photos:** `PHOTO data` gives the pixels as rows of colors, or the bytes of PPM or PNG with `-format`, and `PHOTO write` puts the same bytes in a file, as in wish 8.6 (#968).
- **Photos:** the new command `ztk::photo` resizes, crops, rotates, and flips a photo, and reads and applies the EXIF orientation of a JPEG or a PNG (#900).
- **Photos:** `photo copy` copies a region of a photo, with `-from`, `-to`, `-zoom`, `-subsample`, `-shrink`, and `-compositingrule`, as in Tk (#752). It gave `bad option "copy"`, and the message listed `copy`.
- **Share sheet:** `ztk::share::sheet show` shows the share sheet of the system with a text, a link, or a file, next to a widget, and `-command` gets the service that the user picked (#903). It works on macOS (`NSSharingServicePicker`), iOS (`UIActivityViewController`), Windows (`DataTransferManager`, #1005), Android (`ACTION_SEND`, text and links only), and the web (`navigator.share`, text and links only, #1004). `ztk::has share::sheet` tells where it works.
- **Styles:** a gradient takes stop positions and more than two stops, a flex item with `display: none` takes no space, and `ztk::style diagnostics` names a value that ztk does not support or that has no effect (#754, #771).
- **Threads:** a message of another thread wakes the window loop at once on X11, Wayland, macOS, and Windows, and in the headless backend on Linux and macOS (#827). The loop looked at the queue of messages each 5 ms while a thread ran: 1,000 synchronous `thread::send` calls to the main thread took 6.3 s in a window on macOS, and take 0.4 s. An idle program with one idle thread uses as much CPU as one with no thread. Android, iOS, and the direct backend keep the poll of 5 ms.
- **Trackpad scroll in pixels on macOS, Wayland, and the web build** (#830): a trackpad or a Magic Mouse on macOS, a finger on a Wayland touchpad, and a wheel event of a browser in pixels are `TouchpadScroll`, so a listbox, a canvas, a text, and a treeview move by the pixels of the fingers. The web build scrolled 10 times less than the macOS build for the same motion; now the two give the same view. A mouse wheel keeps its steps. `listbox yview scroll N pixels` with a whole N now moves by N pixels: it went to the row at the top, so a pan of less than a row did nothing.
- **Web:** `tk_getSaveFile` opens the save dialog of the browser (`showSaveFilePicker`) where the browser has it, and the close of the file writes the file of the dialog; a cancel gives an empty string, and a browser with no such dialog downloads the file as before. `tk_chooseDirectory` opens the picker of a folder and gives a copy of the folder in `/picked` (#786). `examples/web-notepad` opens, edits, and saves a text file.
- **Web:** files in memory for the web build (#902). With `allow: ["file"]` of `mount`, or `--allow file,channels` of `ztk bundle`, a script has `open`, `file`, and `glob`. `tk appdata` is /appdata, that the page saves in IndexedDB and loads at the next start; `tk_getOpenFile` opens the file picker of the browser, and `tk_getSaveFile` gives a path in /downloads that the browser downloads at the close of the file.
- **Windows:** a window that Direct3D 12 draws shows its frames through DirectComposition, with their alpha, so the backdrop of `ztk::win::backdrop` (Mica, Acrylic) shows where a toplevel is transparent, such as with `:root { background-color: transparent }` (#1078).
- **Windows:** the Fluent sheet draws the rest of the controls with the values of WinUI 3 (#1077): the notebook as a TabView, `labelframe` as a settings card, the combobox and the menubutton as a ComboBox and a DropDownButton, the menu as a MenuFlyout, the progress bar, the scroll bar with a thin thumb at rest, and the list and the tree with the subtle selection and its accent bar.
- **Docs:** the help of `ztk bundle` lists the environment variables that a bundled app reads: `ZTK_HEADLESS`, `ZTK_NO_ANIMATION`, `ZTK_RENDERER`, and `ZTK_FRAME_STATS` (#953).
- **Docs:** the guide [Put an app on the web](docs/web-port.md) puts an app of the `ztk` program on a web page, with the observe mock-up as the example: the changes for the web build, `ztk.wasm` from npm or `zig build wasm`, `ztk bundle --target wasm`, the page with `mount`, the fonts, and the server (#760).
- **Docs:** the command reference groups its commands by area, such as Widgets, Geometry managers, and Events and bindings, in the left rail and on the index page (#1001). Each entry of `docs/reference/` names its area, and the Previous and Next links follow the same order.
- **Tests:** `ztk --headless --fake-native ios|android` runs a script with the fake native views of the headless backend, so a test of the native UI of an app runs in CI with no Simulator or emulator (#918).
- **Fixes:** a redo of a group of edits in a text runs the edits in their first order: a redo of two inserts stopped ztk (#1186). A widget path that ends with a dot, such as `.m.`, is valid, as in wish (#1189).
- **Fixes:** the ztk program sets `tk_strictMotif` to 0 at the start, as Tk does (#1198). filebox.test of the Tk suite runs to its end.
- **Fixes:** on iOS a two-finger scroll of a trackpad and a mouse wheel reach the app (#1008): an iPad with a trackpad or a mouse, and the trackpad of the Mac in the iOS Simulator. They come as `<TouchpadScroll>`, or as `<MouseWheel>` with 120 for each 100 pixels. They gave no event before.
- **Fixes:** an error of a timer or of another event script kept only its message in `errorInfo` and in the `-errorinfo` of `interp bgerror`: the trace of the error was lost. The `source` of an app of the web build now gives the line of the file in the trace of an error.
- **Fixes:** `ztk::style load` accepts a path in the folder of the main script, such as `[file join [file dirname [info script]] app.css]`, and a path under `//zipfs:/app/` in a bundled app and on the web (#1023). It gave `is outside the style folder` before.
- **Fixes:** `ztk bundle -o DIR/FILE` makes the folder `DIR` when it does not exist, for a program, an Android package, and a web module, as it does for an app bundle of macOS and iOS (#1024). It stopped with only `FileNotFound` before. A folder that cannot be made gives an error with its path.
- **Fixes:** `ztk::debug mark` and `diff` wait for the render thread, as `ztk::snapshot` does. A mark could hold an older frame, and a diff counted the whole window (#798).
- **Fixes:** the ttk widgets of the modern look have room at their edges, as in the themes of Tk, so a script with little `-padx` of its own, such as the Login dialog of tkchat, is no longer crowded (#1070). The notebook insets its tabs and its client area, and its page; a button, a check button, a radio button, and a menu button keep a margin for the focus ring inside their window; a label and a label frame have padding. The sizes come from the new spacing scale of the theme (`--space-1` to `--space-5`). `ttk::style lookup` gives them, and `configure` of `-padding`, `-margin`, and `-tabmargins` changes them.
- **Fixes:** an entry and a label with a `-textvariable` match wish when the variable has a read trace or changes in a validation (#1103). A read trace that fails counts as a missing variable, so a widget can link a variable before the app defines the procedure of its trace; ztk gave the error and made no widget. An entry reads the variable once when it links it, so its read trace runs once. A ttk entry does not validate a change of its variable and keeps `-validate`, so an app can write the variable in its `-validatecommand`; ztk set `-validate none`. A classic entry keeps its text when the variable changes in a validation. The tiny spreadsheet of the Tcler's Wiki needs each of these.
- **Fixes:** a gray or an RGB PNG with a `tRNS` chunk shows its key color as clear, as the PNG specification says. ztk read `tRNS` only for a PNG with a palette, so the sprite of the player of danmaku.tcl (#1103), a gray PNG of 4 bits, had a black square around it. A gray PNG of 16 bits keeps its full sample for the compare.
- **Fixes:** TkDiff 5.7 runs (#253). The first text or listbox with `-setgrid 1` now holds the grid of its toplevel, as in Tk: `wm grid` gives its grid, ignores other values while it holds it, and hides it after four empty values until the widget is configured again. A canvas called its `-xscrollcommand` and `-yscrollcommand` at each redraw when it had no scroll region; it now calls them after a resize, a configure, or a change of the view, as Tk does. TkDiff redraws a photo of its map in that command, so ztk ran it without end. `tests/famous-apps.sh` runs TkDiff.
- **Fixes:** in a container with `display: flex`, the items follow the order of creation of the children, as in CSS (#944). An item that `flex` added before the first style pass went first, and an item that `flex forget` left and `flex` added again went last, so a row of a sidebar could show its parts out of order. `raise` and `lower` keep the order. A container of the `flex` command alone keeps the order of the command.
- **Fixes:** a headless run ends when only the caret timer of a focused entry, spinbox, or text is left, so a screenshot run needs no `--exit-after-frames`.
- **Fixes:** a switch of the theme shows at once in each widget (#938). A button has a transition of its colors, so after a switch it showed the old colors until the transition ended. In the headless backend the clock moves only in a wait, so a script that switched the theme and took a snapshot after `update` got buttons of the old theme. A change of the stylesheets or of the scheme of the system now has no transition; a change of state, such as `:hover` or a class, keeps it.
- **Fixes:** `entry`, `ttk::entry`, `spinbox`, `ttk::spinbox`, and `ttk::combobox` place a text that fits the field by `-justify`. The text was always at the left.
- **Fixes:** the checkbutton and radiobutton draw `-image` next to the indicator, and the classic widgets show `-selectimage` and `-tristateimage` in their states.
- **Fixes:** `ztk --headless --screenshot FILE` writes the last frame also when the script calls `exit`.

## v1.0.0-beta.9 (2026-12-04)

- **Fixes:** `ztk` with no script stopped with SIGILL in a ReleaseSafe build on glibc 2.42 and later. The shell set raw mode with `tcgetattr` of glibc, which wrote 16 bytes past the termios of Zig; ztcl now uses the ioctls of Linux (ztcl#1411). `tests/shell-pty.sh` starts the shell on a pseudo terminal.
- **Fixes:** on Hyprland the pointer and the keyboard did nothing: the Wayland client gave the id of a deleted callback to the seat before it handled the last event of the callback (ztk#881).
- **Wayland:** ztk draws with Vulkan when the compositor lists only modifiers that are not linear, on the GPU of the dma-buf feedback. The CPU renderer draws again only the parts of a frame that changed. `ZTK_RENDER_DEBUG=1` prints the dma-buf formats, the Vulkan devices, and the times of the CPU renderer (ztk#881).
- **The observe panel on the site:** the page "The observe panel, live" runs `examples/observe-mock` in the browser, with made-up data, as one WebAssembly file of `ztk bundle --target wasm`. The home page and the page of WebAssembly apps have a card for it. On a phone the page shows a picture (#923).
- **Fixes:** an app of a web bundle has `argv`, `argc`, and `argv0`, as in wish: `argv` was missing, and a script that read it failed. The option `fonts` of `mount` in `ztk.js` works: `mount` did not pass it on (#923).
- **Images in the web build:** `image create photo` reads JPEG, WebP, and AVIF with the decoders of the browser, and gives the image at once, as in the native build. The page decodes the images of an app bundle before its script starts, so these load in each browser.
- **Fixes:** `-cursor` works on X11. Each widget showed the arrow. The cursor comes from the cursor theme of the user (`XCURSOR_THEME` and `XCURSOR_SIZE`, or `Xcursor.theme` and `Xcursor.size` of the X resources). The open and the closed hand of ztk replace a `grab` or `grabbing` that the theme lacks, and a glyph of the cursor font replaces each other missing shape (#866).
- **Fixes:** the hands of the cursor sheet are hands: a pointing hand, an open hand, and a closed hand, with round fingers and a thumb. On Windows, `-cursor grab` was the pointing hand and `-cursor grabbing` the arrows of a move; now each one is its own hand, from the same art.
- **Fixes:** `puts stderr` goes to the standard error with `--allow thread`; it went to the standard output (ztcl#1338).
- **Changes:** `tk windowingsystem` gives the value of Tk: `win32` on Windows, `aqua` on macOS, and `x11` on Linux and BSD, and on iOS, Android, and the web. It gave `ztk` on each platform. A script of Tk that tests the value now runs its branch for the platform. The new `ztk::platform` gives the backend: `wayland`, `x11`, `windows`, `macos`, `ios`, `android`, `web`, `direct`, or `headless`.
- **Fixes:** the web build tells the truth about the desktop of a browser. `ztk::has tray` gave 1 and `ztk::tray create` made a tray that no one saw; now a browser has no tray and no global shortcut. `ztk::has taskbar` is 1 only where the browser can show an app badge (`navigator.setAppBadge`), and `ztk::taskbar badge` sets that badge.
- **Fixes:** a handler of `interp bgerror` gets the message and the options dict of an error in a callback, as in Tcl.

## v1.0.0-beta.8 (2026-12-03)

A reference page for each Tk and ttk command, a web app in one file, drag pictures, native menus on Android, and the limits of threads. ztk uses ztcl v1.0.0-beta.8.

- **The command reference:** each command of Tk and ttk has a reference page, 62 pages, in the format of ztcl. The widget pages have pictures of each look, the bindings, and the states.
- **A web app in one file:** `ztk bundle` puts an app into one `ztk.wasm` for the web. A web app can draw as a transparent layer over its page.
- **The web build:** the frame loop rests when the app needs no frame, a `time` command reads the clock of the page, and the first WebGPU frame draws again after the check of a blank canvas.
- **Drag and drop:** a drag shows a picture of the dragged items, in the app and in the drag of the system on macOS and Windows. A list or a tree shows the insert line under a drag in the app. A window of Windows shows the drag image of another app.
- **Android:** menus show as native PopupMenus, and the list of a `ttk::combobox` shows as a native menu.
- **Threads:** `ztk` reads the limit flags of threads with the parser of ztcl, with a count limit for each isolation level.
- **The shell:** Tab completes the options, the values, and the widgets of Tk.
- **As wish does:** an app and its window have the name of the script. `puts stderr` goes to the standard error.
- **`ztk::game`:** a time scale, and a time that goes on over a new loop.
- **Fixes:** the title of a labelframe follows `-labelanchor`; the focus outline stays above the siblings that paint after its widget; the thumb of a scrollbar shows on a scroll only; a scrollbar requests a length of three widths; a canvas shape keeps its quads until it changes; each glyph stays under the clip in an animation; the color emoji of Inter draw in a window of macOS; the faces of Inter and JetBrains Mono stay on Windows; a HEIC file that the decoder of Windows cannot open gives an error.
- **The site:** the page "Why ztk?" with testing by an AI agent as its first chapter, a page on how the project is run, and a bar that stays inside a small window.
- **Designs:** the survey of the native platform APIs, with the device APIs of each platform, and the plan of the native selection widgets of Android.
- **Tests:** the site check runs each test and lists the failed ones at the end; `tests/web.sh` runs on macOS with the GPU of Chrome.

Known limits: on a phone in portrait after a turn, a tap on a game of the site can go to the wrong place (issue 722); the file dialogs and `ztk::snapshot` are absent in the web build (issues 786, 798).

## v1.0.0-beta.7 (2026-12-02)

A panel that watches a running app, the first stage of the game APIs, `ztk run`, and a playground that shows the output of a script. ztk uses ztcl v1.0.0-beta.7.

- **Watch a running app:** `ztk --observe` serves the observe service of ztcl in an app, and `ztk top PID` opens a panel in a window: the interpreters and threads with their compute units and memory, the stages of a frame, the count of widgets, and slow frames. See the page "Watch a running app". The panel in the browser build follows later.
- **`ztk::game`, stage 1:** a game loop with a fixed step and one draw for each frame, actions for keys, the pointer, and touch, a seeded random generator, saves, `game view -fit`, and a pause of a hidden app. Skate Pond runs on it. See the page "The game loop".
- **`ztk run`** starts the project of the current folder with the capabilities and the root folder of its project file. Each use-case example has a project file and a README with its command.
- **The playground** shows the output of `puts` in an Output panel under the preview, with a script error in a distinct color and a Clear button. In a page of your own, `mount` with no `log` option sends each line to `console.log`.
- **Safari** starts with the WebGL 2 renderer. With WebGPU, its first frame drew a label as a black box; `?renderer=webgpu` still selects WebGPU there.
- **`ztk code claude`** opens a live window that the agent builds in. The window talks on its standard input and output and has no network port.
- **Drag and drop:** the example and the guide work in dark mode, and a drag from an event of `ztk::inject` is an in-app drag.
- **From ztcl v1.0.0-beta.7:** the new shell in `ztk` with no script (the completion menu, the usage line, the help view), the capability lines of a script, and the hint for a capability that is off.
- **Docs:** the first group of the command reference is "All platforms", and `label` has a reference page.
- **Releases** build their targets in parallel, and each tag is a full release, marked as the latest.

Not in this release: `ztk init`, `ztk dev`, the observe panel in the browser build, the later stages of the game APIs (sprites, controllers, sound, physics), boot images, CSS grid, a build of aarch64-windows, and tests on a real phone.

## v1.0.0-beta.6 (2026-12-01)

The device APIs of a phone, a shell with a window, HEIC and SVG images, and a safer start on Windows. ztk uses ztcl v1.0.0-beta.6 with two later fixes: a Debug build is fast again, and `ztcl build` with no arguments builds the project of the folder.

- **The `ztk` program:** `ztk` with no script on a terminal opens a window and the shell of ztcl. `ztk runtime install` and `ztk runtime update` accept `--yes`.
- **Device APIs:** `ztcl::device`, `ztcl::location`, `ztcl::motion`, and `ztcl::audio` have a host on iOS, macOS, and Android. The device host also gives the network state, the battery, and the haptics.
- **WebAssembly apps:** `ztk::wasm::run` gives a module each family of the package `ztcl:device` that the module imports and that the app has the capability of.
- **Images:** `image create photo` reads HEIC photos with the decoder of the system on macOS, iOS, and Android 11 and later, and with WIC on Windows. A build with `-Dheif` adds a decoder where the system has none; it is off by default. A new SVG format reads the subset of SVG that icons use.
- **Translations:** the texts of the dialogs come from `msgcat` in the namespace `::tk`, as in Tk, so an app translates them with `mcset`.
- **Windows:** ztk loads each DLL of the system from the folder of the system. Update from an earlier beta.
- **iOS:** an app copies its last lines to the console before it exits. A game keeps its state through a turn of the phone.
- **Docs and site:** a new home page with a switch between ztcl and ztk, a button for the color theme, a page for each debugging tool with worked examples, and the page Translations. The demos of Tablelist run on Tcl 8.6 and 9.1 in the tests of known apps.

Not in this release: `ztk init`, `ztk run`, `ztk dev`, `ztk top`, CSS grid, a build of aarch64-windows, and tests on a real phone.

## v1.0.0-beta.5 (2026-11-30)

Signed runtimes that `ztk` downloads, flex layout, a full set of Linux desktop features, more native screens on phones, and JPEG and WebP. ztk uses ztcl v1.0.0-beta.5.

- **Runtimes:** `ztk runtime list|install|update|remove|path` downloads the runtime of each target from the release, checks the Ed25519 signature of the manifest and the SHA-256 of each file, and keeps it in the cache of the user. `ztk bundle`, `ztk --ios`, and `ztk --android` ask before a download, and take `--yes` or `ZTK_RUNTIME_DOWNLOAD=1` in CI. The Android runtime builds for arm64 and x86_64.
- **Flex layout:** a new geometry manager `flex` (also `ztk::flex`) and the CSS route `display: flex` follow CSS Flexbox. The docs examples resize by a drag.
- **Fast resize:** a window with 1,000 widgets resizes in about 1.2 ms with Vulkan and 9.5 ms with the CPU renderer on the test machine, from 13 ms and 24 ms. A window with 5,000 widgets went from about 130 ms to under 10 ms.
- **Linux:** the dark mode and the accent color of the desktop, one window for each toplevel on Wayland and X11, title bars drawn by ztk where the compositor draws none, a screen reader interface (AT-SPI), system fonts by family name, global hotkeys, a tray menu, the badge and progress of the dock, maximize, the X11 clipboard, and the X11 scale.
- **iOS:** a Tk window as a screen of a navigation stack, a date picker, a photo picker, the document picker for `tk_getOpenFile`, the alert and the color picker for the dialogs of Tk, the clipboard, `ztcl::open`, VoiceOver for Tk widgets, and the output of an app in the unified log. A layout that changes with the shape of the window no longer stays one turn behind after a rotation.
- **Android:** native lists with search and reuse of rows, tabs, text views, a date picker, a photo picker, a dark mode switch while native views show, and an app icon. A script error ends the app with status 1 and shows the error.
- **macOS:** VoiceOver for Tk widgets, and a focus outline on all four sides.
- **Native screens for WebAssembly apps:** the new interface `native` gives an app in Rust the native screens of iOS and Android: a navigation stack, lists, controls, alerts, and pickers.
- **Images:** JPEG and WebP decode with libjpeg-turbo and libwebp, compiled from pinned source and linked statically. No library to install. The browser build has no JPEG or WebP.
- **On the web:** the home page runs the game and the spreadsheet live. A tap on a game no longer pauses it.
- **The `ztk` program:** `ztk version` prints the version, the Tcl release, the target, the build mode, and the commit. `clock` gives the time in the zone of the system.
- **Docs:** native controls come first on the phone pages, each wasm interface has a guide and a reference, the menu follows the order that a new user needs, and the plugin host example has a new design.

Not in this release: `ztk init`, CSS grid, a build of aarch64-windows, and tests on a real phone.

## v1.0.0-beta.4 (2026-11-29)

The phone release: one Tk script runs on Android and iOS, with touch, native screens, and one command from a script to an app. ztk uses ztcl v1.0.0-beta.4 with its fixes on main.

- **Android:** a new backend draws with Vulkan, with the CPU renderer as the fallback. `ztk bundle -o Name.apk` writes a signed APK with the runtime, an icon (`--icon`), and no Android SDK. `ztk app.tcl --android` runs a script on a device or an emulator. The app targets Android 16. The tests ran in an emulator. No real device ran them yet.
- **iOS:** a new UIKit backend draws with Metal, with the CPU renderer as the fallback. `ztk bundle` writes an app for the Simulator or a signed app and an `.ipa` for a device, with an icon, a privacy manifest, and the keys of `--ios-plist`. `ztk app.tcl --ios` runs a script in the Simulator. An app follows rotation, dark mode, and Dynamic Type, takes text from the soft keyboard, and writes its output to the unified log. The tests ran in the Simulator. No real device ran them yet.
- **Touch:** events for each finger, a scroll with a finger and a glide after the lift, a long press as button 3, pinch events, and events for the lifecycle, the insets, and the soft keyboard. Adds `tk touchscreen`, `tk appdata`, and `wm attributes -orientation` and `-zoom`.
- **Native screens, a first version:** `ztk::ios` and `ztk::android` make screens and controls of the platform from Tcl: a navigation stack, list screens with swipe actions, tab screens, alerts, labels, buttons, switches, and text fields. `ztk::ios` also has a text view, a row over the keyboard, and search and reorder in a list. Each class has a reference page.
- **Drag and drop:** inside an app on each platform, and drops of files and text on the web build.
- **WebAssembly apps:** ztk runs an app in Rust, Go, or JavaScript through the interface `tk`, from a file, a folder, or an https URL, in a sandbox.
- **On the web:** `tk_messageBox`, `tk_dialog`, and `tk_chooseColor` show in the window and wait, in a browser with JSPI. A menu popup no longer stays empty. The games play by touch on the game itself and fill the screen of a phone.
- **Windows:** UI Automation gives a screen reader the widgets, with button presses, the focus, and the text of an entry. Menus have the dark look in the dark scheme.
- **macOS:** `ztk bundle` signs a program on a machine with no signature command. A focus outline shows on all four sides.
- **Text and fonts:** color emoji from CBDT and CBLC tables, and one glyph for an emoji sequence. The text widget keeps its lines in a gap buffer.
- **Tk compatibility:** the `tk::` names of the 17 classic widgets, the event type `TouchpadScroll`, `wm geometry` in grid units, a kept size when propagation goes off, and a named font in a ttk style.
- **Limits:** new bounds for canvas arcs and tag expressions, listbox and pane sizes, text indexes, and photo fills. The pixels of a photo count in the memory limit.
- **The `ztk` program:** `--help` for each subcommand, one page for the program (`docs/cli.md`), `ztk code claude`, and the clock with no flag. Each release has a symbol file, a Scoop manifest, and winget manifests.
- **Docs:** a section for each platform with pictures, a reference page for each `ztk::` command, a Use cases section, three games that teach Tk, and each example in a window.

Not in this release: a layout manager with CSS rules, `ztk init` and `ztk run`, the file picker of a browser, and tests on a real phone.

## v1.0.0-beta.3 (2026-11-28)

ztk on ztcl v1.0.0-beta.3, which has a fix of a fault that deletes files.

- ztk uses ztcl v1.0.0-beta.3. **It fixes a loss of files:** `file delete -force DIR` in host mode went into a folder behind a symbolic link in DIR and deleted the files of the target. See the changelog of ztcl.
- Adds the default `bgerror` command of Tk: an error of a background script shows in a dialog.
- Adds color emoji in the built-in text path, from a fallback face.
- `wm state zoomed` and `wm attributes -zoomed` maximize a window on Windows.
- `ztk bundle` signs a Windows program with a signer in Zig (Authenticode), with no tool of Windows.
- A command of a capability that is off gives a hint that names the capability.
- The error of a build with no display backend names the system.

## v1.0.0-beta.2 (2026-11-28)

The second beta of ztk 1.0. It builds on ztcl v1.0.0-beta.2, and it is the first 1.0 beta with release archives and a Homebrew formula: the release of v1.0.0-beta.1 stopped in its test step.

- ztk uses ztcl v1.0.0-beta.2: more of Tcl 9.1 in the 9.1 mode, and fixes of `regexp`, `format`, `binary decode`, and `try`. See the changelog of ztcl.
- Adds `bind` for a sequence of events, such as `<Double-1>` after a key or `<a><b>`. The rules are those of wish 8.6.16.
- Adds the `send` command for the application of the caller: the name of `tk appname` runs the script, and each other name gives `no application named`.
- Adds `ztk::win::fileassoc`: the file associations of a program on Windows.
- `tk fontchooser show` opens the font dialog of Windows.
- A canvas bitmap item reads the XBM file of a name of the form `@file`.
- A canvas image of a dense photo (2x or 3x) draws at its logical size.
- The built-in text path places a combining mark by the GPOS anchors of the font.
- Fixes `canvas raise` and `canvas lower`: the order of the items is the order of wish, and the commands take linear time. The tklib demo plotdemos13 now ends.
- Fixes the errors of `button`: the error codes of Tk, and checks of four options.
- Fixes the text widget: a tag of colors keeps the line heights of the text.
- Fixes three Tk color names that differed from wish.
- Fixes the tests of the release: the test binary stays below the address limit of the release workflow.

## v1.0.0-beta.1 (2026-11-28)

The first beta of ztk 1.0. ztk adds native clients for Wayland and X11 with no C library, the native look of each platform, drag and drop, the tray, the taskbar, and the jump lists, `ztk bundle --target` for each platform from any host, the `ttk` widgets, the canvas, `ztk::debug` and `ztk --mcp` for agents, and the WebGPU renderer of the web build. ztk follows Tcl 9.1 by default (the breaking change below).

- **Breaking:** ztk follows Tcl and Tk 9.1 by default: the `ztk` program, the programs of `ztk bundle`, and the web build. Tk reports 9.1.0. A script of 8.6 can break on the differences of the language: an integer with a leading zero is decimal, a bad byte in an encoding is an error, and the other changes of [Tcl 9.1 and Tcl 8.6](https://github.com/beetlebugorg/ztcl/blob/main/docs/tcl91.md). Run such a script with `ztk --tcl 8.6`, `ZTCL_TCL=8.6`, or `ztk bundle --tcl 8.6`. The widgets are the same in both releases, and the widget changes of Tk 9.0 and 9.1 are not in ztk yet. libztk, the drop-in libtk8.6, stays at 8.6. See [Differences from Tk](docs/differences.md).
- Adds the Wayland client of ztk, with no C library: the wire protocol, the XKB key map, the pointer shapes, the clipboard, and the input method. The static Linux programs of a release open a window. The main window renders with Vulkan into dma-bufs, or with the CPU renderer. See [Linux](docs/platforms/linux/README.md).
- Adds an X11 client for a Linux desktop with no Wayland compositor.
- Adds drops of files and text from other apps (`tkdnd::drop_target`) and drags to them (`ztk::dnd drag`) on Windows, macOS, and Wayland. See [ztk::dnd](docs/commands/dnd.md).
- Adds `ztk::tray` on Windows, macOS, and Linux (StatusNotifierItem), and `ztk::has`. See [ztk::tray](docs/commands/tray.md).
- Adds `ztk::taskbar` (Windows and macOS), `ztk::recent`, and `ztk::hotkey` (Windows). See [ztk::taskbar](docs/commands/taskbar.md).
- Adds `ztk::win::backdrop`, `ztk::win::jumplist`, and `ztk::win::thumbbar`, and `ztk::mac::dockmenu` and `ztk::mac::tabbing`. See [ztk::win::backdrop](docs/commands/win/backdrop.md) and [macOS features](docs/platforms/macos/features.md).
- Adds the native look of each platform: Core Text with SF Pro, the native message box, color dialog, and file dialogs on macOS; DirectWrite with Segoe UI Variable, the Fluent controls of WinUI 3, the title bar in the scheme of the app, and the native dialogs on Windows; the `FileChooser` portal on Linux.
- Adds `wm attributes -fullscreen` and `-topmost`, and follows the less-motion setting of the system, on macOS, Windows, and Wayland.
- Adds `ztk bundle --target` for each platform from any host: a signed macOS app folder with `-o Name.app`, a Windows program with its icon, manifest, and version info, and a Linux program with a desktop entry. `ZTK_HEADLESS=1` runs a bundled app with no display.
- Runs famous Tk apps on ztk, and adds the option database: `option add`, `clear`, `get`, and `readfile`. See [Runs on ztk](docs/apps.md).
- Moves `ztk::terminal` to libghostty-vt through `ztcl::vt`, and adds `-shell` for the shell of ztcl. Runs the program of the terminal on the pseudo console of Windows.
- Adds the reference pages of the `ztk::` commands in `docs/commands/`.
- Adds builds for aarch64-windows, and an Arch Linux PKGBUILD in `packaging/arch/ztk-git`.
- Adds `zig build runtimes`: the `ztk` program of each target of `ztk bundle --target`, with the full GUI backend of its platform, in `zig-out/lib/ztk/runtime/`. The release programs for Linux now have the Vulkan renderer.
- `wm iconphoto` sets the window icon on Linux: `_NET_WM_ICON` on X11, and `xdg-toplevel-icon-v1` on Wayland.
- Adds `ztk::debug sources`, `ztk::debug why`, and `ztk::debug geometry`: the source of each option of a widget and its geometry chain.
- Adds `ztk::debug trace`: records of events, bindings, commands, option writes, geometry passes, dirty widgets, frames, focus, and grabs, with filters.
- Adds `ztk::debug mark` and `ztk::debug diff`: the pixels and the widgets that changed between two captures.
- Adds `ztk::debug explain`, `click`, `type`, `ran`, `changes`, and `tree`, short answers for agents, and `ztk --mcp`, which serves them as MCP tools.
- Adds the page "Debug a form": a live form with three bugs to find with `ztk::debug`, and the Console of the live snippets.
- The Inspect panel of the live snippets has tabs: the options with the source of each value, the bindings, the geometry chain, the scripts and procs, and the trace of the widget. A change of an option goes into the line of the code that set it.
- The Inspect panel has a Probe tab: probes and breakpoints on the lines of the procs behind a widget (`ztcl::probe`), and their records. A breakpoint stops the frames of the snippet until Continue.
- `ztk::debug why` gives `fileline`, the line of a command in its file, also inside a proc. A change of an option in the Inspect panel then goes into the line in the proc.
- Adds the `ttk` widgets `ttk::button`, `ttk::checkbutton`, `ttk::radiobutton`, `ttk::label`, `ttk::frame`, `ttk::labelframe`, `ttk::entry`, `ttk::separator`, and `ttk::sizegrip`, the command `ttk::style`, and the `classic` theme.
- Adds `spinbox`, entry validation, `-placeholder`, the search field, undo, and the `clipboard` command.
- Adds the `canvas` widget with all item types, scrolling, `image create photo`, and item animation.
- Adds `scrollbar`, the scroll protocol, and the mouse wheel.
- Moves keyframes, color animations, the parts of widgets, and drags to the render thread.
- Adds the examples `themes.tcl`, `themes-classic.tcl`, and `counter.tcl`.
- Adds the example apps `examples/spreadsheet.tcl` (10 000 rows on a canvas, with formulas) and `examples/vector.tcl` (a drawing tool with SVG export and a script console), their tests in `tests/apps.sh`, their bench cases, and their live cards on the site.
- Adds `ztk::limit`, the `interp` command, and `ztk::style scheme`.
- Adds the WebGPU renderer of the web build (`webgpu.js`). `"auto"` selects WebGPU, then WebGL 2, then the CPU renderer. The web canvas has the size of its window at each pixel ratio.

## v0.2.0-beta (2026-11-25)

- Adds `pack`, `place`, `checkbutton`, `radiobutton`, `toplevel`, `labelframe`, `message`, `grab`, `ztk::tooltip`, and `scale`.
- Adds CSS transitions, `@keyframes`, `ztk::animate`, and the frame clock.
- Adds the web backend with WebGL 2, and the live examples on the site.
- Adds the plan, the Stage 1 tasks, the review checklist, and the references.
- Adds the tools that measure the size of Tk.
- Adds the docs site, the CI and release workflows, and the Homebrew formula template.
- Licensed under BSD-2-Clause.
- Adds the npm package `@beetlebug/ztk`, with types, and a workflow that publishes it on a version tag. `ztk.js` has `mount`, a CPU renderer for a browser with no WebGL 2, and `destroy`. See `docs/web.md` and `docs/dev/npm.md`.

