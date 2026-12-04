# SPDX-License-Identifier: BSD-2-Clause
import json, subprocess, sys
D = sys.argv[1]
J = json.load(open(D + '/check.json'))
cases = [(x, n, v) for nm, x in J['named'].items() for n, v in J['named_out'][nm].items()]
cases += [(x, n, v) for x, d in J['rand_out'].items() for n, v in d.items()]
script = 'source %s/palette.tcl\n' % D + ''.join(
    'puts [::ttk::theme::modern::accentPalette %s %s]\n' % (x, n) for x, n, _ in cases)
out = subprocess.run(['tclsh'], input=script, capture_output=True, text=True)
if out.returncode: print(out.stderr); sys.exit(1)
lines = out.stdout.splitlines()
K = [('accent', 'accent'), ('accenthover', 'accent-hover'), ('accentpressed', 'accent-pressed'),
     ('accentfg', 'accent-fg'), ('ring', 'focus-ring'), ('selectbg', 'selection-bg'), ('selectfg', 'selection-fg')]
bad = 0
for (x, n, v), ln in zip(cases, lines):
    w = ln.split(); d = dict(zip(w[::2], w[1::2]))
    for a, b in K:
        if d[a] != v[b]:
            bad += 1; print('DIFF', x, n, a, d[a], v[b])
print('cases', len(cases), 'values', len(cases) * len(K), 'diffs', bad)
sys.exit(1 if bad else 0)
