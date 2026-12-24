#!/usr/bin/env bash
# tools/drive.sh from end to end: a real program, a real (virtual) window and
# real pixels. Needs Xvfb, SDL2 and an EigenScript with gfx.
set -uo pipefail
cd "$(dirname "$0")/.."
KIT=$PWD
APP=$PWD/tests/fixtures/drive/app.eigs
# below its project's root, which its eigs.json marks
DEEP=$PWD/tests/fixtures/drive_root/tools/deep.eigs
MEMORY=$PWD/tests/fixtures/drive_root/tools/memory.eigs
EIGENSCRIPT=$(command -v "${EIGENSCRIPT:-eigenscript}") || { echo "FAIL no EigenScript binary; set EIGENSCRIPT"; exit 2; }
export EIGENSCRIPT PYTHONDONTWRITEBYTECODE=1
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
bad=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; shift; printf '     %s\n' "$@"; bad=1; }
drive() { # name tape options... -- program args...
    local name=$1 began=$SECONDS; printf "$2" >"$T/$name.tape"; shift 2
    "$KIT/tools/drive.sh" -s 320x240 -l 20 -t "$T/$name.tape" -o "$T/$name" "$@" >"$T/$name.out" 2>&1
    echo $? >"$T/$name.rc"
    echo $((SECONDS - began)) >"$T/$name.took"
}
pixel() { # picture x y -> r,g,b
    python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
import frames
w, h, rgb = frames.read(sys.argv[2])
at = (int(sys.argv[4]) * w + int(sys.argv[3])) * 3
print(*rgb[at:at + 3], sep=",")' "$KIT/tools" "$1" "$2" "$3"
}
same() { python3 "$KIT/tools/frames.py" diff "$1" "$2" 2>&1; }
says() { grep -qF "$2" "$T/$1.out" && echo yes || echo no; }
want() { # label got wanted
    if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "got  $2" "want $3"; fi
}

listing() { (cd tests/fixtures && find drive drive_root | sort && find drive drive_root -type f -exec cksum {} + | sort); }
before=$(listing)
STORY='2 shot start\n+3 hold right 30\n+40 shot moved\n+0 click 30 50\n+2 shot clicked\n+1 down shift\n+0 key s\n+0 up shift\n+1 key s\n+1 wheel -2\n+1 resize 80 120\n+2 shot narrow\n+200 quit\n'
drive story "$STORY" "$APP" &
drive again "$STORY" "$APP" &
drive every "$STORY" -a "$APP" &
drive seed7 "$STORY" -r 7 "$APP" &
wait
drive reads '5 shot a\n9 quit\n' "$APP" read &
drive reads_all '5 shot a\n9 quit\n' -a "$APP" read &
drive reads_black '5 shot a\n9 quit\n' -b "$APP" read &
drive fails '5 shot a\n9 quit\n' "$APP" fail &
drive early '5 quit\n90 shot never\n' "$APP" &
drive deep '5 shot a\n9 quit\n' "$DEEP" &
wait
drive verb '# a comment\n5 jump\n' "$APP" &
drive order '9 quit\n5 key a\n' "$APP" &
drive number '5 click 10 ten\n' "$APP" &
drive count '5 click 10\n' "$APP" &
drive key '5 key a\n+1 hold enter 3\n9 quit\n' "$APP" &
drive readme "$(sed -n '/^2 shot menu$/,/^```$/p' README.md | sed '$d')\n" "$APP" &
drive hangs '5 shot a\n9 quit\n' -l 2 "$APP" hang &
wait

# a project whose folders are links that lead out of it, or nowhere
mkdir "$T/linked"
cp -R tests/fixtures/drive_root "$T/shared"
cp "$T/shared/eigs.json" "$DEEP" "$MEMORY" "$T/linked/"
ln -s ../shared/src "$T/linked/src"
ln -s "$T/shared/saves" "$T/linked/saves"
ln -s nowhere "$T/linked/broken"
drive link '5 shot a\n9 quit\n' "$T/linked/deep.eigs" &
drive link_save '5 shot a\n9 quit\n' "$T/linked/memory.eigs" &
# three starts of a program that saves; the last two share a folder
drive save1 '5 shot a\n9 quit\n' "$MEMORY" &
drive save2 '5 shot a\n9 quit\n' -k "$T/kept" "$MEMORY"
drive save3 '5 shot a\n9 quit\n' -k "$T/kept" "$MEMORY"
wait

