# The reference of the command ztk::get. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::get {
    area widgets
    kind command
    since 1.0.0-beta.20
    synopsis {ztk::get NAME ?-command SCRIPT?}
    summary {Downloads and installs a package of `ztk get` from a script, such as the Chromium engine with H.264 and AAC.}
    description {
        NAME is a package of [`ztk get`](cli/#ztk-get), such as `chromium` or `chromium-codecs`, with an optional version: `chromium-codecs@156.0.34`. The download checks the signature of the release and the SHA-256 of the file, as `ztk get` does, and installs the package into the cache of the user. A thread does the download, so the event loop runs and the window stays live.

        With no `-command`, the command waits in the event loop until the end, and returns the folder of the package or raises the error. With `-command`, it returns at once, and SCRIPT runs at the end with two more words: `ok` and the folder, or `error` and the text of the error.

        A download needs the grant `chromium` of the embedder (`ztk --allow chromium`): each package is a part of the Chromium engine. A new Chromium view uses the new package only in the next start of the program. [`<<WebviewCodecs>>`](commands/webview/) tells an app that a page asks for the codecs of `chromium-codecs`.

        Linux, macOS, and Windows have packages. The web, iOS, and Android have none.
    }
    returns {The folder of the package with no `-command`, else an empty string.}
    example {
        catch {ztk::get no-such-package} msg
    } 1
    error {ztk::get} {wrong # args: should be "ztk::get name ?-command script?"} {TCL WRONGARGS}
    error {ztk::get chromium -foo 1} {wrong # args: should be "ztk::get name ?-command script?"} {TCL WRONGARGS}
}
