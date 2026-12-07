// Gives the folder of libztk to the linker: ZTK_LIB_DIR, as from
// `zig build libztk` (zig-out/lib).
fn main() {
    println!("cargo:rerun-if-env-changed=ZTK_LIB_DIR");
    if let Ok(dir) = std::env::var("ZTK_LIB_DIR") {
        println!("cargo:rustc-link-search=native={dir}");
        println!("cargo:rustc-link-arg=-Wl,-rpath,{dir}");
    }
}
