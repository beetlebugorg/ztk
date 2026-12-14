# `ztk::webview::offerEngine`

Offers the download of the Chromium engine to a web view of `-engine chromium` on a computer that does not have it.

## Synopsis

```tcl
ztk::webview::offerEngine W ?-ask BOOLEAN?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `W` | widget path | | A web view of `-engine chromium`. |
| `-ask BOOLEAN` | boolean | 1 | With 0, no question: the download starts at once. |

When `W engine -reason` says that the Chromium engine is not installed, the command asks once for each run of the app. On a yes, it downloads the package `chromium` with [`ztk::get`](get.md) and a window with a progress bar, and says that the next start of the app uses it. Until then, the view uses the web view of the system. With `-ask 0`, the app gave the consent of its user before: the download starts with no question. With the variable `CI` of the environment set, no dialog shows, unless `ztk::inject . dialog` gave its answer, and the command gives `skipped`. A download needs the grant `chromium` of the embedder.

## Return value

`asked` when it asks, `skipped` after the first time or in CI, and `installed` when the reason of the view is not a missing package.

## Errors

| Code | When |
|---|---|
| `TCL WRONGARGS` | A word is missing. |

## Platforms

Linux, macOS, and Windows. The web, iOS, and Android have no packages.

## Example

```tcl
puts [ztk::webview::offerEngine .]
```

A widget that is not a web view of a missing engine gives `installed`.

The browser example calls it for its first view of `-engine chromium`.

## See also

[`ztk::get`](get.md), [`ztk::webview::offerCodecs`](offercodecs.md), and [`ztk::webview`](../widgets/webview.md).
