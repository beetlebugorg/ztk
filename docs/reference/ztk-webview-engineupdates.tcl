# The reference of the command ztk::webview::engineUpdates. The format is
# the format of ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::webview::engineUpdates {
    area widgets
    kind command
    since 1.0.0-beta.20
    synopsis {ztk::webview::engineUpdates ?BOOLEAN?}
    summary {Turns the update of the Chromium engine on or off for the rest of the run, or gives its state.}
    description {
        The first view of `-engine chromium` in a run starts the update: at most once a day, a thread downloads the newest release of each package of the engine in the cache, as [`ztk::get`](commands/get/) does. The new version loads at the next start of the app, and the old version stays in the cache, so a failed download changes no start. The update needs the grant `chromium` of the embedder, and never runs with the variable `CI` of the environment set.

        A view loads the newest version with the ABI of this ztk: the field `abi` of `package.json`. A newer major version of the engine waits in the cache for a newer ztk.
    }
    returns {`on` or `off`: the state after the call.}
    example {
        ztk::webview::engineUpdates off
    } off
    error {ztk::webview::engineUpdates x} {expected boolean value but got "x"} {TCL VALUE NUMBER}
    error {ztk::webview::engineUpdates 1 2} {wrong # args: should be "ztk::webview::engineUpdates ?on|off?"} {TCL WRONGARGS}
}
