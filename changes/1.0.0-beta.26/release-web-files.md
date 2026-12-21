<!-- area: Web -->
- **The release archives have every module that `ztk.js` imports** (ztk#2465): `ztcl.mjs` for the grant `dom`, and `ztcl-web.mjs` with `webidl-table.mjs` for a grant `web:`. The zip of `ztk bundle --target web` takes them, and the run of the check of `ztk bundle` no longer leaves the globals `c` and `n` in the app.
