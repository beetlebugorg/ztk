# Calls to the operating system

This folder has the thin code between Zig and the operating systems: how to send an Objective-C message, call a COM object, read the clock, or wake a waiting thread. The windows and the drawing are elsewhere: the backends in [../platform/](../platform) build on it.

## How it works

Follow a wait that must end early. The main thread of a headless app sleeps until an event comes. Its backend makes a `Wake` ([wake.zig](wake.zig)) and waits on it. When another thread has a result, it calls `signal`. On Linux that is a write to an eventfd, on macOS a write to a pipe, and on Windows an event object. The wait returns, and the loop runs on. The code that signals is the same on each system.

The other files have the same shape: one small interface, with the difference between the systems inside.

## Where to look

| File | Use it for |
|---|---|
| `host.zig` | The clock, a sleep, and text to stderr, on each platform. |
| `wake.zig` | Waking the main thread from another thread. |
| `objc.zig` | Classes, messages, and strings of Objective-C, for macOS and iOS. |
| `block.zig` | A handler block for an Apple API that asks for one. |
| `hostloop.zig` | Running the main loop of the system while the headless backend waits. |
| `com.zig` | GUIDs and method calls of COM objects on Windows. |
| `wic.zig` | HEIC images on Windows. |
| `linux.zig` | Structures and numbers of the Linux kernel, for the direct backend. |
| `android.zig` | The C functions of the Android NDK. |
| `crash.zig` | The message that `ztk` prints when it stops on a fatal signal. |
| `timezone.zig` | The time zones of `clock`, from `NSTimeZone` on Apple systems and `/usr/share/zoneinfo` elsewhere. |
| `https.zig` | A download of one URL into memory, with a size limit. |
| `elf/` | Loading a system library, such as the Vulkan driver, into a static Linux program. |
| `macos-stubs/` | Lists of the Apple symbols that ztk uses, so that a macOS program links on any host. |

## What to watch out for

- **You choose the function type of a foreign call.** `objc.call` and `com.call` cast to the type that you write. The compiler cannot check it against the system, and a wrong type or a wrong COM slot number breaks at run time.
- **Structures from Objective-C are special on x86-64.** One larger than 16 bytes, such as an `NSRect`, needs `callStruct`. `call` stops the build for it.
- **A block must live as long as the system can call it.** `create` and `make` leave the memory to you. Use `createHeap` for an API that releases the block itself.
- **A new Apple symbol needs a line in `macos-stubs/`.** Without it, the link on Linux and Windows fails.
- **A crash handler cannot allocate.** Keep that rule in `crash.zig`.
- **`elf/libc_names.zig` is a table that the loader reads.** The loader gives a system library only the C functions that are in it. A new function that a library needs goes in the table.
- **This layer may import only `base/`** ([tools/modmap.areas](../../tools/modmap.areas)). Code for one window system goes in `../platform/`.

## Test it

```sh
zig build test -Dtest-filter="wake:"
zig build test -Dtarget=x86_64-linux-musl -Dtest-filter=elf    # the ELF loader, on Linux
```

The tests are at the end of each file. Some of them run only on their own system.

## Read more

- [docs/dev/elf-loader.md](../../docs/dev/elf-loader.md): why a static program needs its own loader, and how it works.
- [docs/dev/macos.md](../../docs/dev/macos.md), [docs/dev/windows.md](../../docs/dev/windows.md), and [docs/dev/android.md](../../docs/dev/android.md): the platforms.
