# The ztk:: commands

ztk has the commands of Tk, and the commands below. Each one has a page of reference: the synopsis, the arguments, the result, the errors, and the platforms where it works.

## Geometry managers

This command places widgets in a container, beside the geometry managers `pack`, `grid`, and `place` of Tk.

- [`flex`](flex.md) (also `ztk::flex`): lays out the children of a container in a row or a column with the flexible box layout of CSS.

## The ztk module

These commands exist on each backend. The table Platforms of each page gives the parts that work.

- [`ztk::has`](has.md): gives 1 when the program has a platform feature on this backend, and 0 when it does not.
- [`ztk::platform`](platform.md): gives the name of the backend, such as `wayland`, `windows`, `macos`, or `web`.
- [`ztk::limit`](limit.md): runs one script with a lower compute limit, a lower memory limit, or both.
- [`ztk::get`](get.md): downloads a package of `ztk get` from a script.
- [`ztk::webview::offerCodecs`](offercodecs.md): offers the download of the codecs of the Chromium engine.
- [`ztk::webview::offerEngine`](offerengine.md): offers the download of the Chromium engine on its first use.
- [`ztk::webview::engineUpdates`](engineupdates.md): turns the daily update of the Chromium engine on or off.
- [`ztk::clock`](clock.md): reads the clock of the animations, and sets it in the headless backend.
- [`ztk::keyboard`](keyboard.md): draws a keyboard on the screen, at the bottom of the window of the app, for a touch panel.
- [`ztk::game`](game.md): runs the loop of a 2D game at a fixed step, reads its input as actions, and keeps its random numbers, its fit, and its saves.
- [`ztk::accessible`](accessible.md): sets what a screen reader says about a widget: its name, its description, and its role, and makes it a live region.
- [`ztk::announce`](announce.md): gives a text to the screen reader, with no widget and with the focus where it is.
- [`ztk::animate`](animate.md): moves options of a widget or of canvas items from their current values to new values, with easing.
- [`ztk::style`](style.md): adds and removes the stylesheets of the app, and reads or sets the theme and the color scheme.
- [`ztk::class`](class.md): reads and changes the style classes of a widget, for the selectors of a stylesheet.
- [`ztk::shortcut`](shortcut.md): keeps one table of the keyboard shortcuts of an app, and gives their bindings and the text of a menu accelerator and a tooltip.
- [`ztk::tooltip`](tooltip.md): sets, reads, or removes the text that shows below a widget when the pointer rests on it.
- [`ztk::titlebar`](titlebar.md): puts widgets in the title bar of a toplevel, as the unified toolbar of macOS.
- [`ztk::terminal`](terminal.md): makes a terminal widget: a screen of cells on libghostty-vt that shows text from a script, the shell of ztcl, or a program on a pseudo terminal.
- [`ztk::dnd`](dnd.md): drags files or text from a widget to a drop target, and reads the bytes of a dropped file.
- [`tkdnd::drop_target`](tkdnd/drop_target.md): makes a widget a target for drops of files and text, with the names of the `tkdnd` package of Tk.
- [`ztk::debug`](debug.md): gives the source of an option, the geometry chain of a widget, a trace of events and changes, and visual diffs of a window.
- [`ztk::tree`](tree.md): gives the widgets under a widget, with the class, the place, the size, and the map state of each.
- [`ztk::photo`](photo.md): resizes, crops, turns, and mirrors a photo, and reads the EXIF orientation of an image file.
- [`ztk::draw`](draw.md): named pictures of fills and strokes of SVG path data, which a canvas item of the type `picture` shows; the GPU draws their triangles.
- [`ztk::pdfview`](pdfview.md): makes a viewer of the pages of a PDF document, with its scrollbars, its zoom, and its keys.
- [`ztk::scene`](scene.md): a canvas for a scene that stays cheap: a backdrop drawn once into one image, and animations with a frame rate, an end, and a budget.
- [`ztk::snapshot`](snapshot.md): renders a widget to a PNG or WebP image or a PDF page with the CPU renderer and gives the file as base64 text.
- [`ztk::inject`](inject.md): sends one input event to the window of a toplevel, through the same path as an event of the backend.
- [`ztk::wasm::run`](wasm/run.md): runs a WebAssembly module that uses the interface `tk` as a ztk app.
- [`ztk::wasm::widget`](wasm/widget.md): gives the path of the widget that a WebAssembly app named with its `id` option.
- [`ztk::wasm::item`](wasm/item.md): gives the id of the canvas item that a WebAssembly app named with `item-set-id`.
- [`ztk::wasm::worker`](wasm/worker.md): gives the script that makes a thread a host of WebAssembly modules with no window.
- [`ztk::wasm::view`](wasm/view.md): gives the object of the native view that a WebAssembly app named with `set-id` of the interface `native`.

