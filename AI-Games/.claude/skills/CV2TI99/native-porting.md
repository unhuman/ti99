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


## Time Pilot: the enemy mover as native code, a mutation that proved nothing, and room in the shared segment (2026-12-07, later)

- **A native loop over table-driven slots needs inputs that take every branch, and a way to prove it did.** Time Pilot's enemy mover (`$9909`, seven slots,
  three patches, about 1 KB) agreed with the Z80 on 120 captured samples at its first run, and the mutation of the step table was caught, but mutations of
  the steering tables (`$9AAE`) and the boss picture table survived. Two different reasons: random bytes in the slots send almost every slot down one
  branch (`(ix+5)` above 13), and one mutation moved a table address to a byte holding the same value (`$9D2C` and `$9D28` are both `$A0`). `routest.py
  --cover ADDR,...` now prints how many samples the Z80 oracle reaches each address and exits 1 if one is never reached; `--rand` per field (a value cap
  each: direction 0-15, countdown 0-1, direction code 0-8, object type 0-3) made the rare branches 5-100 samples of 400. Pick mutations that move a compared
  byte by a lot, read the data first, and require coverage in the gate that carries the mutation.
- **`--fuzz` is for routines over buffers, not over pointer-structured RAM.** It randomizes `$7100-$71BF`, which holds the slot-table pointer (`$7100`);
  both machines then read garbage and 88 of 300 samples differ with no mutation. Randomize the slot bytes with `--rand`.
- **`ld a,r` under PACE cannot match the Z80 byte for byte, so give the oracle the TI's byte.** `LDARV` returns a pseudo-random byte (a function of
  `RSEED`, `FRAMEC`, `KSNJ`); the Z80's R counts instructions. A kill path that stores it differed in 6 of 400 samples, always at the same two bytes.
  `routest.py --pace` now hands the oracle the TI's sequence (`ldar_sequence`), so those samples compare exactly and a change of the generator that the
  formula does not follow shows as a difference, where an `--ignore` of the byte would hide it.
- **A byte of the shared segment is a byte in every cold bank.** In a cart whose banks repeat a shared prefix, shrinking that prefix is worth its size times
  the number of banks. Time Pilot's gains this round: byte constants nothing referenced (13, taken from the emitted code rather than from the translator's
  set, which also lists the constants of instructions a patch replaced), 28 constants used at most three times inlined as `LI R0` / `MOVB R0` (2 bytes a use
  against 26 a constant), and the boot code (364 bytes: `BOOT`, two scratchpad templates, the payload table) moved into a `BANK 0` region after the shared
  prefix, since only the reset runs it and `START` selects bank 0 before it branches. Check that no fall-back path still needs a moved routine: the fill
  ladder restores its scratchpad loop from `SPLOOP`, so that one stayed. The freed room is taken by whatever the classifier then calls hot (here 362 bytes
  more hot code and one cold bank fewer), so measure speed again rather than counting bytes.
- **Instruction-fetch traces cannot tell data from dead code.** A run list of never-executed addresses in the shared segment included a 256-byte table the
  bit-reverse native reads on every call. Take movable code from the fetches, and separate the data (tables, constants) by what reads it.
- **A skip patch inside the translated body of a routine that has a native is dead code.** `$9D40` sat inside `$9D3A`, which PACE on never enters (the
  native replaces the call; only PACE off runs the translation). Its gate (`skipcheck.py`, fails on zero blocks) failed once the mover's skip block went, and
  the right answer was to delete the patch and the gate, not to make the gate pass.
- **A profile with no call above 3-5% of the pass is the end of single-routine rewrites.** After the mover the boss pass was 26k of sound-engine runs (four
  a pass, 1.56 TI cycles a Z80 T-state already), 29k of strip pieces (a row costs about 1.0k against 0.8k for the VDP writes alone), 18k of boss tile loop,
  15k of collision driver, and nothing above 14%. The halves over the line fell only from 35 to 29 of 150 for a rewrite that cut the mover's heavy call by
  15%: measure the pass, not the routine, before ranking the next one, and expect the next gains from room (more of the hot code resident) and from the
  few calls that run the same work several times a pass.

## Time Pilot: a word compare after a byte load (2026-12-08)

- **`MOVB mem,R0` then `CI R0,>nn00` compares a word, and the low byte is whatever was there.** A patch tested
  `MOV @PACE,R0` first (R0 = `>FFFF`), then `MOVB @>A006,R0` and `CI R0,>0F00`: R0 was `>0FFF` and the test never matched,
  so the game-over arming never happened and the gate saw nothing leave. The trace of eight instructions (`R0=0FFF`) found it
  in a minute; the generated source looked right. This is the same family as the R1 low-byte rule (a translated `cp`
  is a word compare), but here the register is a scratch one the patch itself dirtied. `CLR R0` before every byte load that
  feeds a word compare, or compare bytes (`CB`).
- **Model the state the user is in, not the one the test reaches first.** The gate's snapshot of a game-over screen was taken with the
  bot's keys of the moment: the bot was idle, so the screen was already armed and a held fire button counted as a new press. The
  scenario "fire down since before the screen" needed the flag cleared (or the button held through the approach). When a
  gate passes on the first run, check that it can fail for the reason you care about: here the PACE-off mutation did.
- **A static check of a race wants an intermediate run too.** Dirty-R1-at-every-label (`r1mon`: hook every translated-instruction
  label, test R1's low byte, bank-qualified) found only the NMI vector's entry in 6600 ticks (a handler that saves and restores A,
  so harmless). Keep it as a diagnostic whenever a "sudden misbehaviour" report arrives.

## Time Pilot: finding code that is never used, and pruning it without a hang (2026-12-08)

User: "for speed, you indicated some code is never used, clean that up". The shared segment (bank ALL) is repeated in every cold bank, so each byte of it costs bytes x cold banks; it is the place where dead code is expensive.

- **Decide "unused" by running, not reading.** `tools/covinj/sitecustomize.py` records every `(bank, pc)` a gate's cart executes, in every process, and writes it at exit (`COVDIR=<dir> PYTHONPATH=tools/covinj python tools/verify.py`); `covmerge.py` unions the pickles and `deadcode.py` joins them to `build/cv_gen.lst` (blocks no executed instruction reaches, label tokens and fall-through as edges). Coverage can only add live code, so the answer is a lower bound on what is unused. Under Git Bash, `MSYS2_ENV_CONV_EXCL='*'` and `/cygdrive/...` paths, or `COVDIR`/`PYTHONPATH` are rewritten and nothing is recorded.
- **Hand-written code is the real saving.** Time Pilot's shared segment lost 352 bytes (x 25 cold banks, one cold bank fewer): copies of BIOS routines a native had replaced long ago (BCD subtract, the controller reads, `CPIR`, the old game-over probe, the OS7 timers). Delete the block, then build: an `Unknown symbol` names the translated code that still loads its vector (here `CTRL1V`/`CTRL2V`, named by the BIOS `POLLER` body the translation still contains). Keep that name as a **trap stub** (`CTRL1 JMP CTRL1`), not as the old code: a stray entry then hangs where it can be seen.
- **A build-time prune of translated blocks is rooted on names, and the roots are the part that goes wrong.** Blocks = label runs; edges = labels in operands, `JMP`/`BR` targets, fall-through, **and `$+n` skips** (resolve them to the block holding the target, or a pruned `JNE $+10` lands in the next routine and the cart hangs with no message); roots = every label a hand-written source names, `START`, and **everything the tools look up by address** (`ann.ENTRIES`, forced and native poll points: the first version dropped them and every lockstep gate died on `KeyError`). Three rooting mistakes were each caught by a different check (assembler, a 1500-frame bot run, the lockstep gate), none by reading the code; keep a guard that aborts the build if the prune would drop a quarter of the program.
- **Roots decide the number.** Coverage-rooted analysis said 7 KB of translated blocks were dead; name-rooted pruning removed 236 bytes (the rest is reachable from the entry points and fall-back paths the PACE-off oracle runs). Do not remove it for a smaller cart if the gates need it: the shipped cart must be the tested cart.
- **A hook on a removed label is silent in some tools and a `KeyError` in others.** `lockstep.py` hooked `CTRL` (dead code) to force a keyboard rescan; the label disappeared and the gate crashed. Grep every tool for a removed label (`tools/*.py`) before the build, and list the ones that are not in the gate list as stale.

## Time Pilot: a prefilter you can only tighten, a profile that blamed the wrong label, a hook that counted another bank (2026-12-08)

The player's collision scan (`$BDFD`, all three loops native) and the heading-change pattern upload (`$92C0`, 22.8k -> 8.0k cycles at worst) took the boss scene from 6 and 19 halves over the 100,100-cycle line to 4 and 12; total 109.0% -> 110.4%. Findings that transfer:

- **A native prefilter ahead of an exact routine is checked in one direction only.** `N_BDS` tests four cheap bounds and then calls `N_BEB3`, which tests the box again. A prefilter that lets too much through only costs time; one that lets too little through loses hits. So a *loosening* mutation (`JHE` -> `JH`) survives for a structural reason and proves nothing: mutate by *tightening* (shift an `AI` immediate by one) and require it to be caught. Seed the injector so that each loop's hit path is actually taken (`--cover` the hit address, and fail the gate if loop 1 never hits): a first injector hit so often that every hit was a death sequence and the run saw only 26 calls, and the next ones hit rarely; the final one injects edge and hit objects at a fixed rate (4 loop-1 hits in 60 calls).
- **A tail-jumping routine is mis-profiled by a per-label profiler.** `$92C0` ends in `jp $91C1`; a profile that charges the cycles between two label hits to the first label put 73.9% of the call on its last instruction. Measure a routine as *cycles from its entry label to the first of several exit labels* (`spanprof.py`, the vblank service taken out) and look at one call instruction by instruction (`pctrace.py`: cycles by 32-byte PC area) before deciding where the time is. Here the 32-byte copy itself was 1,242 of 3,350 cycles: the poll, the shadow and cache tests, the queue test and the wrapper were the rest.
- **A PC hook is blind to the bank.** Cold banks share addresses (`$6000-$7FFF`), so `pc_hooks[label]` also fires on another bank's code at that address: a call counter read 1,058 for 520 calls, and a "fallback" counter 211 where the path never ran. Count with the label's bank (`govercheck.py`'s `hook()`, `hitcount.py`), or the guard-rate you read off decides the wrong thing.
- **A helper's scratch registers are part of its contract.** `VCOPY` uses R1 and leaves it 0; a pass counter kept there made the routine loop for ever (found by a harness that now prints the last 60 PCs of a hang, `ROUTEST_LIMIT`/`ROUTEST_TRACE`). Read the "Uses ..." line of every helper you `BL` to, and keep state in registers the helper does not name.
- **A buffer a native stops writing needs a poison gate, not an argument.** The original leaves a mirrored pattern in `$7287-$72A6`; the native streams it straight into the VDP and leaves the RAM alone. `lockstep.py --poison LABEL:FIRST:LAST` fills those bytes with `$A5` on the TI side after each return and leaves them out of the comparison; 70 calls, 0 diffs. Give it a negative control on a byte the code does read (`--expect-diff`), and make a poison run that never applied the poison *fail* (a label never reached proves nothing).
- **Randomize the registers a play capture never varies, and keep the domain real.** `routest.py --rand-a LO:HI` and `--rand-reg R:LO:HI` vary A (a heading 0-15) or any Z80 register per sample, so both branches of a routine keyed by a register are covered (66 and 84 of 150 samples). A random level and stage for the table lookup `$B39B` read past the real tables into the cart image's *holes*, where the placer put code: Z80 and TI then differ by construction (`$B437`'s first byte is `$30`; level 5 reads `$B4F8`). Cap the domain at what the game uses.
- **A guard that a gate cannot reach needs its own tiny check.** The `DEFER` guard (the native streams to the VDP only while no writes are deferred) never fires in a 6,300-tick run (520 of 520 calls took the fast path), so lockstep does not test the fallback: `c92c0guard.py` forces `DEFER = $FFFF` and requires VRAM untouched (140 of 140 samples), with the guard removed from the cart as its mutation (all 140 written straight through: caught). A guard whose only observable effect is already shared by the original's own direct path (the sprite-table base here) cannot be tested by VRAM; say so in the docstring.
- **Measure calls x saving before building, and re-measure the whole game after.** `$B39B` natively is one `MPY` (915 -> 440 cycles, equal to the Z80 in 300 random samples, seven mutations caught), but it runs 333 times in 6,300 ticks: about 25 cycles a tick. The 48 bytes moved other hot code and the total went 110.4% -> 110.2%, so it was removed (the build came back byte-identical to the verified cart). A routine's cost in the translated build can be a third of the estimate; time one call (`routest.py` without `--pace` gives the original's cycles a call) before writing the native.

## Time Pilot: a call into a bank without the bank stack, comparing carts on 5,000 halves, and why more natives need room first (2026-12-08, later still)

- **A hot caller does not need its bank restored.** Code in RAM or in the shared segment is visible in every bank, so after a call into a cold bank it can simply keep running. `FARCALL` (push the caller's bank and R11 on the bank stack, select, call, pop, select back: 526 cycles a round trip) is only needed from a *cold* caller. `FARCALLH` (`BL @FARCALLH / DATA entry,bank`: read both words, write the software bank selector `CURBNK`, select the bank, `B *R0`; the callee returns with a plain `B *R11`) costs about 160. **Write the software selector before the hardware select**, so an interrupt between them restores the new bank, not the old. **Make the rule mechanical** (`fastfarcheck.py`: every site in the listing's `BANK ALL` part, target in a named set; `--mutate` moves a site into a bank and must be caught) **and prove the stub is on the play path** (`fastfarmut.py`: turn the bank select into a no-op in every copy of the stub and require the run to differ). In Time Pilot only 2 of the 9 candidate call sites are hot callers, so the saving was small: count the sites by caller placement before counting the calls (`fartargets.py`: 2.69 far calls a tick looked like 1,400 cycles a tick; the hot-caller share was a few percent of it).
- **Compare two carts on thousands of halves, not on a window.** Layout alone moves a single window's pass count by 2-4 halves of 75 (a cart with 12 bytes more hot code went from 12 to 14 over the line); an A/B that reads two such numbers decides nothing, and two earlier "wins" of this port were that noise. `passdist.py BUILD=dir SEED=n` over seeds 1-3 and ticks 1500-6300 gives about 5,000 halves a cart: compare the **medians and the over-line count**, not the means (a game start is a 22.8M-cycle outlier in a mean). A candidate wants to move both by more than the layout noise, about 1-2% of the over-line halves, before it is kept. A saved copy of `build/` has to hold every file of it (`cv_gen.equ`, `labels.json`), not only the `.bin`.
- **When hot RAM is full a native is paid for in displaced code.** The hot area was 1632 of 1632 bytes; a native `$B39B` (48 bytes, equal to the Z80 on 400 captured, 400 random and 400 narrow samples, both mutations caught) measured 279 halves over the line against 259: the 48 bytes pushed other code cold. The same logic *inlined* in a cold patch (no hot bytes) measured 257 against 259: the call was not what makes a heavy pass heavy. **Check what a native's bytes displace, and the share of the over-line halves that its call makes, before writing it** (`passspike.py` lists calls by `over - under`; a call that is 2-5% of the heavy pass cannot move the over-line count by itself).
- **Placement by Z80 heat is stale once natives exist; placement by TI heat is not free.** The Z80 profile still charges the translated bodies of routines a native replaced. `tiheat.py` (heat per Z80 instruction from TI runs of held-out seeds) moves 345 instructions hot and 670 cold, but the cart then failed to boot: **cold placement of some BIOS-range code (`$1B5C-$1B75`, `$196B`) leaves the title for ever**, for a reason not found. Until it is understood, keep BIOS-range chunks must-stay-hot and use TI heat only to *promote* the far-call targets and to demote cart-range bodies of native-replaced routines.
- **A far jump that two chunks in one bank could make near cannot be converted after placement,** and a call cannot: `FARCALL` also restores the caller's bank after a callee that left its bank by a far jump. Bank affinity at placement (a chunk next to the bank of its jump neighbours) changed 12 of 261: the cold banks hold 704 bytes each and the three mover patches are 1 KB together.

