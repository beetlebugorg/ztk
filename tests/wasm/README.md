# The test module of the WebAssembly apps

`hello.wasm` is the hello app of [ztk-wasm-demos](https://github.com/beetlebugorg/ztk-wasm-demos) in Go: a label, an entry, and a button. `hello.go` is its source. The module was built at the commit 2c6cd91 of that repository with TinyGo:

```sh
tinygo build -target=wasm-unknown -gc=conservative -opt=z -no-debug -o hello.wasm ./hello
```

`src/tests/wasmapp.zig` runs it with `ztk::wasm::run`.

`native.wasm` is the app of `examples/wasm/native-rust`: a list screen of three plants in a navigation stack, a detail screen with a switch and a button, and an alert. It uses the interface `native`. It was built with Rust 1.95 and the target `wasm32-unknown-unknown`:

```sh
cd examples/wasm/native-rust
cargo build --release --target wasm32-unknown-unknown
cp target/wasm32-unknown-unknown/release/plants.wasm ../../../tests/wasm/native.wasm
```

`src/tests/wasmapp.zig` runs it on the fake native views of the headless backend, for iOS, for Android, and with no native views.

`plugin.wasm` is a panel that shows a value of its host, with an interface of the test. `plugin.zig` is its source, and its first lines have the command that builds it.
