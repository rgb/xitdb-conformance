# What the port's agreed differences touch

After its parity gate, the Swift port adopts guards and fixes that the Zig original doesn't have
(`director/zig-findings.md`, D17, D18, D19 and D22). This says which scripts rely on what each one changes, and what would
happen to each script. **All of it has been done**, apart from finding 23, which was deferred. The next section says what the
fixtures are now, and each section after it says why.

## How this was found

**The lists are generated.** `run --note-port-changes` prints a line for each place a script relies on one of these, and
`./impact.sh` fills in the lists below from every script in the repository. The number after a name is how many ops. The
gate fails if the lists aren't what the scripts do, so a new script that relies on one of these shows up here. A
`<name>--<commit>` script in `tests/from-other-zig` isn't listed, as it's a version of one that is, and the Zig at
`89da8e7` can't get to the end of it.

**Three of the changes were tried.** `./impact.sh --prototypes` makes findings 12, 17 and 23 in a scratch copy of Zig
and runs every script against it. Where this document says "the prototype", that's what ran, and everything else in a
"what happens" column is reasoned. Those results are from the scripts at `5b3d5b6`, and from `deep-sorted-existing`, which came after and changes nothing in any of them. They aren't in the gate, as it's slow.
They ran on Zig at `6b93af1`, and haven't been run again since the move to `89da8e7`, so they aren't current.

**A script not listed under a change doesn't rely on it.** It can run as it is, as far as that change goes.

## What can happen to a script

| | What it means |
|---|---|
| **Variant** | A copy of the script as `tests/port-variants/<name>--port`, where the op gets `expect_error` with the port's error, and whatever came after it is adjusted |
| **Only for Zig** | It's in `tests/zig-only.txt`, so it isn't a fixture, and goes on running on Zig |
| **`safe-*`** | A generated script that stops doing this, as `gen --port-safe` has a rule for it. The same seed gives another script |
| **Nothing** | |

**A variant still has an oracle.** Zig doesn't have these guards, so it can't run one alone. But a guard that refuses before it
writes anything leaves the file as if the op had never been there, and that's what `run --port` does, with the Zig engine for the
rest. That depends on the guard writing nothing, which the port's brief holds it to. It doesn't work for what changes what's
written and raises nothing, like finding 17, which needs a Zig with the change.

## What the fixtures are now

They're what the port has to do once it has its guards. `SCRIPT-FORMAT.md` section 11 says exactly what those do, and
`run --port` acts them out on the Zig engine, which is where the expected files come from. It dies on a write the port would
refuse, unless the script says so with `expect_error`. So a fixture can't rely on anything listed below without pinning it,
and the gate runs them all that way.

**A script that does what the port refuses isn't a fixture.** It goes on running on Zig, in the gate and `mutants.sh`, as
what Zig does hasn't changed. `tests/zig-only.txt` lists all 47, with the gate holding it to what `run --port` refuses. That's
33 of the 42 generated scripts, and these 14, each with a version of its own in `tests/port-variants`:

| Script | Its variant `<name>--port` | Expected file from |
|---|---|---|
| `04-rollback` | The transaction that used to commit after a failed op is poisoned, and rolled back. A new one shows that an op that failed before writing anything poisons nothing | `89da8e7` |
| `overwriting-committed-bytes` | Each write through a kept cursor raises `StaleCursor`, an init too, and nothing is overwritten. The writes that only skip an init part raise `ImmutableBytes` (D24): the list's through a fresh cursor, with nothing written before them, and the map's in a transaction of its own, which it poisons, as the get that adds a key writes the entry first. The earlier moment is as it was. It also has a read and a write through a cursor from a rolled-back transaction, and ends with a write from before a `db_freeze` | `89da8e7` |
| `path-api-edges` | The part after a remove raises `PathPartMustBeAtEnd`. What poisons is in a transaction of its own, so that the other corners go on committing | `88c63db` |
| `path-api-edges-sorted` | The same | `89da8e7` |
| `every-construct-linked` | What a concat gives back counts as made before it, so it and the cursors from before it raise `StaleCursor`, on each kind of write, an init included. They can still be read. The way on is an init through the transaction's body, and finding 22's pin goes that way | `bd6abc3` |
| `every-construct-sorted` | Writing a key through a pair raises `CursorNotWriteable` | `89da8e7` |
| `recovery-open-errors`, `recovery-open-errors-version-1` | `UntrustedRootHeader` where the root header can't be trusted, and then `recover`, down to losing the last commit and going on from there, in version 2 and on a version 1 file | `89da8e7` |
| `replicate-bad-trailer` | The same, on a replica | `89da8e7` |
| `compact-roots` | The two compactions of a history with no last moment raise `EmptyLastMoment`, and so does one into a target with something in it. Written, the last moment compacts. Since `89da8e7` one appended and never written is a moment set to nothing, which compacts, and a version 1 history whose last slot is truly empty is refused | `89da8e7` |
| `held-init-after-freeze`, `held-init-after-root-copy` | Each init through a cursor held from before a freeze raises `StaleCursor` (D24), and the way on is from the transaction's body or through a cursor made from it since the freeze. Nothing is lost, and the clone is as it was | `89da8e7` |
| `overwriting-committed-bytes-linked`, `overwriting-committed-bytes-sorted` | The write that skips an init part raises `ImmutableBytes`. Through a fresh cursor at the committed collection nothing is written before it, and the same write with the init goes into a copy. Through the moment's map, as in the original, the get copies first, so the transaction is poisoned and rolled back | `89da8e7` |

"From `89da8e7`" means the gate runs it, and that the fixes branch at `bd6abc3` gives the same bytes. "From `88c63db`" means the gate runs it at the pin: `path-api-edges--port` came from the fixes branch, for its corner for `write_if_empty`, until that became a pair (finding 17, below). Recovering leaves what Zig writes for the
script without the damage: for `recovery-open-errors`, that was compared with a script of only what came after, and only the
last trailer's commit ID and checksum differ.

**Nine scripts only the port can run** are in `tests/port-variants` too. What they do is an undefined use in Zig, or the port's own
`recover`, so there's no Zig script to make a variant of, and their oracle is Zig on the same script without what the port refuses,
or `run --port`'s recovery. That was compared on each kind, and each is the same bytes at `bd6abc3`. They're there so that `guard-mutants.sh` finds every guard it gets wrong
noticed by two fixtures, at least:

| Script | What it pins |
|---|---|
| `write-kv-pair-slot--port`, `write-sorted-kv-pair-slot--port` | Every way to write a structural slot raises `StructuralSlot` (finding 3), apart from `write` and `write_path` below the root with no transaction going, where `ExpectedTxStart` comes first. They're versions of the scripts with those names in `tests/invalid`. The sorted one also writes a key through a pair by each way to write, the byte writer included |
| `rolled-back-reads--port` | Every way to read through what a rolled-back transaction made: a cursor, a read-only cursor, a view made before or after the rollback, an iterator through one, and `next` on one made in it |
| `stale-cursors--port` | Every way to write through each kind of stale cursor: from an earlier transaction, from before a `db_freeze`, from before a concat, and from a rolled-back transaction. And the reads, the init and the concat's result that stay valid |
| `compact-sliced-history--port` | A list root sliced to nothing, as `gen` found, and a version 1 list root whose only element is truly empty (finding 28). One whose last element was appended in a callback that wrote nothing compacts since `89da8e7` |
| `recover-cut-during-creation--port` | `recover` on a file cut off during its creation, in both versions, made with raw ops: one whose empty root's trailer is whole becomes that new database with the file's own IDs, and one with that trailer cut short raises `InvalidDatabase`. It was the first half of `recover-without-first-commit--port`, and runs on every storage, as no sync made these files (D55) |
| `recover-without-first-commit--port` | `recover` on a full copy that didn't finish, in both versions, which it scans, as a committed size of 0 is no commit to open at (the director's ruling on conformance-09). The manifest marks it `cut_short_copy`, as the port's file storages leave the database as it was after a failed copy (D55, below) |
| `recover-sound-root-header--port`, `recover-sound-root-header-version-1--port` | `recover` by the port's rule of 2026-11-17, in both versions, each case in a database of its own and once with `ignoring_root_header`: a commit past a sound root header, which it cuts off, and goes to when asked; the same with that commit's data zeros, which by the trailers alone it goes to, reading only what follows from the zeros; a trailer with an unknown root tag past a sound root header, cut off without its tag being looked at, and refused with `InvalidEnumTag` when asked; and the root header naming such a trailer, refused either way, the bytes left as they were |

