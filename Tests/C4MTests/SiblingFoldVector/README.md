# Frames fold only among one folder's files

The trees of the Go reference's `cmd/c4/sequence_siblings_test.go`, each
scanned by the Go reference's `c4`: `<name>.unfolded.c4m` is `c4 id`,
`<name>.c4m` is `c4 id -S`. `gen_sibling_trees.py C4 WORK OUT` builds the
trees (the same paths, contents and times as that test) and writes both
scans; nothing here was written by hand. Two builds under umask 022 and
077 scan to the same bytes.

The scans were made with the Go reference built from its release/1.0.27
line with the fix for frames pooled across folders (c4 commit 46ac3e5);
the Go test checks every folder of each `-S` scan against a `-S` scan of
that folder alone.

| Tree           | What it holds                                                                 |
| -------------- | ----------------------------------------------------------------------------- |
| `shots`        | `frame.0001-0004.exr` in `shots/{s010,s020}/{comp,plates/bg}/`                |
| `two`          | `a/f.0001-0002.exr` and `b/f.0003.exr`: no folder holds a range               |
| `split`        | a render split over `part1/` (frames 1-3) and `part2/` (4-6)                  |
| `continuation` | `seq/` (frames 1-3) and `seq/sub/` (4-6)                                      |
| `deep`         | `x/y/z/` (frames 1-3) and `x/w/v/` (4-6)                                      |
| `samenumbers`  | `s010/` and `s020/`, frames 1-3 each, every frame its own content             |
| `samecontent`  | the same names, the same content in both folders                              |
| `noframes`     | no numbered files (a control)                                                 |

Every file holds its own path, except in `samecontent`, where it holds its
base name.
