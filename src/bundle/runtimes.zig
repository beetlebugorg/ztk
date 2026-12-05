//! The runtimes of `ztk bundle`, `ztk --ios`, and `ztk --android`: the
//! program of ztk for another target, in a cache of the user, downloaded
//! from the release of this version of ztk (`ztk runtime`, ztk#570).
//!
//! A runtime is one file for each target (`ztk`, `ztk.exe`, or
//! `libztk.so`, `targets`), or for `web` a folder: `ztk.wasm`, `ztk.js`,
//! `webgpu.js`, and `fonts/`, the web build of `ztk bundle --target web`
//! (ztk#1370). Its asset is a zip of the folder (`web.zip`). `bundle.zig` looks for it in this order: the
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
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");
const https = @import("../sys/https.zig");
const Io = std.Io;
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;

/// The version of this program: the runtimes of the same version only.
pub const version: []const u8 = build_options.version;

/// The folder of the releases.
const release_base = "https://github.com/beetlebugorg/ztk/releases/download";

/// The largest runtime and the largest manifest of a download.
const max_runtime: u64 = 256 << 20;
const max_manifest: u64 = 256 << 10;

/// A target of a runtime and the name of its file.
pub const Target = struct { name: []const u8, file: []const u8, kind: []const u8 };

pub const targets = [_]Target{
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
};

pub fn find(name: []const u8) ?Target {
    for (targets) |t| if (std.mem.eql(u8, t.name, name)) return t;
    return null;
}

/// The public key of the signature of the manifests, or null for a build
/// with no key.
pub fn publicKey() ?Ed25519.PublicKey {
    const hex = std.mem.trim(u8, build_options.runtime_key, " \t\r\n");
    if (hex.len != 64) return null;
    var bytes: [32]u8 = undefined;
    _ = std.fmt.hexToBytes(&bytes, hex) catch return null;
    return Ed25519.PublicKey.fromBytes(bytes) catch null;
}

/// The folder of the runtimes of this version in the cache of the user:
/// `~/Library/Caches/ztk/runtime/VERSION` on macOS,
/// `%LOCALAPPDATA%\ztk\runtime\VERSION` on Windows, and
/// `$XDG_CACHE_HOME/ztk/runtime/VERSION` (or `~/.cache/...`) elsewhere.
pub fn cacheDir(a: std.mem.Allocator, env: *const std.process.Environ.Map) ![]const u8 {
    const base = try cacheBase(a, env);
    return std.fs.path.join(a, &.{ base, version });
}

/// The folder of the runtimes of each version.
pub fn cacheBase(a: std.mem.Allocator, env: *const std.process.Environ.Map) ![]const u8 {
    if (builtin.os.tag == .windows) {
        const local = env.get("LOCALAPPDATA") orelse return error.NoCacheFolder;
        return std.fs.path.join(a, &.{ local, "ztk", "runtime" });
    }
    if (builtin.os.tag == .macos) {
        const home = env.get("HOME") orelse return error.NoCacheFolder;
        return std.fs.path.join(a, &.{ home, "Library", "Caches", "ztk", "runtime" });
    }
    if (env.get("XDG_CACHE_HOME")) |x| if (x.len > 0) return std.fs.path.join(a, &.{ x, "ztk", "runtime" });
    const home = env.get("HOME") orelse return error.NoCacheFolder;
    return std.fs.path.join(a, &.{ home, ".cache", "ztk", "runtime" });
}

/// The path of the runtime of `t` in the cache, installed or not.
pub fn cachedPath(a: std.mem.Allocator, env: *const std.process.Environ.Map, t: Target) ![]const u8 {
    return std.fs.path.join(a, &.{ try cacheDir(a, env), t.name, t.file });
}

/// A runtime of a target in the folder of another version of ztk in the
/// cache. An upgrade of ztk keeps the folders of the old version, so
/// `ztk runtime list` shows them and offers the update (ztk#823).
pub const Other = struct {
    version: []const u8,
    path: []const u8,
    /// The version is older than this program.
    older: bool,
};

