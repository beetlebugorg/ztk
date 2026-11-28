# The test module of the WebAssembly apps

`hello.wasm` is the hello app of [ztk-wasm-demos](https://github.com/beetlebugorg/ztk-wasm-demos) in Go: a label, an entry, and a button. `hello.go` is its source. The module was built at the commit 2c6cd91 of that repository with TinyGo:

```sh
tinygo build -target=wasm-unknown -gc=conservative -opt=z -no-debug -o hello.wasm ./hello
```

`src/tests/wasmapp.zig` runs it with `ztk::wasm::run`.
