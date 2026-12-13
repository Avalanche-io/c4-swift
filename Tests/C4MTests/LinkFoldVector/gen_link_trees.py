#!/usr/bin/env python3
"""Build folders holding numbered symbolic links and scan each with a c4
binary, without and with sequence detection.
usage: gen_link_trees.py C4_BINARY WORK OUT
writes OUT/<name>.unfolded.c4m (c4 id) and OUT/<name>.c4m (c4 id -S)."""
import os
import subprocess
import sys

TREES = {
    # three files, and three links of the same pattern to the first
    "fileslinks": (["f.0001.exr", "f.0002.exr", "f.0003.exr"],
                   [(f"f.000{i}.exr", "f.0001.exr") for i in (4, 5, 6)]),
    # three links of one pattern, to a file whose name holds no number
    "linksonly": (["target.txt"],
                  [(f"f.000{i}.exr", "target.txt") for i in (1, 2, 3)]),
}
STAMP = 1767323040  # 2026-01-02T03:04:00Z

c4, work, out = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(out, exist_ok=True)
for name, (files, links) in sorted(TREES.items()):
    root = os.path.join(work, name)
    os.makedirs(root)
    for f in files:
        p = os.path.join(root, f)
        with open(p, "w") as fh:
            fh.write(f + "\n")
        os.chmod(p, 0o644)
        os.utime(p, (STAMP, STAMP))
    for link, target in links:
        p = os.path.join(root, link)
        os.symlink(target, p)
        os.lchmod(p, 0o755)
        os.utime(p, (STAMP, STAMP), follow_symlinks=False)
    os.chmod(root, 0o755)
    os.utime(root, (STAMP, STAMP))
    for suffix, args in ((".unfolded.c4m", ["id"]), (".c4m", ["id", "-S"])):
        r = subprocess.run([c4] + args + [root + "/"], stdout=subprocess.PIPE, check=True)
        with open(os.path.join(out, name + suffix), "wb") as fh:
            fh.write(r.stdout)
    print("scanned", name)
