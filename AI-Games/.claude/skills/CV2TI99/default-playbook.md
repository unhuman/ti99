# Default playbook: the optimizations Time Pilot taught (rounds (a)-(ae), 2026-12)

**This file is applied by default.** `SKILL.md` §0 loads it for every CV2TI99 task: a new port, a speed
complaint, a fix, a new native, a cosmetic change. Nothing here needs the user to ask. The user's words
(2026-11-14, again 2026-12-11): *always write native TMS9900 routines, unprompted; optimize through the whole
ranked list; do not stop at a sub-1% gain.* Time Pilot (`Decompiled/TimePilot`) is the worked example: 110-114%
of the Coleco's speed in play after the rounds below. Each rule below names the tool that does it and
the gate that proves it, so it is a procedure, not advice. The long per-round stories are in
[native-porting.md](native-porting.md) (sections "Time Pilot: ..."); this file is the distilled order of work.

## 0. When each part runs

| When | What runs |
|---|---|
| First lockstep-clean build of a port | §1 (install the kit), §2 (baseline), then §3-§7 as rounds until the ledger is resolved |
| Every speed round | §2 baseline of both carts, §3 rank, §4 pick, §5 write, §6 gate, §7 place, §8 measure |
| A user says "slow", "flicker", "stutters" | §3 first (a measurement, never a guess), then the same round |
| A user asks for a look, a rule or a difficulty change | §9 (fidelity defaults) and §10 (TI-only changes are PACE-gated, display-off writes) |
| Before any hand-back | §11 |

## 1. Install the kit in every port (copy from `Decompiled/TimePilot/tools`, then fix the addresses)

A tool copied from another game still holds that game's addresses and silently measures the wrong work: grep
for hard-coded `$88E1`-style addresses first. The kit, by job:

- **Pacing and ranking.** `cspeed.py` (ticks per 100 frames, TI beside the Coleco, `--bin`, `--seeds`, `TP_STAGE`),
  `tickwin.py` (windows of a game, TI beside Coleco), `passdist.py` / `passspike.py` / `loopprof.py` / `callprof.py` /
  `spanprof.py` / `pollcost.py` (the main loop's halves and calls), `whatif.py` + `scale.py` + `ceilnames.py` +
  `overmix.py` (counterfactual ceilings and excess ranking), `gapprof.py` (long ticks: the game start),
  `startcount.py` / `hitcount.py` / `bxdecline.py` / `areasamp.py` (how often a branch plays, why a fast path
  declines, the real shape of a scanned table), `fartargets.py` (what the cart far-calls).
- **Placement.** `tiheat.py` (heat from what the TI really executes), `placecheck.py`, `bdscheck.py`,
  `fastfarcheck.py` + `fastfarmut.py`, `covinj/` + `covmerge.py` + `deadcode.py` (code nothing executes).
- **Gates.** `routest.py` (routine vs the Z80 from real captured states: `--rand`, `--fuzz`, `--cover`,
  `--rom-mutate`), `lockstep.py` (`--poison`, `--expect-diff`), `insntest.py`, `verify.py` (parallel runner with
  `--only` and `--tag`), `pctrace.py`.
- **Per-feature gates** are written with the feature (a `*check.py` with `--control` = PACE 0 and `--expect-fail` +
  `--rom-mutate=FROM:TO`), see §6.

## 2. Baseline both carts in the same run

- Record the ROM hash, the stage/phase speed (`cspeed.py`, 3 seeds, every stage or phase, not only the first),
  and the **number of halves of the main loop over the line** (a loop paced in ticks costs `4 + halves over about
  100,100 cycles` ticks: count halves, do not trust a mean; `passdist.py`).
- **A figure from an earlier session does not reproduce** (111.7% then, 111.2% now, same command). Measure the
  old and the new cart in the same run (`cspeed.py --bin build_X/...`, `passdist.py BUILD=build_X`), keep the old
  cart's folder (ROM + `labels.json` + `cv_gen.equ`), and compare thousands of halves, not hundreds.
- **Know the noise floor**: the same code at two layouts measured 1.4% apart; a window moves 2-4 halves of 75 on
  layout alone. A change smaller than the floor is "within noise", reported as that, and not credited.
- Where the TI is already at the original's pass rate in nearly every tick (Time Pilot: 98.75% of 10,330 ticks)
  that is all any speed work can still win: say so, and spend the effort on the slow stage or phase.

## 3. Rank by what costs ticks (never by a routine's share of the cycles)

1. `loopprof.py` (mean inclusive cost of each call in the loop) **and** `passspike.py` (over-line halves). A strip
   that is 20% of the work never shows as a spike; a spike never shows in the mean.
2. `overmix.py`: what the over-line halves have MORE of than the others, per routine. The share table and the
   per-routine ceilings said "nothing is worth more than 0.4%"; the excess put the song starts at 53% of it.
3. `whatif.py` / `ceilnames.py` / `scale.py`: a candidate's ceiling is measured by scaling its cycles in the real
   halves and recounting the ticks. **Cycles are not ticks** (a 266-cycle cut gave 0.03%); **a group's ceiling
   is not the sum of its members' cuts**; a loop's share is its ceiling, not its saving (a spawn loop of 3.3% of
   the cycles gave 0.06-0.09% because a skipped slot still costs its poll and prologue).
4. `gapprof.py` for the game start (a new game is ONE tick of tens of frames; it hides inside a 1,500-frame
   figure as a few percent): the start went from 60 frames to 43-45 over rounds (g)-(j) this way.
5. `hitcount.py` / `startcount.py` / `bxdecline.py` before writing a fast path: how often is each branch really
   taken, and what declines it? A flag the fast path did not support sent all 1,276 calls of the 1940 boss's tile
   loop down the old loop (24k against 6k cycles a call); supporting it took stage 2 109.0% -> 114.2%.
6. **A user's "this stage is slower" is a measurement first** (`tickwin.py`, frames a tick with the thing on and
   off, TI beside the Coleco), then the decline counters. The slow stage was stage 2 (6.6% of its ticks over the
   line against 1.4% elsewhere): the headline average (1.25%) had hidden it.
