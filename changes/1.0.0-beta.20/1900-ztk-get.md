- **`ztk::get`:** a script downloads and installs a package of `ztk get`, such as `chromium-codecs`, in a thread while the event loop runs, with the grant `chromium` (#1900).
<!-- area: Widgets -->
- **`ztk::webview::offerCodecs`:** a binding of `<<WebviewCodecs>>` offers the download of `chromium-codecs`, once for each run of the app. The browser example binds it (#1900).
<!-- area: Widgets -->
