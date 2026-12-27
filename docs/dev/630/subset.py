# Makes assets/fonts/ztkSymbols-Regular.ttf (ztk#630) with fontTools 4.69.1.
#
#   python3 -I subset.py SYMBOLS2.ttf SYMBOLS-VAR.ttf MATH.ttf EMOJI-DATA.txt OUT.ttf
#
# The fonts are the files of `ofl/` of https://github.com/google/fonts at
# commit ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9:
# notosanssymbols2/NotoSansSymbols2-Regular.ttf,
# notosanssymbols/NotoSansSymbols[wght].ttf, notosansmath/NotoSansMath-Regular.ttf.
# EMOJI-DATA.txt is emoji-data.txt of Unicode 18.0.0 (zig-pkg/uucode-0.2.0-*/ucd/emoji/).
# The face has no code point with Emoji_Presentation=Yes: such a code
# point goes to a color emoji face when the system has one.
# The same inputs and the same fontTools give the same bytes.
import hashlib
import re
import sys

import fontTools
from fontTools import merge, subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

SHA = [
    '7d5fb73b7ca67a6798101741f5d280a3d016a56a197afcd4199dbb57b4b82a21',
    'f7e7e04b4a24b6c78893d50cbfd2b2f6cae49617ab047bfef668d252adb128f7',
    '3f495fe933c06786e4d5f6d86b8ee70b6753a68ee3b9d87528726de0f6e2c47d',
]
FONTTOOLS = '4.69.1'
# 2026-12-22 00:00:00 UTC in seconds since 1904-01-01.
STAMP = 3880742400
NAME = 'ztk Symbols'
PS = 'ztkSymbols-Regular'

R = [(0x2190, 0x21FF), (0x2300, 0x23FF), (0x25A0, 0x25FF), (0x2600, 0x26FF),
     (0x2700, 0x27BF), (0x27F0, 0x27FF), (0x2900, 0x297F), (0x2B00, 0x2BFF)]

if fontTools.version != FONTTOOLS:
    sys.exit('fontTools %s, not %s' % (fontTools.version, FONTTOOLS))
for path, want in zip(sys.argv[1:4], SHA):
    got = hashlib.sha256(open(path, 'rb').read()).hexdigest()
    if got != want:
        sys.exit('%s: SHA-256 %s, not %s' % (path, got, want))

pres = set()
for line in open(sys.argv[4], encoding='utf-8'):
    m = re.match(r'([0-9A-F]+)(?:\.\.([0-9A-F]+))?\s*;\s*Emoji_Presentation\b', line)
    if m:
        a = int(m.group(1), 16)
        pres.update(range(a, int(m.group(2) or m.group(1), 16) + 1))
if not pres:
    sys.exit('no Emoji_Presentation in ' + sys.argv[4])

U = [c for a, b in R for c in range(a, b + 1) if c not in pres]
srcs = [TTFont(sys.argv[1]),
        instancer.instantiateVariableFont(TTFont(sys.argv[2]), {'wght': 400}),
        TTFont(sys.argv[3])]
upm = {f['head'].unitsPerEm for f in srcs}
if len(upm) != 1:
    sys.exit('units per em differ: %s' % upm)

have, outs = set(), []
for i, f in enumerate(srcs):
    want = [c for c in U if c not in have and c in f.getBestCmap()]
    o = subset.Options()
    o.layout_features = []
    o.name_IDs = ['*']
    o.notdef_outline = True
    o.hinting = False
    s = subset.Subsetter(o)
    s.populate(unicodes=want)
    s.subset(f)
    for k in ['GSUB', 'GPOS', 'GDEF', 'vhea', 'vmtx', 'STAT', 'MATH']:
        if k in f:
            del f[k]
    have |= set(want)
    p = sys.argv[5] + '.part%d' % i
    f.save(p)
    outs.append(p)

m = merge.Merger().merge(outs)
for r in m['name'].names:
    if r.nameID in (1, 4, 16):
        r.string = NAME
    if r.nameID in (3, 6):
        r.string = PS
m['head'].created = STAMP
m['head'].modified = STAMP
m.recalcTimestamp = False
m.save(sys.argv[5])
print(len(m.getBestCmap()), 'code points')
