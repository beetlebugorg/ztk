<!-- area: Compatibility -->
- **The `ztk` program in host mode gives the real values of `tcl_platform`, as wish does.** So `platform::identify` names the host, such as `linux-x86_64`. With `--root`, and in an embedder or a web page, `tcl_platform` keeps the fixed values `ztcl` and `generic`.
