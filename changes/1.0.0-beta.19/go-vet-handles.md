<!-- area: API -->
- **The Go binding passes `go vet`.** A cgo handle crosses to C as an integer, and C makes it a pointer, so `go vet ./...` in `bindings/go` finds no misuse of `unsafe.Pointer`.