want "the story runs clean" "$(cat "$T/story.rc")" 0
[ "$(cat "$T/story.rc")" = 0 ] || { cat "$T/story.out"; echo "drive: FAILED"; exit 1; }
want "four pictures and a sheet" "$(ls "$T/story" | tr '\n' ' ')" "01-start.png 02-moved.png 03-clicked.png 04-narrow.png sheet.png "
want "the square starts at 20" "$(pixel "$T/story/01-start.png" 21 50) $(pixel "$T/story/01-start.png" 41 50)" "0,200,0 0,0,40"
want "holding a key for 30 frames moves it 30" "$(pixel "$T/story/02-moved.png" 49 50) $(pixel "$T/story/02-moved.png" 50 50) $(pixel "$T/story/02-moved.png" 69 50) $(pixel "$T/story/02-moved.png" 70 50)" "0,0,40 0,200,0 0,200,0 0,0,40"
want "a click arrives" "$(pixel "$T/story/03-clicked.png" 55 50)" "255,200,0"
want "a resize arrives" "$(pixel "$T/story/04-narrow.png" 79 112) $(pixel "$T/story/04-narrow.png" 90 112)" "200,200,200 0,0,40"
want "the program heard every step once" "$(grep -E 'pressed|shifted|wheel|key' "$T/story.out" | tr '\n' ' ')" "pressed at 30,50 key '' 225 shifted wheel -2 "
# quit falls on frame 253, is heard while frame 254 is made, and each frame is
# 1 ms of drawing and the 15 ms the program asks to wait: 254 * 16
want "time is 16 ms a frame" "$(grep -oE 'after [0-9]+ ms' "$T/story.out")" "after 4064 ms"
for n in 01-start 02-moved 03-clicked 04-narrow; do
    want "$n is the same on a second run" "$(same "$T/story/$n.png" "$T/again/$n.png")" identical
    want "$n is the same when every frame is drawn" "$(same "$T/story/$n.png" "$T/every/$n.png")" identical
done
dice() { grep -oE 'dice [0-9]+' "$T/$1.out" || echo "no dice in $1"; }
want "the same seed rolls the same dice" "$(dice story)" "$(dice again)"
if [ "$(dice story)" != "$(dice seed7)" ]; then ok "another seed rolls others"; else no "another seed rolls others" "both $(dice story)"; fi
want "reading pixels of an undrawn frame is refused" "$(cat "$T/reads.rc") $(says reads 'gfx_read at frame 2, which has no picture and was not drawn')" "1 yes"
want "and allowed when every frame is drawn" "$(cat "$T/reads_all.rc")" 0
want "or when it may be black where nothing was drawn" "$(cat "$T/reads_black.rc") $(says reads_black 'read 0,0,40 0,0,0')" "0 yes"
want "a program that fails is a failure" "$(cat "$T/fails.rc") $(says fails 'the program failed')" "1 yes"
want "one that hangs is stopped, and that is said" "$(cat "$T/hangs.rc") $(says hangs 'stopped after 2 s')" "124 yes"
want "and does not keep anybody waiting" "$([ "$(cat "$T/hangs.took")" -lt 20 ] && echo yes || cat "$T/hangs.took")" yes
want "a picture that was never taken is a failure" "$(cat "$T/early.rc") $(says early '0 of 1 picture')" "3 yes"
want "a program in a subfolder reads files from its project's root" "$(cat "$T/deep.rc") $(says deep 'deep: done') $(pixel "$T/deep/01-a.png" 5 5)" "0 yes 120,0,0"
want "an unknown verb is named by line" "$(cat "$T/verb.rc") $(says verb "tape line 2: no verb 'jump'")" "1 yes"
want "steps out of order are named by line" "$(cat "$T/order.rc") $(says order 'tape line 2: frame 5 is before frame 9')" "1 yes"
want "a word that is not a number is named by line" "$(cat "$T/number.rc") $(says number "tape line 1: 'ten' is not a number")" "1 yes"
want "a key the runtime does not know is named by line" "$(cat "$T/key.rc") $(says key "tape line 2: no key 'enter'")" "1 yes"
want "the tape in the README is played" "$(cat "$T/readme.rc") $(ls "$T/readme" | tr '\n' ' ')$(grep -E 'pressed|key' "$T/readme.out" | tr '\n' ' ')" "0 01-menu.png 02-fighting.png sheet.png key 'return' 40 key 'w' 26 pressed at 480,300 "
want "a missing word is named by line" "$(cat "$T/count.rc") $(says count "tape line 1: 'click' takes 2 to 3")" "1 yes"
"$KIT/tools/drive.sh" -o "$T/story" "$APP" >"$T/reuse.out" 2>&1
want "a used output directory is refused" "$? $(says reuse 'is not empty')" "2 yes"
starts() { grep -oE '^start [0-9]+' "$T/$1.out"; }
want "what a program saves is gone after a run" "$(starts save1) $(starts save2) $(says save1 'wrote 2 file(s), gone now')" "start 8 start 8 yes"
want "and named" "$(says save1 'notes/last saves/starts')" yes
want "with -k the next run finds it" "$(starts save3) $(cat "$T/kept/saves/starts") $(says save3 "kept in $T/kept")" "start 9 9 yes"
want "and what it renames there is renamed" "$(cd "$T/kept" && find . -type f | sort | tr '\n' ' ')$(says save3 'notes/older saves/starts')" "./notes/older ./saves/starts yes"
want "a link out of the project can be read through" "$(cat "$T/link.rc") $(says link 'deep: done')" "0 yes"
want "but not written through" "$(starts link_save) $(cat "$T/shared/saves/starts")" "start 8 7"
DRIVE_COPY_MB=0 "$KIT/tools/drive.sh" -o "$T/big" "$APP" >"$T/big.out" 2>&1
want "a project too big to copy is refused" "$? $(says big 'too much to copy')" "2 yes"
want "a program that writes nothing is not said to" "$(says story 'the program wrote')" no
want "errors name the project's files, not the copy" "$(says fails "$(basename "$APP")") $(says fails '/app/app.eigs')" "yes no"
want "nothing in the program's folder is new or changed" "$(listing)" "$before"
[ $bad = 0 ] && echo "drive: all passed" || echo "drive: FAILED"
exit $bad
