#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Decodes the ztk frames of a crash report with the symbol file of a release.

Use: python3 -I tools/crash-decode.py ztk.sym < report.txt
     python3 -I tools/crash-decode.py --self-test

The symbol file is ztk.sym of NAME.symbols.tar.gz of the release of the
program (tools/release-build.sh): one line for each symbol, with its
address, its type, and its name, by address. The report is one of:

- A crash report of macOS. A frame line is `N  ztk  0xADDR main + N`,
  and the line of `ztk` under "Binary Images:" has the load address.
  The address of a frame in the file is ADDR - LOAD + 0x100000000.
- The text of the ztk program for a fatal signal (src/sys/crash.zig):
  `install at 0xADDR, stack: 0xA 0xB ...`. The symbol of `install`
  gives the difference of the addresses in memory and in the file.

Each ztk frame prints as `ADDR  symbol + offset`. A frame of another
image prints as it is. The file has only function symbols, so a frame
has no source line.
"""
import bisect
import re
import sys

MACHO_BASE = 0x100000000


def read_symbols(lines):
    """The sorted (address, name) pairs of the text symbols."""
    syms = []
    for line in lines:
        m = re.match(r"^([0-9a-fA-F]+) [tT] (\S+)$", line.strip())
        if m:
            syms.append((int(m.group(1), 16), m.group(2)))
    syms.sort()
    return syms


def lookup(syms, addr):
    """`symbol + offset` of an address of the file, or None."""
    i = bisect.bisect_right([a for a, _ in syms], addr) - 1
    if i < 0:
        return None
    base, name = syms[i]
    return "%s + %d" % (name, addr - base)


def install_address(syms):
    for addr, name in syms:
        if name.endswith("sys.crash.install"):
            return addr
    return None


def decode(syms, text):
    """The decoded lines of a report."""
    out = []
    # The text of the ztk program.
    m = re.search(r"install at (0x[0-9a-f]+), stack:((?: 0x[0-9a-f]+)*)", text)
    if m:
        want = install_address(syms)
        if want is None:
            return ["error: the symbol file has no symbol of sys.crash.install"]
        slide = int(m.group(1), 16) - want
        for word in m.group(2).split():
            addr = int(word, 16) - slide
            name = lookup(syms, addr) if addr >= syms[0][0] else None
            out.append("%s  %s" % (word, name or "(not in ztk)"))
        return out
    # A crash report of macOS.
    load = None
    for line in text.splitlines():
        m = re.match(r"^\s*(0x[0-9a-f]+)\s+-\s+0x[0-9a-f]+\s+ztk\b", line)
        if m:
            load = int(m.group(1), 16)
            break
    if load is None:
        return ["error: the report has no load address of ztk and no text of the ztk program"]
    for line in text.splitlines():
        m = re.match(r"^(\d+)\s+(\S+)\s+(0x[0-9a-f]+)\s+(.*)$", line)
        if not m:
            if line.startswith("Thread "):
                out.append(line)
            continue
        num, image, word, rest = m.groups()
        if image == "ztk":
            name = lookup(syms, int(word, 16) - load + MACHO_BASE)
            out.append("%-3s %s  %s" % (num, word, name or rest))
        else:
            out.append("%-3s %s  %s  (%s)" % (num, word, rest, image))
    return out


def self_test():
    syms = read_symbols([
        "# ztk 9.9.9 aarch64-macos",
        "0000000100001000 T _main",
        "0000000100002000 t _bind.runEntry",
        "0000000100003000 t _sys.crash.install",
        "0000000100004000 t _vm.Compiler.compileWord",
        "0000000100005000 D _some_data",
    ])
    assert len(syms) == 4, syms
    report = """Thread 0 Crashed::  Dispatch queue: com.apple.main-thread
0   ztk                           	       0x204004010 main + 170284
1   ztk                           	       0x204002abc main + 165776
2   AppKit                        	       0x1969834b8 -[NSWindow x] + 2820

Binary Images:
       0x204000000 -        0x2049740ef ztk (*) <2ad2916f> /opt/homebrew/*/ztk
"""
    got = decode(syms, report)
    assert got[0].startswith("Thread 0 Crashed"), got
    assert got[1] == "0   0x204004010  _vm.Compiler.compileWord + 16", got
    assert got[2] == "1   0x204002abc  _bind.runEntry + 2748", got
    assert got[3] == "2   0x1969834b8  -[NSWindow x] + 2820  (AppKit)", got
    text = "install at 0x304003000, stack: 0x188d48144 0x304002010 0x304004004\nReport it"
    got = decode(syms, text)
    assert got == [
        "0x188d48144  (not in ztk)",
        "0x304002010  _bind.runEntry + 16",
        "0x304004004  _vm.Compiler.compileWord + 4",
    ], got
    assert decode(syms, "no report")[0].startswith("error:")
    print("ok: crash-decode self-test")


def main(argv):
    if len(argv) == 2 and argv[1] == "--self-test":
        self_test()
        return 0
    if len(argv) != 2:
        sys.stderr.write("usage: crash-decode.py ztk.sym < report.txt\n")
        return 2
    with open(argv[1], encoding="utf-8", errors="replace") as f:
        syms = read_symbols(f)
    if not syms:
        sys.stderr.write("error: %s has no symbols\n" % argv[1])
        return 1
    lines = decode(syms, sys.stdin.read())
    print("\n".join(lines))
    return 1 if lines and lines[0].startswith("error:") else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
