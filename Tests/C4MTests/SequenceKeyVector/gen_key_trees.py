#!/usr/bin/env python3
"""Build one folder per field of the fold's group key and scan each with a c4
binary, without and with sequence detection.
usage: gen_key_trees.py C4_BINARY WORK OUT
writes OUT/<name>.unfolded.c4m (c4 id) and OUT/<name>.c4m (c4 id -S)."""
import os
import subprocess
import sys

TREES = {
    # prefix and suffix: names that differ only in where a "|" falls
    "pipe": ["f|0001x", "f|0002x", "f|0003x", "f0001|x", "f0002|x", "f0003|x"],
    "pipeshort": ["f|0001x", "f|0002x", "f0003|x"],
    # one prefix, two suffixes
    "suffixes": [f"f.000{i}.{x}" for x in ("exr", "dpx") for i in (1, 2, 3)],
    # one prefix and suffix, two padding widths
    "widths": [f"f.0{i}.exr" for i in (1, 2, 3)] + [f"f.000{i}.exr" for i in (1, 2, 3)],
}
STAMP = 1767323040  # 2026-01-02T03:04:00Z

c4, work, out = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(out, exist_ok=True)
for name, files in sorted(TREES.items()):
    root = os.path.join(work, name)
    os.makedirs(root)
    for f in files:
        p = os.path.join(root, f)
        with open(p, "w") as fh:
            fh.write(f + "\n")
        os.chmod(p, 0o644)
        os.utime(p, (STAMP, STAMP))
    os.chmod(root, 0o755)
    os.utime(root, (STAMP, STAMP))
    for suffix, args in ((".unfolded.c4m", ["id"]), (".c4m", ["id", "-S"])):
        r = subprocess.run([c4] + args + [root + "/"], stdout=subprocess.PIPE, check=True)
        with open(os.path.join(out, name + suffix), "wb") as fh:
            fh.write(r.stdout)
    print("scanned", name)
