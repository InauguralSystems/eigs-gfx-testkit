#!/usr/bin/env bash
# Every gfx_* builtin of the runtime under test must have a stub here. The
# kit stands in for the runtime's current builtins, and one without a stub
# reaches the real call in a consumer's headless test, or is undefined there.
# The list comes from the runtime itself (`--api --json`), so a builtin added
# upstream turns the next daily run red instead of waiting to be missed.
#
# The keys that a tape for drive.sh may name must be the keys that the runtime
# names, with the same numbers. No listing has those, so they are read from the
# source the binary was built from (EIGS_SRC, or the folder src beside it).
#
# usage: coverage.sh [kit file]   (a copy with a stub removed must go red)
set -euo pipefail
EIGS="${EIGENSCRIPT:-eigenscript}"
KIT="${1:-gfx_testkit.eigs}"
"$EIGS" --api --json | python3 -c '
import json, re, sys

names = set()


def walk(node):
    if isinstance(node, dict):
        for value in node.values():
            walk(value)
    elif isinstance(node, list):
        for value in node:
            walk(value)
    elif isinstance(node, str) and re.fullmatch(r"gfx_[a-z_]+", node):
        names.add(node)


walk(json.load(sys.stdin))
if len(names) < 20:
    sys.exit(f"FAIL: only {len(names)} gfx builtins found in --api --json; the listing changed shape")
stubs = set(re.findall(r"^define (gfx_[a-z_]+)\(", open(sys.argv[1]).read(), re.M))
missing = sorted(names - stubs)
if missing:
    sys.exit("FAIL: no stub for " + ", ".join(missing))
print(f"PASS: all {len(names)} gfx builtins have a stub")
' "$KIT"

BIN=$(readlink -f "$(command -v "$EIGS")")
for dir in "${EIGS_SRC:-}" "${BIN%/*}" "${BIN%/*}/../../src"; do
    if [ -n "$dir" ] && [ -f "$dir/ext_gfx.c" ]; then break; fi
    dir=
done
if [ -z "$dir" ]; then
    echo "FAIL: no ext_gfx.c beside $BIN; set EIGS_SRC to the runtime's src folder to compare the names of the keys"
    exit 1
fi
KEYS='load_file of "gfx_drive.eigs"
print of (json_encode of _GFXDR_KEYS)'
"$EIGS" -e "$KEYS" | python3 -c '
import json, re, sys

kit = json.load(sys.stdin)
source = open(sys.argv[1]).read()
body = re.search(r"\*\s*scancode_name\(int sc\) \{(.*?)\n\}", source, re.S)
if not body:
    sys.exit("FAIL: no scancode_name in ext_gfx.c; the runtime names its keys somewhere else now")
runtime = {name.encode().decode("unicode_escape"): int(number)
           for number, name in re.findall(r"case (\d+): return \"((?:\\.|[^\"\\])*)\";", body.group(1))}
if len(runtime) < 50 or len(runtime) != body.group(1).count("case "):
    sys.exit("FAIL: only %d of %d keys could be read in scancode_name" % (len(runtime), body.group(1).count("case ")))
# these three have a number and no name, and a tape has to call them something
nameless = {"ctrl": 224, "shift": 225, "alt": 226}
now_named = sorted(k for k, n in runtime.items() if n in nameless.values())
if now_named:
    sys.exit("FAIL: the runtime has a name for %s now, so a program sees it" % ", ".join(now_named))
runtime.update(nameless)
wrong = sorted(k for k in runtime.keys() | kit.keys() if runtime.get(k) != kit.get(k))
if wrong:
    sys.exit("FAIL: keys that a tape and the runtime do not name alike: " + " ".join(wrong))
print("PASS: a tape names all %d keys as the runtime does" % len(kit))
' "$dir/ext_gfx.c"