## Time Pilot: placement by the TI's own heat, and four ways it was silently wrong (2026-12-08, last)

- **Re-derive the placement heat once natives exist.** The translator's placement ranks code by a profile of the ORIGINAL machine; every native that replaced a routine leaves its translated body in that profile as heat although only the PACE-off oracle runs it, and the routines the natives still call are underrated. Time Pilot's Z80 profile was two days stale: ranking by what the TI cart really executes (`tiheat.py`: cycles per translated label over three held-out bot seeds, kept in `src/ti_heat.json` and read by `build.py` by default) took the halves over the 100,100-cycle line from **259 to 223 of about 5,000 (-14%)** on seeds nobody had used to make the heat, and the cart got no bigger. Keep the heat as DATA beside the build with the tool that derives it, not as environment variables on a scratch file, and give the placement a gate (`placecheck.py`): a one-off A/B that wins is worth nothing if the next build cannot reproduce it. Share of the TI heat that sits in hot code predicted the A/B ordering (94.2% shipped, 93.4% entries-ranked, 97.4-98.0% the winners), so it is a cheap gate threshold.
- **Cycles a byte, not entries a byte.** The tempting alternative, ranking a chunk by how often control enters it (a crossing is what cold code costs), measured **worse than the old placement** (414 over-line halves against 259). Run the real thing before believing the number: the first "entries" result (206) did not pass the metric into `classify` and was the cycles ranking. A flag whose value never reaches the function it names changes nothing and still prints a plausible result; print the metric in the build log.
- **Two passes chunk the program, so a set of instructions is not a placement.** The second pass cuts cold pieces at 400 bytes and the first classifies chunks cut at 900; an instruction the set called hot could sit in the tail of a cold piece, and a hot caller then reached it by a near `BL` into whatever bank was selected: the stall was a CPU running a bank's padding into the scratchpad mirror (`pc = $80xx`), at tick 4651 of one stress seed, never in the bot seeds used to tune. Make pass 2 cut exactly where the set flips (`flip_boundaries`, a forced cut that is unsafe stops the build) and assert, for every instruction, that its set and its chunk agree (`check_cold_consistency`). A gate that accepted 95% of an overlay as "a known limit" was a crash waiting for the right seed.
- **A name in assembly text is not a reference the translator can far-ify.** `B @ZBE8B` inside a PATCH list or a hand-written region is a near branch; its target must be hot. Derive the set from the sources (`raw_ref_targets`) instead of keeping a hand list that goes stale, and check that a regular expression written in a quoted heredoc found something: `\b` collapsed to a backspace and matched nothing, with no error.
- **A native called by a plain `BL` from cold code must return in the caller's bank, including through its fallback.** Natives that fall back to the translated original (`B @CBB40`) lend the caller's return address to a routine that may far-jump into another bank and `RET` from there; with the placement that made that tail cold the return landed in the new bank's padding. Keep the whole fallback routine hot (`routine_closure` over `x.func_insns`, roots read from `runtime.a99` and its siblings plus `ann.RUNTIME_CALLS`), not just its first instruction: the build's older check that "the runtime's callee is not in a bank" looked at the entry only. Do not extend the rule to hand-written regions entered by a jump from translated code (the caller of that code restores the bank): doing so forced 4.3 KB hot and cost 59 over-line halves. The fault showed in exactly one of 145 gates, whose perturbed game state reached the fallback; nothing in the bot play or the stress seeds did, so a stall at a fixed tick in several differently-placed carts, absent in the one that was hot by luck, is the signature.
- **Diagnose such a stall from the last cart instructions, not from the console.** Hook `step`, keep a ring of `(bank, pc, R11, R7)` for `pc >= $2000`, stop at the first `pc` in `$8000-$82FF` (the scratchpad mirror), print the stack, then read the listing of the bank at the first address: here `R0 = $7ECE` popped by a hot `RET` while bank 26 held 32 bytes of code. A first guess (a pc hook overwritten by a test's own hook) was wrong and cost an hour: check a hypothesis on the failing run before editing the gate.
- **The verify runner's snapshot copies only `src`, `tools`, `roms`, `disasm` and `build/*.bin|json|lst|equ`:** a new build output a gate reads must be one of those suffixes, or the gate fails in the snapshot and passes in the tree.
- **Kill a run, find its children.** Stopping a verify runner's Windows parent leaves its Cygwin children; ten of them spun at 100% for three hours and halved the speed of every later run and the machine. After any kill, list `python3.9` by CPU time and parent (`Get-Process`, `Get-CimInstance Win32_Process`), and stop the ones whose parent is gone, by explicit PID.
- **Fine margin steps matter when a placement is brittle.** A hot-code-does-not-fit failure of a few bytes is a packing artefact of first-fit-decreasing, not a capacity limit: the margin ladder now steps by 64-128 bytes up to 4,096.


## Time Pilot: a native as a cold patch, and a mutation fixture that could not see the bug (2026-12-08, round (q))

- **When hot RAM is full, write the native as an `ann.PATCH` at the routine's entry, not as a runtime routine.** A runtime routine is in the shared segment (repeated in every cold bank, and it competes for hot room); a patch is translated code in the routine's own chunk and goes where its heat says. `$BCDE` as `N_BCDE` (exact, 3.7k cycles a call) grew the runtime by ~320 bytes and the cold banks 21 -> 25; as a patch (the same instructions, `ann._bcde_patch`) the runtime is unchanged and the cart kept 22. The patch's rare tail jumps back into the translated loop at the object it was on (`ZBCFD` / `ZBD04` with B and IX rebuilt) before storing anything, so the original does the rest exactly; a name used as text in a patch must be hot (`raw_ref_targets`), and the stubs the runtime probe assembles (`runtime_size`'s `ext`) now include every translated label the runtime sources name.
- **Cut the chunk at every patch address (`build.split_big(patch_cuts=)`).** A patch is inlined where its instruction is; ranked with its 900-byte chunk it was either dragged cold by the chunk's cold rest or dragged the rest hot, and `RR_PROMOTE` of one instruction inside a cold chunk fails `check_cold_consistency`. Over-line halves 223 -> 205 from this alone. Forcing the new patch hot gave 181 at 4 more cold banks: not worth it.
- **Re-record the heat after a native replaces a routine.** `src/ti_heat.json` carried the translated `$BCDE`'s 37k; the patch's label has 2.3M. Three seeds, held out from the A/B seeds.
- **`routest.py --rand ADDR:LEN[:MAX]`: LEN is decimal, MAX is hex.** `714F:70` is seven 10-byte slots, not 112 bytes. The mutants "the loop runs one slot too many" and "B one too large" survived with 0 of 150 differing, because the eighth slot was never random. Randomise one more slot than the loop reads (`714F:80`) whenever a mutant can step past the end; `714F:130` is what the BDFD gates use. A mutant's replacement constant must be reachable (`CI R15,>A185` with R15 = `>A14F` + 10 k never matches: the run-away "differs" for the wrong reason); the extra iteration is `>A19F`.
- **A mutant of a branch the fixture never takes proves nothing: give it its own fixture.** HL after the loop is the table row's address only when no object stepped; with a random table one always steps. `--rand 714F:80:0` (every flag byte zero) makes `hl-before-step` differ in 100 of 100 samples. Check coverage of the bail path too (`--cover BDD9`: 58 of 100).
- **Check that each mutant's byte pattern is unique in the cart before using it** (`cart.count(pattern)`): `ANDI R0,>F700` occurs twice, so it was extended with the next instruction's opcode; a pattern that also occurs in translated code changes more than the native.
- **A scoped verification is a feature, not a shortcut: `verify.py --only` runs the checks whose names match, and says SCOPED.** Pick them by what changed (this round: the routine's 28 gates, the placement rules, the fallbacks' bank rule, one lockstep seed): 36 checks in 4 minutes of wall time instead of 7.3 CPU-hours. The full suite is still owed once, before a cart is called final, and a scoped PASS must never be reported as the suite's.
- **List orphans before any timing run.** `Get-CimInstance Win32_Process -Filter "Name='python3.9.exe'"` with `ParentProcessId`: a parent that no longer exists and hours of CPU time is an orphan (seven this time, one at 12.4 GB). They do not change a deterministic count, they make everything else slower.


## Time Pilot: idle blanking, and telling an original rule from a port fault (2026-12-08, round (r))

- **Find every write of the display-off value in the original, and decide each one.** A ColecoVision game may blank the screen itself (a screensaver after N idle frames, a pause screen, a timeout). On the TI the same code reads as a hang. `grep -n "ld bc,\$01A2"` (VDP register 1 = `$A2`; `$E2` is display on) in the disassembly found three sites in Time Pilot: the selection screen's 7200-frame countdown (`$86B2`), the game-over timeout (`$8C7A`) and the pause screen (`$8C89`, on purpose). Patch the first two with a PACE-only jump over the writes; keep the third. The user's rule: the screen never goes black on its own.
- **A blank check needs a control that blanks.** `govercheck.py idle` cuts the countdown to 90 and requires the display on and the backdrop unchanged for 500 frames; `idle-ctl` runs the same screen with PACE = 0 and requires it to blank (410 frames here). Without the control a check that never reached the screen would pass.
- **"I cannot fire" was the original's rules: reproduce with PACE on and PACE = 0 on the same input before suspecting a native.** `tools/firecheck.py` (838 page to the stage, seeded stick, tapped or held fire, `--pace0` switched on after the game has started because the 838 page is PACE only) showed a held button giving 3 shots and then nothing until it was released (`$723B` runs out), and about 340 frames without fire after a death (explosion, redraw, then the opening loop), both identical with PACE = 0. A port that reproduces the original exactly can still read as broken to a player; the answer is to say what the original does and ask what they want, not to guess a change.
- **`--pace0` must be set after the cart's boot** (the runtime writes PACE = -1 as it starts), and a PACE-only feature (the 838 page) is not available in a run that starts with PACE = 0: set it after the feature has done its work.


## Time Pilot: ranking by the mean call, a scan of mostly free entries, and a figure that did not reproduce (2026-12-08, round (s))

- **Rank by the mean inclusive cost of every call in the main loop, not only by what makes a half run over.** `passspike.py` lists what is heavy in the halves over the line, and the same few calls (kill, mover, sound starts) came up for rounds; `loopprof.py 3000` showed that the strip `$A7E6` (20% of the work, steady) and the four sound calls (17%) are the largest items and never spike. A steady cost lowers every half, a spike fix only the rare one; both lists are needed before choosing. Then check whether the item can move at all: the strip is bound by the VDP write rate (about 34 cycles a byte) and was already row-cached, so it was left.
- **Count the shape of a scan before rewriting it.** `tools/areasamp.py` hooks `N_0295` and prints the statuses it walks: 13 areas every call, about ten free (`$FF`). A loop whose commonest iteration is "free" should test that first and run the free stretch with nothing else in it (`A R3,R5 / CB @K(R5),R1 / JEQ`, three instructions, was six); the in-use work moves out of the loop's top. The same trick is already in `FSL` (the sound player's scan), which is why that loop was not touched. Result: 2,559 -> 2,090 cycles a call; but a call is a small share of a tick (0.2 calls a tick), so the cart gained 0.1 point: say so.
- **Fixtures for "mostly this value" need a biased generator.** `routest.py --rand ADDR:LEN:MAX:PCT@VAL` (new) forces a byte to VAL with PCT percent probability, else uniform to MAX. Terminator fixtures go AFTER the random ones: a later spec overwrites an earlier one (the first version of the "first area ends the list" fixture was overwritten and compared identical states).
- **A mutant that makes the native loop for ever is not a catch.** `routest` reports "TI routine did not return" (exit 1), which fails the gate. Use a mutant that terminates: a compare against the wrong byte of the area, a step by the wrong register.
- **A speed figure from an earlier session did not reproduce.** Round (q)'s ROM measured 111.7% then and 111.2% today with the same command (`cspeed.py --frames 1500 --seeds 1,2,3,4,5,6 --stable-rng`), the Coleco ticks and the tool unchanged, cause unknown. Measure the old and the new cart side by side in one sitting (`cspeed.py --bin build_X/TIMEPILOT_8.bin` reads the labels from that folder; `passdist.py` takes `BUILD=build_X`); never subtract today's figure from a number in the notes.
- **Rule out what the numbers rule out.** `fartargets.py 3500 1500 3500`: 0.16 FARCALLs a tick, 84 cycles: bank-crossing plumbing (and so "crossing-aware placement") is not where the time goes in this game, even though a kill's busy half has five crossings.

## Time Pilot: a boss that slowed one stage, a flag that sent every call down the slow loop, and a gate that was a lottery (2026-12-08, round (t))

