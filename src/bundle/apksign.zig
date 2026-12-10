//! The APK Signature Scheme v2 for `ztk bundle -o Name.apk` (ztk#438),
//! from the published scheme of Android, with the key code of
//! `pesign.zig`. Android 7.0 and later check it at the install. The
//! APKs of ztk need Android 10, so they have no v1 (JAR) signature.
//!
//! `sign` puts the APK Signing Block between the last entry of the zip
//! and the central directory:
//!
//!   u64 size, then (u64 length, u32 ID, value) for each pair,
//!   then u64 size again, then the magic "APK Sig Block 42".
//!
//! The one pair has the ID 0x7109871a (v2). Its value is a list of one
//! signer. The signer has the signed data (the digest, the certificate,
//! and no attributes), the signature of the signed data, and the public
//! key (SubjectPublicKeyInfo). Each list and each item has a u32 length
//! in front, little endian.
//!
//! The digest covers three parts of the file: the entries, the central
//! directory, and the end record. The offset of the central directory in
//! the end record counts as the offset of the signing block: the
//! same number before the block goes in. Each part is cut into
//! chunks of 1 MiB. The digest of a chunk is SHA-256 of 0xa5, the u32
//! size of the chunk, and the chunk. The digest of the APK is SHA-256
//! of 0x5a, the u32 count of chunks, and the digests of the chunks.
//!
//! The algorithm is ECDSA with SHA-256 (0x0201) for a P-256 or a P-384
//! key, and RSASSA-PKCS1-v1_5 with SHA-256 (0x0103) for an RSA key.
//!
//! The debug key: `debugPem` makes a P-256 key and a self-signed
//! certificate (CN=ztk Android Debug, from 2026 to 2056) as one PEM text.
//! Android does not check the dates of an APK certificate.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Allocator = std.mem.Allocator;
const Sha256 = std.crypto.hash.sha2.Sha256;
const P256 = std.crypto.sign.ecdsa.Ecdsa(std.crypto.ecc.P256, Sha256);
const pesign = @import("../pesign.zig");
const zipw = @import("zipw.zig");

pub const v2_id: u32 = 0x7109871a;
pub const magic = "APK Sig Block 42";
const chunk_len = 1 << 20;

pub const Error = error{ BadApk, BadSignature } || pesign.Error;

fn le32(v: u32) [4]u8 {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .little);
    return b;
}

fn le64(v: u64) [8]u8 {
    var b: [8]u8 = undefined;
    std.mem.writeInt(u64, &b, v, .little);
    return b;
}

/// `parts` joined, with the u32 length of the join in front.
fn lp(a: Allocator, parts: []const []const u8) ![]u8 {
    var n: usize = 0;
    for (parts) |p| n += p.len;
    const out = try a.alloc(u8, 4 + n);
    @memcpy(out[0..4], &le32(@intCast(n)));
    var at: usize = 4;
    for (parts) |p| {
        @memcpy(out[at..][0..p.len], p);
        at += p.len;
    }
    return out;
}

/// The digest of the APK of the three parts.
pub fn digest(parts: []const []const u8) [32]u8 {
    var count: u32 = 0;
    for (parts) |p| count += @intCast((p.len + chunk_len - 1) / chunk_len);
    var top = Sha256.init(.{});
    top.update(&.{0x5a});
    top.update(&le32(count));
    for (parts) |p| {
        var at: usize = 0;
        while (at < p.len) : (at += chunk_len) {
            const c = p[at..@min(p.len, at + chunk_len)];
            var h = Sha256.init(.{});
            h.update(&.{0xa5});
            h.update(&le32(@intCast(c.len)));
            h.update(c);
            top.update(&h.finalResult());
        }
    }
    return top.finalResult();
}

/// The SubjectPublicKeyInfo of a certificate: the seventh element of the
/// TBSCertificate, or the sixth with no version.
fn spkiOf(cert: []const u8) error{BadDer}![]const u8 {
    var top: pesign.Reader = .{ .b = cert };
    var c: pesign.Reader = .{ .b = (try top.expect(0x30)).value };
    var tbs: pesign.Reader = .{ .b = (try c.expect(0x30)).value };
    var first = try tbs.next();
    if (first.tag == 0xA0) first = try tbs.next(); // the version, then the serial
    for (0..4) |_| _ = try tbs.next(); // the algorithm, the issuer, the dates, the subject
    return (try tbs.expect(0x30)).all;
}

