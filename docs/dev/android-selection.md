# Native selection widgets on Android

ztk#720: `menubutton`, `ttk::menubutton`, `tk_optionMenu`, `ttk::combobox`, and `ttk::spinbox` with the look and the behavior of Android, where the result is natural for a Tk script and for a person. The rules of ztk#719 (the same work on iOS) apply. This page records how each widget draws on Android today and the design. One PR for each widget follows it.

## Today

On Android ztk draws each of these widgets in its own window, with the look of the theme `modern` of the desktop, and draws each menu and list inside that window. No view of the Android framework shows. The picture `android-gallery-menu` of [menus.md](../platforms/android/menus.md) shows it.

| Widget | Today on Android |
|---|---|
| `menubutton`, `ttk::menubutton` | A button of 36 dp with an arrow. A tap posts the menu of `-menu`, drawn by the core under the button (`src/widgets/menupop.zig`, inside the window, since the Android backend has no `popups`). Rows of about 32 dp. A cascade opens at the side, as on a desktop. A tap out of the menu closes it. |
| `tk_optionMenu` | A `menubutton` with the drawn menu. The menu opens over the button with the current value under the finger (`post x y index`). |
| `ttk::combobox`, read-only | An entry with an arrow. A tap opens the drawn list (`::popdown` of `src/ttk/combobox.zig`) under the field, with a fade and a slide. Rows of about 32 dp; the list scrolls with a finger. |
| `ttk::combobox`, editable | The same field and list. A tap in the text gives the focus and the soft keyboard; the arrow opens the list. |
| `ttk::spinbox` | An entry with two arrows of about 12 by 16 dp at the right. The keyboard is the text keyboard. |

The problems that a person sees: rows and arrows smaller than the touch target of 48 dp of Material, a menu that looks like a desktop menu, cascades that open at the side on a narrow screen, no number keyboard for a number, and no TalkBack for any of them (Tk widgets have no accessibility on Android yet, plan item 13 of [android-first-class.md](android-first-class.md)).

## The design

### The parts that become native

The popup part of each widget becomes a native view of the framework. The closed widget stays drawn by ztk in the window, in a Material shape, since it is part of the layout of the script (pack, grid, place, styles), and a native view in the window costs a view of its own per widget. This is also the split of the native menus of Windows and macOS ([menus.md](menus.md)): the button is drawn, the menu is native.

| Widget | Native part | Framework class |
|---|---|---|
| `menubutton`, `ttk::menubutton` | The menu | `android.widget.PopupMenu` at the button |
| `tk_popup` and a context menu | The menu | `PopupMenu` at the point of the press |
| `tk_optionMenu`, read-only `ttk::combobox` | The list of values | `android.widget.ListPopupWindow` under the field (the exposed dropdown of Material), or a dialog with a list of single choice when the list is longer than the room under the field |
| Editable `ttk::combobox` | The list of values | `ListPopupWindow` under the field; the field stays the entry of ztk |
| `ttk::spinbox` | For a number range, no native part: the step buttons grow to 48 dp. With the style `Wheel.TSpinbox`, the values | `android.widget.NumberPicker` in an `AlertDialog` |

The framework has each of these classes since API 11 or before, so the design needs no library (rule 7) and no class of `classes.dex`.

### Menus: the native menus of the core

The core already sends menus to a backend with `native_menus` (`menuSet`, `menuEntrySet`, `menuDrop`, `postMenu`, `unpostMenu`, and `setMenuHandler` of `src/platform/platform.zig`). Windows and macOS have them. The Android backend gets them with `PopupMenu`:

- `menuSet` keeps the entries of each menu in the backend.
- `postMenu` puts an anchor view of 1 by 1 dp at the point of the window, builds a `PopupMenu` on it, and shows it. A cascade is a submenu (`Menu.addSubMenu`), which Android shows in place of its parent: on a narrow screen that is better than a side menu.
- A command is an item. A check entry is a checkable item. The radio entries of one `-variable` are a group with `setGroupCheckable(group, true, true)`. A separator starts a new group, and `setGroupDividerEnabled` (API 28) draws the line. `-state disabled` is `setEnabled(false)`.
- `opening` goes to the handler of the core before the menu shows, so `-postcommand` runs first. A tap on an item queues `invoke`, and the dismiss listener queues `closed`.
- The entry hint of `postMenu` (the current value under the finger) is ignored, as on Windows: `PopupMenu` puts its first item at the anchor.

So each `menubutton`, `ttk::menubutton`, `tk_popup`, and context menu becomes native with no change in the core and none in a script. `<<MenuSelect>>` comes only for the item of a tap, since a touch menu has no highlight before the tap.

### The list of a value: a new call of the platform

The list of a combobox is no menu in the core. A new call of the platform gives it to a backend with `native_lists`:

```zig
/// Shows a list of values next to `anchor`, a rectangle of `w` in logical
/// pixels, with `current` marked (-1: none). The backend queues a `choose`
/// event with the index of the tap, or -1 when the list closed with no tap.
postList: ?*const fn (ptr: *anyopaque, w: *Window, anchor: geom.Rect, values: []const []const u8, current: i32, look: ListLook) void = null,
unpostList: ?*const fn (ptr: *anyopaque, w: *Window) void = null,
pub const ListLook = enum { dropdown, wheel };
```

