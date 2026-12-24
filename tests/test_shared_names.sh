#!/usr/bin/env bash
# tools/shared_names.py on a small project with a name of every kind. The project
# is made here, in a temporary folder with its own eigs.json. Needs EIGENSCRIPT.
set -uo pipefail
cd "$(dirname "$0")/.."
NAMES=$PWD/tools/shared_names.py
EIGENSCRIPT=$(readlink -f "$(command -v "${EIGENSCRIPT:-eigenscript}")") || { echo "FAIL no EigenScript: set EIGENSCRIPT"; exit 1; }
export EIGENSCRIPT
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
bad=0
check() { # name, expected, got
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; bad=1; fi
}
names() { python3 "$NAMES" "$@" >"$T/out" 2>&1; rc=$?; }
said() { grep -cF -- "$1" "$T/out"; }
lines() { wc -l <"$T/out" | tr -d ' '; }
mkdir -p "$T/p/src" "$T/p/tests" "$T/runtime/src" "$T/runtime/lib" && cd "$T/p" && git init -q . || exit 2
echo '{"name": "small"}' >eigs.json
cat >src/all.eigs <<'E'
load_file of "src/speed.eigs"
load_file of "words.eigs"
E
cat >src/speed.eigs <<'E'
import math
SPEED is 3
COUNT is 0
toss is 0
wind is [
SPEED,
COUNT]
define step(x) as:
    return x + SPEED
define tick() as:
    COUNT is COUNT + 1
E
cat >src/words.eigs <<'E'
import math
load_file of "src/speed.eigs"
WORDS is "a text may go on:
SPEED is a word in it
load_file of nothing"
# and so may a remark:
# SPEED is 4
what is WORDS
E

# whatever is a function's own is nobody else's, whatever it is called
cat >tests/clean.eigs <<'E'
load_file of "src/all.eigs"
define mine(SPEED, step is 2, COUNT is [1, 2]) as:
    SPEED is SPEED + 1
    step is step + 1
    COUNT is [
SPEED,
1]
    local WORDS is 1
    WORDS += 1
    for toss in range of 2:
        toss is toss + 1
    try:
        throw of "it"
    catch wind:
        wind is "caught"
    define inner(a) as:
        WORDS is a
        return a
    inner of 3
    what is SPEED
if true:
    define later(SPEED) as:
        SPEED is 1
        return SPEED
    more is later of 1
more is 2
mine of 1
print of f"SPEED is {SPEED}, {COUNT}, {step of 1}"
what is SPEED
E
names tests/clean.eigs
check "what is a function's own, a text or a question is nobody else's" "0 1" "$rc $(said "every name has one meaning")"
check "and all the files it loads were read" 1 "$(said "4 files")"
check "it is a program that runs" "SPEED is 3, 0, 4" "$("$EIGENSCRIPT" tests/clean.eigs 2>&1)"

# the runtime takes the later one and loses what a function sets, and says nothing:
# if this ever goes red, the tool has become unnecessary (EigenScript#3239, #3234)
cat >tests/clash.eigs <<'E'
load_file of "src/all.eigs"
define step(x) as:
    return 0 - x
if true:
    SPEED is 9
[WORDS, other] is [1, 2]
define faster() as:
    wind is 5
    toss += 1
faster of null
print of f"{step of 1} {SPEED} {WORDS} {len of wind} {toss}"
E
check "the runtime does all of that without a word" "-1 9 1 2 0" "$("$EIGENSCRIPT" tests/clash.eigs 2>&1)"
names tests/clash.eigs
check "a function, a value and one of several are found: exit 1" "1 1 1 1" "$rc $(said "tests/clash.eigs:2: this step replaces the one of src/speed.eigs:8") $(said "tests/clash.eigs:5: this SPEED replaces the one of src/speed.eigs:2") $(said "tests/clash.eigs:6: this WORDS replaces the one of src/words.eigs:3")"
check "and what a function sets in vain" "1 1" "$(said "tests/clash.eigs:8: faster sets wind, which belongs to src/speed.eigs:5") $(said "tests/clash.eigs:9: faster sets toss, which belongs to src/speed.eigs:4")"
check "and nothing else" 5 "$(lines)"
(cd tests && python3 "$NAMES" clash.eigs) >"$T/out" 2>&1
check "from another folder too" 1 "$(said "clash.eigs:2: this step replaces the one of ../src/speed.eigs:8")"

printf 'define f(a) as:\n    return 1\nx is 1\nx is 2\ndefine f(a) as:\n    return 2\n' >tests/twice.eigs
names tests/twice.eigs
check "a function that one file defines twice is found, a value is not" "1 1 1" "$rc $(said "tests/twice.eigs:5: this f replaces the one of tests/twice.eigs:1") $(lines)"

T1=tests/one.eigs
printf 'load_file of "src/all.eigs"\nSPEED is 1    # replaces: slow is easier to follow\n' >$T1
names $T1; check "where it is meant it is left alone" 0 "$rc"
printf 'load_file of "src/all.eigs"\nFAST is 1    # replaces: nothing any more\n' >$T1
names $T1; check "a remark that has become idle is found" "1 1" "$rc $(said "$T1:2: says that it replaces something, and it does not")"
printf 'load_file of "src/all.eigs"\nSPEED is 1    # replaces:\n' >$T1
names $T1; check "and one without a reason does not count" "1 1" "$rc $(said "this SPEED replaces")"

# what belongs to the runtime, which nobody can change here
printf 'load_file of "more.eigs"\nstep is 4\ndefine lib(x) as:\n    SPEED is x\n' >"$T/runtime/lib/steps.eigs"
printf 'step is 5\n' >"$T/runtime/lib/more.eigs"
touch "$T/runtime/src/eigenscript"
printf 'load_file of "lib/steps.eigs"\nload_file of "src/speed.eigs"\n' >$T1
EIGENSCRIPT=$T/runtime/src/eigenscript names $T1
check "a file of the runtime is followed, and not judged" "1 1 1" "$rc $(said "src/speed.eigs:8: this step replaces the one of") $(lines)"

printf 'load_file of "src/gone.eigs"\n' >$T1
names $T1; check "a file that is not there: exit 2" "2 1" "$rc $(said "$T1:1 loads src/gone.eigs, which is not there")"
printf 'x is 1\nload_file of (f"src/{x}.eigs")\n' >$T1
names $T1; check "a path that is not written out: exit 2" "2 1" "$rc $(said "$T1:2 loads a file whose name is not written out")"
rm tests/clash.eigs tests/twice.eigs
printf 'define step(x) as:\n    return x\n' >$T1
names; check "without a word every program of the project is read" "0 1" "$rc $(said "5 files")"
echo 'load_file of "src/all.eigs"' >>$T1
names; check "also one that git does not know yet" "1 1" "$rc $(said "src/speed.eigs:8: this step replaces the one of $T1:1")"
names tests/nobody.eigs; check "no such program: exit 2" 2 $rc
mkdir "$T/empty" && cd "$T/empty" && git init -q . && names
check "no program at all is no pass: exit 2" 2 $rc
[ $bad = 0 ] && echo "shared_names: all passed"
exit $bad