/// The public key in a SubjectPublicKeyInfo: the bytes of its BIT
/// STRING (a point of the curve) or the modulus of an RSA key.
fn keyOfSpki(spki: []const u8) error{BadDer}![]const u8 {
    var top: pesign.Reader = .{ .b = spki };
    var s: pesign.Reader = .{ .b = (try top.expect(0x30)).value };
    const alg = try s.expect(0x30);
    const bits = (try s.expect(0x03)).value;
    if (bits.len < 1) return error.BadDer;
    var ar: pesign.Reader = .{ .b = alg.value };
    const oid = (try ar.expect(0x06)).value;
    const rsa_oid = [_]u8{ 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01 };
    if (!std.mem.eql(u8, oid, &rsa_oid)) return bits[1..];
    var kr: pesign.Reader = .{ .b = bits[1..] };
    var rk: pesign.Reader = .{ .b = (try kr.expect(0x30)).value };
    var n = (try rk.expect(0x02)).value;
    while (n.len > 1 and n[0] == 0) n = n[1..];
    return n;
}

/// The APK of `z` with a v2 signature by the key of the PEM text
/// `key_pem` and the first certificate of `cert_pem`.
pub fn sign(a: Allocator, z: zipw.Zip, cert_pem: []const u8, key_pem: []const u8) Error![]u8 {
    var arena_state = std.heap.ArenaAllocator.init(a);
    defer arena_state.deinit();
    const ar = arena_state.allocator();
    const key = try pesign.parseKey(ar, key_pem);
    var cert: ?[]const u8 = null;
    for (try pesign.pemBlocks(ar, cert_pem)) |b| {
        if (std.mem.eql(u8, b.label, "CERTIFICATE")) {
            cert = b.der;
            break;
        }
    }
    const c = cert orelse return error.BadCertificate;
    const spki = spkiOf(c) catch return error.BadCertificate;
    const cert_key = keyOfSpki(spki) catch return error.BadCertificate;
    if (!std.mem.eql(u8, cert_key, try pesign.publicOf(ar, key))) return error.KeyMismatch;
    const algo: u32 = if (key == .rsa) 0x0103 else 0x0201;

    const d = digest(&.{ z.bytes[0..z.cd_offset], z.bytes[z.cd_offset..z.eocd_offset], z.bytes[z.eocd_offset..] });
    const digests = try lp(ar, &.{try lp(ar, &.{ &le32(algo), try lp(ar, &.{&d}) })});
    const certs = try lp(ar, &.{try lp(ar, &.{c})});
    const attrs = try lp(ar, &.{});
    const signed = try lp(ar, &.{ digests, certs, attrs });
    const sig = try pesign.signBytes(ar, key, signed[4..]);
    const sigs = try lp(ar, &.{try lp(ar, &.{ &le32(algo), try lp(ar, &.{sig}) })});
    const signer = try lp(ar, &.{ signed, sigs, try lp(ar, &.{spki}) });
    const value = try lp(ar, &.{signer});

    const pair_len: u64 = 4 + value.len;
    const block_size: u64 = 8 + pair_len + 8 + magic.len;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    try out.appendSlice(a, z.bytes[0..z.cd_offset]);
    try out.appendSlice(a, &le64(block_size));
    try out.appendSlice(a, &le64(pair_len));
    try out.appendSlice(a, &le32(v2_id));
    try out.appendSlice(a, value);
    try out.appendSlice(a, &le64(block_size));
    try out.appendSlice(a, magic);
    const block_len = out.items.len - z.cd_offset;
    try out.appendSlice(a, z.bytes[z.cd_offset..]);
    // The end record names the central directory at its new offset.
    const eocd = z.eocd_offset + block_len;
    std.mem.writeInt(u32, out.items[eocd + 16 ..][0..4], @intCast(z.cd_offset + block_len), .little);
    return out.toOwnedSlice(a);
}

fn rd32(b: []const u8, at: usize) error{BadApk}!u32 {
    if (at + 4 > b.len) return error.BadApk;
    return std.mem.readInt(u32, b[at..][0..4], .little);
}

/// The value of a u32 length-prefixed item at `at.*`, which moves past it.
fn item(b: []const u8, at: *usize) error{BadApk}![]const u8 {
    const n = try rd32(b, at.*);
    if (at.* + 4 + n > b.len) return error.BadApk;
    defer at.* += 4 + n;
    return b[at.* + 4 ..][0..n];
}

