#!/usr/bin/env bash
# tools/ci_steps.py on a small project with a workflow for every case. The
# project is made here, in a temporary folder with its own eigs.json.
set -uo pipefail
cd "$(dirname "$0")/.."
STEPS=$PWD/tools/ci_steps.py
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
bad=0
check() { # name, expected, got
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; bad=1; fi
}
steps() { python3 "$STEPS" "$@" >"$T/out" 2>&1; rc=$?; }
said() { grep -c -- "$1" "$T/out"; }
mkdir "$T/p" && cd "$T/p" && git init -q . || exit 2
echo '{"name": "small"}' >eigs.json
echo one >committed.txt
mkdir sub
echo two >sub/below.txt
cat >ci.yml <<'YML'
env: {WHERE: workflow}
jobs:
  good:
    env: {WHO: job}
    steps:
      - uses: actions/checkout@v4
      - name: Install a package
        run: exit 9
      - name: Say something
        run: |
          echo "TOLD=by the step before" >>"$GITHUB_ENV"
          printf 'LONG<<END\nfirst\nsecond\nEND\n' >>"$GITHUB_ENV"
          mkdir "$RUNNER_TEMP/bin" && printf '#!/bin/sh\necho mine\n' >"$RUNNER_TEMP/bin/mytool" && chmod +x "$RUNNER_TEMP/bin/mytool"
          echo "$RUNNER_TEMP/bin" >>"$GITHUB_PATH"
      - name: Look
        env: {WHAT: step}
        run: |
          [ "$WHERE $WHO $WHAT" = "workflow job step" ]
          [ "$TOLD" = "by the step before" ]
          [ "$(echo "$LONG" | wc -l)" = 2 ]
          [ "$(mytool)" = mine ]
          [ -e committed.txt ]
          [ ! -e forgotten.txt ]
          [ "$(git ls-files | wc -l)" = 4 ]
      - name: Below
        working-directory: sub
        run: '[ -e below.txt ]'
  forgetful:
    steps:
      - run: '[ -e forgotten.txt ]'
      - name: Never reached
        run: echo reached
  halfway:
    steps:
      - run: |
          false
          echo a step stops at its first failure
  container:
    steps:
      - uses: actions/checkout@v4
      - name: In the container
        uses: devcontainers/ci@v0.3
        with: {runCmd: '[ -e forgotten.txt ]'}
  token:
    steps:
      - name: Ask
        env: {TOKEN: '${{ github.token }}'}
        run: '[ "$TOKEN" = mine ]'
  other_shell:
    steps:
      - shell: python
        run: print(1)
  only_actions:
    steps:
      - uses: actions/checkout@v4
YML
git add -A && git -c user.name=t -c user.email=t@localhost commit -qm small
echo three >forgotten.txt

steps ci.yml good --skip install
check "a good job passes" "0" "$rc"
check "a skipped step is listed" 1 "$(said '^skipped  Install a package$')"
check "and so is an action" 1 "$(said '^not here actions/checkout@v4$')"
check "three commands ran" 3 "$(said '^ok ')"
check "uncommitted files are mentioned" 1 "$(said '^note ')"
steps ci.yml good; check "without the skip its step fails: exit 1" 1 $rc
steps ci.yml forgetful
check "a file that was never committed is not there: exit 1" 1 $rc
check "and nothing runs after a failure" 0 "$(said reached)"
steps ci.yml halfway; check "a step stops at its first failure" 1 $rc
steps ci.yml container
check "the command of a devcontainer runs too: exit 1" 1 $rc
check "and is named" 1 "$(said '^FAILED   In the container')"
steps ci.yml token; check "an expression is refused: exit 2" 2 $rc
steps ci.yml token --env TOKEN=mine; check "unless its variable is given" 0 $rc
steps ci.yml other_shell; check "another shell is refused: exit 2" 2 $rc
steps ci.yml only_actions; check "a job with nothing to run is no pass: exit 2" 2 $rc
steps ci.yml forgetful --list
check "--list runs nothing" "0 2" "$rc $(said '^would ')"
steps ci.yml; check "several jobs: which one? exit 2" 2 $rc
steps ci.yml nobody; check "no such job: exit 2" 2 $rc
steps other.yml; check "no such workflow: exit 2" 2 $rc
steps ci.yml good --rev nonsense; check "no such commit: exit 2" 2 $rc
[ $bad = 0 ] && echo "ci_steps: all passed"
exit $bad
