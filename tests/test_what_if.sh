#!/usr/bin/env bash
# tools/what_if.eigs and tools/compare_runs.eigs, together: a rule is changed in a
# copy of a small project, and what that does is told from luck. The project is made
# here: something is thrown and lands, further with some seeds than with others.
set -uo pipefail
cd "$(dirname "$0")/.."
KIT=$PWD
EIG=$(command -v "${EIGENSCRIPT:-eigenscript}") || { echo "FAIL no EigenScript binary; set EIGENSCRIPT"; exit 2; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
bad=0
check() { # name, expected, got
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; bad=1; fi
}
mkdir -p "$T/game/src" "$T/tmp" && cd "$T/game" || exit 2
echo '{"name": "throw"}' >eigs.json
printf 'GRAVITY is 9.8\nWIND is [0.0, 0.0]\nTHROWN is {"speed": 12.0}\n' >src/rules.eigs
cat >play.eigs <<'GAME'
load_file of "src/rules.eigs"
path is (args of null)[0]
if path == "bad":
    exit of 7
rows is ["seed,pilot,range,end"]
for i in range of 20:
    seed_random of i
    luck is (random of null) - 0.5
    for q in [["weak", 1.0], ["strong", 2.0]]:
        v is THROWN.speed * q[1] + luck
        far is v * v / GRAVITY + WIND[0] * q[1]
        end is "lands"
        if far > 40:
            end is "gone"
        append of [rows, f"{q[0]}-{i},{q[0]},{far},{end}"]
write_text of [path, (join of [rows, "\n"]) + "\n"]
print of "played"
GAME
what_if() { TMPDIR=$T/tmp "$EIG" "$KIT/tools/what_if.eigs" "$@" >"$T/out" 2>&1; }
compare() { "$EIG" "$KIT/tools/compare_runs.eigs" "$@" >"$T/out" 2>&1; }
says() { grep -qF -- "$1" "$T/out" && echo yes || { echo "no: $(cat "$T/out")"; }; }
row() { grep -A4 "^== $1$" "$T/out" | grep '^range '; }
before=$(find . -type f -exec cksum {} + | sort)

"$EIG" play.eigs "$T/old.csv" >/dev/null || { echo "FAIL the example does not run"; exit 1; }
what_if "GRAVITY is 8.0" -- play.eigs "$T/new.csv"
check "the program runs in the changed copy" "0 yes" "$? $(says played)"
compare "$T/old.csv" "$T/new.csv"
check "and the change is found, player by player" "0 yes yes" "$? $(row weak | grep -q ' UP$' && echo yes) $(row strong | grep -q ' UP$' && echo yes)"
check "with how often each end came up" yes "$(says '  gone')"
what_if "GRAVITY is 9.8" -- play.eigs "$T/same.csv"; compare "$T/old.csv" "$T/same.csv"
check "no change is no change" "yes" "$(row weak | grep -q ' the same$' && echo yes)"
what_if 's@"speed": 12.0@"speed": 6.0' "WIND[0] is 1" -- play.eigs "$T/x.csv"
check "a rule without a line of its own is not taken" "2 yes" "$? $(says 'fits 0 places in src/*.eigs, not one')"
what_if 's@"speed": 12.0@"speed": 6.0' "GRAVITY is 8.0" -- play.eigs "$T/two.csv"; compare "$T/old.csv" "$T/two.csv"
check "two changes at once" "yes" "$(row weak | grep -q ' DOWN$' && echo yes)"
what_if "s@0.0@1.0" -- play.eigs "$T/x.csv"; check "nor is a text that is there twice" "2 yes" "$? $(says 'fits 2 places')"
what_if "GRAVITY 8" -- play.eigs "$T/x.csv"; check "nor is one that is no change" "2 yes" "$? $(says 'neither NAME is VALUE nor s@OLD@NEW')"
what_if "GRAVITY is 8.0" -- play.eigs bad; check "the exit code is that of the program" 7 $?
check "nothing was written by what was refused" no "$([ -e "$T/x.csv" ] && echo yes || echo no)"
mkdir "$T/fake" && printf '#!/bin/sh\necho %s/nowhere\nexit 1\n' "$T" >"$T/fake/mktemp" && chmod +x "$T/fake/mktemp"
PATH=$T/fake:$PATH what_if "GRAVITY is 8.0" -- play.eigs "$T/x.csv"
check "without a folder for the copy it stops" "2 yes" "$? $(says 'mktemp makes no folder')"
check "no copy is left behind" "" "$(ls "$T/tmp")"
check "the project is as it was" "$before" "$(find . -type f -exec cksum {} + | sort)"

printf 'seed,won\n1,0\n2,0\n' >"$T/one.csv"; printf 'seed,won\n3,1\n4,1\n' >"$T/two.csv"; printf 'seed,won\n1,0\n1,1\n' >"$T/twice.csv"
compare "$T/one.csv" "$T/two.csv"; check "files without a common seed are no comparison" "2 yes" "$? $(says 'no seed in common')"
compare "$T/one.csv" "$T/twice.csv"; check "nor is one with a seed twice" "2 yes" "$? $(says 'seed 1 occurs twice')"
compare "$T/one.csv" "$T/none.csv"; check "nor one that is not there" "2 yes" "$? $(says 'no such file')"
grep -v ^weak "$T/new.csv" >"$T/half.csv"; compare "$T/old.csv" "$T/half.csv"
check "who is missing from one file is named" "0 yes" "$? $(says 'in one of the files only, so not compared: weak')"
[ $bad = 0 ] && echo "what_if: all passed" || echo "what_if: FAILED"
exit $bad
