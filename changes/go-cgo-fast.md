<!-- area: Bindings -->
- **The first `go build` of the Go binding takes 27.6 s in place of 48.6 s (a new cache, Go 1.24.7, Linux x86_64 with 4 cores, 2026-12-20)** (ztk#1826): the getters of the options go through one C switch of each result type, and each widget file includes only its own C header.
