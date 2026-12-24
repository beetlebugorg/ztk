# Release process

ztk has no release yet. The first release needs a `build.zig` on `main`.

## Versions

| Tag | GitHub release | Homebrew tap |
|---|---|---|
| `vX.Y.Z` | Draft, then the latest release after the owner signs it | Updated by the owner |
| `vX.Y.Z-beta` | Draft, then the latest release after the owner signs it | Updated by the owner |
| `vX.Y.Z-alpha` | Draft, then the latest release after the owner signs it | Updated by the owner |

## Steps

1. Run `tclsh tools/changelog.tcl --release VERSION` to copy the entries of `changes/` into `CHANGELOG.md` and move their files into `changes/VERSION/`. It names the section `## vVERSION (DATE)`, with the date in UTC, and leaves an empty section `## Unreleased` above it, which the docs site needs. Then give the new section a summary.
2. Set the version in `build.zig.zon` to the tag with no `v`. The workflow stops if the two differ. Set the version of the facts line of `docs/site/index.html` too: the main check (`tools/check-repo.tcl`) fails when it differs from `build.zig.zon`.
3. Run `zig build test`.
4. Land the release commit, then run a dry run on main: `gh workflow run release.yml --ref main -f tag=main -f dry_run=true`. It builds and checks each archive and each runtime, and publishes nothing. Tag only when it passes. The release of ztcl 1.0.0-beta.19 stopped twice on checks that only the release workflow runs.
5. Run `tclsh tools/release-tag.tcl VERSION` in a clean checkout of main. The commit of the tag is on top of main and adds the files of the bindings that api-gen writes, which are not in git on main (ztk#2327): `go get` and a Cargo dependency on git read the tree of the tag. The tool pushes the tag `vVERSION`, and `.github/workflows/release.yml` runs and makes a draft release. Clean up the milestone of VERSION at once: move each open issue to the next version, and close the milestone (`gh api -X PATCH repos/{owner}/{repo}/milestones/N --raw-field state=closed`). The lander names the oldest open milestone in "ships in", so a milestone that stays open gives wrong versions.
6. The tool also pushes the tag of the Go module on the same commit, `bindings/go/vVERSION`. With it, `go get github.com/beetlebugorg/ztk/bindings/go@vVERSION` gives that release, and not a pseudo-version of a commit. The `go.mod` in the root of the repository keeps the go command from a download of the whole repository (its comment has the reason).
7. When the draft is complete, the owner signs and publishes it on their own machine, with `tclsh tools/release-sign.tcl VERSION` ([The gate](#the-gate-the-signature-of-the-owner)).
8. The owner starts the update of the Homebrew tap: `gh workflow run update.yml -R beetlebugorg/homebrew-tap -f repo=ztk -f tag=vVERSION`.
9. When the releases of ztk and ztcl are published, set `ZTK_VERSION` and `ZTCL_VERSION` of `.github/workflows/docs.yml` to them, in a land of its own. The Docs run of a land downloads those releases, so the change cannot go in before they exist. In the same land, set each version of `docs/download.md` to the new `ZTK_VERSION`: its first line, its links, and its commands. The check of the site (`tools/site-check.tcl`) fails when the page names another version, and the site does not deploy until the check passes.

The workflow runs `tclsh tools/release-build.tcl`. The script builds `ztk` for Linux (x86_64, aarch64), macOS (x86_64, aarch64), and Windows (x86_64). The workflow makes a draft release of the archives and `SHA256SUMS`. It holds no signing key and no token for another repository.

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

## The gate: the signature of the owner

The Ed25519 signature of `SHA256SUMS` by the owner is the one thing that lets a release out. `SHA256SUMS` names each file of the release, the manifest of the runtimes with it, so one signature covers the release. The public key is `src/bundle/runtime-key.txt`, the key of `src/bundle/runtimes.zig`. The tap has a copy in `keys/release.pub`. The secret key is stored nowhere but with the owner.

1. The tag runs `release.yml`, which makes a draft release. The manifest `ztk-runtimes-VERSION.json` has no signature yet.
2. The owner runs `tclsh tools/release-sign.tcl VERSION` (`--key-cmd CMD` reads the key from the output of a command, such as a password manager; with no option it asks on the terminal with the echo off). The tool downloads the draft, checks each file against `SHA256SUMS`, signs `SHA256SUMS` and the manifest with `tools/runtime-sign.zig` (the key goes to it on its standard input and is never written to a file), checks the new signature against the public key, uploads `SHA256SUMS.sig` and `ztk-runtimes-VERSION.json.sig`, and publishes the draft as the latest release. `--dry` does everything but the upload and the publish.
3. The publish starts `npm.yml` (`release: published`). It runs `tools/release-verify.zig` on the files of the release before it builds the package and before `npm stage publish`, and stops on a bad signature, a changed file, or a file that `SHA256SUMS` does not name. `gh workflow run npm.yml --ref main -f tag=vVERSION` publishes a release again.
4. The owner starts `update.yml` of `beetlebugorg/homebrew-tap` (step 8 above). It checks the signature with the key of the tap, then writes `Formula/ztk.rb` with the `GITHUB_TOKEN` of the tap.

Any person with access to a workflow can start a publish step, an agent too: only a release that the owner signed goes out. `tests/release-gate.sh` tests the signer, the verifier, and `tools/release-sign.tcl` with a fake `gh`.

The key of the verifier in a workflow is the file of the tag, so the repository protects it with its own write rules. The tap keeps its own copy, in a repository of its own.

## Secrets

Only the owner's signing key matters, and CI holds none. The settings `ZTK_RUNTIME_SIGNING_KEY`, `HOMEBREW_TAP_TOKEN`, and `SCOOP_BUCKET_TOKEN` are no longer used and can be removed from the repository. `NPM_TOKEN` is used only when it is set: npm trusted publishing (OIDC) needs no token.

## Scoop

No job writes the Scoop bucket (`beetlebugorg/scoop-bucket`). It follows the model of the tap: a workflow of the bucket reads the signed release and writes `bucket/ztk.json` with `packaging/scoop/bucket.sh` and its own `GITHUB_TOKEN`. The repository does not exist yet.

## winget

The job "winget manifests" writes the three manifests of the release with `packaging/winget/manifests.sh` and keeps them as the artifact `winget-manifests` of the run. The package identifier is `beetlebugorg.ztk`, and the installer is the `.zip` of the release with `ztk.exe` as a portable program. No job sends the manifests: a pull request to `microsoft/winget-pkgs` comes from a fork of a GitHub account. A person does these steps for a release:

1. Download the artifact `winget-manifests` of the release run.
2. Run `winget validate --manifest manifests\b\beetlebugorg\ztk\VERSION` on Windows.
3. Copy the folder `manifests/b/beetlebugorg/ztk/VERSION` into a fork of `microsoft/winget-pkgs` and open a pull request.

After the first pull request merges, `winget install beetlebugorg.ztk` installs the program.

## Repository settings

The proposed description, website, and topics are in [`.github/repo.md`](../../.github/repo.md).
