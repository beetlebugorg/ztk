<!-- area: Web -->
- **`ztk::share::sheet show -file` works in the web build** (ztk#903). The file in memory goes to the share sheet of the browser. A browser with no share sheet, or one that cannot share the type of the file, downloads it, and `-command` gets the status `shown`.
