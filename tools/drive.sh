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
#   -b         a pixel read from a frame that is not drawn is black, for a
#              program that reads one only to wait until everything is painted
#   -r SEED    the random seed (default 1), so a tape replays the same game
#   -k DIR     keep what the program writes in DIR, and begin with what is there:
#              two runs with the same DIR are two starts of the same program.
#              A file of DIR that it deletes or renames is gone from DIR, too;
#              one of the project comes back
#   -q         do not repeat the program's own output
#
# The program runs from its project's root, the nearest folder at or above it
# with an eigs.json, and from its own folder when there is none. It runs in a
# copy of that folder, so your files stay as they are. What it wrote there is
# named at the end, and gone unless you gave -k: a game that saves will not
# remember the last run without it.
#
# Needs Xvfb and Python 3. Nothing appears on your screen, and no time is slept
# through: a minute of play takes as long as it takes to compute. Exit status is
# the program's own, 3 when it ended without any picture the tape asked for, 2
# when it could not start, and 124 when it had to be stopped (-l).
set -euo pipefail

usage() { sed -n '2,/^set /p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2; }
die() { echo "drive.sh: $*" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")/.." && pwd)
TAPE= OUT=drive-out KEEP= SIZE=1280x800 LIMIT=60 QUIET=0 ALL=0 BLANK=0 SEED=1 BIN=${EIGENSCRIPT:-eigenscript}
while getopts "t:o:s:l:e:r:k:abqh" opt; do
    case $opt in
        t) TAPE=$OPTARG ;; o) OUT=$OPTARG ;; s) SIZE=$OPTARG ;; l) LIMIT=$OPTARG ;;
        e) BIN=$OPTARG ;; a) ALL=1 ;; b) BLANK=1 ;; r) SEED=$OPTARG ;; k) KEEP=$OPTARG ;; q) QUIET=1 ;; *) usage ;;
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
shopt -s dotglob nullglob
FILES=()
for f in "$ROOT"/*; do [ "${f##*/}" = .git ] || FILES+=("$f"); done
shopt -u dotglob nullglob
# what links lead to counts too: it is copied as well
MB=$(($( (du -skcL "${FILES[@]}" 2>/dev/null || true) | tail -1 | cut -f1) / 1024))
[ "$MB" -lt "${DRIVE_COPY_MB:-1024}" ] || die "$ROOT holds $MB MB, too much to copy: put an eigs.json beside the program to make that folder its project, or raise DRIVE_COPY_MB"
if [ -n "$KEEP" ]; then mkdir -p "$KEEP"; KEEP=$(cd "$KEEP" && pwd); fi

WORK=$(cd "$(mktemp -d)" && pwd -P)
XPID=
cleanup() {
    [ -z "$XPID" ] || { kill "$XPID" 2>/dev/null; wait "$XPID" 2>/dev/null; } || true
    rm -rf "$WORK"
}
trap cleanup EXIT

# The program finds its files from the root, and so must the wrapper. In a copy
# it can write what it likes. Links to it would not do: a program that saves
# into a folder that is there already would save into the project.
mkdir "$WORK/app" "$WORK/shots"
cp -Rp "${FILES[@]}" "$WORK/app/"
# Nor would a link that leads out of the copy: what it leads to takes its place.
# One that is broken in the project stays broken here.
find "$WORK/app" -type l >"$WORK/links"
while IFS= read -r link; do
    from=$ROOT/${link#"$WORK/app/"}
    case $(readlink -f "$link" || true) in
        "$WORK/app/"*) [ ! -e "$link" ] || continue ;;
    esac
    if [ -e "$from" ]; then rm "$link"; cp -RLp "$from" "$link"; fi
done <"$WORK/links"
files_in() { (cd "$1" && find . -type f | sed 's|^\./||' | LC_ALL=C sort); }
: >"$WORK/kept"
if [ -n "$KEEP" ]; then
    files_in "$KEEP" >"$WORK/kept"
    cp -Rp "$KEEP/." "$WORK/app/"
fi
if [ -n "$TAPE" ]; then cp "$TAPE" "$WORK/tape"; else printf '1 shot\n2 quit\n' >"$WORK/tape"; fi
printf 'load_file of "%s"\nseed_random of %s\nGFX_DRIVE.all is %s\nGFX_DRIVE.blank is %s\ngfx_drive_tape of (read_text of "%s")\nload_file of "%s"\n' \
    "$HERE/gfx_drive.eigs" "$SEED" "$ALL" "$BLANK" "$WORK/tape" "${PROG#"${ROOT%/}/"}" >"$WORK/app/.gfx_drive_main.eigs"

mkfifo "$WORK/display"
Xvfb -displayfd 3 -screen 0 "${SIZE}x24" -nolisten tcp 3>"$WORK/display" >"$WORK/xvfb.log" 2>&1 &
XPID=$!
read -r -t 20 DISPLAY_NUMBER <"$WORK/display" || die "Xvfb did not start: $(tail -1 "$WORK/xvfb.log")"

rc=0 began=$SECONDS
files_in "$WORK/app" >"$WORK/had"
touch "$WORK/began"
# (the braces are for what the shell says when it has to be killed)
{ (
    cd "$WORK/app"
    exec env -u WAYLAND_DISPLAY DISPLAY=":$DISPLAY_NUMBER" SDL_VIDEODRIVER=x11 SDL_AUDIODRIVER=dummy \
        LIBGL_ALWAYS_SOFTWARE=1 EIGS_GFX_DUMP="$WORK/shots" \
        timeout -k 2 "$LIMIT" "$BIN" .gfx_drive_main.eigs "$@" </dev/null
) >"$WORK/out" 2>&1 || rc=$?; } 2>/dev/null
# SDL takes a request to end for an event, and a program that hangs reads none: it
# is killed two seconds later. (One that is killed earlier was not killed for that.)
if [ "$rc" = 137 ] && [ $((SECONDS - began)) -ge "${LIMIT%%[!0-9]*}" ]; then rc=124; fi
# the copy is nobody's business: name files as they are called in the project
if [ "$QUIET" = 0 ] || [ "$rc" != 0 ]; then sed "s|$WORK/app/||g" "$WORK/out"; fi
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
# a file that was renamed is as old as before: a new name counts as written
wrote=$({
    cd "$WORK/app" && find . -type f -newer "$WORK/began" | sed 's|^\./||'
    files_in "$WORK/app" | LC_ALL=C comm -13 "$WORK/had" -
} | sort -u)
while IFS= read -r f; do
    [ -e "$WORK/app/$f" ] || rm -f "$KEEP/$f"
done <"$WORK/kept"
if [ -n "$wrote" ]; then
    where="gone now; -k DIR keeps them for the next run"
    if [ -n "$KEEP" ]; then
        where="kept in $KEEP"
        while IFS= read -r f; do
            mkdir -p "$KEEP/$(dirname "$f")"
            cp -p "$WORK/app/$f" "$KEEP/$f"
        done <<<"$wrote"
    fi
    echo "drive.sh: the program wrote $(printf '%s\n' "$wrote" | wc -l | tr -d ' ') file(s), $where: $(printf '%s\n' "$wrote" | head -5 | paste -sd' ' -)"
fi
echo "drive.sh: ${#shots[@]} of $want picture(s) in $OUT"
if [ "$rc" = 0 ] && [ ${#shots[@]} -lt "$want" ]; then rc=3; fi
exit "$rc"