- **"The bosses slow the game more in 1940 than in 1910" was a measurement, not a feeling.** Count frames a tick with the boss on and off, the TI beside the Coleco (`tools/bossslow.py STAGE SEED TICKS`; `cspeed.py` and `tickwin.py` start in a stage with nine ships through `TP_STAGE=N`): 1940's boss-on ticks took 1.43 frames and 11-12% of them three or more; 1910 and 1970 were below the Coleco. Then count which labels run inside the heavy calls of the suspect routine (`b89ecount.py`) and *why a fast path declined* (`bxdecline.py`: evaluate each decline condition in the order the code takes them and print the object and its flags). **Every one of 1,276 entries of the closed-form tile loop declined on one object flag, `(IY+13)` bit 4, which 1910's and 1970's boss lack**; the fast path had been written and gated against states without it. A fast path with a decline list needs its decline *rate* in the play states of every stage, not just that it is exact when taken.
- **Support the flag; do not accept the slow loop's cost.** The flag's effect was sounds asked for in tile order (a tile outside the window asks for 8 and 9, a tile inside for the object's numbers). The closed form draws the same bytes, builds a one-bit-a-tile mask (a sentinel above the last tile, both passes = the run moved up four) and then walks it, calling the translated request only when a number is not already playing (`$8673`'s own test, so a skipped request is one the Z80's call would end at once). The exact reduction that paid most: **when every number of one kind of tile is playing, the following tiles of the same kind ask for the same numbers and find them playing, because nothing between them can start or end a sound (a request polls and may change an area, so after one the next tile asks again).** The tile loop's own cycles fell 24.3k -> 10.1k with the mask, then the heavy calls' mean 35.3k -> 25.1k -> less with the skip; over-line halves in the stage fell 452 / 365 / 187 -> 181 / 172 / 98 and `cspeed` there 109.0% -> 114.2%.
- **What is left is the original's own work.** `callprof.py` on the 163 calls above 30k cycles: three to four genuine sound restarts a call (`N_0295` 15k, `N_PLAYIT` 9k, `N_035F` 7k, `$8673` 4k, bank plumbing 6k): a boss straddling the window asks for 8/9 and its own pair, which share two areas, so every switch restarts both on the Coleco too. Do not skip those; an exact skip needs the proof above.
- **A hand-written region that grows past the largest free hot block must be split into two regions**, not trimmed (`ann.ASM_REGIONS` with two entries, both in `HOT_ROUTINES`; `@BR`/`@JMP` between them; the second start needs its own `ZB<addr>` label or `check_cold_consistency` reports "chunk B7CF (hot): 1 instructions disagree"). The unmodified-looking build line is `RR_MAXCOLD=26 RR_MAXBANKS=32`; without it the build reports "nothing fits".
- **A page-randomizing fixture found an assumption the earlier fixture never reached.** The closed form's `$70DB` is `R3 AND $FFE0` (exact for a 32-aligned page, all the game uses); a random page word met it only once the new path stopped declining. Say the assumption in the fixture (force the page's low byte to 0) instead of hiding it, and name it in the doc.
- **A gate that places the player at random is a lottery when the target's window is small.** `bossdeath.py` hit on the older carts with seed 99 and missed on the new one (558 tries; seeds 2 and 3 missed, seed 1 hit on both). The exact hit logic is covered by the grid sweeps (`boss-hit-stage*`); give the lottery gate a seed argument and fix it, rather than reading a miss as a regression. To run it for an older cart, run from a copy of the project whose `build/` is that cart: `bossdeath.py` reads `build/labels.json`, so an older ROM given on the command line fails with "0 tries".
- **Do not kill every `python3.9` process to stop one run.** A mass `taskkill` was refused (rightly: other runs and the user's tools may be among them); let a scoped run finish or stop its own PIDs.


## Time Pilot: a finale loop inside a game state, and a check that passed on a stale table (2026-12-08, round (u))

The user asked for the arcade's boss death: the boss and every object explode on screen before the time warp, where the cartridge wipes all 25 sprite entries at once (`$8CDC`, loop `$8CFB`) and starts the warp. `ann._finale_patch` is a cold inline PATCH at `$8CDC` (PACE only): the live enemy slots get the original's explosion state (bit 6 of (IX+9), count (IX+7); the stepper `$9D3A` picks the picture by the count), the boss's burst is five of the free slots beside slot 7 (the 1940 sub-boss's explosion, position from `$BA6A`/`$BA5E`), then 20 passes of the main loop's half.

- **Write such a loop as the main loop's own half, in its order, including both page swaps.** The game keeps two name-table pages and two sprite-attribute pages (`$9181`, `$9192`); `N_9228` writes the BACK sprite page and the swap shows it. The first loop (`$8F09` wait, `$8576` sound, `$A7E6` strip, `$9228`, `$9D3A`) counted the explosions down in RAM and displayed nothing new. List what the real loop calls between two frame waits and copy every presentation call.
- **A check on "a picture is present" passes on stale state.** The sprite table still held an explosion pattern from the kill. `finale.py` requires the table to change >= 10 times between the clear and the warp, and exits 0 under `--control` (PACE = 0) only when its checks fail. Read a contact sheet too: the failure was visible in one frame (a frozen blimp, three dots).
- **Force the event in the state a player reaches it in.** A kill forced while `$71D4` (the boss's own sprite entry) is `$BF` happens with the boss off the field; the stage still clears, so a loose check passes. Force while it is on the screen, and with `--busy` only while two or more enemy slots are live, so the finale has others to blow up.
- **A tail-jump target has no call entry.** `ZCALL 0x85C7` failed at assembly (`Unknown symbol: C85C7`): the translator keeps `C` entries only for call targets. Inline the routine's body (here: two RAM bytes and two `$8673` calls) or call its caller.
- **A cold patch of 330 bytes cost no hot byte:** the cart kept 32 banks / 23 cold, and `cspeed.py` old cart against new was equal tick for tick (stage 1 8,556 and stage 2 8,562 TI ticks in 1500 frames, 6 seeds).
- **The arcade reference was not capturable.** yt-dlp (even 2025.10.14 with `--extractor-args youtube:player_client=android_vr`) lists formats but every stream URL answers 403 without a PO token; only the storyboards download (`sb0`, 320 x 180, a frame every 9.7 s). Say so and ask for a file instead of guessing timings.


## Time Pilot: the ceiling of a speed candidate is a counterfactual, not a share of the cycles (2026-12-09, round (v))

When every call is flat and tuned, "which routine next?" needs the answer to "what does the whole run gain if this one costs nothing?". `tools/whatif.py TICKS SEED` (Time Pilot) charges every cycle of each half of the main loop to the routine it ran in (per-PC counter, the vblank service included, the frame waits left out) and counts, for each routine and a saving f of its cycles, how many halves of the run would drop under the over-the-line figure (100,100 cycles: one tick a half over). `DUMP=`/`FROM=` keep and re-read the halves, so the second question costs a second, not an eight-minute run.

- **The total is bounded by the cap.** A pass takes four ticks when both halves fit, so the over-line halves (129 in about 10,330 ticks over three seeds: 1.25%) are all that is left to win; say so before ranking anything. A "111% of the original" figure is not a ceiling; the game's own pass rate is.
- **A share of the cycles ranks wrongly.** The scenery ladder (10.5% of the half cycles) frees 70 of 129 halves, the sound group (15%) frees 123, `N_0295` (1.3%) frees 38 and the bank-crossing plumbing (0.8%) 14: the heavy halves are the ones where a routine runs several times, so the ceiling is about three times its share. And the excess of a call inside an over-line half (`passspike.py`) overstates the gain of a call that is heavy because it did a kill (not a thing a faster call removes).
- **The ceiling is also an answer for the stop rule.** With the data, "implemented, rejected with measured evidence, or ruled out by a budget proof" becomes a table: here every candidate is 0.14-0.9% of the ticks (the whole sound engine at half cost 0.88%), each a rewrite of a native that has 20+ gates.
- Run it from the project root; `BUILD=dir` for a saved copy of `build/`. On Git Bash an environment variable holding a `/cygdrive/...` path is rewritten like an argument (`DUMP=` failed with a `C:/Program Files/Git/...` path): use a relative file name.


## Time Pilot: a deferred recomputation, and a group ceiling that does not add up (2026-12-09, round (w))

Round (v)'s ceiling was an average over stages; split by stage (`TP_STAGE=1..3` in `whatif.py`) it showed one stage carrying the loss (stage 2: 6.6% of ticks over the line, the others 1.4%), and the heavy call there (the 1940 boss draw, 60k cycles, 43k of it sound starts) named the candidate.

- **Defer a recomputation that has one reader.** `N_0295` rebuilds the channel table from the areas alone (it never reads the old table), so the table after the last of a run of starts equals the table of the final area state. Name every reader by symbol and by literal address (`$7022`/`>A022`: the translated code only writes it at init, `PSREAL` reads it), set a flag word for the span (`NSDEF`, in the loop's entry and cleared at its end), let the start mark `NSDRT` instead, and flush at the span's end and at the top of each reader. The flush must keep the registers the span's caller needs (`N_SFLUSH` saves R1-R4, R8, R11; `N_0295` restores R5). The exit state `N_0295` leaves (R1 = 0, R2 = 4, Z) is not part of a `$8673` start's contract, which keeps every register.
- **Test the other entry, not just the span.** `routest.py B729 --pace` compares the table at the routine's exit and catches a dropped end flush (`--rom-mutate` of the `BXEND` jump: 101 of 250 samples). The engine running in the middle (a vblank's PLAY_SONGS) never happens in a routine harness: `tools/deferpsr.py` loads captured states into the TI side, runs the starts three ways (per start, deferred + PSREAL, deferred + N_SFLUSH) and compares RAM, R1-R14 and chip writes; five mutants (a flush that never runs, a flush that does nothing, one that loses a register, a start that forgets the mark, a defer outside the span) each must be rejected, and it fails as blind when the deferred table differed from the per-start one in too few states. The reference leg needs its own check (`always-defer` changes both legs the same way and is only caught there).
- **Harness details that cost a run each.** `call()` helpers that preset R11 make a before/after R11 compare meaningless (compare R1-R14 less R11); `BLWP` leaves its saved WP/PC/status in the callee's workspace (`SNDEWS` R13-R15): dead state, leave it out of the RAM compare; the dead stack below the entry SP differs by the flush's own frame.
- **A group ceiling is not additive.** The whole sound-start machinery free freed 494 of 807 over-line halves, one member's cut by 75% (`N_0295`, 14 of 303 free in seed 1) freed about ten: +0.52% of stage-2 ticks over nine seeds, 0.9 standard errors, the size the single routine's ceiling predicted. Use the routine's own row, and run nine seeds, not three: three seeds moved +0.6 points, the nine +0.5% with a mean 0.9 standard errors from zero.
- **A trajectory-keyed gate fails on speed alone.** `finale-stage4` seed 1 passed on the old cart and died with its nine ships on the new one (the carts agree to frame 6746); the other seeds (2, 3) pass on both. Run the other cart through the same seeds first, then re-seed and record it. The same sweep with the kill made by the player's bullet (`finale.py --natural`) found the old cart's finale showing an empty sky in 3 of the 6 runs that cleared the stage (and one picture only in 2 more): a gate that forces its event (`$FF` every frame) proves that route only.

## Time Pilot: a sprite list that ended at its first entry, and a gate that read the dice (2026-12-09, round (x))

- **`$D0` is data in the original and a terminator in the VDP.** The game keeps its player's sprite records in a fixed block (five records at `($711A)`: the ship, then
  the quarters of his explosion) that the sprite-list builder copies first. An exploding or dead player has y = `$D0` in the first one, and the VDP stops reading the
  sprite attribute table there: everything the PACE-only finale drew after it (boss explosions, the stage's own sprites) was never shown. The cartridge has the same
  byte; it does nothing after a stage clear that depends on it. A symptom of "the sprite table never changes" on one trajectory and not another is a list ended early:
  read the VRAM table (`D0902000 ...` at entry 0) and the records the builder copies, not only the shadow or a count of changes.
- **Hide, do not end.** The fix rewrites each of the five records with y = `$D0` to `$BF` (hidden) before the finale frames (`ann._finale_patch` step 1b, PACE only,
  ~40 bytes of an existing cold patch). Anything a PACE-only scene draws after the original's own sprite builder must first remove every `$D0` the original left in the
  records it copies, not only its own entries.
- **A state a test never forces is a state the test never covers.** The forced kill (`$70BC` = `$FF` every frame) happens while the player is alive; the failing
  state needs the player dying in the same frames. `finale.py --player-dead` writes the `$D0` at the clear (the state, not the cause) and the mutation gate
  (`--rom-mutate=0200D000902F3000:0200D100902F3000 --expect-fail`, the fix's compare constant changed) must FAIL on it; the old cart fails it too. Natural-kill gates (`--natural`)
  keep the kill by the bullet in the suite, with the seeds that clear the stage on this cart.
- **A scene's follow-on event needs the player alive.** `$877D` (the next stage's start) is reached after the warp only when the player does not pay a ship there: a player
  dying as the boss dies loses that ship after the warp (`$8B9D`/`$8BA5`, the original's rule) and on his last ship the game ends. The gate failed with "next stage at
  None" on stage 2 seed 1 for that reason (ships 1 -> 0 at +325), and passed with the ships held: give the player a spare ship at the clear.
- **Seeds are per cart.** Stage 4 seeds 1 and 2 cleared the stage on the old cart and no longer clear in a run on this one (a different trajectory). A natural gate lists the seeds
  that clear, and re-seeds when a speed change moves them; it is not loosened.
- **Half-balancing, bounded before building.** With a half's cost `max(2, ceil(h/50050))` ticks, free rebalancing between the two halves of a pass would give 2.6-3.0% of
  stage 2's ticks, moving half 0's strip work to half 1 (static) 0.31-0.35%, a free per-pass split of the strip 1.6-1.7%. The loop reads no cycle clock (the TMS9901 timer
  was not evaluated) and the strip is coupled to the page swap, so only the static variant is buildable without new machinery, and it is the smallest. Compute the
  bound from the per-half dumps (`whatif.py DUMP=`) before moving work between halves.

## Time Pilot: splitting work between the halves of a pass (2026-12-09, round (y))

- **Name the half; do not infer it.** The scenery strip's first piece should land in the lighter half of a pass (1940's half 0 carries the mover). Choosing the piece's size from
  `FRAMEC` since the half began looked like the same thing and lost (over-line halves 301/313/186 -> 456/472/260): at the call the difference was 0 or 1 in 387 calls and 9 or more
  in 213 (the strip is also called from loops outside the pass). Two PACE-only PATCHes at the half starts (`CLR`/`SETO` into `NSHF`, then the original call) made it exact.
- **A rule that wins one stage can lose another.** The same split on stage 1 (halves 68.6k / 68.6k, balanced) made them 59.9k / 76.9k and cost 0.83% of its ticks; stage 3 was flat.
  Run the stage dumps (`TP_STAGE=1,2,3`, `whatif.py DUMP=`) for every candidate and gate the rule on the stage it helps (`($70B6)` = 2).
- **Bound the policy offline before building it.** From the per-half dumps, `balance8.py` replays each pass with the strip's cycles moved by a policy (`max(2, ceil(h/50050))` ticks a half):
  always half 1 +0.31% of stage 2, always half 0 -2.43%, the longer-half feedback +0.05% or -1.34% by tie rule. The kept variant measured +0.28%: the static rule is the whole prize.
- **A gate on a pause point must count what the engine counts.** The first piece "draws no rows in half 0"; the engine passes cached rows without a draw and pauses at the first row it must
  draw, so the pause row is not zero rows in (84 of 227 had 1-3 cached rows) and a cycle bound (3,500; a real set-up cost 7,088) was a guess. Hook the draw label (`N7RA`) and count between entry
  and exit; `--rom-mutate` of the stage compare (`CI R0,>0200` -> `>0300`) must make every half-0 piece draw four rows, and `--expect-fail` makes the gate fail the build when it does not.
- **A nine-seed `cspeed` total moves with cold layout as much as with the change** (9F4E5BDB 49,377, this ROM 49,562, F1E0402D 49,560 on the same trajectories): quote the `whatif` per-stage
  figure as the estimate and the total as a check of the sign.
- **A blank cyan Classic99 screen can be the file name.** `TIMEPILOT_8_5f73d6cd.bin` (a saved copy with a hash suffix) booted to a solid cyan screen three times in the review instance while the
  identical bytes as `TIMEPILOT_8.bin` booted to the title and played; `..._9f4e5bdb.bin` was fine. Classic99 reads the last letter before `.bin` (c, d, g = ROM-bank and GROM dumps in the
  TI naming convention). The gates load by path and cannot see it. Compare the same bytes under a neutral name before chasing a boot fault (the layout diff, the boot code and the payload
  table were the first suspects and all innocent), keep review copies' names ending in a digit or `b`/`e`/`f`..., and let the launcher stage the copy (`launch-classic99.ps1` does).


## Time Pilot: a fast path that read the wrong register, and a ledger with calibrated ceilings (2026-12-09, round (z))

- **Skipping the empty entries of a scan is the shape that still pays after a tuned engine.** `$A5A2` walks six bullet slots and most are `$BF` (empty); a PACE patch at `$A5AC` steps over the empty ones in three instructions a slot and rejoins the original at the first live bullet (`ann._a5ac_patch`, cold PATCH: no runtime bytes). -945 cycles a half in every stage; stage 2 12,989 -> 12,951 ticks (-0.29%), over-line halves 762 -> 727; stage 3 -0.07%; stage 1 flat. The registers the Z80 leaves at the end (A = `$BF`, DE = 7, B = 0, IX advanced) are loaded by the patch; `routest.py --ignore A` still checks R1's low byte.
- **A patch that never runs passes every equality gate when its fall-back is the original.** The first version compared R0 after `MOV @PACE,R0` (`>0001`): `MOVB @>3000(R5),R0` leaves `>BF01`, `CI R0,>BF00` never matches, every call takes the fall-back plus six wasted instructions (stage 2 13,018 ticks, +0.22% worse), and four equality gates PASSED. The mutation gate printed "0 of 100 samples differ", and a `pc_hooks` probe on the patch's first instruction fired 0 times in a fixture built to reach it. Rules: compare a word only in a register whose low byte you control (R1: A's low byte is 0); give every fast path a mutant that must change the result (`--rom-mutate FROM=TO`, `=` not `:`; both byte strings unique in the cart; `routest.py` does not compare DE when the caller reloads it, so mutate something the caller reads); "0 of N differ" from a mutant means the code under test did not run; time the patch's cycles a call before trusting its equality.
- **Calibrate a ceiling with the cheapest change you have made.** A cut of 1.2% of every half (945 cycles) bought 0.29% of stage 2's ticks and 0.00-0.07% of the stages whose halves are far under the line. A candidate whose whatif ceiling is 1% of the half cycles therefore buys about 0.25% in the weak stage and nothing elsewhere, whatever its "halves saved if free" column says (that column counts routines that cannot be made free).
- **A patch of about 70 bytes moved 24 cold banks to 26** (the broken first build stayed at 24): the hot-RAM search is not monotonic in bytes. Read the `banks (N cold)` line of every build; at the `RR_MAXCOLD` cap the next change must free bytes or raise it.
- **A nine-seed `cspeed` total is a sign check** (+0.15% here against +-0.4% of layout noise): quote the per-stage `whatif` figure.
- **Second patch of the round: count what the polls cost before reading a loop's share as its saving** (`tools/pollcost.py`: the translator's frame-service polls are 1.03% of every half, 700-800 cycles). The enemy spawn loop `$9BCF` is 3.2-3.4% of the half cycles by `whatif`, but its in-use slots cost a poll, a compare and a push/pop prologue, not the spawn work: the skip patch (`ann._9bdc_patch`) took 172-212 cycles a half (-0.06 to -0.09% of the ticks), a seventh of what the share suggested. A loop's share is the ceiling; the part a skip removes is what the loop does for the entries that do nothing. Attribute poll costs by the label of the code, not the nearest standalone label (an instruction on a label's own line hid `N_WRVRAM`'s poll under `N_POLLER`). A routine's gate on a fuzzed state can differ from the Z80 in a path the patch does not touch: run the same fixture with PACE off before suspecting the patch (5 of 200 here, identical samples with the fast path out), and let captured states carry that path.
- **A candidate's ceiling can be measured on the real halves, not argued: scale its cycles and recount the ticks.** `whatif`'s dumps keep every half's cycles by routine; scaling the named routines by (1 - f) and recounting `max(2, ceil(cycles / 50,050))` per half gives the ticks a cut of f would buy (Time Pilot stage 2, nine seeds of halves: sound engine 10% -> 0.42%, strip 0.54%, boss loop 0.20%, `$A5A2` 0.19%, mover 0.17%). It is the table to read before starting a rewrite. The same dumps give the return of a saving S taken from every half (1k: 0.2% of the ticks, 3k: 1.0%, 5k: 1.5%): superlinear, because a half only flips when the saving reaches the distance to the line.
- **Cycles are not ticks.** The FSL unroll cut 266 cycles a half (0.35%) and 0.03% of the ticks, inside the noise; the three changes of the round together cut 1.4k a half and bought about 0.4% of stage 2. A change of a few hundred cycles needs a `whatif` A/B on three stages before it is called a gain, and a cold bank count that moves by three (26 -> 23) after +34 hot bytes is layout, not a gain.
- **A mutant of an incremental scan's stride runs off the list for ever** ("TI routine did not return", exit 1 is a failure of the gate, not a catch): mutate the offsets it reads or the constants of a branch instead, and check the mutant terminates before wiring it into `verify.py`.
- **Exclusive cycles by label need code labels only** (`tools/labprof.py`): a data label (`FSA1`) between routines swallowed a fifth of the cycles of the code after it in the first version; filter the label set to those defined on an instruction line of the sources.
- **Rank the slow halves by what they have MORE of, not by the share of all the cycles** (`tools/overmix.py`: the mean cycles of each routine in the halves over the line against the same routine in the others, as a share of the excess). Time Pilot's 1940 stage was ranked for a week by share and by a per-routine counterfactual ceiling, each song-start routine was "under 0.3% of the ticks", and the table said no change was worth more than 0.4%. The excess ranking put the song starts at 53% of what makes a half slow (14% of the cycles of all halves), `startcount.py` showed the cause (a boss walk making 8 starts in 40% of the slow halves), and removing the plumbing around those starts (a far call into a cold bank for a two-instruction routine, a patch that repeated the test, a register save for registers the walk does not use, the same slot test made twice) took 1.07% of the stage's ticks. A group's counterfactual ceiling is the sum of correlated costs in the same halves; a routine's share of the average hides a cost that is concentrated in the slow ones.
- **A far call into a cold bank for a routine that is `ld b,n / rst $10 / ret` is a plain call in the native caller.** Read the translated callee before keeping the `@CALL`: the plumbing (FARCALL 526 cycles, CALLSV about 460 each) was larger than the work. A native that replaces such a call must keep what the callee did (its register contract: here B = the last number, every register kept) only where the caller reads it; list the caller's live registers from its own frame and loads, and give the mutation gate patterns built from the build's equates so they survive a layout change.
- **A poll's flags are not a return value.** `TB 2 / JEQ / BLWP @NMIV` returns EQ when no interrupt was pending and whatever the RTWP restores otherwise; a caller that wants "was a vblank served" sets a register from it (`SETO R0` in the serviced branch, `CLR R0` in the other, then `MOV R0,R0`) and tests that. Facts established before the poll (a slot test) hold after it only if none was served.
- **A mutant that survives a gate with `0 of N differ` is a guard or dead code, say which.** The `CLR R1` that keeps a low byte 0 had none of the callees able to dirty it; it stayed as a guard with no gate and a comment, not as a gate that cannot fail. The random-play finale gates moved again (a seed that cleared the boss on one cart does not on the next): put the other cart through the same seed, then re-seed and say so.

