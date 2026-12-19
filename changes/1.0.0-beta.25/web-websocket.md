<!-- area: Web -->
- A web app can use `ztcl::websocket` on the WebSocket of the page with the grant `allow: ["web:websocket"]` of `mount` and `Interp`. The npm package has `ztcl-web.mjs` and `webidl-table.mjs` for it. ztk follows ztcl 86b86920.
- A page that instantiates `ztk.wasm` itself gives the import `ztcl_host.web` next to `ztcl_host.dom`.
