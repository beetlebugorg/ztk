# `ztk::webview::offerCodecs`

Offers the download of the Chromium engine with H.264 and AAC, for a binding of `<<WebviewCodecs>>`.

## Synopsis

```tcl
ztk::webview::offerCodecs W TYPE
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `W` | widget path | | The web view of the event. |
| `TYPE` | text | | The media type of the event, such as `video/mp4`. |

The command asks once for each run of the app, in a dialog that names TYPE. On a yes, it downloads the package `chromium-codecs` with [`ztk::get`](get.md) and a window with a progress bar. Then it says that the next start of the app uses the package, or it shows the error. A download needs the grant `chromium` of the embedder. The browser example has the binding.

## Return value

`asked` when it asks, `skipped` after the first time, and `installed` when W already runs the engine with the codecs.

## Errors

| Code | When |
|---|---|
| `TCL WRONGARGS` | A word is missing. |

## Platforms

Linux, macOS, and Windows. The web, iOS, and Android have no packages.

## Example

```tcl
ztk::inject . dialog no
puts [ztk::webview::offerCodecs . video/mp4]
```

In an app, the binding is `bind .w <<WebviewCodecs>> {ztk::webview::offerCodecs %W %d}`.

## See also

[`ztk::get`](get.md), [`ztk::webview::offerEngine`](offerengine.md), and [`ztk::webview`](../widgets/webview.md).
