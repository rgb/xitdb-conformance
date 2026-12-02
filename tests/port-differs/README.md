# Where the Swift port differs from the original

These are behaviours in which the Swift port does something other than the Zig original, and in which another port may
do either. So the suite holds a port to neither side: they aren't in `tests/valid/` or the fixtures, and `run` refuses to
run a script that uses them unless it's given `--allow-port-differences`.

Most are reads the port corrects from the start. The user decided findings 21 and 26 (in `director/zig-findings.md`),
the director the one on reads of a clone that the freeze hazard, an undefined use, left with a header that disagrees with
its tree, and the port's side the last two, on an iterator over a tree deeper than its stack, on 2026-12-01. Findings 8
and 9 were here too until the pin moved to `88c63db`, whose `2b8a980` does as the port does, by the same changes as the
fixes branch, so `none-into-buffer`, `stream-short-no-position` and `stream-short-overwritten` are in `tests/valid/` now.

**`write_if_empty` is the one fix the original's author declined.** Finding 17 is that it goes by the cursor's own copy
of its slot, however stale, so it can overwrite a value written since through another cursor, or hold back from a slot
emptied since. The port and the fixes branch go by the slot as it is now. It was put to the author as
https://github.com/xit-vcs/xitdb/issues/14 on 2026-12-02, and the author closed it: the low-level API isn't meant to
protect a caller from misuse, and an extra read in every `writeIfEmpty` isn't the right tradeoff. The user decided the same day that
the port keeps its rule. So it's a difference for good, and its two scripts, which were a fixture from the fixes branch
and a corner of `path-api-edges` and its variant, are pairs here. `run` refuses it only with `--port`, which is where
the fixtures come from, as four generated scripts only for Zig (`compact-203`, `gen-16`, `reads-101`, `reads-107`) do
what the original does there.

Each has two scripts, which differ only in what they expect. `<name>.zig.json` says what the Zig original does, at
`88c63db`, and `<name>.port.json` says what the Swift port does. For `stream-none` and both `write-if-empty` pairs, that's
also what this team's own branch with the fixes does: `fix-findings-v4` on the fork `rgb/xitdb`
(https://github.com/rgb/xitdb/tree/fix-findings-v4), which the original doesn't have. On the Zig original the first
passes and the second fails, and `check.sh` holds it to that, so it notices if the original changes. `second-zig.sh`
reports which of the two each Zig checkout does.

**What `run`'s refusal means for a port.** It's about this repository's scripts, and not something a port does: `run
--port` is what makes the fixtures, so refusing there keeps every fixture off these behaviours, and a script can show
them only here, with `--allow-port-differences`. A port's runner doesn't refuse them. A port that follows the original
passes each `.zig.json`, one that does as the Swift port does passes each `.port.json`, and a port that runs only the
fixtures meets neither.

| Scripts | Finding | Zig | Port |
|---|---|---|---|
| `stream-none` | 21 | streaming a slot set to nothing raises `UnexpectedTag` | it's an empty stream |
| `iterator-past-slice` | 26 | an iterator on a sliced array list with an unwritten element gives an element past the end | it stops at the end, and agrees with `array_list_get` |
| `iterator-from-key-past-size` | the director's ruling, 2026-11-15 | on a clone with fewer in its header than in its tree (`inputs/sorted-header-below-tree`), an iterator from a key whose place is past the size goes on to the tree's end | it gives nothing |
| `linked-iterator-deeper-than-64` | the port's decision, 2026-12-01 | on the hand-made trees of `linked-deeper-than-64`, 65 nodes deep or a cycle, an iterator raises `Overflow` when its stack of 64 levels runs out: at `next`, again each time, and at the iterator from a position | `InvalidBTreeNode` at the same ops, as its reads and writes give |
| `sorted-iterator-deeper-than-64` | the same | the same on `sorted-deeper-than-64`'s 65 nodes: at `next`, and at the iterator from a position or a key | `InvalidBTreeNode` at the same ops |
| `write-if-empty-unseen-value` | 17, declined upstream (issue 14), 2026-12-02 | through a cursor made on an empty slot, with a value written there since through another cursor, `write_if_empty` overwrites the value | it leaves the value, as the slot as it is now isn't empty |
| `write-if-empty-emptied-slot` | the same | through a cursor whose copy has a pair, with the map's slot emptied since by a remove, `write_if_empty` holds back | it writes, as the slot as it is now is empty. Both write through a cursor made on an empty slot with a `none` written there since |
