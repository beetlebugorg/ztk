# ztk for Go

The Go binding of [ztk](https://beetlebug.org/ztk/), a Tk replacement in Zig. A Go program links libztk, the library of ztk, from the SDK of the release. The SDK is one download of about 8 MB, and no code of ztk compiles.

## Start

The same three commands on Linux, macOS, and Windows, in the folder of your module:

```sh
go get github.com/beetlebugorg/ztk/bindings/go
go run github.com/beetlebugorg/ztk/bindings/go/cmd/ztk-sdk@latest install
go build
```

`ztk-sdk install` downloads the SDK of the version of the module that `go get` gave, checks the signature of the release and the SHA-256 of the SDK, and keeps the SDK in the cache of the user. It then sets `go env -w PKG_CONFIG` to its own copy in the SDK, so each later `go build` finds the SDK with no other step. That copy answers for the package `ztk` and runs the `pkg-config` of your `PATH` for any other package. `go env -u PKG_CONFIG` removes the setting.

After an update of the module, run the install command again: it gets the SDK of the new version.

cgo needs a C compiler: gcc or clang on Linux, the command line tools of Xcode on macOS, and on Windows a gcc of MinGW-w64 or `zig cc` (`set CC=zig cc`). With no compiler, go turns cgo off, and the build stops with `undefined: Widget`.

On Windows, put the folder `bin` of the SDK on `PATH` to run the program: it has the DLLs of ztk. The install command prints the folder.

With no SDK, `go build` stops with `Package ztk was not found in the pkg-config search path`, or with no `pkg-config` program, `exec: "pkg-config": executable file not found`. Run the install command.

## A window

```go
package main

import (
	"fmt"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	b, _ := ztk.NewButton(ztk.Root(), ztk.ButtonOptions{Text: ztk.Ptr("Hello"), Command: func(ztk.Widget) { fmt.Println("Hello") }})
	b.Pack(ztk.Pack{})
	ztk.Run()
}
```

The examples of each widget are in [examples/widgets/go](https://github.com/beetlebugorg/ztk/tree/main/examples/widgets/go), and [the docs](https://beetlebug.org/ztk/zig-api/) have the API of each language.

## With the ztk program

The `ztk` program has the same SDK: `ztk sdk install`, then `eval "$(ztk sdk env)"` in each shell (`ztk sdk env -shell pwsh | Invoke-Expression` in PowerShell). `ztk-sdk path` and `ztk-sdk env` give the folder and the same lines.

## License

BSD-2-Clause. The SDK has the licenses of ztk, ztcl, and the libraries in it.
