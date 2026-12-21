#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the SD card image of `ztk bundle --target pi-zero2` (ztk#2446)
# with no board: one MBR partition of FAT32 at 1 MiB with 64 MiB, the
# boot files of the firmware with their hashes, config.txt, the kernel of
# --runner as ztk.img, the app in APP.ZIP with its manifest, NEXT.IMG of
# 32 MiB, BOOT.TXT of 64 bytes, and the same bytes from a second run.
# A third run with --wifi checks WIFI.TXT, the firmware of the chip under
# the names that the kernel reads, and that the password is in no other
# file of the card and in no output of the command.
# The firmware comes from ZTK_PI_FIRMWARE, else from the cache, which
# the run fills with --yes. With no network and no cache it exits 77.
# Use: tests/pi-card.sh [ztk]
set -eu
ztk=${1:-zig-out/bin/ztk}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
printf 'puts "hello from the card"\n' > "$dir/main.tcl"
printf 'not a real kernel\n' > "$dir/kernel8.img"
set +e
ZTK_RUNTIME_DOWNLOAD=1 "$ztk" bundle --target pi-zero2 --screen 800x480 --runner "$dir/kernel8.img" -o "$dir/a.img" "$dir/main.tcl" 2> "$dir/err"
rc=$?
set -e
if [ $rc -ne 0 ]; then
	cat "$dir/err" >&2
	if grep -q "download of" "$dir/err"; then echo "pi-card: skip: no firmware and no network" >&2; exit 77; fi
	exit 1
fi
grep -q "a.img: 65 MiB, sha256 " "$dir/err"
ZTK_RUNTIME_DOWNLOAD=1 "$ztk" bundle --target pi-zero2 --screen 800x480 --runner "$dir/kernel8.img" -o "$dir/b.img" "$dir/main.tcl" 2> /dev/null
cmp "$dir/a.img" "$dir/b.img"
mkdir "$dir/wifi"
printf 'Home Net\n' > "$dir/wifi/ssid"
printf 'Secret-Pass-2446\n' > "$dir/wifi/pass"
printf 'chip firmware\n' > "$dir/wifi/43430b0.bin"
printf 'nvram=1\n' > "$dir/wifi/43430b0.txt"
"$ztk" bundle --target pi-zero2 --wifi "$dir/wifi" --runner "$dir/kernel8.img" -o "$dir/c.img" "$dir/main.tcl" > "$dir/out" 2>&1
if grep -q "Secret-Pass" "$dir/out"; then echo "pi-card: the password is in the output" >&2; exit 1; fi
python3 -I - "$dir/a.img" "$dir/kernel8.img" "$dir/c.img" <<'EOF'
import sys, struct, hashlib, zipfile, io
kernel = open(sys.argv[2], 'rb').read()
def card(path):
    img = open(path, 'rb').read()
    assert img[510:512] == b'\x55\xaa'
    ptype, start, count = img[446 + 4], *struct.unpack('<II', img[446 + 8:446 + 16])
    assert ptype == 0x0c and start == 2048 and count == 64 * 2048, (ptype, start, count)
    assert img[446 + 16:446 + 64] == b'\0' * 48
    v = img[start * 512:]
    per, reserved, nfats = v[13], struct.unpack('<H', v[14:16])[0], v[16]
    fat_sectors, root = struct.unpack('<I', v[36:40])[0], struct.unpack('<I', v[44:48])[0]
    assert v[82:90] == b'FAT32   '
    table = v[reserved * 512:(reserved + fat_sectors) * 512]
    data = (reserved + nfats * fat_sectors) * 512
    def chain(c):
        while 2 <= c < 0x0ffffff8:
            yield c
            c = struct.unpack('<I', table[c * 4:c * 4 + 4])[0] & 0x0fffffff
    def read(c, size):
        out = b''.join(v[data + (k - 2) * per * 512:data + (k - 1) * per * 512] for k in chain(c))
        return out[:size]
    files = {}
    d = read(root, 1 << 20)
    for k in range(0, len(d), 32):
        e = d[k:k + 32]
        if e[0] == 0: break
        if e[11] == 0x0f or e[0] == 0xe5 or e[11] & 0x08: continue
        name = e[0:8].rstrip().decode() + ('.' + e[8:11].rstrip().decode() if e[8:11].strip() else '')
        first = struct.unpack('<H', e[20:22])[0] << 16 | struct.unpack('<H', e[26:28])[0]
        files[name.upper()] = read(first, struct.unpack('<I', e[28:32])[0])
    return files
files = card(sys.argv[1])
want = {
    'BOOTCODE.BIN': 'b7f7faf1a1c6957e2abb79b5a5171eea7e75de60745481ab9c3890801619cef9',
    'START.ELF': 'ab505256b80c54a8c34684156e2146ebd373a389cd1b95a4d6accdc54b7f93a5',
    'FIXUP.DAT': '35b72b06f658102d1eee57c29fde503e4a590edd280a314ab69874ca9ea5233b',
}
for n, h in want.items():
    assert hashlib.sha256(files[n]).hexdigest() == h, n
assert files['ZTK.IMG'] == kernel
cfg = files['CONFIG.TXT'].decode()
for line in ('arm_64bit=1', 'kernel=ztk.img', 'kernel_address=0x80000', 'hdmi_cvt=800 480 60 6 0 0 0'):
    assert line + '\n' in cfg, line
assert len(files['NEXT.IMG']) == 32 << 20 and files['NEXT.IMG'].count(0) == 32 << 20
assert len(files['BOOT.TXT']) == 64 and files['BOOT.TXT'].startswith(b'none ')
z = zipfile.ZipFile(io.BytesIO(files['APP.ZIP']))
assert z.read('main.tcl') == b'puts "hello from the card"\n'
m = z.read('.ztcl/manifest').decode()
assert m.startswith('script main.tcl\nallow ') and m.endswith('\nztk\n'), m
assert not any(n.endswith('.dtb') for n in files), 'no device tree'
assert not any(n.startswith('WIFI') for n in files), 'no Wi-Fi without --wifi'
ok = sorted(files)
files = card(sys.argv[3])
assert files['WIFI.TXT'] == (b'wifi 1 ' + b'Home Net'.hex().encode() + b' ' + b'Secret-Pass-2446'.hex().encode()).ljust(255) + b'\n'
assert files['WIFIFW.BIN'] == b'chip firmware\n' and files['WIFINV.TXT'] == b'nvram=1\n'
assert 'WIFICLM.BIN' not in files
for n, d in files.items():
    assert b'Secret-Pass' not in d, n
    if n != 'WIFI.TXT':
        assert b'Secret-Pass-2446'.hex().encode() not in d, n
print('pi-card: ok:', ', '.join(ok), '+ --wifi')
EOF
