#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Downloads the pinned release archive of each app of tests/apps/pins.txt,
# checks its SHA-256, and unpacks it into .apps-src/NAME. An archive that
# is already unpacked stays. The archives are data: this script runs no
# file of them.
# Use: tools/fetch-apps.sh [name ...]      (no name: all apps)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
dest="$root/.apps-src"
mkdir -p "$dest"
grep -v '^#' "$root/tests/apps/pins.txt" | while read -r name version url sum; do
    [ -n "$name" ] || continue
    if [ $# -gt 0 ]; then
        case " $* " in *" $name "*) ;; *) continue ;; esac
    fi
    if [ -f "$dest/$name/.done" ]; then
        echo "$dest/$name"
        continue
    fi
    rm -rf "$dest/$name"
    mkdir -p "$dest/$name"
    case "$url" in
        wiki:*)
            # The code of a block of a page of the wiki. The revision page
            # can answer with a challenge for a browser, so the current
            # page is the second try; its SHA-256 shows a change.
            page="${url#wiki:}"
            block="${page##*#}"
            page="${page%#*}"
            rev="$(echo "$page" | sed 's|/page/|/revision/|')?V=$version"
            html="$dest/$name.html"
            curl -sSfL --retry 3 -o "$html" "$rev" 2>/dev/null || curl -sSfL --retry 5 --retry-all-errors -o "$html" "$page"
            python3 -I "$root/tools/wiki-code.py" "$html" "$block" > "$dest/$name/$name.tcl"
            rm -f "$html"
            got="$(sha256sum "$dest/$name/$name.tcl" | cut -d' ' -f1)"
            if [ "$got" != "$sum" ]; then
                echo "fetch-apps: $name $version: the code of the page has the SHA-256 $got, not $sum: the page changed after revision $version" >&2
                rm -rf "$dest/$name"
                exit 1
            fi
            echo "$version" > "$dest/$name/.done"
            echo "$dest/$name"
            continue
            ;;
        git:*)
            # A tag of a git repository, checked by its commit.
            git clone -q --depth 1 --branch "$version" "${url#git:}" "$dest/$name/$name-$version"
            got="$(git -C "$dest/$name/$name-$version" rev-parse HEAD)"
            if [ "$got" != "$sum" ]; then
                echo "fetch-apps: $name $version: the tag is the commit $got, not $sum" >&2
                rm -rf "$dest/$name"
                exit 1
            fi
            echo "$version" > "$dest/$name/.done"
            echo "$dest/$name"
            continue
            ;;
    esac
    file="$dest/$name.archive"
    curl -sSfL --retry 5 --retry-all-errors -o "$file" "$url"
    got="$(sha256sum "$file" | cut -d' ' -f1)"
    if [ "$got" != "$sum" ]; then
        echo "fetch-apps: $name $version: the SHA-256 is $got, not $sum" >&2
        rm -f "$file"
        exit 1
    fi
    case "$url" in
        *.zip) (cd "$dest/$name" && unzip -q "$file") ;;
        *.tar.xz) tar -xJf "$file" -C "$dest/$name" ;;
        *) tar -xzf "$file" -C "$dest/$name" ;;
    esac
    rm -f "$file"
    echo "$version" > "$dest/$name/.done"
    echo "$dest/$name"
done
