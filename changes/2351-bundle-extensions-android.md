<!-- area: Tools -->
- **`ztk bundle` adds the extensions of a project to an Android bundle (beetlebugorg/ztcl#2379).** An APK has the modules and their loader in `assets/ext.zip`, which the app mounts read only as a macOS app does, and runs the loader on the first line of the main script. Before, it gave an error. A web bundle still gives the error: the web build has no `ztcl::wasm`.
