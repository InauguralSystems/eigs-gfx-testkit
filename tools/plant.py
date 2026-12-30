#!/usr/bin/env python3
"""Can this test fail? Plant a fault in a copy of the project, run the test
there, and see whether it notices.

  plant.py FAULTS.py [name ...] [--jobs 4] [--timeout 300] [--test COMMAND ...]
  plant.py FAULTS.py --lands [name ...]

FAULTS.py lies in the project and defines

  FAULTS = [(name, file, old, new, test), ...]
  RED = "ASSERT FAIL"

`old` is text that is in `file` exactly once, and `new` takes its place.
`test` is a shell command, run from the root of the copy. RED is a regular
expression: what a test prints when one of its checks fails.

A copy holds every file that git tracks, as it is now, and the new ones that
git does not ignore, eigs.json included; and the packages in eigs_modules/, which
git often does ignore. The project itself is not touched.

Every test first runs on a copy without a fault, and must pass there. Then
each fault ends in one of three ways:

  caught   the test failed and printed RED
  MISSED   the test passed
  BROKEN   nothing is known: the fault is not in the file once, the test is red
           without it, stopped without printing RED, or ran out of time

Ends with 0 if every fault was caught, 1 if one was missed, and 2 if one is
broken or there was nothing to do.

A list goes stale when the code moves on, and nobody sees it until the list is
run. --lands runs no test and only asks whether every fault still finds its
text, which takes no time: put it beside your linter.

--test puts another test in the place of the ones in the list, and can be given
more than once: which of my tests would notice this fault?
"""
import argparse
import collections
import concurrent.futures
import os
import re
import runpy
import shutil
import signal
import subprocess
import sys
import tempfile
import traceback


def fail(why):
    print(f"plant: {why}")
    sys.exit(2)


def copy_project(root, files, to):
    for f in files:
        src, dst = os.path.join(root, f), os.path.join(to, f)
        if os.path.isdir(src) and not os.path.islink(src):
            # another repository inside this one: git lists it as one entry
            shutil.copytree(src, dst, symlinks=True, dirs_exist_ok=True, ignore=shutil.ignore_patterns(".git"))
        # git still lists a file that was just deleted
        elif os.path.lexists(src):
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst, follow_symlinks=False)


def planted(folder, file, old, new):
    """What is in the file once the fault is in it, or None and why not."""
    path = os.path.join(folder, file)
    if not os.path.isfile(path):
        return None, f"there is no {file}"
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    if text.count(old) != 1 or old == new:
        return None, f"the text to replace is in {file} {text.count(old)} times, not once"
    return text.replace(old, new), None


