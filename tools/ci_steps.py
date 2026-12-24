#!/usr/bin/env python3
"""Run before the push what CI will run after it: the commands of a workflow's
job, on a clean export of a commit.

  ci_steps.py WORKFLOW.yml [JOB] [--rev REV] [--skip WORD]... [--env NAME=VALUE]... [--list]

A local run is often green where CI is red because of a file that was never
committed, or because of the folder it was started in. Here every command runs
in a fresh export of the commit, from its root, with `bash -e`.

A job's commands are its `run:` steps and the `runCmd` of devcontainers/ci.
Actions (`uses:`) do not run here; they are listed. Leave out steps with
--skip, which takes a part of the step's name (building the runtime,
installing packages), and say with --env what a skipped step would have set.
What this cannot work out it refuses: ${{ }} expressions, and shells other
than bash and sh.

Ends with 0 if every command passed, 1 at the first that failed (as CI does),
and 2 if something could not be run, or nothing was there to run.
"""
import argparse
import os
import subprocess
import sys
import tempfile
import time

try:
    import yaml
except ImportError:
    print("ci_steps: needs PyYAML (python3-yaml)")
    sys.exit(2)


def fail(why):
    print(f"ci_steps: {why}")
    sys.exit(2)


def text_of(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def words_of(path):
    """What steps left in $GITHUB_ENV: NAME=value, or NAME<<END ... END."""
    got, lines = {}, iter(text_of(path).splitlines())
    for line in lines:
        name, eq, value = line.partition("=")
        if "<<" in name:
            name, end = line.split("<<", 1)
            rows = []
            for row in lines:
                if row == end:
                    break
                rows.append(row)
            got[name] = "\n".join(rows)
        elif eq:
            got[name] = value
    return got


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("workflow")
    a.add_argument("job", nargs="?")
    a.add_argument("--rev", default="HEAD")
    a.add_argument("--skip", action="append", default=[], metavar="WORD")
    a.add_argument("--env", action="append", default=[], metavar="NAME=VALUE")
    a.add_argument("--list", action="store_true", help="only say what would run")
    o = a.parse_args()

    git = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if git.returncode:
        fail("this folder is not in a git repository")
    root = git.stdout.strip()
    tar = subprocess.run(["git", "archive", o.rev], cwd=root, capture_output=True)
    if tar.returncode:
        fail(tar.stderr.decode().strip())
    changed = subprocess.run(["git", "status", "--short"], cwd=root, capture_output=True, text=True).stdout
    if o.rev == "HEAD" and changed:
        print(f"note     changed files that are not committed, and so not in this: {len(changed.splitlines())}")

    with tempfile.TemporaryDirectory() as d:
        subprocess.run(["tar", "-x", "-C", d], input=tar.stdout, check=True)
        # a repository again, because scripts ask git which files there are
        for c in (["init", "-q"], ["add", "-A", "-f"], ["-c", "user.name=ci", "-c", "user.email=ci@localhost", "commit", "-qm", "export"]):
            subprocess.run(["git", *c], cwd=d, check=True)
        path = os.path.join(d, o.workflow)
        if not os.path.isfile(path):
            fail(f"{o.rev} has no {o.workflow}")
        flow = yaml.safe_load(text_of(path))
        jobs = flow["jobs"]
        if not o.job and len(jobs) > 1:
            fail(f"which job? {', '.join(jobs)}")
        if o.job and o.job not in jobs:
            fail(f"no job is called {o.job}; there are {', '.join(jobs)}")
        job = jobs[o.job or next(iter(jobs))]

        temp = os.path.join(d, ".git", "ci_steps")
        os.makedirs(temp)
        kept = {n: os.path.join(temp, n) for n in ("GITHUB_ENV", "GITHUB_PATH", "GITHUB_OUTPUT", "GITHUB_STEP_SUMMARY")}
        for f in kept.values():
            open(f, "w").close()
        said = dict(e.split("=", 1) for e in o.env)
        ran = 0
        for step in job.get("steps", []):
            run, with_ = step.get("run"), step.get("with") or {}
            if run is None and str(step.get("uses", "")).startswith("devcontainers/ci@"):
                run = with_.get("runCmd")
            name = step.get("name") or (str(run).splitlines()[0] if run else step.get("uses", "?"))
            if run is None:
                print(f"not here {name}")
                continue
            if any(w.lower() in name.lower() for w in o.skip):
                print(f"skipped  {name}")
                continue
            env = {**(flow.get("env") or {}), **(job.get("env") or {}), **(step.get("env") or {})}
            env = {k: str(v) for k, v in env.items() if k not in said}
            unknown = [text for text in (run, *env.values(), str(step.get("working-directory", ""))) if "${{" in text]
            if unknown:
                fail(f"'{name}' needs something only GitHub knows: {unknown[0].strip()[:120]}\n  leave it out with --skip, or give the variable with --env")
            shell = str(step.get("shell") or (job.get("defaults") or {}).get("run", {}).get("shell") or "bash").split()[0]
            if shell not in ("bash", "sh"):
                fail(f"'{name}' runs in {shell}, not in bash")
            note = f"  (if: {step['if']}: not looked at)" if "if" in step else ""
            ran += 1
            if o.list:
                print(f"would    {name}{note}")
                continue
            path_now = os.pathsep.join([*text_of(kept["GITHUB_PATH"]).split("\n")[:-1], os.environ["PATH"]])
            all_env = {**os.environ, "CI": "true", "RUNNER_TEMP": temp, **kept, "PATH": path_now, **env, **words_of(kept["GITHUB_ENV"]), **said}
            t = time.time()
            r = subprocess.run([shell, "-e", "-c", run], cwd=os.path.join(d, step.get("working-directory", "")), env=all_env, text=True,
                               errors="replace", stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            print(f"{'FAILED' if r.returncode else 'ok':8} {name}  ({time.time() - t:.1f} s){note}", flush=True)
            if r.returncode:
                print("\n".join("    " + line for line in r.stdout.splitlines()[-40:]))
                sys.exit(1)
        if ran == 0:
            fail("nothing in this job runs here, so this says nothing about CI")


main()
