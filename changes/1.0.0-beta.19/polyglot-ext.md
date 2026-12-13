<!-- area: Core -->
- **Extensions in Rust and Go.** `ztk run` and `ztk test` build the folders of the key `extensions` of `ztcl.project` to WebAssembly and load their commands before the script (ztcl#2379). The scripts of the manifest of an app run in order, so the loader runs before `main`.
- **The polyglot example is a project.** `examples/polyglot` has its Rust command and its Go commands as extensions, with `tests/extensions.test` for `ztk test`. The embed form moved to `examples/polyglot/embed`.
