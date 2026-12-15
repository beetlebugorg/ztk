# The reference of the command ztk::webview::offerCodecs. The format is
# the format of ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::webview::offerCodecs {
    area widgets
    kind command
    since 1.0.0-beta.20
    synopsis {ztk::webview::offerCodecs W TYPE}
    summary {Offers the download of the Chromium engine with H.264 and AAC, for a binding of `<<WebviewCodecs>>`.}
    description {
        W is the web view, and TYPE is the media type of the event. The command asks once for each run of the app, in a dialog that names TYPE. On a yes, it downloads the package `chromium-codecs` with [`ztk::get`](commands/get/) and a window with a progress bar, then says that the next start of the app uses it, or shows the error. Before it asks, it checks on a thread that the newest release of the package has a build for this computer. When it has none, or the check fails, the command shows nothing. A download needs the grant `chromium` of the embedder.

        `bind .w <<WebviewCodecs>> {ztk::webview::offerCodecs %W %d}` is the usual binding. The browser example has it.
    }
    returns {`checking` when it starts the check of the release: the dialog follows only when the release has a build for this computer. `asked` when it asks at once (with no grant `chromium`, the check does not run). `skipped` after the first time, and `installed` when W already runs the engine with the codecs.}
    example {
        ztk::inject . dialog no
        ztk::webview::offerCodecs . video/mp4
    } asked
    error {ztk::webview::offerCodecs .} {wrong # args: should be "ztk::webview::offerCodecs w type"} {TCL WRONGARGS}
}