/// The runtime of `t` of the newest other version in the cache, or null.
pub fn otherVersion(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, t: Target) !?Other {
    const base = cacheBase(a, env) catch return null;
    var dir = Io.Dir.cwd().openDir(io, base, .{ .iterate = true }) catch return null;
    defer dir.close(io);
    var best: ?Other = null;
    var it = dir.iterate();
    while (try it.next(io)) |v| {
        if (v.kind != .directory or std.mem.eql(u8, v.name, version)) continue;
        const p = try std.fs.path.join(a, &.{ base, v.name, t.name, t.file });
        if (!exists(io, p)) continue;
        if (best) |b| if (!newer(v.name, b.version)) continue;
        best = .{ .version = try a.dupe(u8, v.name), .path = p, .older = newer(version, v.name) };
    }
    return best;
}

/// True when version `x` is newer than `y`: by semantic version, or by
/// the text for a name that is not one.
pub fn newer(x: []const u8, y: []const u8) bool {
    const sx = std.SemanticVersion.parse(std.mem.trimStart(u8, x, "v")) catch return std.mem.order(u8, x, y) == .gt;
    const sy = std.SemanticVersion.parse(std.mem.trimStart(u8, y, "v")) catch return std.mem.order(u8, x, y) == .gt;
    return sx.order(sy) == .gt;
}

