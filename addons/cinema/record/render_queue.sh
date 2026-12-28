#!/usr/bin/env bash
# Renders the Cinema add-on's render queue (addons/cinema/README.md):
#   bash addons/cinema/record/render_queue.sh [--queue=FILE] [--godot=EXE] [--wait-pid=PID]
# The queue (default cinematics/render_queue.txt) holds one job a line,
#   state|sequence|WxH|fps|subframes|mp4 or png|out
# (written by the sequencer's Render panel, cinema_render.gd). Each queued job
# is rendered with record_cinematic.sh and marked done or failed; jobs added
# while it runs are picked up too. --godot: the Godot binary (else $GODOT or
# godot on PATH). --wait-pid: first wait for that process (the game that
# started it) to close.

cd "$(dirname "$0")/../../.." || exit 1
Q=cinematics/render_queue.txt
for a in "$@"; do
	case "$a" in
	--queue=*) Q="${a#--queue=}" ;;
	--godot=*) export GODOT="${a#--godot=}" ;;
	--wait-pid=*)
		P="${a#--wait-pid=}"
		echo "Waiting for the game (pid $P) to close..."
		while tasklist //FI "PID eq $P" 2>/dev/null | grep -q " $P "; do sleep 2; done
		;;
	esac
done
[ -f "$Q" ] || { echo "No queue ($Q)"; exit 0; }

set_state() { # line number, new state
	sed -i "$1s/^[a-z]*|/$2|/" "$Q"
}

FAILED=0
while true; do
	N=$(grep -n "^queued|" "$Q" | head -1 | cut -d: -f1)
	[ -n "$N" ] || break
	IFS='|' read -r _ SEQ RES FPS SUB MODE OUT < <(sed -n "${N}p" "$Q" | tr -d '\r')
	set_state "$N" rendering
	echo "== Job $N: $SEQ, $RES, $FPS fps, $SUB sub-frames, $MODE -> $OUT ($(date +%H:%M))"
	if bash addons/cinema/record/record_cinematic.sh "$SEQ" "$OUT" "$RES" "$FPS" "$SUB" "$MODE"; then
		set_state "$N" done
	else
		set_state "$N" failed
		FAILED=$((FAILED + 1))
	fi
done
echo "Queue finished ($(date +%H:%M)), $FAILED failed"
[ "$FAILED" -eq 0 ]
