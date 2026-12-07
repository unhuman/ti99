# CV2TI99: porting hot code to native TMS9900 (the process)

Developed on River Raid (`Decompiled/RiverRaid`, whose `tools/` hold every
tool named here), on top of what Zaxxon taught (`optimization.md`). Read
this before writing any native routine or translator change.

## 0. The budget: why translation alone stops at about half speed

Measure it for every port with `tools/ipass.py` (instructions and cycles
per logic pass on both machines). River Raid:

| | instructions a pass | cost an instruction | per frame |
|---|---|---|---|
| ColecoVision Z80 (3.58 MHz) | 3,317 | 9.5 T-states | ~6,300 fit |
| TI translation (3 MHz, 8-bit bus) | 3,383 | 25 cycles | ~2,000 fit |

The translator is already **one TMS9900 instruction per Z80 instruction**,
but every TI instruction pays 4 wait states per 8-bit-bus access (its
fetch words, memory operands, the VDP): about 2.6x the Z80's time.
Consequences:

- **Re-encoding a routine by hand gains about nothing.** A native that
  does the same steps executes the same number of instructions. River
  Raid's sprite builder rewritten with everything in registers measured
  2.36 TI cycles a T-state against 2.33 for the plain port.
- Full speed needs each pass done in **fewer instructions than the Z80
  uses** (River Raid: ~2,000 instead of 3,300), or in cheaper ones.
  Only three things do that: **do less work** (caches, compare-on-change,
  skipping what did not change, tables instead of arithmetic), **cheaper
  instructions** (register-to-register work, auto-increment instead of
  indexed operands, code in the 16-bit scratchpad >8300-83FF with no fetch
  wait states), and **bulk transfers through scratchpad loops** (the VDP).
- A routine's **TI cycles per Z80 T-state** (from `tools/routest.py`)
  ranks it: about 3 for translated logic, 1.6 for code bound by VDP
  transfers, and below 1 needed for a pass to fit in a frame.

## 1. Measure (before choosing anything)

