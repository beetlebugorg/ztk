//! The runtimes of `ztk bundle`, `ztk --ios`, and `ztk --android`: the
//! program of ztk for another target, in a cache of the user, downloaded
//! from the release of this version of ztk (`ztk runtime`, ztk#570).
//!
//! A runtime is one file for each target (`ztk`, `ztk.exe`, or
//! `libztk.so`, `targets`), or for `web` a folder: `ztk.wasm`, `ztk.js`,
//! `webgpu.js`, and `fonts/`, the web build of `ztk bundle --target web`
//! (ztk#1370). Its asset is a zip of the folder (`web.zip`). The kit of
//! libztk of `ztk sdk` (`sdk-TARGET`) is a folder too, in `sdk.zip`. `bundle.zig` looks for it in this order: the
//! file of `--runner`, `lib/ztk/runtime/TARGET/` next to the program (a
//! build of `zig build runtimes`, or a package), the cache of the user
//! (`cacheDir`), and this program for the target of this computer.
//!
//! The release of each version has a manifest, `ztk-runtimes-VERSION.json`,
//! with the version and, for each target, the name of its file, the name of
//! its asset (the file in gzip), its size, and the SHA-256 of the file.
//! `ztk-runtimes-VERSION.json.sig` is the Ed25519 signature of the bytes of
//! the manifest, in hex. The public key is in the program (`public_key`,
//! the build option `runtime_key`), so a runtime installs only when the
//! signature checks, the version of the manifest is the version of this
//! program, and the SHA-256 of the file is the one of the manifest. A build
//! with no key installs no runtime.
//!
//! A download needs the consent of the user: `ztk runtime install`, the
//! answer y to the question on a terminal, `--yes`, or the environment
//! variable `ZTK_RUNTIME_DOWNLOAD=1` (`Consent`). With none, the message
//! names the commands, and no download starts. `ZTK_RUNTIME_URL` gives
//! another folder of the release, such as a mirror or a local server for
//! the tests; the signature still checks.
//!
//! A build of a version with no release, such as a build from source of
//! main, finds no manifest of its version. For the runtime `web` it then
//! takes the newest release with the same major and minor version from
//! the list of the releases on GitHub, with a note of one line
//! (ztk#1418). The runtime goes into the folder of that version in the
//! cache, and the file `web.from` in the folder of this version names
//! it, so the next run finds it with no request to the network.
//! `ztk runtime install web` puts the runtime of this version first.
//!
//! The code is the one of ztcl (src/cli/release.zig, ztcl#2066): the
//! generic `Release` gets the name, the repository, the version, the key,
//! and the targets of ztk, and this file gives its declarations their old
//! names (ztk#1866).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const build_options = @import("build_options");
const release = @import("ztcl").release;

const target_list = [_]release.Target{
    .{ .name = "x86_64-linux", .file = "ztk", .kind = "Linux" },
    .{ .name = "aarch64-linux", .file = "ztk", .kind = "Linux" },
    .{ .name = "x86_64-macos", .file = "ztk", .kind = "macOS" },
    .{ .name = "aarch64-macos", .file = "ztk", .kind = "macOS" },
    .{ .name = "x86_64-windows", .file = "ztk.exe", .kind = "Windows" },
    .{ .name = "aarch64-ios", .file = "ztk", .kind = "iOS" },
    .{ .name = "aarch64-ios-simulator", .file = "ztk", .kind = "iOS Simulator" },
    .{ .name = "x86_64-ios-simulator", .file = "ztk", .kind = "iOS Simulator" },
    .{ .name = "aarch64-linux-android", .file = "libztk.so", .kind = "Android" },
    .{ .name = "x86_64-linux-android", .file = "libztk.so", .kind = "Android" },
    .{ .name = "web", .file = "ztk.wasm", .kind = "Web" },
    .{ .name = "pi-zero2", .file = "ztk.img", .kind = "Raspberry Pi" },
    // The kits of libztk for C, Go, and Rust (`ztk sdk`): a zip of the
    // folder of tools/libztk-kit.tcl, as web.
    .{ .name = "sdk-x86_64-linux", .file = "ztk.pc", .kind = "SDK Linux" },
    .{ .name = "sdk-aarch64-linux", .file = "ztk.pc", .kind = "SDK Linux" },
    .{ .name = "sdk-x86_64-macos", .file = "ztk.pc", .kind = "SDK macOS" },
    .{ .name = "sdk-aarch64-macos", .file = "ztk.pc", .kind = "SDK macOS" },
    .{ .name = "sdk-x86_64-windows", .file = "ztk.pc", .kind = "SDK Windows" },
};

const R = release.Release(.{
    .name = "ztk",
    .repo = "beetlebugorg/ztk",
    .version = build_options.version,
    // Release trims the key.
    .key_hex = build_options.runtime_key,
    .targets = &target_list,
    // Only the web build may come from the release of another version:
    // it runs in a browser and not as a program of this computer.
    .fall_back = &.{"web"},
});

pub const Target = release.Target;
pub const targets = target_list;
pub const version = R.version;
pub const find = R.find;
pub const publicKey = R.publicKey;
pub const cacheDir = R.cacheDir;
pub const cacheBase = R.cacheBase;
pub const cachedPath = R.cachedPath;
pub const Other = R.Other;
pub const otherVersion = R.otherVersion;
pub const newer = R.newer;
pub const exists = R.exists;
pub const Source = R.Source;
pub const sourceOf = R.sourceOf;
pub const Entry = R.Entry;
pub const Manifest = R.Manifest;
pub const Error = R.Error;
pub const verify = R.verify;
pub const fetchManifest = R.fetchManifest;
pub const install = R.install;
pub const unpack = R.unpack;
pub const Consent = R.Consent;
pub const consentOf = R.consentOf;
pub const obtain = R.obtain;
pub const fromName = R.fromName;
pub const describe = R.describe;
