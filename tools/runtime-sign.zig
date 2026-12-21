//! The key and the signed manifest of the runtimes of a release
//! (src/bundle/runtimes.zig).
//!
//!   zig run tools/runtime-sign.zig -- keygen
//!       prints a new secret key (the seed, 64 hex digits) and its public
//!       key. The secret key goes into the secret ZTK_RUNTIME_SIGNING_KEY
//!       of the repository and nowhere else; the public key goes into
//!       src/bundle/runtime-key.txt.
//!   zig run tools/runtime-sign.zig -- sign VERSION RUNTIMES DIST
//!       reads RUNTIMES/TARGET/FILE for each runtime, and the asset
//!       DIST/ztk-runtime-VERSION-TARGET.gz of each one (gzip of the file),
//!       writes DIST/ztk-runtimes-VERSION.json with the size and the SHA-256
//!       of each file, and DIST/ztk-runtimes-VERSION.json.sig, the Ed25519
//!       signature of the manifest in hex, with the secret key of the
//!       environment variable ZTK_RUNTIME_SIGNING_KEY.
//!   zig run tools/runtime-sign.zig -- sign-package VERSION PACKAGES DIST
//!       the same for a release of a package of `ztk get`
//!       (src/bundle/packages.zig): PACKAGES/TARGET/package.zip for each
//!       desktop target, the zip of the folder of the package with its
//!       file package.json.
//!
//! The list of the targets is the one of runtimes.zig; a target with no
//! file in RUNTIMES is not in the manifest.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;

const targets = [_][2][]const u8{
    .{ "x86_64-linux", "ztk" },                .{ "aarch64-linux", "ztk" },
    .{ "x86_64-macos", "ztk" },                .{ "aarch64-macos", "ztk" },
    .{ "x86_64-windows", "ztk.exe" },          .{ "aarch64-ios", "ztk" },
    .{ "aarch64-ios-simulator", "ztk" },       .{ "x86_64-ios-simulator", "ztk" },
    .{ "aarch64-linux-android", "libztk.so" }, .{ "x86_64-linux-android", "libztk.so" },
    // The folder of the web build, in one zip (`tools/release-runtimes.tcl pack`).
    .{ "web", "web.zip" },
    // The kernel of the Raspberry Pi Zero 2 W (`ztk bundle --target pi-zero2`).
    .{ "pi-zero2", "ztk.img" },
    // The kits of libztk of `ztk sdk`, each one a zip of its folder.
                        .{ "sdk-x86_64-linux", "sdk.zip" },
    .{ "sdk-aarch64-linux", "sdk.zip" },       .{ "sdk-x86_64-macos", "sdk.zip" },
    .{ "sdk-aarch64-macos", "sdk.zip" },       .{ "sdk-x86_64-windows", "sdk.zip" },
};

/// The targets of a package of `ztk get` (src/bundle/packages.zig).
const package_targets = [_][2][]const u8{
    .{ "x86_64-linux", "package.zip" },   .{ "aarch64-linux", "package.zip" },
    .{ "x86_64-macos", "package.zip" },   .{ "aarch64-macos", "package.zip" },
    .{ "x86_64-windows", "package.zip" },
};

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    var out_buf: [4096]u8 = undefined;
    var out_w = Io.File.stdout().writer(io, &out_buf);
    const out = &out_w.interface;
    defer out.flush() catch {};
    if (args.len == 2 and std.mem.eql(u8, args[1], "keygen")) {
        const kp = Ed25519.KeyPair.generate(io);
        const seed = std.fmt.bytesToHex(kp.secret_key.seed(), .lower);
        const public = std.fmt.bytesToHex(kp.public_key.toBytes(), .lower);
        try out.print("secret key (ZTK_RUNTIME_SIGNING_KEY): {s}\npublic key (src/bundle/runtime-key.txt): {s}\n", .{ seed, public });
        return;
    }
    const package = args.len == 5 and std.mem.eql(u8, args[1], "sign-package");
    if (args.len != 5 or !(package or std.mem.eql(u8, args[1], "sign"))) {
        try out.writeAll("usage: runtime-sign keygen\n       runtime-sign sign VERSION RUNTIMES DIST\n       runtime-sign sign-package VERSION PACKAGES DIST\n");
        try out.flush();
        std.process.exit(2);
    }
    const version = args[2];
    const rt_dir = args[3];
    const dist = args[4];
    const secret_hex = std.mem.trim(u8, init.environ_map.get("ZTK_RUNTIME_SIGNING_KEY") orelse {
        try out.writeAll("runtime-sign: no ZTK_RUNTIME_SIGNING_KEY\n");
        std.process.exit(1);
    }, " \t\r\n");
    var seed: [Ed25519.KeyPair.seed_length]u8 = undefined;
    if (secret_hex.len != 2 * seed.len) return error.BadKey;
    _ = try std.fmt.hexToBytes(&seed, secret_hex);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);

    var json: Io.Writer.Allocating = .init(a);
    const w = &json.writer;
    try w.print("{{\"version\":\"{s}\",\"runtimes\":[", .{version});
    var n: usize = 0;
    for (if (package) &package_targets else &targets) |t| {
        const path = try std.fs.path.join(a, &.{ rt_dir, t[0], t[1] });
        const bytes = Io.Dir.cwd().readFileAlloc(io, path, a, .limited(256 << 20)) catch continue;
        const asset = try std.fmt.allocPrint(a, "ztk-runtime-{s}-{s}.gz", .{ version, t[0] });
        Io.Dir.cwd().access(io, try std.fs.path.join(a, &.{ dist, asset }), .{}) catch {
            try out.print("runtime-sign: {s} has no asset {s} in {s}\n", .{ t[0], asset, dist });
            std.process.exit(1);
        };
        var digest: [Sha256.digest_length]u8 = undefined;
        Sha256.hash(bytes, &digest, .{});
        if (n > 0) try w.writeAll(",");
        try w.print("\n{{\"target\":\"{s}\",\"file\":\"{s}\",\"asset\":\"{s}\",\"size\":{d},\"sha256\":\"{s}\"}}", .{ t[0], t[1], asset, bytes.len, std.fmt.bytesToHex(digest, .lower) });
        n += 1;
    }
    try w.writeAll("\n]}\n");
    const text = json.written();
    const sig = try kp.sign(text, null);
    const name = try std.fmt.allocPrint(a, "ztk-runtimes-{s}.json", .{version});
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ dist, name }), .data = text });
    const sig_hex = std.fmt.bytesToHex(sig.toBytes(), .lower);
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ dist, try std.fmt.allocPrint(a, "{s}.sig", .{name}) }), .data = &sig_hex });
    try out.print("runtime-sign: {s} with {d} runtimes, key {s}\n", .{ name, n, std.fmt.bytesToHex(kp.public_key.toBytes(), .lower) });
}
