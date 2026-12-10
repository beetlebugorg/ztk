# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The shell of ztk: `ztk` with no script on a terminal opens a window and
# the shell of ztcl. The test runs `ztk --headless --allow notify` on a
# PTY, types commands, and checks that a widget exists, that a timer runs
# while the prompt waits (the event loop runs between keys), that Ctrl-D
# ends it with status 0, and that with no terminal ztk prints its usage
# with status 2.
#   python3 -I tests/shell.py [ztk]
import os, pty, re, select, subprocess, sys, tempfile, time

ztk = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "zig-out", "bin", "ztk")
home = tempfile.mkdtemp()
pid, fd = pty.fork()
if pid == 0:
    os.environ.update(TERM="xterm-256color", HOME=home, NO_COLOR="1")
    os.execv(ztk, [ztk, "--headless", "--allow", "notify"])
out = b""

def pump(t):
    global out
    end = time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                out += os.read(fd, 65536)
            except OSError:
                return

pump(3)
for line in [b"button .b -text Hi; pack .b\r", b'puts "exists=[winfo exists .b]"\r', b"after 200 {set ::late yes}\r"]:
    os.write(fd, line)
    pump(1.5)
os.write(fd, b'puts "late=$::late"\r')
pump(1.5)
os.write(fd, b"\x04")
pump(3)
_, status = os.waitpid(pid, 0)
text = re.sub(rb"\x1b\[[0-9;? ]*[A-Za-z]", b"", out).decode("utf-8", "replace")
fail = 0
for what, ok in [
    ("a widget of the shell exists", "exists=1" in text),
    ("a timer runs while the prompt waits", "late=yes" in text),
    ("Ctrl-D ends with status 0", os.waitstatus_to_exitcode(status) == 0),
    ("no frames line", "frames:" not in text),
]:
    print(("ok: " if ok else "FAIL: ") + what)
    fail |= not ok
r = subprocess.run([ztk, "--allow", "notify"], stdin=subprocess.DEVNULL, capture_output=True, text=True)
ok = r.returncode == 2 and r.stderr.startswith("usage: ztk")
print(("ok: " if ok else "FAIL: ") + "no terminal gives the usage with status 2")
fail |= not ok
if fail:
    print(text[-2000:])
sys.exit(1 if fail else 0)
