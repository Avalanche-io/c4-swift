# Each field of the fold's group key keeps its frames apart

One folder per field of the key frames are grouped by, each scanned by the
Go reference's `c4`: `<name>.unfolded.c4m` is `c4 id`, `<name>.c4m` is
`c4 id -S`. `gen_key_trees.py C4 WORK OUT` builds the folders and writes
both scans; nothing here was written by hand. Two builds under umask 022
and 077 scan to the same bytes.

The scans were made with the Go reference built from its release/1.0.27
line with every string field of its group key quoted (c4 PR #287,
release/1.0.27 355b51b). The folder field is covered by `SiblingFoldVector`.

| Folder      | What it holds                                   | `c4 id -S` gives                            |
| ----------- | ----------------------------------------------- | ------------------------------------------- |
| `pipe`      | `f\|0001x`…`f\|0003x` and `f0001\|x`…`f0003\|x` | `f\|[0001-0003]x` and `f[0001-0003]\|x`     |
| `pipeshort` | `f\|0001x`, `f\|0002x`, `f0003\|x`              | no range                                    |
| `suffixes`  | `f.0001-0003.exr` and `f.0001-0003.dpx`         | `f.[0001-0003].exr` and `f.[0001-0003].dpx` |
| `widths`    | `f.01-03.exr` and `f.0001-0003.exr`             | `f.[01-03].exr` and `f.[0001-0003].exr`     |

Every file holds its own name.
