"""Faults for the kit's own tests: tools/plant.py plants each in a copy of the
kit, where the test named beside it must go red. Needs EIGENSCRIPT, and what the
tests need (Xvfb and SDL2 for DRIVE)."""

RED = "^FAIL|FAILED"

DRIVE = "bash tests/test_drive.sh"
FRAMES = "bash tests/test_frames.sh"
LAYOUT = '"$EIGENSCRIPT" tests/test_gfx_layout.eigs'
COST = '"$EIGENSCRIPT" tests/test_gfx_cost.eigs'
PAINT = '"$EIGENSCRIPT" tests/test_gfx_paint.eigs'
PNG = "bash tests/test_gfx_png.sh"
NAMES = "bash tests/test_shared_names.sh"

FAULTS = [
    ("key-never-released", "gfx_drive.eigs", '_gfxdr_key of ["keyup", d.ups[k][1]]', "d.mx is d.mx", DRIVE),
    ("pointer-swapped", "gfx_drive.eigs", '{"type": "mousedown", "button": button, "x": x, "y": y}', '{"type": "mousedown", "button": button, "x": y, "y": x}', DRIVE),
    ("shift-not-sent", "gfx_drive.eigs", "event.shift is GFX_DRIVE.shift", "event.shift is false", DRIVE),
    ("draws-one-frame-late", "gfx_drive.eigs", "d.steps[j].frame <= d.frame + 1", "d.steps[j].frame <= d.frame", DRIVE),
    ("clock-runs-double", "gfx_drive.eigs", "d.ms is d.ms + 1.0", "d.ms is d.ms + 2.0", DRIVE),
    ("real-clock", "gfx_drive.eigs", "return floor of GFX_DRIVE.ms", "return floor of ((clock_ns_real of null) / 1000000)", DRIVE),
    ("stale-pixels-allowed", "gfx_drive.eigs", '_gfxdr_need of "gfx_read"', "d is 0", DRIVE),
    ("black-where-something-was-drawn", "gfx_drive.eigs", "GFX_DRIVE.blank == 1 and GFX_DRIVE.on != 1", "GFX_DRIVE.blank == 1", DRIVE),
    ("seed-ignored", "tools/drive.sh", '"$SEED" "$ALL"', '1 "$ALL"', DRIVE),
    ("root-not-looked-for", "tools/drive.sh", '[ ! -f "$ROOT/eigs.json" ]; do', "false; do", DRIVE),
    ("missing-picture-ignored", "tools/drive.sh", "then rc=3; fi", "then rc=0; fi", DRIVE),
    ("crash-ignored", "tools/drive.sh", '>"$WORK/out" 2>&1 || rc=$?', '>"$WORK/out" 2>&1 || true', DRIVE),
    ("kept-files-forgotten", "tools/drive.sh", '    cp -Rp "$KEEP/." "$WORK/app/"', "    true", DRIVE),
    ("renamed-files-missed", "tools/drive.sh", '    files_in "$WORK/app" | LC_ALL=C comm -13 "$WORK/had" -', "    true", DRIVE),
    ("old-names-stay", "tools/drive.sh", '|| rm -f "$KEEP/$f"', "|| true", DRIVE),
    ("lost-files-not-named", "tools/drive.sh", 'if [ -n "$wrote" ]; then', 'if [ -n "$wrote" ] && [ -n "$KEEP" ]; then', DRIVE),
    ("link-out-broken", "tools/drive.sh", 'if [ -e "$from" ]; then rm', "if false; then rm", DRIVE),
    ("link-out-written-through", "tools/drive.sh", 'rm "$link"; cp -RLp "$from" "$link"', 'ln -sfn "$(readlink -f "$from")" "$link"', DRIVE),
    ("copies-anything", "tools/drive.sh", '[ "$MB" -lt "${DRIVE_COPY_MB:-1024}" ] ||', "true ||", DRIVE),
    ("diff-blind-to-blue", "tools/frames.py", "zip(gaps[0::3], gaps[1::3], gaps[2::3])", "zip(gaps[0::3], gaps[1::3])", FRAMES),
    ("shrink-drops-a-row", "tools/frames.py", "for j in range(k)]", "for j in range(k - 1)]", FRAMES),
    ("paeth-wrong", "tools/frames.py", "p = a + b - c", "p = a + b + c", FRAMES),
    ("truncation-unnoticed", "tools/frames.py", "if len(body) != w * h * 3:", "if False:", FRAMES),
    ("window-edge-ignored", "gfx_layout.eigs", "if b.x + b.w > x + w + GFX_LAYOUT_TOUCH:", "if b.x + b.w > x + w + 9999:", LAYOUT),
    ("overlap-ignored", "gfx_layout.eigs", "if (not shadow) and", "if shadow and", LAYOUT),
    ("clip-ignored", "gfx_layout.eigs", "clip is a", "clip is null", LAYOUT),
    ("covered-text-kept", "gfx_layout.eigs", "seen is left", "seen is seen", LAYOUT),
    ("see-through-box-hides", "gfx_layout.eigs", "or a[alpha_at] >= 250", "or a[alpha_at] >= 0", LAYOUT),
    ("circle-as-its-box", "gfx_cost.eigs", "pixels is 0.7853981633974483 *", "pixels is 1.0 *", COST),
    ("rows-outside-counted", "gfx_cost.eigs", "(min of [round of bottom, win_h])", "(round of bottom)", COST),
    ("offscreen-paint-counted", "gfx_cost.eigs", "local iw is (min of [x + w, win_w]) - (max of [x, 0])", "local iw is w", COST),
    ("limit-off-by-one", "gfx_cost.eigs", "c[name] > top", "c[name] >= top", COST),
    ("misspelt-limit-accepted", "gfx_cost.eigs", "if not (has_key of [c, name])", "if false", COST),
    ("edge-half-a-pixel-out", "gfx_paint.eigs", "c.r / EDGE_PX], 0.5])", "c.r / EDGE_PX], 2.5])", PAINT),
    ("colour-not-kept", "gfx_paint.eigs", "red[i] / a * 255.0", "red[i] * 255.0", PAINT),
    ("limb-not-tapered", "gfx_paint.eigs", "add of [multiply of [t, r1 - r0], r0]", "add of [multiply of [t, r1 - r0], 0.0]", PAINT),
    ("facet-shifted", "gfx_paint.eigs", "(a[1] * ex - a[0] * ey) / l", "(a[1] * ex + a[0] * ey) / l", PAINT),
    ("light-never-ends", "gfx_paint.eigs", "relu of d, 1.0 / reach", "relu of d, 0.1 / reach", PAINT),
    ("checksum-seed-wrong", "gfx_png.eigs", "local crc is 0xFFFFFFFF", "local crc is 0", PNG),
    ("second-row-prediction", "gfx_png.eigs", "c is rgba[base + x - stride - 4]", "c is rgba[base + x - stride]", PNG),
    ("long-repeat-cut", "gfx_png.eigs", "if len_bits[lc] > 0:", "if len_bits[lc] > 1:", PNG),
    ("far-repeat-wrong", "gfx_png.eigs", "dist - dist_base[dc], dist_bits[dc]", "0, dist_bits[dc]", PNG),
    ("codes-too-long", "gfx_png.eigs", "if longest <= top:", "if longest <= 99:", PNG),
    ("adler-wrong", "gfx_png.eigs", "s2 is s2 + s1", "s2 is s2 + 1", PNG),
    ("compression-lost", "gfx_png.eigs", "tries < 8", "tries < 0", PNG),
    ("words-in-a-text-count", "tools/shared_names.py", "lambda m: re.sub(r\"[^\\n]\", \" \", m[0]), text)", "lambda m: m[0], text)", NAMES),
    ("a-long-list-is-many-lines", "tools/shared_names.py", "depth += sum(line.count(c) for c in \"([{\")", "depth += 0 * sum(line.count(c) for c in \"([{\")", NAMES),
    ("a-question-is-a-name", "tools/shared_names.py", " and q[1] not in QUESTIONS", "", NAMES),
    ("a-parameter-is-not-its-own", "tools/shared_names.py", 'own |= {define[1], *re.findall(r"(?:^|,)\\s*(\\w+)", define[2] or "")}', "own |= {define[1]}", NAMES),
    ("a-local-is-not-its-own", "tools/shared_names.py", 're.findall(r"\\blocal\\s+(\\w+)|', 're.findall(r"\\bnever\\s+(\\w+)|', NAMES),
    ("a-function-never-ends", "tools/shared_names.py", "if function and indent <= function[1]:", "if False:", NAMES),
    ("a-function-inside-ends-it", "tools/shared_names.py", "if define and not function:", "if define:", NAMES),
    ("what-is-set-in-vain-unseen", "tools/shared_names.py", "if there and len(there) == len(bound[name]):", "if False:", NAMES),
    ("adding-is-no-setting", "tools/shared_names.py", "(?:is\\b|[-+*/%]=)", "(?:is\\b)", NAMES),
    ("its-own-file-is-another", "tools/shared_names.py", "if there and len(there) == len(bound[name]):", "if there or name in bound:", NAMES),
    ("names-of-a-list-missed", "tools/shared_names.py", 're.findall(r"\\w+", q[1])]', "[]]", NAMES),
    ("twice-in-a-file-unseen", "tools/shared_names.py", 'there == path and "define" not in (was, kind)', "there == path", NAMES),
    ("a-value-set-again-found", "tools/shared_names.py", 'there == path and "define" not in (was, kind)', "False", NAMES),
    ("runtime-not-followed", "tools/shared_names.py", "    if runtime:\n", "    if False:\n", NAMES),
    ("runtime-judged", "tools/shared_names.py", "if k[0] not in OF_THE_RUNTIME", "if True", NAMES),
    ("project-not-followed", "tools/shared_names.py", "            places.append(above)\n", "", NAMES),
    ("missing-file-passes", "tools/shared_names.py", 'fail(f"{shown(path)}:{line} loads {name}, which is not there")', "continue", NAMES),
    ("unwritten-path-passes", "tools/shared_names.py", 'fail(f"{shown(path)}:{number} loads a file whose name is not written out")', "continue", NAMES),
    ("idle-remark-passes", "tools/shared_names.py", "if (path, line) not in used:", "if False:", NAMES),
    ("remark-without-a-reason", "tools/shared_names.py", 'replaces:\\s*\\S")', 'replaces:")', NAMES),
    ("new-frame-ignored", "gfx_layout.eigs", 'seen is []\n        elif', 'seen is seen\n        elif', LAYOUT),
]