## Time Pilot: a start that is a constant, and the hot bytes it costs (2026-12-09, round (z), fifth change)

- **When a routine's input is a ROM constant, generate its straight-line form from the ROM.** The game has one song table (`($7020)` = `$8056` in every stage) and the shot and the boss walk start a handful of songs from it. What the note loader writes into a song's area (status, data pointer, the note bytes its length cases leave) is a function of the ROM only, so `ann._song_start_image` reads it out of the cartridge file with the loader's own rules and `ann._song_image_lines` emits the stores (`CLR @a` for a zero word, `LI R0 / MOV R0,@a`, byte moves with R0 reused, the status byte last). The shot's two starts went 7,202 -> 1,290 cycles (one `SNDEND` for both), the walk's request 1,946 -> 729. Keep the guard (`CI R0,>5680` on the table pointer) and the original path behind it, and leave the bytes the loader leaves alone (08: +6, +9; 09: +6; `$22`: +9; `$23`: +6) so the area equals the original's byte for byte. A generator for repetitive blocks (`tools/gen_walkstart.py`, markers `* BEGIN/END GENERATED` in the region file, `--check` as a gate) keeps the four numbers from drifting; two things it must not do: reuse a label another region file has (`BXWD` existed: "Duplicate symbol" plus a cascade of "Out of range"), or leave a short jump across blocks (`@BR`).
- **A mutant built from the same word on both sides is a no-op, and a fixture that never selects the path hides the others.** The dispatch mutant `02822300<jeq>=02822300<jeq>` differed in 0 of 250 samples because both sides were the same read of the listing; moving the displacement by the distance between the two blocks (`LSTW()` in `verify.py` reads a jump's machine word from the build's listing) made 25 of 250 differ. Four more constants differed in 0 of 250 because the shared fixture draws the object kind at random and kind 2 (the `$22`/`$23` numbers) was rare: add a fixture that forces it (`B4K2`: `(ix+8) = 2`, `$22` playing 60%, `$23` 30%) and give the clean cart the same fixture with `--cover` on the callees.
- **Hot bytes you add displace the marginal chunk, and the marginal chunk may be a per-pass far call.** The generated blocks are about 620 hot bytes. The same code, built next, was worse in two of three stages (mean half +1%): `FARCALL` +562 and `CALLSV` +375 cycles a half. `fartargets.py` (now `BUILD=`) showed `CB89E`, the head of the boss drawer called twice a pass, at 0.396 far calls a tick where it had 0. The heat ranking charges a chunk its own cycles a byte, not the plumbing (526 + 410) a cold copy costs a call, and a chunk that mostly returns after one bit test has a low heat, so it is the first to go when hot room shrinks. `ann.HOT_RANGES` (build.py removes the addresses from the cold set; the range must be one chunk, else `check_cold_consistency` fails) took it back: -0.14% / -1.66% / -0.13% of the ticks (stages 1-3) against 83500CBC, where the same code with the chunk cold was -0.09% / -1.26% / -0.01%. After any native that adds hot bytes, run `fartargets.py` on the old and the new build over the same ticks and look for a target that was not there.
- **The margin search was too coarse for this.** The hot-room margin stepped by 128: 2304 failed ("cold code does not fit", the 26-bank cap), 2432 fit with 24 banks and 128 fewer hot bytes. It is 32-byte steps from 2048 to 2560 now (`RR_MARGINS=a,b,c` limits a trial). It did not move `CB89E` by itself (margin 2336 kept it cold: the generated blocks are hot-region code, not ranked chunks), so the layout trials that mattered were: refreshed heat (-0.03% / -1.17% / +0.08%), old heat (-0.09% / -1.26% / -0.01%), old heat + finer margin (-0.11% / -1.28% / -0.02%), old heat + `HOT_RANGES` (-0.14% / -1.66% / -0.13%). The simulation of the walk specialization (`sim_walk.py`, 0.3-0.58% of stage 2's ticks) under-predicted, because it could not see the layout; measure the real build, and put the far-call table beside the ticks.


## Time Pilot: a table of objects in registers (2026-12-09 (aa))

- **Look for the loops whose per-element work is memory traffic.** `$A535` (6 bullets, 4 passes) read and wrote x, y, dx, dy in expansion RAM on every pass: 37 words, 7 memory operands. The objects are independent, so each live one goes through all its passes with x - 1, y - $40, dx, dy in registers (the checks become `x - 1 <u $BD` and `y - $40 <u $B8`, one word `CI` each) and is stored once: 2,250 -> 1,658 cycles a call. The scan `$A529` (the translation) became the same shape in one pass, 1,600 -> 778. Ticks -0.28 / -0.63 / -0.25% over three stages from two natives.
- **Only what the registers leave depends on the order of the original.** Work out which event is the last in pass order (pass by pass, object by object) for each register: D/E come from the last executing object of the last pass in which one executed (a survivor and an object that died in that pass are both in it: count passes LEFT at the event, 1 for both; the first version counted a survivor as 0 and the first gate run caught it), A from one object's last pass. Keep them in scratch words, update when `left <= best` (the later object wins a tie).
- **Fixtures.** Real states hit the common mix; `--rand` with a per-byte percentage (`ADDR:LEN:MAX:PCT@VAL`) builds the others: x anywhere, dx / dy small with a share of negatives so that some objects live through every pass, 15% of the slots unused, and a variant with 90% unused so that about half the samples have no live object at all (a mutant that restores D/E when none is live printed "0 of 400 differ" on real play: there is always a bullet).
- **R12 and the scratchpad.** R12 (CRU base, 0 in the game) can hold a constant inside a native that polls nothing, if every way out clears it; two free scratchpad words (`>8396`, `>8398`) hold hot scratch; expansion-RAM words are 8 cycles dearer an access.
- **The shared segment's cost is measured, not assumed.** The natives added 44 and 124 bytes (x26 banks); a 128-byte probe on top still built (25 cold banks, the margin search lands differently).
- **What did not pay or is not exact:** unrolling an idle-object scan on absolute addresses needs a stub per hit (+290 / +430 bytes for `N_BDS` / `N_9D3A`, -0.14% / -0.08% at a 50% cut); skipping `N_AC78`'s score redraw needs the strip row cache and `VGEN` to prove the cells still hold it; the strip ladder `SPAD` is open on one question only a live emulator can answer (does a word store to `>8C00` write both bytes on Classic99 and a console?): the project's model says one.

## Time Pilot: a stage the original never had (2026-12-10, round (ab), A.D. 2001 the UFO stage)

Authoring a new level into a translated cart (the Z80 ROM has four eras; the arcade has a fifth): see `Decompiled/TimePilot/DESIGN.md` round (ab) and `UFO_REFERENCE.md`. What generalizes:

- **Make the new stage an existing stage plus a flag, not a new stage number.** The stage byte is read at 16 places (tables, handlers, the boss draw) and the Z80 has no row for a fifth. The stage stays 4 for all logic; a byte of the player structure that nothing reads (`(IX+$0F)`: the structure is cleared at the game start, so a stale flag cannot survive a new game) says "the UFO stage", a TI-only variable (`UFOF`) says it for the stage being played, and a hook where the stage's start is done (`$884B`, display still off) uploads the new art over the old. The progression is two patches at the one place the stage counter increments (`$BED7`: stage 4 with the flag clear -> set the flag, keep 4; flag set -> clear it and let the original's `inc a / cp 5` wrap). The 838 page gets the same flag.
- **Art, code and data of a few KB go in the data bank, entered from RAM.** The strip's data bank (bank 31: header + doubled rows) had 5.3 KB free; the hot RAM and the cold banks have none. `FARCALL` selects the callee bank and then **fetches its next instruction (`BL *R0`) from that bank**; a data bank has no shared segment, so it executed strip rows as code (the run looped in `WSH2`, the shadow-copy loop, after eating a few hundred words of data). The entry is a FARCALL to **bank 0** with a RAM routine as the target (`UFOGO: CLR @DBNK / B @UFOUP`, in the runtime's RAM block, 8 bytes of RAM, not x26), and the block's last instruction is `B @stub` where the stub is a `CLR @>6000` placed in the data bank on the address of a `B *R11` that the shared segment already has: the select makes the next fetch come from bank 0's copy of that return. `build.py` writes both into the bank and `ufocheck.py` runs it.
- **`MAP0` folds every Z80 RAM address (`$2000-$7FFF`) into 1 KB.** Data the translated code reads through a pointer (the era card: `HL` -> `rst $20` writes 8 bytes) cannot live in a TI-only variable at `$7404`; it read `$7004` (zeros) and the card was blank while every VRAM-art check passed. Put it in the cart ROM's own padding (Z80 `$BFF0`, TI `>EFF0`: `MAP0` adds the cart offset for `>=$8000`; `build.py` asserts the 9 bytes are zero in the image). **A screenshot found this, not the gate**: the gate read the VRAM blocks only; it now reads the name table's card row.
- **A PATCH needs a register it may index with.** `MOVB @>300F(R0),R0` does not assemble (R0 is never an index register): build the pointer in R15. The Z80 pointer `($70CE)` is a little-endian word in RAM (`MOVB @>A0CE,R15 / SWPB R15 / MOVB @>A0CF,R15`).
- **Queued VDP writes must be flushed before raw port writes.** With PACE the loader's pictures are in the VDP queue; the art written straight to the port first would be overwritten when the queue drains. `BL @VSYNC` (QFALL) first.
- **A new look is a generated stream.** `tools/gen_ufo.py` makes the art (saucer headings with a turning rim notch so the 16 patterns differ, a mirrored boss in the 8 boss tile sets, the clouds recoloured from a VRAM dump of the originals, the colour table), the loader's code and one stream of `[address|$4000][count][bytes]` records (1,726 bytes), has its own `--check` (record sizes, the uniqueness of the headings, the colour groups) and a `--preview` PNG: look at it before the cart exists.
- **Gates for a stage the original has no oracle for:** the TI's own behaviour as the oracle (`ufocheck.py`: the start state in VRAM, flag and card against the generator; the two boss clears, 1985 -> UFO -> 1910 with the loop and level one more; the same start without the flag is the old stage), a `--control` (PACE = 0 must fail it), and three mutations (an art byte in the data bank, the card's address, the progression's compare).
- **Backslashes in a Bash heredoc.** A patch script written with `<<'EOF'` still lost `\n` -> a real newline and `\b` -> a backspace inside a regex and a string of `build.py`: the build died with a SyntaxError (and one file carried a literal 0x08). Write the script with the Write tool or use `chr(10)`; grep for `\x08` after a scripted edit.

