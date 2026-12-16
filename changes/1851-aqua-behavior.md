<!-- area: Compatibility -->
- **Under the windowing system aqua, the dialogs and the entry act as Tk on macOS.** `tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory`, and `tk_messageBox` take the options of Tk on macOS, with `-command`, and ignore `tk_strictMotif`. An entry that loses the selection keeps its range, as on macOS and Windows.
