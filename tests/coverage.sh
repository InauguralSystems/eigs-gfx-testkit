#!/usr/bin/env bash
# Every gfx_* builtin of the runtime under test must have a stub here. The
# kit stands in for the runtime's current builtins, and one without a stub
# reaches the real call in a consumer's headless test, or is undefined there.
# The list comes from the runtime itself (`--api --json`), so a builtin added
# upstream turns the next daily run red instead of waiting to be missed.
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
