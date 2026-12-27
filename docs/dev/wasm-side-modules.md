# Side modules for the web build

**2026-12-22: the split after the link replaces this design for `terminal` and `vt`.** `tools/wasm-split.zig` takes the code and the data of a part out of the linked module, so no C ABI and no second compilation is necessary, and ztcl does not change. The first comment of the tool has the method, `tools/wasm-parts.txt` has the parts, and `docs/web.md` has the sizes. The rest of this page is the first design.

ztk#845, the size of `ztk.wasm`. The owner's rule for the size work: **no feature is removed**. The default `ztk.wasm` keeps each command. A large part that most pages never use loads at the first use of one of its commands, from a second file, and the script sees no difference.

This note is the design. It has a proof that the toolchain can do it, the cost of each candidate, the interface, and the plan. No code of it is merged yet. PR #861 (a default drop list) is on hold for it.

## What the page sees

- `ztk.wasm` starts as today, with each command registered.
- A command of a side part works at its first call as at each later call. The module loads the part in the call, before the command runs:
  - **With JSPI:** the module suspends in an import, `ztk_side_wait(id)`, while the page fetches `side/NAME.wasm` and links it. This is the path of the fonts (#854) and of the images (#858).
  - **With no JSPI, and with `loop: false`:** the page loads each side part before the start, as it does for the fonts. The page then downloads as much as today, and is no slower.
  - **In a call that cannot suspend** (a synchronous `eval` of the page): the page loaded the part before, or the command gives the error `the part NAME of ztk.wasm has not loaded: call it from evalAsync or a frame`. A script in the frames and in `evalAsync` never sees it.
- The files are next to `ztk.wasm` (`side/vt.wasm`), with the option `side` of `start` and `mount` for another folder, as for the fonts. The npm package and `ztk bundle --target wasm` ship them.

## Proof: Zig builds a side module

```sh
zig build-lib side.zig -target wasm32-freestanding -dynamic -fPIC --import-memory -O ReleaseSmall
```

This gives a module in the form of the WebAssembly dynamic linking convention: it imports `env.memory`, `env.__indirect_function_table`, `env.__memory_base`, and `env.__table_base`, and has a `dylink.0` section with the size of its data. A Node.js test instantiated it with the memory of the host and `__memory_base = 4096`: its data was at 4096, and its functions read and wrote it there. wasm-ld warns that `-shared` is "not yet stable", so the build pins the Zig version, and a test of each side part runs in CI.

## The interface between the two modules

Zig gives no layout of a struct across two compilations, unless the struct is `extern`. So a side part and `ztk.wasm` meet only through a C ABI:

- **The side part exports** its functions by name, with `extern` types only. The page reads them from the exports of the instance, adds them to the shared table (`table.grow`), and gives their indexes to `ztk.wasm` with `ztk_side_set(id, ptr)`. `ztk.wasm` keeps a struct of function pointers for each part. A native build calls the same functions directly, with no change.
- **The side part imports** only `memory`, the table, and two functions of `ztk.wasm`: `alloc` and `free`. Each byte of a side part then counts toward the memory limit of the interpreter (rule 5 of ztcl). Its data block and its stack are a block that `ztk.wasm` allocates at the load, with the size from `dylink.0`.
- **The commands stay in `ztk.wasm`.** `ztk::terminal`, `ztcl::vt`, and the others keep their parser of arguments, their errors, and their compute units in the core. Only the engine behind them moves, so the side ABI is small and fixed, and a script gets the same errors as in the native build.

## The candidates

The cost of each part is what `ztk.wasm` would lose with it, and so about the size of its side file before the overhead of a second module. Each row is one build with only that part left out (`-Dwasm-drop=PART`), against the full build: ReleaseSmall with LTO, the fonts as files. The full `ztk.wasm` is 5,103,835 bytes, 1,687,926 with gzip -9, and 1,275,449 with brotli -q 11.

| Part | Raw bytes | Gzip bytes | Share of the gain | Side file |
|---|---:|---:|---:|---|
| `terminal` with `vt` | 689,123 | 204,639 | 70 % | Yes, first |
| `audio` | 83,638 | 29,222 | 9 % | Yes |
| `tui` | 63,091 | 22,922 | 6 % | Yes, with vt |
| `meter` | 55,692 | 21,599 | 6 % | Yes |
| `probe` | 46,684 | 16,671 | | No: the playground uses it at each start |
| `disasm` | 17,691 | 5,589 | 2 % | Maybe, after the overhead is measured |
| `device` | 3,627 | 648 | | No |
| `location` | 2,542 | 622 | | No |
| `motion` | 1,603 | -127 | | No |
| `notify` | -33 | -575 | | No: it saves nothing |

The share is of the 979,880 bytes of the drop list of PR #861. A negative number means the build grew: a small part changes how LTO lays out the rest, and gzip then packs the file a little worse.

**The cost to load a part.** At its first call, a page fetches the side file once (about its gzip size above, from the cache after the first visit), compiles it (streaming compilation, while the bytes come), and links it (a few table entries). The time of the compile is about in proportion to the size: a prototype measures it in Chrome, Firefox, and Safari for vt.wasm, the largest file.

**The overhead of a side file.** A side file has its own copy of the code of the Zig standard library that it uses, and loses LTO across the boundary. A prototype measures it; the guess is 10 to 20 % of the part.

## The first part: vt

`terminal` with `vt` is about 70 % of the gain, and it has the best boundary:

- `ztk::terminal` uses `ztcl.vt.Term` with 15 functions: `create`, `destroy`, `write`, `resize`, `colCount`, `rowCount`, `scrollbackLen`, `setScrollbackMaxLines`, `cursor`, `cursorStyle`, `modes`, `title`, `row`, `dirty`, and `plainString`, and the types `Cell`, `Color`, `Attrs`, and `MouseMode`. Each one has scalar arguments or a buffer, so each one has a C form.
- libghostty-vt is most of the bytes, and it already has a C API.
- The side part is `vt.wasm`: libghostty-vt and a file of ztcl that exports the 15 functions. The `ztcl::vt` package and the terminal widget stay in the core and call it through the struct of function pointers.

This work is in ztcl (`src/vt.zig` gets the switch between a direct call and a side call) and in ztk (the loader, the files, the tests).

## The others

- **audio, tui, meter, disasm:** each needs its own small ABI. `tui` draws on a terminal, so it can go in the file of vt.
- **device, location, motion, notify:** a few thousand bytes together. They stay in the core: a second file for each costs more than it saves.
- **probe** stays in the core: the inspector of the playground uses it at each start.

## Tests

- A Node.js test for each part: the commands give the same results with the part linked at the start, and with the part loaded at the first call through a suspension.
- A test with the part missing (a 404): a clear error, and no crash.
- `tests/web.sh` and the site check with the parts as files.
- The size check: `ztk.wasm` and each side file, raw, gzip, and brotli.

## The plan

| Step | Work | Estimate |
|---|---|---|
| 1 | The loader: `ztk_side_wait`, `ztk_side_set`, the data block, the table, and the files in the build, npm, and `ztk bundle` | 0.5 day |
| 2 | vt: the C ABI in ztcl, `vt.wasm`, and the switch in `vt.zig` | 1 day |
| 3 | audio, meter, disasm, tui: one ABI each | 1 day |
| 4 | The size check with a budget file | 0.25 day |

The decision for the owner: step 2 first (vt), then the others only if their gain after the overhead stays worth a file.