def end(session):
    """Whatever a test started goes with it. Some programs make a group of their
    own for what they start (timeout does), but they stay in the session."""
    os.killpg(session, signal.SIGKILL)
    for pid in [int(d) for d in os.listdir("/proc") if d.isdigit()] if os.path.isdir("/proc") else []:
        try:
            if os.getsid(pid) == session:
                os.kill(pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass  # it ended by itself in the meantime, or it is not ours


def run(test, folder, timeout):
    """What was printed and the exit code; no code when time ran out."""
    p = subprocess.Popen(["bash", "-c", test], cwd=folder, text=True, errors="replace", stdin=subprocess.DEVNULL,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
    try:
        return p.communicate(timeout=timeout)[0], p.returncode
    except subprocess.TimeoutExpired:
        end(p.pid)
        try:
            return p.communicate(timeout=5)[0], None
        except subprocess.TimeoutExpired:
            # one with a session of its own holds on to the output: do not wait for it
            p.stdout.close()
            return "something that the test started is still running", None


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("faults")
    a.add_argument("names", nargs="*")
    a.add_argument("--jobs", type=int, default=4)
    a.add_argument("--timeout", type=float, default=300)
    a.add_argument("--test", action="append", default=[])
    a.add_argument("--lands", action="store_true")
    # Accept fault names after --lands as well as directly after the file.
    o = a.parse_intermixed_args()

    sys.dont_write_bytecode = True
    spec = runpy.run_path(o.faults)
    faults, red = spec.get("FAULTS"), spec.get("RED")
    if not faults or not red:
        fail(f"{o.faults} must define FAULTS, with a fault in it, and RED")
    red = re.compile(red)
    twice = [n for n, k in collections.Counter(f[0] for f in faults).items() if k > 1]
    if twice:
        fail(f"two faults have the same name: {', '.join(twice)}")
    unknown = set(o.names) - {f[0] for f in faults}
    if unknown:
        fail(f"no fault is called {', '.join(sorted(unknown))}")
    if o.names:
        faults = [f for f in faults if f[0] in o.names]
    if o.test:
        faults = [(*f[:4], test) for f in faults for test in o.test]

    here = os.path.dirname(os.path.abspath(o.faults))
    git = subprocess.run(["git", "-C", here, "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if git.returncode:
        fail(f"git does not list the files here. {git.stderr.strip()}")
    root = git.stdout.strip()
    files = subprocess.run(["git", "-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                           capture_output=True, text=True, check=True).stdout.split("\0")
    files = sorted(set(files) - {""})
    if os.path.isdir(os.path.join(root, "eigs_modules")):
        files.append("eigs_modules")

    if o.lands:
        lost = 0
        for name, file, old, new, _ in faults:
            why = planted(root, file, old, new)[1] if file in files else f"there is no {file}"
            if why:
                lost += 1
                print(f"BROKEN  {name}: {why}")
        print(f"plant: {len(faults) - lost} of {len(faults)} faults find their text; no test was run")
        sys.exit(2 if lost else 0)

    def control(test):
        with tempfile.TemporaryDirectory() as d:
            copy_project(root, files, d)
            return run(test, d, o.timeout)

    def plant(fault):
        name, file, old, new, test = fault
        if green[test][1] != 0:
            return "BROKEN", "the test is red without the fault"
        with tempfile.TemporaryDirectory() as d:
            copy_project(root, files, d)
            text, why = planted(d, file, old, new)
            if why:
                return "BROKEN", why
            with open(os.path.join(d, file), "w", encoding="utf-8", newline="") as f:
                f.write(text)
            out, code = run(test, d, o.timeout)
        if code is None:
            return "BROKEN", f"no answer after {o.timeout:g} s"
        if code == 0:
            return "MISSED", "the test passed"
        said = [line.strip() for line in out.splitlines() if red.search(line)]
        if said:
            return "caught", said[0]
        return "BROKEN", "stopped for another reason: " + (out.strip().splitlines() or ["(it printed nothing)"])[-1].strip()

    tests = list(dict.fromkeys(f[4] for f in faults))
    ended = collections.Counter()
    with concurrent.futures.ThreadPoolExecutor(o.jobs) as pool:
        green = dict(zip(tests, pool.map(control, tests)))
        for test, (out, code) in green.items():
            if code != 0:
                tail = "\n".join("    " + line for line in out.strip().splitlines()[-8:])
                print(f"without a fault {'no answer from' if code is None else 'red'}: {test}\n{tail}", flush=True)
        for (name, *_, test), (verdict, why) in zip(faults, pool.map(plant, faults)):
            ended[verdict] += 1
            print(f"{verdict}  {name}{f' [{test}]' if len(o.test) > 1 else ''}: {why[:160]}", flush=True)
    print(f"plant: {len(faults)} fault{'s' if len(faults) > 1 else ''}, {ended['caught']} caught, {ended['MISSED']} missed, {ended['BROKEN']} broken"
          f" ({len(tests)} test{'s' if len(tests) > 1 else ''} run without a fault first)")
    sys.exit(2 if ended["BROKEN"] else 1 if ended["MISSED"] else 0)


try:
    main()
except Exception:
    # a crash is not a fault that was missed
    traceback.print_exc()
    sys.exit(2)
