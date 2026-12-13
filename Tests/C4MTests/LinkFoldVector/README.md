# A symbolic link is never folded

Folders holding numbered symbolic links, each scanned by the Go reference's
`c4`: `<name>.unfolded.c4m` is `c4 id`, `<name>.c4m` is `c4 id -S`.
`gen_link_trees.py C4 WORK OUT` builds the folders and writes both scans;
nothing here was written by hand. Two builds under umask 022 and 077 scan
to the same bytes. The scans were made with the Go reference built from
its release/1.0.27 line at 355b51b.

| Folder       | What it holds                                                    |
| ------------ | ---------------------------------------------------------------- |
| `fileslinks` | files `f.0001-0003.exr`, links `f.0004-0006.exr` to `f.0001.exr` |
| `linksonly`  | links `f.0001-0003.exr` to `target.txt`, and `target.txt`        |

c4-swift folds the files and leaves every link a line of its own. The `-S`
scans here show the Go reference's range-of-links form (`-> f.[0001-0001].exr`
and `-> ...`), which c4-swift does not write; the tests use only their
files' range.

Every file holds its own name.
