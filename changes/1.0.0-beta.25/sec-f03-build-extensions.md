<!-- area: security -->
- `ztk run` and `ztk test` build the extensions in Rust and Go of a project only with the new flag `--build-extensions`, because the build runs code of the project before the user gives it a capability. A `Cargo.toml` or a `go.mod` with no key `extensions` is no extension.
