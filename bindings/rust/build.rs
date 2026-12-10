// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Gives libztk to the linker, from the SDK of `ztk sdk install`: the
// folder of ZTK_LIB_DIR, else ZTK_SDK/lib, else lib/ of the SDK that
// has this crate in its rust/ folder, else the SDK that `ztk sdk path`
// names (docs/zig-api.md). Nothing of ztk compiles here.
use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-env-changed=ZTK_LIB_DIR");
    println!("cargo:rerun-if-env-changed=ZTK_SDK");
    let dir = std::env::var_os("ZTK_LIB_DIR")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("ZTK_SDK").map(|s| PathBuf::from(s).join("lib")))
        .or_else(|| {
            // The crate in the SDK: SDK/rust, with the libraries in SDK/lib.
            let sdk = PathBuf::from(std::env::var_os("CARGO_MANIFEST_DIR")?).parent()?.to_path_buf();
            sdk.join("ztk.pc").is_file().then(|| sdk.join("lib"))
        })
        .or_else(|| {
            let out = Command::new("ztk").args(["sdk", "path"]).output().ok()?;
            if !out.status.success() {
                return None;
            }
            let p = String::from_utf8(out.stdout).ok()?;
            Some(PathBuf::from(p.trim()).join("lib"))
        });
    let os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    match dir {
        Some(dir) => {
            println!("cargo:rustc-link-search=native={}", dir.display());
            // The run path of the tests of this crate. A program of another
            // crate gets it from RUSTFLAGS of `ztk sdk env`.
            if os != "windows" {
                println!("cargo:rustc-link-arg=-Wl,-rpath,{}", dir.display());
            }
        }
        None => println!("cargo:warning=no SDK of libztk: run `ztk sdk install`, or set ZTK_LIB_DIR"),
    }
    // The names of the libraries of libztk for the target and the Tcl level.
    let tcl9 = std::env::var_os("CARGO_FEATURE_TCL9").is_some();
    let (tcl, tk) = match (os == "windows", tcl9) {
        (false, false) => ("tcl8.6", "tk8.6"),
        (false, true) => ("tcl9.0", "tcl9tk9.0"),
        (true, false) => ("tcl86t", "tk86t"),
        (true, true) => ("tcl90", "tcl9tk90"),
    };
    println!("cargo:rustc-link-lib=dylib={tk}");
    println!("cargo:rustc-link-lib=dylib={tcl}");
}
