#!/usr/bin/env python3
"""Files that a program loads with `load_file` share one scope, and two mistakes
with that go unnoticed, because the linter reads one file at a time:

  - Two files give one name a meaning. The later one replaces the other for the
    whole program (EigenScript#3239): a helper in a test can take the place of a
    function of the program it tests.
  - A function sets a name of another file without `local`. The program goes on
    with the old value (EigenScript#3234).

  shared_names.py [PROGRAM.eigs ...]    without one: every .eigs file in git here

It follows every `load_file of "..."` from each program, as the runtime does:
beside the file, in the project (the nearest eigs.json above), then in the
runtime that $EIGENSCRIPT names. What the runtime's own files do is not reported.
A function that is defined twice in one file is. Where a file means to replace
something, say why on that line:

    WIDTH is 320    # replaces: the test draws into a small window

Ends with 0 if there is nothing to report, 1 if there is, and 2 if something could
not be read: a file that is not there, or a path that is not written out.
"""
import os
import re
import subprocess
import sys

QUESTIONS = {"what", "who", "when", "where", "why", "how"}
MEANT = re.compile(r"#\s*replaces:\s*\S")
SETS = re.compile(r"(\w+)\s*(?:is\b|[-+*/%]=)")


def fail(why):
    print(f"shared_names: {why}")
    sys.exit(2)


OF_THE_RUNTIME = set()


def find(path, beside):
    """Where the runtime would find it, or None."""
    places = [beside]
    above = beside
    while above != os.path.dirname(above):
        if os.path.isfile(os.path.join(above, "eigs.json")):
            places.append(above)
            break
        above = os.path.dirname(above)
    ours = len(places)
    runtime = os.environ.get("EIGENSCRIPT")
    if runtime:
        exe = os.path.dirname(os.path.realpath(runtime))
        places += [os.path.join(exe, ".."), os.path.join(exe, "..", ".."), os.path.join(exe, "..", "lib", "eigenscript")]
    for i, place in enumerate(places):
        there = os.path.realpath(os.path.join(place, path))
        if os.path.isfile(there):
            if i >= ours or beside in map(os.path.dirname, OF_THE_RUNTIME):
                OF_THE_RUNTIME.add(there)
            return there
    return None


class File:
    """does: what it does to the scope outside of functions, in order, as (kind,
    name, line) with the kind "load", "define", "import" or "is". sets: the names
    that its functions set and do not own, as (function, name, line). meant: the
    lines that say why something is replaced."""

    def __init__(self, path):
        with open(path, encoding="utf-8") as f:
            text = f.read()
        # the same text without what is inside strings and comments
        bare = re.sub(r'"(?:\\.|[^"\\])*"|#[^\n]*', lambda m: re.sub(r"[^\n]", " ", m[0]), text)
        self.does, self.sets = [], []
        self.meant = {n for n, line in enumerate(text.split("\n"), 1) if MEANT.search(line)}
        function, own, depth, at = None, set(), 0, 0
        for number, line in enumerate(bare.split("\n"), 1):
            words = line.strip()
            indent = len(line) - len(line.lstrip())
            if words and depth == 0:
                if function and indent <= function[1]:
                    function = None
                define = re.match(r"define\s+(\w+)\s*(?:\((.*)\))?", words)
                if define and not function:
                    self.does.append(("define", define[1], number))
                    function, own = (define[1], indent), set()
                elif not function:
                    self.outside(words, number)
                if function:
                    # whatever is declared further up in it, also for one inside it
                    if define:
                        own |= {define[1], *re.findall(r"(?:^|,)\s*(\w+)", define[2] or "")}
                    own |= {n for q in re.findall(r"\blocal\s+(\w+)|\bfor\s+(\w+)\s+in\b|\bcatch\s+(\w+)", words) for n in q if n}
                    q = SETS.match(words)
                    if q and q[1] not in own:
                        self.sets.append((function[0], q[1], number))
            for q in re.finditer(r"\bload_file\s+of\b", line):
                path_ = re.match(r'[\s(\[]*"([^"\\{]*)"', text[at + q.end():])
                if not path_:
                    fail(f"{shown(path)}:{number} loads a file whose name is not written out")
                self.does.append(("load", path_[1], number))
            depth += sum(line.count(c) for c in "([{") - sum(line.count(c) for c in ")]}")
            at += len(line) + 1

    def outside(self, words, number):
        q = re.match(r"import\s+(\w+)", words)
        if q:
            self.does.append(("import", q[1], number))
        q = re.match(r"(\w+)\s+is\b", words)
        if q and q[1] not in QUESTIONS:
            self.does.append(("is", q[1], number))
        q = re.match(r"\[([\w\s,]*)\]\s+is\b", words)
        if q:
            self.does += [("is", n, number) for n in re.findall(r"\w+", q[1])]


FILES = {}


def read(path):
    if path not in FILES:
        FILES[path] = File(path)
    return FILES[path]


def shown(path):
    return os.path.relpath(path)


def bindings(path, seen):
    """Every name bound outside a function when this file is run, in order."""
    seen.add(path)
    for kind, name, line in read(path).does:
        if kind != "load":
            yield name, kind, path, line
            continue
        there = find(name, os.path.dirname(path))
        if there is None:
            fail(f"{shown(path)}:{line} loads {name}, which is not there")
        if there not in seen:
            yield from bindings(there, seen)


def main():
    programs = sys.argv[1:]
    if programs and programs[0].startswith("-"):
        print(__doc__.strip())
        sys.exit(0 if programs[0] in ("-h", "--help") else 2)
    if not programs:
        git = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "*.eigs"], capture_output=True, text=True)
        if git.returncode:
            fail(git.stderr.strip())
        programs = [p for p in git.stdout.split("\0") if p and os.path.isfile(p)]
    if not programs:
        fail("no .eigs file here")
    found, used, files = {}, set(), set()
    for program in programs:
        if not os.path.isfile(program):
            fail(f"there is no {program}")
        bound, seen = {}, set()
        for name, kind, path, line in bindings(os.path.realpath(program), seen):
            before = bound.setdefault(name, [])
            for was, there, where in before[-1:]:
                same_file = there == path and "define" not in (was, kind)
                if same_file or was == kind == "import":
                    continue
                if line in read(path).meant:
                    used.add((path, line))
                else:
                    found[path, line, name] = f"this {name} replaces the one of {shown(there)}:{where}"
            before.append((kind, path, line))
        for path in seen:
            for function, name, line in read(path).sets:
                there = [b for b in bound.get(name, []) if b[1] != path]
                if there and len(there) == len(bound[name]):
                    found[path, line, name] = f"{function} sets {name}, which belongs to {shown(there[0][1])}:{there[0][2]} and does not change. Is it `local`?"
        files |= seen
    for path in files:
        for line in read(path).meant:
            if (path, line) not in used:
                found[path, line, ""] = "says that it replaces something, and it does not"
    found = {k: what for k, what in found.items() if k[0] not in OF_THE_RUNTIME}
    for (path, line, _), what in sorted(found.items()):
        print(f"{shown(path)}:{line}: {what}")
    if found:
        sys.exit(1)
    print(f"shared_names: {len(files)} files, every name has one meaning")


main()