## Time Pilot: a colour that one patch missed, a hum, and a gate that took the better channel (2026-12-10, round (ac))

The user's first play of the UFO stage found four faults (`Decompiled/TimePilot/DESIGN.md` round (ac)). What generalizes:

- **A patch on an original instruction is dead on every path where a native inlined that routine.** The spawn patch (`$9CA4`, cyan) never ran for a saucer that scrolled off and came back: the mover native `N_BCDE` copies `$9C9A`'s whole picture code, the stage record's colour included. Before forcing a field, list every writer: grep the original for the stores and grep the natives for the same read (here `@>3003(R5)` of the stage record). The cost was a user report of two colours of saucer.
- **A start-state gate sees only what has happened by its frame.** The start check read the enemy records at frame 1000, before any saucer had wrapped. The colour gate plays 3,600 frames of seeded random input and checks every enemy sprite and record of the kind (`ufocheck.py --part=colour`); it must fail on the old ROM (58 of 875 sightings), on PACE = 0, and on a mutant of the new constant.
- **A patch no gate can see is dead weight: remove it.** The stage loader's colour read (`$93BE`) was patched, and the mutant passed every gate: `UFOUP`'s stream rewrites those records at the stage start and each spawn rewrites the colour again. Say so and delete it, rather than keeping a patch whose absence nothing notices.
- **A gate that takes the better of two voices passes a broken voice.** The hum has two sweeping tones; the first sound gate required "some channel sweeps up and down", and the mutant that disabled voice 1 passed because voice 2 alone satisfied it. Check each channel, and give each voice its own mutation.
- **Sound: the owner table, not the status bits, says which area is which voice, and the chip, not the area, says what is heard.** `$7022-$7029` holds the owner (noise, tones 0, 1, 2; `$024C` free). `PSREAL` resends a channel only when its owner is the area. The first drone wrote the right bytes into the wrong areas (it silenced the tone and swept the noise): the area dump changed every frame and the chip got nothing. Log the PSG writes per frame (`ufocheck.py`'s `psg_frames`), keep a note's duration byte non-zero so the loop never restarts it over your values, and turn an area into another voice by changing its status once and calling the channel-table rebuild (`N_0295`).
- **One colour a size in graphics mode 1.** A group of 8 characters has one colour; the strip's four scroll tables are the same picture shifted, so a cloud's pieces land in different groups in different tables. Give each size of scenery its own groups and the same colour in all tables (big rocks groups 3-9, small 0-2), and check it from the tables (`gen_ufo.py --check`, `rock_kinds()`), or the scene shows a patchwork that changes with the scroll step.
- **A patch on the every-tick path must be tiny, and the placement gate is the one that notices.** The hum's body (about 170 bytes) was first the patch at `$857E`; as one chunk its heat a byte was the UFO stage's alone, it went to a cold bank, and every stage paid a far jump a tick: stages 1 and 2 -0.09% and -0.26% (called layout noise) and `placecheck.py` 96.76% against 97.0%. Keep the every-tick part to a test and a call (`MOVB @UFOF,R0 / JEQ / ... / BL @FARCALL`), and the body in the data bank. Every byte of the shared segment is repeated in all cold banks (a second 8-byte trampoline was 208 bytes of bank room): route a second entry through the first with a register (`UFOUP`: R2 = 0 the art loader, else the hum). When the share is still a hair under its rule, measure the speed on the pre-change cart with the same seeds before touching the constant.
- **A random-play progress gate needs its ships topped up, and a lottery fails late.** `ufocheck.py --part=progress` reached the UFO stage with 2 ships and died there on 2026-12-10 (one clear in 60,000 frames, 2,300 s); it passed on the same cart once it topped the ships up to 3. A block of generated assembly gets a label check where it is generated (`gen_ufo.py --check`: every jump has a target; the negative control is the source without the label).
- **`MOVB` into a register leaves the old low byte, so a whole-word `CI` after it can never match** (round (z) said it; the white outline repeated it: the sprite table still showed colour 1). `CLR` the register first and read the result in the sprite attribute table, not the source.

## Time Pilot: a level that never changed the steering, and a cap that did not cap (2026-12-11, round (ad))

- **Hook the lookup, read the table, then choose the knob.** Every difficulty table of the Z80 game goes through one routine (`$B39B`: IX = the table, E = the row, HL = the column, A = the value). A hook on its entry and on its `ret`, logged per level over a few thousand frames of random play, listed every table that reads the level (`$B3F5` squad draw, `$B400` single-saucer cap, `$B422` shot gap, `$B437`, `$B43D`) and, more usefully, the one that does not (`$B419`, the chance to start and stop turning toward the player: rows 1 and 2 are the *state*, the column is the stage). "The easiest level is too aggressive" was that: the hardest stage's steering at every level. `aggr.py` in the scratchpad was 40 lines; no disassembly reading would have found it as fast.
- **A cap on one spawner is not a cap on the concurrency.** `$B400` bounds the single saucers (`$9C05`: spawn only while the count `$711C` is below it) and the squad spawner `$BB91` (every 165 calls, a leader through `$9C1D`, followers through `$9C9A`) adds `$70EC` to the count in one store with no test. A cap of 2 read "most alive 4". Patch the squad's size (`$BC11`, `LD E,A`) as well, and gate what each spawner can do alone: the one-frame jump of `$711C`, and the single spawns with the count held and the squad timer held high.
- **A statistic gate must count enough, sample the right thing, and be killed by each constant.** The steering duty (the fraction of steering saucers, `(IX+9)` bit 1, that are turning, bit 2) is a Markov chain per mover pass: stationary start / (start + stop). Sampling every 6 frames with the player firing the whole time gave 32 samples a level and the unchanged original read 0.69, 0.65, 0.80, 0.51; every frame, fire a quarter of the time, 230-330 samples: 0.60 and 0.58 for the original, 0.28-0.53 for the ramp. Thresholds sit between the measured values (0.45 / 0.46), each patch constant has a mutation that must fail (squad compare, the delta's address, the row test, the cap's slope), and PACE = 0 is the negative control.
- **Arithmetic per lookup in a hot native is paid every pass.** The first version computed `d = 5 - level` and two products in the mover each time a saucer asked: 15 instructions, UFO stage 8,129 ticks against 8,205. Two RAM words filled once at the stage start (`_ufo_start`'s UFO branch: `UFOD1`, `UFOD2`) made it four instructions: 8,203. Anything that depends on the level and the stage alone is a stage-start value.
- **The same code at two placements differs by 1.4%, and the proxy can point the wrong way.** Margin 2688 (23 cold banks, 96.77% of the TI heat hot) measured stage 1 / stage 2 / UFO at 8,626 / 8,567 / 8,203; margins 2592-2656 (26 banks, 96.87%) 8,588 / 8,566 / 8,088. `placecheck.py` follows the share, the ticks did not: keep the cart that measures better and put the numbers beside the lowered constant. `cspeed.py` takes `TP_LEVEL=N` (the level byte on both machines) so a before/after is not a gentler stage against a harder one.

## Time Pilot: a frame that touched its first digit, and a pattern set that reloads (2026-12-11, round (ae))

The user, with a screenshot of the era card (`1910`): "this year box doesn't have good spacing to the left of the first number ... could you widen that box to the left, acknowledging it would require new characters, to make it present cleaner?"

- **Measure the gap in pixels before drawing anything.** The card is six cells: a left border, four digits, a right border. The original's left border keeps its lines at the right edge of its cell (outer lines at columns 4-5, inner line at column 7) and a TI font digit starts at its cell's first column, so the first digit had 0-1 blank pixels against the frame (`9`: 0; `1`: 1) and the last had 3, plus the right border's own blank columns. An extra whole cell on the left would have made it 8+ pixels against 3; the fix is to move the three left-hand characters (`$20` top-left corner, `$23` left side, `$25` bottom-left corner) **three pixels left inside their own cell** (lines at columns 1-2 and 4) and let the top and bottom lines run on to the cell's right edge: three blank pixels on both sides (4 for a leading `1`), box three pixels wider on the left, same six cells, nothing else on the screen moves. `gen_ufo.CARD_GLYPHS`; `gen_ufo.py --check` derives each row from the ROM's own glyph (shifted by 3, plus the edge run only on rows that join a line) so the shapes cannot drift from the original's rounded corner.
- **Every stage, PACE only, display off.** The hook is `$884B` (the stage start, the instruction after the loader), where the UFO stage already loaded its art. The loader became two-phase: `UFOLD` always runs the card stream (`UFOC`: three segments of `[addr|$4000][8][bytes]`), then at the stream's zero word compares R15 with `UFOD`: the UFO stage goes on to its own stream, every other stage leaves (`UFOX`, the existing return). The patch lost one `JEQ` target (`=ORIG` -> `=CG`); the hot cost is nothing, the card's 36 bytes sit in the data bank.
- **A pattern set that the game reloads is not "written once".** The first look at the result found the redrawn glyphs wrong in 41 of 1,500 sampled frames of random play. Splitting the samples by the VDP's blank bit showed all 180 sampled wrong frames were with the display blanked: a death reloads the stage's pattern set (the ROM's glyphs), and the stage-start hook writes the card's again before the display comes on. **When a TI-only change rewrites something the original reloads, find every reload and prove the visible frames, not the stored bytes**: `ufocheck.py --part=card` samples every frame of 9,000 frames from the 1910 start (8,898 checked; 0 wrong with the display on, 216 blanked, 2 ships lost), and the progress run now checks the glyphs on 1910, the UFO stage and 1910 after it.
- **Gates (7 new/changed):** `ufo-start` and `ufo-start-control` (PACE 0: the ROM's own glyphs, the checks must fail), `ufo-start-glyph-mutation` (restore the old glyph bytes in the data bank), `ufo-start-glyph-path-mutation` (the 1985 start's `JEQ =CG` sent to `=ORIG`: only the non-UFO half fails), `ufo-card`, `ufo-card-control`, `ufo-card-mutation`. A screenshot beside the old one (4x crop of rows 15-17) is how the look was judged.
- **Process slips that cost time (all repeats):** a bash heredoc collapsed `\\x00`, `\\'` and a `C:\...` path inside patch scripts (use the Write tool); a blanket `Stop-Process` on every `python3.9` was refused: the orphaned gate processes of a killed runner are found by start time and dead parent and stopped by PID. See `default-playbook.md` §10-§11 for the distilled rules.


## Time Pilot: a return-address hook that fired in another bank, and trajectories that a placement moved (2026-12-14, full suite on ROM 67A1B37E)

The full suite on the card build (327 checks) failed four: `strip`, `strip-stale`, `finale-natural-stage2` and `finale-natural-stage4`. None was a game fault, and finding that out took three comparisons, each of which is the procedure for the next such failure:

- **Compare the same code at another layout before believing a failure that arrived with a placement change.** `stripcheck.py` failed on the 23-cold-bank build (67A1B37E, and its predecessor 53D52EF0 of the difficulty ramp) and passed on the pre-ramp 2584C456, on two intermediate ramp builds, and on a 26-bank build of the very same code (332560A7) with identical call and row counts. So the cause was neither the ramp nor the card: the placement.
- **A hook on a return address is a bare-PC hook, and it fires in every bank's code at that address.** The gate hooks the caller's return address to check the strip when the native comes back. The failing call was a late second piece that fell back to the translated original; that original is cold code, and in the new layout bank 23 holds code at the caller's return address, so the hook fired in the middle of the call: three rows "wrong", `$7112` and `$7114` "wrong", the registers "wrong", `bank 8 -> 23` ("the native returned in another bank" was the gate's own reading of its own mistake). The fix records the bank at entry, ignores a hit in another bank (24 in `strip`, 432 in `strip-stale`) and fails on entries that never come back to their caller's bank (`entered - calls > 1`). Results on 67A1B37E: `strip` 558 calls, 8,565 rows, 0 wrong (the count of the old layouts); `strip-stale` 55 fall-backs, 0 wrong; `strip-split` PASS; `strip-mutation` still fails as it must. The first version of the check that saw the bank change was right to be strict; it needed to be strict about the right thing.
- **A placement moves every random-play trajectory, so a gate that waits for an event in random play needs re-seeding, and the re-seed must be measured, not picked.** The two `finale --natural` gates played on without a stage clear ('forced 83 times' stage 2 seed 4, 'forced 474 times' stage 4 seed 1). Ten seeds in parallel (about 35 minutes): stage 2 seeds 2, 3, 5, 6 clear and PASS, stage 4 seeds 3, 4, 5, 6 clear and PASS, stage 4 seed 2 clears but is the documented open item (the boss's entry already hidden at the clear: one sprite-table change in 46 frames, no explosion). The gates now use stage 2 seed 2 and stage 4 seed 3, and `verify.py` says why beside each.
- The full suite was not re-run for the fixed gate and the re-seed: the four gates were re-run alone and the report says so (323 PASS in the run, 4 re-run PASS).

## Time Pilot: a shot sound lowered at the chip write, and a control that heard nothing (2026-12-14, round (ag))

The user asked for the existing shot sound "lower in tone". After a reverted attempt at the arcade's voice (a new sound engine path: "terrible"), the right size of change was the smallest one: the divisor the engine sends to the chip for the shot's tone, times 1.5.

- **Scale at the chip write when the data is shared with the oracle and cannot be copied.** The song data is read by the PACE = 0 original too; a TI-only copy had nowhere to live (a Z80 pointer below `$8000` reads 1 KB-folded RAM in translated code, 11 bytes of Z80-addressable padding were free), and a sweep step is a signed byte (the scaled step 190 > 127). `SCHAN` sees note plus sweep summed, so one test (`CB @2(R1)` for the status byte `>C6`, `@PACE`), then `ANDI/MOV/SRL/A`, scales every step exactly (`tools/gen_shotlow.py`, generated into `src/shotlow.a99` and `COPY`d in at the label). The factor is a build setting (`RR_SHOT_LOWER`); at 1 the generator writes comments only and the ROM is **byte-identical** to the previous build (checked by SHA-256): a revert switch that is proven, not promised.
- **Let the user choose from a lab of the real sound before changing the game, and say what the lab did not model.** The lab's "existing shot" played one sweep; the game's shot is two (about 10 ticks). Read the chip in the game (`shotseq.py`) before writing the gate's expected values, not the lab's table.
- **A PACE = 0 control that is silent fails for the wrong reason.** The first oracle, control and PACE-mutant runs printed no divisors at all: zeroing PACE from boot makes the original start tune outlast the run (the shot is silent under it), and at PACE = 0 a pass takes about 12 frames so a 5-frame fire hold fires nothing. Play to the end of the tune at the normal speed, zero PACE only for the shot window, hold fire for 200 frames, and make "no sound heard" exit 1 ("not a pass, not a catch"). An older gate with the same shape (`shotcheck.py --control`) was left as it was and noted.
- **Four mutants, each for one part of the test:** the status compare (never matches: the original divisors stay), the mask (`03FE`: 510 and 891), the shift (`SRL 2`: 267 426 585 743) and the PACE branch (`--oracle`: a PACE = 0 run must still play 214 341 468 595). A mutant that differs in the expected way for the stated reason is a catch; a mutant that "fails" because nothing played is not.
- **A user's "can the shot play over the start tune" is a question about voices before it is about code:** list which chip channels the tune holds frame by frame from the write log (`tunemap.py`: tone 2 to frame 290, tones 0-1 from 101 to 392, noise from 298) and whether one is a copy of another (tone 1 = tone 0's divisor - 1 in 284 of 284 frames: a doubling, the only voice whose loss may go unheard). The engine's rule (starting the shot kills the tune's areas 1 and 2) is the second half of the answer.

## Time Pilot: a shot over the start tune on a borrowed voice, and a guard on the response (2026-12-14, round (ah))

The user asked whether the shot could sound during the start tune. The tune holds all four chip voices, and the original shot's songs kill two of the tune's areas, so the answer was a measurement before it was code (`tunemap.py`: chip writes per frame by channel): tone 1 was the lead's note one divisor lower in 284 of 284 frames, a doubling whose loss removes no part of the tune.

- **Lend a voice with a step after the engine's writes, and give it back from the engine's own shadow.** `TSVS` runs at the end of the engine's per-tick routine (`PSX`), after the tune's writes of that tick, writes a table entry to the lent channel and, past the end, writes the engine's last-sent bytes for it (`SNDSH1`) back. The engine's shadow is never touched, so the chorus returns on the tune's exact current note, and a note change in the same tick loses to the shot instead of glitching it. Nothing else changes: the areas, the channel table and the change tests are the original's, and the whole thing is a build switch (`RR_SHOT_TUNE`, on by default once the user chose it; `0` is byte-identical to the previous ROM). **Making a test feature the default runs the gates the test cart skipped:** the proxy gate (`placement-ti-heat`, 96.64% against 96.7%) failed on a cart whose speed did not move, so the same run measured both carts per stage (`cspeed.py --bin build_X/...`, labels from each build's own folder: a plain Cygwin-python path with a backslash cannot find `cv_gen.equ`) before the rule was lowered, and the lowering and its numbers are said to the user.
- **Guard a stimulus-response gate on the stimulus.** The first gate exited "the fire changed nothing on the chip: not a pass, not a catch" on every run. Two faults: a 3-frame hold made no bullet (the opening loop samples fire once per two-tick pass; hold 5-6 frames), and the guard on the response would also have turned the very mutants that silence the voice (the step, the start) into non-catches. Test that a bullet is live (the bullet table), not that the chip changed; a silent shot with a bullet is a failure of the expectation.
- **A PACE toggle in the middle of a tune moves the tune** (tone 1 differed from frame 279 when PACE was zeroed at 230): an oracle that compares with and without a button zeroes PACE in both runs. A divisor written to a silent channel is not heard: compare writes made while the channel sounds (the tune's last tone-2 write at frame 387 is skipped by the shipped blip too).
- **Verify a table against the real thing, not its source:** `tuneshot.py --table` reads the real shot's tone-2 divisors tick by tick from the chip and compares them with the voice's table (the first sweep's last step and the second's first share a tick, so the 8 notes are 9 ticks of 214 341 468 468 214 214 341 341 595).

## Time Pilot: orbs for shots, and three things only the user's eye found (2026-12-15, round (af))

The user asked for the UFO stage's saucers to shoot round objects that zig-zag instead of homing missiles, and for saucers that are not the ship's cyan (magenta saucers; green orbs flashing about every half second). The original's missile machine (`$B4A5`, five 10-byte objects) is kept; seven PACE + `UFOF` patches change what a UFO-stage missile does (`ann._ufo_orb_*`), and `gen_ufo.ORB` is its art.

- **Patch the branch, not the flag-setter.** The first design patched `bit 3,(ix+9)` (`$B4D4`) to start a turn; the build stopped with `flag Z has no representation`: the translator cannot see what an opaque patch leaves in the status, and a `jr nz` follows. The patch moved to the `jr nz` (`$B4D8`, the list form with `('BR', ...)`, `('JMP', ...)` and `('LABEL', ...)`), and the `bit` stays the translator's. A patch whose replaced instruction sets a flag that the next instruction tests must either leave the flag as the instruction does or move to the consumer.
- **Turn a homing machine into a weave by changing its constants, not its structure.** The original turns three one-unit steps the same way, four missile steps apart, toward the player. On the UFO stage the turn is made permanent at the launch (flag bit set, direction from a frame bit, counter 4), the heading is first moved two units that way, the two leg ends flip the direction, and the step is four units: A, A+2e, A-2e ... (a 45-degree zig-zag). A one-unit weave (22 degrees, about 6 pixels sideways in a leg) passed the first gate and would have read as a straight line: compute the pixels before showing a motion.
- **Natural launches are too rare to gate**: force the launch in the routine's own state (y, x, heading, flags 4, the live count) every 40 frames and test what the step code does with it; the gate says so in its output (`53 lives (53 forced launches)`).
- **A frame boundary can fall inside a step** (1 sample in 170): the object's heading is the new one and its drawn pattern the old one's, on the frame of the change only. Allow exactly that frame; a stricter check "failed" a correct cart and a looser one would have hidden a wrong pattern.
- **A mutant that removes the stage test of a patch survived the 1985 gate** because the only difference was the first heading jump of two units; the gate now also requires every heading change to be one unit (`other == 0`), and the mutant fails (83 jumps). For a patch that must not run on another stage, mutate its stage test out, one per patch, and make the other stage's gate see the patch's effect.
- **The user's eye found what the gate could not**: "the ufo zig zaggers are too big" (an 8 x 8 disc, half the ship's width; a 5 x 5 ball was still too big, "smaller by 1 pixel around" was read as 3 x 3 and refused, "4x4 was my target": a 4 x 4 ball now; ask for the size in pixels when a user says "smaller") and "they should not flash yellow, that's similar to the clouds" (the TMS9918's dark yellow `$A1` rocks and light yellow orbs are one tan; light blue is the bright colour that is neither the ship's, the saucers', the bullets', green-like, yellow nor red). Render a contact sheet of the headless run (`scratchpad/orbsheet.py`: frames with orbs, 2x) before handing over a new sprite, and check a new colour against every colour already on the stage: `gen_ufo --check` now rejects an orb colour that is a scenery yellow or red.
- **A candidate cart is checked as the frozen cart with `verify.py --rom NAME`** (a `.bin` in `build/` written with `build.py --out`); the installed `TIMEPILOT_8.bin` is untouched and `build/` holds the candidate's labels.
- **A stopped verify leaves its gate children running**: stopping the runner by task id left twelve `python3.9` processes at about 280 CPU-seconds each; list them by start time against the runner's log creation time and stop exactly those by PID.
- **Flashing faster ("a little faster") met the refresh rate of the thing being flashed.** The orb's colour is written only when the missile steps (about every 7.5 frames), so a flash cannot hold a colour for less than a step: a 12-frame half shows as holds of 7.5 or 15 frames (measured mean 11.9, median 14, 10%-90% 7-16), the first cart's 16 as 15 or 22.5 (mean 16). The gate asserts the MEAN hold (10.5-13.5), which separates the 8- and 16-frame mutants, not a median or an exact period. `FRAMEC / 12` parity is one `DIV` (R0:R1 by R15, all three free at that patch point); bit tests would have given only 8 or 16. A faster, even flash needs the colour rewritten every tick (a patch in the handler's early return): say so when offering it.
- **Changing a default is one patch on the constant, and every gate that pins the old default changes with it.** The game's 5 ships are the `ld a,$05` of a subroutine called once a player (`$8719`); the 3 is PACE on only (`ann._ships_default`), so lockstep and the oracle keep 5, and the hidden 838 page's SHIPS answer is written after it (`$8775`), so it still overrides. `check838.py` pinned 5 in three normal-game checks (now `SHIPS`), got a PACE 0 check (5) and a mutation (`--mutate-ships`). Find the constant by the 838 page's own write (the user's hint: "838 mode adjusts it"), not by searching for a 5.

## Time Pilot: a ramp that capped a table index, a colour stored twice, and a death audit (2026-12-15, after the user's play of level 5)

The user played level 5 through the 838 page at skill 1 and reported scores of 848,700, 425,000 and 850,300 ("is it possible scores get corrupted?"), once with a death by collision. The cause was the round-(ad) difficulty ramp, not a corrupt score.

- **A patch that narrows a value must be audited against every consumer of that value.** `_ufo_squad` (`$BC11`) caps a squad's followers at the skill so level 1 makes pairs. The squad-completion bonus (`$A784`) reads `table[$A79A + 2 x size]`, and the table has entries for sizes 3-5 only, because the original's follower limit is 2-4. A pair indexed `$A79E`, which is code (`E1 C9`): the BCD add `$AC14` paid 4,229 hundreds, about 423,000 points, on the squad's last kill. The ramp's gates (squad jump of the enemy count, steering duty, the cap with the count held) read saucers; none read the score. Grep every reader of the forced field (here `$70EC`: `$A784` indexes with it, `$BD9A` compares it with 3, `$711C` adds it, `$70EB` is a counter) and every table the original indexes by it. The enemy cap `_ufo_cap` was checked the same way and is only compared.
- **Reproduce the user's route before theorising.** `scoreprobe.py` (838, ships key, level key, random play, print the HUD text and every `$AC14` byte change) reproduced it on the first try at tick 424 (`$70B1:00>42 $70B2:01>30`); the same probe on the fixed cart pays 1,000.
- **The fix is a PACE patch at the add (`$A78F`, `ann._squad_bonus`)** that sends sizes under three to the kill-award table's 1,000 (`$AD2D`); R3/DE stay as the original had them. The value is mine (the original has no pair); a single constant.
- **A gate that plays the route needs the original's input rules.** The first version of `ufocheck.py --part=squad` held fire and saw no squad bonus in 15,000 frames: a held button fires three shots and then wants a release (round (r)). Tapped fire kills squads. Force the rare state in the routine's own terms (members left = 1, the size per a plan) so every size is covered, and require that the natural events at skill 1 are pairs, so the gate cannot go blind. The unfixed behaviour is a mutant of the fix (`CI R3,>0006` -> `>0004`: a pair is no longer caught) and must print the user's number (4,229).
- **A colour stored twice shows its first value to a frame boundary.** The mover native stored the record's colour and then the dark-green override a few instructions later; 2 of 959 sampled enemy records read colour 2 while all 963 sprites were 12 (`heli-colour` failed). `heliodd.py` and `helicatch2.py` stopped at each store and showed the sequence. One store with three paths (UFO 13, stage 3 12, else the record's) fixed it.
- **Restructuring a patched block stales the mutation patterns that name it.** The mover's `JNE` moved from +4 to +5, and `heli-stage-mover-mutation` / `heli-nostage-mover-mutation` (`02800300160402000C00`) exited 1 within two seconds: pattern not found. That exit is not a catch (round (z) rule). Count each pattern in the new ROM before running (`mutcount8.py`: one occurrence each) and read a gate that ends in seconds as suspect.
- **A death audit compares the machines, not the TI against a belief.** `tools/deathvis.py` finds the culprit of each death from the collision scan's tables, matches it to a sprite by colour or pattern, and measures the ink's gap to the ship, on the Z80 and the TI with the same stage, level and seed. Two traps cost a re-run: a label compared as `tb != 'bullet'` when the table name was `'bullet*'` called every white-bullet hit "unstepped", and a per-run summary needs its stats lines counted by the same regex as the hits (`dvsum.py`). Result over 36 runs a machine: no TI-only fault; about 3% of hits on both machines come from a shot with no ink that frame (the VDP's four sprites a line); white bullets kill from 3-8 px of ink gap (the original's box); the TI's mean bullet gap was 3.3 px against 2.4, which fits its one-tick-old sprite table but is a small sample.
- **Stopping a verify leaves gate children, again**: list `python3.9` by start time against the log's creation time and stop exactly those by PID, and never rebuild into `build/` while a job still needs its labels (the audit matrix was held for an hour for this).

## Time Pilot: a score sprite, two ways a boss dies, and a hum that was the original's (2026-12-15, round (aj))

User: "how expensive would it be to rotate bullet sprites to minimize invisible shots" -> "Do that"; "When shooting a boss, picking up a parachutist, shooting the last of a formation, and shooting the larger plane in 1940, display a score in the sprite for 1 second"; "When an explosion sound occurs of the players ship, a hum continues after that completes." Test carts `TIMEPILOT_PRIO_8.bin` (`RR_SPRITE_PRIO=1`) and `TIMEPILOT_POP_8.bin` (`RR_SCORE_POP=1`); both switches default OFF and off is ORB8 byte for byte (build ORB8's exact settings, `RR_MARGINS=2688`, to prove it: the ladder is for the carts that need more room).

- **Order a shared list by what can hurt.** The VDP drops the fifth sprite on a line, lowest slot first, and the original's ring rotation treats a plane and a killer alike. Splitting the ring into hostile (written first) and other, each rotated by the original's own pointer, writes the same 25 entries in another order: a drop moves from the killers to the planes and the player's bullets. Gate it by the thing it is for (`deathvis.py`: hits with an invisible killer 3.1% -> 0%), not only by "the same set is written" (`satcheck.py`, seven mutants).
- **A popup's value is read from the original's payment, at each award site.** Patch the `call $AC14` sites (record, then the original's call), list every site by following what pays (parachutist loop `$B1AB`, big plane `$BA2A`, boss `$BE73` and `$BA58`, squad `$A795`), and check each against the score's actual rise.
- **A boss can die by two routes and a forced kill reaches one.** `$70BC` = 1 reaches the collision scan's `$BE73`; `$70BC` = `$FF` reaches the boss's own update `$BA58`, whose finale (warp) builds no sprite list, so a popup that starts 56 frames after the kill never showed: `PUPV` stayed `8030` (pending, pattern unsent) with five sprites. Run every route of an event, and when a state loop replaces the main loop (the finale), make it keep presenting for a pending sprite.
- **A routine moved to the data bank uses the caller's registers.** `PUPX` returned through R4 and `PQSHW` used R4 as scratch, so execution ran into other code after the first call and nothing ever showed; every popup test passed on the state (`PUPV` set) and none looked at the picture until a single-step trace of the call. Push the return on the Z80 stack (`DECT R7 / MOV R11,*R7`). Hot instructions are scarce (the 1,532-byte boss drawer must keep its slot): move the body to the data bank behind a stub of a few words.
- **A gate that reads a counter must read the right memory.** `FRAMEC` (`>8360`) is scratchpad; `t.exp` returned 0 and the "shown for N frames" checks measured nothing for hours. Make the checker fail blind (no events, no fully checked events) and cut-by-death cases counted, not passed.
- **Direct calls into game code need a main-workspace tick.** A frame boundary can land inside the NMI handler (`wp != >8300`); poking registers there crashes or "did not return". Wait for `wp = >8300`, and name a real label (`B199`; `B190` is the middle of an instruction).
- **The list is built once a pass, so the old sprite outlives its replacement** by up to 8 frames: a checker must treat a sprite not at the new place, shortly after a close award, as the old one, and must still catch a wrong place later (the clamp mutants).
- **A mutation that survives with "did not return" proves nothing**; the same mutant was caught by the earlier checker and crashed under a flaky call. Each of nine mutants (cap, show time, delay, font, two clamps, future start, expiry, finale hold) is run on its own folder and must say "the checks FAIL, as they must".
- **A hum is the original's until a trace says otherwise.** The chip's writes aligned to the ship-count drop: the Coleco holds a steady three-tone chord for about 36 frames, the TI 24 (PACE) or 66 (PACE 0). The user's decision ("if the original hums, then maybe it's fine") closed it; the speed difference (160 against 228 frames) is a documented option.
- **A table indexed by a count that a ramp can inflate must be read behind a cap** (round (ai)'s lesson, repeated): **the squad popup that showed 9900 was not a table read out of range** (my first explanation, untested, was wrong): the value was read through HL after `$AC14`, and `$AC14`'s extra-ship routine leaves HL elsewhere when the award carries the score over an extra-ship line (9,200 + 1,000). The payment was right; the popup now works the value out from the squad's size (`$70EC`). A register after a call is not the call's input: read it from state the call does not change, and make the gate's cases cross the line the callee's side effect depends on (`popcheck.py` `A784X`).

## Time Pilot: a popup carried by the world, one cart from three features, and a rule explained (2026-12-16, round (ak))

User: "they should be where the last object was when it was destroyed" / "it's okay if it winds up under our ship" / "after it does, it should move with the playfield until it disappears" / "watch the video I shared so I don't have to" / "popups and priority should both be coming together" / "I do not understand the 0.966 rule".

- **A popup in a scrolling game belongs to the world, not the screen, and the arcade video says so.** I placed the pickup's popup 16 px above the ship and left it screen-fixed (my choice, never checked against the original), and the user read it as "not where the item was". The video (a 17-minute longplay, frames pulled from the video, contact sheets before crops) showed the popup at the parachutist's own spot, under the ship if need be, drifting at the clouds' speed for about a second. Watch the original before choosing a place for something that is not in the ROM; a measurement that the popup matched the explosion (5 of 5) answered a different question from the user's.
- **The camera is two counters, not a velocity.** `$710E` / `$710F` (0-95, wrap, step table at `$8AD4`) count the scroll; the scenery jumps 4 px a count the other way. A popup stores the counters it last saw (in spare bits of its own state words: TI-only RAM was full) and moves by -4 x the signed change mod 96 each time the list is built. Tying the motion to frames or to the number of calls was rejected: the list build runs 2.7 times a pass, irregularly. The counters must be found on rendered frames (cross-match a cloud's pixels against the counter's change, at four headings), not assumed from the heading table.
- **The thing to anchor is gone by the time the award is paid.** The pickup's call `$B16E` sets the parachutist's y to `$BF` before the payment loop, so the position has to be copied at the removing call (`$B196`), not read at the award (`$B1AB`). For every award, list what the original has already destroyed by the time its payment runs.
- **My "9900" explanation was wrong and I had not tested it.** I told the user a squad of six or more reads the score table out of range. The popup read its value through HL after `$AC14`, whose extra-ship routine moves HL when the award carries the score over an extra-ship line (9,200 + 1,000). A register after a call is not the call's input; work the value out from the state the call does not change (`$70EC`). **The gate written to catch it could not**: the fixture wrote the score bytes in the wrong order and the 10,000 line (a flag bit paid once) was already set by earlier cases, so the extra-ship path never ran and its "mutants" were caught for another reason. A gate case that exists to cross a line must assert that the line was crossed (the ship count rose) and fail as blind otherwise; and a mutant that shifts a byte which is always `00` changes nothing (shift the byte that varies).
- **A player's death hides every enemy explosion.** The five fixed sprite entries become his explosion and the list holds nothing else, so an "explosion at the popup's place" check failed on forced boss kills next to him and on a big plane that rammed him; those events are counted as not visible (one in the stage 2 boss run, none in the others), the rest are checked. Diagnose such a failure by dumping the list around the event and a VDP picture (`popcheck.py --verbose --sprites`, `--shots=F,... --shotdir=DIR`) before changing the check: `(60,98)` was the ship, which is always at the screen's centre.
- **A boss run's trajectory moves with the layout: print the frame of every event** (`popcheck.py` does). The own-update boss kill was at frame 9,684 on stage 2 seed 2 and the mutants ran 9,500 frames, so the finale-hold mutant "passed" (the checks could not see the fault: no event of that route in the run). Pick the run from the printed frames (stage 1 seed 2, 6,829), and re-pick when a build moves it. A "mutated cart: the checks PASSED" exit 1 is the sign.
- **Merging three switched features into one cart is a build default, a proof and a ladder.** Flip the defaults (`SCORE_POP`, `SPRITE_PRIO`, the generators, `verify.py`), keep the all-off build byte-identical to the last single cart (build it again after any conditional edit: the finale ring's counts became `if SCORE_POP`, and the claim "off = ORB8" was only true after that build said 42801925), and make a plain `build.py` reproduce the cart you hand over (the combined cart only fits at one of the 64-byte margins, so the default ladder, `RR_MAXCOLD` and `RR_MAXBANKS` now say so; they said 11 and 16, the 128 KB image of two rounds earlier). Hash the cart a plain build writes against the one you tested, and write the build's own proof into the docs.
- **A proxy rule needs the thing it stands for, in the same run, and the user needs it in words.** `placecheck.py`'s hot-share rule (96.6% of the TI's measured cycles in always-resident code) is a stand-in for how often a pass of the main loop overruns; the combined cart read 96.58%, so the rule was measured, not argued: `cspeed.py` against ORB8, same run, 3 seeds x 1,500 frames, each build's own labels: ticks -0.67 / -1.04 / 0.00 / -0.65%, TI 109.7-110.0% of the Coleco. The fifth lowering (0.965) was told to the user with those numbers. Over-line halves on thousands (`passdist.py`) would say how much is real; it was not run.
- **Why there were so many carts.** Each candidate got its own file so nothing overwrote the cart the user was playing (the user asked for that: share every candidate, never hijack the window). The cost is a `build/` with 58 files and a user who cannot tell which is which. When a round ends in a merge, write the table (which file is which, which one is the cart) into the hand-back and the README, and offer, do not do, moving the old ones into a subfolder.

- **The full suite on the combined cart (422 checks): 417 passed and 5 failed, none a game fault; read each failure before touching a cart or a seed.** (1) `ufo-art`: a source check took the last word of a jump line as its label, which broke when the popup's routine (in the same data-bank block) had column-aligned comments on its jumps, and its line budget counted the popup's lines; take the operand (`split()[1]`) and budget the block's own lines. (2) **`tune-shot-table` compared a table with a sample of VIDEO FRAMES of something counted in sound TICKS.** It passed ORB8 and failed the combined cart for the same sound: with a half pass over the line one frame holds two ticks and the next none. Counting by tick (a PC hook at the engine's entry, `PSREAL`; `shotseq.one_shot(..., ticks=)`) gave the same 10-tick shot on both carts, `214 214 341 468 595 214 214 341 468 595` scaled, and showed that the voice's 9-entry table (`gen_shottune.ORIG`) is not it: it was read off frames in ORB8 and had merged ticks (it drops the first sweep's 595). The user had approved that sound, so it was left as it is and the gate now says what is true (the real shot is `REAL`; the table is a reduction of it: same divisors, order, first and last; a wrong-factor control and a reordered-table mutant each fail it) and the correction is the user's to ask for. A gate whose expected values came from one run's frame sampling is a regression pin for that phase, not a statement about the sound. (3) Three random-play finale gates (`finale-natural-stage2`, `finale-natural-stage4`, `finale-stage4-seed3`) played on without a stage clear: the usual trajectory move, not the fix. Put the OLD cart through the same seeds first (ORB8: stage 2 seed 2 also failed to clear, stage 4 seeds 3 and 6 cleared), then sweep candidate seeds on the new cart in parallel (17 runs, 16 CPUs, about 30 minutes), then re-seed and say so in the gate's comment. A seed that clears but fails the checks (stage 4 seed 5: every object slot already empty at the clear, the boss's entry hidden, one sprite-table change) is a different thing: it is the open "boss already gone at the clear" case, not a seed to pick and not caused by the popup; dump the object slots, the boss's `$71D4` and the sprite list at the clear (`finale.py` with a print at the clear) before deciding.

## Time Pilot: a TI-only effect made where the original has already moved on (2026-12-17, round (al))

User: "When I crash into the boss ship, sometimes the explosion of the boss happens in the bottom left corner and not where the ship was. The 3000 point allocation pops up before the explosion" / "Shouldn't the boss explosion in that case happen before the stage clear?"

- **Place a TI-only effect at the event, not at the routine that happens to run later.** My boss finale (`$8CDC` patch) burst the boss at its world place when the stage clear ran. For a shot kill the stage clear follows at once. For a crash the original runs the player's whole death animation first (`$BF08`, about 110 frames, synchronous) and the scenery moves about 100 pixels meanwhile, so the same code put the burst off the field or at the left clamp, after the popup. When a follow-up routine can run long after the event, list what happens between them in the original (here: a wipe of all 30 sprite entries and a private animation loop) and make the effect at the event.
- **A synchronous animation in the original is a place to hook, if you know what it draws.** `$BF08` hides every sprite entry, then steps the explosion table and uploads the sprite list each pass, so a ring made right AFTER the wipe (`$BF1C`, a PATCH that redoes the next instruction with `('ZCALL', 0x9228)`) is stepped and shown by the original's own loop with no code of mine in it. An effect made before the wipe is killed by it (the experiment that poked the ring at the contact showed nothing).
- **Tell the routes apart by state the original leaves, and test it on both.** The crash route sets the stage-cleared bit (bit 7 of (IX+0): one setter, `$BE69`, cleared at `$8B93`) and zeroes the boss flag word at `$BE7E`; the shot route leaves bit 5 of (IX+`$0D`) set at `$8CDC` (probe: `$70BB` = `EA`/`AA`). One bit in each place chose "burst now" against "burst at the clear"; the finale skips its boss burst when that flag is clear. The sub-boss crash (bit 4) has no stage clear and bit 7 clear: the patch skips it.
- **One generator for the two routes.** The boss's burst moved into `ann._boss_burst(br, off)` (a list of instructions) used by the finale and by the crash patch, so a ring change cannot differ between them; with the switch off the finale's instruction list is the one it was.
- **A gate for "where" reads the screen at the frame, from the original's own arithmetic.** `crashcheck.py` works the boss's screen place out from `$70DE/$70DF` and the scroll counters (the arithmetic of `$BA5E/$BA6A`) at the contact, then requires the ring's sprites at that place's offsets, the burst gone before the popup, the popup at the same place and no second burst (a native stepper never fires a PC hook: read the slots' counts at the frame the stage clear starts). The old cart fails it six of six; the control must be PACE 0 FROM THE CONTACT (PACE 0 from the boot never reached the boss in 16,000 frames and exited 2, which looks like a pass for a blind reason); two mutants (the flag mask, the finale's flag test) must fail.
- **A gate named for a route can be grading another one, and only a read of the route says so.** `finale.py --natural` was meant to be a kill by the player's own bullet. When the kill route was first read (the boss flag at `$8CDC`: set after the boss's own update `$BA58`, cleared by a crash; and which payment, `BE73` or `BA58`, fired last), 20 of 20 cleared natural runs over three stages and eight seeds were crashes into the boss, and the old cart's three gate seeds were too: the gates had passed on the late burst after a crash, and round (x)'s "own bullet" empty finale was most likely a crash too. A gate named for a route should print the route and fail, as blind (exit 2), when the run took another; and positive and negative controls for the route test itself (a forced own-update kill reads `BA58` with the flag set; a crash reads `BE73`, clear) cost two runs. A change that moves a TI-only effect also moves what the gates around it saw as "the last explosion" or "an event cut short": the crash's events were skipped as "player exploding, not visible" until the burst made the list longer, and one popup was cut by the end of the run. Read each failure against the cart you are replacing before touching a seed, as the playbook says: here the old cart's route line read "crash" on the same three natural seeds, so the cause was the gate, not the new patch.


