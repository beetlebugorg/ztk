# Linux features

This page shows the parts of a Linux desktop that a ztk script reaches: the two display protocols, the button in the dock, the tray, the file dialogs of the desktop, drags with other apps, the icon of a window, and the display of a device with no desktop. Each part has a script that you can run with `ztk`.

Some commands exist on each platform but work only on some. Test the platform first with `ztk::has`:

| Test | 1 on Linux when |
|---|---|
| `ztk::has tray` | `ztk::tray` can show an icon: a Wayland session with a session bus. |
| `ztk::has taskbar` | `ztk::taskbar` sends its state to the dock: a Wayland session. |
| `ztk::has native-menus` | Never: ztk draws the menus. |

## Wayland and X11

ztk has its own client of each protocol, with no C library. Wayland is the full backend. The X11 client is for a desktop with no Wayland compositor.

| | Wayland | X11 |
|---|---|---|
| Windows | One window for each toplevel | One window for each toplevel |
| Renderer | Vulkan, or the CPU renderer | The CPU renderer |
| Scale | The scale of the output, also fractional | `Xft.dpi` of the X resources divided by 96, also fractional |
| Font anti-aliasing and hinting | The font keys of GNOME in the Settings portal | `Xft/` of XSETTINGS, then `Xft.` of the X resources |
| Menus | Popup surfaces that can go past the window | Inside the window |
| Clipboard | Yes | Text (`CLIPBOARD`) |
| Input methods | Yes (`text-input-v3`) | No |
| Drags with other apps | Yes | No |
| Tray, portal dialogs | Yes, with a session bus | No |
| Dark mode and accent color of the desktop | Yes, with the Settings portal | No |
| `wm iconphoto` | Yes (`xdg-toplevel-icon-v1`) | Yes (`_NET_WM_ICON`) |

On X11, set the scale with `Xft.dpi` in the X resources. For example, put `Xft.dpi: 144` in `~/.Xresources` for the scale 1.5, and load the file with `xrdb -merge ~/.Xresources`.

On X11, ztk follows the font settings of the desktop, also while the app runs. The settings come from XSETTINGS (the settings daemon of GNOME, Xfce, or `xsettingsd`) and then from the X resources:

| XSETTINGS | X resource | Effect |
|---|---|---|
| `Xft/DPI` | `Xft.dpi` | The scale: the dpi divided by 96. A change keeps the logical size of each window. |
| `Xft/Antialias` | `Xft.antialias` | 0: each pixel of a glyph is full or empty. |
| `Xft/Hinting` | `Xft.hinting` | 0: no hinting. 1 with no hint style: `hintslight`. |
| `Xft/HintStyle` | `Xft.hintstyle` | `hintslight` puts the horizontal edges of the glyphs on whole pixels. `hintmedium` and `hintfull` also put the vertical edges and the start of each glyph on whole pixels. |
| `Xft/RGBA` | `Xft.rgba` | `rgb`, `bgr`, `vrgb`, or `vbgr`: subpixel glyphs for the order of the stripes of the screen. `none`: gray glyphs. |
| `Xft/Lcdfilter` | `Xft.lcdfilter` | The filter of the subpixel glyphs: `lcddefault` (when not set), `lcdlight`, `lcdlegacy`, or `lcdnone`. |
| | `Xft.autohint` | Read, with no effect: each hint of ztk is an autohint. |

In a Wayland session, the same settings come from the Settings portal, with the keys of `org.gnome.desktop.interface`. A change applies at once:

| Key | Effect |
|---|---|
| `font-antialiasing` | `none`: no anti-aliasing. `grayscale`: gray glyphs. `rgba`: subpixel glyphs where the window can show them, else gray glyphs. |
| `font-hinting` | `none`, `slight`, `medium`, or `full`: the hint styles above. |
| `font-rgba-order` | The order of the subpixels for `rgba`: `rgb` (when not set), `bgr`, `vrgb`, or `vbgr`. |

With no setting, ztk draws the glyphs with anti-aliasing and with no hinting. For example, run `xrdb -merge` with the line `Xft.hintstyle: hintslight` and the text of each window changes at once.

ztk uses Wayland when `WAYLAND_DISPLAY` is set, and X11 when only `DISPLAY` is set. To use X11 in a Wayland session, for example through XWayland, unset the variable:

```sh
env -u WAYLAND_DISPLAY ztk app.tcl
```

## The button of the app in the dock

`ztk::taskbar` shows a progress bar, a badge, and a request for attention on the button of the app in the dock or the task manager of the desktop. The task manager of KDE Plasma, Dash to Dock of GNOME, and Plank show them.

```tcl
ztk::taskbar badge 3
ztk::taskbar progress 0.4
after 3000 {ztk::taskbar progress none; ztk::taskbar attention}
```

