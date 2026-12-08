# The pictures of the platform pages

The platform pages of the docs site show `examples/platform-gallery.tcl` on each platform. This file has the states of the script, the commands that open each state, and the file name of each picture. Put each file in `docs/site/shots/`. The names follow the pattern `OS-gallery-STATE-SCHEME.png`, where OS is `linux`, `macos`, `windows`, `ios`, or `android`, and SCHEME is `light` or `dark`.

## The states of examples/platform-gallery.tcl

Words of the form `KEY=VALUE` choose the state:

| Word | State |
|---|---|
| `tab=general` | The tab General of the notebook. This is the default. |
| `tab=tree` | The tab Tree: a treeview with a scrollbar. |
| `tab=canvas` | The tab Canvas: a bar chart on a canvas. |
| `menu=1` | The menu of the menubutton "Fruit" is open. |
| `focus=entry` | The keyboard focus is in the entry. On a phone the soft keyboard opens. |
| `size=WxH` | The size of the window on a desktop. The default is 760x460. A window under 600 wide and taller than wide has one column. |

The words come from the arguments of the script, from `ZTK_GALLERY` with `ztk --allow env`, and from the file `gallery.state` next to the script or in the folder of `tk appdata`. A phone app reads no argument, so bundle the file `gallery.state` with the script. `tests/gallery.sh` checks each state and each source of the words.

## Linux

The site build makes the Linux pictures (`tools/pictures.py`, [pictures.md](pictures.md)). They are renders of the headless backend with the CPU renderer. They have no window frame and no desktop, so they show the widgets as the Wayland and X11 windows draw them, with no title bar of the compositor. The scale is 2, except for `-1x`.

| File | Words |
|---|---|
| `linux-gallery-light.png` | none |
| `linux-gallery-1x-light.png` | none, at `--scale 1` |
| `linux-gallery-tree-light.png` | `tab=tree` |
| `linux-gallery-canvas-light.png` | `tab=canvas` |
| `linux-gallery-menu-light.png` | `menu=1` |
| `linux-gallery-focus-light.png` | `focus=entry` |
| `linux-gallery-narrow-light.png` | `size=390x844` |

The command is `ztk --headless --scale 2 --exit-after-frames 10 --screenshot FILE examples/platform-gallery.tcl WORDS`. Each file has a `-dark` twin from the same command with `--dark`.

`tests/wayland-csd.sh ZTK shots` writes `linux-csd-light.png` and `linux-csd-dark.png`: a real window of `examples/platform-gallery.tcl` on a private headless weston at scale 2, with the title bar that ztk draws, cropped to the window and a margin of the background. weston puts the window at a random place, so the script tries again when the window is partly off the output. `tests/shots.sh` does not compare these two files.

## macOS and Windows

Take each picture of a real window with its frame, at the scale of the display (2 on a Retina display). Crop the picture to the window and its shadow. Take each picture twice: with the light appearance of the system as `-light.png`, and with the dark appearance as `-dark.png`. Leave the accent color of the system at its default.

| File (OS is `macos` or `windows`) | Command | What to capture |
|---|---|---|
| `OS-gallery-light.png` | `ztk examples/platform-gallery.tcl` | The window. |
| `OS-gallery-tree-light.png` | `ztk examples/platform-gallery.tcl tab=tree` | The window. |
| `OS-gallery-canvas-light.png` | `ztk examples/platform-gallery.tcl tab=canvas` | The window. |
| `OS-gallery-menu-light.png` | `ztk examples/platform-gallery.tcl menu=1` | The window with the open menu. |
| `OS-gallery-focus-light.png` | `ztk examples/platform-gallery.tcl focus=entry` | The window with the focus ring of the entry. |
| `OS-gallery-narrow-light.png` | `ztk examples/platform-gallery.tcl size=390x844` | The window. |
| `OS-gallery-menubar-light.png` | `ztk examples/platform-gallery.tcl`, then click File | On macOS the menu bar at the top of the screen with the File menu open, and the top of the window. On Windows the window with its File menu open. |

## iOS and Android

Take each picture from the screen of a simulator, an emulator, or a device, with no frame of the device. Use the light and the dark mode of the system for `-light.png` and `-dark.png`. The phone is an iPhone of about 390 by 844 points, or an Android phone of about 412 by 915 dp.

`tools/gallery-shots.tcl ios` and `tools/gallery-shots.tcl android` take each picture of the table below, in both schemes: they make the app of each state, start it in the booted Simulator or on the device of adb, and scale the screen to the size of the other pictures. The top of the file has the options. By hand, make the app of a state with the file `gallery.state`:

```sh
printf 'tab=tree\n' > examples/gallery.state
ztk --ios examples/platform-gallery.tcl examples/gallery.state       # the Simulator
ztk --android examples/platform-gallery.tcl examples/gallery.state   # a phone or the emulator
rm examples/gallery.state                                            # the default state
```

| File (OS is `ios` or `android`) | `gallery.state` | Screen |
|---|---|---|
| `OS-gallery-light.png` | none | The phone in portrait. |
| `OS-gallery-tree-light.png` | `tab=tree` | The phone in portrait. |
| `OS-gallery-canvas-light.png` | `tab=canvas` | The phone in portrait. |
| `OS-gallery-menu.png` | `menu=1` | The phone in portrait, with the open menu, in light mode only. |
| `OS-gallery-combo-light.png` | `combo=1` | The phone in portrait, with the list of the combobox open as a sheet. |
| `OS-gallery-keyboard-text.png` | `focus=text` | The phone in portrait, with the soft keyboard open under the text at the bottom: the widgets move up to show it, in light mode only. |
| `OS-gallery-keyboard.png` | `focus=entry` | The phone in portrait, with the soft keyboard open, in light mode only. |
| `OS-gallery-landscape-light.png` | none, and `wm attributes . -orientation landscape` at the end of a copy of the script | The phone in landscape. |
| `ios-gallery-ipad-light.png` | none | An iPad in portrait. |
| `android-gallery-tablet-light.png` | none | An Android tablet in portrait. |

The games of the Toys page: make the app as `docs/mobile.md` shows, for example `ztk --ios docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl docs/toys/native/toyhost.tcl`, and take the title screen of the game.

| File (OS is `ios` or `android`) | Game |
|---|---|
| `OS-toy-lamplighter.png` | Lamplighter |
| `OS-toy-skatepond.png` | Skate Pond |
| `OS-toy-tinmoon.png` | Tin Moon |

The iOS pictures of `docs/ios.md` before the tabs Tree and Canvas were added show the tabs General and About only. Take them again with this script.

## The other pictures of macOS

The pages of `docs/platforms/macos/` name these pictures. Run the script of the section on a Mac, and take a picture of the part of the screen that the third column names, in the light and the dark appearance.

| File | Page and section | What to capture |
|---|---|---|
| `macos-bundle-light.png` | develop.md, Make an app | A Finder window with `Notes.app` of the section, with an icon. |
| `macos-fonts-light.png` | widgets.md, Text and fonts | The window of the three labels. |
| `macos-appmenu-light.png` | menus.md, The application menu | The open application menu of a script with the three procs. |
| `macos-viewmenu-light.png` | menus.md, Check and radio items | The open View menu of the section, with the submenu Sort By open. |
| `macos-context-light.png` | menus.md, Context menus | The context menu over the text widget. |
| `macos-drop-light.png` | features.md, Drags with Finder | The window after a drop of three files from Finder. |
| `macos-dock-badge-light.png` | features.md, The Dock icon | The Dock icon after `ztk::taskbar badge 3` and `ztk::taskbar progress 0.4`, with the icons next to it. |
| `macos-dock-menu-light.png` | features.md, The menu of the Dock icon | The open menu of the Dock icon, with New Window and Pause Sync. |
| `macos-tray-menu-light.png` | features.md, An icon in the menu bar | The right part of the menu bar with the icon and its open menu. |
| `macos-opendialog-light.png` | features.md, The dialogs of macOS | The window with the open panel as a sheet, after a click on "Open...". |
| `macos-alert-light.png` | features.md, The dialogs of macOS | The window with the alert as a sheet, after a click on "Delete...". |
| `macos-tabs-light.png` | features.md, Window tabs | The window with two tabs, from the script of the section with `-mode preferred`. |
| `macos-titlebar-light.png` | commands/titlebar.md | The window of `examples/titlebar.tcl` with the widgets in its title bar. |
| `macos-titlebar-toolbar-light.png`, `macos-titlebar-tall-light.png` | commands/titlebar.md, Samples | The windows of `examples/titlebar/toolbar.tcl` and `tall.tcl`. `tools/titlebar-shots.tcl` takes them, light and dark, and `macos-titlebar-light.png` with the name `mail`. |
| `windows-titlebar-toolbar-light.png`, `windows-titlebar-tall-light.png` | commands/titlebar.md, Samples | The windows of `examples/titlebar/toolbar.tcl` and `tall.tcl` on Windows 11 at a scale of 200%, with the frame. `tools/windows/titlebar-shots.ps1` captures them, light and dark. |
| `macos-titlebar-sidebar-light.png` | commands/mac/titlebar.md, Sample | The window of `examples/titlebar/sidebar.tcl`, from `tools/titlebar-shots.tcl`. |

## The other pictures of Windows

