#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Makes the film's sound: downloads the sound effects (CC0, see
# sources.txt), takes the music from a file you give it, cuts and
# converts all to 48 kHz stereo 16-bit WAV here, then writes beat.tcl
# and envelope.tcl with analyze.py. Needs curl, ffmpeg, and python with
# numpy and scipy.
#
# Pixabay allows no scripted downloads, so download the music yourself
# from its page in sources.txt ("Summer Party" by kulakovka) and run
#     sh fetch.sh path/to/kulakovka-summer-party-620566.mp3
set -e
music=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
[ -f "$music" ] || { echo "usage: sh fetch.sh SUMMER-PARTY.mp3" >&2; exit 1; }
cd "$(dirname "$0")"
mkdir -p src
AO="https://archive.org/download"

get() {   # get FILE URL
    [ -s "src/$1" ] || curl -sfL -o "src/$1" "$2"
}
get typing.flac  "$AO/Designers-Choice-Collection-Computers/COMPUTERS/KEYBOARD%20%26%20MOUSE/CMPTKey-Blue%20Snowball%20Microphone%2C%20CU_Typing_Nicholas%20Judy_DC01.flac"
get mouse.flac   "$AO/Designers-Choice-Collection-Computers/COMPUTERS/KEYBOARD%20%26%20MOUSE/CMPTKey-Blue%20Snowball%20Microphone_Logitech%20M185%20Mouse%2C%20Clicking_Nicholas%20Judy_DC01.flac"
get shutter.flac "$AO/CameraShutterSound/shutter.flac"
get ding.flac    "$AO/Designers-Choice-Collection-Bells/BELLS/HANDBELL/BELLHand-Blue%20Snowball%20Microphone%2C%20CU_Ding_Nicholas%20Judy_TDC.flac"
get timer.flac   "$AO/Designers-Choice-Collection-Bells/BELLS/HANDBELL/BELLHand-Blue%20Snowball%20Microphone%2C%20CU_Timer%20Ding_Nicholas%20Judy_TDC.flac"
get whoosh.flac  "$AO/Designers-Choice-Collection-Swooshes/SWOOSHES/WHOOSH/WHSH-CU_Fly%20By%2C%20Short_The%20Designer%27s%20Choice_GNRL3.flac"
get expl.flac    "$AO/Designers-Choice-Collection-Explosions/EXPLOSIONS/MISC/EXPLMisc-CU_Explosion_Nicholas%20Judy_TDC.flac"

FMT="-ar 48000 -ac 2 -c:a pcm_s16le"
# cut OUT IN START LEN FILTERS PEAK: a piece of IN, filtered, then
# scaled so its loudest sample sits at PEAK dBFS.
cut() {
    ffmpeg -v error -y -ss "$3" -t "$4" -i "src/$2" -af "$5" $FMT "src/tmp.wav"
    max=$(ffmpeg -i src/tmp.wav -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \(-*[0-9.]*\) dB.*/\1/p')
    ffmpeg -v error -y -i src/tmp.wav -af "volume=$(awk "BEGIN{print $6 - ($max)}")dB" $FMT "$1"
    rm -f src/tmp.wav
}
# The music: Summer Party at 122 BPM (a bar is 1.967213 s). Source
# downbeats D(k) = 33.730 + (k - 17) * 1.967213 s; bar 17 is its drop.
# Film downbeats are 1.656 + j * 1.967213 s, so the drop (j = 20) is at
# 41.000 s and the first kick section starts on the downbeat nearest
# 2.6 s. Three pieces, each cut on bar lines with 10 ms fades:
#   film  0.000- 1.656  src 12.402-14.058  end of the soft intro
#   film  1.656-13.459  src 88.812-100.615  6 bars of full groove
#   film 13.459-61.000  src  6.189-53.730  intro bars 3-7, the
#                       9-bar build from bar 8, the drop at 41.000
# Fade up over 0-2.6 s, ring out 55.5-60.5 s, 61 s long.
ffmpeg -v error -y -i "$music" -filter_complex \
"[0:a]asplit=3[i0][i1][i2];\
[i0]atrim=12.402:14.058,asetpts=N/SR/TB,afade=t=out:st=1.646:d=0.010[a];\
[i1]atrim=88.812:100.615,asetpts=N/SR/TB,afade=t=in:d=0.010,afade=t=out:st=11.793:d=0.010[b];\
[i2]atrim=start=6.189,asetpts=N/SR/TB,afade=t=in:d=0.010[c];\
[a][b][c]concat=n=3:v=0:a=1,atrim=0:61,\
afade=t=in:st=0:d=2.6:curve=qsin,afade=t=out:st=55.5:d=5:curve=qsin,apad=whole_dur=61[m]" \
    -map "[m]" $FMT src/edit.wav
cut music.wav edit.wav 0 61 "anull" -1.5
cut sfx-click.wav   mouse.flac   15.700 0.10 "afade=t=out:st=0.06:d=0.04" -6
cut sfx-key.wav     typing.flac  2.935  0.10 "afade=t=out:st=0.06:d=0.04" -6
cut sfx-shutter.wav shutter.flac 1.180  0.32 "afade=t=out:st=0.24:d=0.08" -6
cut sfx-chime.wav   timer.flac   0      0.505 "afade=t=out:st=0.35:d=0.15" -6
cut sfx-ding.wav    ding.flac    0.020  0.84 "afade=t=out:st=0.6:d=0.24" -6
cut sfx-whoosh.wav  whoosh.flac  0      0.754 "afade=t=out:st=0.6:d=0.15" -6
cut sfx-impact.wav  expl.flac    0.030  4.29 "lowpass=f=5000,bass=g=4:f=80,afade=t=out:st=1.5:d=2.79" -3

python analyze.py music.wav 122 41000 .