7. Heat for placement is the TI's own cycles per byte (`tiheat.py`), not the Z80 profile (§7).

## 4. The techniques that paid (try these in this order on every hot routine)

1. **Remove work before re-encoding it.** Free entries first: a scan that is mostly free slots tests "free?"
   as its first three instructions and does the in-use work after (`N_0295`: 2,559 -> 2,090 a call; `tools/areasamp.py`
   counted the real shape first). Empty-slot skips at the top of a loop (`$A5AC`: -945 cycles a half).
2. **Object-major loops with the object in registers.** A loop over a table of objects in expansion RAM becomes
   one pass per object with its fields in registers (`N_A535` bullets 2,250 -> 1,658, `N_A529` enemy shots
   ~1,600 -> 778). Objects are independent, so only what the registers leave depends on pass order: derive the
   last-event rule (a survivor's last event is the last pass, "1 pass left" not 0) and fuzz every branch. A live
   test of a byte range is one unsigned compare of a biased register (`x - 1 <u $BD`), word-compared when the
   constant's low byte is 0.
3. **A routine whose input is a ROM constant becomes straight-line code generated from the ROM** (`tools/gen_*.py`
   with a `--check` gate): the song starts 7,202 -> 1,290 and 1,946 -> 729 cycles, behind a guard on the table
   pointer, writing the areas as constants. Generated hot bytes cost far calls elsewhere (§7): compare
   `fartargets.py` before and after.
4. **Closed forms and fused loops** (the 1940 boss's tile writer, the fused pattern reflect, a fill that costs
   one read less, a two-byte VRAM write that took 5k cycles through BIOS shims -> one poll + two VCOPYs).
5. **Defer a recomputation to its readers**: the sound-start walk paid the channel table once (`NSDEF` / `N_SFLUSH`).
   Name every reader by symbol AND literal address, flush at each, and gate it by entering the engine in the
   middle (`tools/deferpsr.py`, five mutants).
6. **Make the slow path native and local**: a far call into a cold bank for `ld b,n / rst $10` (a FARCALL round trip is
   about 526 cycles, a CALLSV 410) became inline code that saves only the registers the walk needs.
7. **Compute once per stage, not per lookup**: arithmetic in a hot native per lookup cost 0.9% of the UFO stage's
   ticks until it was computed at the stage start (`UFOD1`/`UFOD2`).
8. **Balance the halves of a pass** only per stage and only after measuring all stages: moving the strip to the
   lighter half won stage 2 (-0.28%) and lost stage 1 (+0.83%); infer nothing from a proxy, name the state.
9. **A PATCH that runs every tick is a few instructions**; a body used on one stage lives in a data bank behind
   a hot stub (the hum: 170 bytes -> 22 hot bytes). A body run once per stage is a cold PATCH, not a runtime
   routine (`$BCDE` cost ~320 hot bytes as a runtime routine, 21 -> 25 cold banks; as a cold patch it kept 22).
10. **Keep the translation as the PACE-off oracle** and put every fast path behind PACE, with the original as the
    fallback (§6 says how to prove the fast path runs).
11. Candidates the ledger rejected (do not retry unless an assumption changed): a native whose win disappears
    once layout moves (`$B39B`: equal to the Z80 and measured worse), rewriting a tuned native for 0.14-0.9% of the
    ticks, a deferred scan for 0.03%. Record every accept AND reject with numbers in the game's DESIGN.md ledger.

## 5. Writing the native (contract first)

- Contract before code: inputs, outputs, flags, which registers/RAM the original leaves, what it leaves in R1's low byte.
- **R1's low byte must be 0 at exit** (the translator holds A in R1's high byte; whole-word compares `CI R1,>nn00`
  follow). A native that returns a word in R1 made the boss wipe the player's sprite and the "I fly through it"
  report; `routest.py` checks R1's low byte on every compare. After `MOVB` into a register, `CLR` it before a
  whole-word compare (it happened three times).
