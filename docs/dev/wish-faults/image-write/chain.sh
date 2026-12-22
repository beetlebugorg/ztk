export PATH=bin:$PATH LANG=C.UTF-8; S=/tmp/claude-0/s/374518211982/scratchpad; C="--cache-dir $HOME/Projects/.cache/ztcl-zig -j2"
while ! grep -q "^rc" $S/t3.log; do sleep 3; done
grep "tests passed\|^rc\|error:" $S/t3.log
grep -q "^rc 0" $S/t3.log || exit 1
M=/home/user/ztk-2446-mut; cd /home/user/ztk-2446; for f in src/platform/udisks.zig src/platform/dbus.zig src/bundle/imagecmd.zig; do cp $f $M/$f; done
cd $M; python3 -I $S/mut2.py || exit 1
zslot timeout 1500 zig build test -Dtest-filter=udisks $C > $S/mut.log 2>&1; echo mut rc $?; grep "MUT\|error:\|pass" $S/mut.log | cut -c1-200
cd /home/user/ztk-2446; zslot timeout 1500 zig build $C > $S/b2446.log 2>&1; echo build rc $?
cd $S/live2446; timeout 300 python3 t.py; echo CHAINEND
