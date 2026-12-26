<!-- area: Web -->
- **Fix the first scripts of a web bundle, which the page did not run (#2351).** A bundle with a script `ext/load.tcl` runs it before the main script, in the page and in `ztk bundle --target web --check`, as each other target does. The compiled extensions of a project still give an error for the web, as the web build has no `ztcl::wasm` yet (ztcl#2379).
