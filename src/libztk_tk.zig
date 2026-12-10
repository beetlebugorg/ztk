//! libtk8.6 of libztk (tk86t.dll on Windows): the names of the Tk
//! functions that libztk has. Each name is a jump to the function with the
//! prefix `ztk_` in libtcl8.6 of libztk (`src/libztk.zig`), which has
//! ztcl and ztk. The jump keeps the arguments and the return of the caller
//! as they are, so this file needs no type of a function. A program that
//! links libtk8.6 and libtcl8.6 records both, as with the libraries of Tcl
//! and Tk. On Windows the jump goes through the import table of
//! tcl86t.dll (`__imp_ztk_NAME`), so tk86t.dll imports it by name.
//!
//! On Windows the library also has `Tk_GetHINSTANCE`: the module handle
//! of the Tk DLL, from the address of the function itself, as
//! `_tkinter` gives it to `GetModuleFileNameW`.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const builtin = @import("builtin");

/// The same list as `tk_names` of src/libztk.zig.
const names = .{ "Tk_Init", "Tk_MainWindow", "Tk_MainLoop", "Tk_CreateWindow", "Tk_GetNumMainWindows", "Tk_FindPhoto", "Tk_PhotoPutBlock", "Tk_PhotoPutZoomedBlock", "Tk_PhotoGetImage", "Tk_PhotoBlank", "Tk_PhotoGetSize", "Tk_PhotoSetSize", "Tk_PhotoExpand" };

const windows = builtin.os.tag == .windows;

fn jump(comptime name: []const u8) *const fn () callconv(.naked) noreturn {
    const S = struct {
        fn f() callconv(.naked) noreturn {
            // Mach-O names have a leading underscore. ELF calls go through
            // the PLT, and COFF calls through the import table.
            const macho = builtin.target.ofmt == .macho;
            const sym = (if (macho) "_ztk_" else "ztk_") ++ name;
            switch (builtin.cpu.arch) {
                .x86_64 => if (windows)
                    asm volatile ("jmp *__imp_" ++ sym ++ "(%%rip)")
                else
                    asm volatile ("jmp " ++ sym ++ (if (macho) "" else "@PLT")),
                .aarch64 => if (windows)
                    asm volatile ("adrp x16, __imp_" ++ sym ++ "\nldr x16, [x16, :lo12:__imp_" ++ sym ++ "]\nbr x16")
                else
                    asm volatile ("b " ++ sym),
                else => @compileError("libztk: no jump for this CPU"),
            }
        }
    };
    return &S.f;
}

const HINSTANCE = *opaque {};
extern "kernel32" fn GetModuleHandleExW(flags: u32, name: ?*const anyopaque, module: *?HINSTANCE) callconv(.winapi) c_int;

/// `Tk_GetHINSTANCE`: the module handle of the Tk DLL.
fn getHinstance() callconv(.c) ?HINSTANCE {
    // GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS (4) with
    // GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT (2).
    var h: ?HINSTANCE = null;
    if (GetModuleHandleExW(4 | 2, @ptrCast(&getHinstance), &h) == 0) return null;
    return h;
}

comptime {
    for (names) |nm| @export(jump(nm), .{ .name = nm });
    if (windows) @export(&getHinstance, .{ .name = "Tk_GetHINSTANCE" });
}