| Tool | Answers |
|---|---|
| `speed.py ti\|z80 1500 SEED` | logic passes per 100 frames (run 3 seeds: one seed's game drifts with timing) |
| `ipass.py` | instructions and cycles a pass on both machines (the budget above) |
| `zincl.py` | Z80 inclusive T-states a frame per called routine: what the original spends where |
| `tiprof.py` | TI cycles by label over play |
| `xlatcost.py` | TI cycles by Z80 instruction pattern, executions, cycles an execution: translator weak spots (a pattern costing far more than ~30 cycles a run hides a poll, a run-time mapping or a bank switch) |
| `routest.py ADDR --profile N [--byfunc]` | one routine: Z80 T vs TI cycles a call, and where its TI cycles go (by label, or by called routine) |
| `tifunc.py` | the whole pass on the TI by routine (translated code and regions charged to their Z80 routine) |
| `vtime.py`, `vregs.py` | where VRAM and VDP register writes land relative to the beam (tearing) |
| `pdist.py` | how many frames each pass takes (uneven passes read as jerking) |

Then rank targets by **TI cycles a pass**: routest's cycles a call times
calls a pass. Look inside each with `--profile` before deciding:

- **Mostly scratchpad / VDP labels**: the routine is bound by VDP
  bandwidth (River Raid's scroll copy: 55% in the transfer loops). Porting
  the logic around it gains little. A RAM shadow of VRAM was tried and was
  **slower** (2x): a RAM-to-RAM byte loop in 8-bit RAM costs more than the
  scratchpad VDP loop it replaced. Reduce the bytes moved instead, or leave it.
- **Hand-written code already**: check its ratio; if it is ~2.3+, the code
  does the Z80's steps one for one: find work to remove, not a re-encoding.
- **Translated code with a high ratio**: native candidate, but write down
  first what work the native will *not* do.

## 2. Write the contract

Read the Z80 routine and its callers (`tools/show.py ADDR`). Write a
header comment: inputs (registers, memory), every output (each register
and flag it leaves, every byte it writes, including scratch variables the
game later reads), what a caller may rely on, and the poll sites. Find the
callers' needs: flags live after the call (`NATIVE_FLAGS`), registers they
read before reloading.

## 3. Choose the mechanism

- **`ann.NATIVE[addr] = 'LABEL'`**: the whole routine (every call and jump
  to it goes to the native). Natives run on the game's workspace with
  `BL`: A = R1 high byte (low byte 0), BC/DE/HL = R2-R4, IX/IY = R5/R6, R7
  = SP + K (inspect this port's stack representation; see below),
  R8 = flags (canonical
  bits Z >2000, C >1000, S >8000, P >0400), BC'/DE'/HL'/A' = R9/R10/R13/R14,
  R11 = return, **R0 and R15 scratch, R12 = 0**. Return flags the callers
  need in R8 and list them in `NATIVE_FLAGS` (the translator then knows).
- **`ann.ASM_REGIONS[start] = (end, entries, polls, 'file.a99')`**: a span
  of Z80 code replaced by a hand-written file spliced into the translation.
  The file supplies the labels the rest of the code uses: `Cxxxx` (call
  entry, with the `DECT R7 / MOV R11,*R7` prologue if the routine is not a
  leaf), `Zxxxx` for every jump target into the span, and leaves by
  `B @Zend` or a return. Keep regions and the routines they `BL` hot
  (`ann.HOT_ROUTINES`): a raw `B @` / `BL @` cannot cross banks.
- **`ann.PATCH[addr] = [lines]`**: one instruction replaced by literal
  TMS9900. The translator keeps its flag model as if the instruction had
  not changed flags, so patch only instructions that do not set flags,
  and do not rely on status bits across it.
- **Useful byte addresses** in the main workspace (>8300): R0 low >8301,
  C >8305, E >8307, L >8309, IXl >830B, IYl >830D, R13 low >831B. `@T(R0)`
  is absolute (R0 cannot index); use R4/R5/R6/R15 as index registers.

## 4. Rules that keep it exact (each one cost a debugging session)

**BLWP return registers are not the main-workspace ABI.** The R15-scratch
rule above applies to natives called with BL on the game's workspace.
In a BLWP helper workspace, R13/R14/R15 contain the saved WP/PC/status.
Nested BL callees must preserve them too. Carnival's rectangle read overlay
borrowed R15 for width; RTWP then enabled hardware interrupts and Classic99
stopped at a partial gallery despite equal memory/VDP results. Test the
real wrapper through RTWP and compare its returned WP, PC and status;
do not stop an isolated test at the inner helper's BL return. Carnival's
`rectcheck.py` and `irqcheck.py` reject this failure.

**SDCC stacks (Mean Santa).** Z80 PUSH/POP data and packed arguments remain
little-endian bytes; translated control links may be TI addresses. SDCC can
leave SP odd. A TMS9900 word save then rounds down and can overlap byte-pushed
arguments or the return link. Preserve byte alignment and use bytewise saves
where necessary; do not silently align SP. Audit alternate-register links
too (Mean Santa's fill wrapper carries its continuation in HL'). For isolated
tests, distinguish a capture after Z80 CALL from a TI `Cxxxx` entry before its
prologue: Mean Santa needs captured SP+2 there, but a region entry retains SP.
Use the current translator's ABI rather than importing another game's stack
assumptions. Compare live stack locals even if whole-game lockstep excludes
stack scratch. Normalize only proven control-link addresses, never ordinary
data or unexplained divergences.

- **Keep the interrupt polls where the translation had them** (loop heads),
  with the `Zxxxx` label on the `TB 2`, and list them in the region's polls
  tuple: the lockstep counts time in poll-site visits on both machines, and
  the frame handler (which may now send queued VDP writes) only runs at
  polls. Removing the polls from River Raid's object loops left the frame
  handler up to 200 scan lines late and half the deferred sprite writes
  landed mid-frame. You may move a poll to another Z80 address (once a
  list instead of once an object), as long as the Z80 address in the tuple
  is where the label is. This preserves exact replay; it does not establish
  acceptable production IRQ latency. Additional TI-only service points and
  destructive VDP status reads need the timing checks in `optimization.md`.
- **A poll runs the NMI glue on the main workspace**: R0 and R15 are
  clobbered there; never keep a value in them across a poll or a `BL` into
  translated code.
- Registers a native "borrows" (the alternate set) must be saved and
  restored; push them on the Z80 stack (excluded from the comparisons).
- Native code that touches the VDP must not have a poll inside an address
  set + data sequence. Make every BIOS VDP routine native (FILL_VRAM,
  WRITE_REGISTER, WRITE_VRAM, READ_VRAM) so no translated code does.
- A native that reads the keyboard directly (POLLER) bypasses hooks put
  in the port routine (`CTRL`): River Raid's game-over "fire = #" pulse
  had to be added to the native POLLER too (caught by `gotest.py`).
- **xas99 evaluates expressions left to right, with no precedence.**
  `>1000+>D0*8+>4000` is `((>1000+>D0)*8)+>4000`.  In River Raid's
  game-over box the wrong address walked a loop past its end, and its
  "address" bytes with bit 7 set became VDP register writes: display and
  interrupts off, a hang in the frame wait.  Write such addresses as
  computed constants, or order the terms so left-to-right is right.
- Byte/word addressing: a word access ignores bit 0; a buffer copied as
  words must start even (River Raid's sprite list at $7194 is; an odd
  count copies one byte more, which must stay inside the destination).

## 5. Verify, every change

1. `tools/routest.py ADDR --samples 150` (several `--seed` / `--game`): the
   routine from real captured states, against the Z80, 0 differences.
   It sets RAM, VRAM, VDP registers and the CPU registers on both machines,
   runs to the return, compares everything (stack area excepted). TI-only
   state the routine depends on (caches, shadows) must be set up by the
   test too, or it reports false differences.
2. `tools/lockstep.py` (4 seeds x 300,000 ticks) on the final build.
3. `tools/insntest.py` after any translator change.
4. `speed.py` on 3 seeds, including the affected scene and production video
   timing checks. For a speed optimization, require a measured improvement
   without correctness/presentation regressions; document a display fix's
   cycle tradeoff separately. Use the optimization workflow for holdouts.
5. Front-end tests (`gotest.py`) when input or screens are involved.

Run comparisons against the actual assembled native/region and original Z80
machine code. Include boundary values and full observable exits, not just the
nominal return value: signed comparisons, zero counts/divisors, clipping,
byte wrap, registers/flags, live stack locals, VRAM and sound. For TMS9900
`C`/`CB`, source-versus-destination ordering differs from `CI`'s
register-versus-immediate ordering; execute boundary cases to verify branches.
If a test fails, check its mapping, byte order and entry convention before
blaming either machine. Fix harness errors explicitly; do not hide them by
excluding outputs. Require nonzero failure exits and a relevant mutation
self-test for new gates (wrong bound, wrong VRAM base, skipped sprite phase).

## 6. Translator improvements

Find them with `xlatcost.py` (pattern cost a run). Done so far:

- Canonical flags (`Emit.canon_lines`): all live flags constant -> one `LI`
  (`CLR` for 0); one flag in the status and the rest 0 -> `CLR R8` (CLR keeps
  the status) + a jump + `ORI` (3 instructions instead of 6+).
- A conditional return's own condition is a constant on its way out
  (`RET C` returns with C = 1): no test of it in the return path.
- Measured: River Raid +0.5 passes per 100 frames (the patterns were
  already near one instruction each).

- A run of `SRL r` on one register (up to 7, no branch target inside, not
  a 16-bit pair shift) is one `SRL R0,8+n` (`Body.same_op_chain`; insntest
  runs the whole run: `rot_runs`; insntest had assumed 1-byte rotates).
- `CP 0` sets C to the constant 0 (it never borrows): a later canonical save
  of Z and C is then one `LI` instead of 9 instructions.  After these flag
  changes no generic multi-flag save (`STST R0` ...) is left in River Raid.
- What remains in translated code is mostly call/return (about 160 TI
  cycles a call pair against 27 T: `BL`, the stack prologue, `MOV *R7+,R0 /
  B *R0`); only inlining small routines or another calling convention would
  cut it.

Candidates not done yet: the same for `SLA r` / `SRA r`; `push rr / pop rr'`
pairs as register moves where the stack slot is dead; leaf calls without
the stack prologue.

## 7. What removed work (River Raid, passes per 100 frames, ColecoVision 96)

| Change | Passes |
|---|---|
| straight translation | 26 |
| native WRITE_VRAM / READ_VRAM (their OUTI/INI loops ran through MAPV) | 43 |
| native OS7 sound engine (Zaxxon's) | 48 |
| object loop and sprite builder as regions | 54 |
| native POLLER, $1F00 bit reversal by table | 59 |
| VDP writes deferred to vblank (display fix; queueing costs) | 54 |
| faster object loop (poll a list, auto-increment), scroll row copy region, flags | 57 |
| the pass's 15 object lists as one generated region (table of flag-byte addresses, a poll a list) | 58 |
| the lists unrolled (per object: absolute load, mask, branch; registers as constants in a stub) | 62 |
| sprite builder: no poll a part, y/x in scratch registers, *R3+ stores, flag test once an object | 63 |
| scratchpad VDP loops unrolled to 8 bytes; READ_VRAM one-byte fast path; SRL runs | 64 |
| handlers called directly per list (the type record is a list constant; guard + fallback) | 65 |
| sound trims (word stores, PLAY_IT's exit without the stack), INIT_TABLE shift in one `SRL`, scroll pointers in registers, queue copy in scratchpad, `CP 0` | 66 |
| the game's NMI handler done in the glue (it only sets the frame flag); $BFCC / $BFB1 VRAM wrappers native | 67 |

### Where the ceiling is (River Raid at 67)

After these, a pass is 72,300 TI cycles (2,900 instructions); full speed
is 50,000.  What is left, and why each is hard to cut:

| share | what | why |
|---|---|---|
| 15% | scratchpad VDP loops | bytes the game moves (sprite table, scroll rows read and written, terrain rows); already ~24 cycles a byte |
| ~33% | translated code | already one instruction a Z80 instruction; about 7% of the pass is call/return (160 TI cycles a pair) |
| ~12% | sprite builder region | per part ~20 instructions, per object setup ~25; every register in use |
| ~8% | sound engine | per data area per frame, already compare-on-change for the chip |
| ~5% | idle in the game's own wait loops (respawn, game over), vblank syncs | correct waiting |

Tried and dropped at this stage: catch-up pacing (start a pass at once
when frames are owed: no gain, the idle is in the game's own waiting
loops, not in play); queueing more VDP writes (section above).  A further
big step would need a different calling convention or inlining in the
translator, or rewriting whole subsystems around different data layouts.

Instructions a pass (`ipass.py`) went from 3,383 to 2,918 (the Z80 runs
3,317); full speed needs about 2,000.

### What worked and what did not (River Raid)

- **Worked: removing work the data makes unnecessary.**  ROM tables are
  constants: unroll the walk over them at build time (generator), turn
  their entries into immediates and absolute addresses, call a handler
  directly instead of through its computed-jump chain when the record is
  fixed (keep a guard that falls back to the general path).
- **Worked: fast paths for the common small case** (READ_VRAM of one byte:
  700 -> 150 cycles; the terrain tests read single bytes).
- **Worked: polls that cost per element** (one per sprite part) moved to
  one per list, on both machines.
- **Did not work: re-encoding a compare-and-branch routine** (the collision
  tests $B355/$B38E/$B3C7 by hand were slightly slower than the
  translation; kept in `src/tried/` for reference) and the register-heavy
  sprite builder v2.  Translated straight-line logic is already ~1 TI
  instruction a Z80 instruction.
- **Did not work: a RAM copy of VRAM** to avoid VDP reads (2x slower).
- **Queueing more VDP writes to avoid vblank waits: failed first, worked
  later.**  Copied into the queue, the scroll's rows cost more than the
  waits they saved.  Once a row cache held every row's bytes in RAM
  (section 8), a queued row became a 6-byte pointer to its cache slot, and
  that removed every `VSYNC` wait (2.3% of the pass).  Measure the waits
  first (who calls `VSYNC` and for how long).
- **Checker for the deferred writes**: `tools/defercheck.py` plays with
  TI-only behaviour on and fails on any VDP read or direct write that
  touches a queued range (deferral never changes RAM, so the lockstep is
  blind to it); `--selftest` plants a queued entry and must find 2 faults.
- **`MOVB` into a register keeps its low byte.**  Clear the register before
  using it as a word (shift, add, index): the INIT_TABLE region read IY one
  too high until it did (routest found it).
- **Watch the hot RAM.**  Generated and unrolled code is hot and large:
  5.6 KB of per-list specialised sprite builders did not fit and pushed
  other hot code into banks; measure the whole pass (`speed.py`) after a
  change, not only the routine.
- **A native's registers**: `routest.py` compares registers; a native that
  leaves different registers than the original (River Raid's native
  PLAY_IT, from Zaxxon) is acceptable only after checking the callers do
  not read them (here they pop or reload); write that down in the
  native's comment.

Tried and dropped: a RAM copy of the name tables (scroll 2x slower, see
section 1); the sprite builder with everything in registers (no change:
same instruction count).  Generated regions: when the code walks ROM
tables, a build-time generator (`tools/gen_rafea.py`) can turn them into
TI-ready tables (TI addresses, big-endian words) and unroll the call
sites, keeping one poll per original call so the lockstep ticks match.

## 8. The next rounds: Codex's techniques and RiverRaid.3

Two later passes took River Raid from 67 to 81 passes per 100 frames (the
ColecoVision does 95): Codex's (`Decompiled/RiverRaid.codex`, its DESIGN.md
has the detail) and RiverRaid.3.  What they add to the process:

**Process.**
- Archive every candidate cart with its sources and judge it on fixed
  replays: `tools/optstage.py save|bench|record TAG` (three seeds, the
  same pass-keyed input on both machines) plus `tools/holdout.py TAG`
  (other games and seeds that placement was never tuned on).  Accept only
  if the total rises and no held-out workload falls by more than 1%; keep
  the decisions in `build/optimization/process-ledger.json`.  Some
  workloads are dominated by fixed waits (River Raid's game 7 / seed 5:
  deaths and 76-frame respawn pauses) and never move.  That is not a
  measurement fault.
- `tools/nextverify.py --tag TAG` runs all 22 gates in parallel: lockstep
  4 x 300,000 ticks, routine checks with mutation self-tests, sound,
  arithmetic, collision dispatch, cache fixtures and audits, the deferral
  checker on three games, video timing, game over and the instruction
  test.  Run it in a **copy of the tree** (`scratchpad/r3/mkverify.sh`
  copies to `../RiverRaid.3v`): the checks read `build/`, and rebuilding
  during a 15-minute run silently mixes two carts.
- `tools/hotlst.py`: the TI listing annotated with **cycles and executions
  per pass for every instruction** (`build/hot.lst`, per-label totals at
  the top).  Group its lines by source file, by Z80 routine, by
  instruction pattern: the whole cost model at once, which per-routine
  profiles hide.  Normalise the profiler's bank key (-1 = not a cart
  bank) or a third of the cycles fall out of the totals.

**Costs that do not show in a routine profile.**
- **NMI glue re-entered at every poll.**  When the handler latches the
  interrupt (edge-triggered like the Z80) until the game reads the VDP
  status, every poll between the vblank and the game's status read
  re-enters the glue just to find the latch set: about 15 a pass, 2.5%.
  TI-only fix: the glue reads the status itself (which drops the line)
  and ORs it into a shadow that the game's next status read merges in
  (River Raid's `STSHAD`); with PACE off it stays 0, so the lockstep
  is exact.
- **Idle inside VSYNC.**  A deferred-write hazard check that waits for the
  vblank shows in the profile as a busy wait.  Time each caller (entry to
  exit cycles): River Raid's scroll row copy waited 0.08 times a pass but
  19,000 cycles each time.  Queue the dependent writes behind the queued
  register write instead (they then land in the right order at the
  flush); check the reads against the queue (`OVQ`) rather than waiting
  on every read.
- **Late vblank service.**  Removing per-list polls let the flush start
  late enough to put pattern-table switches at line 11-19
  (`videocheck.py` caught it, with a single violation in 600 frames).
  The same check later caught a long LDIR (3,700 cycles, no poll).  Give
  long natives a **TI-only service point**: `MOV @DEFER,R0 / JEQ / CLR R12
  / TB 2 / JEQ / BLWP @NMIV`, polling only while writes are queued (never
  in the lockstep).  Clear R12 first in any workspace that does CRU I/O.

**Natives that paid.**
- LDIR by shape: DE = HL + 1 is a fill (write the byte as words); a copy
  whose addresses have the same parity and DE - HL >= 2 (or DE < HL) can
  go by words in a RAM loop, and every word read holds what the
  byte-by-byte LDIR would read there.  Everything else stays byte by byte.
  (Through the scratchpad word loop, called from the BLWP workspace, it
  passed every emulator gate and broke Classic99: below.)
- A list with one fixed object (River Raid's player, $B130): generate its
  walk with the record's handler called directly.  This drops the generic
  loop and the 13-way `jp (hl)` compare chain (about 600 cycles a pass).
- Registers the original loads for every list but every handler
  overwrites first (A in the object pass): drop the loads, and make the
  generator **assert** the handler property from the ROM (first
  instruction loads A, or calls a routine whose first instruction does).
- Scratchpad word copy unrolled 2x, entered at the second copy for an odd
  count.  Free scratchpad bytes are worth hunting for.
- Load an index byte straight into a register's low byte (`MOVB
  @x,@>8319` with R12's high byte 0) instead of `MOVB` + `SRL 8`; move
  table bytes memory-to-memory when no register value is needed later.
- Keep computed values in scratch registers as well as storing them (the
  collision box sums): exact, and each reload becomes a register move.

**Run every candidate in Classic99, not only in `tiemu.py`.**  River
Raid's round-3 cart passed the lockstep, all 22 gates and random-phase
starts in `tiemu.py`, and on Classic99 scrambled the title the moment a
game was picked.  Found by bisecting archived carts in Classic99 with a
script that starts its **own** instance (never the user's window), passes
the TI title and menu, presses the level key and screenshots
(`Decompiled/RiverRaid.3/scratchpad/r3/probe99.ps1`, `-Fly` holds up and
fires to play a little).  It takes a minute a cart; do it before handing
a cart over.

**Space is the real limit late in a port.**  The hot budget (RAM areas +
the shared bank segment) fills up.  Every runtime byte comes out of the
shared segment, so each new native pushes translated code into the banks,
and the builder may then fall back to a different chunk-merging layout
that is slower on its own.  Measure what RAM the runtime actually uses (River
Raid's 256-byte bank stack never went below 16 bytes, and the 256-byte
queue below 136) and give the rest to code.  A 256 KB cart (`build.py`
`RR_MAXCOLD=27`) adds cold room but no hot room.

**Codex's techniques, in short** (all in `Decompiled/RiverRaid.codex/DESIGN.md`):
- A generation-tagged row cache: 24 slots of 32 bytes, with VRAM row
  pointers into them.  A copied row is a pointer move; the transfer buffer
  is rebuilt only before its consumer.  It needs an audit at every
  boundary (`rowcachecheck.py`, which must model queued writes) and
  mutation fixtures.
- Fused box tests with the ROM sizes as immediates (validated at build
  time); shared return slots (R11 as a miss continuation).
- Fixed-size row transfers straight into the scratchpad loops; compact
  sprite paths for common type records (descriptors validated by the
  generator).
- Incremental sound-channel assignment when only one area changed.
- Rejected with measurements: a native pattern upload that ran 20% fewer
  cycles in its own routine and still lost overall (placement), and
  profile-guided placement that lost on a held-out workload.


## Cross-port scheduling investigations (River Raid, 2026-10-26)

Read [Cross-port loop comparison and acceleration](optimization.md#cross-port-loop-comparison-and-acceleration)
when another port suggests a faster approach. River Raid's MSX-derived binary
separates gameplay updates from budgeted terrain preparation and sprite refresh.
Profile inclusive loop stages and execution frequency before choosing a native
replacement. A routine that runs less often is different from one that does
the same job more cheaply. Preserve the original simulation and collision
contract when moving presentation work; the measured gain in another port is
an investigation lead, not an accepted gain or a fidelity guarantee for ours.

## Joust: entries, physical register joins and executable contracts (2026-10-25)

A native replacement needs an entry contract as well as a return contract.
Joust's 9488 and 9548 are reached by external fall-through; marking either as
an ordinary NATIVE loses the translated entry label. Keep the predecessor and
entry together in a checked ASM region, explicitly redirect the fall-through,
or leave the routine translated. Do not fabricate missing labels after assembly.
The whole callable routine 979A was safe to replace. Audit external interior
entries and live exit flags against the original disassembly with replacement
annotations temporarily disabled, and restore annotations even on failure.

For an ASM region, inventory every external exit and every interrupt service
point. Joust's 8E5C collision scan preserves both original polls and has no live
flags at its three exits; a dedicated 2,900-case oracle compares exit, registers,
RAM and the exact poll sequence. Reject missing-poll and wrong-distance mutations.
Per-instruction tests must exclude the whole replaced region explicitly and
name the replacement oracle, rather than trying to execute vanished labels.

A translated instruction can finish by reconciling physical EXX/EX AF mappings
at a control-flow join. Initialize with the source mapping, compare with the
successor mapping, and qualify banked stop addresses. Joust's inherited tester
reported two false register failures here and four intentional stack-alignment
failures. The latter are now checked against four named LD SP,7FFF sites and the
port's exact SP_INIT value; unrelated mismatches still fail. Always make the
command exit nonzero on a real failure. A printed failure count with exit zero
is not a regression gate.

The original ROM remains the gameplay and native oracle. Joust's native tests
also check alternate registers, the bank-return stack, VRAM address/read buffer,
and byte-count tails. Sprite upload has its older, documented dead-register
exception; that exception must not spread to other natives.

## Sub-Roc: natives that call translated code, and warm shadows (2026-11-06)

- **A native that calls translated code inherits its bank behaviour.**
  Sub-Roc's `N_CB3C` (run every object of a kind) calls the translated
  object update `$A308`, whose handlers far-jump into cold banks. Cold-bank
  callers reached the native with a plain `BL`, so it returned into
  whatever bank the handler left (bank 9 for a bank-8 caller). Lockstep
  diverged at T=40 only, around 110k ticks: one rare path. `ann.NATIVE_BANKED`
  now makes `xlate.call_lines` emit `CALLSV` for such natives at cold sites,
  exactly as the translated original was called. The failed n5 build is the
  negative control.
- **Natives are never traced, so their translated body (and its poll sites)
  disappears with the last caller.** Keep an interior address in
  `ann.ENTRIES` (Sub-Roc: `$CB41`, `$AC16`). That keeps the oracle, the
  original poll in `labels.json` (lockstep's Z80 counts it) and the `C`
  call stubs the native uses; also list those stubs in `RUNTIME_CALLS`
  for the probe assembly. Map the native's own poll label with
  `NATIVE_POLLS`.
- **A JP into a native is a call for liveness.** `reglive` counted
  `JP SOUND_MAN` as reading every register, which kept `N_PLAYSNG` off its
  only site. Use the native's `NATIVE_USE`/`NATIVE_DEF` for a tail jump
  (its return edges are already in `ret_succ`); a conditional jump defines
  nothing.
- **A write-skipping chip shadow must model every side effect of a byte it
  sends.** The BIOS can compute a frequency high byte with bit 7 set; the
  SN76489 takes it as a latch command for another register, and the BIOS
  repairs that by rewriting everything each frame. The shadow (Carnival's
  `SNDSH`/`PSC`) skipped the repair. `sound.a99 SCLAT` now records the hit
  register and invalidates both the hit channel and the producing channel.
  A translated `TURN_OFF_SOUND` reached by fall-through also needs the
  shadow reset (`SNDINV`). routest passed both faults, because it resets
  the shadow on every sample (cold only). The lockstep, which is warm,
  caught them.
- **Routine oracles for fall-through regions:** `routest.py ADDR --to END`
  stops both sides at a Z80 address. Inside an `EX AF,AF'` span, the
  physical A is R14; ignore A/A' and check that the region does not
  touch R1/R14.

## Smurf: a native called from a cold bank can come back in another (2026-11-12)

Translated calls from cold (banked) code go through `CALLSV`, which puts
the caller's bank back on return. Calls to natives did not: natives were
assumed bank-neutral. But a native with a translated fallback (Smurf's
PUTOBJ falls back to the translated BIOS for kinds it does not draw) can
reach BIOS code the profile rarely ran, which therefore sits in a cold
bank. In Smurf's castle, PUTOBJ called from bank 9 took the BIOS's
`$07F7 -> $0802` branch (bank 11). It returned to the right address in
bank 11, ran unrelated code, overwrote RAM and froze.

- **Rule:** a cold caller reaches a native through `CALLSV` unless the
  native is provably bank-safe. Smurf's `tools/banksafe.py` walks the
  native's hand-written source: branches, BL, BLWP vectors and fall-through.
  A translated label counts as safe only if its whole call closure is hot
  in this build (`xlate.native_banksafe`). `build.check_cold_natives` fails
  on any plain BL left in a cold bank, including hand patches.
  `CALLSV` takes only the scratch R0/R15; keep flags in R8.
- **The profile decides what is cold, so later levels are exactly where
  this hides.** Random lockstep play never left Smurf's first room. Give
  every port scenario carts that start in each later level or room
  (`CV_SCENE`, patching the new-game state in both the TI build and the Z80
  reference). Lockstep them with directed input that actually progresses:
  Smurf's `lockstep.py --walk` holds RIGHT and jumps periodically. Gate at
  least the deepest scene, with a mutation of the fix.
- **Hand-written ASM:** xas99 evaluates expressions strictly left to right
  (`>4000+>1800+11*32+9` = `((>5800+11)*32)+9`). Precompute constants.
  Read the game's VDP registers before writing tables: Smurf's bitmap mode
  (R3 >7F, R4 >07) has colours at >0000 and patterns at >2000.
- **Once-a-game TI extras** (a GAME OVER box) belong in a cold bank, not
  the shared segment (repeated in every bank) or RAM (hot code space).
  Smurf's `build.COLD_ASM` places a hand-written file as a cold chunk and
  generates its bank equate; callers use `BL @FARCALL / DATA entry,BKxxxx`.
- **Keep native fallbacks hot by construction, not by heat.** Eight more
  bytes of hot code moved part of Smurf's BIOS note-end routine `$035F`
  into a bank. Every VRAM native reaches it through SOUND_MAN's poll, so
  all of them became bank-unsafe and the build failed on cold hand-written
  code. `xlate.fallback_must` adds the whole closure of each translated
  label the hand-written sources call to the placement's must-be-hot set.
  Only a declared exception (`ann.FALLBACK_MAY_BANK`: PUTOBJ's drawer,
  called through CALLSV) may stay banked.

## Smurf: a VDP-queue buffer borrowed by a native (2026-11-12)

The knocked-over Smurf's hat was corrupted on some deaths (user recipe:
game 4, walk each Smurf right into the bat; the 4th death). The fallen
pose is built at run time by ROTATE/REFLECT, which the PACE native batches
through a RAM buffer. That buffer was the head of the empty VDP queue
(QBUF). The batch polls the frame mid-way; on a tickless frame GLUE's
sprite-table commit (SATCV) queued its entry at QPTR = QBUF and overwrote
the first 8 bytes of the batch.

- **A buffer borrowed from the VDP queue is shared with everything frame
  service can queue,** even when the queue is empty at the borrow. List
  what a poll inside the borrow can append and keep the borrowed bytes
  above its largest entry (Smurf: RBUF = QBUF+>100; the entry is at most
  4 + 128 bytes).
- **Reproduce the user's exact recipe and compare every occurrence with the
  original.** The first three deaths were clean; only the 4th had the poll
  land mid-batch. A one-death sample, beam replay and frame-end checks all
  passed, and an earlier round reported a different (real but unrelated)
  timing fix as the cure. Smurf's `batchcheck.py` requires the hazard to be
  reached (a commit during a live batch), no foreign writes into the
  batch, and Coleco-equal patterns at every death; its mutation reproduces
  the user's exact bytes.
- Fix by moving data, not adding resident code, when placement is tight:
  48 resident bytes made Smurf's 1,794-byte cold REFLECT chunk too big for
  a bank.

## Smurf: a busy-wait delay sends the sprite table mid-screen (2026-11-12)

This was first reported as the hat fix; it was not (see above). The
user saw the knocked-over Smurf's hat "corrupted". Every frame-end
check (patterns, colours, SAT against the Coleco) matched. The death loop
paces its 60 passes with a translated busy delay and polls the frame once
a pass. GLUE therefore serviced vblank up to a frame late, and its
sprite-shadow commit went out at line 121-166, through the Smurf.
Classic99 drew him half old, half new.

- Any translated delay loop (`ld hl,n / sbc hl,bc / jr nz`) is a stretch
  with no frame service. With PACE, put a `TB 2 / BLWP @NMIV` poll inside
  it and shorten the count to keep the original duration.
- **Frame-end renders cannot see beam tears.** Log the VDP writes for the
  affected sprites with their scan line. A change whose first write lands
  between the sprite's old or new top and bottom line shows torn. Smurf's
  `sndgate.py tear` does this over several start delays and mutates the
  poll away.

## Time Pilot: a native read a Z80 word at an odd address (2026-12-05)

`N_A870` read the tile-row pointers with `MOV @K(R6),R0` (IY+0..5). The Z80
original reads them as bytes (`ld l,(iy+0)` / `ld h,(iy+1)`), and IY is odd
about one call in three. The TMS9900 ignores bit 0 of a word address, so on
odd IY the native read the word below and streamed ROM code as tile names:
the strip went to garbage at tick ~520. The user saw it in Classic99; every
gate passed.

- **A native that reads a Z80 16-bit value from memory must read bytes (or
  copy to an even buffer first), unless the address is known even.** Grep
  every `MOV @K(Rn)`/`C @K(Rn),` in a new native.
- **The gate that missed it compared whole PACE-on and PACE-off pictures
  at 360 and 500 ticks.** At those ticks IY happened to be even. Whole-picture
  comparison also stops being valid after a few hundred ticks: the two carts
  run different frames per tick, so time-driven state (cloud positions) parts
  with no native fault (219 diffs at tick 1500). Compare **per call, in
  situ**: at the native's entry compute the expected bytes from the game's
  own state, at its return check the VRAM and the exit contract (next VDP
  pointer, preserved registers, **R1's low byte = 0**). `Decompiled/TimePilot/
  tools/pacecheck.py` does this; `--mutate` must fail. Report how many calls
  hit the odd/edge case, so a gate that never reaches it is visible.
- The same check found the native leaving R1's low byte dirty on 1,363 of
  1,392 calls (the Joust lesson above): put `ANDI R1,>FF00` at every exit.
- A frame-quantized loop hides where the time goes in an average: Time
  Pilot's ticks alternate between 1 frame and 5-7 frames (a 24-row strip
  redraw). `tickdist.py`/`heavyticks.py` print the per-tick distribution and the
  profile of the heavy ticks only. Profile those, not the mean.

## Time Pilot: splitting a heavy draw across the halves of the loop (2026-12-06)

The slow ticks (5-7 frames) are the ones with the 24-row strip redraw; the tick
after one is light (it waits out the vblank). Writing the strip in two pieces,
the first NSROWS rows in the redraw's call and the rest in the next half's
call, lifted the one seed below 100% to parity (99.1 -> 100.0%) with no change
to what is drawn. Three things the split taught:

- **A pause that carries state must expire.** The second piece used the first
  one's saved registers; the game then left its loop (a lost life, a new game:
  260 frames in seed 1) and the old piece went into the new game's page.
  `tools/stripcheck.py` found it only because it followed a strip over both
  calls and compared the whole strip at the end. Give the continuation a
  freshness test (frames since the pause, the write generation, the same page)
  and let it fall back to the exact path, drawing everything from the state of
  now; a gate option (`--stale`) that makes the second piece late proves the
  fallback, and the unmodified run reports how many natural fallbacks it saw.
- **A throttle that skips a swap and its draw together must keep them paired
  through paths the main loop does not take.** The intro/stage-change loops
  swap, wait a tick and swap again before one draw. The throttle's second call
  cleared "draw due" and the draw was never made: one swap without a draw, so
  the next swap showed the strip from two draws ago. The unsplit build had the
  same hole and passed `pagecheck.py` by phase; the split moved the phase and
  exposed it. Keep the flag until the draw is made (the draw clears it) and do
  not repeat the swap.
- **Judge page changes only where the flow made them.** The game's own screen
  changes switch pages without the strip's swap; a gate that compares every
  tick with the last numbered draw reports them as faults. Flag only a page
  change while no strip is owed, and mark a half-drawn page until the call that
  completes it (`--mutate-pause`: drop the owed piece, the run must fail).
- **Cadence is part of the contract.** More, smaller pieces ran faster (101.3%)
  but the strip took six halves and the picture refreshed every 8-12 frames
  instead of 4-5. Measure the interval between the swaps (`swint2.py`: all
  swaps against an unsplit build) before accepting a split; two pieces kept 5.1
  frames, the unsplit mean.
- **Where a native lives costs 26x differently.** Bytes before `RSEGE` repeat in
  every cold bank (a cold bank has `0x8000 - runtime end` bytes; 570 free
  bytes failed the placement, 640 passed); bytes in the RAM engine displace one
  translated hot byte each. A native that need not be visible with the data bank
  selected (`N_SNDOFF`) went to the engine: 570 -> 640 free, 26 -> 24 cold banks.

## Time Pilot: the game start hid in the speed figure (2026-12-06)

- **A fixed-length speed run includes the long ticks, and a game start is one
  tick of tens of frames.** Time Pilot's new game (the first one and each
  restart after the last life) took 92-94 frames on the TI against the
  Coleco's 30: the same two seeds that measured 100-106% gave 96.8% and 96.5%
  when more seeds were run, because their windows held a restart. `gapprof.py
  SEED` prints the routines of every tick over 10 frames; `steady.py SEED`
  gives the gameplay-only rate (ticks under 10 frames) beside it. Report both:
  the first is the figure a 1500-frame comparison shows, the second is how the
  game plays, and fixing a start moves only the first.
- **Look for the cart's routine in the BIOS (and the BIOS's in the cart).** The
  BIOS bit-reverse loop at `$1F00` was byte-for-byte the cart's `$BAD2`, which
  already had an exact table native; `ann.NATIVE[0x1F00] = 'N_BAD2'` (plus the
  four per-address dictionaries) removed 19% of the start. A native name may be
  shared by two entry addresses.
- **Four serial one-bit passes over a byte chain are one shift by four.** The
  cart's pattern shifter (`$9870`: SRL then RR down a chain of bytes 8 apart,
  four times, with PUSH AF/POP AF per byte) became one pass with a nibble carry
  (1,180 -> 215 cycles a byte). The flags need the same care as the registers:
  after the loop the Z80's F is from the last `dec c` (Z) plus the carry of
  the last `add hl,de`, not the shifter's.
- **A routine harness that never looked at flags cannot prove a native's
  flags.** `routest.py --flags` compares the flags `ann.NATIVE_FLAGS` claims;
  `--fuzz SEED` replays each captured call with random A/B/C/HL/DE and RAM
  under them (a routine entered 14 times per game needs more cases than the
  game gives); `--mutate` changes one result byte and exits 0 only if every
  sample notices. All three are in `verify.py`.
- **An exact native that cannot meet an input should stop, not guess.** `N_9870`
  jumps to `CRASH` for a start outside RAM or C < 2 instead of keeping a 260-byte
  translated fallback resident (hot RAM is scarce and the four callers cannot
  produce either); the fuzz run stays inside the callers' domain.

## Time Pilot: the boss scene, and a native that nothing called (2026-12-06)

- **A profile that never reached a scene hides it twice.** The blimp's draw
  (`$B89E`, twice a loop pass) had no entry in the memory profile, so every
  `(ix+d)`/`(hl)` was a run-time mapped access (~190 cycles) and the code sat
  in cold banks behind `FARCALL`/`FARJK` (~500 cycles a call): 8.65 TI cycles
  a Z80 T-state against ~1.7 elsewhere. Rebuild the profile from sessions that
  reach the slow scene (`zplay.py profile`), and check how much of the
  routine's span is covered before reading its cost as inherent. `tickwin.py
  SEED TICKS` prints frames a tick in windows with the Coleco beside it over
  the same ticks: the Coleco slows in a busy scene too, so the target is its
  figure there, not 1.0.
- **Sprites or characters?** Before deciding what a "many actors" scene costs,
  read the VDP's sprite table in the Z80 emulation at that frame. Time Pilot's
  planes and bullets are 4-byte sprite entries (cheap, one native writes them
  all); the blimp is name-table characters drawn tile by tile, each with a
  window test, a one-byte VRAM write and sound requests: the expensive part
  was the object that looks static.
- **A hand-written region keeps the original's labels.** `ann.ASM_REGIONS`
  replaces a span with a `.a99` file; the translator still analyses the
  original instructions in it, so callees and the poll sites survive. Region
  pseudo-ops `@CALL hhhh`, `@JMP label`, `@BR Jcc label` expand to the right
  near/far/cold form; `ann.NO_POLLS` drops the polls of an inlined callee that
  another caller still uses. The lockstep ticks are visits of the poll sites,
  so the PACE-off path must keep every one of them.
- **Hoist what cannot change inside the call.** The tile loop's y test and row
  address are constant for a pass of four tiles: computed once into a stack
  frame word (42,229 -> 24,100 cycles a call with the inlined x/y tests and a
  direct one-byte writer).
- **A PACE-only fused path needs `--pace` gates of its own.** Four tiles
  inside the window as one 4-byte write, one poll and one sound request is the
  same final state as four single writes only when every address is inside the
  name tables: `routest --pace --fuzz` with a random `($70FA)` found a 4-byte
  generic `N_WRVRAM` of a DE outside VRAM that differs from four 1-byte writes
  (VDP registers 5 and 7). The fuse now requires the row address in
  `[$1800,$1F00)`. Run every gate of a fused routine in both PACE states.
- **Mid-routine oracle entry.** `routest.py --stoptop` enters a routine at a
  label (a STOP word on the stack top) and `--rand ADDR:LEN[:MAX]` /
  `--rand *PTR+OFF:LEN[:MAX]` randomises RAM it reads, including through a
  pointer, so a loop that the game only enters with a few values is tested
  with all of them.
- **A fast path that returns early must copy the original's early exit.** The
  sound request `RST $10` (`$8673`) sets a slot and returns at once when the
  slot already holds the number, as `$025E` does at `$0269`; a PACE-gated patch
  of 30 instructions replaced nine pushes/pops and three calls (400 calls, 0
  differ, every flag kept).
- **A native in the runtime that nothing maps is dead code that documents
  itself as live.** `N_SNDOFF` (`TURN_OFF_SOUND`, `$023B`) existed to keep the
  native sound engine's shadow of the chip current, and DESIGN.md said it was
  in use, but `ann.NATIVE` had no entry for `$023B`: the translated routine
  wrote the four silence bytes straight to the chip, the shadow kept its old
  attenuation, and `N_PLAYSNG` then skipped every write that matched the
  shadow. A sound that started right after a silence was missing its
  attenuation byte until the volume next changed. Only `lockstep-1`, once in
  a 300,000-tick run, noticed (z80 `0B` vs ti `0F` on three tones). The
  signature to look for is the last chip writes of both machines side by side
  (`lockstep.py` now prints them on a sound difference): the TI line lacks the
  `9x/Bx/Dx` bytes the Z80 line has. **Grep every native a document says is in
  use for its `ann.NATIVE` entry, and give a routine that mutates what a
  shadow mirrors the shadow's update.**
- **A fall-through into a routine that became native, in a LEAF.** `$0238` runs
  on into `$023B`; mapping `$023B` left the chunk ending `B @Z023B` (no label).
  The obvious repair, `BL @native` plus the stack-style `MOV *R7+,R0 / B *R0`,
  black-screened the game start: the routine was a *leaf* (return address kept
  in R11, no prologue), so the `BL` overwrote R11 and the pop took a word that
  was never pushed. Mark the falling instruction `ann.YIELD_AS_RET` (it ends
  the routine in the analysis, which also makes the routine non-leaf) and give
  it an `ann.PATCH` that stores, calls the native and returns. Whatever the
  patch is, **rebuild, then reach the screen after the title in the headless
  emulator and look at it before handing the cart over**: `routest` and
  a few thousand lockstep ticks never run the game start.
- **A gate that cannot fail is not a pass.** The round (d) notes listed a
  verify tag as passing while two gates had failed. Quote a tag as passing
  only from the runner's own exit line.

## Time Pilot: the boss scene, second pass (2026-12-07)

- **A decline must leave every register as it was.** The whole-call fused boss
  draw (`BXALL`) works out its case and falls back to the original loop when
  it cannot take it (a pending interrupt, a sprite shadow, one-pass state,
  coordinates out of range). The first build had already changed HL and
  clobbered BC's low byte before the decline, so the loop ran on altered
  inputs: 51 of 400 fuzzed calls differed. Keep scratch in registers the
  caller does not read and rebuild the entry registers in the fallback label.
  Fuzz the decline conditions too, within the routine's domain.
- **Memoise a pure function the loop calls repeatedly.** The bullet-against-boss
  box test depends on four bytes and the caller makes it six times a half. Keep
  the key and the result; the gate runs each case fresh and with the kept
  result and requires the kept one to cost at least 400 cycles less, since a
  cache that is silently recomputed passes every value check.
- **TI cycles a call far BELOW the Z80's T-states is a skipped routine, not a
  fast one.** `routest` reported 694 cycles for a routine the Z80 spends 2,663 T
  on: the TI had returned after 27 instructions.
- **A routine harness that selects the emulator's bank must set the runtime's
  record of it as well.** `routest.py` set `t.bank` and left `CURBNK` (the
  word the FARCALL/CALLSV wrappers restore from) at its boot-time value. A
  layout change moved `$B89E` into bank 7, the wrapper returned into bank 20,
  and 31 of 150 samples failed with no fault in the game. `TISide.run` now
  writes `$6000 + 2 * bank` for every banked entry. Trace one failing sample's
  PCs with `ROUTEST_TRACE=N` (and `ROUTEST_DUMP` for the entry bytes) and print
  `t.bank` per step before reading the game code for the cause.

## Time Pilot: halves over the line, the enemy-bullet scan, and the cold-bank budget (2026-12-07)

Third pass over the same slow scene (the character-drawn boss), plus the front-end
work that came with it. What paid, what did not, and the rules that fell out.

- **A frame-quantised loop is paced by HOW MANY halves go over the line, not by
  the mean.** Time Pilot's main loop (`$88E1-$89B0`) is two halves, each ending
  in two waits for the next tick. A half whose work is under about 100,100 TI
  cycles takes two ticks, one over it three, so a pass is `4 + (halves over)`
  ticks. Cutting 3% off a half's mean moves nothing unless it moves some halves
  across the line, and moving work from one half to the other helps only when
  the COUNT over the line falls. `passdist.py` counts the halves over the line
  (`CALLS=1` adds the mean inclusive cost of each half's calls); `passspike.py`
  lists the calls of the passes under against those over; `callprof.py TICKS T0
  T1 START END ...` profiles by routine and by PC inside chosen main-loop calls,
  heavy (> 12,000 cycles) against the rest. Read those before choosing a target:
  the heavy 56 of 150 calls (mean 22.5k cycles) were `CA5A2` 13.1k and `N_A652`
  6.1k; the other 94 averaged 2.3k.
- **A pre-test that is a provable SUPERSET lets the original code stay the
  oracle.** `$A5A2` tests 6 bullets against 13 enemies (IX stride 7, IY stride
  10); an enemy can only pass the original's x test when
  `(e0 - (b0 - 16)) mod 256 < 16`. The PACE-only `ann._a5c2_patch` runs that
  window over the enemies four at a time with fixed-offset byte loads and sends
  only the candidates to the original loop (a hit goes on at `$A5D1` exactly as
  the original's test leaves the machine). `a5c2check.py` proves the window over
  all 65,536 (bullet, enemy) bytes, reads the assembled patch for its constants
  and exits, and its `--mutate` narrows the window by one (239 pairs escape).
  `routest.py A5A2 --pace --fuzz --rand ...` over both a small range (many hits)
  and the whole byte range (empty slots, wraps) covers the rest.
- **The first scan version was slower than it looked.** After a candidate it
  stayed in the slow loop for every later enemy (heavy calls ~24k). Re-entering
  the fast pre-test after each candidate fixed that, and the gain still measured
  only ~600 cycles a call: a scan that is cheap on the 90% case does not help the
  calls that are heavy because bullets are in flight. Profile the heavy calls
  separately before expecting a mean to move.
- **Rejected, with numbers.** A fully unrolled scan (+424 B) failed placement
  ("no placement": cold space); a group-of-four loop (+98 B) fit. Strip pieces of
  eight rows (`NSROWS` 8) raised the halves over the line from 52 to 61 of 150 and
  went back to four. A hidden menu in the shared runtime (+418 B) failed ("cold
  chunk ... larger than a bank").
- **Bytes before `RSEGE` are repeated in every cold bank, so the shared segment
  is a budget in cold-bank capacity, not in ROM.** With 26 cold banks a cold bank
  holds `0x8000 - runtime end` bytes of code; +418 runtime bytes failed, while
  100-320 bytes of inline cold `ann.PATCH` code per feature fit. Move anything a
  single caller runs (a one-time credit line, a hidden page) into a PATCH, and
  write it with a labelled mini-assembler (`ann._asm`: `=name` labels, JMPs
  relaxed to `B @$+d`; its size routine `_insn_size` must know `DATA`, or a jump
  over inline text is mis-sized). Moving the title's credit line (`TCRED` and its
  text, 62 bytes) out of the runtime gave every cold bank 62 bytes back
  (runtime end `7D8A` -> `7D4C`). Variables a PATCH needs go in unused RAM and the
  boot clear loop is widened to cover them (`LI R2,64`).
- **A front-end key read can have two readers.** Time Pilot's option screen reads
  keypad 1 (`$7006`) and, when that is empty or out of range, keypad 2 (`$700B`),
  and the TI keyboard's digits reach both. Holding an 8 back for a hidden 8-3-8
  code (patching only `$86C2`) did nothing: the game started on the second
  read. Patch both reads (`$86C2` and `$86CC`) and gate the second on the same
  state.
- **A hidden page with a delayed ordinary choice.** The 8 of the code is held back
  (read as no key) until the next key says whether it was the code: 60 ticks with
  no further key, or any other digit, starts option 8 as before; every other
  digit starts at once. The page is bare (SHIPS 1-9?, then LEVEL 1-4?, nothing
  else on the screen), the option screen returns, and the choice is written into
  the player structures (`(IX+5)` ships, `(IX+8)` stage; `$70BE` too for two
  players) at the game start (`$8775`) and then cleared, so the next game is
  normal. The stage counter wraps at `cp 5` (`$BED3`) and the era table has four
  years, so this cartridge has FOUR stages (1910, 1940, 1970, 1985); the arcade's
  fifth, the UFOs, is not in the ROM. `check838.py` drives it end to end in the
  emulator (normal start 5 ships, stage 1; the whole page; two players; a lone 8;
  8 then a wrong digit; keys outside the range) and its `--mutate` changes one
  digit of the code.
- **Result against the Coleco (seed 1, 7,000 ticks, `tickwin.py`).** Mean over 69 windows of 100 ticks: TI 1.11 frames a tick, Coleco 1.20; boss
  windows (ticks 5900-6300) TI 1.20, Coleco 1.39. Seeds 1-6 at 1500 frames:
  105.0 / 103.8 / 103.4 / 107.1 / 108.7 / 108.1% (round before: 104.5 / 103.5 /
  103.2 / 107.2 / 108.3 / 107.2). The boss window's halves went from 26 and 33 of
  75 over the line to 20 and 32 (means 92.9k/103.4k -> 90.6k/99.9k): a real but
  small gain, not a removal of the boss's cost. The only windows where the TI is
  clearly slower are the ones holding a game start, plus a few short windows
  (6-11 of 100 halves over the line) that are busy scenes with the cost spread
  over the enemy mover `$9909` (+16k), `$8AF6`, the sound call and the strip
  piece, no one routine (a game start is one tick of ~60 extra frames:
  `gapprof.py` shows 60- and 62-frame ticks, 22% in the 16 KB fill `SPFL`, the rest
  the BIOS pattern reflect loop; the Coleco's start is 30 frames).

## Time Pilot: the game start, shooting in a quiet stretch, a boss that was never tested (2026-12-07)

- **A pass that spends most of its time in one BIOS loop wants that loop as a native.** Time Pilot's game start (60 frames against the Coleco's
  30) was 72 calls of the BIOS pattern-reflect loop `$1D5A` at 11,986 TI cycles each plus a 16 KB fill. The reflect call with A = 1, BC = 1 (the
  only form the game uses) is three natives already in the runtime in a row (`N_RDVRAM`, the reversal `N_BAD2`, `N_WRVRAM`): 5,302 cycles a call,
  102 bytes inline in the cold bank, exact against the Z80 original (`routest.py 1D5A --pace`, 72 of 72). Look for an existing native chain
  before writing a new loop. A fill through a scratchpad copy ladder (8 stores a pass, run in place of the copy ladder and restored after) cut
  the 16 KB fill from 41 to 26 cycles a byte; put such a block in the RAM area (`>F140`) and not in the shared segment, whose bytes are repeated
  in every cold bank.
- **A patch that calls translated code must let the translator write the call.** A call's form depends on where caller and callee were placed
  (`BL`, `CALLSV`, `FARCALL` with a bank restore), which `ann.py` cannot know, and neither can it size a `$+d` jump over one. `xlate.Body.patch_lines`
  takes `('ZCALL', z80addr)` and `('BR'|'JMP'|'LABEL', ...)` items in a PATCH list. A hand-written `BL @Cxxxx` works only while caller and callee
  share a bank.
- **Calling a game routine from a loop that never called it: check what it shares with the loop.** Time Pilot's opening loop (start tune, then a
  quiet wait for the first enemy) never ran the fire test or the bullet move, so the original gave no shot there (the Coleco does the same). Adding
  the two calls looked like three lines and froze the start twice: (1) the bullet move clears bit 0 of `$710C`, which is the play loop's flag byte and
  the opening loop's countdown word, so the count went past zero and ran 65,000 more iterations; (2) the bullet move is a batched native that takes
  its pass count in R15 and makes the next calls no-ops, so a call with a stale R15 ran 65,000 passes (255 frames a shot). Read the callee's
  inputs and every byte it writes before borrowing it, and read the existing call sites of a native for its entry convention.
- **Do not take the sound channels of a tune.** The shot's sound uses tone channel 2 and noise; the start tune plays channels 0-2 for about 200 frames.
  The patch only fires in the second phase, after the tune. Compare the chip's per-register write counts with and without the input to see which
  channels a new action touches before enabling it where music plays.
- **A gate that never plays a stage has not tested it.** `routine-A652-pace` played stage 1 only (random play does not reach later stages in
  thousands of frames), and a user report of "flew through the 1940 plane" had no evidence either way. `ROUTEST_STAGE=n` gives the game's opening
  the stage and 9 ships on the Z80 side; `tools/bosshitcheck.py` sweeps the player's position over boss states of stages 1-3 and requires the same
  hits from the Z80 original and the native (66,560 positions per stage in the wide run: identical). It also showed the answer to the report: the
  original's boss window is about 25 x 15 px and tests only the player sprite's top-left corner, so the TI lets you through where the Z80 does. State
  that before changing a difficulty rule. **Retracted the same day (see the next section): that sweep compared the hit result, not the caller's
  compare, and the native returned a word in R1, so a hit was missed by the `cp $BF` that follows; the report was the same fault as the half-invisible ship.**
- **A mutation test must mutate every case that resets the code it mutates.** `fillcheck.py --mutate` first altered only case 0 (one group, which
  does not run the mutated block) and survived: the harness reloaded the RAM block for each case. Apply the mutation inside the loop.

## Time Pilot: a dirty low byte of A, shooting through the tune, a shot sound that costs 16k cycles (2026-12-07, later)

- **The low byte of R1 is part of every native's exit, and a gate that ignores A hides it.** The translator holds A in R1's high byte with the
  low byte zero and compares the whole word (`CI R1,>BF00`). Time Pilot's boss test `$A652` (`N_A652`) ended with `SRA R1,1` carrying a bit into the
  low byte on the geometries where the boss is past the window's wrap; the caller's `ld a,(ix+0) / cp $BF` then compared `>BF80` with `>BF00`, took the
  survive branch, and the ship lived on with its colour byte `$BF` (only the black outline of the sprite drawn), through the whole boss, and exploded
  when it left. The routine gate ran `--ignore A` and the boss-hit sweep compared hit or no hit, so both passed for days and the sweep's conclusion
  ("the TI's hit window is the original's") was wrong. `routest.py` now reports `R1 low byte dirty` on every compare unless `R1LO` is in `--ignore`;
  `CLR R1` at the routine's exit is the fix. Check every native's exit for this, and any gate that excludes A.
- **A self-test that depends on data can survive for the wrong reason.** `bossdeath.py --mutate` (the `CLR R1` NOP'd) was rejected on one cart and
  survived on the next: whether a contact leaves R1 dirty depends on the boss's and the view's x, and with the sound engine faster the first
  random contact met a clean case. The check that cannot miss is the routine comparison over hundreds of entries: `routest.py --rom-mutate FROM=TO`
  (new) replaces the bytes in every bank and the RAM image of the cart under test, and exits 0 only if the comparison then differs (58 of 300 samples).
  Use it for every native whose fast path has a guard: the guard's removal must be seen.
- **A shortcut that is exact at one call site is not exact in the routine.** The shot's sound start (`$85A2`: free two areas, start songs 5 and 6)
  rebuilt the channel table with `N_0295`'s scan of all the areas twice (5,188 cycles a shot). When the song starts in an area the call itself freed,
  only one table entry can change, to IX if IX is above the entry's area. The same shortcut for every sound start differed from the original in
  19 of 600 samples (the game writes `$FF` to a status by itself and leaves an entry at an area the scan makes `$024C`). It runs only inside the
  shot (`PYFAST`, set by the patch at `$8B2F` around the original call, cleared after) and `routest.py 8673` compares both. A first version that kept
  the old status in R6 never took the shortcut: `N_035F` sets R6 (IY), so keep a value across a callee in the frame, not in a Z80 register the
  callee sets. Measure the effect rather than trusting the cost model: the first native sound start saved 3% where 50% was predicted (the
  translated wrapper chain stayed on the path); `callprof.py` named the second scan.
- **Letting the player act where the original did not: stage it by what the sound hardware is doing.** Fire is allowed through the start tune
  (the user's request: "there are no targets, just consistency"). The shot's sound takes tone channel 2 and the noise channel, which the tune
  plays: silent while the melody holds the channels, the noise blip alone in the stretch where it disturbs nothing, the original sound for the last
  ten passes and the quiet wait. The policy is a word (`SHOTQ`) the opening loop sets and the shot's patch reads; `openfire.py` compares the
  chip's register writes with and without fire (the tune untouched) and has a mutation that lets the shot's sound through. The sound itself was
  checked as register streams only; it was not listened to.


## Time Pilot: a fast path that every real call refused, and a fill that costs one read less (2026-12-07, later still)

- **Fuse a chain of generic natives when the guards of the generic ones cannot matter, and check that the game takes the fused path.** Time Pilot's
  72 pattern reflects at a game start ran `N_RDVRAM`, a table loop and `N_WRVRAM` in a row (5.3k cycles a call), and about 2.1k of that was what
  the two generic natives carry for play: the sprite-table shadow, the queue overlay, the strip-row-cache invalidation. A profile of the start
  (`gapprof.py`: every call's route through them) showed none of it ever ran there: all 218 writes took the direct branch. The fused version tests
  the few conditions that select that branch (no deferred writes, queue empty, sprite-table base known and below the range, both ranges clear of the
  name tables) and does the same two VDP transactions in the same order (2.8k a call). **The first version's range guard assumed the table was low
  in VRAM (it is at `$3800`), refused every real call, and made the start slower**, while the equality gate still passed because the fall-back is the
  original. Equality gates cannot see a path that is never taken: add a mutation of the fast path itself (`routest.py --rom-mutate`: it must change
  the result) and look at the in-situ profile; print the guard inputs at the real calls before trusting a guard written from memory of the layout.
- **A CPU-driven VRAM fill is bound by the port, but not by the store.** `MOVB R1,*R15` (26 cycles with the two VDP accesses) became `CLR *R15` (22: one
  workspace read less; the VDP takes the high byte of the word) for the 16 KB zero fill, which is 65k cycles of a 2.3M-cycle start. A scratchpad ladder
  of eight stores a pass is at about 24.5 a byte; a word store to the VDP port writes only the high byte on a TI-99/4A, so there is no 2 bytes a
  store. Restrict such a form to the value it needs (zero) and let the others take the plain path rather than patching the ladder: the RAM block had no
  room for the patch loop.