- A PATCH that calls translated code uses `('ZCALL', addr)` (xlate writes the BL/CALLSV/FARCALL), never a
  hand-written BL; a native called by a plain `BL` from cold code must return in the caller's bank through its
  fallback too; a helper's scratch register (VCOPY leaves R1 = 0) is part of its contract.
- Direct VDP-port writes only with the display off and the queue flushed (`BL @VSYNC` first); a PACE-only loop
  inside a game state follows the main loop's whole presentation protocol (page swaps, sprite upload).
- A native whose original tail-jumps has no `C` entry: inline the target's body. Skip patches inside the translated
  body of a routine that has a native are dead code: delete them and their gate.
- **Tune with constants in one place** (a table or a named EQU), so a later "less/more" request is one edit.

## 6. Gates for natives (the mutation gate is the proof the path runs)

- A fast path whose fall-back is the original **passes every equality gate even if it never runs**. Each fast path
  needs: (a) `routest.py` equality on real captured states plus `--fuzz`/`--rand` fixtures that make every branch
  reachable, (b) `--cover` showing the branch executes and `hitcount.py` showing a PC hook fires on its label,
  (c) a **mutation** (`--rom-mutate FROM=TO`) that must make the gate FAIL, and "mutation: 0 of N samples differ"
  read as "the path did not run" (the bullets' patch tested the wrong register: four equality gates passed, the mutation
  gate and a hook count caught it), (d) measure the patch's cycles per call, not only its equality.
- Fixtures: random slot bytes send every slot down one branch, so cap each field (`--rand ADDR:LEN:MAX`, LEN in
  decimal, MAX in hex; `ADDR:LEN:MAX:PCT@VAL` forces a byte); `--fuzz` randomizes pointers, so pointer-structured RAM
  needs `--rand`; a mutant that makes the native loop forever is a "did not return" (exit 1), not a catch;
  force 90% unused slots to test the "no object live" restore; a prefilter in front of an exact routine can only be
  mutated by TIGHTENING it.