/// Checks the v2 signature of a P-256 APK: the digest of the file and
/// the signature by the key of its certificate. Gives the certificate.
pub fn verify(apk: []const u8) Error![]const u8 {
    if (apk.len < 22) return error.BadApk;
    const eocd = apk.len - 22;
    if (try rd32(apk, eocd) != 0x06054b50) return error.BadApk;
    const cd = try rd32(apk, eocd + 16);
    if (cd < 24 or !std.mem.eql(u8, apk[cd - 16 .. cd], magic)) return error.BadApk;
    const size = std.mem.readInt(u64, apk[cd - 24 ..][0..8], .little);
    if (size + 8 > cd) return error.BadApk;
    const start = cd - size - 8;
    var at: usize = start + 8;
    var value: ?[]const u8 = null;
    while (at < cd - 24) {
        const len: usize = @intCast(std.mem.readInt(u64, apk[at..][0..8], .little));
        const id = try rd32(apk, at + 8);
        if (id == v2_id) value = apk[at + 12 .. at + 8 + len];
        at += 8 + len;
    }
    const v = value orelse return error.BadApk;
    var p: usize = 0;
    const signers = try item(v, &p);
    p = 0;
    const signer = try item(signers, &p);
    p = 0;
    const signed = try item(signer, &p);
    const sigs = try item(signer, &p);
    const spki = try item(signer, &p);

    var q: usize = 0;
    const digests = try item(signed, &q);
    const certs = try item(signed, &q);
    q = 0;
    const d0 = try item(digests, &q);
    q = 0;
    const cert = try item(certs, &q);
    q = 0;
    const s0 = try item(sigs, &q);
    if (try rd32(d0, 0) != 0x0201 or try rd32(s0, 0) != 0x0201) return error.BadSignature;
    q = 4;
    const want = try item(d0, &q);
    q = 4;
    const sig_der = try item(s0, &q);

    // The digest of the file with the block taken out.
    var tail_buf: [22]u8 = undefined;
    @memcpy(&tail_buf, apk[eocd..][0..22]);
    std.mem.writeInt(u32, tail_buf[16..20], @intCast(start), .little);
    const got = digest(&.{ apk[0..start], apk[cd..eocd], &tail_buf });
    if (!std.mem.eql(u8, want, &got)) return error.BadSignature;

    const point = keyOfSpki(spki) catch return error.BadSignature;
    const cert_spki = spkiOf(cert) catch return error.BadSignature;
    if (!std.mem.eql(u8, cert_spki, spki)) return error.BadSignature;
    const pk = P256.PublicKey.fromSec1(point) catch return error.BadSignature;
    const sig = P256.Signature.fromDer(sig_der) catch return error.BadSignature;
    sig.verify(signed, pk) catch return error.BadSignature;
    return cert;
}

fn pem(a: Allocator, out: *std.ArrayList(u8), label: []const u8, der: []const u8) !void {
    const enc = std.base64.standard.Encoder;
    const text = try a.alloc(u8, enc.calcSize(der.len));
    defer a.free(text);
    _ = enc.encode(text, der);
    try out.print(a, "-----BEGIN {s}-----\n", .{label});
    var at: usize = 0;
    while (at < text.len) : (at += 64) {
        try out.appendSlice(a, text[at..@min(text.len, at + 64)]);
        try out.append(a, '\n');
    }
    try out.print(a, "-----END {s}-----\n", .{label});
}

/// A new debug key and its self-signed certificate as one PEM text: an
/// `EC PRIVATE KEY` block and a `CERTIFICATE` block.
pub fn debugPem(a: Allocator, io: std.Io) Error![]u8 {
    return debugPemOf(a, P256.KeyPair.generate(io), blk: {
        var s: [16]u8 = undefined;
        io.random(&s);
        break :blk s;
    });
}

/// A fixed debug key and certificate, for the tests.
pub fn debugPemForTest(a: Allocator) Error![]u8 {
    return debugPemOf(a, P256.KeyPair.generateDeterministic(@splat(7)) catch unreachable, @splat(3));
}

