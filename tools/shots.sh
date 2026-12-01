#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Draws the screenshots of the examples for the docs site and the README.
# A line about a slow frame on a busy host is no error.
# Each example draws in the light and the dark color scheme at scale 2 on
# the headless backend with the CPU renderer. The program writes the first
# frame with no transitions, so the same build gives the same files.
# Use: tools/shots.sh [output folder]     (after: zig build)
# The default folder is docs/site/shots. The files are NAME-light.png and
# NAME-dark.png for each name in the list below.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/docs/site/shots}"
ztk="$root/zig-out/bin/ztk"
[ -x "$ztk" ] || { echo "error: build ztk first: zig build" >&2; exit 1; }
mkdir -p "$out"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
for name in demo signin calculator settings dashboard gallery spreadsheet vector themes themes-classic counter flex-demo; do
    for scheme in light dark; do
        flag=""
        [ "$scheme" = dark ] && flag="--dark"
        file="$out/$name-$scheme.png"
        # A static window draws one frame, so the first frame is the shot.
        if ! ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless $flag --scale 2 \
            --exit-after-frames 1 --screenshot "$file" "$root/examples/$name.tcl" >/dev/null 2>"$log"; then
            echo "error: examples/$name.tcl failed:" >&2
            cat "$log" >&2
            exit 1
        fi
        if grep -v -e '^frames: ' -e '^ztk: slow frame ' "$log" | grep -q .; then
            echo "error: examples/$name.tcl printed an error:" >&2
            cat "$log" >&2
            exit 1
        fi
        echo "wrote $file ($(wc -c <"$file") bytes)"
    done
done

# The pictures of the Linux pages: examples/platform-gallery.tcl in each
# state at scale 2, as linux-gallery-STATE-light.png and -dark.png, and
# the default state at scale 1 as linux-gallery-1x. These are renders of
# the headless backend, with no window frame. The pictures of the other
# platforms come from a real window on each platform
# (docs/dev/platform-shots.md), and this script does not write them.
for spec in ":2:" "-1x:1:" "-tree:2:tab=tree" "-canvas:2:tab=canvas" "-menu:2:menu=1" \
    "-focus:2:focus=entry" "-narrow:2:size=390x844"; do
    state="${spec%%:*}"
    rest="${spec#*:}"
    scale="${rest%%:*}"
    words="${rest#*:}"
    for scheme in light dark; do
        flag=""
        [ "$scheme" = dark ] && flag="--dark"
        file="$out/linux-gallery$state-$scheme.png"
        if ! ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless $flag --scale "$scale" \
            --exit-after-frames 10 --screenshot "$file" "$root/examples/platform-gallery.tcl" $words >/dev/null 2>"$log" \
            || grep -v -e '^frames: ' -e '^ztk: slow frame ' "$log" | grep -q .; then
            echo "error: examples/platform-gallery.tcl $words failed:" >&2
            cat "$log" >&2
            exit 1
        fi
        echo "wrote $file ($(wc -c <"$file") bytes)"
    done
done

# examples/flex-demo.tcl in a narrow window, where each line has one
# card, as flex-demo-narrow-light.png and flex-demo-narrow-dark.png.
for scheme in light dark; do
    flag=""
    [ "$scheme" = dark ] && flag="--dark"
    file="$out/flex-demo-narrow-$scheme.png"
    if ! (cd "$root/examples" && ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless $flag --scale 2 \
        --exit-after-frames 1 --screenshot "$file" flex-demo.tcl narrow >/dev/null 2>"$log") \
        || grep -v -e '^frames: ' -e '^ztk: slow frame ' "$log" | grep -q .; then
        echo "error: examples/flex-demo.tcl narrow failed:" >&2
        cat "$log" >&2
        exit 1
    fi
    echo "wrote $file ($(wc -c <"$file") bytes)"
done

