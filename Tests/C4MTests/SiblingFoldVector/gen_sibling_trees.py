#!/usr/bin/env python3
"""Build the sibling trees of core's cmd/c4/sequence_siblings_test.go (the
same paths, contents and times) and scan each with a c4 binary, without and
with sequence detection.
usage: gen_sibling_trees.py C4_BINARY WORK OUT
writes OUT/<name>.unfolded.c4m (c4 id) and OUT/<name>.c4m (c4 id -S)."""
import os
import subprocess
import sys

TREES = {
    "shots": [f"shots/{s}/{k}/frame.000{i}.exr" for s in ("s010", "s020") for k in ("comp", "plates/bg") for i in range(1, 5)],
    "two": ["a/f.0001.exr", "a/f.0002.exr", "b/f.0003.exr"],
    "split": [f"part1/f.000{i}.exr" for i in (1, 2, 3)] + [f"part2/f.000{i}.exr" for i in (4, 5, 6)],
    "continuation": [f"seq/f.000{i}.exr" for i in (1, 2, 3)] + [f"seq/sub/f.000{i}.exr" for i in (4, 5, 6)],
    "deep": [f"x/y/z/f.000{i}.exr" for i in (1, 2, 3)] + [f"x/w/v/f.000{i}.exr" for i in (4, 5, 6)],
    "samenumbers": [f"{s}/f.000{i}.exr" for s in ("s010", "s020") for i in (1, 2, 3)],
    "samecontent": [f"{s}/f.000{i}.exr" for s in ("s010", "s020") for i in (1, 2, 3)],
    "noframes": ["docs/readme.txt", "docs/notes.txt", "src/main.go"],
}
BY_NAME = {"samecontent"}
STAMP = 1767323040  # 2026-01-02T03:04:00Z

c4, work, out = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(out, exist_ok=True)
env = dict(os.environ)
for name, files in sorted(TREES.items()):
    root = os.path.join(work, name)
    dirs = set()
    for f in files:
        p = os.path.join(root, f)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        content = os.path.basename(p) if name in BY_NAME else f
        with open(p, "w") as fh:
            fh.write(content + "\n")
        os.chmod(p, 0o644)
        os.utime(p, (STAMP, STAMP))
        d = os.path.dirname(p)
        while d != root:
            dirs.add(d)
            d = os.path.dirname(d)
    for d in sorted(dirs, key=len, reverse=True):
        os.chmod(d, 0o755)
        os.utime(d, (STAMP, STAMP))
    for suffix, args in ((".unfolded.c4m", ["id"]), (".c4m", ["id", "-S"])):
        r = subprocess.run([c4] + args + [root + "/"], stdout=subprocess.PIPE, env=env, check=True)
        with open(os.path.join(out, name + suffix), "wb") as fh:
            fh.write(r.stdout)
    print("scanned", name)
