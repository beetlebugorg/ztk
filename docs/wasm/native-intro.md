# The interface of native screens

The import module `native` gives a WebAssembly app the native screens of a phone: a navigation stack, screens of views, list screens, tabs, alerts, and the photo picker of iOS. [native.wit](../../src/library/wasm/native.wit) defines it in the package of [tk.wit](../../src/library/wasm/tk.wit), with the same core form of each type ([the ABI of tk](abi.md)). `tools/wasm-tk-gen.py` writes this page, the glue of the host, and the import layer of Rust and Go from that file.

Each function goes to a class of `ztk::ios` or `ztk::android` ([the command reference](../commands/ios/README.md)), so an app gets the views of a Tcl script and no more. [Apps in Rust, Go, or JavaScript](../wasm-apps.md#native-screens-on-a-phone) has an example.

## Rules

1. `platform` gives `none` on a desktop and in the browser. Each function of a view then fails with the error `no native screens on this platform`, and the app builds its window with `tk`.
2. `has` tells if the platform has a kind of view. Android has no `tk-screen` and no `photos`.
3. A handle is a number from the host. 0 is no view. `destroy` frees a view and the views in it. A screen that leaves its navigation stack, an alert after a tap, and a photo picker after a pick are free.
4. A function that fails gives 0, false, or an empty value, and writes a line to the standard error of the host. `last_error` gives its message, and each other call clears the message.
5. A callback goes to the export `app_event` of the app, as in `tk`. `event_kind` gives the kind of the event, and `event_count`, `event_int`, and `event_str` give its words.
6. A list screen asks its source callback for its rows. The app answers with `answer_int`, `answer_str`, `answer_action`, and `cell_set` before `app_event` returns. The host does not enter the app two times, so a question that comes while the app runs gets the default answer, and the host reloads the list after the app returns.
7. The paths of the event `picked` are paths of the file commands of the app: in the root folder of the app, or the paths of the host in host mode.

## The words of each event

| Event kind | Words | Answer |
|---|---|---|
| `action`, `changed`, `closed` | none | none |
| `alert` | the index of the button, its label | none |
| `picked` | the path of each file | none |
| `accessory` | the label of the button over the keyboard | none |
| `sections` | none | `answer_int`, default 1 |
| `rows` | the section | `answer_int`, default 0 |
| `title` | the section | `answer_str`, default empty |
| `cell` | the section, the row | `cell_set` for each field |
| `select` | the section, the row | none |
| `actions` | the section, the row | `answer_action` for each swipe action |
| `swiped` | the section, the row, the label of the action | none |
| `search` | the text of the search field | none |
| `movable` | the section, the row | `answer_int`: 1 or 0, default 0 |
| `move` | the section and the row of the start, then of the end | none |
