# gfx_testkit

Tools for testing [EigenScript](https://github.com/InauguralSystems/EigenScript)
programs that draw, and a few for any program. [Consume](#consume) says how a
project gets them.

| I want to | Use | Needs a window? |
|---|---|---|
| test UI code and count or inspect its draw calls | `gfx_testkit.eigs`, headless `gfx_*` stubs | no |
| find text that leaves the screen, overlaps or is cut off | `gfx_layout.eigs` | no |
| stop a change from making frames expensive | `gfx_cost.eigs` | no |
| paint sprites, glows and textures from a script | `gfx_paint.eigs`, `gfx_png.eigs` | no |
| play a real program from a script and keep pictures of it | `tools/drive.sh` | no (a virtual one) |
| convert, tile, compare and measure those pictures | `tools/frames.py` | no |
| learn whether a test can fail at all | `tools/plant.py` | no |
| try another rule or number in a copy of the project | `tools/what_if.eigs` | no |
| tell what a change did from luck, seed by seed | `tools/compare_runs.eigs` | no |
| run what CI will run, before the push | `tools/ci_steps.py` | no |
| find names that the files of a program take from each other | `tools/shared_names.py` | no |

## Headless stubs

Load the kit before `lib/ui.eigs` (or any code that draws) and every draw
call lands in a recorder you can count and assert on.

It replaces the stub block that was copy-pasted into about 19 test files
across six repos (EigenScript#2170 census, `hq/reports/app-census-2170.md`
§7). This repo is `eigs-gfx-testkit`; the package name is `gfx_testkit`.

```eigenscript
load_file of "gfx_testkit.eigs"
load_file of "lib/ui.eigs"
go is button of ["go", 10, 20, 80, 30, "Go", (w) => null]

gfx_testkit_record of true
render of [go, 0, 0]
gfx_testkit_expect of ["text", 1]           # throws unless exactly 1
print of (gfx_testkit_calls of "text")[0][2]   # args of every gfx_text call
```

```
Go
```

## Find unreadable text

```eigenscript
load_file of "gfx_testkit.eigs"
load_file of "eigs_modules/gfx_testkit/gfx_layout.eigs"
gfx_testkit_record of true
draw_my_screen of null
for p in (gfx_layout_problems of [gfx_testkit_log of [], 800, 600]):
    print of p
```

```
text 'Energy 100' at 760,20 (120x14) leaves the 800x600 window at the right
text 'Tier 2' at 40,64 (72x14) runs into 'DNA 14' at 60,60 (72x14)
```

It reports text that leaves the window, is cut by the clip rectangle, runs
into other text, or is half covered by a box drawn later. Run it for each
screen at each window size you support. `gfx_layout_expect` takes the same
arguments and throws instead. It works on any list of `[kind, args]` pairs,
so a program with its own recorder can use it without the stubs.

## Hold a frame to a budget

```eigenscript
load_file of "gfx_testkit.eigs"
load_file of "eigs_modules/gfx_testkit/gfx_cost.eigs"
gfx_testkit_record of true
draw_my_screen of null
gfx_cost_expect of [gfx_testkit_log of [], 800, 600, {"calls": 400, "rows": 600, "screens": 12}]
```

```
gfx_cost: rows: 1843, limit 600 (most of it polygon: 1843)
```

A time changes with the machine; these counts do not, so a test can hold them.
`calls` is draw calls, `rows` is pixel rows filled by `gfx_polygon`, and
`screens` is the area painted, in windowfuls. Rows are counted because a
polygon costs by its height: on v0.49.0 one 80 rows high takes about 80 us
where a circle takes 14 and an image under 1
([EigenScript#3233](https://github.com/InauguralSystems/EigenScript/issues/3233)).
`gfx_cost` returns the counts, in total and by kind of call.

## Paint sprites from a script

```eigenscript
load_file of "eigs_modules/gfx_testkit/gfx_png.eigs"
load_file of "eigs_modules/gfx_testkit/gfx_paint.eigs"
c is canvas_new of [64, 64, 32, 32, 20]        # origin in the middle, 20 px to a unit
ball is d_disc of [c, 0.0, 0.0, 1.0]
lay of [c, multiply of [halo of [ball, 0.5], 0.4], [90, 255, 220]]
lay_shape of [c, ball, [20, 120, 130], 0.9]
lay_shape of [c, d_shell of [ball, 0.05], [190, 255, 240], 1.0]
png_write of ["ball.png", c.w, c.h, canvas_bytes of c]
```

Smooth edges, glows, gradients and transparency, with no window and no other
program. Shapes are discs, ovals, tapering limbs and convex facets, which can
be joined, cut, melted together or hollowed; the comments in `gfx_paint.eigs`
list them. `png_write` takes any `w * h * 4` bytes, so it works without the
painter too. Bake at development time and commit the pictures; the game then
draws each one with a single `gfx_image_draw`.

## Play a program and keep pictures

```sh
tools/drive.sh -t story.tape -o pictures game.eigs
```

`story.tape` is a list of steps, one a line: a frame number (or `+n`, counted
from the step above) and what happens then.

```
2 shot menu
+5 key return
+20 hold w 90
+100 click 480 300
+2 shot fighting
+5 quit
```

The verbs are `key`, `hold`, `down`, `up`, `click`, `press`, `release`,
`move`, `wheel`, `resize`, `shot` and `quit`; `gfx_drive.eigs` describes each.
Keys are called what the runtime calls them (Enter is `return`), and a tape with
any other name is refused: a key that does nothing would look like a program that
ignores it.

`pictures/` gets one PNG a `shot` and, when there are several, `sheet.png`
with all of them.

The program is the real one, unchanged, drawing in a real window on a virtual
screen. Input comes from the tape and time from a virtual clock, so the same
tape gives the same pixels every time and nothing is slept through. Only the
frames with a picture are drawn. `-a` draws them all, for a program that
paints over its last frame or reads pixels back; a program that reads pixels
from an undrawn frame is stopped with a message, never given old ones. If it
only reads one to wait for the graphics, `-b` lets it read black there.

A program that does not end is stopped after a minute (`-l SECONDS`), which gives
exit code 124.

It runs in a copy of its project, so it can save without touching your files.
What it wrote is named at the end and then gone. With `-k DIR` it is kept, and
the next run with the same `DIR` begins with it, like a second start: without
that a game seems to forget everything when it closes.

`tools/frames.py` works on the results:

```sh
tools/frames.py diff before.png after.png changed.png   # exit 0 only if identical
tools/frames.py sheet all.png pictures/*.png
tools/frames.py stats pictures/01-menu.png
```

`drive.sh` needs Xvfb, SDL2 and Python 3, and a runtime with
`EIGS_GFX_DUMP` (EigenScript v0.49.0 or later); `frames.py` needs only
Python 3.

## Ask whether a test can fail

A test that has only ever passed has not shown that it would notice anything.
`tools/plant.py` puts one fault at a time into a copy of a project, runs the
test there and demands that it goes red. It works for any project in git and
any test that a shell can start; nothing in it is about graphics.

```python
# tests/faults.py
RED = "ASSERT FAIL"          # what a failed check prints, a regular expression
STEP = '"$EIGENSCRIPT" tests/test_step.eigs'
FAULTS = [                   # name, file, the text there, what takes its place, the test
    ("gravity pulls up", "src/step.eigs", "vy is vy + g", "vy is vy - g", STEP),
    ("walls let through", "src/step.eigs", "if x > w:", "if false:", STEP),
]
```

```sh
python3 tools/plant.py tests/faults.py                    # all of them, four at a time
python3 tools/plant.py tests/faults.py "gravity pulls up" # just this one
python3 tools/plant.py tests/faults.py --lands            # does each still find its text?
```

Every test first runs without a fault, because one that is red already would
"catch" everything. A fault is then `caught`, `MISSED`, or `BROKEN`: its text
is no longer in the file exactly once, the test stopped without a failed
check, or it ran out of time. A broken one says nothing about the test, so it
has an exit code of its own (2; a missed one gives 1).

A list goes stale when the code moves on, and nobody sees it until the list is
run. `--lands` runs no test and takes no time, so it can stand beside the linter.

`--test 'COMMAND'` puts another test in the place of the ones in the list, and can be
given more than once: which of my tests would notice this fault?

## Change a rule, and know what that did

```eigenscript
# play.eigs, a program of yours: one row for every seed
load_file of "src/rules.eigs"
rows is ["seed,range"]
for i in range of 20:
    seed_random of i
    speed is 12 + (random of null) - 0.5
    append of [rows, f"{i},{speed * speed / GRAVITY}"]
write_text of [(args of null)[0], (join of [rows, "\n"]) + "\n"]
```

```sh
eigenscript play.eigs /tmp/before.csv
eigenscript eigs_modules/gfx_testkit/tools/what_if.eigs "GRAVITY is 8.0" -- play.eigs /tmp/after.csv
eigenscript eigs_modules/gfx_testkit/tools/compare_runs.eigs /tmp/before.csv /tmp/after.csv
```

```
20 runs on the same seeds; 0 left out for want of a partner
                    before     after    change   95% interval of the change
range                 14.7      18.0       3.3   3.23 .. 3.38          UP
```

`what_if.eigs` runs any program of your project in a copy of it, with one or
more lines or pieces of text changed. What does not fit exactly one place is an
error, so a number that was renamed is never "tried" without being changed.

`compare_runs.eigs` pairs the rows of two files by `seed`, so both sides had the
same luck, and gives a 95% interval for the change of every other column. Where
there are too few pairs, or only a few of them differ, it gives no verdict. With
a column `pilot` each player is compared alone.

## Run CI's steps before the push

```sh
python3 tools/ci_steps.py .github/workflows/test.yml test --skip build --skip install
```

runs the commands of that job on a clean export of the commit, from its root,
with `bash -e`, and stops at the first that fails. Files that were never
committed are not there, and it does not matter which folder you are in: the
two things that make a local run green and CI red. The `runCmd` of
`devcontainers/ci` counts as a command. What it cannot work out (`${{ }}`,
other shells) it refuses, and a job in which nothing ran is not a pass.

## Give every name one meaning

Files loaded with `load_file` share one scope. If a test has a helper of the
same name as a function of the program it tests, the helper replaces it
([EigenScript#3239](https://github.com/InauguralSystems/EigenScript/issues/3239)).
If a function sets a name of another file, the program goes on with the old value
([EigenScript#3234](https://github.com/InauguralSystems/EigenScript/issues/3234)).
Neither says a word, and the linter reads one file at a time.

```sh
python3 tools/shared_names.py                      # every .eigs file in git here
python3 tools/shared_names.py tests/test_step.eigs # one program and what it loads
```

```
tests/test_step.eigs:13: this toss replaces the one of src/scene.eigs:94
tests/test_step.eigs:31: faster sets SPEED, which belongs to src/rules.eigs:4 and does not change. Is it `local`?
```

It takes a fraction of a second, so it can stand beside the linter. Where a file
means to replace a value, a remark on that line says why, and is refused once it
has become idle: `WIDTH is 320    # replaces: the test draws into a small window`.

## Consume

```sh
eigenscript --pkg add --dev InauguralSystems/gfx_testkit https://github.com/InauguralSystems/eigs-gfx-testkit v0.2.0
```

This clones into `eigs_modules/gfx_testkit/` and pins the commit in
`eigs.lock.json`. Commit `eigs.json` and `eigs.lock.json`; CI reproduces the
tree with `eigenscript --pkg install` and checks it with
`eigenscript --pkg verify`.

What this README calls `tools/plant.py` is then
`eigs_modules/gfx_testkit/tools/plant.py`, and so on for the other tools.

**Load it; don't import it.** The stubs only work as global definitions
that shadow the `gfx_*` builtins for whatever is loaded after them.
`import gfx_testkit` would put them in a namespace, where `lib/ui.eigs`
never sees them.

**How the path resolves.** Write `load_file of "gfx_testkit.eigs"` from any
test file in the project. `load_file` and `import` share one resolution
chain: after the test file's own directory, the runtime walks up from that
directory looking for `eigs_modules/gfx_testkit/gfx_testkit.eigs` and stops
at the first directory with an `eigs.json`, the project root. So a test in
`test/` or `tests/sub/` finds the package without a `../`. (The
project-root form, `load_file of "eigs_modules/gfx_testkit/gfx_testkit.eigs"`,
also resolves, and it is the one for every other file of the package.) A file
named `gfx_testkit.eigs` next to the test would win over the package, as any
project file does.

**It is a test-only dependency**, which `--dev` says: it goes in `dev_deps`,
and `--pkg install --no-dev` leaves it out.

## What it stubs

| Call | Behaviour |
|---|---|
| `gfx_open`, `gfx_close`, `gfx_clear`, `gfx_rect`, `gfx_rrect`, `gfx_line`, `gfx_point`, `gfx_circle`, `gfx_polygon`, `gfx_text`, `gfx_fb`, `gfx_blend_mode`, `gfx_title`, `gfx_present` | Counted; logged as `[kind, args]` while recording is on. `gfx_open` returns 1, the rest null. An unknown blend mode raises `value`. |
| `gfx_image_load`, `gfx_image_capture`, `gfx_image_size`, `gfx_image_draw`, `gfx_image_free` | Counted; captures and draws are logged. Handles are real: a closed or invented one raises `value`. `gfx_image_load` reads the size from the PNG header, so a missing file raises `io`. |
| `gfx_font_open`, `gfx_font_close` | Counted. Any path opens, because a test machine need not have the face. A closed handle raises `value`. |
| `gfx_driver` | Counted as `"driver"` and omitted from the draw log. Returns `null` even after `gfx_open` because the kit creates no SDL window. |
| `gfx_read` | Counted; null, because there are no pixels. |
| `gfx_clip` | As above, and the current clip is kept (`gfx_clip of null` clears it). |
| `gfx_poll` | The next queued event whose frame has been reached, else null. |
| `gfx_delay` | Advances the frame counter by one. No time passes. |
| `gfx_ticks` | A clock that adds a step per call (default: first call 1000, then +1000). |
| `gfx_text_width`, `gfx_text_height`, `gfx_text_ink` | The 5x7 bitmap-font math (`len * 6 * scale`, `7 * scale`), or null with metrics off. With a font handle, 0.6 of its size a character and 1.2 of it high. |
| `win_key` | The next queued EigenOS key code, else -1. |

Every stub takes one parameter, so any call shape binds: `gfx_rect of
[x, y, w, h, r, g, b]`, `gfx_clip of null` and `gfx_delay of 8` all work.

## API

| Function | Does |
|---|---|
| `gfx_testkit_record of on` | Start (`true`) or stop logging. Off by default. Counting is always on. |
| `gfx_testkit_count of kind` | Calls of one stub since the last reset (`"rect"`, `"poll"`, `"text_width"`, ...). |
| `gfx_testkit_expect of [kind, n]` | Returns true, or throws `gfx_testkit: expected n kind call(s), got m`. |
| `gfx_testkit_calls of kind` | The args of each logged call of that kind, in order. |
| `gfx_testkit_log of []` | Every logged `[kind, args]` pair. |
| `gfx_testkit_clip of []` | The clip rect last set, or null. |
| `gfx_testkit_ticks of [start, step]` | Configure the clock. `step` 0 makes it constant at `start`. |
| `gfx_testkit_metrics of on` | Text metrics on (default) or off. Call it **before** loading `lib/ui.eigs`: the toolkit probes once, at load, and with metrics off it takes its own fallback. |
| `gfx_testkit_feed of [frame, event]` | Queue an event for `gfx_poll` once `frame` delays have passed. Feed in frame order. |
| `gfx_testkit_key of code` | Queue a key code for `win_key`. |
| `gfx_testkit_reset of []` | Forget calls, log, clip, tape, keys and frames, and restart the clock. Settings are kept. |

State lives in one global dict, `GFXTK`; `GFXTK_OUTPUT_KINDS` lists the
logged kinds.

## Per-consumer settings

The union of the six consumers' stub behaviour, and what each needs:

| Consumer | Its stub block | Special requirement | Setting |
|---|---|---|---|
| liferaft, eddy, EigenRegex | `test_viz_ui.eigs`, `test_explorer_ui.eigs`, `test_s12_tester_ui.eigs` | Clock +1000 per call; deterministic bitmap metrics | none (the defaults) |
| DeslanStudio | 11 `tests/test_*_view.eigs` and friends | Clock must advance (+500) so two clicks are never read as a double-click; a gated recorder (`DRAW.on`); no metric stubs, so the toolkit's fallback | `gfx_testkit_ticks of [0, 500]`, `gfx_testkit_record of true`, `gfx_testkit_metrics of false` |
| EigenScript | `tests/test_ui.eigs` | Gated recorder off by default, clip recorded; constant clock 1000; bitmap metrics | `gfx_testkit_ticks of [1000, 0]` |
| EigenOS | `tools/*_twin_hosted.eigs` | Frame-keyed `gfx_poll` tape stepped by `gfx_delay`; `win_key` queue returning -1 when empty; a clock with its own step (+50) | `gfx_testkit_feed`, `gfx_testkit_key`, `gfx_testkit_ticks of [0, 50]` |

Not in this package, because they are not gfx: DeslanStudio's `audio_*`
stubs (`tests/test_shell.eigs`) and EigenOS's `task_*` scheduler stubs
(`desktop_twin_hosted.eigs`). They stay in those tests.

What a stub cannot see: anything the C renderer does. These stubs prove
control flow and structure; only real pixels (`tools/drive.sh`, `gfx_read`)
prove what the user sees (EigenScript#599).

## Develop

```sh
eigenscript tests/test_gfx_testkit.eigs   # unit tests, every stub
bash tests/test_smoke.sh                  # installed as this README says, with every example in it
bash tests/coverage.sh                    # every gfx_* builtin the runtime has is stubbed, and a tape's keys have its names
eigenscript tests/test_gfx_layout.eigs    # each layout rule, broken and kept
eigenscript tests/test_gfx_cost.eigs      # counts against figures worked out by hand
eigenscript tests/test_gfx_paint.eigs     # areas and mixed colours, the same way
bash tests/test_gfx_png.sh                # 41 pictures read back by Python's own decoder
bash tests/test_frames.sh                 # frames.py on pictures checked by hand
bash tests/test_drive.sh                  # drive.sh end to end (needs Xvfb and SDL2)
bash tests/plant_drop.sh                  # each stub planted to drop its call; tests must go red
bash tests/test_plant.sh                  # plant.py on a small project that fools its test in every way
bash tests/test_ci_steps.sh               # ci_steps.py on a workflow for every case
bash tests/test_shared_names.sh           # shared_names.py on a project with a name of every kind
eigenscript tests/test_run_stats.eigs     # comparisons of noise with noise, and of a real change
bash tests/test_what_if.sh                # what_if.eigs and compare_runs.eigs on a small project
python3 tools/plant.py tests/faults_tools.py  # faults planted in the tools; tests must go red
bash tools/check_tmp_eigs_json.sh         # TMP plants mention eigs.json (EigenScript #1106)
```

CI builds EigenScript from source and runs all of them on every push and PR,
and daily on a schedule.

### Which EigenScript

The kit tracks EigenScript `main`: CI clones it at HEAD, with no pin. The
kit's job is to stand in for the runtime's current `gfx_*` builtins, so it
follows the runtime rather than a snapshot of it. The daily run is what makes
that safe: a change on EigenScript `main` that breaks the kit shows within a
day, without a push here.

GitHub turns off a public repository's schedule after 60 days with no
activity. The workflow's `keepalive` job re-enables the workflow through the
API on every scheduled run, the call the `gh-workflow-keepalive` action uses
to keep a schedule alive. If the schedule is ever found off (Actions tab,
workflow "CI"), enable it there or with
`gh workflow enable test.yml --repo InauguralSystems/eigs-gfx-testkit`.

A consumer still pins the kit's own commit in its lockfile (below), so a kit
change reaches a consumer only when it moves that pin.

## Publish

A release is a git tag (`v0.2.0`); consumers' lockfiles pin the commit.
Cut a new tag rather than moving one.

## License

MIT, see [LICENSE](LICENSE).
