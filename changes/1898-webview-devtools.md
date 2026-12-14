- **`ztk::webview` DevTools Protocol:** with the Chromium engine, `.w devtools call METHOD ?PARAMS?` calls a method of the Chrome DevTools Protocol and gives its result as a dict, and `.w devtools on EVENT SCRIPT` runs a script at each event. Other engines give the error code `ZTK WEBVIEW UNSUPPORTED` (#1898).
<!-- area: Widgets -->
