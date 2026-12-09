// The root of the repository is no Go module. This file keeps
// `go get github.com/beetlebugorg/ztk/bindings/go` fast. The go command
// also asks for the module github.com/beetlebugorg/ztk at each tag v1.x.
// This module path is not one of version 1, so the answer is "no module"
// with no download of the repository. The Go module of ztk is
// bindings/go (docs/zig-api.md).
module github.com/beetlebugorg/ztk/v2
