#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Runs the test files of Tk 8.6.16 on ztk, with the headless backend and
# the classic theme, and prints one line for each file.
#
#   tools/tksuite.sh [-r ztk] [-j jobs] [-o files.tsv] [-p tests.tsv] [file.test ...]
#
#   -r  The ztk program. The default is zig-out/bin/ztk.
#   -j  The count of files that run at the same time. The default is 4.
#   -o  Writes one line for each file: `file<TAB>total<TAB>pass<TAB>fail
#       <TAB>skip<TAB>blocked<TAB>status`.
#   -p  Writes one line for each test: `file<TAB>kind<TAB>name<TAB>detail`.
#       The kind is pass, fail, or skip. The detail is the constraint of
#       a skip, or the codes and the start of the results of a failure.
#       A file that stopped early gets one more line with the kind
#       blocked, the name *, and `count: reason`.
#
# With no file, it runs the 109 files of tools/tksuite-wish.tsv, a path
# relative to the tests folder, such as ttk/entry.test.
#
# The repository has no copy of the Tk tests. tools/fetch-tk.tcl fetches
# the tag core-8-6-16 into .tk-src, and this script checks the commit
# and the hash of the git tree of the tests folder.
#
# tools/tktest.tcl is the tcltest package of the runs. Each file runs in
# its own copy of the tests folder, because the tests write files. The
# total of a file is the count of real wish 8.6.16 in
# tools/tksuite-wish.tsv. A test that did not run, because the file
# stopped early, is blocked: blocked = total - pass - fail - skip. The
# status of a file is ok, error (the file stopped with an error),
# timeout (after 600 seconds), or the exit status of ztk.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(dirname -- "$here")
ztk="$root/zig-out/bin/ztk"; jobs=4; log=; plog=
while getopts r:j:o:p: o; do
    case $o in
    r) ztk=$OPTARG ;;
    j) jobs=$OPTARG ;;
    o) log=$OPTARG ;;
    p) plog=$OPTARG ;;
    *) exit 2 ;;
    esac
done
shift $((OPTIND - 1))
case $ztk in /*) ;; *) ztk=$PWD/$ztk ;; esac
commit=9ce7ed45cf35f91e8d77a0d295069f4e9af297f4
tree=e234d6582806a571c8a611a7d9300f40941e4946
src=$("$here/fetch-tk.sh" core-8-6-16)
got=$(git -C "$src" rev-parse HEAD HEAD:tests | tr '\n' ' ')
if [ "$got" != "$commit $tree " ]; then
    echo "tksuite: $src is not the pinned Tk 8.6.16 (commit $commit, tests tree $tree)" >&2
    exit 1
fi
wishtsv="$here/tksuite-wish.tsv"
[ $# -gt 0 ] || set -- $(grep -v '^#' "$wishtsv" | cut -f1)

work=$(mktemp -d "${TMPDIR:-/tmp}/ztk-tksuite.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Runs one file into $work/out/N.txt and $work/out/N.rc.
cat > "$work/one.sh" <<'EOF'
#!/bin/sh
work=$1 ztk=$2 tktest=$3 src=$4 f=$5
n=$(printf '%s' "$f" | tr / _)
dir="$work/run/$n"
mkdir -p "$dir"
cp -r "$src/tests/." "$dir/"
cd "$dir"
HOME=$dir timeout -k 5 600 "$ztk" --headless --windowingsystem x11 --tcl 8.6 \
    --allow package,clock,event,env,interp "$tktest" "$f" \
    > "$work/out/$n.txt" 2>&1 </dev/null
echo $? > "$work/out/$n.rc"
cd "$work"
rm -rf -- "$dir"
EOF
mkdir -p "$work/out" "$work/run"
printf '%s\n' "$@" | xargs -P "$jobs" -I{} sh "$work/one.sh" "$work" "$ztk" "$here/tktest.tcl" "$src" {}

[ -z "$log" ] || : > "$log"
[ -z "$plog" ] || : > "$plog"
tt=0; tp=0; tf=0; ts=0; tb=0
for f in "$@"; do
    n=$(printf '%s' "$f" | tr / _)
    out="$work/out/$n.txt"
    rc=$(cat "$work/out/$n.rc")
    p=$(grep -c "^tt	pass	" "$out" || true)
    x=$(grep -c "^tt	fail	" "$out" || true)
    s=$(grep -c "^tt	skip	" "$out" || true)
    total=$(awk -F '\t' -v f="$f" '$1 == f {print $2}' "$wishtsv")
    total=${total:-$((p + x + s))}
    b=$((total - p - x - s))
    [ "$b" -ge 0 ] || b=0
    if [ "$rc" = 124 ] || [ "$rc" = 137 ]; then
        status=timeout
    elif [ "$rc" != 0 ]; then
        status="exit $rc"
    elif grep -q '^tt-error	' "$out"; then
        status=error
    elif grep -q '^tt-end	' "$out"; then
        status=ok
    else
        status="no end"
    fi
    printf '%-28s total %5d pass %5d fail %4d skip %4d blocked %4d  %s\n' \
        "$f" "$total" "$p" "$x" "$s" "$b" "$status"
    tt=$((tt + total)); tp=$((tp + p)); tf=$((tf + x)); ts=$((ts + s)); tb=$((tb + b))
    if [ -n "$log" ]; then
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$f" "$total" "$p" "$x" "$s" "$b" "$status" >> "$log"
    fi
    if [ -n "$plog" ]; then
        # The copy of the tests folder is TESTS, and the folder of the
        # run is WORK, so two runs give the same lines.
        grep '^tt	' "$out" | sed -e "s|^tt|$f|" -e "s|$work/run/$n|TESTS|g" -e "s|$work|WORK|g" >> "$plog" || true
        if [ "$b" -gt 0 ]; then
            why=$(grep '^tt-error	' "$out" | cut -f2 | head -1 | sed "s|$work/run/$n|TESTS|g")
            printf '%s\tblocked\t*\t%s: %s\n' "$f" "$b" "${why:-$status}" >> "$plog"
        fi
    fi
done
printf '%-28s total %5d pass %5d fail %4d skip %4d blocked %4d\n' total "$tt" "$tp" "$tf" "$ts" "$tb"
