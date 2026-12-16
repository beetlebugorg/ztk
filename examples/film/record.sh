#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Records the film to a 1080p MP4 with its soundtrack, on Windows
# with ffmpeg's gdigrab. ztk draws with the GPU, so this grabs the
# screen area of the window rather than the window by title.
#
#     ./record.sh out.mp4 [X Y]
#
# X and Y are the screen pixels of the top left of the window's client
# area (default 70 105: a window at +40+40 at 150% scale).
set -e
out=${1:-film.mp4}; x=${2:-70}; y=${3:-105}
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
# ztk on Windows reads FILM_T0 as a Windows path.
command -v cygpath >/dev/null && tmp=$(cygpath -m "$tmp")
FILM_T0="$tmp/t0" ztk --allow audio,env "$here/main.tcl" &
until [ -s "$tmp/t0" ]; do sleep 0.05; done
start=$(date +%s%3N)
ffmpeg -y -loglevel error -f gdigrab -framerate 60 -offset_x "$x" -offset_y "$y" \
    -video_size 1920x1080 -draw_mouse 0 -i desktop -t 60 \
    -c:v libx264 -preset veryfast -crf 18 "$tmp/video.mp4" < /dev/null
wait
off=$(( $(tr -d '\r' < "$tmp/t0") - start ))
ztk --headless --allow audio "$here/soundtrack.tcl" "$tmp/music.wav" "$off"
ffmpeg -y -loglevel error -i "$tmp/video.mp4" -i "$tmp/music.wav" \
    -af loudnorm=I=-14:TP=-1 -c:v libx264 -preset slow -crf 23 \
    -pix_fmt yuv420p -c:a aac -b:a 192k -shortest "$out" < /dev/null
rm -rf "$tmp"
echo "$out"
