<!-- area: Webview -->
- **A Chromium view no longer crashes ztk when it closes.** ztk freed the view in `on_before_close`, and CEF called the handlers of the view after that. The view now counts the references of CEF and is freed at the last one.
