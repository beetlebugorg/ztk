# Release process

ztk has no release yet. The first release needs a `build.zig` on `main`.

## Versions

| Tag | GitHub release | Homebrew tap |
|---|---|---|
| `vX.Y.Z` | Release | Updated |
| `vX.Y.Z-beta` | Prerelease | Updated |
| `vX.Y.Z-alpha` | Prerelease | Updated |

## Steps

1. Update `CHANGELOG.md`.
2. Set the version in `build.zig.zon` to the tag with no `v`. The workflow stops if the two differ.
3. Run `zig build test`.
4. Push a tag. `.github/workflows/release.yml` runs.

The workflow runs `tools/release-build.sh`. The script builds `ztk` for Linux (x86_64, aarch64), macOS (x86_64, aarch64), and Windows (x86_64). The workflow publishes the archives and `SHA256SUMS`, then writes `Formula/ztk.rb` in `beetlebugorg/homebrew-tap`.

Each archive has the program, `LICENSE`, `README.md`, and the license files of ztcl and of the bundled font.

## Symbol files

The script builds each program with its symbols, saves them, and strips the program of the archive with `llvm-strip`. The strip changes no byte of the code, so an address of a crash report fits the symbols. Each target of Linux and macOS has a second archive, `ztk-VERSION-TARGET.symbols.tar.gz` (about 140 KB), with `ztk.sym`: one line for each symbol with its address, its type, and its name. The archive of Windows has `ztk.pdb`.

To decode a crash report of macOS, or the text that `ztk` writes for a fatal signal, get the symbol archive of the version and the target of the program and run:

```sh
python3 -I tools/crash-decode.py ztk.sym < report.txt
```

Each ztk frame prints as a function and an offset. The file has no source lines. A crash report of macOS has no version of `ztk`: its UUID is the UUID of the program of one release (`dwarfdump --uuid ztk`).

## Backends in a release

The Linux archives are static musl programs. The Wayland backend links no library, so they have it. When the build has the `-Dbackends` option, the script selects `wayland,direct,headless` on Linux, `appkit,headless` on macOS (linked through the stubs of `src/sys/macos-stubs`), and `headless` on Windows. Review this choice before the first release that has a window backend.

## Debug data in a release

A Zig release build keeps debug sections, and these sections have the paths of the build machine. When the build has a `-Dstrip` option, the script passes `-Dstrip=true`. Add this option to `build.zig` before the first release.

## Secrets

`HOMEBREW_TAP_TOKEN` is a token with write access to `beetlebugorg/homebrew-tap`. Without the secret, the workflow prints a warning, the release stays, and the tap keeps its version.

`SCOOP_BUCKET_TOKEN` is a token with write access to `beetlebugorg/scoop-bucket`. The job "Scoop bucket" writes `bucket/ztk.json` there with `packaging/scoop/bucket.sh`. Without the secret, the workflow prints a warning, the release stays, and the bucket keeps its version. The repository `beetlebugorg/scoop-bucket` does not exist yet: a person makes it and adds the secret. Then `scoop bucket add beetlebugorg https://github.com/beetlebugorg/scoop-bucket` and `scoop install ztk` install the Windows program. `docs/install.md` gets these lines when the bucket has its first manifest.

## winget

The job "winget manifests" writes the three manifests of the release with `packaging/winget/manifests.sh` and keeps them as the artifact `winget-manifests` of the run. The package identifier is `beetlebugorg.ztk`, and the installer is the `.zip` of the release with `ztk.exe` as a portable program. No job sends the manifests: a pull request to `microsoft/winget-pkgs` comes from a fork of a GitHub account. A person does these steps for a release:

1. Download the artifact `winget-manifests` of the release run.
2. Run `winget validate --manifest manifests\b\beetlebugorg\ztk\VERSION` on Windows.
3. Copy the folder `manifests/b/beetlebugorg/ztk/VERSION` into a fork of `microsoft/winget-pkgs` and open a pull request.

After the first pull request merges, `winget install beetlebugorg.ztk` installs the program.

## Repository settings

The proposed description, website, and topics are in [`.github/repo.md`](../../.github/repo.md).