- A hook on a bare cold-bank PC counts every bank's code at that address: filter on the label's bank
  (`hitcount.py`, `callprof.py`). **A return-address hook is the same trap and a layout change exposes it**: the
  strip gate hooked the caller's return address, and in a 23-cold-bank layout the translated original that a late
  second piece falls back to is cold code in bank 23 at the same address, so the hook fired mid-call and the gate
  reported 3 wrong rows, a wrong bank and wrong registers in `strip` and 18 in `strip-stale`; the 26-bank layout
  of the very same code passed with identical counts. Compare against the same code at another layout before
  believing a failure that appeared with a placement change, record the bank at entry and ignore a hit in another
  bank, and keep a way to see a call that really never returns in its bank (entries minus returns).
- **A layout or timing shift moves every random-play trajectory**: after the placement changed, the two
  `finale --natural` gates (stages 2 and 4) played on without a stage clear (the boss never met its condition).
  Run the candidate seeds in parallel (about 35 minutes for ten), keep the ones that clear, say that the gate was
  re-seeded and why, and never accept a re-seed without the old cart having cleared its old seed.
- A buffer a native stops writing needs `lockstep.py --poison` with a negative control (`--expect-diff`), and a poison
  run that never applied the poison fails.
- **A statistic gate** (a rate, a duty) samples every frame (not every 6th), needs 150+ samples, takes thresholds
  between measured values, has one mutation per constant and a PACE = 0 negative control; a gate keyed to a random
  play trajectory moves with every speed change: put the old cart through the same seeds before suspecting the
  change, then re-seed and say so. A gate that accepts the better of two voices passes a broken one: check each
  channel. Random play must top the ships up (it ran out in a stage and one clear took 2,300 s).
- Mutation byte strings that name a label are built from the build's equates (`verify.py EQU()`); a mutant built from
  the same word on both sides is a no-op; a probe constant must be reachable by the loop stride.
- Write generated assembly with an undefined-label check where it is generated (xas99 reported it 30 minutes in).
- **A control or oracle run that observes nothing fails for the wrong reason.** A sound gate's PACE = 0 control run from
  boot never reached a shot (the original start tune outlasted the run, a pass was 12 frames, a 5-frame fire hold fired
  nothing) and "failed" the lowered-pitch requirement with no sound to compare. Zero PACE only for the window under
  test, hold the input long enough for the original's speed, and make "nothing observed" exit 1, never a pass or a catch.
  A TI-only sound change is made at the chip write (`SCHAN`) when the song data is shared with the oracle, behind PACE,
  with a build switch whose off position rebuilds the old ROM byte for byte (Time Pilot round (ag)).

## 7. Placement, banks and the shared segment

- Rank code by the TI's own cycles a byte (`tiheat.py`, `build.py --ti-profile`), print the metric in the build log
  (ranking by entries a byte was worse: 414 over-line halves against 223). Entries a byte, the Z80 profile and the
  cycles ranking are different numbers; make sure the flag reached `classify`.
