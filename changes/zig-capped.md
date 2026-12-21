<!-- area: Docs -->
- **`zig build` and `zig build test` run under a memory cap of 10G in place of 4G, since the compile of the test binary needs about 7.7 GB, and `tools/zig-capped.tcl` runs a command under its cap and says when a step died at the memory cap, in place of a bare "failed command"** (ztk#927).
