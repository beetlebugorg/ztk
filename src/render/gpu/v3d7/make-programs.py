#!/usr/bin/env python3
"""Writes programs.zig: the words of the programs of prim.glsl for the V3D 7.1.

Run it on a Raspberry Pi 5 with Mesa and Zig 0.17.0:
    python3 -I make-programs.py > programs.zig
Mesa compiles each program, and prints its words and the name of each constant.
Copyright (c) 2026 Jeremy Collins, SPDX-License-Identifier: BSD-2-Clause
"""
import os, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
KINDS = "FILL MASK LCD TEX TEXMASK BILIN ERASE RBOX COPY".split()
CONST = re.compile(r"\((push\[\d+\]|ssbo\[0\]|vp_\w+|0x[0-9a-f]{8} / [^)]*)\)")
FLAGS = {"Do scoreboard wait on first thread switch": 17, "Never defer FEP depth writes": 20,
         "Turn off early-z test": 9, "Turn off scoreboard": 16}


def parse(lines, head):
    """The words, and the constants in the order in which the chip reads them."""
    at = next(i for i, l in enumerate(lines) if l.startswith(head))
    words, consts = [], []
    for l in lines[at + 1:]:
        m = re.match(r"(0x[0-9a-f]{16}) ", l)
        if not m:
            break
        words.append(m.group(1))
        consts += CONST.findall(l)
    return words, consts


def value(c, last):
    if c.startswith("push["):
        n = int(c[5:-1])
        # After the last element of `u` come the scale and the offset of a row.
        if n >= last:
            return ".{ .value = 0x3f800000 }" if n == last else ".{ .value = 0 }"
        assert n % 4 == 0, c
        return ".{ .input = %d }" % (n // 4)
    if c.startswith("vp_"):
        return {"vp_x_scale": ".half_width", "vp_y_scale": ".half_height", "vp_z_offset": ".{ .value = 0x3f000000 }"}[c]
    # The address of `m` is 0: an index is an address.
    return ".{ .value = %s }" % ("0" if c == "ssbo[0]" else c.split()[0])


def show(words, consts, last=0):
    print("    .code = &.{")
    for i in range(0, len(words), 4):
        print("        " + ", ".join(words[i:i + 4]) + ",")
    print("    },\n    .consts = &.{")
    for c in consts:
        print("        " + value(c, last) + ",")
    print("    },")


tmp = tempfile.mkdtemp()
exe = os.path.join(tmp, "compile")
subprocess.run(["zig", "build-exe", os.path.join(HERE, "compile.zig"), "-lc", "-O", "ReleaseSafe", "-femit-bin=" + exe, "--cache-dir", tmp], check=True)
print("""//! The programs of `prim.glsl` as words of the V3D 7.1. `make-programs.py`
//! writes this file.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const Program = @import("ztcl").pi5.v3d7.Program;
""")
env = dict(os.environ, V3D_DEBUG="cl,qpu,shaderdb", MESA_SHADER_CACHE_DISABLE="1")
for n, k in enumerate(KINDS):
    r = subprocess.run([exe, os.path.join(HERE, "prim.glsl"), k], env=env, capture_output=True, text=True, check=True)
    lines = [l.removeprefix("MESA: info: ") for l in (r.stdout + r.stderr).split("\n")]
    if n == 0:
        for name, head in (("vertex", "MESA_SHADER_VERTEX prog"), ("bin_vertex", "MESA_SHADER_VERTEX_BIN prog")):
            print("pub const %s: Program = .{" % name)
            show(*parse(lines, head))
            print("};")
    words, consts = parse(lines, "MESA_SHADER_FRAGMENT prog")
    said = next(re.search(r"(\d+) inst, .* (\d+) uniforms, .* (\d+):(\d+) spills", l) for l in lines if l.startswith("SHADER-DB") and "FRAGMENT" in l)
    assert (len(words), len(consts), said[3]) == (int(said[1]), int(said[2]), "0"), (k, said[0], len(consts))
    flags = sum(1 << b for f, b in FLAGS.items() if any(l.strip().startswith(f + ": 1") for l in lines))
    push = [int(c[5:-1]) for c in consts if c.startswith("push[")]
    # The two of the row, when it needs the place, are the only ones that are neighbors.
    last = next((p for p in push if p + 1 in push), 1 << 30)
    print("pub const %s: Program = .{" % k.lower())
    show(words, consts, last)
    print("    .flags = 0x%x,\n};" % flags)
print("\n/// In the order of `prim.Kind`, then the copy.\npub const list = [_]Program{ %s };" % ", ".join(k.lower() for k in KINDS))
