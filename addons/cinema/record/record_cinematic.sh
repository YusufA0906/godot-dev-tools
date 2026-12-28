#!/usr/bin/env bash
# Records a cinematic sequence to an mp4 or PNG frames + WAV (Cinema add-on,
# addons/cinema/README.md):
#   bash addons/cinema/record/record_cinematic.sh [sequence.tres] [out] [WxH] [fps] [subframes] [mp4|png]
# Defaults: the first sequence, recordings/<name>.mp4, 1920x1080, 60, 8
# sub-frames (motion blur, 180 degree shutter; 1 = off), mp4.
# png: out is a folder (default recordings/<name>_png/) that gets
# frame########.png + frame.wav, for editing elsewhere.
# Godot's Movie Maker renders every frame at a fixed step (smooth even when a
# frame takes far longer than real time). With a native CinemaFrameWriter in
# the project, frames are kept from the first real one (no loading, no
# pre-roll) and sub-frames are blended; without one, Godot's own PNG writer
# keeps every frame and there is no motion blur. ffmpeg then encodes H.264 +
# AAC. Needs a window (not headless) and ffmpeg (on PATH or C:/ffmpeg/bin).
# GODOT: the Godot binary (default: godot on PATH). Close other Godot
# instances first: a recording is slow (sub-frames multiply the time).

GODOT="${GODOT:-godot}"
FFMPEG="${FFMPEG:-$(command -v ffmpeg || echo C:/ffmpeg/bin/ffmpeg.exe)}"
cd "$(dirname "$0")/../../.." || exit 1
SEQ="${1:-}"
NAME="$(basename "${SEQ:-sequence}" .tres)"
RES="${3:-1920x1080}"
FPS="${4:-60}"
SUB="${5:-8}"
MODE="${6:-mp4}"
if [ "$MODE" = png ]; then OUT="${2:-recordings/${NAME}_png}"; else OUT="${2:-recordings/$NAME.mp4}"; fi
FRAMES="${TMP:-/tmp}/cinema_frames/$NAME"
rm -rf "$FRAMES"
mkdir -p "$FRAMES" "$(dirname "$OUT")"
[ -f recordings/.gdignore ] || { mkdir -p recordings; : > recordings/.gdignore; }

WRITER="${CINEMA_WRITER:-$("$GODOT" --headless --path . --script res://addons/cinema/record/probe_writer.gd 2>/dev/null | grep -o "CINEMA_WRITER [a-z]*" | cut -d' ' -f2)}"
if [ "$WRITER" = native ]; then
	MOVIE="$FRAMES/frame.cine"
else
	MOVIE="$FRAMES/frame.png"
	[ "$SUB" -gt 1 ] && echo "No native CinemaFrameWriter: recording without motion blur"
	SUB=1
fi

# Movie Maker writes frames at the project's base size, not the window's:
# --resolution and even --fullscreen gave the base size. An override.cfg for
# this run only sets the base size; removed again on exit.
if [ -f override.cfg ]; then
	echo "override.cfg already exists: not touching it (move it away to record)"
	exit 1
fi
printf '[display]

window/size/viewport_width=%s
window/size/viewport_height=%s
' "${RES%x*}" "${RES#*x}" > override.cfg
trap 'rm -f override.cfg' EXIT
RATE=$((FPS * SUB))
echo "Recording ${SEQ:-the first sequence} at $RES, $FPS fps, $SUB sub-frames ($RATE rendered a second) -> $FRAMES"
"$GODOT" --path . --write-movie "$MOVIE" --fixed-fps "$RATE" --resolution "$RES" \
	--script res://addons/cinema/record/record_cinematic.gd -- $SEQ "--size=$RES" "--subframes=$SUB" "--shutter=0.5" > "$FRAMES/godot.log" 2>&1
grep -E "^CINEMA|^RESULT|SCRIPT ERROR" "$FRAMES/godot.log"
N=$(ls "$FRAMES"/frame*.png 2>/dev/null | wc -l)
if ! grep -q "^RESULT OK" "$FRAMES/godot.log" || [ "$N" -eq 0 ]; then
	echo "The recording failed (log: $FRAMES/godot.log)"
	exit 1
fi
# Godot's own writer: the frames before the sequence started go.
SKIP=$(grep -o "^CINEMA skip [0-9]*" "$FRAMES/godot.log" | cut -d' ' -f3)
if [ -n "$SKIP" ] && [ "$SKIP" -gt 0 ]; then
	for ((i = 0; i < SKIP; i++)); do rm -f "$FRAMES/$(printf 'frame%08d.png' "$i")"; done
	i=0
	for f in $(ls "$FRAMES"/frame*.png | sort); do
		mv "$f" "$FRAMES/$(printf 'frame%08d.png' "$i").tmp"
		i=$((i + 1))
	done
	for f in "$FRAMES"/*.tmp; do mv "$f" "${f%.tmp}"; done
	"$FFMPEG" -y -loglevel error -ss "$(awk "BEGIN { print $SKIP / $RATE }")" -i "$FRAMES/frame.wav" "$FRAMES/trim.wav" 		&& mv "$FRAMES/trim.wav" "$FRAMES/frame.wav"
	N=$i
	echo "Dropped the $SKIP frames before the sequence started"
fi
if [ "$MODE" = png ]; then
	rm -rf "$OUT"
	mkdir -p "$OUT"
	mv "$FRAMES"/frame*.png "$FRAMES/frame.wav" "$OUT"/
	echo "Wrote $OUT ($N frames + frame.wav, $FPS fps)"
	exit 0
fi
"$FFMPEG" -y -loglevel error -framerate "$FPS" -i "$FRAMES/frame%08d.png" -i "$FRAMES/frame.wav" \
	-map 0:v -map 1:a -c:a aac -b:a 192k -shortest \
	-c:v libx264 -crf 16 -preset slow -pix_fmt yuv420p -movflags +faststart "$OUT" || exit 1
# The frames are GBs: gone once the video is made (the log stays).
rm -f "$FRAMES"/frame*.png "$FRAMES/frame.wav"
echo "Wrote $OUT ($N frames, $FPS fps)"