## Share

These commands give data of the app to other apps, by a choice of the user. `ztk::has` tells where each one works.

- [`ztk::share::sheet`](share/sheet.md): shows the share sheet of the system with a text, a link, or a file.

## Desktop

These commands reach the shell of a desktop. `ztk::has` tells where each one works.

- [`ztk::tray`](tray.md): shows an icon in the tray of the system, with a tooltip, a menu, and a command.
- [`ztk::taskbar`](taskbar.md): shows a progress bar, a badge, or a request for attention on the taskbar button or the Dock icon of the app.
- [`ztk::recent`](recent.md): adds a file to the recent documents of the system, or empties the list of the app.
- [`ztk::hotkey`](hotkey.md): registers a global shortcut: a key sequence that runs a script also when another app has the focus.
- [`ztk::lamplight`](lamplight.md): turns on a light that follows the keyboard focus: a ring around the widget with the focus, which glides to the next widget.
- [`ztk::document`](document.md): keeps the path and the modified flag of a document, sets the title of its window, and asks to save before a change is lost.
- [`ztk::documents`](documents.md): opens each file in a document with a window of its own, and takes the open requests of the system.

## Windows

These commands work on Windows. On another backend they give the error code `ZTK WIN UNAVAILABLE`, and `ztk::has win` gives 0.

- [`ztk::win::backdrop`](win/backdrop.md): sets the system backdrop of a toplevel on Windows 11: the material that the system renders behind the window.
- [`ztk::win::fileassoc`](win/fileassoc.md): makes this program a handler of a file extension for the user, or takes the handler back.
- [`ztk::win::jumplist`](win/jumplist.md): sets the tasks of the jump list of the app: the items under "Tasks" in the menu of its taskbar button.
- [`ztk::win::thumbbar`](win/thumbbar.md): sets the buttons under the thumbnail of the taskbar button of a toplevel.

## macOS

These commands work on macOS. On another backend they give the error code `ZTK MAC UNAVAILABLE`, and `ztk::has mac` gives 0.

- [`ztk::mac::dockmenu`](mac/dockmenu.md): adds the entries of a menu to the menu of the Dock icon of the app.
- [`ztk::mac::tabbing`](mac/tabbing.md): sets how macOS joins a toplevel with other windows as tabs of one window.
- [`ztk::mac::titlebar`](mac/titlebar.md): sets the title bar of a toplevel: the toolbar style, a transparent title bar, content under it, and the title.
- [`ztk::mac::lookup`](mac/lookup.md): shows the popover of Look Up for a word, at its place in the window.

## iOS

These classes make the native views of UIKit. The namespace exists only in an app on iOS.