The pages of `docs/platforms/windows/` name these pictures. Take each one on Windows 11 at the scale 200 %, in light and dark mode, as `-light.png` and `-dark.png`.

| File | Page and section | What to capture |
|---|---|---|
| `windows-bundle-light.png` | develop.md, Make a program | The properties of `notes.exe` in Explorer, tab Details. |
| `windows-fonts-light.png` | widgets.md, Text and fonts | The window of the three labels. |
| `windows-viewmenu-light.png` | menus.md, Check and radio items | The open View menu of the section. |
| `windows-context-light.png` | menus.md, Context menus | The context menu over the text widget. |
| `windows-taskbar-light.png` | features.md, The taskbar button | The taskbar button after `ztk::taskbar progress 0.4` and `ztk::taskbar badge 3`. |
| `windows-jumplist-light.png` | features.md, The jump list | The jump list of the script of the section. Run it from a bundled program, so the tasks start that program. |
| `windows-thumbbar-light.png` | features.md, Buttons under the thumbnail | The thumbnail of the window with its button. |
| `windows-tray-light.png` | features.md, An icon in the notification area | The notification area with the icon and its open menu. |
| `windows-filedialog-light.png` | features.md, The dialogs of Windows | The open dialog over the window. |
| `windows-messagebox-light.png` | features.md, The dialogs of Windows | A message box of `tk_messageBox`. |
| `windows-backdrop-light.png` | features.md, The backdrop of a window | The window with Mica in its title bar. |

## The other pictures of Linux

| File | Page and section | What to capture |
|---|---|---|
| `linux-fonts-light.png` | widgets.md, Text and fonts | The window of the four labels, with the fonts Noto Sans and Liberation installed. Take it with `ztk` and `ztk --dark` in a Wayland session, and crop it to the labels. A headless run uses only the fonts of ztk. |
| `linux-tray-light.png` | features.md, An icon in the tray | The panel of KDE Plasma with the icon of the script of the section. This picture needs a real desktop. |

## The other pictures of Android

The pages of `docs/platforms/android/` name `android-gallery-tree`, `android-gallery-keyboard`, `android-gallery-landscape`, `android-gallery-tablet`, `android-gallery-menu`, and `android-toy-NAME`, as the table of iOS and Android above describes.

## The first picture of the README

`tools/hero.py` makes `hero-light.png` and `hero-dark.png`, the first picture of the README and of the home page. It shows the game Lamplighter on its title screen with "Endless street" selected: `ios-toy-lamplighter.png`, `android-toy-lamplighter.png`, and a desktop window. No picture of a real window of the game exists yet. So the script renders the game with `ztk --headless --scale 2` and draws a plain window frame around the render. When one of these files exists, the script uses it in place of the render:

| File (OS is `macos` or `windows`) | Command | What to capture |
|---|---|---|
| `OS-toy-lamplighter-light.png` | `ztk docs/toys/native/lamplighter.tcl`, then press Right two times | The window with its frame and its shadow, on the title screen with "Endless street", in the light appearance. Take `-dark.png` in the dark appearance. |

The hero of the home page also shows an iPad and an upright phone, from the Simulator:

| File | Simulator | What to capture |
|---|---|---|
| `ios-ipad-toy-lamplighter-light.png` | An iPad in landscape, 1200 by 900 | The title screen with "Endless street", in the light mode of the system. Take `-dark.png` in the dark mode. |
| `ios-toy-lamplighter-portrait-light.png` | An iPhone in portrait, 540 by 1174 | The same screen, upright. Take `-dark.png` in the dark mode. |

The game draws its own colors, so the light and the dark pictures differ only in the status bar. To get the same frame in each picture, make the app from a copy of `docs/toys/native/lamplighter.tcl` that ends with `wm attributes . -orientation landscape` (or `portrait`) and `after 300 {set ::g(pick) run; title; after 100 {foreach id [after info] {after cancel $id}; .nb.s0 itemconfigure blink -state normal}}`: it opens the title with "Endless street" and stops the game, so the hint text shows and the lamplighter stands at the start. Take the screen with `xcrun simctl io DEVICE screenshot FILE`, turn the iPad picture by 270 degrees (`sips -r 270`), and scale each to its size (`sips -z`).

Then run `python3 -I tools/hero.py`.

## Add a picture to a page

A page names a picture with one line:

```
<!-- figure: NAME | ALT TEXT | CAPTION -->
```

The build shows `docs/site/shots/NAME-light.png`, with `NAME-dark.png` in the dark scheme, or `NAME.png` in both schemes. It shows the picture at half its size in pixels, so take each picture at the scale 2. With no file, the line shows nothing. So add the files, and the pages show them at the next build with no edit. Each file name of this page already has its line on its page.
