# `ztk::webview::engineUpdates`

Turns the update of the Chromium engine on or off for the rest of the run, or gives its state.

## Synopsis

```tcl
ztk::webview::engineUpdates ?BOOLEAN?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `BOOLEAN` | boolean | | With 0 or `off`, no update starts in this run. With 1 or `on`, the update can start again. |

The first view of `-engine chromium` in a run starts the update: at most once a day, a thread downloads the newest release of each package of the engine in the cache, `chromium` and `chromium-codecs`, as [`ztk::get`](get.md) does. The new version loads at the next start of the app. The old version stays in the cache, so a failed download changes no start. The update needs the grant `chromium` of the embedder, and never runs with the variable `CI` of the environment set. The time of the last check is in the file `last-update` of the folder of the packages in the cache.

A view loads the newest version with the ABI of this ztk: the field `abi` of `package.json`. A newer major version of the engine waits in the cache for a newer ztk.

## Return value

`on` or `off`: the state after the call.

## Errors

| Code | When |
|---|---|
| `TCL VALUE NUMBER` | BOOLEAN is not a boolean. |

## Platforms

Linux, macOS, and Windows. The web, iOS, and Android have no packages.

## Example

```tcl
puts [ztk::webview::engineUpdates off]
```

## See also

[`ztk::get`](get.md), [`ztk::webview::offerEngine`](offerengine.md), and [`ztk::webview`](../widgets/webview.md).