The dock finds the button from the desktop entry of the app, `APP_ID.desktop`, where `APP_ID` is the app id of the window: `ztk`, or the name of a bundled app ([Make an app](develop.md#make-an-app)). The bar has no colors for `-state paused` and `-state error`. A request for attention marks the button until the window gets the keyboard.

[`ztk::taskbar`](../../commands/taskbar.md) has each subcommand.

## The title bar on GNOME and weston

KDE Plasma, sway, Hyprland, and most other Wayland compositors draw the frame of each window. GNOME and weston draw no frame for an app. On those desktops ztk draws a title bar at the top of each toplevel, in the look of the theme:

<!-- figure: linux-csd | The widget gallery on weston with the title bar of ztk: the title in the middle, and the buttons minimize, maximize, and close on the right | The widget gallery on weston, with the title bar that ztk draws. -->

- The bar shows the text of `wm title` in the middle. A title that is too long ends with an ellipsis.
- Drag the bar to move the window. The move starts when the pointer has moved more than 8 pixels. Double-click the bar to maximize the window, and again to give it its size back.
- The buttons on the right minimize, maximize, and close the window. When the window is maximized, the middle button gives the window its size back.
- The close button runs the script of `wm protocol . WM_DELETE_WINDOW`, as the close of the desktop does. With no script, it closes the app.
- Click the bar with mouse button 3 to open the window menu of the compositor.
- Drag an edge or a corner of the window to change its size. Over an edge, the pointer shows the arrows of a resize.

The bar follows the settings of the desktop that the portal `org.freedesktop.portal.Settings` gives, also when they change:

| Setting | What it does |
|---|---|
| `button-layout` of `org.gnome.desktop.wm.preferences` | The buttons at the left and at the right of the bar, such as `close:minimize`. The bar ignores the names `appmenu`, `icon`, and `spacer`. |
| `action-double-click-titlebar`, `action-middle-click-titlebar`, and `action-right-click-titlebar` of `org.gnome.desktop.wm.preferences` | The action of the click: `toggle-maximize`, `minimize`, `menu`, or `none`. Wayland has no request for the other actions, so they do nothing. |
| `double-click` of `org.gnome.desktop.peripherals.mouse` | The longest time between the presses of a double click, in milliseconds. |

With no such setting, the bar has the buttons and the actions of the list above.

The compositor tells ztk what it can do with a window (`xdg_wm_base` version 5 or later). The bar has no minimize or maximize button when the compositor cannot do it, and mouse button 3 does nothing when the compositor has no window menu.

The bar follows the scheme of the app, which `ztk::style scheme` gives, so `ztk --dark` gives a dark bar. The size of `wm geometry` does not include the bar, as it does not include the frame of a compositor. `wm resizable . 0 0` removes the maximize button and the resize edges. The compositor gets the sizes of `wm minsize` and `wm maxsize` with the height of the bar, and with `wm resizable . 0 0` the compositor does not change the size of the window. A full screen window and a window with `wm overrideredirect . 1` have no bar.

Set `ZTK_WAYLAND_CSD=1` to get the title bar of ztk on a compositor that draws frames.

## A window that does not show

A compositor with `xdg_wm_base` version 6 tells ztk when a window does not show, such as a minimized window. ztk then paints no frame of that window. The script, its timers, and `update` go on as before, and the window paints its current state when it shows again. `ztk::snapshot` gives the current state at any time.

A window that takes its size from its content does not open larger than the size that the compositor recommends (version 4 or later), which is most often the screen without its panels. A size of `wm geometry` has no such limit.

## An icon in the tray

`ztk::tray` puts an icon in the tray of the panel, as a StatusNotifierItem on the session bus. A panel that hosts these items, such as the panel of KDE Plasma, shows it.

```tcl
image create photo dot -width 16 -height 16
dot put #2c7be5 -to 2 2 14 14
menu .traymenu -tearoff 0
.traymenu add command -label "Show" -command {wm deiconify .; raise .}
.traymenu add checkbutton -label "Pause" -variable paused
.traymenu add separator
.traymenu add command -label "Quit" -command exit
if {[ztk::has tray]} {
    ztk::tray create -image dot -tooltip "Backup" -menu .traymenu -command {
        if {"%a" eq "click"} {wm deiconify .; raise .}
    }
}
```

The panel shows `-menu` as its own menu, at the right button. The menu goes to the panel as a `com.canonical.dbusmenu` menu on the session bus, with the labels, the underlined letters, the accelerators, the state of each entry, the indicators of the check and radio entries, the separators, and the cascades. A choice of an entry runs it in the script, as `invoke` does. The `-postcommand` of a menu runs each time the panel opens it. A change of the menu shows the next time the panel opens it.

`%a` is the action: `click` for the first button and `double` for the action of the second button of most panels (the middle button). A tray with no `-menu` gets `menu` for the right button, and the script can post its own menu then.

<!-- figure: linux-tray | The panel of a Linux desktop with the blue icon of a ztk app | A tray icon of ztk in the panel of KDE Plasma. -->

## The file dialogs of the desktop

`tk_getOpenFile`, `tk_getSaveFile`, and `tk_chooseDirectory` show the file dialog of the desktop through the portal `org.freedesktop.portal.FileChooser`, when the session bus has the portal `org.freedesktop.portal.Desktop`. On a desktop with no portal, ztk draws its own file dialog.

```tcl
ttk::button .open -text "Open..." -command {
    set file [tk_getOpenFile -title "Open a note" \
        -filetypes {{"Text files" {.txt .md}} {"All files" *}}]
    if {$file ne ""} {puts "open $file"}
}
pack .open -padx 20 -pady 20
```

The filters of `-filetypes` become the filters of the dialog. `tk_messageBox`, `tk_chooseColor`, and `tk fontchooser` show the dialogs that ztk draws, on each desktop.

## Drags with other apps

On Wayland a widget gets files and text from the file manager and other apps with `tkdnd::drop_target`, and `<<Drop>>` gets the list of the paths in `%D`:

```tcl
ttk::label .drop -text "Drop files here" -padding 40 -relief groove
pack .drop -padx 20 -pady 20 -fill both -expand 1
tkdnd::drop_target register .drop {DND_Files DND_Text}
bind .drop <<Drop>> {.drop configure -text "[llength %D] items"}
```

`ztk::dnd drag` drags files or text out of a window. Call it from a binding of `<B1-Motion>`. It gives `copy`, `move`, or `none`:

```tcl
set path [file normalize notes.txt]
ttk::label .file -text "notes.txt" -padding 20
pack .file -padx 20 -pady 20
bind .file <B1-Motion> {
    puts [ztk::dnd drag .file -files [list $path]]
}
```

[`ztk::dnd`](../../commands/dnd.md) has each option and event.

## The icon of a window

`wm iconphoto` sets the icon of the window. Give photos of several sizes, and the desktop picks the best one:

```tcl
image create photo icon16 -width 16 -height 16
image create photo icon64 -width 64 -height 64
icon16 put #e0803a -to 0 0 16 16
icon64 put #e0803a -to 0 0 64 64
wm iconphoto . -default icon16 icon64
```

On Wayland the photos go to the compositor with `xdg-toplevel-icon-v1`. A compositor without that protocol shows the icon of the desktop entry of the app ([Make an app](develop.md#make-an-app)). On X11 the photos go in the property `_NET_WM_ICON`.

## Window states

| Command | The window |
|---|---|
| `wm attributes . -fullscreen 1` | Goes to the full screen of the compositor. |
| `wm attributes . -fullscreen 0` | Comes back from the full screen. |
| `wm state . zoomed` | Is maximized. `wm state .` gives `zoomed` also after the user maximizes the window in the compositor. |
| `wm state . normal` | Comes back from the maximized state. |

```tcl
ttk::button .max -text "Maximize" -command {
    if {[wm state .] eq "zoomed"} {wm state . normal} else {wm state . zoomed}
}
pack .max -padx 20 -pady 20
```

These states are for Wayland. On X11 the window keeps its size.

Wayland has no request to keep a window above the others, so `wm attributes . -topmost 1` keeps the value and does not change the window.

## Screen readers

Orca and the other assistive tools of Linux read the Tk widgets of a window through AT-SPI, the accessibility interface of the desktop on the session bus:

| Widget | Orca reads | The action of AT-SPI |
|---|---|---|
| A label | Its text | No action |
| A button | Its text, and "push button" | Presses the button |
| A check button, a radio button | Its text, and its state | Changes the state |
| An entry, a spinbox, a combobox | Its text; the text of an entry with `-show` stays silent | No action |
| A widget with `-state disabled` | It, and "grayed" | No action |

The window connects to the accessibility bus when a screen reader runs, or when it starts. Orca follows the keyboard focus of Tk, and reads the widgets in the order of the widget tree. A button with an image and no text has no name, so give it a `-text`. To show the widgets to a tool that does not ask for accessibility, such as Accerciser, start the program with `ZTK_ACCESSIBILITY=1`:

```sh
ZTK_ACCESSIBILITY=1 ztk app.tcl
```

## Global shortcuts

`ztk::hotkey` runs a script when a key goes down in any app. On Wayland, ztk asks the desktop for the shortcut through the portal `org.freedesktop.portal.GlobalShortcuts`. It needs the grant `--allow hotkey`:

```tcl
ztk::hotkey add <Control-Alt-k> {wm deiconify .; raise .}
```

```sh
ztk --allow hotkey app.tcl
```

The portal gives shortcuts only to an app with a desktop file. The name of the file is the app id with `.desktop`: `ztk.desktop` for the `ztk` program, or the name of the program of a bundled app. Put the file in an applications folder, such as `~/.local/share/applications`:

```ini
[Desktop Entry]
Type=Application
Name=Notes
Exec=/usr/local/bin/notes
```

The desktop gets each shortcut with the name of `add` (`hotkey1`, `hotkey2`, and so on) as its id, the keys as the proposed trigger, and the app id with the keys as its description. The desktop decides the keys:

- On a desktop such as KDE Plasma, the portal can show a dialog for the new shortcuts, where the user sets the keys. The portal documentation gives this behavior. It was not checked on KDE Plasma.
- Hyprland ignores the proposed keys. The user binds the keys to the dispatcher `global` with the app id and the id, such as `ztk:hotkey1`, in the config of Hyprland. `hyprctl globalshortcuts` lists the ids. Hyprland keeps the ids in that list after the app ends.
- With no portal of global shortcuts, no session bus, or no desktop file, `add` gives an error, and ztk prints the cause to stderr.

`ztk::hotkey` gives an error on X11.

## A device with no desktop

The direct backend draws on the display of the kernel, with no Wayland or X server, for a device such as a panel with a touch screen. It uses KMS on any connector, such as `HDMI-A-1` or `DSI-2`, and takes the first connected connector by default. With KMS, Vulkan draws into the images that the screen shows, with no copy, and the CPU renderer draws when Vulkan cannot start. It uses the framebuffer when KMS is not available. It reads the keyboard, the mouse, and the touch panel from `/dev/input`. A touch is button 1.

```sh
ztk --direct --direct-unsafe-test-device --connector HDMI-A-1 app.tcl
```

`ztk direct list` prints the screens, the input devices with the ranges of each touch panel, and a command for each connected screen. With no `--input`, the backend opens one touch panel: the one on the bus of the connector, whose ranges fit the size of the screen, and a full panel over its companion absolute pointer. Give `--input DEVICE` to choose a panel.

| Option | Description |
|---|---|
| `--connector NAME` | The connector for KMS, as `HDMI-A-1` or `DSI-2` (default: the first connected). |
| `--output NAME` | `auto` (KMS, else framebuffer), `kms`, `framebuffer`, or `vulkan`. |
| `--renderer NAME` | `auto`, `cpu`, or `vulkan`. |
| `--fb DEVICE` | The framebuffer. The default is `/dev/fb0`. |
| `--rotate 0\|90\|180\|270` | The rotation of the panel. |
| `--touch-rotate 0\|90\|180\|270` | The turn of the touch panel against the display. |
| `--touch-debounce MS` | Joins two touches that come within MS milliseconds. |
| `--input DEVICE` | An input device, as `/dev/input/event1` or a link in `/dev/input/by-id`; give it again for more. |
| `--tty DEVICE` | The virtual terminal, such as `/dev/tty1`. |
| `--splash ART` | The splash at the start: `lamplighter` (the default), `none`, or a PNG or SVG file. |

`ztk direct perf` runs the scroll and drag scenes for a set time with `ZTK_FRAME_STATS=1`, and prints a report with the board, the kernel, the mode, the touch panel and its ranges, and the frame and input times. Run it as root on the active VT, in the repository:

```sh
sudo zig-out/bin/ztk direct perf --time 10
```

Give `--connector NAME` for a specific screen, `--input DEVICE` for a specific touch panel, or `--renderer cpu` to compare the GPU and CPU renderers.

### The splash

At the start, the direct backend shows a splash over the first frames of the app: the lamplighter walks in, lights a street lamp, and its light runs over the words "powered by ztk". After 2 seconds the splash fades into the app in 0.3 seconds. The app starts at once under the splash, so the splash makes the app no later. A key, a click, or a touch starts the fade, and the app does not get that input.

`--splash FILE` shows the art of your app in its place, a PNG or an SVG file, centered on the color of its top-left pixel. A file larger than the screen, or wider than 1000 pixels, is made smaller. `--splash none` turns the splash off.

With `--allow audio` and a sound device, a short jingle plays with the splash. With no audio capability or no device, the splash is silent.

The lamplighter is the mascot of ztk. The BSD-2-Clause license of the code gives no right to the character: see [The mascot](../../mascot.md#the-rights).

The direct backend does not take full control of the virtual terminal yet, so it needs the flag `--direct-unsafe-test-device`. Use it only on a device that can lose its text console.

The next page, [Limits](limits.md), lists what does not work on Linux.
