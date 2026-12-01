# Reads the Swift port corrects

The user decided that the port corrects these from the start (findings 21 and 26 in `director/zig-findings.md`), the director the one on reads of a clone that the freeze hazard, an undefined use, left with a header that disagrees with its tree, and the port's side the last two, on an iterator over a tree deeper than its stack, on 2026-12-01.
So they aren't in `tests/valid/` or the fixtures, and `run` refuses to run a script that uses them unless it's given
`--allow-port-differences`. Findings 8 and 9 were here too until the pin moved to `88c63db`, whose `2b8a980` does as the
port does, by the same changes as the fixes branch, so `none-into-buffer`, `stream-short-no-position` and
`stream-short-overwritten` are in `tests/valid/` now.

Each has two scripts, which differ only in what they expect. `<name>.zig.json` says what the Zig original does, and
`<name>.port.json` says what the port does, which for `stream-none` is also what this team's own branch with the
fixes does so far: `fix-findings-v4` on the fork `rgb/xitdb` (https://github.com/rgb/xitdb/tree/fix-findings-v4), which the
original doesn't have. On the Zig original the
first passes and the second fails, and `check.sh` holds it to that, so it notices if the original changes.
`second-zig.sh` reports which of the two each Zig checkout does.

| Scripts | Finding | Zig | Port |
|---|---|---|---|
| `stream-none` | 21 | streaming a slot set to nothing raises `UnexpectedTag` | it's an empty stream |
| `iterator-past-slice` | 26 | an iterator on a sliced array list with an unwritten element gives an element past the end | it stops at the end, and agrees with `array_list_get` |
| `iterator-from-key-past-size` | the director's ruling, 2026-11-15 | on a clone with fewer in its header than in its tree (`inputs/sorted-header-below-tree`), an iterator from a key whose place is past the size goes on to the tree's end | it gives nothing |
| `linked-iterator-deeper-than-64` | the port's decision, 2026-12-01 | on the hand-made trees of `linked-deeper-than-64`, 65 nodes deep or a cycle, an iterator raises `Overflow` when its stack of 64 levels runs out: at `next`, again each time, and at the iterator from a position | `InvalidBTreeNode` at the same ops, as its reads and writes give |
| `sorted-iterator-deeper-than-64` | the same | the same on `sorted-deeper-than-64`'s 65 nodes: at `next`, and at the iterator from a position or a key | `InvalidBTreeNode` at the same ops |