`every-construct-sorted--port` also tries the byte writer on a key through a pair, and `overwriting-committed-bytes--port` now
ends with a write through a cursor from before a `db_freeze`. `body-write-after-freeze--port` is a variant of a script that's
valid on both, `body-write-after-freeze`, with what stays refused through the transaction's body after a freeze put in (D24
item 3).

`several-databases` had one write after a `db_freeze` that didn't need to be there, so it comes before it now. It's the
same bytes, and valid on both. `write-if-empty-unreachable` stays as it was, and `write-if-empty-emptied-slot` is a pair in
`tests/port-differs/` since 2026-12-02 (finding 17, below).

**`gen-fixed.sh` also writes the 42 seeds again with `--port-safe`**, as `safe-*`. They're fixtures, and valid on both.

**What the port fails at the start of its brief**, before any of this is in it: the 14 variants, and
`write-if-empty-emptied-slot`. Those are what fail without `--port` on the original too, and everything else passes both ways.
`write-if-empty-emptied-slot` has left the fixtures since, as the original's author declined finding 17's fix.

## Summary

| Item | What the port changes | Hand-written scripts | Generated | Mostly |
|---|---|---|---|---|
| [1](#finding-1-a-write-through-a-cursor-from-a-finished-transaction) | A write through a cursor from a finished transaction is an error | 1 and a reproduction that write today, and 8 that raise today | 11 | Variant, `safe-*`, and nothing for those that raise |
| [2](#finding-2-a-sorted-key-through-a-pair) | A sorted key can't be written through a pair | 1 | 0 | Variant |
| [3](#finding-3-a-structural-slot-as-a-value) | `write` rejects structural tags | 0, and 3 that `run` refuses | 0 | Nothing |
| [12](#finding-12-parts-after-a-remove) | Parts after a remove are an error | 2 | 0 | Variant, with an error that already exists |
| [16](#finding-16-a-failed-op-that-left-something-behind) | A failed op that wrote something poisons its transaction | 3 | 12 | Variant, `safe-*` |
| [17](#finding-17-write_if_empty-and-the-snapshot) | `write_if_empty` goes by the slot as it is now, and writes where the cursor's slot is empty and the slot now is a `none` | 2 pairs | 4 | Declined upstream ([issue 14](https://github.com/xit-vcs/xitdb/issues/14)), so a pair each way in `tests/port-differs`, which holds a port to neither side, and only for Zig for the generated ones |
| [22](#finding-22-the-concat) | A concat freezes after its join | 1 changes | 1 changes | Variants, from the fixes branch |
| [23](#finding-23-a-cursors-freeze) | A freeze holds for every cursor | 2 of 6 change, in the prototype | 2 of 17 change | Deferred, so nothing happens |
| [28](#finding-28-compacting-a-history-with-no-last-moment) | Compacting a history with no last moment is refused | 1 | 0 | Variant |
| [29](#finding-29-an-init-on-a-held-cursor-after-a-freeze) | Nothing: an init on a held cursor after a freeze changes a clone that shares its record, on both | 1 | 0 | Nothing, and a fixture pins it |
| [D18, D24](#d18-and-d24-refusing-a-write-from-before-a-freeze) | A write from before a freeze is refused unless it's at the transaction's body's slot and begins with an init or a write, and so is a write into committed or frozen bytes | 8, and 1 reproduction | 28, and 2 `safe-*` since D24 | Variant, `safe-*`, only for Zig. A read through such a cursor goes on working |
| [D19](#d19-opening-a-file-whose-root-header-cant-be-trusted) | A file whose root header can't be trusted raises an error, until `recover` is called | 3, and none of the 3 failing ones | 0 | Variant, with `recover` |

## A generator that keeps off all of this

`gen --port-safe` writes scripts that do none of what's listed here, so Zig's result for one is what the port has to give, on
any seed, before or after these changes go in. The scripts already committed don't change, and neither does what `gen` writes
without it. `PORT_SAFE=yes ./gen-live.sh <how many>` holds each script to that with `run --note-port-changes`, and the gate
runs 20. The notes that stay allowed are `18-init`, `18-write`, `18-reads`, `18-reads-earlier` and `1-raises`, which stay valid on the port.

| Item | What it does instead |
|---|---|
| 1 | No write through a cursor from an earlier transaction |
| 2, 3, 12, D19 | `gen` doesn't do these anyway |
| 28 | With `--compact`, a list at the root with no last moment gets one written first |
| 16 | An error from an op that wrote something goes up, and rolls the transaction back |
| 17 | `write_if_empty` only where the snapshot and the slot agree about being empty |
| 22 | No concat |
| 23 | No cursor's freeze |
| D18, D24 | After a freeze, a write only through a cursor at the transaction's body's slot, with an init, or through one made since the freeze. Nothing is kept from an op that froze during it. Reads through a cursor from before a freeze go on |

**What it costs.** It has no concat, no cursor's freeze, and nothing that writes into committed bytes, so also no skipped init,
as a transaction that has done that can't be rolled back (`SCRIPT-FORMAT.md` section 10). A path that doesn't fit is always
one that can't. The committed fixtures go on covering all of those. Over 300 seeds, the other ops come to about the same
number as without it.

**What was measured.** 2000 fresh seeds went through `gen-live.sh` with no failures. 1000 scripts from it have the same bytes on
Zig at `6b93af1` and at `185af01`, which has the fixes for findings 2, 8, 9, 17 and 22. Of 1000 scripts from the same seeds
without it, 55 have different bytes there, and 87 fail, some of them only because a size that `gen` wrote down has moved. This
can only say what Zig does and what `run` notes. The port's guards don't exist yet, so nothing here has run on them.

## Finding 1: a write through a cursor from a finished transaction

The port makes this an error. There are two cases, because of what Zig does today.

**It writes into committed bytes**, when another transaction is going:

<!-- list 1-writes -->
- `tests/dump`: dangling (1)
- `tests/generated`: compact-204 (1), gen-10 (1), gen-16 (1), gen-3 (1), gen-4 (1), gen-5 (1), gen-7 (1), gen-9 (2), reads-108 (1), reads-109 (1), reads-110 (1)
- `tests/valid`: overwriting-committed-bytes (2)
<!-- end -->

| Script | What happens |
|---|---|
| `overwriting-committed-bytes` | Variant. It exists to pin this, so its writes get `StaleCursor`, and the reads after them that expected the overwritten values changed by hand. The part that skips an init part stays, as finding 13 is unchanged |
| `overwriting-committed-bytes-linked`, `-sorted` | Nothing. These only skip an init part, which is finding 13. `zig-findings.md` cites `overwriting-committed-bytes*` under finding 1, and it's only the first |
| `tests/dump/dangling` | Nothing. It's there to show `dump` a dangling slot, which is finding 24, and it's only ever run on Zig |
| the generated scripts | Only for Zig. `gen --port-safe` doesn't use a kept cursor from an earlier transaction, so `safe-*` is valid on both |

**It raises `ExpectedTxStart`**, when no transaction is going:

<!-- list 1-raises -->
- `scripts`: 02-nested-collections (2), 05-non-list-root (1)
- `tests/failing`: unhandled-error (1), wrong-error-name (1)
- `tests/valid`: every-construct (1), path-api-edges (1), replicate-roots (1), several-databases (2)
<!-- end -->

These are errors already, and the port keeps the name `ExpectedTxStart` for this case (D22), so **nothing happens to any of
them**. `StaleCursor` is only for the first case.

## Finding 2: a sorted key through a pair

<!-- list 2 -->
- `tests/valid`: every-construct-sorted (1)
<!-- end -->

**Variant**, with `expect_error: CursorNotWriteable` on that one op and nothing else changed. It raises before writing, so it
has the same bytes under `run --port` on `6b93af1` as on `185af01`, whose engine raises the same error. No other script does
this: it's also the only one that fails on that branch for this reason.

## Finding 3: a structural slot as a value

<!-- list 3 -->
- `tests/invalid`: write-kv-pair-slot (1), write-kv-pair-slot-over-another-keys-entry (1), write-sorted-kv-pair-slot (1)
<!-- end -->

**Nothing.** `run` refuses these before they reach the engine, so no valid script does this, and a second runner never sees
them. The port's own tests are what will show its error.

## Finding 12: parts after a remove

<!-- list 12 -->
- `tests/valid`: path-api-edges (1), path-api-edges-sorted (1)
<!-- end -->

**Variant**, with `PathPartMustBeAtEnd`, which already exists. The prototype fails exactly these two scripts, and nothing else
differs. It raises before removing anything, so the reads after it changed by hand too. The port has to raise before it
removes, or the expected files don't hold.

## Finding 16: a failed op that left something behind

The port poisons the transaction, which can then no longer commit. A script is listed if an op in a callback failed, its
error was handled, the file was different afterwards (compared byte for byte, on the memory kind), and the transaction then
committed. An op that failed before writing anything isn't listed, as it wouldn't poison anything.

<!-- list 16 -->
- `scripts`: 04-rollback (2)
- `tests/generated`: compact-203 (1), compact-205 (1), compact-206 (1), gen-12 (1), gen-16 (1), gen-17 (1), gen-3 (1), gen-9 (2), reads-105 (2), reads-107 (1), reads-110 (1), replica-305 (2)
- `tests/valid`: linked-counts-below-leaves-writes (1), linked-header-above-tree-writes (1), path-api-edges (1), path-api-edges-sorted (1)
<!-- end -->

| Script | What happens |
|---|---|
| `04-rollback`, `path-api-edges`, `path-api-edges-sorted` | Variant. The top-level op gets the new error, and what the rest of the script expects to find changed by hand, as none of that transaction is there. `04-rollback` exists to pin this, and section 7 of `SCRIPT-FORMAT.md` quotes it. In the other two, what poisons moved to a transaction of its own, so that the other corners go on committing |
| the generated scripts | Only for Zig. `gen --port-safe` tells in the same way whether a failed op left anything, and then lets the error go up rather than handling it |

The oracle for a variant is Zig on the same script with that transaction made to fail, and that's what `run --port` does: it
rolls back when the outermost callback returns, and that takes no commit ID.

**What "written something" means was measured, not reasoned.** `run --port` goes by whether a byte of the file changed. With a
counter in a copy of the engine, 79 handled failures in the fixtures issued a write and changed no byte, in 34 fixtures, because an
init always writes its slot back. So the port's definition leaves that out (`SCRIPT-FORMAT.md` section 11), and then the two agree
on all 121 passing fixtures on `185af01`. Of 37,122 handled failures in fresh scripts, 1 still differs, as a sorted get writes its
header back too. A port may go either way on that shape, and no fixture has it.

## Finding 17: `write_if_empty` and the snapshot

The port goes by the slot as it is now: it writes when that slot is empty, or when the cursor's own slot is empty and the slot
now is a `none`, and it holds back otherwise. The second half came on 2026-11-14, when the `xitdb` session found that the branch
held back after an append, whose slot in the file is a `none` marked full, which is what makes an unwritten element count, for
array lists since `89da8e7`, while the cursor's own copy is empty. Upstream writes there, and so does the port (`write-if-empty-append`).
Nothing raises an error, but what's written changes, so **no script can show this without a Zig that has the change**, which is
`fix-findings-v4` at `33ffffc`, on `88c63db`. **The original's author declined the change** on 2026-12-02
([issue 14](https://github.com/xit-vcs/xitdb/issues/14)): the low-level API isn't meant to protect a caller from misuse, and an
extra read in every `writeIfEmpty` isn't the right tradeoff. The user decided the same day that the port keeps its rule. So it's
a difference for good, which another port may take either way, and the suite holds a port to neither side: `run --port`
refuses either direction (`SCRIPT-FORMAT.md` section 10), so no fixture can rely on it. There are two directions:

Where the snapshot is empty and the slot holds a value, so the original overwrites a value it can't see, and the port leaves it:

<!-- list 17-overwrites -->
- `tests/generated`: compact-203 (1), gen-16 (1), reads-101 (1), reads-107 (1)
- `tests/port-differs`: write-if-empty-unseen-value.port (1), write-if-empty-unseen-value.zig (1)
<!-- end -->

Where the snapshot has something and the slot is empty, so the original holds back, and the port writes:

<!-- list 17-holds-back -->
- `tests/port-differs`: write-if-empty-emptied-slot.port (3), write-if-empty-emptied-slot.zig (3)
<!-- end -->

**What became of each script.** Until brief conformance-12 the fixtures had the port's rule, from the fixes branch, which a port
that follows the original failed. The prototype's prediction had held for every script:

| Script | Until 2026-12-02 | Now |
|---|---|---|
| `compact-203`, `gen-16`, `reads-107`, `reads-101` | Only for Zig, as each has stale writes too. On the fixes branch, different bytes for the first three, and the same for the last | The same. They go on running on Zig without `--port`, which is why `run` refuses this only with it |
| `path-api-edges` | Only for Zig. Its corner for this failed on the fixes branch at the read after the write, which expected the overwritten value | Without that corner, which is `tests/port-differs/write-if-empty-unseen-value.zig` now |
| `path-api-edges--port` | A fixture from the fixes branch, with that read and the note before it turned round | Without the corner, which is `write-if-empty-unseen-value.port`, and from `88c63db`, as nothing else in it is something the fixes branch changes |
| `write-if-empty-emptied-slot` | The second direction, a fixture from the fixes branch in `tests/from-other-zig`, as it failed on the original. Its `none` written behind a cursor made on an empty slot writes, by the refined rule, as on the original | A pair: `write-if-empty-emptied-slot.port` is the script as it was, and `.zig` has the same ops with what the original does |
| `write-if-empty-unreachable` | Where it looks like the second direction and isn't, in `tests/valid` as it has the same bytes on both | The same, as are `write-if-empty-append` and `root-write-if-empty`: the two rules agree there |

**The second direction can't be reached through the wrappers alone in one transaction.** A remove empties the map's own
slot for the key, and leaves the pair as it was. So a value cursor from `putCursor` points at something that's unreachable
and not empty, and `put(k, .{ .slot = null })` is no route, since a written none has `full` set, which isn't empty. It takes
a `kv_pair` cursor from the path API, which points at the map's slot. `src/test.zig` on that branch then puts the pair back
with the slot it captured. **A script can't do that**: `run` refuses to write a `kv_pair` slot (finding 3), and the port's
`write` rejects one. So `write-if-empty-emptied-slot` writes a none, which leaves the map working, and a uint, which shows
that it wrote, as reading that key then raises `UnexpectedTag`.

**A cursor from a rolled-back transaction** has a position past the end of the file. On the fixes branch, `write_if_empty` through
one raises the reader's error, where it used to do nothing if the snapshot had something. No script here can do that,
because `run` refuses every use of such a cursor (`tests/invalid/cursor-from-rolled-back-transaction`, section 10). So it
isn't in the lists under finding 1 or finding 24, and nothing happens to any script. The port's guard for reads through a
cursor from a transaction that didn't commit (D22) is what will report it there.

## Finding 22: the concat

The port freezes after the join, as the fix branch does. Every script with a concat:

<!-- list 22 -->
- `tests/generated`: compact-202 (1), compact-203 (1), compact-205 (4), compact-206 (3), gen-1 (2), gen-10 (2), gen-11 (3), gen-13 (4), gen-16 (1), gen-17 (4), gen-4 (2), gen-7 (2), gen-8 (2), reads-101 (1), reads-103 (4), reads-106 (1), reads-112 (1), replica-302 (2), replica-304 (1), replica-305 (2)
- `tests/undefined`: concat-stale-slot (2)
- `tests/valid`: body-write-after-freeze (1), deep-linked (1), every-construct-linked (2), linked-concat-overflow (128), linked-deeper-than-64 (1)
<!-- end -->

Only two have different bytes on `d6f3fee`, and on `185af01`, which has the same fix. They're only for Zig now, because of
stale writes. `every-construct-linked--port` has a concat with its expected file from `185af01`, and `compact-205` has no
variant:

| Script | Where it starts | Why | What changes |
|---|---|---|---|
| `every-construct-linked` | the first write after its concat | The join's new leaf is older than the freeze now, so that write copies it rather than rewriting it | 146 bytes longer at that commit, which is one leaf (2 + 16 × 9). The commit IDs and everything else follow from that |
| `compact-205` | top-level op 27, at its callback's op 66, the first write after the concat at op 53. It writes through `{"linked_array_list_get": 20}` | The same, but the node concerned is the new root that the join made. The difference is exactly one branch node, so the leaf under it comes out the same on both | 274 bytes longer, from that op to the end of `main`, which is one branch node (2 + 16 × 17). **The target of its compaction is the same**, apart from its commit ID and checksum, as compaction goes by what's there and not where. So only `main`'s expected file changes |

The other scripts in the list have the same bytes on `d6f3fee`, so nothing happens to them. That's measured, by
`second-zig.sh`. I haven't gone through why for each of them. Of those added since, `linked-concat-overflow` and
`linked-deeper-than-64` (2026-12-01) can't differ: each concat in them is the last write in its transaction, or raises and
fails it.

**`concat-stale-slot--port`** is `tests/undefined/concat-stale-slot` with what the port does (C1, brief conformance-10): two
concats, appends, a slot read through a cursor from before the map moved, and in a later transaction an append to the list
made from it. Its expected file is the fixes branch's, as the original at the pin rewrites in place a node the old header points
at: at `274418f` that append raises `InvalidBTreeNode`, and at `89da8e7` it panicked, which stays the original's case in
`tests/undefined`. With the freeze after the join nothing rewrites that node, so the append finishes, and the list reads as
the fifteen elements its header held when it was read, then the one appended. It's the sequence of the issue drafted for
upstream, and it comes back to the pin's bytes the day the original has the fix. It's in `tests/from-other-zig` since
2026-12-02, as it needs the fixes branch and none of the port's guards: on the branch at `6b48d2d` it passes without `--port`,
with its expected file's bytes, so the manifest marks it `fixes_branch` and not `port_guards`.

**`gen` writes three scripts differently on `d6f3fee`**: `reads-101`, `reads-104` and `reads-110`. That has nothing to do
with the concat, and their files are the same. On that branch a sorted pair's key cursor has no position (the fix for
finding 2), so `gen` thinks a stream from it isn't allowed and leaves it out, and its reads go differently from there. The
committed scripts still pass there, and they stay as they are, as the README says.

**`tests/undefined/expected.txt` changes**, for 11 of its 19 cases, once the fixtures follow: `second-zig.sh` lists them.
None of them is a fixture.

## Finding 23: a cursor's freeze

**Deferred**, so nothing happens: a cursor's freeze isn't a freeze for the guard, and `gen --port-safe` keeps off it in case that
changes. `zig-findings.md` says a fix makes a cursor's freeze equivalent to `Database.freeze`, or needs another design. The
`frozen-clone-*` makers in `tests/undefined` made the `sorted-*` and `linked-*` inputs once, and those stay as they are, so
the fixtures that only read them don't change with a fix. Every script with a cursor's freeze:

<!-- list 23 -->
- `scripts`: 03-clone-and-freeze (1)
- `tests/generated`: compact-201 (1), compact-203 (3), compact-205 (2), gen-10 (2), gen-12 (1), gen-13 (1), gen-17 (2), gen-2 (2), gen-3 (1), gen-6 (1), gen-7 (1), reads-101 (2), reads-102 (1), reads-103 (2), reads-108 (1), replica-302 (2), replica-305 (2)
- `tests/undefined`: frozen-clone-linked-append (1), frozen-clone-linked-counts-above-leaves (1), frozen-clone-linked-counts-below-leaves (1), frozen-clone-linked-header-above-tree (1), frozen-clone-linked-header-below-tree (1), frozen-clone-linked-read (1), frozen-clone-sorted-counts-above-leaves (2), frozen-clone-sorted-counts-below-leaves (2), frozen-clone-sorted-header-above-tree (2), frozen-clone-sorted-header-below-tree (2), frozen-clone-sorted-iterator-past-tree (1), frozen-clone-sorted-read (1)
- `tests/valid`: deep-linked (1), deep-sorted (1), deep-sorted-existing (1), deep-tries (2), path-api-edges (3)
<!-- end -->

The prototype made a cursor's freeze a freeze of the database, as the simplest version of that:

| Script | In the prototype |
|---|---|
| `gen-3`, `deep-tries`, `path-api-edges` | different bytes |
| `compact-205` | fails at a read that finds nothing. That looks like the lost write of section F in `zig-findings.md`, through a cursor made before the freeze, which D18 would turn into an error, though I haven't traced it |
| the other 19 fixtures in the list | the same bytes |

So under that design, most of these don't change. The three in `tests/undefined` weren't part of this. They go from a crash
to an error on `d6f3fee` already, by the checks in option B.

## Finding 29: an init on a held cursor after a freeze

**The port refuses it, since D24**, which is why this is here. After a freeze, an init through a cursor held from before it was
allowed, as the way to go on (D22 item 1), and Zig still allows it.
It copies the collection, and writes where the copy is into the cursor's slot in place. That slot is in a record made before
the freeze, and a clone made before the freeze by copying a map's slot shares the record, so the clone changes too. Zig's own
comment on `freeze` gives the same advice, to reinitialize writable collections, and the docs session found what it does to a
clone. The engine can't tell a shared record from one that isn't, so D24 allows an init after a freeze only through the
transaction's body, whose slot nothing in the transaction can copy, and the Swift layer's handles resolve themselves from the
root (D18 item 3) to give the convenience back.

`tests/valid/held-init-after-freeze` pins it, in two transactions. In the first, `a` has a list of one element, `b` is a clone of
`a`, and after a `db_freeze` an init and an append through the cursor held on `a.list` give `a.list` and `b.list` two elements
each. In the second, the same done by going down from the root again, with an init at each level, copies the record, so
`c.list` has two and `d.list` keeps one. It's only for Zig now, and `held-init-after-freeze--port` refuses the first init with
`StaleCursor` and goes on from the body instead, so `a.list` has two and `b.list` keeps one.

**It can lose a write, too.** If something has copied the record the held cursor's slot is in, the root doesn't reach what the
init writes there, which is section F's lost write in `zig-findings.md`. `tests/valid/held-init-after-root-copy` pins two ways:
a path from the root that copies the root's record before the init through the held cursor, and, with nothing from the root, an
init through one held cursor whose get copies the record another held cursor's slot is in. Each loses its write, on Zig at
`6b93af1` and at `185af01`. It's only for Zig now: `held-init-after-root-copy--port` refuses the three inits through held
cursors with `StaleCursor`, and writes what they would have through the body or a cursor made from it since the freeze, so
nothing is lost.

## Finding 28: compacting a history with no last moment

Zig compacts a list at the root with no elements, or whose last slot is truly empty, to an empty root. So the list goes, and
every moment written before that last one. Since `89da8e7` an element appended and never written is a `none` slot marked full,
a moment set to nothing, which compacts, so a truly empty last slot is only in a version 1 file written before it, which
`compact-roots` and `compact-sliced-history--port` have on inputs. The port refuses it with `EmptyLastMoment`, before writing
anything (D22 item 7). Every `compact` of such a history:

<!-- list 28 -->
- `tests/valid`: compact-roots (2)
<!-- end -->

`compact-roots--port` expects the error on both of the compactions in `compact-roots`, and on one of them again into a target
with something in it, as the source is refused before the target is looked at. Then each source gets a last moment written,
and compacts into the name it was refused, which still needs a `file_id`. A new case is the one that finding 28 was widened by: three
moments written and a fourth appended, into an empty target, which stays as it was. Its expected file is Zig's with those
compactions left out, which was compared with a copy that has a `committed_size` in their place: every one of its 42 databases
is the same bytes on each kind, apart from commit IDs.

**`gen` does it now and then.** A history it makes always has a last moment, as every moment it commits has a hash map in
it, and `undo` copies one. But a list at the root that isn't a history can be sliced to nothing, or end with an append that
wrote nothing, as the gate's seed 1000015 does. So with `--compact`, `gen --port-safe` writes a last moment first, if there
isn't one, with a top-level `write_path` of `["array_list_init", "array_list_append", {"write": {"uint": 1}}]`. That leaves
every other script as it was, and none of the committed ones has the case. Over 2000 fresh seeds with `gen-live.sh`'s flags, 2
got that write, none was noted `28`, and all of them gave Zig's bytes under `--port`. `gen-live.sh` with `PORT_SAFE=yes` would
reject a script that did it, as `28` isn't one of the notes it allows.

## D18 and D24: refusing a write from before a freeze

The port refuses a write through a cursor made before the last freeze, whether that's `db_freeze` or a concat, **an init
included, unless the cursor's slot is the transaction's body's and the write begins with an init or a write** (D24, which
narrows D18 and D22, and its item 3 as refined on 2026-11-09). A cursor counts as made when the op
that made it began, so what a concat gives back is stale too, and so is what a path gives back after a `db_freeze` in its
callback. And it refuses a write that would change committed or frozen bytes, by position, with `ImmutableBytes`, which is
finding 13's shape too. It also gets option B, which is errors in place of traps, and Swift handles that resolve themselves.
B and the handles don't touch any script.

These write through a cursor made before a freeze in the same transaction, other than with a path that begins with an init part,
or at the body's slot with one that begins with a write:

<!-- list 18-other -->
- `tests/generated`: compact-201 (1), compact-202 (4), compact-203 (2), compact-205 (1), compact-206 (1), gen-1 (1), gen-10 (3), gen-12 (5), gen-13 (2), gen-17 (4), gen-18 (1), gen-2 (3), gen-3 (3), gen-4 (1), gen-6 (1), gen-7 (4), gen-8 (1), reads-101 (2), reads-102 (3), reads-103 (2), reads-104 (1), reads-105 (2), reads-107 (2), reads-110 (5), replica-302 (2), replica-303 (2), replica-305 (3)
- `tests/valid`: every-construct-linked (11)
<!-- end -->

| Script | What happens |
|---|---|
| `every-construct-linked` | Variant, which pins the guard on each kind of write |
| `several-databases` | Its one write through `e` now comes before the `db_freeze`, with the same bytes |
| `tests/undefined/concat-stale-slot` | Nothing. It's a reproduction, and only ever run on Zig |
| the generated scripts | Only for Zig. `gen --port-safe` treats every cursor from before a freeze as gone for a write, apart from one at the transaction's body's slot, with an init, and fine for a read |

These go on with a path that begins with an init part **through a cursor at the transaction's body's slot**, which is how
`Database.freeze`'s comment says to carry on, and which the port still allows:

<!-- list 18-init -->
- `scripts`: 03-clone-and-freeze (1)
- `tests/generated`: compact-201 (45), compact-202 (8), compact-203 (9), compact-205 (69), compact-206 (7), gen-1 (4), gen-10 (11), gen-11 (3), gen-12 (2), gen-13 (54), gen-15 (2), gen-16 (3), gen-17 (15), gen-18 (2), gen-2 (96), gen-3 (82), gen-4 (4), gen-5 (4), gen-7 (10), gen-8 (47), gen-9 (2), reads-101 (47), reads-102 (9), reads-103 (9), reads-104 (8), reads-105 (4), reads-106 (3), reads-107 (5), reads-108 (3), reads-110 (9), reads-111 (2), reads-112 (5), replica-302 (10), replica-303 (48), replica-304 (2), replica-305 (93), replica-306 (42), safe-1 (6), safe-10 (3), safe-12 (2), safe-13 (4), safe-15 (3), safe-17 (5), safe-2 (7), safe-3 (4), safe-4 (6), safe-5 (5), safe-6 (4), safe-7 (2), safe-8 (3), safe-9 (3), safe-compact-201 (5), safe-compact-202 (3), safe-compact-203 (4), safe-compact-205 (3), safe-reads-101 (2), safe-reads-102 (3), safe-reads-103 (3), safe-reads-104 (2), safe-reads-105 (2), safe-reads-106 (5), safe-reads-107 (4), safe-reads-108 (6), safe-reads-110 (2), safe-reads-111 (5), safe-replica-301 (2), safe-replica-302 (2), safe-replica-303 (4), safe-replica-304 (6), safe-replica-305 (4), safe-replica-306 (2)
- `tests/undefined`: concat-stale-slot (3)
- `tests/valid`: deep-linked (1), deep-sorted (1), deep-sorted-existing (1), deep-tries (1), held-init-after-freeze (1), held-init-after-root-copy (1)
<!-- end -->

These go on at the body's slot by **writing first** (D24 item 3): a path whose first part is a write, `write`, which is a
one-part write path, or `write_if_empty`, which calls it. What follows the first part goes through what it wrote, as after an
init. It's safe for the same reason, and the original allows it:

<!-- list 18-write -->
- `tests/generated`: gen-14 (8), gen-18 (7), reads-109 (4)
- `tests/valid`: body-write-after-freeze (10)
<!-- end -->

Three generated scripts do it through `run_context`'s cursor, which is a transaction's body too. **`gen-14` is a fixture now**:
its 8 writes after a freeze were all of this kind, and it does nothing else the port refuses. Its bytes are Zig's, at
`185af01` too. `gen-18` has 7 of them and one write through a cursor from before a freeze that stays refused, and `reads-109`
has 4 and a write through a cursor from an earlier transaction (finding 1), so those two stay only for Zig. That was found by
running every script under `--port` with the runner before the refinement and after it: nothing else changed. `body-write-after-freeze--port` is the hand-written script with what stays refused through the body put in: a
`writer`, an empty path, and a path whose first part is neither an init nor a write.

And these do an init through a cursor at any other slot, which **the port refuses since D24**:

<!-- list 18-init-held -->
- `tests/generated`: compact-201 (1), compact-202 (1), compact-203 (2), compact-205 (2), gen-10 (1), gen-13 (1), gen-17 (1), gen-7 (1), reads-101 (2), reads-102 (1), reads-105 (2), reads-108 (1), replica-302 (3), replica-305 (2)
- `tests/valid`: held-init-after-freeze (1), held-init-after-root-copy (3)
<!-- end -->

**Why the init through a held cursor went** (D24). An init writes to the cursor's slot, which is from before the freeze, in place.
If something has copied the record that slot is in, a clone made before the freeze or a second way down from the root since, the
root no longer reaches what the init wrote, and the write is lost (findings 29 and 30, `held-init-after-root-copy`). The body's
slot is in the transaction's own record, which nothing in the transaction can copy, so an init at that slot can't be lost,
through whichever cursor. The package's engine goes by that position, so the format does too. What follows the init in the path
goes through what it made. Rule C, which kept the exception until a root path had copied something,
was modelled and found unsound in two of three cases.

**What it cost**, measured on the fixtures before the change, with the package's engine showing the same 9 fixtures failing:
of 198 inits after a freeze, 193 are at the body's slot and keep working. The fixtures that change are these 9, with 16 writes:

| Fixture | What happened |
|---|---|
| `held-init-after-freeze`, `held-init-after-root-copy` | Only for Zig, with variants that refuse each init at another slot (1 and 3) and show nothing lost |
| `every-construct-linked--port` | 2 writes: through what the concat gave back, which is finding 22's pin, and the init through `la`. Both go on through the body now, and its expected file is from `185af01` again |
| `stale-cursors--port` | 2 writes: the init through a cursor from before the `db_freeze`, with the way on through the body, and an empty path through what the concat gave back |
| `safe-reads-101`, `safe-reads-108` | 3 writes, lost on Zig: in each, a path begins with an init, a `db_freeze` in its callback runs, and what it gives back was kept. Its slot is in the record the init copied before the freeze, and the next op copies that record again. With a cursor counting as made when its op began (D24 item 6a), that's stale, and `safe-reads-101` also had an init through a nested callback's cursor. `gen --port-safe` keeps nothing from an op that froze during it, and stops writing through a nested callback's cursor after a freeze. Their bytes change |
| `overwriting-committed-bytes--port`, `-linked`, `-sorted` | 5 writes of finding 13's shape, with no freeze at all: a path that skips an init part and writes into committed bytes, refused by position with `ImmutableBytes`. The last two are only for Zig now, with variants. Each variant has the refusal both ways: through a fresh cursor at the committed list or tree nothing is written before it, and through the moment's map the get copies the entry's record first, which poisons the transaction. A get that adds a key to a committed map writes the entry first, so it poisons too |

Rule B as modelled first went by the handle, the callback's own cursor, and counted 31 writes in 23 fixtures. Most of those went
through the body's name after a generated script had bound to it what an init through the body gave back. That's a cursor at the
body's slot, which the engine allows, and so does the format now. `gen --port-safe` changed five `safe-*` scripts, three of them
with the same bytes.

**A read through such a cursor stays allowed too**, as a snapshot read (D22, as narrowed). These do that in the same
transaction, so they're what hold the port to it:

<!-- list 18-reads -->
- `tests/generated`: compact-201 (1), compact-203 (2), compact-205 (1), gen-10 (4), gen-12 (1), gen-13 (2), gen-14 (2), gen-17 (7), gen-18 (2), gen-2 (2), gen-3 (5), gen-8 (2), reads-101 (4), reads-103 (3), reads-104 (6), reads-105 (2), reads-108 (1), reads-109 (2), reads-110 (4), replica-302 (2), replica-303 (1), replica-305 (3), replica-306 (1), safe-14 (1), safe-3 (1), safe-compact-201 (1), safe-reads-103 (3), safe-reads-104 (3), safe-reads-106 (4), safe-reads-110 (2), safe-replica-306 (1)
- `tests/undefined`: concat-stale-slot (1)
- `tests/valid`: body-write-after-freeze (4), every-construct-linked (2)
<!-- end -->

And these do it through a cursor from an earlier transaction that committed, with a freeze since:

<!-- list 18-reads-earlier -->
- none
<!-- end -->

That's safe **because of the guard on writes**. The crash after a concat was a read through a cursor from before a freeze,
whose tree had been rewritten under it. With stale writes refused, nothing rewrites those bytes, so such a read can be
stale, and never garbage. A `slot` isn't counted, as it goes by the snapshot and not the file. A read is only refused through
a cursor from a transaction that didn't commit, which no script can do, as `run` refuses that.

## D19: opening a file whose root header can't be trusted

The port refuses to open such a file, with `UntrustedRootHeader`, and a separate call, `recover`, goes back to the last trailer
whose checksum verifies (D22). So nothing is dropped except by that call. **Since 2026-11-17 a sound root header is the
commit** (the user's decision, on its first client's review): where the root header can be trusted, `recover` opens at it,
cuts what lies past it and writes nothing, and doesn't go on to a later trailer, even one that verifies, as a trailer's
checksum covers the trailer and not the data before it. Going by the trailers alone has to be asked for, by an argument. A
trailer that verifies but whose root slot has a tag the port doesn't know is refused, as opening refuses it. **This rule is
the port's own**, as the original has no recovery, so a second port reads it as a rule to follow, and not as what the
original does. The fixtures that recovered before do so where the root header can't be trusted, or says 0, where nothing
changed. `recover-sound-root-header--port` and its `-version-1` twin hold the rest, and what a port must match there is:

| Case | Without the argument | With `ignoring_root_header` |
|---|---|---|
| a commit B past a sound root header at A | committed size A's, B cut off, nothing written | committed size B's, as a scan |
| the same, B's data zeros, B's trailer whole | A's | B's: the root slot from B's trailer, a count of 0 and no elements, and nothing read beyond that |
| past a sound root header at A, B's trailer verifying with a root tag this version doesn't know | A's, B cut off without its tag being looked at | `InvalidEnumTag`, and nothing cut or written: a `reopen` then opens at A, and a `recover` without the argument then cuts B off, which is the way out a port has to offer |
| the root header naming that trailer | `InvalidEnumTag`, and nothing changed | the same |

Five guard mutants hold it: going past a sound root header, not hearing the argument, not cutting at a sound root header, an
unknown tag cut back to the commit before, and an unknown tag cut before raising. Each is noticed by both scripts. Every `reopen` that raises `InvalidDatabase` or
`TruncatedDatabase`:

<!-- list 19 -->
- `tests/failing`: op-after-failed-reopen (1), reopen-error-not-handled (1), reopen-wrong-error (1)
- `tests/valid`: recovery-open-errors (5), recovery-open-errors-version-1 (5), replicate-bad-trailer (1)
<!-- end -->

| Script, and what its `reopen` meets | Zig | The port |
|---|---|---|
| `recovery-open-errors`: a bad magic number | `InvalidDatabase` | The same error, as this isn't a database |
| `recovery-open-errors`: a committed size smaller than a new database, past the end of the file, or that doesn't end at a trailer | `InvalidDatabase`, `TruncatedDatabase`, `InvalidDatabase` | `UntrustedRootHeader` |
| `recovery-open-errors`: a changed root slot in the last trailer | `InvalidDatabase` | `UntrustedRootHeader`, and `recover` loses that commit |
| `replicate-bad-trailer`: a last trailer with its commit ID and checksum overwritten | `InvalidDatabase` | `UntrustedRootHeader`, as its magic number is good, and `recover` goes back to 57 |
| `recovery-open-errors-version-1`: the same on a version 1 file, with its committed size at 29 | the same | the same, and `recover` writes the size at 29 and leaves the copy of the root slot |
| `op-after-failed-reopen`, `reopen-error-not-handled`, `reopen-wrong-error` | `InvalidDatabase`, as all three have a bad magic number | The same error, so they still fail |

**The variants of those three** expect the error, then `recover`, then the reads. A `reopen` writes nothing, so that's the same
as in Zig. `recover` isn't in Zig, so `run --port` does it itself, on the file's bytes. What it leaves is exactly a file cut off
at that trailer, with a root header that says so, and that's what the port's has to leave.

`recovery-torn-root-slot` and `recovery-garbage-padding` aren't affected, as what's before the committed size is never read.
`replicate-failed-first-sync` was here until `89da8e7`: a failed sync at 0 leaves a database without a first commit now, which
the original opens, and the port does what the original does there (D31 item 4), so it's a plain fixture and its variant is
gone. `recover` on such a database scans the trailers, as a committed size of 0 is no commit to open at
(`recover-without-first-commit--port`).

## D55: a full copy into a file

The port's file storages replace the file on a full copy (D55, 2026-11-17). A sync at 0 goes into a new file beside the
old one, which takes the old one's name only once the copy's committed size has been written and synced, so a copy that
fails, or a process that dies during it, leaves the old database in the file. The port's memory storage, and a storage of
the caller's own, copy in place as the original does. A copy that succeeds leaves the same bytes either way.
`SCRIPT-FORMAT.md` section 10 says what each does.

This touches the scripts that go on from what a failed copy leaves. The manifest gives them the feature `cut_short_copy`,
finding them from each script and its sidecar: a top-level `apply_replicated` that raised the error it expected, and left
its database without a first commit, a committed size of `null`. `check.sh` holds the set to these three:

| Script | What it goes on from | What happens |
|---|---|---|
| `replicate-copy-cut-short` | streams that stop after the database header, in both versions: what's left can't say its committed size, its replica state is zero and zero, a `reopen` creates it again or opens it as it is, and the next sync at 0 replaces it | Nothing to the script. A port's runner leaves it out on a storage that replaces, and runs it on one that copies in place |
| `replicate-failed-first-sync` | bytes that don't end with a trailer: the same, and `left_behind`'s file is what the copy left | The same |
| `recover-without-first-commit--port` | streams that stop, and then `recover`, which finds the last trailer that arrived whole, and a sync from there | The same. Its first half, `recover` on a file cut off during its creation, is `recover-cut-during-creation--port` now, unmarked, so it still runs on every storage |

There's no variant for a storage that replaces, and no pair in `tests/port-differs`. What a failed copy leaves there is the
database as it was, and every answer from that is already pinned by the fixtures that sync and read a database nothing
went wrong in: `replicate-history`, `-interrupted`, `-earlier-commit`, `-wrong-requests` and the generated `replica-*`.
What's left is that nothing changed, which the port's own tests hold with every file call failing in turn and a process
that dies at four points, where a fixture would hold it at one. And the original can't produce such a script, so its
expectations would be written by hand, with nothing to check them.

A file without a first commit that raw ops made isn't marked (`recovery-cut-during-creation`,
`recover-cut-during-creation--port`): what's tested there is opening it, which every storage has to do, whoever wrote it.

## Upstream's 89da8e7: what it closes, narrows or leaves

Upstream moved six commits past `6b93af1` on 2026-11-10 (D31). Each of the port's differences was run again on `89da8e7`
(`second-zig.sh` and the step report of conformance-09) and sorted by what upstream's change does to it. **Closes** means
the original now does what the port does, so the difference goes and its variant folds back into a plain fixture.
**Narrows** means part of it closes and the rest stays, on a smaller set of files or cases. **Leaves** means upstream didn't
touch it.

| Entry | Finding | Upstream's change | What happens |
|---|---|---|---|
| `tests/port-differs/none-into-buffer` | 8 | none | Leaves |
| `tests/port-differs/stream-none` | 21 | none | Leaves |
| `tests/port-differs/stream-short-no-position` | 9 | `71ee0cf`: a key-only entry's key from `read_key_value_pair` has the entry's position | Narrows: the key from `{"sorted_map_get": {"key": ...}}` still has no position and still raises `ExpectedSlotPosition`, and the half through `read_key_value_pair` streams in both where the entry has a position, as from an iterator, which `stream-short-set-key` pins as a plain fixture. Not on `{"sorted_map_get": {"kv_pair": ...}}` in a read path, which leaves a set's key-only entry with no position, so its key raises too, read-only and after a map's init has retagged the set: what `getKeyValuePair` does on a sorted map made over a set. The docs session found that third route at `89da8e7`, and the pair has it since 2026-11-17 |
| `tests/port-differs/stream-short-overwritten` | 9 | none: a slot overwritten since the cursor was made is still read from the file | Leaves |
| `tests/port-differs/iterator-past-slice` | 26 | `89da8e7`: an append writes a `none` slot marked full, which counts and which the iterator gives | Narrows to a version 1 file with a truly empty slot inside a list's size, where the original at `89da8e7` still skips it and gives what's past the end (1, then 2, and after an append 1, 9 and 3), and the port gives 1, and 1 and 9. It's remade on `inputs/v1-sliced-holes`. On a file the original writes now, the two agree (`unwritten-elements`), and so they do on a version 1 file with nothing past the end (`version-1-lists`) |
| `replicate-failed-first-sync`, and its variant `--port` | D19 | `52c7283` and `92a926e`: a copy from 0 that fails leaves a database without a first commit, which opens, and `replica_state` gives zero and zero for it | Closes: the port does what the original does there (D31 item 4). The variant is gone and the script is a plain fixture. Since D55 the port's file storages replace the file on a full copy, where a failed one leaves the database as it was, so it's marked `cut_short_copy` and runs only on a storage that copies in place (below) |
| `recovery-open-errors`, `--port` | D19 | `bdaa55e`: version 2 opens | Leaves, as what can't be trusted is the same. `InvalidVersion` is tested at 0 and 3, and `recovery-open-errors-version-1` with its variant is the same on a version 1 file, whose committed size is at 29 |
| `replicate-bad-trailer`, `--port` | D19 | none: a trailer whose checksum fails after a sync that succeeded isn't a database without a first commit | Leaves |
| `compact-roots`, `--port` | 28 | `89da8e7`: a last moment appended and never written is a `none` slot marked full, a moment set to nothing | Narrows to a history with no moments and a last slot that's truly empty, which only a version 1 file has (`inputs/v1-unwritten-last`, a new case in both). A history whose last element was appended and never written now compacts in both |
| `compact-sliced-history--port` | 28 | the same | Narrows: the list sliced to nothing stays refused, and its element appended in a callback that wrote nothing now compacts in both |
| `04-rollback`, `--port` | 16 | none | Leaves |
| `overwriting-committed-bytes`, `-linked`, `-sorted`, `--port` | 1, 13, D24 | none | Leave |
| `path-api-edges`, `-sorted`, `--port` | 12, 16, 17 | none | Leave. `path-api-edges--port`'s expected file is from the fixes branch at `bd6abc3` |
| `every-construct-linked`, `--port` | 22, D24 | none | Leaves. Its expected file is from `bd6abc3` |
| `every-construct-sorted`, `--port` | 2 | none | Leaves |
| `held-init-after-freeze`, `held-init-after-root-copy`, `--port` | 29, 30, D24 | none | Leave |
| `body-write-after-freeze--port` | D24 | none | Leaves |
| `write-kv-pair-slot--port`, `write-sorted-kv-pair-slot--port` | 3 | none | Leave |
| `rolled-back-reads--port`, `stale-cursors--port` | D16, D18 | none | Leave |
| `write-if-empty-emptied-slot` | 17 | `89da8e7`: an append leaves a `none` marked full where the cursor's slot is empty | Leaves, with the rule refined (below): it writes now where a `none` was written behind a cursor made on an empty slot, as upstream does. From `bd6abc3` |
| the 33 generated scripts in `tests/zig-only.txt` | 1, 16, D24 | none | Leave |
| `recover` | D19 | `92a926e`: a database without a first commit is one the original opens | Leaves, as an explicit call that scans, on that state too (the director's ruling; since 2026-11-17 it opens at a sound root header instead, and scans where there's none, which this state is): `recover-without-first-commit--port`, and `recover-cut-during-creation--port` for a file cut off during its creation |

**Finding 17's rule is refined** for the fixes branch and the port, on the `xitdb` session's finding that the branch's
`writeIfEmpty` held back after an append or an insert, whose slot in the file is a `none` marked full while the cursor's own
copy is empty: it writes when the slot as it is now is empty, or when the cursor's own copy is empty and the slot now is a
`none`, and it holds back whenever the slot holds a value, and whenever the cursor's copy holds something and the slot isn't
empty. `write-if-empty-append` is the append case on both lists, the same on `89da8e7` and on the branch.

## Upstream's 274418f: what it closes, and what becomes defined

Upstream moved two commits past `89da8e7` on 2026-11-15, and the pin followed on 2026-11-17 (brief conformance-10, D56).
`9e83ab5` caches a buffered file's length only after a write succeeds, and `274418f` checks a leaf's count in every descent
by rank. `./follow.sh ../../xitdb 274418f` found that no fixture moves at either, and that nothing else moves at `9e83ab5`.

| Entry | Finding | Upstream's change | What happens |
|---|---|---|---|
| `tests/port-differs/iterator-from-position-past-tree` | the director's ruling, 2026-11-15 | `274418f`: an iterator from a position its tree doesn't have raises `InvalidBTreeNode` at the `iterator`, from the same descent and leaf check as a read by position | Closes. The pair is gone, `run` no longer refuses it, and the eight scripts on the `sorted-*` and `linked-*` inputs start an iterator from each position that raises. The port already did this |
| `tests/port-differs/iterator-from-key-past-size` | the same | none: an iterator from a key builds its stack by key, with no new check, and `next` still stops only at an index equal to the size | Leaves |
| the three fixtures in `tests/zig-commits.txt` | 17, 22 | none of what they reach: no tree there disagrees with its header | Their expected files come from `fix-findings-v3` at `6b48d2d`, the branch carried onto `274418f`, with `concat-stale-slot--port` beside them |

**What becomes defined.** Eleven of the 29 cases in `tests/undefined` ended the process at `89da8e7` and raise
`InvalidBTreeNode` at `274418f`. Each is sorted by whether a port can be held to the original's answer:

| Case | What happens to it |
|---|---|
| `frozen-clone-sorted-iterator-past-tree`, `frozen-clone-linked-iterator-past-tree` | A fixture, through the inputs: the starts the eight scripts left out. The linked one only read an input, so it's gone. The sorted one makes its clone in one transaction, which stays undefined, so it stays with its new answer |
| `frozen-clone-linked-append`, and the wrappers `frozen_clone_append` and `frozen_clone_remove` | The making stays undefined, as it rests on nodes shared and rewritten within one transaction, so they stay. What they reach is what the linked inputs hold, and a write to one of those in a new transaction is defined now: `linked-header-above-tree-writes`, `linked-counts-above-leaves-writes` and `linked-counts-below-leaves-writes` |
| `kept_across_transactions` | Zig's case only: a wrapper kept from an earlier transaction is finding 1, which the port refuses with `StaleCursor` before any leaf check, as `stale-cursors--port` holds |
| `concat-stale-slot`, and the wrappers `concat_then_clone`, `concat_two_wrappers`, `concat_slot_read_before` and `concat_old_map_wrapper` | Not fixtures of the pin. The port freezes after a join (finding 22), and on the fixes branch all five finish. `concat-stale-slot--port` holds the port to that, from the branch |

`sorted_frozen_clone_remove` and `counted_frozen_clone_remove` still panic at `274418f`, from a count that underflows
(`lib.zig:1597` and `1469`), so they stay undefined against the pin. The fixes branch keeps the count checks that upstream
didn't take, and raises there.

**What a port must match** in the `-writes` scripts, on the three linked inputs where something changed (on
`linked-header-below-tree` every rank lands inside a leaf):

| Input | Raises `InvalidBTreeNode` | At `89da8e7` |
|---|---|---|
| `linked-header-above-tree` | an append; an insert at 32 to 40; a remove, a get in a write path, and a slice, at 31 to 40 | each panicked, except a get at 31 to 33, which wrote past the leaf and committed |
| `linked-counts-above-leaves` | an insert and a slice at 23 and 24; a remove and a get at 22 and 23 | the same, the gets at 22 and 23 writing past the leaf |
| `linked-counts-below-leaves` | an append; a remove, a get and a slice at 40 | the same, the get writing past the leaf |

At the top level, the transaction fails and the file is as it was loaded, with no commit ID drawn. In a callback that
handles the error, a port poisons the transaction only if the write had written before its leaf check, with the clone's
header copied into the transaction first so that it's the write's own: only a slice has, on `linked-header-above-tree` and
`linked-counts-below-leaves`, so those two are only for Zig, and their `--port` variants are the fixtures. Everywhere else the
transaction commits, and the bytes must agree. The positions next to the ones that raise succeed, each in a database of its
own, so a check made too early shows.

**The slice's two variants rest on the port's order of writing, which matches.** The original's slice is two splits, one at
the offset and then one at the size in what's left. At the first position that raises, 31 on `linked-header-above-tree` and 40
on `linked-counts-below-leaves`, the split at the offset still fits and writes its new leaves, and it's the second that runs past
a leaf. That's why `run --port`, which goes by whether the original's op changed a byte of the file (`SCRIPT-FORMAT.md` section
11), poisons there. A port that checked the offset and the size against the tree before writing would refuse cleanly and commit
instead, which is also within the rule "a refusal reaches no file". So this was open until the package session ran both variants
from this branch's fixtures (2026-11-17, at `845582f`, every one of its 1,678 cases passing). The port's slice is two splits and
then the header, as the original's is, and its first split has written before the second runs past a leaf. So there it raises
`InvalidBTreeNode` in the callback, and the transaction is then refused with `PoisonedTransaction`, as the variants hold. The
other writes commit with the original's bytes, as they write nothing before their checks. That's work for the port only if its write descents lack the leaf check, which its
reads already have.

## Upstream's 88c63db: what moves, what closes, and what's new

Upstream moved six commits past `274418f` between 2026-11-21 and 2026-11-29, and the pin followed on 2026-12-01 (brief
conformance-11). `./follow.sh ../../xitdb 88c63db` found that four of them move nothing: `595ebcb` (an iterator counts an
element once it has found it), `c126134` (a b-tree is followed for 64 levels at most), `fad4d70` (the README and tests
only) and `2904d47` (iterators built in place). The other two:

| Entry | Finding | Upstream's change | What happens |
|---|---|---|---|
| `deep-sorted`, `deep-sorted-existing`, `iterator-tiers-sorted`, `compact-sorted-separators`, `compact-sorted-history`, `compact-sorted-removed-separators` | none | `88c63db`: when a sorted map's or set's branch splits, the new right half's first separator slot, which nothing reads, is left empty, where it was a copy of the separator that moves up | Move. Same lengths, nine bytes a split, from the first split of a branch, which is at the 137th new key in ascending order, and the 152nd in descending, at the earliest. A compaction copies the slot as it finds it. **A port that passed at `274418f` fails these six until its split does the same** |
| `read-only-at-end`, `read-only-leftovers`, `recovery-cut-during-creation-read-only`, `replica-306` | none | `2b8a980`: cutting a read-only file raises the system's error, `NonResizable`, where it was silently not done | Follow: a free init or a transaction with bytes past the committed size raises it, and opening read-only a file cut off during its creation does. `gen` writes `NonResizable` for a read-only write after a lost commit. Whether a port may keep the old behaviour is open; below |
| `tests/port-differs/none-into-buffer` | 8 | `2b8a980`: a slot set to nothing reads into any buffer as empty | Closes, by the fixes branch's own line. The pair is gone, and the port's script is an ordinary fixture, `tests/valid/none-into-buffer` |
| `tests/port-differs/stream-short-no-position`, `tests/port-differs/stream-short-overwritten` | 9 | `2b8a980`: a short value streams from the cursor's own slot | Close, by the same change as the fixes branch. Both are ordinary fixtures |
| `tests/invalid/expect-end-of-stream-on-bytes-into` | 8, 10 | `2b8a980`: neither a slot set to nothing nor a buffered file's gap raises `EndOfStream` on a read | Kept, with the reason rewritten in a note: a read reaches `EndOfStream` now only on a file damaged past a value's end, so the name stays kept to the ops where it means the same everywhere. `run` no longer lets `--allow-port-differences` name it elsewhere, as no pair needs it |
| the four fixtures in `tests/zig-commits.txt` | 17, 22 | none of what they reach | Their expected files come from `fix-findings-v4` at `33ffffc`, the branch carried onto `88c63db`, where two of its nine commits keep only their tests, as upstream took their changes |

`tests/undefined` ends as it did: every case gives the exit status pinned for `274418f`, and `sorted_frozen_clone_remove`
and `counted_frozen_clone_remove` still panic from a count that underflows.

**What no script reached until now**, which the pin's new fixtures hold a port to:

| Script | Upstream's change | What a port must do |
|---|---|---|
| `linked-concat-overflow` | `88c63db` | raise `Overflow` from a linked array list's append, insert and concat when the size would pass 2⁶⁴ − 1, before anything is written, so the failed transaction leaves the file as it was |
| `replicate-copy-too-short` | `2b8a980` | raise `InvalidRange` from a copy at 0 too short for the headers and a trailer, by the version in the bytes, and from an end past 2⁶⁴, and leave the database as it was |
| `rank-other-kinds` | `88c63db` | `rank` on another kind raises `UnexpectedTag`, on nothing it's 0 |
| `hash-map-deeper-than-64` | `88c63db` | write, read, iterate and remove in a hash map as deep as 64-byte hashes go, 128 levels, with the original's bytes |
| `hash-map-pair-invalid-tag` | `88c63db` | raise `InvalidEnumTag` from a lookup, write or remove that reaches a pair whose key or value slot has a tag that doesn't exist, before comparing the hash |
| `linked-deeper-than-64`, `sorted-deeper-than-64` | `c126134`, `88c63db` | follow 64 nodes at most and raise `InvalidBTreeNode` past them, on reads, writes and `rank`, on a chain of 65 nodes and on a cycle; walk 64 levels with an iterator; refuse a branch with no children when it's read as a node, and give nothing from a full iterator over it |
| `tests/port-differs/linked-iterator-deeper-than-64`, `sorted-iterator-deeper-than-64` | `c126134`, `595ebcb` | the pairs of the eleven iterator ops on those trees: the original raises `Overflow` when its iterator's stack runs out, at `next`, again each time it's called, and at the iterator from a position or a key, and the port raises `InvalidBTreeNode` at the same ops (the port's decision, 2026-12-01) |

**The four read-only scripts, if a port may differ.** Each meets `NonResizable` in one place that one thing writes:
`read-only-at-end` at ops[4], `read-only-leftovers` at ops[7], `recovery-cut-during-creation-read-only` at every
`reopen` from `cutReadOnly` in `src/longscripts.zig`, and `replica-306` at ops[21] from one line of `gen`. If the port
follows the original, nothing more is needed. If it keeps the old behaviour, each becomes a pair in `tests/port-differs/`,
as the reads the port corrects are: today's script as `<name>.zig.json`, and the script as it was at `4ccfc3c` as
`<name>.port.json`. `run` gets a guard that refuses, in a valid script, a transaction or a free init on a read-only file with
bytes past its committed size, and a read-only `reopen` of a file cut off during its creation, `gen` keeps a read-only
reopen to a file with nothing past its committed size, which changes `replica-306`, and the gate's count of pairs goes from
five to eight. That's a few hours, and a run of `fixtures.sh` and `check.sh`.

## What this doesn't cover

- **Finding 24** goes when finding 1's guard comes in, except by the internal path API. `tests/dump/dangling` is the only
  script that does this, and `gen` keeps away from it.
- **The fixes the port already has**, which are 21 and 26, are in `tests/port-differs/`, and no valid script relies on
  them. So is 17's, which the original's author declined. 8 and 9 were too, until the original took them in `2b8a980`. Findings 10, 11 and 15 are the same: `run` and `check.sh` keep them out of the scripts.
- **The notes go by what a script does, not what it means.** A script is listed if it does the thing, even if it makes no
  difference to its bytes, like `reads-101`. And "a cursor made before a freeze" is by name: two names for one slot count
  separately.
- **`run --port` isn't the port.** It says what the guards should do, and the port's own runner is what shows that they do.
