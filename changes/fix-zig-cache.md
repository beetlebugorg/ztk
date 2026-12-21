<!-- area: Build -->
- **No `.zig-cache` link in the tree** (main check): a symbolic link `.zig-cache` to a local folder came into the repository, and each build in CI stopped with "unable to open local cache directory". The link is gone, and `.gitignore` now ignores a link of that name too.
