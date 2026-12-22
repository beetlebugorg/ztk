# Makes assets/fonts/ztkSymbols-Regular.ttf (ztk#630) with fontTools.
# python3 -I subset.py SYMBOLS2.ttf SYMBOLS-VAR.ttf MATH.ttf OUT.ttf
import sys
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from fontTools import subset, merge

R = [(0x2190, 0x21FF), (0x2300, 0x23FF), (0x25A0, 0x25FF), (0x2600, 0x26FF),
     (0x2700, 0x27BF), (0x27F0, 0x27FF), (0x2900, 0x297F), (0x2B00, 0x2BFF)]
U = [c for a, b in R for c in range(a, b + 1)]
srcs = [TTFont(sys.argv[1]),
        instancer.instantiateVariableFont(TTFont(sys.argv[2]), {'wght': 400}),
        TTFont(sys.argv[3])]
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
    p = sys.argv[4] + '.part%d' % i
    f.save(p)
    outs.append(p)
m = merge.Merger().merge(outs)
for r in m['name'].names:
    if r.nameID in (1, 4, 16):
        r.string = 'ztk Symbols'
    if r.nameID == 6:
        r.string = 'ztkSymbols-Regular'
m.save(sys.argv[4])
