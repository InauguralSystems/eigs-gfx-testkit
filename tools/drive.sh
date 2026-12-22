#!/usr/bin/env bash
# drive.sh — play a gfx program from a script of input, headless, and keep
# pictures of it.
#
#   tools/drive.sh [options] PROGRAM.eigs [program args...]
#
#   -t FILE    the tape (see gfx_drive.eigs); without one the program runs for
#              two frames and the first is kept
#   -o DIR     where the pictures go (default: ./drive-out); must be empty or new
#   -s WxH     size of the virtual screen (default 1280x800)
#   -l SECS    give up after this long (default 60)
#   -e BINARY  the EigenScript to run (default: $EIGENSCRIPT, then `eigenscript`)
#   -a         draw every frame, not only the ones with a picture; needed when
#              the program paints over the last frame or reads pixels back
#   -r SEED    the random seed (default 1), so a tape replays the same game
#   -q         do not repeat the program's own output
#
# The program runs from its project's root, the nearest folder at or above it
# with an eigs.json, and from its own folder when there is none.
#
# Needs Xvfb and Python 3. Nothing appears on your screen, nothing is written
# beside the program, and no time is slept through: a minute of play takes as
# long as it takes to compute. Exit status is the program's own, 3 when it
# ended without any picture the tape asked for, 2 when it could not start.
set -euo pipefail

usage() { sed -n '2,/^set /p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2; }
die() { echo "drive.sh: $*" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")/.." && pwd)
TAPE= OUT=drive-out SIZE=1280x800 LIMIT=60 QUIET=0 ALL=0 SEED=1 BIN=${EIGENSCRIPT:-eigenscript}
while getopts "t:o:s:l:e:r:aqh" opt; do
    case $opt in
        t) TAPE=$OPTARG ;; o) OUT=$OPTARG ;; s) SIZE=$OPTARG ;; l) LIMIT=$OPTARG ;;
        e) BIN=$OPTARG ;; a) ALL=1 ;; r) SEED=$OPTARG ;; q) QUIET=1 ;; *) usage ;;
    esac
done
shift $((OPTIND - 1))
[ $# -ge 1 ] || usage
PROG=$1; shift
[ -f "$PROG" ] || die "no program $PROG"
[ -z "$TAPE" ] || [ -f "$TAPE" ] || die "no tape $TAPE"
[[ "$SEED" =~ ^-?[0-9]+$ ]] || die "seed must be a whole number, got $SEED"
[[ "$SIZE" =~ ^[0-9]+x[0-9]+$ ]] || die "size must look like 1280x800, got $SIZE"
command -v Xvfb >/dev/null || die "Xvfb is not installed"
command -v "$BIN" >/dev/null || die "no EigenScript binary $BIN (use -e or EIGENSCRIPT)"
BIN=$(readlink -f "$(command -v "$BIN")")
mkdir -p "$OUT"
[ -z "$(ls -A "$OUT")" ] || die "$OUT is not empty; an old picture could pass for a new one"
OUT=$(cd "$OUT" && pwd)
APP=$(cd "$(dirname "$PROG")" && pwd)
ROOT=$APP
while [ "$ROOT" != / ] && [ ! -f "$ROOT/eigs.json" ]; do ROOT=$(dirname "$ROOT"); done
[ -f "$ROOT/eigs.json" ] || ROOT=$APP
PROG=$APP/$(basename "$PROG")

WORK=$(mktemp -d)
XPID=
cleanup() {
    [ -z "$XPID" ] || { kill "$XPID" 2>/dev/null; wait "$XPID" 2>/dev/null; } || true
    rm -rf "$WORK"
}
trap cleanup EXIT

# The program finds its files from the root, and so must the wrapper. A
# directory of links to the root (its eigs.json among them) gives both, and
# keeps new files the program writes there out of the project.
mkdir "$WORK/app" "$WORK/shots"
shopt -s dotglob nullglob
for f in "$ROOT"/*; do ln -s "$f" "$WORK/app/"; done
shopt -u dotglob nullglob
if [ -n "$TAPE" ]; then cp "$TAPE" "$WORK/tape"; else printf '1 shot\n2 quit\n' >"$WORK/tape"; fi
printf 'load_file of "%s"\nseed_random of %s\nGFX_DRIVE.all is %s\ngfx_drive_tape of (read_text of "%s")\nload_file of "%s"\n' \
    "$HERE/gfx_drive.eigs" "$SEED" "$ALL" "$WORK/tape" "${PROG#"${ROOT%/}/"}" >"$WORK/app/.gfx_drive_main.eigs"

mkfifo "$WORK/display"
Xvfb -displayfd 3 -screen 0 "${SIZE}x24" -nolisten tcp 3>"$WORK/display" >"$WORK/xvfb.log" 2>&1 &
XPID=$!
read -r -t 20 DISPLAY_NUMBER <"$WORK/display" || die "Xvfb did not start: $(tail -1 "$WORK/xvfb.log")"

rc=0
(
    cd "$WORK/app"
    exec env -u WAYLAND_DISPLAY DISPLAY=":$DISPLAY_NUMBER" SDL_VIDEODRIVER=x11 SDL_AUDIODRIVER=dummy \
        LIBGL_ALWAYS_SOFTWARE=1 EIGS_GFX_DUMP="$WORK/shots" \
        timeout "$LIMIT" "$BIN" .gfx_drive_main.eigs "$@" </dev/null
) >"$WORK/out" 2>&1 || rc=$?
if [ "$QUIET" = 0 ] || [ "$rc" != 0 ]; then cat "$WORK/out"; fi
[ "$rc" != 124 ] || echo "drive.sh: stopped after $LIMIT s (-l)" >&2

shopt -s nullglob
shots=("$WORK"/shots/*.ppm)
for s in "${shots[@]}"; do
    python3 "$HERE/tools/frames.py" png "$s" "$OUT/$(basename "$s" .ppm).png"
done
want=$(grep -cE '^[[:space:]]*[+0-9]+[[:space:]]+shot([[:space:]]|$)' "$WORK/tape" || true)
if [ ${#shots[@]} -gt 1 ]; then
    python3 "$HERE/tools/frames.py" sheet "$OUT/sheet.png" "${shots[@]}" >/dev/null
fi
echo "drive.sh: ${#shots[@]} of $want picture(s) in $OUT"
if [ "$rc" = 0 ] && [ ${#shots[@]} -lt "$want" ]; then rc=3; fi
exit "$rc"
