#!/usr/bin/env bash
# The kit as somebody has it who follows the README: a project of their own, the kit
# added with `--pkg add --dev`, and a test in a subfolder.
#
#  - `load_file of "gfx_testkit.eigs"` finds the package from there and drives the
#    real lib/ui.eigs, with the stubbed text metrics and with the toolkit's own.
#  - Every example in the README runs and prints what stands below it.
#  - The tools run from where they are installed.
set -uo pipefail
cd "$(dirname "$0")/.."
KIT=$PWD
EIGS=$(command -v "${EIGENSCRIPT:-eigenscript}") || { echo "FAIL no EigenScript binary; set EIGENSCRIPT"; exit 2; }
EIGS=$(readlink -f "$EIGS")
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
bad=0
check() { # name, expected, got
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; bad=1; fi
}

# The kit as it is now, in a repository with the tag that the README asks for.
ASKED=$(sed -n 's/^eigenscript --pkg add \(.*\) https:.* \(v[0-9.]*\)$/\1 \2/p' README.md)
TAG=${ASKED##* }
mkdir "$TMP/kit" "$TMP/project" "$TMP/project/test"
# (a copy that tools/plant.py made is no repository, and holds nothing else)
{ git ls-files -co --exclude-standard 2>/dev/null || find . -type f -printf '%P\n'; } | while IFS= read -r f; do
    [ ! -e "$f" ] || { mkdir -p "$TMP/kit/$(dirname "$f")" && cp -p "$f" "$TMP/kit/$f"; }
done
(cd "$TMP/kit" && git init -q . && git add -A && git -c user.name=t -c user.email=t@localhost commit -qm kit && git tag "$TAG") || exit 2
check "the README asks for the version that this is" "v$(python3 -c 'import json; print(json.load(open("eigs.json"))["version"])')" "$TAG"
cd "$TMP/project" || exit 2
echo '{"name": "consumer", "version": "0.0.0", "deps": {}}' >eigs.json
# shellcheck disable=SC2086 -- the words of the command, as the README has them
"$EIGS" --pkg add ${ASKED% *} "file://$TMP/kit" "$TAG" >"$TMP/out" 2>&1
check "it installs as the README says" 0 $?
check "as something for tests only" "gfx_testkit" "$(python3 -c 'import json; d = json.load(open("eigs.json")); print(*[k.split("/")[-1] for k in d["dev_deps"]], *d["deps"])' 2>&1)"
[ $bad = 0 ] || { cat "$TMP/out" eigs.json; exit 1; }

for metrics in true false; do
    cat >test/app_test.eigs <<UI
load_file of "gfx_testkit.eigs"
gfx_testkit_metrics of $metrics
load_file of "lib/ui.eigs"
clicks is {"n": 0}
define on_click(w) as:
    clicks.n is clicks.n + 1
    return null
b is button of ["b1", 10, 20, 80, 30, "Click", on_click]
gfx_testkit_record of true
render of [b, 0, 0]
print of ((gfx_testkit_count of "rrect") > 0)
print of ((gfx_testkit_count of "text") > 0)
print of (gfx_testkit_clip of [])
print of (text_width of ["Click", 1])
for i in range of 2:
    ui_dispatch of [b, {"type": "mousedown", "button": 1, "x": 20, "y": 30}]
    ui_dispatch of [b, {"type": "mouseup", "button": 1, "x": 20, "y": 30}]
print of clicks.n
UI
    # rrect drawn, text drawn, clip stack balanced, 5 glyphs x 6 px, two clicks
    check "it drives lib/ui.eigs from a subfolder (metrics $metrics)" "true true null 30 2" "$(cd test && "$EIGS" app_test.eigs 2>&1 | paste -sd' ')"
done

# The examples. Each gets the screen it draws and the file it writes; what is printed
# below an example in the README has to be among what it says.
mkdir src && printf 'STEP is 2\nGRAVITY is 9.8\n' >src/rules.eigs
python3 - "$KIT/README.md" "$TMP" <<'PY'
import re, sys
text = open(sys.argv[1]).read()
found = re.findall(r"```eigenscript\n(.*?)```\n(?:\n```\n(.*?)```\n)?", text, re.S)
screen = '''define draw_my_screen(_) as:
    gfx_text of [760, 20, "Energy 100", 9, 9, 9, 2]
    gfx_text of [60, 60, "DNA 14", 9, 9, 9, 2]
    gfx_text of [40, 64, "Tier 2", 9, 9, 9, 2]
    for high in [600, 600, 600, 43]:
        gfx_polygon of [[[0, 0], [9, 0], [9, high], [0, high]], 9, 9, 9]
'''
for i, (code, says) in enumerate(found):
    open(f"test/example_{i}.eigs", "w").write(screen + code)
    open(f"test/example_{i}.says", "w").write(says)
    if code.startswith("# play.eigs"):
        open("play.eigs", "w").write(code)
commands, says = re.search(r"```sh\n([^`]*what_if[^`]*)```\n\n```\n(.*?)```\n", text, re.S).groups()
open("commands", "w").write(commands.replace("/tmp/", sys.argv[2] + "/"))
open("says", "w").write(says)
PY
count=0
for f in test/example_*.eigs; do
    "$EIGS" "$f" "$TMP/written" >"$TMP/out" 2>&1
    missing=$(grep -vxF -f "$TMP/out" "${f%.eigs}.says" | while IFS= read -r l; do grep -qF -- "$l" "$TMP/out" || echo "$l"; done)
    # an example that stops says why, and the README shows it
    stopped=$(grep '^Error' "$TMP/out" | grep -vF -- "$(head -1 "${f%.eigs}.says")")
    check "README example: $(grep -m1 -E 'expect|problems|png_write|render of|write_text' "$f")" "" "$missing$stopped"
    count=$((count + 1))
done
check "there are examples" yes "$([ $count -ge 4 ] && echo yes || echo "only $count")"
check "the painted picture is there" "64x64" "$(python3 -c 'import struct; d = open("ball.png", "rb").read(); print("%dx%d" % struct.unpack(">II", d[16:24]))' 2>&1)"
check "a rule is changed and the change is told from luck" "$(cat says)" "$(eigenscript() { "$EIGS" "$@"; }; . ./commands 2>&1)"

printf 'load_file of "src/rules.eigs"\nassert of [STEP == 2, "a step is 2"]\nprint of f"step {STEP}"\n' >test/test_step.eigs
printf 'RED = "ASSERT FAIL"\nFAULTS = [("a longer step", "src/rules.eigs", "is 2", "is 3", "%s test/test_step.eigs")]\n' "'$EIGS'" >test/faults.py
git init -q . && git add src test eigs.json
check "plant.py runs in a project that has it installed" "0 plant: 1 fault, 1 caught, 0 missed, 0 broken (1 test run without a fault first)" "$(python3 eigs_modules/gfx_testkit/tools/plant.py test/faults.py >"$TMP/out" 2>&1; echo "$? $(tail -1 "$TMP/out")")"
[ $bad = 0 ] && echo "smoke: all passed" || echo "smoke: FAILED"
exit $bad