## Time Pilot: a popup that lost the scroll of its own delay, a smoke record the finale kept, and "invisible" deaths looked at over 12 frames (2026-12-18, round (am))

> **Corrected 2026-12-26:** carrying the popup with the scenery *through its delay* was wrong. An explosion does not scroll here, it stays where it burst on the screen, so the points drifted off it. Keep the screen position until the popup first shows and note the scroll counters then; after that it moves with the scenery.

User: "the placement of the score sometimes is too high and not where the target was"; "when an enemy boss is killed, the smoke out of the back should be removed immediately"; "I still feel like there are explosions that happen without being visibly hit ... carefully inspect the code".

- **An effect anchored to a scrolling world notes the scroll at the EVENT, not when it is first drawn.** The score popup appears 40-56 frames after the kill and moves -4 px per change of the game's scroll counters (`$710E`/`$710F`); it noted them at its first show, so the scenery's move during the delay was lost (28-32 px on squad bonuses, measured on the old cart). The award now notes them (`ann._score_pop_patches` `start()`); the first show clamps the award's place and moves it by the change since; a place the scroll took off the field in the delay shows nothing.
- **The gate shared the code's moment.** `popcheck.py` compared the place at the first show with the award's place and the motion from the first show on: both halves of the fault were outside it. It now checks the world place against the counters AT THE AWARD (read by its own hook), and the old cart fails it on 10 events. A checker that takes its reference at the same moment the code does cannot see a fault in that moment's choice.
- **Not every effect in the game moves with the world: anchor each to what is drawn beside it.** In the player's death animation (`$BF08`) the scroll counters keep running (9 counts, 36 px in 59 frames) while the explosions stay put on the screen. The crash's 3000 must appear where the boss's burst was, so its award sets PUPS bit 15 and the counters are noted at the first show (as before); the crash gates (`crash-boss-*`) caught the first, uniform version 36 px off. Measure whether the counters move in every state an effect can start in.
- **A TI-only scene that keeps objects alive must also hide what the original's wipe took that is not part of the scene.** The original's stage clear wipes all 25 sprite records at once (`$8CFB`); my finale keeps objects to explode them and so kept `$71D4`, the boss's damage smoke (white, bigger with the hit count, `$B926`), until the warp. The original's own sub-boss kill hides it (`$BA2D`), which is the reference. `finale.py --need-smoke` (exit 2 if the kill had no visible smoke: a forced kill often has none; 5 of 12 seeds did) and a mutation.
- **Audit an "invisible" death over frames, and against the original.** `tools/deathhist.py` keeps 12 frames of the shown sprite table and the RAM and asks when the culprit slot was last drawn with ink: TI 0 of 87 never drawn, the Coleco 1 of 68 (and 2 drawn only 3 and 7 frames before). What players read as an invisible hit is the original's 12 x 12 point test (a white bullet kills from up to ~7 px of sky) and the culprit vanishing at the hit with no explosion and no points.

