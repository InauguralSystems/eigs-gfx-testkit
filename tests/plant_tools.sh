#!/usr/bin/env bash
# Planted faults for the driver, the frame tool and the layout check. Each
# plant changes one line in a copy of the kit; the named test must go red on
# the copy, and must be green on an untouched one. The copies carry
# eigs.json (EigenScript #1106).
set -uo pipefail
cd "$(dirname "$0")/.."
EIGENSCRIPT=$(command -v "${EIGENSCRIPT:-eigenscript}") || { echo "FAIL no EigenScript binary; set EIGENSCRIPT"; exit 2; }
export EIGENSCRIPT
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

copy() {
    mkdir -p "$T/$1/tests"
    cp -a eigs.json ./*.eigs tools "$T/$1/"
    cp -a tests/*.eigs tests/fixtures "$T/$1/tests/"
}
run() { # test, copy
    case $1 in
        drive) bash tests/test_drive.sh "$T/$2" ;;
        frames) bash tests/test_frames.sh "$T/$2" ;;
        layout) (cd "$T/$2/tests" && "$EIGENSCRIPT" test_gfx_layout.eigs) ;;
    esac >"$T/$2.out" 2>&1
}
plant() { # name test file old new
    copy "$1"
    python3 - "$T/$1/$3" "$4" "$5" <<'PY' || { echo "FAIL $1: could not plant"; return 1; }
import sys
path, old, new = sys.argv[1:]
text = open(path).read()
if text.count(old) != 1:
    sys.exit(f"{path}: {old!r} is there {text.count(old)} times, not once")
open(path, "w").write(text.replace(old, new))
PY
    if run "$2" "$1"; then echo "FAIL $1: planted, and the $2 test stays green"; return 1; fi
    if ! grep -q '^FAIL\|FAILED' "$T/$1.out"; then echo "FAIL $1: the $2 test stopped for another reason:"; tail -3 "$T/$1.out"; return 1; fi
    echo "PASS $1 turns the $2 test red ($(grep -c '^FAIL' "$T/$1.out") check(s))"
}

bad=0
for t in drive frames layout; do
    copy "control-$t"
    if run $t "control-$t"; then echo "PASS control: $t is green"; else echo "FAIL control: $t is red"; tail -5 "$T/control-$t.out"; bad=1; fi
done

pids=()
job() { plant "$@" & pids+=($!); if [ $((${#pids[@]} % 3)) = 0 ]; then wait "${pids[@]: -3}" 2>/dev/null; fi; }
job key-never-released drive gfx_drive.eigs '_gfxdr_key of ["keyup", d.ups[k][1]]' 'd.mx is d.mx'
job pointer-swapped drive gfx_drive.eigs '{"type": "mousedown", "button": button, "x": x, "y": y}' '{"type": "mousedown", "button": button, "x": y, "y": x}'
job shift-not-sent drive gfx_drive.eigs 'event.shift is GFX_DRIVE.shift' 'event.shift is false'
job draws-one-frame-late drive gfx_drive.eigs 'd.steps[j].frame <= d.frame + 1' 'd.steps[j].frame <= d.frame'
job clock-runs-double drive gfx_drive.eigs 'd.ms is d.ms + 1.0' 'd.ms is d.ms + 2.0'
job real-clock drive gfx_drive.eigs 'return floor of GFX_DRIVE.ms' 'return floor of ((clock_ns_real of null) / 1000000)'
job stale-pixels-allowed drive gfx_drive.eigs '_gfxdr_need of "gfx_read"' 'd is 0'
job seed-ignored drive tools/drive.sh '"$SEED" "$ALL"' '1 "$ALL"'
job root-not-looked-for drive tools/drive.sh '[ ! -f "$ROOT/eigs.json" ]; do' 'false; do'
job missing-picture-ignored drive tools/drive.sh 'then rc=3; fi' 'then rc=0; fi'
job crash-ignored drive tools/drive.sh '>"$WORK/out" 2>&1 || rc=$?' '>"$WORK/out" 2>&1 || true'
job diff-blind-to-blue frames tools/frames.py 'zip(gaps[0::3], gaps[1::3], gaps[2::3])' 'zip(gaps[0::3], gaps[1::3])'
job shrink-drops-a-row frames tools/frames.py 'for j in range(k)]' 'for j in range(k - 1)]'
job paeth-wrong frames tools/frames.py 'p = a + b - c' 'p = a + b + c'
job truncation-unnoticed frames tools/frames.py 'if len(body) != w * h * 3:' 'if False:'
job window-edge-ignored layout gfx_layout.eigs 'if b.x + b.w > x + w + GFX_LAYOUT_TOUCH:' 'if b.x + b.w > x + w + 9999:'
job overlap-ignored layout gfx_layout.eigs 'if (not shadow) and' 'if shadow and'
job clip-ignored layout gfx_layout.eigs 'clip is a' 'clip is null'
job covered-text-kept layout gfx_layout.eigs 'seen is left' 'seen is seen'
job see-through-box-hides layout gfx_layout.eigs 'or a[alpha_at] >= 250' 'or a[alpha_at] >= 0'
job new-frame-ignored layout gfx_layout.eigs 'seen is []
        elif' 'seen is seen
        elif'
for p in "${pids[@]}"; do wait "$p" || bad=1; done
[ $bad = 0 ] && echo "plant_tools: all passed" || echo "plant_tools: FAILED"
exit $bad