/// True when the file at `path` exists.
pub fn exists(io: Io, path: []const u8) bool {
    Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

/// The folder of the release of this version: `ZTK_RUNTIME_URL`, or the
/// release of the tag `vVERSION` on GitHub.
fn releaseUrl(a: std.mem.Allocator, env: *const std.process.Environ.Map) ![]const u8 {
    if (env.get("ZTK_RUNTIME_URL")) |u| if (u.len > 0) return std.mem.trimEnd(u8, u, "/");
    return std.fmt.allocPrint(a, "{s}/v{s}", .{ release_base, version });
}

fn schemeOf(url: []const u8) []const u8 {
    return if (std.ascii.startsWithIgnoreCase(url, "http://")) "http" else "https";
}

/// One runtime of a manifest.
pub const Entry = struct {
    target: []const u8,
    file: []const u8,
    asset: []const u8,
    size: u64,
    sha256: []const u8,
};

pub const Manifest = struct {
    version: []const u8,
    runtimes: []const Entry,

    pub fn entry(m: Manifest, target: []const u8) ?Entry {
        for (m.runtimes) |e| if (std.mem.eql(u8, e.target, target)) return e;
        return null;
    }
};

pub const Error = error{
    NoKey,
    BadSignature,
    BadManifest,
    WrongVersion,
    NoSuchRuntime,
    BadChecksum,
    NoCacheFolder,
} || https.Error;

/// Checks the signature `sig_hex` of the bytes `text`, and reads the
/// manifest in memory of `a`.
pub fn verify(a: std.mem.Allocator, key: Ed25519.PublicKey, text: []const u8, sig_hex: []const u8) Error!Manifest {
    const hex = std.mem.trim(u8, sig_hex, " \t\r\n");
    if (hex.len != 128) return error.BadSignature;
    var sig_bytes: [64]u8 = undefined;
    _ = std.fmt.hexToBytes(&sig_bytes, hex) catch return error.BadSignature;
    const sig = Ed25519.Signature.fromBytes(sig_bytes);
    sig.verify(text, key) catch return error.BadSignature;
    const m = std.json.parseFromSliceLeaky(Manifest, a, text, .{ .ignore_unknown_fields = true }) catch return error.BadManifest;
    if (!std.mem.eql(u8, m.version, version)) return error.WrongVersion;
    return m;
}

/// Downloads and checks the manifest of this version.
pub fn fetchManifest(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map) Error!Manifest {
    const key = publicKey() orelse return error.NoKey;
    const base = releaseUrl(a, env) catch return error.OutOfMemory;
    const scheme = schemeOf(base);
    const name = try std.fmt.allocPrint(a, "ztk-runtimes-{s}.json", .{version});
    const text = try https.get(io, a, try std.fmt.allocPrint(a, "{s}/{s}", .{ base, name }), scheme, max_manifest);
    const sig = try https.get(io, a, try std.fmt.allocPrint(a, "{s}/{s}.sig", .{ base, name }), scheme, 1024);
    return verify(a, key, text, sig);
}

/// Downloads the runtime of `e`, checks it, and writes it to `dest`
/// through a file next to it, so a stopped download leaves no file.
pub fn install(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, e: Entry, dest: []const u8) Error!void {
    const base = releaseUrl(a, env) catch return error.OutOfMemory;
    const gz = try https.get(io, a, try std.fmt.allocPrint(a, "{s}/{s}", .{ base, e.asset }), schemeOf(base), max_runtime);
    const bytes = gunzip(a, gz, e.size) catch return error.BadChecksum;
    var digest: [Sha256.digest_length]u8 = undefined;
    Sha256.hash(bytes, &digest, .{});
    const hex = std.fmt.bytesToHex(digest, .lower);
    if (!std.ascii.eqlIgnoreCase(&hex, e.sha256) or bytes.len != e.size) return error.BadChecksum;
    if (std.mem.endsWith(u8, e.file, ".zip")) return unpack(io, a, bytes, dest);
    const dir = std.fs.path.dirname(dest) orelse return error.NoCacheFolder;
    Io.Dir.cwd().createDirPath(io, dir) catch return error.NoCacheFolder;
    const part = try std.fmt.allocPrint(a, "{s}.part", .{dest});
    Io.Dir.cwd().writeFile(io, .{ .sub_path = part, .data = bytes, .flags = .{ .permissions = .executable_file } }) catch return error.NoCacheFolder;
    Io.Dir.rename(.cwd(), part, .cwd(), dest, io) catch return error.NoCacheFolder;
}

/// Writes the folder of a runtime from its zip `bytes`: the folder of
/// `dest`, through `FOLDER.part` next to it, so a stopped install leaves
/// no folder.
pub fn unpack(io: Io, a: std.mem.Allocator, bytes: []const u8, dest: []const u8) Error!void {
    const cwd = Io.Dir.cwd();
    const dir = std.fs.path.dirname(dest) orelse return error.NoCacheFolder;
    const part = try std.fmt.allocPrint(a, "{s}.part", .{dir});
    const zip_path = try std.fmt.allocPrint(a, "{s}.zip.part", .{dir});
    cwd.deleteTree(io, part) catch {};
    cwd.createDirPath(io, part) catch return error.NoCacheFolder;
    defer cwd.deleteFile(io, zip_path) catch {};
    cwd.writeFile(io, .{ .sub_path = zip_path, .data = bytes }) catch return error.NoCacheFolder;
    {
        var file = cwd.openFile(io, zip_path, .{}) catch return error.NoCacheFolder;
        defer file.close(io);
        var buf: [4096]u8 = undefined;
        var reader = file.reader(io, &buf);
        var out = cwd.openDir(io, part, .{}) catch return error.NoCacheFolder;
        defer out.close(io);
        std.zip.extract(out, &reader, .{}) catch {
            cwd.deleteTree(io, part) catch {};
            return error.BadChecksum;
        };
    }
    const rel = std.fs.path.basename(dest);
    if (!exists(io, try std.fs.path.join(a, &.{ part, rel }))) {
        cwd.deleteTree(io, part) catch {};
        return error.BadChecksum;
    }
    cwd.deleteTree(io, dir) catch return error.NoCacheFolder;
    Io.Dir.rename(.cwd(), part, .cwd(), dir, io) catch return error.NoCacheFolder;
}

/// The bytes of a gzip file, which must be `size` bytes.
fn gunzip(a: std.mem.Allocator, gz: []const u8, size: u64) ![]u8 {
    if (size > max_runtime) return error.TooLarge;
    var in: Io.Reader = .fixed(gz);
    const window = try a.alloc(u8, std.compress.flate.max_window_len);
    var dec = std.compress.flate.Decompress.init(&in, .gzip, window);
    const out = try a.alloc(u8, @intCast(size));
    try dec.reader.readSliceAll(out);
    // No byte after the file.
    var extra: [1]u8 = undefined;
    if (dec.reader.readSliceShort(&extra) catch 0 != 0) return error.TooLarge;
    return out;
}

/// How a missing runtime may download.
pub const Consent = enum {
    /// Ask on a terminal; with no terminal, name the commands.
    ask,
    /// `--yes`, or `ZTK_RUNTIME_DOWNLOAD=1`.
    yes,
};

/// The consent of `ZTK_RUNTIME_DOWNLOAD`, with `yes` from `--yes`.
pub fn consentOf(env: *const std.process.Environ.Map, yes: bool) Consent {
    if (yes) return .yes;
    if (env.get("ZTK_RUNTIME_DOWNLOAD")) |v| if (std.mem.eql(u8, v, "1") or std.ascii.eqlIgnoreCase(v, "yes")) return .yes;
    return .ask;
}

/// The runtime of `name` in the cache, downloaded first with the consent of
/// the user. Null when it stays missing: the reason is on `err`.
pub fn obtain(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, name: []const u8, consent: Consent, err: *Io.Writer) ?[]const u8 {
    const t = find(name) orelse return null;
    const dest = cachedPath(a, env, t) catch return null;
    if (exists(io, dest)) return dest;
    if (publicKey() == null) return null;
    const other = otherVersion(io, a, env, t) catch null;
    if (consent == .ask) {
        const tty = Io.File.stdin().isTty(io) catch false;
        if (!tty) {
            if (other) |o| {
                err.print("ztk: the runtime of {s} on this computer is for ztk {s}, and this is ztk {s}. Run `ztk runtime update`, or give --yes or ZTK_RUNTIME_DOWNLOAD=1 to download it.\n", .{ name, o.version, version }) catch {};
            } else {
                err.print("ztk: no runtime of {s} on this computer. Run `ztk runtime install {s}`, or give --yes or ZTK_RUNTIME_DOWNLOAD=1 to download it.\n", .{ name, name }) catch {};
            }
            return null;
        }
        // The question comes before any request to the network.
        if (other) |o| err.print("ztk: the runtime of {s} on this computer is for ztk {s}.\n", .{ name, o.version }) catch {};
        if (!ask(io, name, err)) return null;
    }
    const m = fetchManifest(io, a, env) catch |e| {
        err.print("ztk: no runtime of {s} on this computer, and the download failed: {s}.\n", .{ name, describe(e) }) catch {};
        return null;
    };
    const e = m.entry(name) orelse {
        err.print("ztk: the release of ztk {s} has no runtime of {s}.\n", .{ version, name }) catch {};
        return null;
    };
    err.print("ztk: downloading the runtime of {s} ({d:.1} MB)\n", .{ name, @as(f64, @floatFromInt(e.size)) / 1e6 }) catch {};
    err.flush() catch {};
    install(io, a, env, e, dest) catch |x| {
        err.print("ztk: the download of the runtime of {s} failed: {s}.\n", .{ name, describe(x) }) catch {};
        return null;
    };
    err.print("ztk: installed {s}\n", .{dest}) catch {};
    return dest;
}

/// Asks on the terminal before a download. True for y or yes.
fn ask(io: Io, name: []const u8, err: *Io.Writer) bool {
    err.print("ztk: the runtime of {s} for ztk {s} is not on this computer.\nDownload it from the release of ztk on GitHub? [y/N] ", .{ name, version }) catch {};
    err.flush() catch {};
    var buf: [64]u8 = undefined;
    var r = Io.File.stdin().readerStreaming(io, &buf);
    const line = r.interface.takeDelimiterExclusive('\n') catch return false;
    const answer = std.mem.trim(u8, line, " \t\r");
    return std.ascii.eqlIgnoreCase(answer, "y") or std.ascii.eqlIgnoreCase(answer, "yes");
}

/// The text of an error for a person.
pub fn describe(e: Error) []const u8 {
    return switch (e) {
        error.NoKey => "this build of ztk has no key for the signature of the runtimes",
        error.BadSignature => "the signature of the manifest of the runtimes does not check",
        error.BadManifest => "the manifest of the runtimes is not valid",
        error.WrongVersion => "the manifest of the runtimes is for another version of ztk",
        error.NoSuchRuntime => "the release has no such runtime",
        error.BadChecksum => "the SHA-256 of the runtime is not the one of the manifest",
        error.NoCacheFolder => "no folder for the cache of the user",
        error.NotHttps => "the URL is not https",
        error.Network => "no connection to the release",
        error.Status => "the release has no such file",
        error.TooLarge => "the file is too large",
        error.OutOfMemory => "out of memory",
    };
}

test "runtimes: a signed manifest checks, and a changed one does not" {
    const a = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const kp = Ed25519.KeyPair.generateDeterministic(@as([32]u8, @splat(7))) catch unreachable;
    const text = try std.fmt.allocPrint(arena.allocator(), "{{\"version\":\"{s}\",\"runtimes\":[{{\"target\":\"aarch64-ios-simulator\",\"file\":\"ztk\",\"asset\":\"a.gz\",\"size\":3,\"sha256\":\"00\"}}]}}", .{version});
    const sig = try kp.sign(text, null);
    const hex = std.fmt.bytesToHex(sig.toBytes(), .lower);
    const m = try verify(arena.allocator(), kp.public_key, text, &hex);
    try std.testing.expectEqualStrings("a.gz", m.entry("aarch64-ios-simulator").?.asset);
    try std.testing.expect(m.entry("x86_64-linux") == null);
    // One byte changed: the signature fails.
    const bad = try arena.allocator().dupe(u8, text);
    bad[bad.len - 3] = '1';
    try std.testing.expectError(error.BadSignature, verify(arena.allocator(), kp.public_key, bad, &hex));
    // Another version, signed: refused.
    const other = "{\"version\":\"0.0.1\",\"runtimes\":[]}";
    const sig2 = std.fmt.bytesToHex((try kp.sign(other, null)).toBytes(), .lower);
    try std.testing.expectError(error.WrongVersion, verify(arena.allocator(), kp.public_key, other, &sig2));
}

test "runtimes: the zip of the web runtime replaces its folder (ztk#1370)" {
    const io = std.testing.io;
    const zipwrite = @import("ztcl").zipwrite;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", a);
    try std.testing.expectEqualStrings("ztk.wasm", find("web").?.file);
    // A folder of an earlier install goes.
    try tmp.dir.createDirPath(io, "web");
    try tmp.dir.writeFile(io, .{ .sub_path = "web/old.txt", .data = "x" });
    const zip = try zipwrite.write(a, &.{ .{ .name = "ztk.wasm", .data = "\x00asm" }, .{ .name = "ztk.js", .data = "js" }, .{ .name = "fonts/a.ttf", .data = "font" } }, true);
    const dest = try std.fs.path.join(a, &.{ root, "web", "ztk.wasm" });
    try unpack(io, a, zip, dest);
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("\x00asm", try tmp.dir.readFile(io, "web/ztk.wasm", &buf));
    try std.testing.expectEqualStrings("js", try tmp.dir.readFile(io, "web/ztk.js", &buf));
    try std.testing.expectEqualStrings("font", try tmp.dir.readFile(io, "web/fonts/a.ttf", &buf));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(io, "web/old.txt", .{}));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(io, "web.part", .{}));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(io, "web.zip.part", .{}));
    // A zip with no ztk.wasm is an error, and the installed folder stays.
    const bad = try zipwrite.write(a, &.{.{ .name = "x.txt", .data = "x" }}, true);
    try std.testing.expectError(error.BadChecksum, unpack(io, a, bad, dest));
    try std.testing.expectEqualStrings("\x00asm", try tmp.dir.readFile(io, "web/ztk.wasm", &buf));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(io, "web.part", .{}));
}
