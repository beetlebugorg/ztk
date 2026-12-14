# Release process

ztk has no release yet. The first release needs a `build.zig` on `main`.

## Versions

| Tag | GitHub release | Homebrew tap |
|---|---|---|
| `vX.Y.Z` | Release, marked as the latest | Updated |
| `vX.Y.Z-beta` | Release, marked as the latest | Updated |
| `vX.Y.Z-alpha` | Release, marked as the latest | Updated |

## Steps

1. Run `tclsh tools/changelog.tcl --release VERSION` to copy the entries of `changes/` into `CHANGELOG.md` and move their files into `changes/VERSION/`, then name the section and give it a summary.
2. Set the version in `build.zig.zon` to the tag with no `v`. The workflow stops if the two differ. Set the version of the facts line of `docs/site/index.html` too: the main check (`tools/check-repo.tcl`) fails when it differs from `build.zig.zon`.
3. Run `zig build test`.
4. Land the release commit, then run a dry run on main: `gh workflow run release.yml --ref main -f tag=main -f dry_run=true`. It builds and checks each archive and each runtime, and publishes nothing. Tag only when it passes. The release of ztcl 1.0.0-beta.19 stopped twice on checks that only the release workflow runs.
5. Run `tclsh tools/release-tag.tcl VERSION` in a clean checkout of main. The commit of the tag is on top of main and adds the files of the bindings that api-gen writes, which are not in git on main (ztk#2327): `go get` and a Cargo dependency on git read the tree of the tag. The tool pushes the tag `vVERSION`, and `.github/workflows/release.yml` runs.
6. The tool also pushes the tag of the Go module on the same commit, `bindings/go/vVERSION`. With it, `go get github.com/beetlebugorg/ztk/bindings/go@vVERSION` gives that release, and not a pseudo-version of a commit. The `go.mod` in the root of the repository keeps the go command from a download of the whole repository (its comment has the reason).
7. When the releases of ztk and ztcl are published, set `ZTK_VERSION` and `ZTCL_VERSION` of `.github/workflows/docs.yml` to them, in a land of its own. The Docs run of a land downloads those releases, so the change cannot go in before they exist.

The workflow runs `tclsh tools/release-build.tcl`. The script builds `ztk` for Linux (x86_64, aarch64), macOS (x86_64, aarch64), and Windows (x86_64). The workflow publishes the archives and `SHA256SUMS`, then writes `Formula/ztk.rb` in `beetlebugorg/homebrew-tap`.

The jobs run at the same time: the tests, one job for each target of the program (`tclsh tools/release-build.tcl VERSION dist TARGET`), one job for each runtime of `ztk runtime`, the runtimes of iOS on macOS, and one job for each kit of libztk (`tclsh tools/libztk-kit.tcl VERSION TARGET kit -runtime rt`). A kit is an archive of the release, `libztk-VERSION-TARGET.tar.gz` (`.zip` for Windows), and also the runtime `sdk-TARGET` of `ztk sdk install`. A check of the Linux program reads its archive. The job Release needs each of them, so a failure in one stops the release, and it checks that it has the five archives. Only the job Release can write to the repository.

A dry run builds and checks each archive and each runtime, signs the runtimes with a key of the check (`tclsh tools/runtimes-check.tcl`), and makes no release. Start it by hand with the tag of a release:

```sh
gh workflow run release.yml -f tag=v1.0.0-beta.5 -f dry_run=true
```

A dry run can also take a branch in place of a tag (`-f tag=BRANCH`). The version of its files is then the version of `build.zig.zon`. The scripts of the run are the ones of the tag or of the branch, so a dry run on an older tag runs the older scripts. A run by hand from a branch never publishes.

Each archive has the program, `LICENSE`, `README.md`, and the license files of ztcl and of the bundled font.

## Symbol files

The script builds each program with its symbols, saves them, and strips the program of the archive with `llvm-strip`. The strip changes no byte of the code, so an address of a crash report fits the symbols. Each target of Linux and macOS has a second archive, `ztk-VERSION-TARGET.symbols.tar.gz` (about 140 KB), with `ztk.sym`: one line for each symbol with its address, its type, and its name. The archive of Windows has `ztk.pdb`.

To decode a crash report of macOS, or the text that `ztk` writes for a fatal signal, get the symbol archive of the version and the target of the program and run:

```sh
tclsh tools/crash-decode.tcl ztk.sym < report.txt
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
