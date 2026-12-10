# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A fake observe service for tests/top.sh: a socket of the user at ADDR,
# with the token file ADDR.token (mode 0600). After the token line it
# sends the hello line, and to each request one line of REPLIES in turn:
# bad JSON, wrong types, numbers out of range, escape bytes, a line over
# the limit of the client, then a good snapshot. It ends after N clients.
# Use: python3 -I tests/top/fake-service.py ADDR N GOOD-LINE-FILE
import os
import socket
import sys

addr, count, good_file = sys.argv[1], int(sys.argv[2]), sys.argv[3]
with open(good_file) as f:
    good = f.read().strip().splitlines()[-1]
replies = [
    '{"id":1,"snapshot":',
    '{"id":1,"snapshot":{"program":42,"pid":"7","t":-5,"hz":1e400,"nodes":"x","ztk":[1]}}',
    '{"id":1,"snapshot":{"program":"a\\u001b[2J\\u001b]52;c;eA==\\u0007b\\u009bc","pid":99999999999999999999,'
    '"nodes":[{"id":1,"kind":"[exec rm]","name":"\\u001b[31mred [x] $y {z}","state":"busy;x","units":1.5,'
    '"caps":["file","a b"],"proc":"p\\u0000q\\u0085","stack":["\\u001b[1A",7]}],'
    '"ztk":{"frames":"many","widgets":1e30}}}',
    '{"id":1,"snapshot":{"program":"' + 'x' * (5 << 20) + '"}}',
    good,
]
token = os.urandom(32).hex()
if os.path.exists(addr):
    os.unlink(addr)
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(addr)
os.chmod(addr, 0o600)
fd = os.open(addr + ".token", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
os.write(fd, token.encode())
os.close(fd)
srv.listen(4)
print("ready", flush=True)
for k in range(count):
    conn, _ = srv.accept()
    f = conn.makefile("rwb")
    first = f.readline().decode()
    if token not in first:
        conn.close()
        continue
    f.write(b'{"hello":1,"level":"read","program":"fake"}\n')
    f.readline()
    f.write(replies[k % len(replies)].encode() + b"\n")
    try:
        f.flush()
    except OSError:
        pass
    conn.close()
os.unlink(addr)
os.unlink(addr + ".token")
