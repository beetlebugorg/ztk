# Dependencies

The rule of the plan: ztk needs only the interfaces of the platform, ztcl, and the Zig standard library. Section 6 of [the plan](../dev/plan.md) has the table for each platform. The owner approved one exception on 2026-11-29: the decoders of JPEG and WebP, libjpeg-turbo and libwebp, compiled from source into each native build and linked statically ([Image decoders](#image-decoders-pinned-packages)). A program of ztk opens no library of them at run time. On 2026-11-29 the owner also allowed libheif and libde265, the decoders of HEIC, as an opt-in that is off by default: only a build with `-Dheif` has them ([HEIC with -Dheif](#heic-with--dheif-pinned-packages-opt-in)). The license names of the system libraries are from the package data of the development machine on 2026-11-23. A task that first links a library checks the license file and adds its text to `licenses/`.

`ci/bloat.txt` has a row for each package of `build.zig.zon` with its license, and a row for each dynamic library that a program of a release loads or names. `tools/bloat.tcl` fails when one is not there (ztk#180).

## Linked into ztk

| Library | Use | License | Stage |
|---|---|---|---|
| ztcl | The Tcl interpreter | BSD-2-Clause | 1 |
| libghostty-vt 1.0.2, through ztcl | The terminal state of `ztk::terminal` (`ztcl.vt`). The build of ztcl compiles it from source with `-Dsimd=false`, so it has no C code and no libc. The user approved it on 2026-11-26. | MIT | 2 |
| Zig standard library | All | MIT | 1 |
| libjpeg-turbo 3.2.1 | The decode of JPEG for `image create photo`, compiled in. The owner approved it on 2026-11-29. | IJG, BSD-3-Clause, and Zlib | 9 |
| libwebp 1.6.0 | The decode of WebP for `image create photo`, compiled in. The owner approved it on 2026-11-29. | BSD-3-Clause, with a patent grant of Google | 9 |
| libheif 1.23.7 and libde265 1.0.19, only with `-Dheif` | The decode of HEIC where the system has no decoder, compiled in. The owner allowed them as an opt-in, off by default, on 2026-11-29. | LGPL-3.0 | 9 |
| libxcb | X11, only in the X11 backend | X11 license | 2 |
| `user32`, `kernel32`, `gdi32`, `dwmapi`, `advapi32` | Windows, input, and the clipboard, only in the Windows backend | Parts of Windows | 3 |

## Opened at run time, optional

| Library | Use | License | Stage |
|---|---|---|---|
| Vulkan loader | The GPU on Linux | Apache-2.0 | 1 |
| fontconfig | The font choices of the user on Linux | HPND | 2 |
| HarfBuzz | Shaping of complex scripts | "Old MIT" | 4 |
| AccessKit | Accessibility adapters | MIT OR Apache-2.0 | 8 |
| `d3d12.dll`, `dxgi.dll`, `d3dcompiler_47.dll` | The GPU and the shader compiler on Windows | Parts of Windows | 3 |

## Data in ztk

| Data | Use | License | Stage |
|---|---|---|---|
| Inter 4.1 (in `assets/fonts/`) | The fallback font and the font of the tests | SIL Open Font License 1.1 | 1 |
| JetBrains Mono 2.304 (in `assets/fonts/`) | The fallback font of `monospace` and `TkFixedFont`, and of the terminal | SIL Open Font License 1.1 | 1 |
| Press Start 2P (in `assets/fonts/`) | The pixel font of the theme Pixel | SIL Open Font License 1.1 | 1 |
| Liberation 2.1.5 (`assets/fonts/`) | The fonts of Courier, Helvetica, and Times in the Tk themes | SIL Open Font License 1.1 | 1 |
| ztk Symbols (`assets/fonts/ztkSymbols-Regular.ttf`), a subset of Noto Sans Symbols 2, Noto Sans Symbols, and Noto Sans Math | The first fallback face: arrows, technical signs, shapes, symbols, and dingbats (ztk#630) | SIL Open Font License 1.1 | 1 |

The license of Inter was read in `LICENSE.txt` of its release archive 4.1, and the file is `assets/fonts/LICENSE-Inter.txt`. The files `Inter-Regular.ttf` and `Inter-Bold.ttf` come from `extras/ttf/` of that archive. The file `InterVariable.ttf` comes from the root of that archive, with no change (SHA-256 `4989b125924991b90d05b2d16e0e388c48f7d5bb8b30539bbf9c755278d0ccaf`). The program has `InterVariable.ttf`, and only the tests read the two static faces, to compare (docs/dev/variable-fonts.md). https://github.com/rsms/inter

The license of JetBrains Mono was read in `OFL.txt` of its release archive 2.304, and the file is `assets/fonts/LICENSE-JetBrainsMono.txt`. The file `JetBrainsMonoVariable.ttf` is `fonts/variable/JetBrainsMono[wght].ttf` of that archive, with a new name. Its axis `wght` gives each weight of the monospace text, bold included. The tests also read `JetBrainsMono-Regular.ttf` of `fonts/ttf/` of that archive. https://github.com/JetBrains/JetBrainsMono

The license of Press Start 2P was read in `ofl/pressstart2p/OFL.txt` of the repository of Google Fonts (https://github.com/google/fonts), on 2026-12-08, and the file is `assets/fonts/LICENSE-PressStart2P.txt`. The file `PressStart2P-Regular.ttf` comes from the same folder, with no change (SHA-256 `034c77f1f05ec89421e4a63f0e3a4ca1ecf852cc6d2bf611f126f275728e017d`). Its Reserved Font Name is "Press Start 2P", so ztk ships the file with no change. The authors are The Press Start 2P Project Authors.

The license of Liberation was read in `LICENSE` of its release archive 2.1.5, and the file is `assets/fonts/LICENSE-Liberation.txt`. The six font files are in `assets/fonts/`, as the files of Inter and JetBrains Mono are, so a build needs no download. They come from the archive `liberation-fonts-ttf-2.1.5.tar.gz` of the release (https://github.com/liberationfonts/liberation-fonts/releases/tag/2.1.5), with no change: the regular and the bold face of Liberation Mono, Sans, and Serif. Liberation has the advance widths of Courier New, Arial, and Times New Roman, which have the widths of Courier, Helvetica, and Times. The Tk themes (default, clam, alt, and classic) give these faces to the families of Tk on Linux and in the headless backend, so text has the sizes of Tk on X11 (ztk#2175). Its Reserved Font Name is "Liberation", so ztk ships the files with no change. The authors are Red Hat, Inc., and Google Corporation (the data of Arimo, Tinos, and Cousine).

| File | SHA-256 |
|---|---|
| `LiberationMono-Regular.ttf` | `f2b83c763e8afd21709333370bed4774337fae82267937e2b5aea7e2fbd922c1` |
| `LiberationMono-Bold.ttf` | `bd62a0672d0b9b6710b01df434c80ad54fa5f0835207eb7b17b7a761463067bb` |
| `LiberationSans-Regular.ttf` | `76d04c18ea243f426b7de1f3ad208e927008f961dc5945e5aad352d0dfde8ee8` |
| `LiberationSans-Bold.ttf` | `788abee4c806d660e8aee46689dd8540cd4bb98da03dcc9d171ce3efd99a9173` |
| `LiberationSerif-Regular.ttf` | `058ea80864aef09a23f45cbec2bb5400bc3dfbdea01c3f10538a21fcb497fb74` |
| `LiberationSerif-Bold.ttf` | `d754ba427cfe0bca54ae052384baa8f842da5bd6550ad4da024ac441e7a7d5ce` |

Two small fonts serve only the tests of the CFF outlines (`src/tests/cff.zig`). fontTools 4.69.1 made each one as a subset, and the license of both is `src/tests/LICENSE-cff-fonts.txt` (SIL Open Font License 1.1). `cff-cid.otf` has 12 characters of the first face of `NotoSansCJK-Regular.ttc` (https://github.com/notofonts/noto-cjk). `cff-plain.otf` has 13 characters of `Inter-Regular.otf`, version 4.000 (https://github.com/rsms/inter). Both sources come from packages of Debian and Ubuntu, not from a release archive of the project:

| Package | Path in the package | SHA-256 of the source |
|---|---|---|
| `fonts-noto-cjk_20230817+repack1-3_all.deb` | `usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc` | `b76b0433203017ca80401b2ee0dd69350349871c4b19d504c34dbdd80541690a` |
| `fonts-inter_4.0+ds-1_all.deb` | `usr/share/fonts/opentype/inter/Inter-Regular.otf` | `be6d709dcb730ddaf050cbdae6fe89bd56d5d14dc66885639bbf6f06bd03521b` |

These commands make the subsets:

```sh
OPTS="--hinting --layout-features= --name-IDs=0,1,2,13,14 --name-languages=0x409 --notdef-outline --drop-tables+=GSUB,GPOS,GDEF,BASE,VORG,vhea,vmtx,DSIG,kern"
pyftsubset NotoSansCJK-Regular.ttc --font-number=0 --text='Ag&你好永龍あカ한글。' $OPTS --output-file=cff-cid.otf
pyftsubset Inter-Regular.otf --text='ABQRgaes&@%8é' $OPTS --output-file=cff-plain.otf
```

Then the family name (name 1 of `name`, and `FamilyName` and `FullName` of the Top DICT) and the font name of the CFF table change to `Ztk Test CJK` and `Ztk Test Plain`. The charstrings and the metrics of the glyphs are the output of the commands with no change.

| File | SHA-256 |
|---|---|
| `cff-cid.otf` | `11e7052b2fe8fb57b065185a5ac5d917cc2282109a5b23ed037448e4edfab614` |
| `cff-plain.otf` | `2cb047c38dab461b7332de787d47e46ce325244d8d82ac69f714d82a64f3cb3b` |

The license of the Noto fonts was read in `ofl/notosanssymbols2/OFL.txt` of the repository of Google Fonts (https://github.com/google/fonts) at commit `ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9`, on 2026-12-22, and the file is `assets/fonts/LICENSE-NotoSymbols.txt`. It names no Reserved Font Name. `ztkSymbols-Regular.ttf` (167 KB, 1,246 code points) is a changed font: the glyphs of the blocks Arrows (U+2190 to U+21FF), Miscellaneous Technical (U+2300 to U+23FF), Geometric Shapes (U+25A0 to U+25FF), Miscellaneous Symbols (U+2600 to U+26FF), Dingbats (U+2700 to U+27BF), Supplemental Arrows-A and B (U+27F0 to U+27FF, U+2900 to U+297F), and Miscellaneous Symbols and Arrows (U+2B00 to U+2BFF), with no code point of Emoji_Presentation=Yes (`emoji-data.txt` of Unicode 18.0.0), from `NotoSansSymbols2-Regular.ttf`, then the ones it lacks from `NotoSansSymbols[wght].ttf` at weight 400, then from `NotoSansMath-Regular.ttf`, all of `ofl/` of Google Fonts at that commit. The glyphs have no hints and no layout tables, and the face has the name "ztk Symbols". `docs/dev/630/subset.py` makes it with fontTools 4.69.1: it checks the SHA-256 of each source and their units per em, and it gives the same bytes on each run. The authors are the Noto Project Authors.

| File | SHA-256 |
|---|---|
| `NotoSansSymbols2-Regular.ttf` (source) | `7d5fb73b7ca67a6798101741f5d280a3d016a56a197afcd4199dbb57b4b82a21` |
| `NotoSansSymbols[wght].ttf` (source) | `f7e7e04b4a24b6c78893d50cbfd2b2f6cae49617ab047bfef668d252adb128f7` |
| `NotoSansMath-Regular.ttf` (source) | `3f495fe933c06786e4d5f6d86b8ee70b6753a68ee3b9d87528726de0f6e2c47d` |
| `ztkSymbols-Regular.ttf` | `85ae63339e7c7d7813437ecac60aed8c69f63a896166273c9dc403aa09455f1d` |

## The firmware of the Raspberry Pi (downloaded, not shipped)

`ztk bundle --target pi-zero2` (ztk#2446) puts the boot files of the Raspberry Pi firmware on the card: `bootcode.bin`, `start.elf`, `fixup.dat`, and their licence `LICENCE.broadcom`. They are closed files of Broadcom, used as they are. They are not in git and not in a release of ztk: `src/bundle/pifirmware.zig` downloads them once into the cache of the user, with the consent of the user, from the tag `1.20250430` of github.com/raspberrypi/firmware, and checks the size and the SHA-256 of each. The licence goes on each card with them. ztk reads no code and no device tree source of that repository, and the card has no device tree.

## Build tools and headers

| Tool | Use | License |
|---|---|---|
| Vulkan-Headers | The declarations of Vulkan | Apache-2.0 OR MIT |
| Linux kernel headers (`linux/fb.h`, `linux/input.h`, `linux/kd.h`, `linux/vt.h`) | The numbers and the structures of the kernel interfaces of the direct backend. ztk writes its own declarations in Zig. | GPL-2.0 WITH Linux-syscall-note |
| `glslc` (shaderc) | Compiles the shaders | Apache-2.0 |
| Windows SDK 10.0.26100.0 headers (`winuser.h`, `d3d12.h`, `dxgi1_6.h`, `d3dcompiler.h`) | The numbers, the structures, and the method slots of the Win32 and Direct3D 12 declarations. ztk writes its own declarations in Zig. | The license of the Windows SDK. This page did not check its text. |

The license of the Vulkan headers was read in `LICENSE.md` of https://github.com/KhronosGroup/Vulkan-Headers. The license of AccessKit was read in its README and its `Cargo.toml`. https://github.com/AccessKit/accesskit

The kernel interface headers have a note that permits a program to use the system call interface with no effect on the license of the program. The implementer checks the first line of each header (`SPDX-License-Identifier`) before the task that uses it.

## Test tools

`wish` and `tclsh` 8.6.16, `Xvfb`, `weston`, and the Python package `fontTools` run tests. They are not linked.

## Image decoders (pinned packages)

`build.zig.zon` pins both packages by the hash of their content, so a changed source fails the build:

| Package | Source | Tag | Commit | Hash of `build.zig.zon` |
|---|---|---|---|---|
| libjpeg-turbo | https://github.com/libjpeg-turbo/libjpeg-turbo | `3.2.1` | `5b2e0e9269f1fff760d867be97b7ba5f79188227` | `N-V-__8AAMM5jwBpP2IdTANSj6xLbxjv2RKoYIt5a4QaV4wi` |
| libwebp | https://github.com/webmproject/libwebp | `v1.6.0` | `d7bc35d2a5df1e5dac63c07936acce0f8b20079b` | `N-V-__8AACtggACEOTQZ5Ze8v5ugJyges1G0kmBJ5nGtFWCu` |

`imageCodecs` of `build.zig` compiles both with `zig cc` into one static library, with `src/base/codecs/decode.c`, which calls them:

- libjpeg-turbo builds with no SIMD (no assembly), with the arithmetic coding, and with the headers that its CMake writes (`jconfig.h`, `jconfigint.h`, `jversion.h`), made from its templates by `addConfigHeader`. ztk decodes 8-bit JPEG; a JPEG of 12 or 16 bits is an error.
- libwebp builds its decoder: `src/dec`, the common files of `src/dsp` and `src/utils`, and the SSE2 and NEON files. A SIMD file for another CPU compiles to an empty object. ztk decodes a still image.

Each native target has the C library that they need. The WebAssembly build for the browser (`zig build wasm`) has none: it gives JPEG and WebP to the decoders of the browser (`web/ztk.js`).

The license texts are in `licenses/`, unchanged from the packages: `libjpeg-turbo-LICENSE.md` and `libjpeg-turbo-README.ijg` (the IJG License), and `libwebp-COPYING` and `libwebp-PATENTS`. The licenses ask that a binary that has the code gives the notices in its documentation: a program of ztk, and each app of `ztk bundle`, has the code of both. The IJG License asks for the line "this software is based in part on the work of the Independent JPEG Group".

The unit tests of `src/imagefile.zig` decode `src/base/codecs/testdata/red-blue.jpg`, which `sips` of macOS made from a PNG of ztk, `progressive.jpg`, a gray image that Pillow made, and `test.webp`, a copy of `examples/test.webp` of libwebp 1.6.0 (BSD-3-Clause).

## HEIC with -Dheif (pinned packages, opt-in)

A build of ztk reads HEIC through the decoder of the system: ImageIO on macOS and iOS, AImageDecoder on Android 11 and later, and WIC on Windows with the HEIF extensions of the Microsoft Store (`src/base/codecs/heif.zig`, `src/sys/wic.zig`). These are parts of the system, so ztk links no code of HEVC.

The build option `-Dheif` adds a decoder for the other cases: Linux, Windows with no extensions, and Android 10. When the decoder of the system gives no image for want of a codec, ztk tries libheif. The packages are lazy in `build.zig.zon`, so a build with no `-Dheif` fetches neither:

| Package | Source | Tag | Commit | Hash of `build.zig.zon` |
|---|---|---|---|---|
| libheif | https://github.com/strukturag/libheif | `v1.23.7` | `12a259a5882dd99d45ec5fc77e296a3b620d1e2e` | `N-V-__8AAAaxlQD2k8WSS4nTD-JDee7bv1H2S58zoio_d0YV` |
| libde265 | https://github.com/strukturag/libde265 | `v1.0.19` | `824b4138ecd51611d7073f1b50d5d6f982609b06` | `N-V-__8AAM5SIQDIabDBpkB_NTfeDIh1QzputofwDE4hSniL` |

`heifCodec` of `build.zig` compiles both with `zig c++` into one static library, with `src/base/codecs/heif_lib.c`, which calls the C API of libheif. libheif gets its decoder of libde265 built in, and no other codec, no loading of plugins, no zlib, and no Brotli. libde265 builds with no SIMD of its own. libheif applies the transforms of the file, and its security limits stay at their defaults.

The license of both is LGPL-3.0, and the rules of ztk forbid code of LGPL by default (rule 4 of `AGENTS.md`). The owner chose the opt-in on 2026-11-29 for these reasons:

- The duty of LGPL-3.0 to let the user relink the library falls on each app of `ztk bundle` built with `-Dheif`, and a closed-source app or an app of the App Store can find that duty hard to meet.
- HEVC has patents. The decoder of the system has its own license for them, and libde265 has none.

So a build with `-Dheif` is a choice of the person who builds it. The license texts are in `licenses/`, unchanged from the packages: `libheif-COPYING` and `libde265-COPYING`.

## Vulkan-Headers (pinned package)

`build.zig.zon` pins `git+https://github.com/KhronosGroup/Vulkan-Headers` at the tag `v1.4.369` (commit `d277a0a3cda9c682708c93279f0c72cd6b0ae3f3`, the newest tag on 2026-11-23). `src/render/vulkan.zig` reads `vulkan/vulkan.h` with `@cImport`. The program does not link the Vulkan loader: it opens `libvulkan.so.1` at run time. The license is "Apache-2.0 OR MIT".

## glslc (build tool)

`build.zig` runs `glslc` (package `shaderc`) to compile the two shaders. The SPIR-V files are build outputs and are not in the repository. A machine with no `glslc` cannot build the Vulkan renderer. The option `-Dvulkan=false` leaves the renderer and the shaders out.

## The Wayland backend

The backend links no library. `src/platform/wl/wire.zig` is a client of the wire protocol on the Unix socket of the compositor, and `src/platform/wl/xkb.zig` reads the key map of the compositor. [Wayland](wayland.md) lists the protocol documents and the files of `wayland-protocols` that they follow. The build option `-Dbackends=direct,headless` leaves the backend out.


## CEF (the Chromium engine of ztk::webview)

ztk holds and links no part of CEF or Chromium. `src/webview/cef_capi_linux.zig` holds the types of the C API of CEF, which `tools/cef-capi.tcl` writes from the headers of CEF with `zig translate-c`: the headers are Copyright (c) 2008-2020 Marshall A. Greenblatt and Copyright (c) 2006-2009 Google Inc., under the BSD 3-Clause license (`licenses/cef-license.txt`). The engine itself is the package `chromium` of `ztk get` (beetlebugorg/ztk-chromium), with the licenses of CEF and Chromium in its folder `licenses/`.