## Time Pilot: explosions with no visible hit, measured by what the player can see (2026-12-18, round (an))

User: "I am still running into issues here where I seem to explode for no reason.  No bullets or enemies seem to hit me."

- **Measure visibility as pixels that change the picture.** `tools/deathseen.py` renders each of the last 12 shown frames with the culprit's sprite and with its colour set to 0 and counts the differing pixels. That sees a sprite hidden under a higher-priority sprite, past the fourth on a line, or the colour of the background under it, which a "the sprite is in the table" check (deathhist) cannot. Run the original on the same input beside it.
- **When the culprit is visible, look at the geometry and at what the screen shows around the hit.** The original tests one point of the culprit against a square the ship's art does not fill, and its death routine wipes every sprite within 1-3 frames of the contact. Both read as "nothing hit me".
- **A fix that only removes deaths is safe to gate against a model.** The pixel test runs only on candidates of the original square; `inkcheck.py` recomputes "do the pixels touch" from RAM and VRAM at every candidate and compares the cart's decision, and fails blind unless both a rejection and an acceptance happen in the run.
- **A presentation gate needs a duration.** "The contact was shown" passed the cart without the hold, because the contact is up for a frame before the wipe; "shown for 8 frames in a row" separates them (1-3 against 8+).
- **Hot RAM stubs are the scarce resource.** Ten more bytes in the A460 stub overflowed its area; the same work inside the data-bank routine cost nothing hot. Keep the stub to bank switching and branching.
- **A one-pixel margin that no run exercises is untested.** Its mutant survived: say so, or build a fixture.

