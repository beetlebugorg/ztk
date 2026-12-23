# packaging: ztk in the package managers

This folder has the recipes that let a person install ztk with a tool that they already have, such as Homebrew or pip. It also has two files that the build itself needs. The programs and the archives come from `tools/release-build.tcl`, and the recipes only point to them.

| Folder | What it is | Who uses it |
|---|---|---|
| `homebrew/` | The formula for macOS and Linux | A workflow of the Homebrew tap, which the owner starts |
| `scoop/` | The manifest for Scoop on Windows | A Scoop bucket, which does not exist yet |
| `winget/` | The three manifests for winget on Windows | The release workflow writes them. A person sends them to winget. |
| `arch/` | A `PKGBUILD` that builds ztk from main | A person on Arch Linux |
| `python/` | `ztk_tkinter`, which runs Python's tkinter on ztk | The wheel of `tools/libztk/wheel.tcl` |
| `libztk/include/` | `tk.h`, the header of the Tk C API of libztk | `zig build libztk` |
| `windows/` | The manifest inside `ztk.exe`: screen scaling, long paths, UTF-8 | `zig build` for Windows |

## How it works

Follow a release to Homebrew. `homebrew/ztk.rb.in` is a formula with gaps such as `@VERSION@` and `@SHA_AARCH64_MACOS@`:

```sh
packaging/homebrew/tap.sh VERSION DIST TAP
```

`tap.sh` computes the SHA-256 of each archive in the folder DIST, fills the gaps, and writes `Formula/ztk.rb` into TAP, a checkout of the tap. `scoop/bucket.sh` and `winget/manifests.sh` do the same for their templates. The scripts only write files. They commit and push no change. [The release process](../docs/dev/release.md) has the steps that publish the result, and which of them a person does by hand.

`python/` works another way. Python reads the file `ztk_tkinter.pth` at each start. The file imports `_hook.py`, which calls `install` in `ztk_tkinter/__init__.py`. `install` adds a finder to the imports of Python. At the first import of `_tkinter`, the C module of tkinter, the finder loads the Tcl and Tk libraries of ztk, and then the stock module loads and gets those libraries. No file of the Python installation changes, and `ZTK_TKINTER=0` turns it off.

## Where to look

| To change | Open |
|---|---|
| The description or the install steps of a package | `homebrew/ztk.rb.in`, `scoop/ztk.json.in`, `winget/*.yaml.in`, `arch/ztk-git/PKGBUILD` |
| A platform that a package has | The template, and the line of its hash in the script beside it |
| How Python finds ztk | `python/ztk_tkinter/__init__.py` |
| The version of the wheel, and its files | `tools/libztk/wheel.tcl` |
| A function or a type of the Tk C API | `libztk/include/tk.h`, with `src/libztk_tk.zig` |

## What to watch out for

- **Change the template, `NAME.in`.** The finished file is in another repository, and the next release writes it again.
- **The names of the archives are a contract.** The scripts build the names, such as `ztk-VERSION-aarch64-macos.tar.gz`. A new name in `tools/release-build.tcl` breaks them.
- **`tk.h` has the version numbers of Tk 8.6.** `build.zig` replaces those lines for Tcl 9, and it stops the build when a line is missing or is there twice.
- **The Windows manifest has a copy.** `ztk bundle` writes the same settings for an app from `defaultManifest` in `src/peres.zig`. Change both.
- **`.SRCINFO` has the same fields as `PKGBUILD`.** Change both. No script of this repository writes `.SRCINFO`. On Arch Linux, `makepkg --printsrcinfo > .SRCINFO` writes it. That command is from the Arch documentation and was not run for this page.

## How to test it

| Part | Command |
|---|---|
| `libztk/` | `zig build libztk -Dtcl-api=8.6` and `zig build libztk`, then `tests/libztk.sh` |
| `python/` | `tests/ztk-tkinter.sh`, with the wheel. The top of the file has the arguments. |
| `homebrew/`, `scoop/`, `winget/` | Run the script on the archives of a release and an empty folder, and read the result. No test in `tests/` covers them. |
| `arch/` | No test of this repository builds the package. On Arch Linux, `makepkg` in `arch/ztk-git/` builds it. |

## Read more

- [Install](https://beetlebug.org/ztk/install/): what a person types for each platform.
- [Python tkinter](https://beetlebug.org/ztk/python-tkinter/).
- [The release process](../docs/dev/release.md).
- [The npm package](../docs/dev/npm.md). Its files are in `npm/`.