- [`ztk::ios`](ios/README.md): makes the views of UIKit from a script: screens, lists, a navigation stack, tabs, alerts, and controls.
- [`ztk::ios::app`](ios/app.md): shows a screen, a navigation stack, or a tab screen as the whole window of the app, in place of the Tk window.
- [`ztk::ios::alert`](ios/alert.md): shows an alert or an action sheet (`UIAlertController`) over the top screen of the window, and gives its object at once.
- [`ztk::ios::photos`](ios/photos.md): shows the photo picker of iOS (`PHPickerViewController`) over the top screen of the window, and gives its object at once.
- [`ztk::ios::NavigationStack`](ios/navigationstack.md): makes a navigation stack (`UINavigationController`): one screen at a time, with the title of the top screen in a bar and a back button.
- [`ztk::ios::TabScreen`](ios/tabscreen.md): makes a tab screen (`UITabBarController`) that shows one of its tabs at a time.
- [`ztk::ios::Screen`](ios/screen.md): makes a screen (`UIViewController`): one page of the app with a column of views along the margins of the safe area.
- [`ztk::ios::ListScreen`](ios/listscreen.md): makes a screen of rows in sections (`UITableView`), with the rows from the methods of a subclass.
- [`ztk::ios::Label`](ios/label.md): makes a text (`UILabel`) that wraps at the width of its column.
- [`ztk::ios::Image`](ios/image.md): makes an image view (`UIImageView`) that shows a Tk photo at the width of its column.
- [`ztk::ios::Button`](ios/button.md): makes a button (`UIButton` with a configuration of iOS 15) that runs a script at a tap.
- [`ztk::ios::Slider`](ios/slider.md): makes a slider of a value in a range (`UISlider`).
- [`ztk::ios::Switch`](ios/switch.md): makes an on and off switch (`UISwitch`).
- [`ztk::ios::Segmented`](ios/segmented.md): makes a segmented control (`UISegmentedControl`).
- [`ztk::ios::Picker`](ios/picker.md): makes a picker of one item from a list (a pop-up button (`UIButton` with a `UIMenu`)).
- [`ztk::ios::TkScreen`](ios/tkscreen.md): makes a screen of the Tk window of the app, so a navigation stack or a tab screen holds the Tk widgets as one of its screens.
- [`ztk::ios::DatePicker`](ios/datepicker.md): makes a picker of a date, a time, or both (`UIDatePicker`).
- [`ztk::ios::TextField`](ios/textfield.md): makes a field of one line of text (`UITextField`) with a rounded border.
- [`ztk::ios::TextView`](ios/textview.md): makes a text of many lines that the user edits (`UITextView`), which grows with its text.
- [`ztk::ios::Stack`](ios/stack.md): makes a row or a column of views (`UIStackView`).

## Android

These classes make the native views of Android, with the names and options of the classes of `ztk::ios`. The namespace exists only in an app on Android.

- [`ztk::android`](android/README.md): makes the views of the Android framework from a script: screens, lists, a navigation stack, alerts, and controls.
- [`ztk::android::app`](android/app.md): shows a screen, a navigation stack, or a tab screen over the whole Tk window of the app, in a window of its own.
- [`ztk::android::alert`](android/alert.md): shows an alert or a list of choices (`AlertDialog`) over the window, and gives its object at once.
- [`ztk::android::photos`](android/photos.md): shows the photo picker of Android over the app, and gives its object at once.
- [`ztk::android::NavigationStack`](android/navigationstack.md): makes a navigation stack: a `Toolbar` with the title of the top screen and a back arrow, and the top screen under it.
- [`ztk::android::Screen`](android/screen.md): makes a screen: a `ScrollView` with a column of views (`LinearLayout`), with margins of 16 dp and 16 dp between views.
- [`ztk::android::ListScreen`](android/listscreen.md): makes a screen of rows in sections (`ListView`), with the rows from the methods of a subclass.
- [`ztk::android::TabScreen`](android/tabscreen.md): makes a tab screen that shows one of its tabs at a time, with a tab bar at the bottom.
- [`ztk::android::Label`](android/label.md): makes a text (`TextView`) that wraps at the width of its column.
- [`ztk::android::Image`](android/image.md): makes an image view (`ImageView`) that shows a Tk photo at the width of its column.
- [`ztk::android::Button`](android/button.md): makes a button (`Button`) that runs a script at a tap, with its text as written and no capitals of the theme.
- [`ztk::android::Switch`](android/switch.md): makes an on and off switch (`Switch`).
- [`ztk::android::Segmented`](android/segmented.md): makes a segmented control (a row of buttons of equal width).
- [`ztk::android::Picker`](android/picker.md): makes a picker of one item from a list (a drop-down list (`Spinner`)).
- [`ztk::android::DatePicker`](android/datepicker.md): makes a picker of a date, a time, or both (`DatePicker` and `TimePicker`).
- [`ztk::android::TextField`](android/textfield.md): makes a field of one line of text (`EditText`) with the line of the theme under it.
- [`ztk::android::TextView`](android/textview.md): makes a text of many lines (`EditText`) that grows with its text, with a row of buttons over the keyboard.
- [`ztk::android::Stack`](android/stack.md): makes a row or a column of views (`LinearLayout`).
