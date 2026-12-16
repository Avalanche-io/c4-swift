# The shared C4 ID parse vector (1.0.28)

`cases.tsv` is a byte-for-byte copy of the suite's shared vector, made by
`gen.py` in the release audit (`AUDIT/runs/id-parse-vector/`). Never edit it
here; regenerate it there and copy it again.

The rule it carries, the maintainer's of 2026-12-16: a C4 ID is exactly 90
bytes, `c4` then 88 base58 digits (left-padded with `1`) naming a number
below 2^512. Anything else is not a C4 ID and is refused, never truncated,
wrapped, or accepted and ignored.

One case per line, tab-separated: the input as hex (it may hold bytes that
are not UTF-8), then what a parser must do.

| Expected          | Meaning                                                                                   |
| ----------------- | ----------------------------------------------------------------------------------------- |
| `ok <hex>`        | parses to this 64-byte digest                                                             |
| `refuse length`   | the input is not 90 bytes                                                                 |
| `refuse prefix`   | the first two bytes are not exactly `c4`                                                  |
| `refuse character <N>` | byte N (0-based) is outside the base58 alphabet; the first such byte is named        |
| `refuse range`    | 88 valid digits naming a number of 2^512 or more                                          |

The checks are made in that order: length, prefix, first bad character,
range. `IDParseVectorTests.swift` runs every line through
`C4ID.parse(utf8:)`, the one parser every route that reads C4 ID text uses,
and checks the digest or the `C4ID.ParseError` it names.
