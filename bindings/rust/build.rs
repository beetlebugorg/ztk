// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Gives libztk to the linker, from the SDK of `ztk sdk install`: the
// folder of ZTK_LIB_DIR, else ZTK_SDK/lib, else lib/ of the SDK that
// has this crate in its rust/ folder, else the SDK that `ztk sdk path`
// names (docs/zig-api.md). Nothing of ztk compiles here.
//
// The level of Tcl and Tk is the level of the libraries in that folder
// (ztk#2368): 9.1, the default of libztk, when it has them, else 8.6.
// ZTK_TCL_LEVEL (8.6, 9.0, or 9.1) chooses one, and the feature tcl9
// gives 9.0. A level of Tcl 9 gives the cfg ztk_tcl9, the ABI of Tcl 9.
use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-env-changed=ZTK_LIB_DIR");
    println!("cargo:rerun-if-env-changed=ZTK_SDK");
    println!("cargo:rerun-if-env-changed=ZTK_TCL_LEVEL");
    println!("cargo::rustc-check-cfg=cfg(ztk_tcl9)");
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
    let windows = os == "windows";
    // The names of the libraries of libztk for the target and a level.
    let names = |level: &str| -> (String, String) {
        match (windows, level) {
            (false, "8.6") => ("tcl8.6".into(), "tk8.6".into()),
            (true, "8.6") => ("tcl86t".into(), "tk86t".into()),
            (false, l) => (format!("tcl{l}"), format!("tcl9tk{l}")),
            (true, l) => {
                let n = l.replace('.', "");
                (format!("tcl{n}"), format!("tcl9tk{n}"))
            }
        }
    };
    let has = |level: &str| -> bool {
        let Some(d) = dir.as_ref() else { return false };
        let (tcl, _) = names(level);
        let files = if windows { vec![format!("{tcl}.lib"), format!("{tcl}.dll")] } else { vec![format!("lib{tcl}.so"), format!("lib{tcl}.dylib")] };
        files.iter().any(|f| d.join(f).is_file())
    };
    let level = if let Some(l) = std::env::var("ZTK_TCL_LEVEL").ok().filter(|l| !l.is_empty()) {
        l
    } else if std::env::var_os("CARGO_FEATURE_TCL9").is_some() {
        "9.0".to_string()
    } else if has("9.1") || !has("8.6") {
        "9.1".to_string()
    } else {
        "8.6".to_string()
    };
    if level != "8.6" {
        println!("cargo:rustc-cfg=ztk_tcl9");
    }
    match &dir {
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
    let (tcl, tk) = names(&level);
    println!("cargo:rustc-link-lib=dylib={tk}");
    println!("cargo:rustc-link-lib=dylib={tcl}");
}
