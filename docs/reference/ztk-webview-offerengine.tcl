# The reference of the command ztk::webview::offerEngine. The format is
# the format of ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::webview::offerEngine {
    area widgets
    kind command
    since 1.0.0-beta.20
    synopsis {ztk::webview::offerEngine W ?-ask BOOLEAN?}
    summary {Offers the download of the Chromium engine to a web view of `-engine chromium` on a computer that does not have it.}
    description {
        When `W engine -reason` says that the Chromium engine is not installed, the command asks once for each run of the app. On a yes, it downloads the package `chromium` with [`ztk::get`](commands/get/) and a window with a progress bar, and says that the next start of the app uses it. Until then the view uses the web view of the system. With `-ask 0`, the app gave the consent of its user before: the download starts with no question. With the variable `CI` of the environment set, no dialog shows, unless `ztk::inject . dialog` gave its answer. A download needs the grant `chromium` of the embedder.
    }
    returns {`asked` when it asks, `skipped` after the first time or in CI, and `installed` when the reason of the view is not a missing package.}
    example {
        ztk::webview::offerEngine .
    } installed
    error {ztk::webview::offerEngine} {wrong # args: should be "ztk::webview::offerEngine w ?-ask boolean?"} {TCL WRONGARGS}
}
