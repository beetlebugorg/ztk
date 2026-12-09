# WebAssembly apps

The user page is [Apps in Rust, Go, C, or JavaScript](../other-languages/README.md). This page has the record of the runs behind it.

- The checks of the bindings ran headless on arm64 macOS: 78 checks of the 5 Rust examples and 52 checks of the 4 Go examples, with clicks, drags, and typed text through `ztk::inject`. The JavaScript modules ran on x86-64 Linux with the host script of the demo repository and ztk 1.0.0-beta.3. No check ran on Windows.
- The bundle commands ran on arm64 macOS for this computer: the program file and the app folder. The bundle for another target was not run with a module.