# The shot of the live snippet of the landing page: docs/site/hero.tcl in
# a window of 360 by 240 logical pixels, as widget-hero-light.png and
# widget-hero-dark.png.
hero="$(mktemp)"
trap 'rm -f "$log" "$hero"' EXIT
{ echo 'wm geometry . 360x240'; cat "$root/docs/site/hero.tcl"; echo update; } >"$hero"
for scheme in light dark; do
    flag=""
    [ "$scheme" = dark ] && flag="--dark"
    file="$out/widget-hero-$scheme.png"
    if ! ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless $flag --scale 2 \
        --exit-after-frames 2 --screenshot "$file" "$hero" >/dev/null 2>"$log" || grep -v -e '^frames: ' -e '^ztk: slow frame ' "$log" | grep -q .; then
        echo "error: docs/site/hero.tcl failed:" >&2
        cat "$log" >&2
        exit 1
    fi
    echo "wrote $file ($(wc -c <"$file") bytes)"
done

# The shots of the widget pages (docs/dev/widget-pages.md). A line
# `<!-- widget: NAME; shot: SCRIPT -->` in a page of docs/widgets, in
# docs/toys.md, in docs/flex.md, or in a game tutorial of docs/games marks the next `tcl` block. The shot runs that block in a
# window of 360 by 240 logical pixels, runs SCRIPT, and writes widget-NAME-light.png and
# widget-NAME-dark.png.
snippet="$(mktemp)"
trap 'rm -f "$log" "$hero" "$snippet"' EXIT
# The title screen of each game of docs/toys/NAME.tcl, in a window of
# 480 by 270 logical pixels, as widget-toy-NAME-light.png and -dark.png.
# A header line `# shot: SCRIPT` runs SCRIPT after the game starts.
for game in "$root"/docs/toys/*.tcl; do
    name="toy-$(basename "$game" .tcl)"
    {
        echo 'wm geometry . 480x270'
        cat "$game"
        echo 'update'
        sed -n 's/^# shot: //p' "$game" | head -1
    } >"$snippet"
    for scheme in light dark; do
        flag=""
        [ "$scheme" = dark ] && flag="--dark"
        file="$out/widget-$name-$scheme.png"
        if ! ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless $flag --scale 2 \
            --exit-after-frames 30 --screenshot "$file" "$snippet" >/dev/null 2>"$log" || grep -v -e '^frames: ' -e '^ztk: slow frame ' "$log" | grep -q .; then
            echo "error: the game $name failed:" >&2
            cat "$log" >&2
            exit 1
        fi
        echo "wrote $file ($(wc -c <"$file") bytes)"
    done
done
# The pictures of the game tutorials (docs/games/): a game of docs/toys/
# in a window of a size, then tools/game-shots.tcl, then the script of
# the picture, as game-NAME.png. The games draw their own colors, so one
# picture is right for the light and the dark scheme. A size with "phone"
# is a phone in landscape: the native host (docs/toys/native/toyhost.tcl)
# runs as on a touch screen and zooms the game to fill the window.
while IFS='|' read -r name game size script; do
    # The host draws a frame of the title when it fits the game, so the
    # picture of a phone is the third frame.
    count=2
    case "$size" in phone*) count=3 ;; esac
    {
        echo "wm geometry . ${size#phone }"
        cat "$root/docs/toys/$game.tcl"
        case "$size" in phone*)
            echo 'namespace eval ::toyhost { variable touch 1 }'
            cat "$root/docs/toys/native/toyhost.tcl" ;;
        esac
        echo 'update'
        cat "$root/tools/game-shots.tcl"
        echo "$script"
    } >"$snippet"
    file="$out/game-$name.png"
    if ! ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless --scale 2 \
        --exit-after-frames "$count" --screenshot "$file" "$snippet" >/dev/null 2>"$log" || grep -v -e '^frames: ' -e '^ztk: slow frame ' "$log" | grep -q .; then
        echo "error: the picture game-$name failed:" >&2
        cat "$log" >&2
        exit 1
    fi
    echo "wrote $file ($(wc -c <"$file") bytes)"
done <<'EOF'
skatepond-clear|skatepond|480x270|start 0; frames 60; keys {down right}; frames 30
skatepond-bag|skatepond|480x270|start 3; cardOff $g(card); keys {right down}
skatepond-tap|skatepond|480x270|start 1; cardOff $g(card); tap 182 154; frames 12
skatepond-picker|skatepond|480x270|toy_restore {unlocked 5 stars {0 3 1 3 2 2 3 1}}; for {set n 0} {$n < 8} {incr n} { levelData $n }; picker 4
skatepond-iris|skatepond|480x270|start 17; frames 20
skatepond-jade|skatepond|480x270|start 21; cardOff $g(card); keys {down}
skatepond-violet|skatepond|480x270|start 34; cardOff $g(card); frames 120
skatepond-phone|skatepond|340x600|set toy(touch) 1; start 10; cardOff $g(card); frames 60
lamplighter-tabs|lamplighter|480x270|start 1; frames 30
lamplighter-lamp|lamplighter|480x270|start 0; frames 130; toy_input right press; frames 92; toy_input right release; frames 6
lamplighter-night|lamplighter|480x270|start 2; frames 150; set g(dark) 0.8; paint 0; frames 2
lamplighter-run|lamplighter|480x270|set toy(seed) 7; runStart; walk 420
lamplighter-street|lamplighter|480x270|playLevel 18; walk 260
lamplighter-picker|lamplighter|480x270|toy_restore {unlocked 5 best {0 21.4 1 30.2 2 44.9}}; picker 5
lamplighter-phone|lamplighter|phone 844x390|playLevel 7; walk 200
tinmoon-play|tinmoon|480x270|start 1; set heat 0.8; frames 150; set heat 0.5; frames 40
tinmoon-sky|tinmoon|480x270|start 24; flyPlan [lindex [skyOf 24] 5] 500
tinmoon-landed|tinmoon|480x270|start 9; flyPlan [lindex [skyOf 9] 5] 3000; frames 20
tinmoon-picker|tinmoon|480x270|toy_restore {unlocked 5 best {0 1210 1 980 2 760}}; picker 5
tinmoon-phone|tinmoon|phone 844x390|start 3; set heat 0.7; frames 200
EOF
for page in "$root"/docs/widgets/*.md "$root"/docs/toys.md "$root"/docs/flex.md "$root"/docs/platforms/linux/*.md "$root"/docs/games/*/*.md; do
    grep -o '<!-- widget: [a-z0-9-]*' "$page" | sed 's/<!-- widget: //' | while read -r name; do
        {
            echo 'wm geometry . 360x240'
            awk -v name="$name" '
                index($0, "<!-- widget: " name ";") == 1 { on = 1; shot = $0; sub(/.*shot: /, "", shot); sub(/ -->.*/, "", shot); next }
                on == 1 && /^```tcl/ { on = 2; next }
                on == 2 && /^```/ { print "update"; print shot; exit }
                on == 2 { print }
            ' "$page"
        } >"$snippet"
        for scheme in light dark; do
            flag=""
            [ "$scheme" = dark ] && flag="--dark"
            file="$out/widget-$name-$scheme.png"
            if ! ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless $flag --scale 2 \
                --exit-after-frames 2 --screenshot "$file" "$snippet" >/dev/null 2>"$log" || grep -v -e '^frames: ' -e '^ztk: slow frame ' "$log" | grep -q .; then
                echo "error: the widget $name of $page failed:" >&2
                cat "$log" >&2
                exit 1
            fi
            echo "wrote $file ($(wc -c <"$file") bytes)"
        done
    done
done

# The observe panel (ztk top) with the recorded snapshots of
# tests/top/fixture.jsonl, as observe-VIEW-light.png and -dark.png.
for view in overview frames; do
    for scheme in light dark; do
        flag=""
        [ "$scheme" = dark ] && flag="--dark"
        file="$out/observe-$view-$scheme.png"
        if ! ZTK_NO_ANIMATION=1 timeout 60 "$ztk" --headless $flag --scale 2 \
            --exit-after-frames 4 --screenshot "$file" top -fixture "$root/tests/top/fixture.jsonl" -freeze 60 -view "$view" >/dev/null 2>"$log" \
            || grep -v -e '^frames: ' -e '^ztk: slow frame ' "$log" | grep -q .; then
            echo "error: ztk top -view $view failed:" >&2
            cat "$log" >&2
            exit 1
        fi
        echo "wrote $file ($(wc -c <"$file") bytes)"
    done
done
