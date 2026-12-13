# The range-roundtrip vector's trees, scanned without sequence detection

`RangeRoundtripVector/` (a byte-identical copy of the Go reference repo's
`c4m/testdata/range-roundtrip-vector/` at c4 release/1.0.27 04a6517) holds
each case's tree as plain data (`trees.txt`) and its folded description
(`<case>.c4m`), as `c4 id -S` scans it. This port has no scanner, so the
input to its sequence detection is here: each `<case>.unfolded.c4m` is the
Go reference's `c4 id` (no `-S`), built from c4 release/1.0.27 04a6517, run
on that case's tree built from `trees.txt` (modes and times set, folders
timed last, deepest first; the `links` case has no tree, as in the vector).
No line was written by hand. A second build of the trees, under another
umask, scans to the same bytes.

`RangeRoundtripVectorTests` checks that `detectSequences` on each file here
writes the vector's `<case>.c4m` byte for byte.
