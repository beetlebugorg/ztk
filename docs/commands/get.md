# `ztk::get`

Downloads and installs a package of `ztk get` from a script, such as the Chromium engine with H.264 and AAC.

## Synopsis

```tcl
ztk::get NAME ?-command SCRIPT?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `NAME` | package | | A package of `ztk get`, such as `chromium-codecs`, with an optional version: `chromium-codecs@156.0.34`. |
| `-command SCRIPT` | script | | Returns at once, and runs SCRIPT at the end with `ok FOLDER` or `error TEXT`. |

The download checks the signature of the release and the SHA-256 of the file, as `ztk get` does. A thread does the download, so the event loop runs and the window stays live. A download needs the grant `chromium` of the embedder (`ztk --allow chromium`).

[`ztk::webview::offerCodecs`](offercodecs.md) offers `chromium-codecs` to the user when a page asks for its codecs.

## Return value

`ztk::get` with no `-command` gives the folder of the package, or raises the error with the code `ZTK GET FAILED`. With `-command` it gives an empty string.

## Errors

| Code | When |
|---|---|
| `ZTK GET GRANT` | The embedder gave no grant `chromium`. |
| `ZTK GET UNKNOWN` | No package has the name. |

## Platforms

Linux, macOS, and Windows. The web, iOS, and Android have no packages.

## Example

```tcl
proc done {how text} {puts "$how: $text"}
if {[catch {ztk::get chromium-codecs -command done} msg]} {
    puts $msg
}
```

With no grant `chromium`, it prints the error of the grant. With `ztk --allow chromium`, it prints `ok` and the folder of the package at the end of the download.

## See also

[`ztk::webview::offerCodecs`](offercodecs.md), [`ztk::webview`](../widgets/webview.md), and `ztk get` of the [command line](../cli.md).