fn debugPemOf(a: Allocator, kp: P256.KeyPair, serial_bytes: [16]u8) Error![]u8 {
    var arena_state = std.heap.ArenaAllocator.init(a);
    defer arena_state.deinit();
    const ar = arena_state.allocator();
    const tlv = pesign.tlv;
    const oid_ec = [_]u8{ 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01 };
    const oid_p256 = [_]u8{ 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07 };
    const oid_ecdsa_sha256 = [_]u8{ 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02 };
    const oid_cn = [_]u8{ 0x55, 0x04, 0x03 };
    const point = kp.public_key.toUncompressedSec1();
    var serial = serial_bytes;
    serial[0] = (serial[0] & 0x7f) | 0x01;

    const alg = try tlv(ar, 0x30, &.{try tlv(ar, 0x06, &.{&oid_ecdsa_sha256})});
    const name = try tlv(ar, 0x30, &.{try tlv(ar, 0x31, &.{try tlv(ar, 0x30, &.{ try tlv(ar, 0x06, &.{&oid_cn}), try tlv(ar, 0x0C, &.{"ztk Android Debug"}) })})});
    const validity = try tlv(ar, 0x30, &.{ try tlv(ar, 0x17, &.{"260101000000Z"}), try tlv(ar, 0x18, &.{"20560101000000Z"}) });
    const spki = try tlv(ar, 0x30, &.{
        try tlv(ar, 0x30, &.{ try tlv(ar, 0x06, &.{&oid_ec}), try tlv(ar, 0x06, &.{&oid_p256}) }),
        try tlv(ar, 0x03, &.{ &.{0}, &point }),
    });
    const tbs = try tlv(ar, 0x30, &.{
        try tlv(ar, 0xA0, &.{try tlv(ar, 0x02, &.{&.{2}})}),
        try tlv(ar, 0x02, &.{&serial}),
        alg,
        name,
        validity,
        name,
        spki,
    });
    const key: pesign.Key = .{ .p256 = kp.secret_key.toBytes() };
    const sig = try pesign.signBytes(ar, key, tbs);
    const cert = try tlv(ar, 0x30, &.{ tbs, alg, try tlv(ar, 0x03, &.{ &.{0}, sig }) });
    const secret = kp.secret_key.toBytes();
    const sec1 = try tlv(ar, 0x30, &.{
        try tlv(ar, 0x02, &.{&.{1}}),
        try tlv(ar, 0x04, &.{&secret}),
        try tlv(ar, 0xA0, &.{try tlv(ar, 0x06, &.{&oid_p256})}),
        try tlv(ar, 0xA1, &.{try tlv(ar, 0x03, &.{ &.{0}, &point })}),
    });
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    try pem(a, &out, "EC PRIVATE KEY", sec1);
    try pem(a, &out, "CERTIFICATE", cert);
    return out.toOwnedSlice(a);
}

test "apk sign: a signed zip verifies, and a change of one byte of an entry does not" {
    const a = std.testing.allocator;
    const kp = try P256.KeyPair.generateDeterministic(@splat(7));
    const text = try debugPemOf(a, kp, @splat(3));
    defer a.free(text);
    const z = try zipw.write(a, &.{
        .{ .name = "AndroidManifest.xml", .data = "manifest manifest manifest manifest manifest manifest manifest manifest" },
        .{ .name = "lib/x86_64/libztk.so", .data = "LIBRARY BYTES of a test", .method = .store, .alignment = 16384 },
    });
    defer a.free(z.bytes);
    const apk = try sign(a, z, text, text);
    defer a.free(apk);
    _ = try verify(apk);
    // The block keeps the alignment of the stored library before it.
    const lib_at = std.mem.indexOf(u8, apk, "LIBRARY BYTES").?;
    try std.testing.expectEqual(@as(usize, 0), lib_at % 16384);
    apk[lib_at] ^= 1;
    try std.testing.expectError(error.BadSignature, verify(apk));
    apk[lib_at] ^= 1;
    // Another key does not match the certificate.
    const other = try debugPemOf(a, try P256.KeyPair.generateDeterministic(@splat(9)), @splat(3));
    defer a.free(other);
    try std.testing.expectError(error.KeyMismatch, sign(a, z, text, other));
}

test "apk sign: the digest of a part of more than 1 MiB has a chunk for each MiB" {
    // A part of 1 MiB + 1 byte gives two chunks, and the digest changes
    // with the place of the cut between the parts.
    const a = std.testing.allocator;
    const big = try a.alloc(u8, chunk_len + 1);
    defer a.free(big);
    @memset(big, 'x');
    const d1 = digest(&.{ big, "cd", "eocd" });
    const d2 = digest(&.{ big[0..chunk_len], big[chunk_len..], "cdeocd" });
    try std.testing.expect(!std.mem.eql(u8, &d1, &d2));
}
