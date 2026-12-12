# subtract vector

`base.c4m` is a byte-for-byte copy of the Go reference's
`c4m/testdata/changeset-vector/base.c4m`, a scan written by the `c4` CLI:

```
top.txt
sub/
  gone.txt
  mid.txt
  deep/
    leaf.txt
```

`SubtractAncestorsTests` subtracts parts of it and checks that the result
keeps every folder above what remains, re-derives each folder it changed,
and reads back, after `marshal` and `unmarshal`, at exactly the paths meant.
