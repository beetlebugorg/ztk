# Plan: a release promotes a tested build

## The problem

A test that runs in another place or at another time than the thing it
tests finds a bug late, and someone else finds it:

- The npm package of 1.0.0-beta.26 was not published. Its test runs only
  in `npm.yml`, after the tag. A change of `web/ztk.js` (4419368c) left two
  elements in the page after `destroy()`, and the tag had to move.
- The golden pictures of the aqua look can only be drawn on macOS. A change
  of the theme colors on Linux (f6529c26) broke them, and a Mac land found
  it hours later.
- A crash of the unit program on Windows hid 929 tests until a worker ran
  them there.

Each test existed. None of these needed a new check. Each needed the test
to run at the time and in the place of the change.

## The plan

**A daily release run.** Once a day, and on demand, the release workflow
runs in its dry-run form on the newest commit of `main`, on each platform:

- It builds each file of a release: the archives, the runtimes, the web
  files, and the npm package.
- It runs the tests of the files: the checks of the archives, the
  install of the runtimes with a key of the check, the npm tests in Node.js
  and in Chromium, and the unit tests of the platform.
- When each part passes, it keeps the files of the run, with their
  `SHA256SUMS`, and records the commit as green.

The Linux part runs on the runners of GitHub. The macOS and Windows parts
run on the hosts of the platform workers, on the same commit, so a break of
one platform shows within a day of its land. A run on demand
(`gh workflow run release.yml --ref main -f tag=main -f dry_run=true`)
gives a green commit at once, for example just before a release.

**A release is a choice.** To release, pick the newest green commit:

1. `tools/release-tag.tcl VERSION` tags that commit, as now, with the
   generated files of the bindings.
2. `release.yml` takes the files of the green run of that commit, checks
   them against its `SHA256SUMS`, and makes a draft release of them. The
   owner signs and publishes it (below); npm, the tap, and the bucket
   follow.

The release builds nothing and tests nothing, so nothing fails after the
tag but an upload. A tag never moves.

A run costs about 25 minutes of wall time and 300 minutes of runners. A
release today runs the build twice (the dry run by hand, then the build of
the tag); with this plan it runs once.

## What changes

- `release.yml`: a schedule (daily) runs the dry run on `main`, and keeps
  the files of a green run as artifacts for 2 days. A tag takes the files of
  its commit's green run in place of a new build.
- `npm.yml`: its build and its tests move into the dry run; it keeps only
  `npm publish` of the tarball of the green run. One test leaves the
  publish step; no test is added.
- The macOS and Windows hosts run the same dry run each day on the same
  commit (`tools/release-build.tcl` of their platform, and the unit tests),
  and report green or the failing lines.
- `docs/dev/release.md`: the steps become "pick a green commit, tag it",
  with a run on demand when the last green commit is too old.

## Secrets: only the signing key, and only on the owner's machine

The release stores no secret in CI.

- **npm**: `npm.yml` publishes through the trusted publishing of npm, with
  the OIDC token of the workflow and a provenance statement. The token
  `NPM_TOKEN` goes away.
- **Homebrew tap and Scoop bucket**: a workflow in the tap and in the bucket
  reads the newest release of ztk and ztcl and its `SHA256SUMS`, and writes
  the formula with the `GITHUB_TOKEN` of its own repository. The tap pulls;
  the release pushes nothing. `HOMEBREW_TAP_TOKEN` and `SCOOP_BUCKET_TOKEN`
  go away.
- **The manifest of the runtimes** of `ztk runtime` keeps its Ed25519
  signature, which a device checks offline with the public key in ztk. The
  key is never stored: the tag makes a draft release with the unsigned
  manifest and stops. The owner runs `tools/release-sign.tcl VERSION` on
  their own machine. It downloads the manifest of the draft, checks its
  hashes against `SHA256SUMS`, asks for the key (from a password manager or
  a hardware key), signs, uploads the signature, and publishes the draft.
  The publish of the draft starts the npm job. `ZTK_RUNTIME_SIGNING_KEY`
  goes away.

An agent can make each file of a release and the draft, and never signs or
publishes one. Sigstore attestations (keyless, through OIDC) would remove
the key too, but `ztk runtime` would need a Sigstore verifier and its trust
root on each device; the plan keeps the small offline check.

## Open points

- The generated files of the bindings are on the commit of the tag, not on
  `main`. The daily run generates them in the same way, so the files of the
  run and of the tag are the same; the release checks the hash.
- ztcl has the same release workflow and the same plan
  (`docs/dev/release-promote.md` of ztcl).

## The gate: the owner's signature

The signature of the owner is the one thing that lets a release out. The
trigger of each publish step is open, and each step checks the signature.

1. The owner runs `tools/release-sign.tcl VERSION` on their own machine. It
   downloads `SHA256SUMS` of the draft release, checks each file of the
   draft against it, asks for the Ed25519 key (from a password manager or a
   hardware key), and uploads `SHA256SUMS.sig`. `SHA256SUMS` names each
   file of the release, the manifest of the runtimes with it, so one
   signature covers the release. The manifest keeps its own signature too,
   which a device checks offline.
2. Each publish step checks `SHA256SUMS.sig` against the public key of the
   owner (the key of `src/bundle/runtimes.zig`, also committed in the tap),
   and each file against `SHA256SUMS`, and stops on a mismatch:
   - the publish of the draft release;
   - `npm publish` of the tarball;
   - the update of the Homebrew tap: a workflow of the tap repository,
     started by hand (`gh workflow run update.yml -R
     beetlebugorg/homebrew-tap -f repo=ztk -f tag=vVERSION`), with the
     `GITHUB_TOKEN` of the tap.

Anyone with access to a workflow can start a publish step, an agent too;
only a release that the owner signed goes out. A GitHub Environment with the
owner as the one required reviewer can also hold each publish job until the
owner approves it, as a second lock.
