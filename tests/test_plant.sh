#!/usr/bin/env bash
# tools/plant.py on a small project whose test can be fooled in every way there
# is. The project is made here, in a temporary folder with its own eigs.json.
set -uo pipefail
cd "$(dirname "$0")/.."
PLANT=$PWD/tools/plant.py
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
bad=0
check() { # name, expected, got
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; bad=1; fi
}
cd "$T" && git init -q . || exit 2
echo '{"name": "small"}' >eigs.json
printf 'ignored.txt\n' >.gitignore
printf 'a=1\nb=2\n' >numbers.sh
cat >test.sh <<'SH'
. ./numbers.sh
[ ! -e ignored.txt ] || { echo "CHECK FAILED: an ignored file is here"; exit 1; }
[ "$a" = 1 ] || { echo "CHECK FAILED: a is $a"; exit 1; }
SH
commit() { git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@localhost commit -qm small; }
commit . || exit 2
echo junk >ignored.txt
# a package is a repository of its own, as eigenscript --pkg add makes them
mkdir -p eigs_modules/pkg && git init -q eigs_modules/pkg && echo 'd=4' >eigs_modules/pkg/lib.sh && commit eigs_modules/pkg || exit 2
# changed since the commit, and new: both belong to the project as it is now
printf 'a=1\nb=2\nc=3\n' >numbers.sh
echo 'grep -q c=3 numbers.sh && [ -f eigs_modules/pkg/lib.sh ] && [ ! -e eigs_modules/pkg/.git ] && bash test.sh' >both.sh
cat >faults.py <<'PY'
RED = "^CHECK FAILED"
FAULTS = [
    ("seen", "numbers.sh", "a=1", "a=7", "bash both.sh"),
    ("not looked at", "numbers.sh", "b=2", "b=7", "bash test.sh"),
    ("nowhere", "numbers.sh", "z=1", "z=7", "bash test.sh"),
    ("in two places", "numbers.sh", "=", ":", "bash test.sh"),
    ("no such file", "letters.sh", "a", "b", "bash test.sh"),
    ("in an ignored file", "ignored.txt", "junk", "gold", "bash test.sh"),
    ("stops for another reason", "test.sh", ". ./numbers.sh", "exit 5", "bash test.sh"),
    ("hangs", "numbers.sh", "a=1", "a=1; sleep 20", "bash test.sh"),
    ("red already", "numbers.sh", "a=1", "a=7", "echo CHECK FAILED; false"),
]
PY
# Neither of these ends when it is asked to, and each is hard to reach in its own
# way: in a process group of its own, and in a session of its own.
cat >group.sh <<'SH'
timeout 40 bash -c 'echo $$ >"$MARKS/group"; trap : TERM; while :; do sleep 0.2; done'
SH
cat >session.sh <<'SH'
python3 -c 'import os, time; os.setsid(); open(os.environ["MARKS"] + "/session", "w").write(str(os.getpid())); time.sleep(40)'
SH
cat >hang.py <<'PY'
RED = "^CHECK FAILED"
FAULTS = [
    ("in a group", "numbers.sh", "a=1", ". ./group.sh", "bash test.sh"),
    ("in a session", "numbers.sh", "a=1", ". ./session.sh", "bash test.sh"),
]
PY
before=$(cat ./*.* .gitignore | cksum)
python3 "$PLANT" faults.py --timeout 3 >out; rc=$?
row() { grep -c "^$1  $2: " out; }
check "a fault the test looks for is caught" 1 "$(row caught seen)"
check "and the line that says so is shown" 1 "$(grep -c '^caught  seen: CHECK FAILED: a is 7$' out)"
check "one it does not look at is missed" 1 "$(row MISSED 'not looked at')"
for name in nowhere "in two places" "no such file" "in an ignored file" "stops for another reason" hangs "red already"; do
    check "nothing is claimed about '$name'" 1 "$(row BROKEN "$name")"
done
check "every fault has its line and is counted" "plant: 9 faults, 1 caught, 1 missed, 7 broken (3 tests run without a fault first)" "$(tail -1 out)"
check "something broken: exit 2" 2 $rc
python3 "$PLANT" faults.py seen "not looked at" >out; check "one missed: exit 1" 1 $?
python3 "$PLANT" faults.py seen >out; check "all caught: exit 0" 0 $?
check "only the one asked for ran" "plant: 1 fault, 1 caught, 0 missed, 0 broken (1 test run without a fault first)" "$(tail -1 out)"
python3 "$PLANT" faults.py sen >out; check "a name that is not there: exit 2" 2 $?
# which of these tests would have noticed?
python3 "$PLANT" faults.py seen --test "bash both.sh" --test "bash test.sh" --test true >out; check "another test in its place, and one that misses it: exit 1" 1 $?
check "each is named" "caught  seen [bash both.sh], caught  seen [bash test.sh], MISSED  seen [true]" "$(sed -n 's/^\([a-zA-Z]*  seen \[.*\]\): .*/\1/p' out | paste -sd, | sed 's/,/, /g')"
# a package that git does not ignore is one entry in its list, and a folder
printf 'ignored.txt\neigs_modules\n' >.gitignore
python3 "$PLANT" faults.py seen >out 2>&1; check "packages are there when git ignores them" 0 $?
printf 'ignored.txt\n' >.gitignore

mkdir "$T.marks"; SECONDS=0
MARKS=$T.marks python3 "$PLANT" hang.py --timeout 2 --jobs 2 >out
check "nobody waits for what does not end" yes "$([ $SECONDS -lt 20 ] && echo yes || echo "no, $SECONDS s")"
check "and nothing is claimed about it" "2 2" "$(grep -c '^BROKEN  .*: no answer after 2 s' out) $(grep -c '^BROKEN' out)"
check "what timeout started is gone" gone "$(kill -0 "$(cat "$T.marks/group")" 2>/dev/null && echo "still there" || echo gone)"
kill -KILL "$(cat "$T.marks/session")" 2>/dev/null; rm -r "$T.marks"
# a list that went stale is found without running a test
python3 "$PLANT" faults.py --lands >out; check "a stale list: exit 2" 2 $?
check "it names the faults that find nothing, and no other" "in an ignored file, in two places, no such file, nowhere" "$(sed -n 's/^BROKEN  \(.*\): .*/\1/p' out | sort | paste -sd, | sed 's/,/, /g')"
check "and counts the rest" "plant: 5 of 9 faults find their text; no test was run" "$(tail -1 out)"
python3 "$PLANT" faults.py --lands "red already" hangs >out; check "all of them land: exit 0" 0 $?
printf 'RED = "x"\nFAULTS = []\n' >none.py
python3 "$PLANT" none.py >out; check "no faults at all: exit 2" 2 $?
echo 'RED = "x' >none.py
python3 "$PLANT" none.py >out 2>&1; check "a list that cannot be read: exit 2" 2 $?
# git has more than one reason to list no files, and knows which it is
mkdir "$T/no-git" && cp faults.py "$T/no-git" && echo "gitdir: nowhere" >"$T/no-git/.git"
python3 "$PLANT" no-git/faults.py --lands "red already" >out; check "git refuses: exit 2" 2 $?
check "and it is git that says why" "plant: git does not list the files here. $(git -C no-git rev-parse --show-toplevel 2>&1 | head -1)" "$(head -1 out)"
rm -r no-git
rm none.py out
check "the project is as it was" "$before" "$(cat ./*.* .gitignore | cksum)"
[ $bad = 0 ] && echo "plant: all passed"
exit $bad