The combobox code (`src/ttk/combobox.zig`) calls `postList` in place of its `::popdown` when the backend has it, and on `choose` does what a click on a row does today: it sets the value, runs `<<ComboboxSelected>>`, and gives back the focus. `-postcommand` runs before the call, as today. `tk_optionMenu` marks its menu as a list of values (a private command of the core, `::ztk::priv::valuemenu`, called from `tk_optionMenu` in `src/library`), and the core shows a marked menu with `postList`: the labels of its radio entries are the values, and a tap invokes the entry. iOS uses the same call for its pop-up button and its wheel.

### The spinbox

- A number range (`-from`, `-to`, `-increment`): the entry of ztk, with a minus button at the left and a plus button at the right, each 48 dp, in the style `TSpinbox` of the mobile sheet. The soft keyboard is the number keyboard when the text input of plan item 14 lands (an `InputConnection` with `TYPE_CLASS_NUMBER`). Until then it is the text keyboard.
- `-values`: the same buttons step through the values. With the style `Wheel.TSpinbox`, a tap on the field opens a `NumberPicker` with `setDisplayedValues` in an `AlertDialog`, with OK and Cancel.
- `<<Increment>>`, `<<Decrement>>`, `-command`, `-wrap`, and `-format` stay as they are, since the buttons call the same code as the arrows.

### Names shared with iOS

A script selects the look with a ttk style. The same names on iOS and Android, so one script runs on both:

| Style | Widgets | Android | iOS (ztk#719) |
|---|---|---|---|
| none (the default) | combobox, option menu, menubutton, spinbox | dropdown list, popup menu, buttons of 48 dp | pop-up button, `UIMenu`, stepper |
| `Wheel.TCombobox`, `Wheel.TSpinbox`, `Wheel.TMenubutton` | read-only combobox, spinbox with `-values`, option menu | `NumberPicker` in a dialog | `UIPickerView` |

`tk_optionMenu` makes a classic `menubutton`, which has no style, so it always gets the dropdown. For the wheel, a script makes its option menu with `ttk::menubutton`, the style `Wheel.TMenubutton`, and a menu of radio entries. On a desktop the three styles exist and draw as their base styles.

### What the native parts cannot do, and the fallback

No case loses data in silence. Each case below is in the docs of the widget on Android.

| Case | Fallback |
|---|---|
| An entry with `-image` or `-bitmap` and no label | The whole menu is drawn by the core, as today. An image with a label shows as the icon of the item (`setIcon`, `setForceShowIcon` of API 29). |
| `-columnbreak` | One column. |
| `-accelerator` | Not shown: a touch menu has no room for it, and a hardware keyboard still sends the key to the bindings of the script. |
| `-foreground`, `-background`, `-font` of an entry | The colors and the font of the theme of the device. |
| A menu that the script changes while it is open | `menuSet` changes the `Menu` of the open `PopupMenu`; if a test shows that the framework does not redraw it, the menu closes and opens again. |
| `tk_popup` with an entry index | The menu opens at the point, with its first item there. |
| `-tearoff 1` | No tearoff entry, as on Windows and macOS. |
| A list of more than 6 values that does not fit under the field | A dialog with the list of single choice, which scrolls. |

### Accessibility, theme, text size, and keyboard

- TalkBack: each native part is a view of the framework, so TalkBack reads its items and their states. The closed widget needs plan item 13 (the `AccessNodeProvider` of Tk widgets); until then TalkBack reads the open menu or list and not the button.
- The dark theme: the native parts use the theme of the activity (`Theme.DeviceDefault.DayNight`) and follow a change of the mode while open. The drawn parts follow the theme as they do today.
- The font scale: the native parts scale with the system. The drawn parts scale with the named fonts.
- A hardware keyboard: Space, Return, or Down on a focused widget opens its menu or list. The arrows, Return, and Escape work in `PopupMenu`, `ListPopupWindow`, and the dialog.

## The PRs

1. The native menus of the Android backend (`menuSet` and the rest, with `PopupMenu`). This makes `menubutton`, `ttk::menubutton`, `tk_popup`, and the context menus native. Test: `tests/android-menus.sh` opens the menu of the gallery, checks the `PopupMenu` with `uiautomator dump`, taps an item, and checks the variable.
2. The list of a `ttk::combobox` as a native menu (`Platform.native_lists`): a `PopupMenu` with a radio item for each value, through the native menus of PR 1, in place of `postList` with `ListPopupWindow`. The `PopupMenu` scrolls a long list, so the dialog of a long list waits for a list that the menu does not fit. `tk_optionMenu` is a menu button, so PR 1 already made it native. Test: `tests/android-lists.sh`.
3. The spinbox: the buttons of 48 dp, then the number keyboard after plan item 14.
4. The wheel styles with `NumberPicker`.
5. The pictures of each widget in light and dark for the docs, and the rows of the feature table of Android.

The headless backend records the native menus, so the core tests of each PR run on each desktop.

## Questions

- The names of the styles are shared with iOS, and the iOS design of ztk#719 can still change them. The default chosen here: `Wheel.TCombobox`, `Wheel.TSpinbox`, and `Wheel.TMenubutton`.
- PR 1 and the screenshots need the emulator. This Windows computer has no Android SDK; the tests run on the Linux computer, or the SDK comes to this one.