- `ann.HOT_RANGES` keeps a chunk hot when the heat ranking charges it its own cycles but not the 526 + 410 a cold
  copy costs every call (the boss drawer's head `$B89E`); after a native that ADDS hot bytes compare
  `fartargets.py BUILD=` of the old and new build. Split big chunks at every `ann.PATCH` address so a patch is ranked
  on its own heat.
- Hot code calls into a cold bank with `FARCALLH` (~160 cycles; no bank stack); a cold caller keeps `FARCALL`/`CALLSV`.
  `fastfarcheck.py` + `fastfarmut.py` gate both halves. **FARCALL into a data bank fetches its next instruction from
  that bank**: enter through a FARCALL to bank 0 whose target is a RAM routine that selects the data bank.
- Placement can silently be wrong in four ways (hot instruction in a cold piece after re-chunking, a label named as
  text in a PATCH, a native's fallback returning into another bank's padding, BIOS-range code placed cold):
  `placecheck.py` (7 mutants), `check_cold_consistency`, `raw_ref_targets`, `routine_closure`.
- Bytes of the shared segment are repeated in every cold bank: a native costs size x banks. Build a probe before
  calling a native too big (44/124/128 extra bytes did not move the 26-bank cap). Keep boot code in bank 0 only;
  generate only the byte constants the emitted code names. Placement moves in steps of banks: read the bank count
  off every build.
- **Dead code is found by recording what the gates execute** (`covinj` + `covmerge.py` + `deadcode.py`), then a
  name-rooted prune that roots every `$+n` skip and every address tools look up by name; the shipped cart keeps the
  PACE-off oracle's code.
- A build that says "nothing fits with a hot margin of N" wants `RR_MARGINS` a step larger; `RR_MARGINS=<known>` repeats
  a build in minutes. If two margins give different bank counts, measure both layouts before choosing (23 cold banks
  / 96.77% heat share beat 26 / 96.87% by 1.4%) and write the measured number next to any rule you lower.
- A saved copy named `..._c.bin`, `..._d.bin` or `..._g.bin` is not loaded as the cartridge by Classic99: stage it
  under a name ending in 8 (`tools/launch-classic99.ps1` does).

- **Before rewriting anything, check that placement is not wasting what it has (Time Pilot, 2026-12-25: -3% of a half
  for no new game code).** (1) Reserve real branch sizes, not the long form of every branch (`tight_size`: 1.8 KB back,
  and margins that "did not place" did). (2) Re-record the heat after every few rounds: a 17-day-old profile knew none
  of the newer routines. Record it on other seeds than the benchmark's. (3) A cold caller needs `CALLSV` only when the
  hot routine can leave another bank selected; prove the rest bank-neutral over their whole closure, prove it again
  after placement, and gate it at run time (`neutralcheck.py`).
- **A generic routine for a settings menu is measured at the DEFAULT setting.** Time Pilot's speed options became the
  default and quietly cost 12% of the loop. Generate a straight-line path for the default from the same tables, keep
  the generic one for the rest, and check it call by call against the rule.
- Rare hand-written code (key decode, debounce) does not belong in the shared segment: a spare bank that carries the
  shared segment plus that code holds it at 1x. Make the overflow of every special bank a build error; the listing
  parser drops bytes past >7FFF in silence.

## 8. Measure, accept, record

- Accept a native only if the ticks (or the over-line halves) improve beyond the noise floor on every stage or
  phase it can affect (§2), and no gate regresses. A split that fixes the stage it was aimed at can break a balanced
  one: measure every stage before keeping it.
- Revert and record rejects. Keep the ledger of ceilings and outcomes in DESIGN.md (candidate, ceiling by
  `ceilnames.py`, result, why rejected).
- State the speed as the TI's ticks beside the Coleco's over the same stretch, in how many of N windows the TI is at
  or under it, and which windows are not.

## 9. Fidelity defaults (audit these on every port, unprompted)

- **Idle blanking**: grep the original for every write of the display-off value (`ld bc,$01A2` here: idle screen,
  game-over timeout, pause) and decide each. A TI player left alone must never see black for good ("the screen should
  never go black on its own"); the pause stays.
- **Original rule or port fault?** Reproduce with PACE on and PACE = 0 on the same input before touching a native
  (`firecheck.py`: a held button = 3 shots, then release, was the original's rule).
- **Sprite lists end at `$D0`** (TMS9918A): a record holding y = `$D0` while the player explodes ended the list at entry 0
  and emptied the finale's sky. Trace the VRAM table (`D0902000...`), not only a RAM mirror and a "table changed" count.
- **Difficulty**: find what a level actually changes before choosing a knob: hook the table lookup (`$B39B`-style),
  log (table, row, column, result) per level. A cap on one spawner is not a cap on concurrency (squads added to the
  count uncapped). The Time Pilot original never changed the steering by level; the ramp is three PACE-only patches
  and the user's rule from CLAUDE.md §7A (difficulty scales how hard enemies push, never whether they try) applies.
- **A stage/mode the original never had** is an existing stage plus a flag (`(IX+$0F)`, TI byte `UFOF`), set at the
  stage start, with a hook at the one place that increments the stage. List EVERY writer of a field you force (grep
  the original AND every native that copies it): a native had inlined the spawn and 58 of 875 saucers kept the old colour.
  A start-state gate cannot see a path that only runs later: gate with a long seeded random play over all objects of the kind.
- **Sound**: verify a sound change in the chip's write log (per-frame PSG), because area bytes change whether or not the
  chip hears them; the owner table says which area is which voice; a held duration byte stops a restart.
- **Graphics mode 1 has one colour a group of 8 characters**: scrolled/shifted tables keep one colour per size.
- A TI-only look (a frame, an icon, a card) the original's tables cannot hold: put it in cart-ROM padding the Z80 can
  address (`MAP0` folds every Z80 RAM address into 1 KB, so a TI-only data block read through a Z80 pointer reads blank).
  A screenshot caught that, not the VRAM gate: **look at a frame of every new look** (a contact sheet beside the old one).
- Ask for the file when footage cannot be downloaded (the arcade video 403s); say which fidelity gaps stay open.

## 10. TI-only changes are PACE-gated, applied with the display off, and gated three ways

The era card's frame (2026-12-11, "no spacing left of the first number"): the three left-hand frame characters
(`$20`, `$23`, `$25`) are redrawn three pixels further left (lines at columns 1-2 and 4, the top and bottom lines
running to the cell's edge) and written at every stage start. The pattern for any such change:

1. A hook at the stage start (the instruction after the loader, display still off), PACE only, flushing the queue
   (`BL @VSYNC`) and then a **data-bank stream** (`tools/gen_ufo.py` `card_segments()` / `stream_lines()`:
   `[addr|$4000][count][bytes]...` words, zero-terminated, written through the VDP port by a short loader). The hot
   cost is a few instructions; the art is in the data bank; a second stream (the stage's art) follows only when a flag
   is set (`UFO8` compares R15 against the second stream's start).
2. The same patterns are **re-uploaded by every screen change and after a death** (the pattern set is reloaded with
   the display blanked): measure when the change is wrong (`ufocheck.py --part=card`: 8,898 random-play frames,
   0 wrong with the display on, 216 wrong while blanked) rather than assuming a single upload.
3. Gates: the new look is present on every visible frame (`--part=card`), `--control` (PACE 0) shows the ROM's own
   glyphs (the oracle is untouched), two mutations (restore the old glyph bytes; send the hook around the loader)
   must FAIL, and `gen_*.py --check` derives the new glyphs from the old ones (moved 3 pixels, edge runs only) so the
   art cannot drift from the ROM's shapes.

## 11. Before any hand-back (the qualification list)

- Scoped gates after every change (the ones that cover it, in parallel, say which and why); the **full suite once**
  before a cart is called final; a scoped PASS is reported as scoped, the full suite as pending.
- Build the playable ROM and load it in your own Classic99 first; then, per the repo's standing rule, kill the older
  review instance and leave exactly one window on the newest cart (name its PID and SHA-256). Intermediate probes may
  open and close freely, but never key-drive, kill or relaunch the user's window outside that rule.
- **List `python3.9.exe` by CPU and parent before timing anything and after killing a run**: killed runners leave their
  gate processes (dead parent, hours of CPU). Stop only the PIDs your own run started; do not blanket-kill.
- Docs in the same change: `DESIGN.md` (a dated round with the user's words, numbers and the lesson), `README.md`,
  `todo.md` (open on top, Completed with dates at the bottom), the skill (`native-porting.md` section, this file when a
  rule changes), `CLAUDE.md` one paragraph, memory. Keep 838 hidden.
- Write patch scripts with the Write tool, not a bash heredoc (backslashes are collapsed: `\\x00`, `\'` and `C:\...`
  were all mangled this session).
- Report decisions that lowered a rule (the placement rule was lowered three times in two rounds, each with its
  measurement) so the user can say no.