## Time Pilot: a rammed plane that vanished, and two invisible squad cancels (2026-12-19, round (ao))

User, after rejecting pixel-true hits: "What I was complaining about is that there didn't appear to be a reason why the player exploded not that it was too sensitive"; then "points should be awarded" for a crash, and "Squads of UFOs do not always seem to award points when they're all destroyed".

- **Ask what the player could not see before changing a rule.** Most deaths were collisions, and the original removes the plane at the hit with no explosion: the cause existed and was erased. Showing it (the plane's own shot-kill explosion, started after the death animation's sprite wipe so the animation's stepper and upload carry it) answered the complaint; changing the hit test and delaying the explosion did not.
- **Give a crash the same bookkeeping as a shot by copying the shot loop's steps**, not only its points: the squad counter (or squads stop paying when a member was rammed), the boss quota, and the explosion state. Leave out a plane that is already exploding (the shot paid).
- **Read every place a reward can be cancelled.** The squad bonus has one payer ($A784) and three writers of its counters; two of them ($BD6E, a member leaving; $BDC4, a break-up) cancel it while the other members keep flying. A gate that forces each event through the game's own code and reads the counters is cheap; random play shot a full squad 0 times in 50,000 ticks.
- **Probe hygiene.** Discard only the keys you set (the harness holds the start key); take an event's "before" state at the event's own hook; a forcing that did not take effect is "no event", not a failure.
- **An offset that is stored + 1 must be computed + 1.** `-$714F` instead of `-$714E` silently pointed the burst at the previous slot; a visibility gate found it in its first run.

### Time Pilot: a ghost bullet at y $BF (2026-12-21, round (aq))

The original frees a player's bullet that kills an enemy by writing y = `$BF` (`$A60F`) and then, for enemies (B > 5 at `$A62C`), continues the object loop with the same bullet. `$A71F`'s window (D = 0, E = 16) treats `$BF` as a coordinate, so a later enemy with y 176-191 and the bullet's x inside its 16 px dies and pays: an explosion at the bottom of the screen with no bullet near it. The Coleco does the same. Method: `killtrace.py` wraps the emulator's `wb`/`ww` and prints, when bit 6 of (IX+9) is newly set, the object, every bullet, and the collapsed (bank, PC) path of the last 4,000 instructions; the path named the bullet loop (`ZA607` -> `C9D2F`) and the bullet list showed the same bullet freed before the second kill. Fix: leave the loop after any kill (PACE only). Gate: force the scene at the loop's entry (bullet 0 over enemy i, enemy j at y 183 in its column, the others hidden), count valid scenes (enemy i exploding the next frame) and require enemy j alive; the unfixed cart, PACE 0 and a mutated constant must fail. A 'sentinel' coordinate in a freed record is live data to any test that does not check the free flag first.

### Time Pilot: a walk of restarts has a closed form, and a surviving mutant that was a better rule (2026-12-25, round OP)

The 1940 boss's tile walk asks for songs 22/23 on a tile inside the view and 8/9 outside. Both pairs live in the same two data areas, so each change of kind restarted them: about seven restarts a call, 6,300 cycles in the halves that miss their deadline. A start writes constants, so after two changes of kind the state depends only on the last kind (plus one byte that song 22 writes and 8 does not). The number of changes is the population of `mask XOR mask / 2`, less the sentinel's bit and the bit of an outside last tile. Look for this shape wherever a loop starts, clears or selects the same thing repeatedly: only the last write of a constant matters, and what the later start does NOT write is the part to check.

The mutant that accepted one change too few differed in 0 of 300 samples. That was not a blind gate: with the last tile inside, one change is enough, because 22/23 write every byte 8/9 do. The rule was loosened to match and the mutation moved to the outside case, where it differs. So a surviving mutant is one of three things: a blind gate, dead code, or a stricter rule than the original needs. Work out which before moving on.

A gate that forces a state in turns (sixteen headings, 1,200 frames each) lost a heading whenever a death fell in its turn, in 4 of 8 runs, and read as a failure of the cart. Play the short ones again until each has its samples.

A proof that a routine is bank-neutral (it returns in its caller's bank, so a cold caller may use a plain `BL`) must walk every instruction that can run, including code that follows a `RET`, `B` or `JMP` with no label on it: hand-written natives reach it with a `$+n` skip. `$1D5A`'s PACE-off fallback sat there, was never walked, and the routine came back in another bank: a hung, blank display. Every PACE-on gate passed; only a control that runs with PACE = 0 (`ufo-card-control`) showed it, as a check that stayed blank. So run the run-time check of such a proof (`neutralcheck.py`) in both modes, and keep the faulty cart as its negative control.


## Time Pilot: a table read past its end, flags SETO does not set, and one game that picked the wrong layout (2026-12-25)

- **Code placed in "holes" can sit under bytes the original reads by accident.** The enemy fire decision indexes a table with a saved screen coordinate and reads past its end. No recorded run had read those bytes, so the placer used them, and enemies fired on instruction bytes. One lockstep seed of twelve showed it. Run many long seeds, keep the bytes after every table whose index is not bounded, and gate it with a read audit (`tools/readaudit.py`).
- **`SETO` and `CLR` set no status flags on the TMS9900.** A routine that signals its result in EQ needs an instruction that sets it (`MOV`, `CI`) on every exit, the exact-mode exit included.
- **Compare layouts on several games of every stage.** One game made margin 2240 look best (6.4% of halves over the line); two games of the reverted build put it at 11.8% against 7.1%. Do not tell the user a layout is faster from one seed.
- **A hit judged on the shown picture must not be tested again at the real place.** The object has moved since the picture was built, so a visible touch did nothing 4 times in 102.
- **Show a new look alone before rolling it into a combined cart.** The flashing bullets passed every contrast check and the user rejected them at once.

## A forced event that lands inside the routine under test (Time Pilot, 2026-12-26)

- A harness that pokes RAM at a frame boundary can land in the middle of the routine it tests: an object marked exploding 1,438 cycles after the hit scan had read its exploding bit still hit the ship, and the gate failed 1 try in 29. The same with a heading changed while the step routine ran (1 of 6,021 calls). Count only outcomes of a routine ENTRY after the poke; compare an input with its value at entry. A layout or speed change moves the frame boundary, so such a gate passes for weeks and then fails.
- Cold banks are numbered 1..`cold_banks` (22 is a real bank). A hook test like `bank < cold_banks` treats the last one as shared and reads another bank's code as the routine's.
- A mutant that survives can mean a loose limit: a turn check that allowed 40% reversals passed a cart that reversed 21 of 54 (the good cart: 2 of 41). Set limits from both measured values.

## Difficulty, smoother motion, and a bonus the original takes back (Time Pilot, 2026-12-26/27)

- **A gentler start ramps from the peak, by level.** List which tables the level changes first: Time Pilot's steering never varied by level, so its third stage was as aggressive at level 1 as at level 5. Scale each value by `5 - level`, so level 5 stays the original's exactly, and gate the peak as unchanged as well as the start as easier.
- **"Choppy" can be the original's motion cadence, not lost frames.** 1910 moves its enemies every third half. Count late halves first; if they are few, split each step into parts, one a half, and land exactly on the original's position before the next step. The shown position must be the real one, or hits and shots disagree with the picture. Skip the split in a half that is already long.
- **Smoother or faster motion moves every random game.** Of 536 checks 10 failed on that cart and none was a game fault: the seeds no longer met their event. Put the old cart through the same seed, re-seed, and rerun the mutants too: when the good cart's run is blind, its mutants "fail" for nothing.
- **Compare a rule's timing on large samples, and with the original rules on the same machine.** Squads seemed to break up three times sooner than on the ColecoVision (0.6 s against 1.6 s). More squads gave 1.0 s against 1.7 s, and the TI running the original rules gave 1.1 s: no port fault shown.
- **Before softening a cancel, list everything it resets.** The original's squad cancel (`$BDD9`) clears the count, the formation bits and a "first break" flag. Dropping the whole cancel would have left that flag set, and the next squad would have broken up at its first roll. Keep the resets and drop only the part the player objects to; then ask what else the longer-lived state meets: a member that has not flown in yet (freed there, it is counted twice in the enemy cap) and the next squad (old members must not count for it).
- **An off-screen object may still be live.** A freed member with y = `$BF` keeps its squad mark and comes back. Judge membership by the flag, not by the place.
- **Read why a mutant failed, not only that it did.** The "freed too early" mutant was caught by an unrelated wrong assertion, and a counter showed the case had never happened. Force the state each mutant is about and print how often it occurred.
- **Scripted play needs the ship kept alive, or the event voided.** A death restarts the level and clears the squad, which reads as a failed rule. Take the ship's position from the operand the collision routine loads (`$711D`), not from a scratch cell it writes (`$7287`).
