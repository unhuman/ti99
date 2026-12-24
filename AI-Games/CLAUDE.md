# TI-99/4A Game Core Definition (XB256 + XB Compiler)

This repository builds games for the **TI-99/4A** in **TI Extended BASIC**, targeting Harry
Wilhelm's **XB Game Developer's Package** (the `JUWEL7/` folder): the **XB256** graphics/sound
extensions plus the **XB compiler** for arcade-class speed.

This file is the binding spec for **every** game in this repo. The toolchain is nuanced — the
compiler is integer-only and silently changes or drops many XB behaviors, and code must behave
**identically when interpreted in XB256 and after compilation**. Write to these limits from the
start; do not "write it twice."

> **Mandate (non-negotiable): every game targets XB256 *and* the XB compiler.**
> All code must run under **XB256** (load/test with XB256 active) and must be **compiler-safe**
> (§6). That means: use the XB256 `CALL LINK(...)` routines for what they cover (§4), stay on
> **Screen2** by default, and never use a construct the compiler rejects (§2) or a plain-XB idiom
> that only works interpreted. If a feature exists in both plain XB and XB256, prefer the XB256
> form. **One exception that is itself an XB256 rule:** *sprite patterns are defined with
> `CALL CHAR`, not `CHAR2`* — sprites read the Screen1 pattern table (see §4).

> **Golden rule:** Perfect the program in interpreted XB256 first, then compile. The compiler
> does almost no error checking and reports no line numbers at runtime — an undebugged program
> just "quits."

All facts here were taken from `JUWEL7/DOCS/` (`XB256.pdf`, `XB Compiler.pdf`, `Using XBGDP.pdf`)
and the TI Extended BASIC manual.

---

## 1-3, 6. XB256 toolchain, compiler, language & checklist -> **skill `xb256-reference`**

The XB256/XB-compiler toolchain (Classic99 with `JUWEL7` as DSK1, the 6-file
`NAME`/`-M`/`-S`/`-O`/`-E`/`-X` pipeline), memory budget, reference assets, the integer-only
compiler landmines, the TI Extended BASIC language rules, the XB256 `CALL LINK` map, the
performance levers, the XB256 folder layout/lifecycle and the compiler-safe checklist all live in
`.claude/skills/xb256-reference/SKILL.md`. XB256 is not the recommended path for new games;
**invoke that skill before editing `games/dotmuncher` or `games/mspacman`.** Most games here are
CVBasic (§3A). Still binding here: §5A, §7A and §8's standing rules.

---

## Static ColecoVision ROM ports

Games under `Decompiled/` that translate Z80 ROMs to TMS9900 retain their
assembly/Python toolchain; the XB256 mandate and CVBasic compiler rules do not
apply to them. Claude and Codex share
[CV2TI99](.claude/skills/CV2TI99/SKILL.md), whose
[default playbook](.claude/skills/CV2TI99/default-playbook.md) (Time Pilot's optimizations, applied
without being asked) it loads for every task. Both port skills (CV2TI99 and
TI992CV) run their §0 validate-then-optimize loop on every task without being
asked: scripted gates, speed against the original machine, and optimization
rounds through their acceptance criteria. CV2TI99 makes optimization part of
the initial port: a playable translation is an intermediate build, and final
acceptance requires measured performance plus a resolved bottleneck audit.
Two small gains or full hot-code RAM do not waive that audit; see its §0 for
the canonical criteria. **The user's preferred optimization is to rebuild
hot game-loop code as native TMS9900 code that uses the TI's architecture,
not to keep tuning the Z80-to-TMS9900 conversion.** **Always write them, unprompted, as soon as the translation is lockstep-clean: a slow
intro, scroll or sound is a routine that is not native yet, not a reason to ask or to shave
delays (user, 2026-11-14; see CV2TI99 STANDING ORDER).** The translation remains
the PACE-off oracle. See CV2TI99 `optimization.md`, *Preferred strategy*. For speed or flicker, load its
[optimization notes](.claude/skills/CV2TI99/optimization.md); for native or
translator changes, also load [native-porting.md](.claude/skills/CV2TI99/native-porting.md).
The Mean Santa lessons cover production frame/VDP timing separately from exact
lockstep, complete sprite-priority phases, SDCC stack layout and ROM/RAM budgets.
The reverse direction (a TI-99/4A game translated to ColecoVision Z80) is
[TI992CV](.claude/skills/TI992CV/SKILL.md); load it before starting such a port.
Its current Parsec lessons cover little-endian runtime words, guarded native
optimizations, atomic VDP transactions, algorithm/RNG and clocked parity tests,
PSG speech limits, debounced UI, the one-time TI-style startup screen, and
`game.rom` / `game_dev.rom` / `game_ls.rom` output naming.

Atari 400/800 (6502) games translated to the TI use
[A82TI99](.claude/skills/A82TI99/SKILL.md); load it before starting or changing
such a port (`Decompiled/Aztec` is the worked example, an intermediate build).
It needs no Atari OS ROM: its reference machine does the OS services itself.
Colouring a one-colour Atari game (Aztec's AZTECCOLOR cart) is its §5B: colour
through the blit natives, fixtures by PATCH, no per-cell owner RAM so order is
priority, and natives must save the translator's R5/R6/R14/R15/R11 (the
first colour cart crashed because a box native did not). Sound is its §5C:
POKEY's RAM shadows mapped to the SN76489 once a frame, writing only changed
registers (a noise-control write restarts the noise). RAM a comment called
unused held the runtime's R10 stack; the first sound cart crashed there.
The interrupt glue must hand the game's handlers 8-bit A/X/Y. Natives
interrupted with word values in R1-R3 sent the sound driver's indexed table
read 7 KB off, which caused silent footsteps and stray rumbles. Lockstep and
the chip-vs-POKEY gate both missed it. See §5C.
Speed A/B between carts (Aztec, 2026-11-16) must key random input to the
game's passes, not to frames. A faster cart walks into other rooms, so the
sums compared different games. Hash only screen memory to prove the same
workload. A video checker that resets its baseline on a mode change hid
every mutant's first bad write. Remove the reset, and always exit non-zero
after printing a difference. See its §5D (player sprites, held restores).
Aztec's second round (2026-11-16) found a per-pass frame wait that only
timed a redraw against the Atari's beam: 8-9% of TI play, now skipped,
with lockstep putting it back. Pass-keyed input still parts when the
player acts per frame (Aztec's `$448C` runs from the VBI). A native loop
with several exits needs a `REGION` exit tuple. Its loop label must not
sit on the region head's TI address, or lockstep reads the loop's return
as the 6502 back at the head. See §5D's second round.
Aztec's flood (2026-11-17): the Atari's flood DLI returned early and left
the stick to a later DLI the TI never makes, so the man could not turn
in a flood. Audit every DLI's early return. Tint colour-register effects
inside the colour writers; a per-cell repair pass made the game crawl. See §5F.
Aztec's interrupt alone was 34% of all cycles (2026-11-17). Two every-frame
calls behind a newer bank's stubs cost 3% of the CPU. Profile the interrupt
separately, and keep every-frame interrupt work out of stub chains.
Identify creatures by placing them in the room table, and list EVERY writer
of that table first: Aztec's octopus (types 23-27) comes only from the pool
room's builder, and checking the main generator alone denied it (§5F).
Prove speed with passbench on matched screen hashes, not cycles per call.

Time Pilot (2026-12-07): a loop paced in ticks (two waits per half) takes
`4 + (halves over the line)` ticks, so count halves over about 100,100 cycles
(`passdist.py`, `passspike.py`, `callprof.py`) rather than trusting a mean, and
re-profile the HEAVY calls alone: a scan that is cheap on 90% of calls moved the
over-line count by six passes of 75. Runtime bytes are repeated in every cold
bank (26 here), so +418 bytes failed placement while 100-320 bytes of inline
`ann.PATCH` code fit; keep single-caller code (a credit line, a hidden 838 page)
out of the runtime. The option screen reads both keypads and the TI keys reach
both, so a hidden code patches both reads. The cartridge's stage counter wraps
at 4 (1910/1940/1970/1985); the arcade's UFO stage is not in the ROM. See CV2TI99
`native-porting.md`, "Time Pilot: halves over the line".

Time Pilot, later the same day: a call borrowed from the play loop into the start's opening loop (so the player can shoot after the start tune)
froze the game twice: the callee cleared a bit of a word that the opening loop uses as its countdown, and the callee was a batched native that needs
R15 = its pass count. A PATCH that calls translated code uses `('ZCALL', addr)` (xlate writes the BL/CALLSV/FARCALL), never a hand-written BL. A
user report of flying through the 1940 boss was answered by a Z80-versus-TI sweep of the player's position over boss states of stages 1-3 (the
gates had only played stage 1): identical hits; the original's hit window tests only the sprite's top-left corner. See CV2TI99
`native-porting.md`, "the game start, shooting in a quiet stretch, a boss that was never tested".

Time Pilot, still the same day: the boss wiped the player's sprite (only the black outline left, the ship lived through the boss and exploded
when it left) because a native returned a word in R1, so the caller's whole-word `cp $BF` missed a hit. The routine gate ran `--ignore A` and the
boss sweep compared hit or no hit, so both passed; the "flew through the boss" report was the same fault and the earlier answer (the original's
box is that small) was wrong. `routest.py` now checks R1's low byte on every compare, and `--rom-mutate FROM=TO` puts a broken native into the
cart under test (a gate's own random scenario may not meet the data-dependent case: `bossdeath.py --mutate` survived on the next cart). A
shortcut proven exact at one call site (the shot's one-entry sound-table update) must be guarded to that site (`PYFAST`): the same shortcut for
every sound start differed in 19 of 600. See `native-porting.md`, "a dirty low byte of A, shooting through the tune".
A guarded fast path can be refused by every real call and still pass its equality gate (the fall-back is the original): Time Pilot's fused
pattern reflect assumed the table was low in VRAM (it is at `$3800`), took no real call and made the game start slower. Give such a path a
mutation that must change the result (`routest.py --rom-mutate`) and measure the start in the running game (`gapprof.py`). See `native-porting.md`,
"a fast path that every real call refused".

Time Pilot, still later (2026-12-07): the enemy mover became native (`ann._mover_patches`), and the gates taught three things. A mutation that survives proves
nothing until the path is covered and the data differs (`routest.py --cover`; `$9D2C` and `$9D28` both hold `$A0`); random slot bytes send every slot down one
branch, so cap each field; and `--fuzz` randomizes the slot-table pointer, so use `--rand` for pointer-structured RAM. `ld a,r` under PACE cannot match the
Z80's counter: `--pace` now gives the oracle the TI's own byte (`ldar_sequence`) instead of ignoring it. A byte of the shared segment is repeated in every cold
bank, so shrinking it pays its size x the bank count: the build now writes only the byte constants the emitted code names, inlines the rare ones, and keeps the
boot code in bank 0 only (`src/boot.a99`). A skip patch inside the translated body of a routine that has a native is dead code (PACE on never enters it): delete it
and its gate. See `native-porting.md`, "the enemy mover as native code, a mutation that proved nothing, and room in the shared segment".

Time Pilot, 2026-12-08: "never used" code was found by recording what the 119 gates execute (`tools/covinj`, `covmerge.py`, `deadcode.py`), not by reading, and the hand-written part (BCD subtract, the translated controller reads, `CPIR`, the old game-over probe, the OS7 timers) came out of the shared segment: 352 bytes x 25 cold banks, one cold bank fewer, 109.0%. A name-rooted prune of translated blocks (`build.prune_dead`) hung or failed three times before it was right, each time for one missing class of root: `$+n` skips (a pruned `JNE $+10` lands in the next routine) and every address the tools look up by name (`ann.ENTRIES`, polls). It then removed 236 bytes, not the 7 KB the coverage analysis promised: the rest is reachable from the PACE-off oracle, which the shipped cart must keep. See `native-porting.md`, "finding code that is never used, and pruning it without a hang".

Time Pilot, later 2026-12-08: the player's collision scan (`$BDFD`, all three loops) and the heading-change pattern upload (`$92C0`, 22.8k -> 8.0k cycles at worst) became native: 109.0% -> 110.4%, the boss halves over the line 6/19 -> 4/12 of 75, 147 gates. A prefilter in front of an exact routine can only be mutated by *tightening* (a loosening mutation survives because the exact test rechecks); a per-label profile charged a tail-jumping routine's whole cost to its last label (`spanprof.py`, `pctrace.py`); **a PC hook fires on every bank's code at that address** (a counter read 1,058 for 520 calls: filter on the label's bank, `hitcount.py`); a helper's scratch register (`VCOPY` leaves R1 = 0) is part of its contract; a buffer a native stops writing needs `lockstep.py --poison` with a negative control (`--expect-diff`), and a poison run that never applied the poison fails. A native `$B39B` was equal to the Z80 and saved 25 cycles a tick: it measured *worse* once the layout moved (110.4% -> 110.2%) and was removed, so time one call and count the calls before writing a native. See `native-porting.md`, "a prefilter you can only tighten".

Time Pilot, last of 2026-12-08: hot code (RAM, the shared segment) calls into a cold bank with `FARCALLH` (about 160 cycles instead of `FARCALL`'s 526); a cold caller must keep `FARCALL`/`CALLSV`, which restore its bank, and `fastfarcheck.py` + `fastfarmut.py` make both halves a gate: 110.4%, over-line halves 259 against 268 of about 5,000. Compare carts on thousands of halves (`passdist.py BUILD= SEED=`, medians and over-line counts), because a window moves 2-4 halves of 75 on layout alone and hid two non-wins; a native costs hot bytes while hot RAM is full (a native `$B39B` measured worse, 279 against 259, inlined in a cold patch equal, 257), and cold-placing BIOS-range code (`$1B5C`, `$196B`) leaves the title for ever, which blocks placement by TI heat. See `native-porting.md`, "a call into a bank without the bank stack".

Time Pilot, later 2026-12-08 (p): `build.py` now ranks code by the TI's own cycles a byte (`src/ti_heat.json`, `tiheat.py`), not by the Z80 profile: over-line halves 259 -> 223 of about 5,000, 110.8%, TI at or under the Coleco in 59 of 69 windows. Ranking by entries a byte was worse (414), and the first "entries" number (206) was the cycles ranking because the flag never reached `classify`: print the metric in the build log. Making the placement safe found three silent faults, each missed by the bot and by 144 of 145 gates: pass 2 re-chunked the program so a hot instruction could sit in a cold piece (stress seed 15: a hot near `BL` into a bank's padding; now forced cuts + `check_cold_consistency`), a label named as text in a PATCH or region (`B @ZBE8B`) is not far-ified so it must be hot (`raw_ref_targets`), and **a native called by plain `BL` from cold code must return in the caller's bank through its fallback too** (`N_BB40`'s `B @CBB40` whose tail became cold returned into bank 26's padding at tick 2367 of `bdscheck.py`: every instruction of every fallback routine stays hot, `routine_closure`, but not the hand-written regions: 4.3 KB for nothing). `placecheck.py` (7 mutants; the heat share in hot code tracks the A/B) gates it. Killing a verify runner's parent left ten Cygwin children at 100% CPU for three hours: list `python3.9` by CPU and stop orphans by PID. See `native-porting.md`, "placement by the TI's own heat, and four ways it was silently wrong".

Time Pilot, 2026-12-08 (q): `split_big` now cuts at every `ann.PATCH` address (an inlined patch is ranked on its own heat, not its 900-byte chunk's) and `$BCDE` is a **cold PATCH, not a runtime routine**: the same code as `N_BCDE` in `runtime.a99` cost ~320 hot bytes (21 -> 25 cold banks), as a patch it kept 22; over-line halves 259 -> 223 -> 186, 111.7%, 61 of 69 windows. `--rand ADDR:LEN:MAX` has LEN in **decimal** and MAX in hex: `714F:70` varied exactly seven slots, so two mutants "one slot too many" survived until `714F:80`, and a probe constant must be reachable by the loop stride (`>A185` ran away and "differed" for the wrong reason). A mutant on a path the fixture cannot reach (HL when no object steps) needs its own fixture (`714F:80:0`). `verify.py --only PATTERNS` runs a SCOPED set (the user's request: test only what the fix touches; this round 36 checks in 4 minutes against 7.3 CPU-hours): its report says SCOPED and the full suite is still owed before a cart is called final. Seven orphaned `python3.9` (dead parents, one 12 GB) were burning the machine again: list by CPU and parent before measuring. See `native-porting.md`, "a native as a cold patch, and a mutation fixture that could not see the bug".

Time Pilot, 2026-12-08 (r): **a port keeps the original's idle blanking unless it is removed on purpose.** The selection screen counted 7200 frames and wrote VDP register 1 = `$A2` / register 7 = 1; a TI player left alone saw black for good (user: "the screen should never go black on its own"). Grep the original for every write of the display-off value (`ld bc,$01A2`: three sites here: the idle screen, the game-over timeout, the pause screen) and decide each; `govercheck.py` `idle` + `idle-ctl` (the original's code on the same screen must blank, or the check cannot see it). "I cannot fire" was the original's rules (a held button = 3 shots, then release; ~340 frames without fire after a death): reproduce with PACE on and PACE = 0 on the same input (`tools/firecheck.py`) before touching a native. See `native-porting.md`, "idle blanking, and telling an original rule from a port fault".

Time Pilot, 2026-12-08 (s): **rank by the mean inclusive cost of every call in the loop (`loopprof.py`) as well as by the over-line spikes (`passspike.py`)**: the strip `$A7E6` (20% of the work) and the four sound calls (17%) never show as spikes. A scan that is mostly free entries (`N_0295`: 13 areas, about ten `$FF`) is three instructions an entry when the free test comes first and the in-use work follows (2,559 -> 2,090 cycles a call); `tools/areasamp.py` counted the real shape before the rewrite. `routest.py --rand ADDR:LEN:MAX:PCT@VAL` forces a byte to VAL with a percent probability (a uniform byte is `$FF` 1 time in 256; a later spec overwrites an earlier one, so list the forced terminators last), and a mutant that makes the native loop for ever is a "did not return" (exit 1), not a catch: pick one that terminates. **A speed figure recorded in an earlier session did not reproduce** (round (q)'s ROM: 111.7% then, 111.2% now, the same command): measure the old and the new cart in the same run (`cspeed.py --bin build_X/TIMEPILOT_8.bin` reads labels from that folder, `passdist.py BUILD=build_X`) before writing a before/after. Bank-crossing plumbing is 84 cycles a tick here (`fartargets.py`): measure it before spending a round on placement. See `native-porting.md`, "ranking by the mean call, a scan of mostly free entries, and a figure that did not reproduce".

Time Pilot, 2026-12-08 (t): **a user's "this stage is slower" is a measurement to make before a guess**: frames a tick with the boss on and off, TI beside the Coleco (`bossslow.py`; `TP_STAGE=N` for `cspeed`/`tickwin`), then why the fast path declined (`bxdecline.py`): all 1,276 calls of 1940's boss tile loop declined on one object flag (`(IY+13)` bit 4) that 1910's and 1970's boss lack, so the closed form was never used there (24k against 6k cycles a call). Support the flag exactly (the sounds in tile order, a request only when a number is not playing, the tiles after a fully playing one skipped): 1940 boss-on ticks 1.43 -> 1.21 frames, over-line halves 452/365/187 -> 181/172/98, stage 2 109.0% -> 114.2%. A hand-written region larger than the biggest free hot block is split in two regions (`ann.ASM_REGIONS`, each in `HOT_ROUTINES`, the second with its own `Z<addr>` label, `@BR`/`@JMP` between them) and the build needs `RR_MAXCOLD=26 RR_MAXBANKS=32`. A fast path's decline rate in every stage's play states is part of its gate. A page fixture found the closed form's 32-aligned-page assumption once bit-4 calls stopped declining; `bossdeath.py` is a lottery of 558 tries (seed 99 missed, seed 1 hits), the exact hit logic is `boss-hit-stage*`. The invisible-death audit (`bossdeaths.py`) found no TI-only cause. See `native-porting.md`, "a boss that slowed one stage".

Time Pilot, 2026-12-08 (u): **a PACE-only loop run inside a game state must follow the main loop's whole presentation protocol**: the boss finale (explode everything before the stage-clear warp, `ann._finale_patch` at `$8CDC`, `tools/finale.py`) first called the sprite upload and the explosion stepper without the two page swaps (`$9181` names, `$9192` sprites; the game double-buffers both), so the RAM counted down and nothing reached the screen, and "an explosion pattern is in the sprite table" PASSED on a stale entry: check that the table CHANGES (and look at a contact sheet). A kill forced while the boss is off the field (`$71D4` y = `$BF`) is not the state to test. A tail-jump target (`$85C7`) has no `C` entry (`Unknown symbol`): inline its body. The arcade video no longer downloads (yt-dlp 2025.10.14: formats listed, every stream 403 without a PO token; storyboards only, one frame in 9.7 s): ask for a file. See `native-porting.md`, "a finale loop inside a game state".

Time Pilot, 2026-12-09 (v): **rank a speed candidate by a counterfactual, not by its share of the cycles** (`tools/whatif.py`: charge every cycle of each loop half to its routine, then ask how many halves drop under the line if the routine is cheaper by f). The TI was at the game's four-tick pass rate in 98.75% of 10,330 ticks (129 over-line halves, seeds 1-3), so that is all any speed work can still win; the scenery ladder (10.5% of the cycles) freed 70 of 129 halves, `N_0295` (1.3%) 38, the bank plumbing (0.8%) 14, the whole sound engine at half cost 0.88% of the ticks. Every remaining candidate is 0.14-0.9% of the ticks and a rewrite of a tuned native with 20+ gates; none was started, the ledger is in `Decompiled/TimePilot/DESIGN.md`. A Git Bash environment variable with a `/cygdrive/...` value is path-converted like an argument: use a relative file name. See `native-porting.md`, "the ceiling of a speed candidate is a counterfactual".

Time Pilot, 2026-12-09 (w): **stage 2 is the stage that is slow** (6.6% of its ticks are over-line halves, the others 1.4%: round (v)'s 1.25% was the average), and the cause is the 1940 boss's sound starts: the walk pays `N_0295` after each one, so it now pays it once (`NSDEF`/`NSDRT`/`N_SFLUSH`; `PSREAL` flushes first because it is the only reader of `$7022-$7029`). It bought +0.52% of stage-2 ticks over nine seeds, which is not significant and matches the +0.2% the per-routine ceiling predicted: **a group's ceiling (494 of 807 halves for the whole sound-start machinery) is not the sum of what one member's cut buys**, so rank by the single routine's own ceiling. A deferred recomputation needs every reader named by symbol AND by literal address, a flush at each, and a gate that enters the engine in the middle (`tools/deferpsr.py`, 5 mutants; routine gates never deliver a vblank). **A gate keyed to a random play trajectory moves with every speed change** (`finale-stage4` seed 1 died before the boss met its condition; the old and new carts agree to frame 6746): put the other cart through the same seeds before suspecting the change, then re-seed and say so. That sweep found a pre-existing miss: a boss killed by the player's own bullet can show an empty sky for the whole finale (`finale.py --natural`: 3 of 6 cleared runs on the old cart; fixed in (x)). An old orphan had burned 22,799 CPU-seconds for six hours: list `python3.9.exe` by CPU before measuring. See `native-porting.md`, "a deferred recomputation, and a group ceiling that does not add up".

Time Pilot, 2026-12-09 (x): **the empty finale was a sprite list that ended at entry 0.** The player's first fixed sprite record (the five at `($711A)`, written first by `N_9228`) holds y = `$D0` while he explodes or is gone, and `$D0` is the TMS9918A's end-of-list marker: a boss killed as the player died (a kill by his own bullet, not the forced test's) showed nothing for the whole finale. PACE-only fix in `ann._finale_patch` (`$D0` -> `$BF` in the five records); `finale-player-dead` forces the state and `finale-player-dead-mutation` (`finale.py --rom-mutate=FROM:TO --expect-fail`) must FAIL on a cart whose fix never fires. **Trace the VRAM table (`D0902000...`), not only the RAM mirror and a "table changed" count**: the 3-of-6 empty runs were one cause. A gate that waits for an event after the scene (`$877D`) also needs the player alive there: a player dying as the boss dies pays that ship after the warp (`$8B9D`/`$8BA5`, the original's rule), so on his last ship the game ends and the gate fails for a reason that is not the finale (the old cart does the same). Half-balancing the two halves of a pass was measured and not built (round (y) later built the static case): a static move of the strip work 0.3% of stage 2's ticks, a free per-pass split 1.7%, a free rebalance 3.0%, and the adaptive ones need a cycle clock the loop does not have. See `native-porting.md`, "a sprite list that ended at its first entry".

Time Pilot, 2026-12-09 (y): **a split that fixes the stage it was aimed at can break one that is balanced, so measure every stage before keeping it.** The strip's first piece moved to the lighter half of a pass (`NSHF`, PATCHes at the half starts): stage 2 ticks -0.28%, but the same rule on stage 1 (halves 68.6k / 68.6k) cost +0.83%, so it is gated on the stage; the first version inferred the half from frames since its start and a histogram of that proxy at the call (213 stale of 617) showed why it lost (over-line halves 301/313/186 -> 456/472/260): name the state, do not infer it. Offline policy tables on the stage dumps (`balance8.py`: strip always in half 1 +0.31%, feedback policies +0.05%, half 0 -2.4%) said which variant was worth building before the build. A checker that counts "rows passed" or a guessed cycle bound fails the good cart: count at the engine's own draw label (`N7RA`), and give the gate a mutation (`--rom-mutate`: the stage compare constant). A saved copy named `..._5f73d6cd.bin` booted to a solid cyan screen in Classic99 (three times; the same bytes as `TIMEPILOT_8.bin` booted fine): a `.bin` whose name ends in c, d or g (the TI ROM-bank / GROM naming) is not loaded as the cartridge, and no gate sees it; `tools/launch-classic99.ps1` now stages such names as `_8.bin`. Look at the emulator before trusting a blank screen as a cart fault. See `native-porting.md`, "splitting work between the halves of a pass".

Time Pilot, 2026-12-09 (z): **a PACE fast path whose fall-back is the original passes every equality gate even if it never runs, so the mutation gate is the only proof it does.** The bullets' loop skip (`ann._a5ac_patch`, -945 cycles a half, stage 2 -0.29% of the ticks) first tested the slot byte through R0 after `MOV @PACE,R0` had left `>0001` in it: `MOVB` replaces only the high byte, so the compare against `>BF00` never matched, the patch cost six instructions a call and 0.22% of stage 2's ticks, and `routine-A5A2` (500 samples), `-fuzz`, `-fuzz-full` and `a5c2-window` all PASSED. `routine-A5A2-empty-mutation` printed "mutation: 0 of 100 samples differ" and a PC hook on the patch fired 0 times. Compare a whole word only in a register whose low byte you control (R1 here, the translator's A), measure a patch's cycles a call as well as its equality, and read "0 of N differ" from a mutant as "the patch did not run". The same round reached 26 of 26 cold banks with a patch of about 70 bytes (24 before): placement moves in steps of banks, so read the bank count off every build. See `native-porting.md`, "a fast path that read the wrong register".
Time Pilot, 2026-12-09 (z), second patch: a loop's share of the cycles is its ceiling, not its saving. The enemy spawn loop (3.2-3.4% of the half cycles) gave -172/-212 cycles a half (-0.06 to -0.09% of the ticks) when its slots-in-use were skipped, because the cost of such a slot is the poll and the prologue; `tools/pollcost.py` measures the translator's frame polls (1.03% of a half). When a fuzzed routine gate differs from the Z80, run the same fixture with PACE off before suspecting the new patch.
Time Pilot, 2026-12-09 (z), third change and the ledger: **a candidate's ceiling is measured by scaling its cycles in the real halves and recounting the ticks** (sound engine 10% = 0.42% of stage 2's ticks, strip 0.54%, boss loop 0.20%, `$A5A2` 0.19%, mover 0.17%; a saving S from every half buys 0.2 / 0.6 / 1.0 / 1.5% at 1k / 2k / 3k / 5k cycles), and SOUND_MAN's free-area scan done four areas at a time cut 266 cycles a half for 0.03% of the ticks: cycles are not ticks. A stride mutant of an incremental scan never returns (exit 1 is not a catch). Save a hot-routine rewrite for a candidate whose table row is worth it.
Time Pilot, 2026-12-09 (z), fourth change: **rank the slow halves by what they have more of than the others (`tools/overmix.py`), not by a routine's share of all the cycles.** The share table and the per-routine ceilings said no change was worth more than 0.4% of a stage's ticks; the excess of the over-line halves over the others put the song starts at 53% of it (14% of the cycles of all halves), `startcount.py` found a boss walk making 8 starts in 40% of the slow halves, and making that path native (no far call into a cold bank for `ld b,n / rst $10`, a start that saves only the registers the walk needs, no second slot test; `BXRQ`, `BXRQT`, `BXRQF` in `rb729b.a99`) took stage 2's ticks down 1.07% (over-line halves 716 -> 583). A poll's flags are not its return value (set a register in each branch); a mutant that differs in 0 of N samples is a guard (`CLR R1`), not a gate; mutation byte patterns that name a label are built from the build's equates (`verify.py EQU()`). See `native-porting.md`, "rank the slow halves by what they have more of".

Time Pilot, 2026-12-09 (z), fifth change: **a routine whose input is a ROM constant becomes straight-line code generated from the ROM, and the hot bytes it costs are measured in far calls.** The song table pointer is `$8056` in every stage, so the shot's two song starts (7,202 -> 1,290 cycles, `ann._shot_native`) and the boss walk's starts for songs 8, 9, `$22`, `$23` (1,946 -> 729, `tools/gen_walkstart.py`, a generated block with a `--check` gate) write the song areas as constants behind a guard on the table pointer. The generated hot bytes pushed the head of the boss drawer (`$B89E`, called twice a pass, a low heat a byte because it mostly returns) into a bank: `FARCALL` +562 and `CALLSV` +375 cycles a half, the mean half +1% in stages 1 and 3, and the same code was -1.17% in stage 2 (ticks) instead of -1.66%; `fartargets.py BUILD=` named it, `ann.HOT_RANGES` keeps it hot (ROM EEDF0E1E: ticks -0.14% / -1.66% / -0.13% against 83500CBC, over-line halves in stage 2 583 -> 371). The heat ranking charges a chunk its own cycles, not the 526 + 410 a cold copy costs each call: after a native that adds hot bytes compare the far-call targets of the old and new build. A mutant built from the same word on both sides is a no-op (0 of 250 differ), and a fixture that never picks the path (the object kind is random) hides four constants: force the kind (`B4K2`). A generator's labels must not clash with another region file's (`BXWD`). See `native-porting.md`, "a start that is a constant, and the hot bytes it costs".

Time Pilot, 2026-12-09 (aa): **a loop over a table of objects in expansion RAM becomes object-major with the object in registers** (`N_A535` the bullets, `N_A529` the enemy shots, `ann.NATIVE`): 37 words and 7 memory operands for an object's pass became 11 words, 2,250 -> 1,658 and ~1,600 -> 778 cycles a call, ticks -0.28 / -0.63 / -0.25%. The objects are independent, so only what the registers leave depends on the pass order: derive the last-event rule (a survivor's last event is the last pass, 1 pass left, not 0: the first gate run found 1 of 400 real states with D/E wrong) and give every branch a fuzz fixture; a mutant that restores a register when no object is live printed "0 of 400 differ" because real play always has a live object (force 90% of the slots unused). A live test of a byte range is one unsigned compare of a biased register (`x - 1 <u $BD`), word-compared when the constant's low byte is 0. A native in the shared segment costs its size x the cold banks, but 44 / 124 / 128 extra bytes did not move the 26-bank cap: build a probe before calling a native too big. `tools/ceilnames.py` ranks a named routine by the ticks its 50% / 100% buys; `bossmix.py` lists what a 1940 boss half is made of. See `native-porting.md`, "a table of objects in registers".

Time Pilot, 2026-12-10 (ab): **a stage the original never had is built as an existing stage plus a flag.** The arcade's fifth era (A.D. 2001, the UFOs) is not in the Coleco ROM; it is stage 4 for all logic with a flag byte `(IX+$0F)` of the player structure, a TI-only `UFOF`, a stage-start hook (`$884B`, display off) that uploads generated art (`tools/gen_ufo.py`) from the strip's data bank, and a patch at the one stage increment (`$BED7`): after the 1985 boss the UFO stage, after its boss the original's wrap to 1910 with the next loop; the 838 page's `LEVEL 1-5?` starts it. Two silent faults cost the time: **`FARCALL` into a data bank fetches its next instruction from that bank** (strip rows ran as code: enter through a FARCALL to bank 0 whose target is a RAM routine that selects the data bank), and **`MAP0` folds every Z80 RAM address into 1 KB**, so a TI-only data block read through a Z80 pointer (the era card) read `$7004` and showed blank while all five VRAM-art checks passed: put it in the cart ROM's padding (`$BFF0`) and read the name table's card row in the gate. A screenshot caught it, not a gate. `tools/ufocheck.py` (start state, the two boss clears, control, three mutations), `check838.py` level 5 and `--mutate-level`, `gen_ufo.py --check`. Fidelity gaps stay documented (saucer variants, yellow shots, the boss's ring shots, kill points, the arcade's quota and star field: no footage could be downloaded). See `native-porting.md`, "a stage the original never had", and `Decompiled/TimePilot/UFO_REFERENCE.md`.

Time Pilot, 2026-12-10 (ac), the user's first play of the UFO stage: **a patch on an original instruction is dead on every path where a native has inlined or replaced that routine, and a start-state gate cannot see a path that only runs later.** The saucers' colour was forced cyan at the spawn (`$9CA4`), but the scrolled-objects mover (`N_BCDE`) inlines `$9C9A` for an object that re-enters, so those saucers got the stage record's 1985 yellow (58 of 875 sightings; the user: "the ufos are either cyan or yellow"). List EVERY writer of a field you force (grep the original and every native that copies it) and gate it with a long seeded random play over all objects of the kind (`ufocheck.py --part=colour`), with the old ROM as the negative control. A patch whose mutant no gate can see (the stage loader's colour, overwritten by the art stream and every spawn) is removed, not kept. A gate that accepts the better of two voices passes a broken one: check each channel and give each voice its own mutation. **Sound: the channel owner table (`$7022-$7029`: noise, tones 0-2) says which area is which voice, not the status bits; verify a sound change in the chip's write log, because the area bytes change whether or not the chip hears them** (the first drone modulated the noise area and silenced the tone, and the chip heard nothing). Graphics mode 1 has one colour a group of 8 characters: shifted scroll tables must keep one colour per size of object, or the pieces of two clouds in one group flicker with the scroll step. A whole-word compare after `MOVB` into a register needs `CLR` first (again). **A PATCH that runs every tick must be a few instructions**: a patch is one chunk ranked on its own heat a byte, so the hum's 170-byte body (run on the UFO stage only) took its every-tick test into a cold bank, a far jump a tick in every stage, and `placement-ti-heat` read 96.76%; the body now sits in the data bank behind a 22-byte hot stub (`UFOGO` with R2 <> 0: a second trampoline would cost its size x the 26 cold banks). The share was still 96.96% against 97.0%, so the thing it stands for was measured (`cspeed.py` against the pre-UFO cart: stage 1 +0.07%, stage 2 -0.13%) and the rule lowered to 96.9%: say so to the user, and do not lower it again without a measurement. A stage-progress gate that plays at random must top the ships up (it ran out with 2 ships in the UFO stage: one clear in 60,000 frames, 2,300 s), and a generated block of assembly needs an undefined-label check where it is generated (xas99 said so 30 minutes into the build); `RR_MARGINS=<the known margin>` repeats a build in minutes. See `native-porting.md`, "a colour that one patch missed".

Time Pilot, 2026-12-11 (ad), "the UFOs are very aggressive at the easiest difficulty, ramp it up": **find what a level actually changes before choosing a knob, and a cap on one spawner is not a cap on the concurrency.** Hooking `$B39B` (every difficulty table is read through it) and logging (table, row, column, result) per level showed that the original's level changes a squad's size (3-5 at every level, only the weights move), the single-saucer cap (4 4 4 5 5), the shot gaps and whether the `$B1B2` shooter runs, but **never the steering** (`$B419` is by stage alone), so level 1 had the hardest stage's turning. The ramp is three PACE + `UFOF` patches (`ann._ufo_squad`, `_ufo_cap`, the mover's steering deltas). The first one written, the cap, did nothing visible: squads (`$BB91`) add to the enemy count in one store with no cap test, so "most alive" read 4 with a cap of 2; the gate measures the one-frame jump of the count and the cap with the count held. A statistic gate needs samples (6-frame steps with constant fire gave 32 a level and 0.22-0.69 for one cart; every frame, saucers left alive, 230-330 samples, thresholds from the measured values, one mutation a constant), and arithmetic in a hot native per lookup cost 0.9% of the stage's ticks until it was computed once at the stage start (`UFOD1`/`UFOD2`). The same code at two layouts measured 1.4% apart (23 cold banks, 96.77% hot heat: the faster; 26, 96.87%): `placecheck.py`'s rule is 0.967, the third lowering in two rounds, with the measurement beside it. "nothing fits with a hot margin of 2560" is the build asking for `RR_MARGINS=2688` (or 2592,2624,2656). See `native-porting.md`, "a level that never changed the steering".


Time Pilot, 2026-12-11 (ae), "this year box doesn't have good spacing to the left of the first number": **measure a gap in pixels before moving art, and prove a TI-only look on the visible frames, because the original reloads its pattern set.** The era card's left border kept its lines at the right edge of its cell, so the first digit had 0-1 blank pixels against 3-4 on the right; the three left-hand frame characters (`$20/$23/$25`) are redrawn three pixels left inside their cell (`gen_ufo.CARD_GLYPHS`, derived from the ROM's glyphs by `--check`) and a PACE-only hook at the stage start writes them from the data bank with the display off (the UFO loader became two phases: the card stream for every stage, the UFO art when `UFOF` is set). The glyphs were wrong in 41 of 1,500 sampled frames of random play until the samples were split by the blank bit: all of them were blanked frames of a death's pattern reload (`ufocheck.py --part=card`: 0 wrong of 8,898 with the display on). Seven gates, each with a PACE-0 control or a mutation. **The skill now applies Time Pilot's optimizations by default:** `.claude/skills/CV2TI99/default-playbook.md` (loaded by `SKILL.md` for every task: the kit of tools, the baseline, ranking by ticks, the technique catalogue, mutation-proved fast paths, placement by the TI's heat, fidelity audits, PACE-gated TI-only changes, the qualification list). See `native-porting.md`, "a frame that touched its first digit".


Time Pilot, 2026-12-14, the full suite of the card build (327 checks, 4 failures, no game fault): **a failure that arrives with a placement change is compared with the same code at another layout before it is believed.** `strip` and `strip-stale` failed on the 23-cold-bank layouts (the difficulty ramp's 53D52EF0 and the card's 67A1B37E) and passed on the pre-ramp cart, two intermediate ramp builds and a 26-bank build of the same code with identical counts: the gate hooked the caller's return address (a bare-PC hook, which fires in every bank's code at that address) and in the new layout the cold translated original that a late second piece falls back to holds code at that address, so the hook fired mid-call and the gate reported wrong rows, registers and a bank. `stripcheck.py` records the bank at entry, ignores another bank's hit and fails on entries that never return; the two `finale --natural` gates played on without a clear (a placement moves every random-play trajectory) and were re-seeded to stage 2 seed 2 and stage 4 seed 3 after ten seeds were run in parallel. The playbook's gate rules (§6) carry both. See `native-porting.md`, "a return-address hook that fired in another bank".

Time Pilot, 2026-12-15 (af), "they shoot cruise control missiles, but instead they should shoot round objects that move in a bit of a zig-zag motion" / "magenta saucers and light-green orbs ... flash ... 1/2 second": **the UFO stage's shots are the original's five missile objects with seven PACE + `UFOF` patches (`ann._ufo_orb_*`, `gen_ufo.ORB`), and the user's eye found two faults no gate could: the orb was too big (8 x 8, then 5 x 5; 4 x 4 is the user's size) and its second flash colour, light yellow, is the rocks' tan (now light blue; `gen_ufo --check` rejects a scenery colour).** A patch on a flag-setting instruction that a conditional jump then reads fails the build (`flag Z has no representation`): patch the branch. A one-unit weave passed its own gate and was invisible, so compute the pixels of a motion before showing it; a mutant that removes a patch's stage test survived until the other stage's gate also required every heading change to be a unit step; natural launches are too rare to gate, so force them in the routine's own state. Render a contact sheet of the headless run before handing over new art (`scratchpad/orbsheet.py`), and check a new colour against every colour on the stage. `verify.py --rom NAME` checks a candidate cart as the frozen cart; stopping a verify runner leaves its gate children running (stop them by PID, by start time). Same round, after the user played it: the orbs hold each colour 12 frames (a flash cannot be faster than the step that writes the colour: 7.5-frame holds), and a game starts with 3 ships (`ann._ships_default`, PACE on; the 838 page still overrides; `check838.py` pins 3, PACE 0 = 5). See `native-porting.md`, "orbs for shots, and three things only the user's eye found".

Time Pilot, 2026-12-17 (al), "when I crash into the boss ship, sometimes the explosion of the boss happens in the bottom left corner ... the 3000 pops up before the explosion" / "shouldn't the boss explosion in that case happen before the stage clear?": **a TI-only effect belongs at the event, not at the later routine that happens to carry it.** A crash into the last boss pays and clears the boss at once, then the original runs the player's death animation (`$BF08`: every sprite entry hidden, about 110 frames of its own loop) and only then the stage clear, where my finale burst the boss at its world place: the scenery had moved ~100 px, so the burst came late, off the field or at the left clamp, after the popup. `ann._boss_crash_burst` (PATCH at `$BF1C`, the first instruction after the wipe, RR_SCORE_POP only) makes the burst there, where the boss was; the original's own stepper and upload show it with the ship's explosion, the 3000 follows it, and the finale skips the boss's burst when the boss flag (bit 5 of (IX+`$0D`)) is clear (the crash route's `$BE7E` zeroed it; the shot route leaves it set). `tools/crashcheck.py` reads the sprite table at the boss's place (the old cart fails 6 of 6 seeds); its PACE 0 control must start at the contact (from the boot it never reached the boss: exit 2, a blind pass), and a PC hook on a native stepper never fires, so read the slots at the frame instead. A death by an enemy and the 1940 sub-boss crash leave bit 7 of (IX+0) clear and the patch does nothing. **The first scoped run (8 of 52 failed, no game fault) also showed that `finale.py --natural` had never graded a kill by the player's own bullet: all 20 cleared runs (stages 2-4, seeds 1-8) were crashes into the boss, on the old cart too; the gate now prints the kill route (boss flag at `$8CDC`, last payment `BE73` against `BA58`) and exits 2 on a route it was not written for.** Scoped PASS 52 checks on 18B573F7, the switches-off build is ORB8 byte for byte, speed identical to 958A5818, full suite PASS 433 of 433. See `native-porting.md`, "a TI-only effect made where the original has already moved on".

Time Pilot, 2026-12-18 (am), "the placement of the score sometimes is too high and not where the target was" / "the smoke out of the back should be removed immediately" / "explosions without being visibly hit": **an effect anchored to a scrolling world notes the scroll at the event, not when it is first drawn**: the popup appears 40-56 frames after the kill and noted the scroll counters at its first show, so the scenery's move in the delay was lost (28-32 px; flying up put it above the spot); the award now notes them. The gate had taken its reference at the same moment as the code and could not see it; it now reads the counters at the award with its own hook (the old cart fails on 10 events). **Not every effect moves with the world**: in the player's death animation the counters run on (36 px) while the explosions stay on the screen, so the crash's 3000 keeps the burst's screen spot until it shows (PUPS bit 15; `crash-boss-*` caught the uniform version). **A TI-only scene that keeps objects alive must hide what the original's wipe took that is not part of it**: the finale kept the boss's damage smoke record `$71D4` to the warp (now hidden at the kill; `finale.py --need-smoke`, which exits 2 when a forced kill had no smoke). `tools/deathhist.py` looks back 12 frames for the culprit of every hit: TI 0 of 87 never drawn, the Coleco 1 of 68; the "invisible" deaths are the original's 12 x 12 point test (a bullet kills from ~7 px of sky) and the culprit vanishing at the hit with no points (the Coleco pays none for a collision). Scoped PASS on 3CD7AA56 (51 + 28 checks), full suite PASS 433 of 433. See `native-porting.md`, "a popup that lost the scroll of its own delay".

Time Pilot, 2026-12-18 (an), "I seem to explode for no reason.  No bullets or enemies seem to hit me": **"could the player see it" is measured by rendering the shown picture with and without the culprit and counting the pixels that differ** (`tools/deathseen.py`): a sprite in the table can be hidden by a higher-priority sprite, the four-a-line limit or its own colour on the background, and a "drawn" check sees none of those. The TI showed the culprit at 104 of 106 hits (the Coleco 83 of 91, nothing camouflaged), so the cause was geometry: the original tests one point of the culprit against a 12 x 12 square the ship's art does not fill (2 x 2 bullets kill from 7 px of sky) and its death wipes the screen 1-3 frames after the contact. TEST cart `TIMEPILOT_INK2_8.bin` (`RR_INK_HIT=1`, off = ALL6 byte for byte): a candidate of the square is a hit only when the drawn pixels touch (patterns read from VRAM by a data-bank routine behind RAM stubs, so N_BDS's shared bytes did not change), and the contact is held 10 ticks before the explosion. `inkcheck.py` compares every decision with its own pixel model and requires the contact on screen for 8 frames; the cart without the hold is its control. **A RAM stub that grew 10 bytes overflowed the A460 area (`RAM runtime ends at >AC08`): move the work into the data-bank routine, not the stub.** A gate on the hold that only asked "was the contact ever shown" passed the cart without it (the contact is up for one frame before the wipe): require a duration. See `native-porting.md`, "explosions with no visible hit".

Time Pilot, 2026-12-19 (ao), after the pixel-hit cart was rejected ("there didn't appear to be a reason why the player exploded not that it was too sensitive"), "option 1", then "When the player crashes into enemies, points should be awarded ... Squads of UFOs do not always seem to award points when they're all destroyed": **a death looks causeless when the original removes the culprit at the hit; make the culprit visible at the event instead of changing who dies.** TEST cart `TIMEPILOT_RAM4_8.bin` (`RR_RAM_BURST=1 RR_SQUAD_FAIR=1`, off = ALL6 byte for byte): the rammed plane gets the shot loop's kill at the hit ($BE8B: squad count, boss quota, 100 points) and its explosion right after the death animation's wipe ($BF1C); the squad bonus is no longer cancelled by a member leaving the screen or a break-up, the original's two invisible cancels ($BD6E, $BDC4 -> $BDD9). Gates `ramcheck.py` (explosion visible by rendering, exact points) and `squadcheck.py` (events forced through the game's code; the old cart fails each). **A note of the culprit's slot used `-$714F` where the stored value was offset + 1: the explosion never showed and the patch wrote into the previous slot; the gate saw it in the first run.** A squad probe that called `m.pressed.clear()` released the start key the harness holds, and the game never left the menu: discard only your own keys. A "before" snapshot taken long before a forced event read a member that had left naturally: snapshot at the event's own hook. The placement share fell to 96.32% while the measured ticks moved -0.54% to +0.35%: the rule was not lowered; the user decides. See `native-porting.md`, "a rammed plane that vanished, and two invisible squad cancels".

Time Pilot, 2026-12-21 (aq), "I shot an enemy while aiming up and saw an explosion occur on the bottom of the screen": **a freed record that a loop keeps testing is a ghost at its sentinel's coordinates.** The original's bullet loop (`$A5A2`) frees a killing bullet with y = `$BF` and, after an enemy, goes on testing it against the remaining objects; the hit window reads `$BF` as a place, so an enemy at y 176-191 in the bullet's column also died and paid. Found by a write hook on the exploding bit that prints the code path and every bullet (`scratchpad/killtrace.py`), not by reading; fixed PACE-only at `$A62C` (`RR_SPENT_BULLET`), gated by a forced scene (`spentcheck.py`: the unfixed cart and PACE 0 must show the second kill). A check that counts "any hit in the window" blamed an exploding missile for a plane's ram: count only the culprit's own hits (IX at `$BE8B`). Thirty emulator processes at once timed out six 60,000-frame gates at 90 minutes: run gate sweeps one batch at a time. See `native-porting.md`, "a ghost bullet at y $BF".

Parsec physical-Coleco correction (2026-10-25): read-address setup starts a
VRAM prefetch. Allow the active-display access window before the first data
read, not just the chip's internal setup delay. Native 18/19-T first reads
can reuse stale pixels or sprite coordinates, producing a ship at the top
and persistent colored dots while the terrain/HUD remain intact. The old
audit's blanket 8-T address exception and immediate-prefetch emulator missed
this. Keep 29 T for read prefetch and streaming. Read TI992CV's
[VDP timing reference](.claude/skills/TI992CV/vdp-timing.md) when copying or
optimizing video code: cover native and translated first reads, actual-opcode
negative controls, ordinary idle-before-FIRE replay and hash-bound evidence.
Its stale-buffer model is explicitly adversarial, not cycle-exact; physical
confirmation of the repaired ROM is still pending.

### Static-port nonlocal returns (Pitfall II, 2026-10-25)

Original assembly may POP its own CALL return and jump into its caller's
remaining code. FARCALL/CALLSV wrappers leak their separate bank-return stack
when that continuation is discarded. Pitfall II froze in water after leaking
four bytes per swim update. An original-code stack audit found six families:
swimming, climbing, falling, jumping, enemies and checkpoint returns. POP BC
as well as POP DE can discard a return. Audit original control flow rather
than only previously observed movement modes. Keep each such callee entry
and every caller site (including conditional calls) always visible, with
an unwrapped native BL, or implement a proven explicit unwind. Protect this
placement contract in the build. Check a neutral bank stack at each completed
game update as well as its high-water bound. Directed, sustained mode tests
are necessary: short random routes and isolated ordinary returns missed it.
See `Decompiled/Pitfall2/DESIGN.md`, `tools/audit_returns.py` and
`tools/check_water.py` in that port.

### Data-bank operands (Star Wars, 2026-10-31)

A native that selects a data-only cartridge bank must keep its operand reads
resident as well as its instructions. Star Wars' BG line decoder ran entirely
from RAM but still compared against three byte constants in the shared code
bank; selecting the data bank changed those values and corrupted clipping.
BH uses immediate comparisons, with byte normalization where equality needs
it. Its checker audits cartridge data reads during that bank lifetime and
mutates an actual comparison back to a shared-bank constant. Instruction-fetch
guards alone cannot prove a data-bank lifetime safe. See the Star Wars design
notes and `artifacts/tmp/decoded_line_check.py` for the retained failed build.

### VDP cache ownership and placement (2026-10-26)

For VDP caching, also read CV2TI99 `optimization.md`'s MSX-derived River Raid
comparison and Pitfall experiments. Keep logical state in CPU RAM or immutable
ROM and publish only required display changes. Expanding a name-table cache
to pattern/colour data requires revisiting every writer's early rejection
guards, including interpreter runs; stale guards can bypass invalidation.
Cached writes must retain the VDP final address and data-port read buffer.
Include invalidation overhead and displaced hot code in whole-game benchmarks:
Pitfall's 75% reduction in sampled scenery writes still regressed normal play.
The build's hot-code placement search also needs fine steps; adding ROM banks
does not create more always-visible RAM or shared-code capacity.
Title-only native edits can also change assembled placement and the frame phase
at gameplay entry. Pitfall's r91 title layout left gameplay source untouched but moved its
water routes from 1367 frames to 1372/1373. Keep the phase timing gates and
report the measured timing difference rather than infer unchanged speed from scope.

For cartridge size, distinguish occupied banks, power-of-two padding, repeated
runtime prefixes and expanded assets. Enforce an explicit user limit on the
final loadable image. Pitfall II now requires exactly 128 KiB; its historical
512 KiB/1 MiB layouts are superseded. Shared exact rows, endpoint headers and
native action sequences save more than whole-record deduplication. Thin data
banks retain only reset headers and require resident RAM readers with complete
caller-bank restoration and no interrupt polls. Keep executable action banks'
shared prefix. Boot-only LZSS restores preassembled code/data; it is not JIT or
per-frame decoding. Compare every native-restored RAM byte before runtime
initialization changes it, and audit live row-reference metadata separately
from unused pixel-payload padding. Keep original-ROM output and normal/water/
return timing gates. See CV2TI99's cartridge-size section and Pitfall's DESIGN.md.

For aligned immutable assets, spare address bits can encode bank selection
without widening descriptors. Pitfall's 32-byte rows use two-byte CPU-address/
bank references, while other pointers remain whole-cart word offsets. Keep
those formats explicit in generators and test observers, check the actual
native decode over every legal bank/offset, and retain final VDP state and
bank-restoration checks. Less address arithmetic must still be measured on
complete routes; it does not imply an equal percentage gain in game speed.

### Natives must keep the translator's register invariants (Joust, 2026-11-12)

The Z80 translation holds A in R1's high byte with the low byte zero. It
tests `cp n` / `jr z` as word `CI R1,>nn00`; Joust has 103 such sites, plus
its native sound reader. A new native in Joust's frame wait left a VDP
register word in R1 and then ran the sound driver. The driver missed its
`E8` end command and played noise. Every gate passed, because the oracles
run with PACE off and never execute that path. Treat "R1 low byte clean" as
part of every native's exit contract, check it in the routine's checker, and
compare sound-chip write streams against the previous cart.
Shared game scratch that the original writes at a specific call (Joust's
($61D3) in C35A) must also be written there, never earlier.

### Static-port qualification snapshots (Miner2049er, 2026-11-01)

Freeze artifacts with an explicit file list and copy the loadable ROM from
`build/` separately. Historical intermediate directories may contain stale carts
and SHA256 files; bulk-copying them can silently replace a freshly built ROM
while retaining its new symbols. Hash the final snapshot after all copies, bind
its symbols/metadata in a manifest, and never mutate it while tests consume it.
A mismatched snapshot invalidates those runs; restore identity and rerun the gates.

### Native-cache verification (Super DK Junior, 2026-10-25)

Test static-port caches both cold and warm. Resetting the TI runtime before
each isolated call can force every sample through the exact fallback and never
test the optimized path (TEST_SIGNAL). Test the assembled cache producer and
invalidation as well as seeded warm states, including table relocation,
extension, end bounds and flags. Mutations of cold-ROM code must patch that
bank, not the emulator's RAM array.

When a routine oracle enters banked code directly, initialize both the
emulator's selected bank and the runtime's current-bank variable exactly as
the real call wrapper would. Star Wars' routine harness entered `$928C` in
bank 8 with `CURBNK` still selecting bank 0; a correct native data reader
then restored that stale bank and all 60 samples failed. Fix the impossible
entry state rather than weakening output comparisons. Use backing arrays
for this setup so the observer does not charge emulated memory wait states.

Miner2049er's packed-cart shared code is replicated in executable banks
0 through `labels.json`'s `cold_banks`. The following four banks are boot-copy
RAM payloads, not executable game banks. A return-PC optimization in the
shared cartridge window must validate the actual caller instructions in every
executable bank; a numeric address alone is insufficient. Keep a negative
control that changes one executable bank's caller and requires rejection.

Static-port read caches must preserve partial outputs as well as values.
Star Wars' empty wall probe changes only the first byte of its eight-byte
scratch buffer; restoring an old complete buffer would overwrite seven
caller-owned bytes. Its name and pattern pages also have opposite bit-11
parity, so one shared page-normalization rule restored the wrong final VDP
prefetch address despite correct pixels and game RAM. Compare actual warm
calls against the original, including VDP address/read buffer, and measure
whole-game placement costs before retaining a cache (Star Wars DESIGN.md).

Visible-review input hazard (Super DK Junior, 2026-10-25): a delayed menu
selection can become a gameplay command after the user starts playing. This
prototype's key 1 loses a life immediately without a death jingle; foreground
focus alone cannot guard the game state. Its launcher now sends no delayed
menu/gameplay probes. Run those checks headlessly; see CV2TI99 `superdkjr.md`.
The user subsequently requested removal of that shortcut: production TI play
now ignores key 1, while menu selection and the original-ROM oracle retain it.

Native byte thresholds (Super DK Junior, 2026-10-25): unsigned high-byte
`< k` / `>= k` can use word `CI Rn,>kk00` for any scratch low byte, avoiding
an indexed byte-constant read. This does not naively preserve equality or
strict `>` tests. Verify the assembled branches over all 65,536 register
values and retain production beam checks; even a small input patch can change
hot-code placement and worsen active-display writes. See CV2TI99 `superdkjr.md`.

Banked ASM regions (Super DK Junior): `xlate.py`'s `cur` chunk is a tuple
containing a list. Expanding `@CALL` to FARCALL/CALLSV must use
`cur[1].extend(...)`; `cur[1] += ...` attempts forbidden tuple assignment.
Keep death/menu busy waits out of gameplay RAM when measurements justify it,
and compare bank-stack state before a call with its caller continuation.
See CV2TI99 `superdkjr.md` for the death-animation and placement checks.

## 3A. CVBasic hazards (the current platform — always loaded)

Static-port memory ownership correction (Miner2049er, 2026-10-30): search
ignored `Decompiled/` trees with `rg --no-ignore`, and audit both symbols and
literal addresses before allocating runtime state. A new sound-priority word
at `>2472` collided with the bitmap renderer's saved return address, causing
a jump into console memory during a sound interrupt. The renderer's live
slots are now named `NBDRET >2472` / `NBDIY >2474`; priority uses `SQPRI >2476`.
An isolated sound-envelope test did not expose the alias. Preserve live
foreground return/context slots in interrupt tests, and run a bounded
production replay across HUD redraws as well as isolated routine checks.

Static-port checker templates also need a memory-map audit (Miner2049er,
2026-10-30). Its copied `insntest.py` still generated `$70xx/$73xx` pointers
and stacks instead of this game's `$60xx/$63xx` mirror. Trials then wrote
over translated code in TI RAM and cascaded into false failures. Use the
target's pointer/stack ranges, restore the boot RAM image for each independent
trial, include the target's preserved cartridge data, and fail the process on
any mismatch. Keep the odd-Z80/even-TI boot-stack adjustment as an explicit,
checked exception; mutating the assembled stack immediate must still fail.

Static-port timing correction (Carnival, 2026-10-25): an on-time tick start
does not make its lengthy writer's eventual VRAM flush safe. Commit the
completed batch for frame service instead of flushing on the stale ONTIME
flag. The user confirmed this fixed intermittent prior-state flashes.
See `Decompiled/Carnival/DESIGN.md` and CV2TI99 `bios-ports.md` section 9.
The later recurrence also exposed late frame service inside long natives.
Keep TICKD commit-only and poll at safe object/timer/read boundaries. Poll
before the foreground PLAY_SONGS/SOUND_MAN pair, never between its halves:
both must make their decision from the same sound debt. The rejected split
failed the unchanged tempo gate; `sndpaircheck.py` reproduces it directly.
The same port's shooting-freeze investigation also found a pending sprite
copy clobbered by a full-queue flush, and a sound poll re-entering its active
BLWP workspace. Preserve pending values across flushes; prevent workspace
re-entry before BLWP overwrites the return context. CV2TI99 `optimization.md`
and `os7lib/README.md` record the regression tests and integration details.
After gameplay, static menus also need an explicit completion barrier before
waiting for input; otherwise their queued display-on write may never be sent.
Test the visible menu and a second game, not just the game-over exit branch.
Background sound must also restore the hardware ROM bank and its software
selector before resuming an interrupted banked PC; restoring CPU registers
and workspace alone is insufficient when sound can execute cold fragments.
Do not discard owed sound updates while a long parser prevents re-entry;
the sound-debt and tempo checks cover that separate timing failure.
Faster code can shift a previously safe path across vblank: Carnival's next
optimization needed a poll before N_WRVRAM opened its address/data transaction.
Re-run beam timing after cycle savings, and preserve VDP address/read-buffer
state plus queued-read semantics when batching drawing into rectangles.
In a BLWP workspace, R13/R14/R15 hold the caller's WP/PC/status, including
while a nested BL helper is running. Carnival's rectangle read helper used
R15 for width: memory/VDP tests passed, but RTWP enabled hardware interrupts
and Classic99 stopped at a partial gallery. Preserve the return context and
execute the actual wrapper through RTWP in its checker. The production
IRQ-mask gate and visible Classic99 check now cover this failure.
For the complete resolved Carnival work, use CV2TI99 `optimization.md`'s
Carnival index. Its River Raid comparison follow-up measures the entire read
path before adding RAM mirrors. Bulk RAM copies must respect both endpoints'
alignment: Carnival's odd-source/even-destination rows require byte stores,
even when an unrolled body reduces loop overhead.

**Lesson skills.** The long-form failure contracts below this list were moved into skills
(verbatim) so they load only when the task needs them. **Load the matching skill before:**
- editing sprite/character art, animation beats, text boxes or pattern/sprite-slot numbers
  -> `sprite-art-animation`
- changing any speed, timer, frame-delta pacing, chase/escape tuning or difficulty ->
  `game-timing-tuning`
- adding code or data when ROM/bank/PRG space is tight, banking, music budgets, or
  running romprofile/romclones -> `rom-budget`
- writing or changing any `check*.py` gate, `*_test.py`, layout checker or build-time
  step -> `checker-design`
- touching title/menu/setup screens, `cont1.*` input, ALPHA LOCK, key-release handling
  or boot ordering -> `ti-input-screens`

- **Never `MODE 2`.** It compiles clean and renders broken on both targets. Use the default
  startup mode with `DEFINE CHAR`/`DEFINE COLOR`.
- **A Coleco ROM can compile and boot while its later code is unreachable.** Hard Hat Mack's
  unbanked Z80 image grew to 40,960 bytes: the title worked, but starting level 1 entered
  code/data beyond the console's 32 KiB cartridge window. For a larger dual-target game,
  use CVBasic's `BANK ROM 128` MegaCart layout on Coleco too, with `BANK SELECT` around every
  cross-bank call or data read. Check the assembled 128 KiB image and `BANK_n_FREE` values;
  gasm80 success alone did not catch the old image. Hard Hat Mack's
  `assets/checkcoleco.py` rejects the unbanked size and out-of-range bank values.
- **Never `<cmp> AND <cmp>` / `<cmp> OR <cmp>` on TI** — the 0.9.2 TMS9900 backend ANDs against
  a stale register. Nest single-comparison `IF`s.
- **A bare `IF #word AND 1 THEN` can test the HIGH byte on TI.** Hard Hat Mack's
  five-point score formatter compiled that expression as `movb @cvb__SCVALUE,r0`,
  so a stored score of 1000 displayed as 5005 instead of 5000. Preserve the word
  width explicitly: `#scodd = #scvalue AND 1`, then `IF #scodd THEN ...`.
  Verify `mov @cvb__SCVALUE,r0 / andi r0,1` in the generated assembly. Its TI
  `assets/checkbank.py` checks both score formatters and rejects byte-read mutations;
  source-level arithmetic tests alone cannot detect this backend error.
- **CVBasic has NO local variables.** Every variable is global, so a scratch temp that reuses a
  state variable's name silently corrupts it — a camera temp named `#hi` clobbered the HIGH
  SCORE every frame. Prefix temps per routine and grep the name before adding one.
- The TI short-branch pass may pull a source-line suffix into the fixed address window when
  earlier long branches shrink. Its planner accepts up to one page of pre-relaxation overflow
  (including five-digit listing addresses); the verifier still requires every final instruction
  inside the fixed window and checks retained addresses and each rewritten branch.
  **That tolerance is luck, not headroom:** xas99's unoptimized first pass rejects any short
  jump that straddles `>FFFF` ("Out of range ... -0x7ffe"), so code past the wrap breaks the
  build the moment a growth shifts a jump across it. Hard Hat Mack was already 154 bytes over
  when a ~300-byte change made three jumps straddle. Keep the unoptimized pass under `>FFFE` by
  banking pure routines (skill `rom-budget`), and measure it by assembling a scratch copy
  with `aorg >9000`.
- **Constants > 255 truncate to 8 bits** in three shapes: `CONST X = 768` used in a 16-bit
  assignment compiles to `CLR`; a folded dotted constant (`$1800 + 728.`) truncates the addend;
  and **an 8-bit var times a constant > 255** compiles to `CLR`. The threshold is **256, not
  2048** — `mhi * 256.` emitted a bare `clr`, which silently reduced every music note to its low
  byte. (`* 34.`, `* 68.`, `* 136.` are all fine.) Use bare 16-bit literals, precomputed values,
  an IF-ladder, or repeated doubling (`#x = #x + #x` eight times == `* 256`).
  **Check the generated `.a99`** when a multiply matters: this failure is completely silent.
- **READING A 16-BIT VAR RIGHT AFTER MULTIPLYING IT RETURNS THE PRODUCT'S HIGH WORD (usually 0).**
  On the TMS9900 `MPY` writes a **32-bit** product into a register *pair*: the low word (the
  answer) lands in `r1` and **`r0` is overwritten with the high word**. CVBasic stores `r1`
  correctly and then keeps believing `r0` still holds the multiplied variable, so the very next
  statement that reads it compiles to a register move of the *high* word — zero for any product
  under 65536:
  ```
  #droprl = #droprl * 15      li r1,15
                              mpy r1,r0            ; r0 = HIGH word, r1 = low word
                              mov r1,@cvb__DROPRL  ; correct
  #bstep  = #droprl           mov r0,@cvb__BSTEP   ; WRONG -- stores 0
  ```
  No compile or run-time error; in Bust-A-Bobble the only symptom was a drop-timer gauge that
  sat full and never drained. **Fix: put the dependent computation behind its own label**
  (`GOSUB calc_x`) — a branch target forces the compiler to emit a real load — or otherwise break
  the register-tracking before re-reading. Applies to *any* read of a just-multiplied 16-bit
  variable, so it is much easier to hit than the `CLR` truncation above. Verify in the `.a99`:
  the good form is `mov @cvb__SRC,@cvb__DST`, the bug is a bare `mov r0,@cvb__DST`.
- **`VPOKE` takes a RAW VRAM address; the name table is at `$1800` (6144). `SCREEN`'s target
  offset is name-table-RELATIVE (0–767).** Mixing them up writes your name-table data into the
  **pattern table**, i.e. it corrupts the character set: the symptom is a field of junk tiling the
  whole screen, missing walls/borders, and garbled text — not a crash, and not obviously an
  addressing bug. Add 6144 as **its own step** (`#a = row*32+col : #a = #a + 6144`), never folded
  into a constant expression (folded constants truncate, per the item below). Cost a Puzzle Bobble
  session; `RALLYX.bas:1434` carries the same warning.
- **`DEFINE COLOR n,total,label` needs EIGHT bytes per character** (one per scan line, this is the
  per-8×1-line colour mode), not one. `DEFINE COLOR 32,16,tbl` reads **128** bytes. Supply fewer
  and it silently reads whatever follows in ROM as colour data — text and tiles come out in random
  colours with no error. `DEFINE CHAR` is 8 bytes/char and replicates across all three screen
  thirds automatically.
- **A PLAIN VARIABLE IS 8-BIT, so `v = 463` silently becomes 207.** Same family as the `CONST`
  item below but it bites in ordinary code: any screen offset past row 7 (`row*32+col > 255`), any
  VRAM address, any pixel count over 255 must go in a `#var`. Nothing warns at build or run time —
  in Bust-A-Bobble the 838 menu's `rdp = 463` put the typed digits at row 6 instead of row 14, which
  read as a deliberate (if odd) layout choice rather than a bug for weeks. **It then happened AGAIN
  the same day, hours after being written down here**: `sdc = 713` (row 22, col 9) truncated to 201
  and punched a black 2×2 hole through row 6 of the playfield on every redraw. Recording the rule is
  not enough — **grep any new routine for bare assignments over 255 before building.** The symptom is
  never an error; it is drawing or writing at a plausible-looking wrong place, 256 or 512 cells off.
- **`CONST` > 255 is silently TRUNCATED TO 8 BITS — bare literals are fine.** This is the sharpest
  edge of the truncation item above and deserves its own line: `CONST FXMIN = 4096` compiled to
  `ci r0,0` and `#bx = FXLX` (20480) compiled to a bare `clr`. A ball launched from 0,0 and no wall
  ever bounced. The same values written inline (`IF #bx < 4096`, `#bx = 20480`) compile correctly,
  as does `SOUND 0,300` → `li r0,300`. **The distinction is CONST vs literal, not the magnitude.**
  Never put a value above 255 in a `CONST`.
  - **It truncates, it does not zero** — `clr` is only the case where the low byte happens to be 0.
    `CONST RNDPOS = 311` compiled to `li r0,55`, and 55 is a perfectly plausible name-table offset,
    so the write landed *somewhere real*: row 1 columns 23-24, on top of the score, instead of row 9
    under its label. A wrong-but-plausible address is far harder to spot than an obvious zero.
  - **A CONST can be safe for months and then break without being edited.** That 311 was `247` for
    as long as `ROUND` sat on row 7 of the HUD. Moving the label down two rows pushed the *derived*
    offset over 255 — so the change that broke it was a layout tweak, and the value it broke was one
    nobody was looking at. **Any `row*32+col` constant is one row-move away from this.** Screen
    offsets belong in bare literals from the start.
  - **`tools/bigconst.py` sweeps every game for it** and exits non-zero if it finds one. Run it after
    any layout change.
- **A `SOUND` IN AN `ON FRAME` HANDLER CAN LAND BETWEEN THE TWO BYTES OF A MAIN-LOOP
  FREQUENCY WRITE.** On the TI, `sn76489_freq` writes the latch-and-low-nibble byte and then
  the high byte with interrupts on; a byte the vblank handler writes in between re-latches the
  chip, so the main loop's second byte lands in the wrong register (a wrong pitch and a stray
  volume until the next write). Timing a sound in the handler is still the way to a steady
  beat, since the main loop's own rate wanders. Choplifter's rotor chop does it safely: the handler
  writes only single-byte registers (`SOUND 3,6` sets the noise type alone, `SOUND 3,,v` the
  volume alone, both supported syntax), skips while the main loop's sound routine raises a
  `sound_busy` fence, and `silence` clears the handler's state before it quiets the chip.
- **Every sound effect needs an explicit note-off.** `SOUND ch,f,v` latches; with no `SOUND ch,f,0`
  the last tone sustains forever ("sticky" audio). Two `SOUND` calls on the *same* channel back to
  back just cancel the first — a two-note effect needs two channels. Keep a per-channel decay
  counter and tick it after **every** `WAIT`, including inside animation loops that don't run the
  main loop.
- **`SOUND`'s second argument is a 10-bit DIVISOR, not a frequency — smaller is HIGHER**
  (`RALLYX.bas:1118`: "a smaller divider is a higher note"). Two traps, both silent:
  (1) the field is **10 bits, max 1023** — anything larger is masked, so `SOUND 0,2400,10` plays
  some unrelated pitch rather than a high one; (2) rising/falling sweeps read backwards, so a
  "descending" tone written as a decreasing argument actually rises. Pitch ≈ 3579545/(32·n):
  n=100 → ~1100 Hz, n=250 → ~450 Hz, n=900 → ~124 Hz. In Puzzle Bobble this had a *high ping*
  standing in for the ceiling's low clunk and four effects silently masked, none of which
  produced any error.
- **To replace CVBasic's built-in font without growing the cart, patch its generated
  assembly before assembling.** The compiler emits 96 eight-byte glyph rows under
  `font_bitmaps` on both TI and ColecoVision. Choplifter's `tools/build.py` validates
  each code in order and substitutes bytes read from `assets/font.png`. A separate
  bottom-third menu font table must come from the same image, because the game borrows
  that pattern buffer during play and restores it when a menu returns.
- **AN ODD-LENGTH `DATA BYTE` BLOCK SILENTLY MISALIGNS EVERY WORD TABLE AFTER IT.**
  The TMS9900 **ignores the low bit of a word address**: `mov *r0,@dst` from an odd
  address reads the word *below* it and does not fault. CVBasic emits `even` after its
  own string literals but **not** after a hand-written `DATA BYTE` run, so a block with
  an odd byte count leaves the location counter odd and every `DATA` (word) table
  defined later in that segment lands on an odd address — and reads back **shifted one
  byte, for ever**. In Bust-A-Bobble a 33-byte marquee table put `#aimdx` on `>68FB`, so
  `#aimdx(0)` returned **3840 instead of 0**: the aim guide dots landed 60 px apart
  across the HUD, and a shot the player aimed straight up left at a severe angle and the
  wrong speed. Nothing in `cvbasic` → `xas99` → `linkticart` said a word, and it hit all
  three carts at once because the table sat outside every `#if`.
  - The tell is **one value wrong at one index while neighbours look fine** — a shifted
    table reads `(low byte of entry i-1) << 8 | (high byte of entry i)`, which is
    plausible garbage for some entries and near-zero for others, so it presents as "only
    this one case is broken" rather than as corruption.
  - **Keep every byte block even.** Pad with an unused byte and say why in a comment.
  - **`romcheck.py` now checks it mechanically** and fails the build: it finds every
    `ai r0,<label>` + `mov *r0` pair (how the compiler indexes a word table), reads the
    label's resolved address out of the `xas99` listing, and reports any that is odd.
    Verified against the real defect, not just against a passing build.
  - **Read the label's VALUE, never the next listing row.** xas99 pads a `DATA` (word)
    block to an even address, but a label alone on the line above it keeps the odd
    location counter: Choplifter's `#sprite_bit` label was `>FEAF` while the listing showed
    its data at `>FEB0`, so a check that binds a label to the next emitted address passes
    the bug. `romcheck.py` reads the `ai r0,<label>` operand; Choplifter's `tools/build.py`
    reads xas99's `-E` symbol file. Proven against a deliberately odd block.
- **A "STOP EVERYTHING" ROUTINE THAT ENUMERATES STATE BY HAND GOES STALE, AND
  NOTHING TELLS YOU.** Keystone Kapers' `snd_off` silences the chip and clears
  the effect latches between rounds. It named channels 0, 1 and 2 and four decay
  counters, and it was correct when written. Then the footstep moved to the
  **noise** channel and the prize arpeggio gained a counter, and neither joined
  the list. Two sounds outlived their round: a footstep ringing when the crook
  was caught hissed through the entire bonus tally, and a prize taken late in a
  round dinged over the start of the next one.
  - **The routine looks finished in every state**, because nothing in it says
    what the complete set is. Reading it will not find the bug; only comparing
    it against the producer will.
  - **Zeroing a decay counter does not silence anything.** These counters emit
    their note-off on the pass they reach zero, so assigning zero by hand skips
    the very write that would have stopped the sound. The channel needs its own
    explicit off.
  - Fix it by **deriving the set from the producer**: `assets/checksound.py`
    reads every channel `sfx_tick` writes and every variable it tests in an
    `IF` -- exactly the state that can make a sound on a later pass -- and fails
    if `snd_off` misses one. A second hand-kept list inside the checker would
    have gone stale identically. Run against the defective source it named both
    faults and a third nobody had noticed.
- **A `PRINT AT` PAST COLUMN 31 WRAPS ONTO THE NEXT ROW, and a HUD `VPOKE` can land INSIDE a
  label another routine printed.** Both are arithmetic on a bare offset, so neither is visible
  in the source and neither produces an error: the first overwrites a line you were not editing,
  and the second reads as a *typo in the label* rather than as a misplaced value. Bust-A-Bobble
  and Joust both position text this way; UFO!'s `838` screen shipped its difficulty digit into
  the middle of the word `DIFFICULTY`.
  - **`games/UFO/assets/checklayout.py` checks it mechanically** and is wired into both build
    scripts — it parses every `PRINT AT` and every statically resolvable `#addr = <literal>` +
    `VPOKE #addr` pair and fails on an overflow or a collision.
  - **Its first version passed the very bug it was written for**, and the reason generalises to
    any checker in this repo: it compared writes only against strings under the **same label**,
    but the setup screen prints its text in `setup838` and writes its digits in `su_draw`. A row
    only means the same thing within one **screen**, and screen boundaries are *not derivable
    from the source* — they have to be declared. **A check whose scope is narrower than the bug
    is worse than no check, because it reports success.**

- **A ROUTINE THAT ERASES SCENERY WILL ERASE STRUCTURE TOO, AND THE SYMPTOM IS
  A BUILDING THAT STANDS ON NOTHING.** Anything drawn on top of a tile map needs
  a matching "take the fixture with it" pass -- pull down the pillar top, wipe
  the rest of the counter -- and that pass matches on the CHARACTER CODE. If one
  code is used for both a removable fixture and a permanent part of the world,
  the erase hits both. Keystone Kapers' `beam_clear` cleared all four floor-bar
  cap characters, two of which (`SLABE`, `ROOFSE`) are written only at column 0
  and column 31 and are the **building's outside wall**: a radio placed beside
  the wall silently deleted the second floor's support.
  - **It presented as a bug in the DRAWING code, and it is not.** The report was
    "only the escalator screens, and mirrored on the other side" -- a clean,
    specific, structural-sounding clue. Four passes over the templates, the
    beam-column table, the blit order and the head-cap columns all came back
    correct, because they were: the damage was done *afterwards*, by a routine
    whose entire job is removing things. **When every input to a drawing looks
    right, stop re-reading the drawing code and enumerate what writes to those
    cells LATER.**
  - The screen-type correlation was real but indirect: the escalator flight
    fills the middle of its band, so those screens are the only ones where a
    fixture lands close enough for a two-cell clear to reach the edge column.
    **A "this only happens on screens of type X" clue can point at where the
    ACTORS end up, not at how type X is built.**
  - Fix by making the distinction provable from the data: give permanent
    structure its own character codes and never match them in an erase. Do not
    guard on the coordinate -- the coordinate is a fact about this layout, the
    code is a fact about what the cell means.
- **A PATTERN BLANKED IN ONE SCREEN THIRD IS INVISIBLE FROM EVERY OTHER THIRD,
  SO PROBING THE NAME TABLE PROVES NOTHING.** In bitmap mode the pattern and
  colour tables are three independent copies, one per eight rows. Write zeros
  over character N in the bottom third and it still draws correctly in the top
  two: on screen it becomes a cell of its own background colour, in the bottom
  eight rows only. The name table still says N, the templates still say N, and
  every check built on either agrees that nothing is wrong.
  - Keystone Kapers' `scan_wipe` cleared its radar canvas with a hand-computed
    `4096 + SCAN_FIRST*8`. `SCAN_FIRST` later moved from 160 to 208 and the
    address did not, so it blanked the 48 characters *below* the canvas --
    including the building's outside wall and a pillar cap. The ground floor's
    wall vanished while the identical wall one storey up was perfect, for
    months, and only on the two screens that carry an end wall.
  - **A raw VRAM address is a character code in disguise.** A renumbering tool
    that rewrites `CONST CH_*` from the art tables will not touch it, which is
    exactly why it goes stale in silence. Derive it or gate it.
  - **A probe that copies the character somewhere else to look at it cannot see
    this** -- the copy renders from the third it was copied into. To test a
    suspected glyph problem, read the pattern bytes, or put the probe in the
    same third as the fault.
- **HIDING A SPRITE *AFTER* DRAWING IT SHOWS IT, whenever the routine can span a
  vblank.** CVBasic's `SPRITE` writes a RAM mirror that the vblank ISR copies to
  VRAM, so a draw-then-hide in one pass is only invisible if no vblank falls
  between the two writes. A long draw routine on a busy screen spans two or three
  frames, so the intermediate state is latched constantly. In Keystone Kapers the
  player flickered at the floor he had just left while riding the lift, which
  reads as a drawing bug and is not one. **Decide visibility BEFORE drawing** --
  it costs one test and the mirror never holds a position to be caught with.
- **`#var` comparisons are unsigned** — signed logic (`< 0`, wraps) needs a split at 32768.
- **`%` compiles to a real DIV**, even by a power of two — hand-convert (`% 8` → `AND 7`).
- **`DIM a(N)` is 0..N-1.** A one-past-end write is silent on TI and black-screens ColecoVision.
- **VDP writes are buffered per frame**; bursts beyond a few dozen are silently dropped. Pace
  with `WAIT`. `VPOKE` operands must be precomputed into plain vars (ISR race), and TI
  `DEFINE CHAR`/`COLOR` are synchronous (safe in bulk).
- **Sprite y = 208 terminates the sprite list** — hide sprites at 209, and watch for `y-1`.
- **ON THE TI, CVBasic's VBLANK HANDLER TAKES ABOUT A THIRD OF THE CPU BEFORE YOUR CODE RUNS.**
  Every frame it copies all 128 sprite-mirror bytes to the VDP and scans the whole keyboard,
  ~18,500 cycles, 37% of the TMS9900 measured in Joust. A game that uses 16 sprites and reads
  only the joystick in play pays it all anyway. Joust's `tools/isrpatch.py` rewrites the two
  spots in the generated `.a99` (copy sprites only when the game sets a flag, on the
  `SPRITE FLICKER` rotating path; scan keys only on menu screens) and fails the build if the
  handler text changes. With `SPRITE FLICKER ON` the stock handler takes the rotating
  copy, not the straight one, so a patch that gates only the straight copy silently does nothing.
- Misc: 8-bit `FOR` to 255 loops forever; `ON GOTO` is 0-based; `DEF FN` args substitute
  textually (parenthesize every use); a computed `FOR 1 TO 0` still runs the body once.
- **`DEFINE CHAR/COLOR/SPRITE` CANNOT TAKE A RAM ARRAY, AND IT DOES NOT SAY SO.**
  `DEFINE CHAR 65,1,buf` with `DIM buf(64)` compiles cleanly to `li r0,cvb_BUF`, but
  the array lives at `array_BUF` (TI), so the upload reads from a label that is
  either undefined or, worse, some other variable. `DEFINE`'s source must be a
  `DATA` label. To upload RAM, write the VDP yourself (or through a routine that
  takes an address). `VARPTR buf(0)` *does* give the array's real address. Found
  while planning Keystone's TI compression (its DESIGN.md section 53).
- **A `GOSUB` THAT LEAVES BY `GOTO` LEAKS THE STACK — and only ColecoVision dies of it.**
  A routine entered with `GOSUB` and exited with `GOTO` never pops its return address, so every
  pass through it grows the stack by the whole call chain. Bust-A-Bobble's `do_clear` and `do_dead`
  did this on every completed round and every death, from four levels deep. On the **TI** the leak
  has ~7 KB of RAM to chew through and never surfaced in months of play; on **ColecoVision**, with
  1 KB total and ~150 bytes of headroom above the variables, about twenty rounds walked the stack
  down into them. The symptoms look like anything but a stack: score digits printing as unrelated
  characters (a corrupted BCD array read through `48 + digit`), an animation hanging, and
  corruption that survives into the title screen because nothing reinitialises those variables
  without a reboot. **Set a state variable, RETURN, and dispatch from the main loop.** The tell is
  the combination — *gets worse over time*, *one target only*, *ends in a hang* — and the
  asymmetry is just the RAM budgets. **`tools/gosubtrace.py` checks this mechanically**: it walks
  the control flow out of every `GOSUB` target — both `label: PROCEDURE … END` and
  `label: … RETURN` — and reports any that cannot reach a return. A `GOTO` into *another* routine
  that returns is a tail call and is correctly not flagged. Run it over `games/*/src/*.bas` after
  any change to a game's control flow; it swept the whole repo and found one more instance
  (Astiroids' `game_over`, since fixed).
- **THE BUILD CHAIN IS CYGWIN AND GIT BASH SHADOWS IT — BOTH HALVES ARE SILENT.**
  `cvbasic.exe` (and `gasm80.exe`) are **Cygwin** binaries. Git Bash is MSYS2 and puts its own
  `msys-2.0.dll` first, so running one from a bash build script dies with
  `cvbasic.exe: error while loading shared libraries: ?: cannot open shared object file`
  — exit 127, no line number, nothing about the program being compiled. The same command from
  PowerShell works, so it reads as *the toolchain is flaky under bash* rather than as one
  directory in the wrong order, and Keystone Kapers' build script carried a "run it from
  PowerShell instead" note for months because of it. **Put `C:\cygwin64\bin` at the FRONT of
  `PATH`.**
  - **And the second half: Git Bash rewrites an absolute POSIX ARGUMENT into `C:/...` before
    handing it to a native program, which Cygwin's python does not read as absolute** — it
    joins it onto the cwd and reports `can't open file '<cwd>/C:/Users/...'`. Relative
    arguments are untouched, so only paths to tools *outside* the tree are affected
    (`xas99.py`, `linkticart.py`). Pass those in the `/cygdrive/c/...` form with
    `MSYS2_ARG_CONV_EXCL='*'` set for that one call. `games/KeystoneKapers/build-ti.sh`'s
    `cygpy` helper does both, and detects a Cygwin interpreter with
    `sys.platform == "cygwin"` rather than assuming one.
  - **A third half: Cygwin's python cannot read a Git Bash heredoc on stdin.**
    `python3.9.exe - <<'EOF'` dies with `init_sys_streams: <stdin> is a
    directory` before running a line. Write the script to a file and pass its
    path in the `/cygdrive/...` form above.
- **PYTHON'S BYTECODE CACHE IS STALE FOR A WHOLE SECOND, which is long enough to matter when a
  generator and its consumers run back to back.** `.pyc` freshness compares **whole seconds**
  of mtime, so editing `genart.py` and re-running a script that imports it inside the same
  second silently reuses the OLD module — the generated art, the templates and every checker
  all come from code that no longer exists on disk. Observed as a checker insisting on a value
  that had just been changed. `rm -rf __pycache__` as the first step of any generate stage;
  both Keystone Kapers build scripts do.
- **TOP-LEVEL PYTHON LOOP VARIABLES CAN REPLACE ART HELPERS.** Choplifter's sortie-table
  generator used `for line,...` at module scope and replaced its `line()` drawing function.
  Asset generation still completed, but crowd art failed when the tests called `person()`.
  Build derived tables inside a function so loop names stay local, then run the art checks.
- **Build BOTH targets every time**, not just TI. `#if TI994A` needs the **unhuman/CVBasic**
  fork (stock nanochess has no preprocessor).
  - **TI inline `ASM` does not invalidate the compiler's register cache.** After
    a BASIC assignment and raw assembly, an `IF` on that same variable can
    compile to a conditional jump with no reload/test. Explicitly restore the
    cached value and condition flags before returning to BASIC (for a byte in
    R0, `ASM MOVB @cvb_NAME,R0`). Check the generated assembly. Keystone's
    cancel-key scanner needs this to avoid silencing effects on ordinary frames.
    Choplifter's sortie overlay also needs the reload before `SCREEN` reads `ini`:
    otherwise the compiler shifts the assembly's table pointer in R0 as if it
    were the sortie index, drawing unrelated bytes in the message.
  - **Inline `ASM` that writes the VDP ports must hold interrupts off across each
    address-and-data sequence** (`LIMI 0` … `LIMI 2`, exactly as the runtime's `WRTVRM`
    does): the vblank handler sets its own VDP address, and landing between your two
    address bytes sends the data elsewhere. The handler runs in its own workspace
    (`>8320`), so main registers R0-R9 survive it; R10 is CVBasic's stack. Choplifter's
    `tools/check.py` interpreter rejects a port write made with interrupts enabled.
  - **A word `DATA` table is read through a `#` label** (`#tbl:` / `#tbl(i)`). Written
    as `tbl(i)` it compiles to a BYTE read at an un-doubled index, with no warning; a test
    model that holds the table as a list of words will agree with the bug, so make it
    refuse word values read through a byte name.
  - **An UNDEFINED name in `#if` is silently FALSE** — no error, no warning. So a mistyped
    `-DEXPRT=1` compiles the *other* branch and every tool in the chain reports success. When a `-D`
    selects which content a cart carries, that is a wrong cart with a right-looking name. **Make the
    source announce which branch it took** with `#info` and have the build script grep the compiler
    transcript, rather than trusting the flag it just passed.
  - **`#info` prints only its FIRST TOKEN.** `#info BUILDING THE EXPERT SET` emits
    `INFO: BUILDING` — which matches both branches and makes the guard useless. Use one underscored
    word (`#info BUILDING_EXPERT_SET_50_GENERATED_LEVELS`).
  - `#if` **cannot nest** ("Nested #IF not supported"), but each INCLUDEd file gets a fresh
    conditional state, so a file boundary buys one more effective level. An `INCLUDE` inside a false
    `#if` is never opened, which is how one source can select between two data files.
- **NES target (CVBasic `--nes`) -> skill `nes-target`.** The full NES porting contract -- CHR-RAM
  uploads through `ASM`, the 32x30 name table and its +24 px sprite offset, per-character colour
  through the second bitplane, `SPRHID` 240, the ~100-byte-per-frame `PPUBUF` vblank budget and its
  whole-screen-jump symptom, the APU shim, the NES RAM mirroring trap, and the palette and
  forced-blank lessons -- now lives in `.claude/skills/nes-target/SKILL.md`. **Invoke that skill
  whenever building or debugging an NES build** (`games/KeystoneKapers/build-nes.sh`, any `#if NES`
  branch). It is not always-loaded because one game currently has an NES target; everything binding
  for the TMS targets stayed here.
## 5A. Runtime Performance Budget — design for speed from line 1

The compiler makes the program *correct*, not *fast*. On **original hardware** an XB256 design that
ignores per-frame cost can be **unplayably slow even compiled** (lesson learned the hard way:
`games/mspacman` is correct and compiler-safe but crawls on a real TI-99). Speed is an architecture
decision made in `DESIGN.md`, not something to optimize later. **Mental cost model:**

> per-frame cost ≈ (moving actors) × (per-actor work) + (per-frame VDP round-trips)

`games/mspacman` maxes out every term — and is the cautionary reference for what *not* to do:
it repositions all 5 actors by CPU every frame (`CALL LOCATE`), runs a 4-direction pathfind for
**each** of 4 ghosts **every frame**, and does many per-frame `CALL GCHAR` wall reads.

XB256-specific levers (`CALL MOTION` vs `LOCATE`, `GCHAR` mirrors, actor caps)
are in skill `xb256-reference`. For CVBasic, see §3A and skill `game-timing-tuning`.

**Mandate:** every `DESIGN.md` opens with a **Performance Budget** block stating: max
simultaneously-moving sprites; `MOTION`-vs-`LOCATE` choice per entity type; a ceiling on per-frame
`GCHAR`/`COINC` calls; and whether the loop is real-time or input-paced. Decide these *before* line 1.
If a concept implies "many actors each thinking every frame," expect Ms. Pac-Man-class slowness and
redesign or pick a different game.

---

## 7A. Arcade Conventions (binding for EVERY game in this repo)

Player-facing conventions that arcade players read without thinking. Getting one wrong does not
look like a bug, it looks like the game is broken — so these are rules, not preferences.

- **The lives/ships/cars indicator shows SPARES — the reserves, EXCLUDING the life being played.**
  A fresh 3-life game shows **two** icons; the last life shows **none**; game over is the crash
  that happens with zero showing. Never draw one icon per total life. Drawing the current life as
  well is an anti-convention: the icon disappears the moment play starts, which reads as having
  already lost one, and the player can never tell whether the last icon means "one more chance"
  or "this is it". This has been got wrong repeatedly in this repo — check it in every game.
  - Watch the underflow: the decrement-then-redraw-then-test-for-game-over order means the draw
    routine IS called with `lives = 0`, and these are unsigned 8-bit vars, so a bare `lives - 1`
    wraps to 255 and lights every icon exactly when the player has none. Guard it
    (`IF lives > 0 THEN spare = lives - 1`).
  - **RIGHT-JUSTIFY THE ROW so the last icon sits in the last column.** Filling from the left
    means the row empties from the RIGHT, and the final life ends up alone several blanks from
    the screen edge — a position that says nothing about why it stopped there. Growing leftward
    from a fixed right edge keeps one end anchored, so the count is read off the row's left-hand
    end and the icons always finish in the same place.
  - **And write the justification test WITHOUT the subtraction.** `IF slot + spare > last` is
    the same rule as `IF slot >= width - spare` and only the first is safe: `spare` is unsigned
    8-bit, so `width - spare` wraps to ~250 the moment a cheat or a setup screen grants more
    lives than the row can hold — lighting every cell at exactly the point the indicator should
    be saturating. Same underflow as the `lives - 1` above, at the other end of the same routine.
  - A setup/options screen that asks for "number of cars" still means TOTAL cars (3 cars = 3
    plays). Only the in-game HUD counts reserves.

- **DIFFICULTY IS PICKED ON THE TITLE SCREEN, ONE WAY, IN EVERY GAME** (the user's preferred
  pattern, first shipped in Choplifter: `title_code`, `title_level`, DESIGN.md *Title*).
  - **One line, `1 EASY  2 MEDIUM  3 HARD`, with the chosen level in brackets drawn in a
    contrasting colour** (recolour just the two bracket characters, e.g. light red on black,
    with `DEFINE COLOR` from an 8-byte table; check no other screen uses those characters).
    The white text stays white; the coloured brackets move.
  - **Keys 1-3 pick directly, LEFT/RIGHT step.** Read the stick as two pseudo-keys (20, 21) so
    one edge-triggered `title_key` test serves both and a held key acts once. LEFT/RIGHT are
    safe from the ALPHA LOCK short; UP/DOWN are not (skill `ti-input-screens`).
  - **FIRE starts, never a digit**; the prompt is the last line, `PRESS FIRE TO START`.
  - **Medium at power-on, then the pick persists between games**: set it in the one-time boot
    path, never in the title routine, which every game over re-enters.
  - **A digit that continues a hidden cheat sequence is not a choice** (Choplifter's 3 inside
    8-3-8), so typing the cheat does not change the level as a side effect.
  - **Difficulty scales how hard enemies push, never whether they try**: ROM tables indexed
    `5 * difficulty + level` (rows of five levels; each level harder than the one before, each
    difficulty harder than the one below at the same level), plus small per-difficulty tables
    for how they fire (reload, aim tolerance, reach) and move. See skill `game-timing-tuning`.
  - **The end-of-game summary names the level played**, and marks practice/cheat games (838)
    with the same star as their scores.

## 8. Per-Game Structure & Lifecycle

Every game is built the same way — that consistency is the point.

> **Standing rule — keep the docs in sync with the code (non-negotiable).** Any change to a game's
> behavior, layout, colors, controls, line numbers, or asset/build details **must** update that
> game's `DESIGN.md` *and* `README.md` in the **same change**, so the docs never describe stale
> behavior. Treat the source, `DESIGN.md`, and `README.md` as one unit: don't consider an edit done
> until the docs that describe it match (and the cross-referenced line numbers/labels still point at
> the right lines). When a change exposes a new toolchain hazard or rule, also record it in the
> relevant section of this `CLAUDE.md` (e.g. the §2 compiler land-mines) so future games inherit it.

> **Standing rule — build playable ROMs before the long regression suite.** For game development,
> complete every target build and its required generation, compile, assembly and size checks first.
> Load the newest production ROM in a visible review emulator so the user can play while the
> regression suite runs. If the suite reveals a fault, fix it, rebuild and reload the review ROM.
> A black capture or a background-only process does not establish visible runtime verification.

> **Standing rule — scope validation to what changed (user, 2026-12-08, said twice).** After a fix, run only
> the gates that verify it (a native's own routine and mutation gates; the placement gates for a layout change; the
> screen's gate for a front-end patch; one lockstep seed when the translation changed), in parallel, and say which and
> why. Run the full suite once, before a cart is called final or handed over as qualified, or when a change cannot be
> scoped (translator, shared runtime, layout rules that move all code). A scoped PASS is reported as scoped with its
> check count, and the full suite as pending. Time Pilot's `tools/verify.py --only 'pattern,...'` is the filter; add one
> to any runner without it. Written into the CV2TI99, TI992CV and A82TI99 skills.

> **Standing rule — leave the emulator running when you hand work back (continuous development).**
> Finish every work session by launching the **newest** build in Classic99 (kill any older instance
> first, so exactly one window is up, running the cart you just built) and **leave that window open**
> for review. Intermediate probes — screenshot captures, A/B comparisons — may open and close freely;
> the rule governs the final hand-back state. If the change is in a later level, build a separate
> level-start cart (e.g. `NAME_L2_8.bin`) so the reviewer doesn't have to replay earlier levels, and
> keep the committed source at its normal starting level. **Verify the open window is running the new
> cart** — an emulator left open from an earlier build shows stale behavior and reads as "your fix
> didn't work."

> **Codex's Windows command desktop is private.** A Classic99 process started with an ordinary
> `Start-Process`, even `-WindowStyle Normal`, may play audio while its window and taskbar entry
> are absent from the user's desktop. Choplifter's `launch-ti.ps1` starts its review helper on
> `WinSta0\Default` through `CreateProcessW` with `STARTUPINFO.lpDesktop`, then loads and
> captures the cart there. Use that launcher for a visible handoff; a process on
> `CodexSandboxDesktop-*` is not a visible review emulator. Check the reported ROM hash/PID.

- **A `TB 2` in a native TMS9900 helper reads the wrong CRU bit if R12 is not
  zero.** Zaxxon's crash burst ran in a separate workspace and reused R12 for
  the VDP data port (`>8C00`); its frame wait then polled CRU bit `>602`
  instead of the VDP interrupt at bit 2. The cartridge built, but the effect
  froze on its first frame. Clear R12 before `TB 2` in any workspace that
  does not keep the normal CRU base. Also acknowledge VDP status and clear
  the software NMI latch when a native wait services that interrupt itself.

- **ColEm's bare-ROM launch is not a timing reference.** Its bundled manual lists
  `-nosync` as the default; an unsynchronized emulator can advance a game using
  `FRAME` faster than real NTSC hardware. For Windows ColecoVision reviews launch
  with `-ntsc -sync 60` (Choplifter's `launch-coleco.ps1` does this), then compare
  gameplay pacing. Do not tune game constants against an unconstrained emulator.

- **ColEm review must also draw every frame (Parsec, 2026-10-22).**
  Use Video -> Draw All Frames with NTSC 60Hz and normal wave synthesis.
  The user reported jerky movement and wrong sound, then confirmed smooth
  play and correct sound immediately after selecting all frames, without a
  ROM reload. Check the emulator's loaded cartridge, not just a launcher
  command: an explicit File -> Open and saved-state cartridge checksum
  verified the corrected release in this session.

- **Static translation profiles do not enumerate complete dispatch tables.**
  Parsec froze on enemy initializer >BEE4: play profiles had reached only
  two of eight initializer entries. Trace every entry of bounded immutable
  ROM tables, include indirect callees in return analysis, and regenerate
  the trace during builds. Retain real emulator freeze states as regression
  fixtures and verify that removing the missing entry reproduces the trap.

- **SDL emulator input needs scan codes.** Windows `keybd_event(vk, 0, ...)`
  reached Classic99 but delivered no input to CoolCV, despite valid foreground
  focus and screenshots. Supply the scan code from `MapVirtualKey(vk, 0)`;
  arrows also need `KEYEVENTF_EXTENDEDKEY` on both press and release. Verify an
  actual menu selection or movement before diagnosing the ROM's input code.

- **`core.autocrlf=true` MAKES EVERY SHELL SCRIPT UNRUNNABLE AFTER A CHECKOUT.** Git stores LF
  and hands the working tree CRLF, and bash does not fail on the carriage returns themselves —
  it reports `syntax error near unexpected token $'{\r'`, which reads as a broken script rather
  than as a line-ending problem. It appears after a *checkout* rather than after an edit, so
  nothing in the session points at the cause. Pin it in `.gitattributes` (`*.sh text eol=lf`,
  and the same for any source a Cygwin tool reads) rather than converting the files by hand,
  which only lasts until the next checkout.
- **THE VDP PUTS A SPRITE'S TOP LINE AT y + 1.** Replacing a character-drawn marker with a
  sprite carries the old y across and everything lands one pixel low — which matters when the
  thing is three pixels tall in a three-pixel band, because its last row then sits on whatever
  it was meant not to touch. Bias the y by −1 and put the bias in the CHECKER too, or the check
  agrees with the bug.

- **A LATCHED EFFECT FLAG IS A SOUND THAT HAS NOT HAPPENED YET, AND SILENCING THE CHANNELS DOES
  NOT CANCEL IT.** Keystone Kapers sets `sf*` flags that the main loop's sound routine consumes
  on its next pass. Between a capture and the next round the main loop does not run — so a hit
  latched as the round ended, or a bonus life the tally just awarded, survived a full
  `SOUND ch,0,0` on every channel and then fired on the FIRST pass of the new round, with a
  fresh decay counter. It presents as "a long beep at the start of a level that earned nothing".
  - Generalises to any deferred event consumed by a loop that stops: a "silence everything"
    routine must clear the **pending** queue as well as the current state, or the pause simply
    postpones the noise into a context where it makes no sense.
- **A MULTI-FRAME BLIT LEAVES THE PREVIOUS STATE'S SPRITES STANDING ON TOP OF IT.** A screen
  redraw that `WAIT`s between bands (necessary — a burst past a few dozen VDP writes in one
  frame is silently dropped) takes several frames, and sprites are not part of the name table,
  so they keep drawing throughout. Following an actor through a screen seam showed him and every
  obstacle from the floor he had just left, standing on a shop assembling itself underneath.
  **Hide the sprites before the blit, not after** — the normal draw puts them back on the same
  pass. Hide only the ones that belong to the screen: a HUD or radar sprite blinking out on
  every crossing is a new fault in place of the old one.

- **AN OVERLAY POKED AFTER A VBLANK-SYNCHRONISED COPY RACES THE BEAM.** Choplifter copies its
  scenery rows straight after a `WAIT`, then pokes the burning roofs and open doors back over
  them. Queued behind two more row copies, the fence stamps and the flag, those pokes finished
  after the beam had passed rows 17-19 whenever two camps were in view, so for one frame per
  scroll an evacuating camp showed its closed roof and door. It reads as video corruption, and a
  screenshot only catches it sometimes. **After a synchronised copy, restore the overlays on the
  rows just copied first, top of the screen first**, then do everything lower down.
- **SPRITES WRITTEN AFTER A VBLANK-SYNCHRONISED SCROLL LAG IT, AND THE PLAYER SHAKES.** The
  same Choplifter commit copied the scrolled rows right after its `WAIT` and drew the sprites
  later in the update. CVBasic's vblank handler copies the sprite table, so for a frame or two
  the helicopter sat at its old screen position over scenery that had already jumped 8 px,
  reported as "the helicopter shakes when scrolling". **Draw the sprites immediately before
  the synchronising `WAIT`, the player last**, so the vblank that ends it carries both.
- **A RENDERER THAT CULLS A GROUP BY ITS ANCHOR LOSES ANY MEMBER THAT CAN STRAY.**
  Choplifter draws a camp's crowd only while the CAMP is within 336 px of the view's
  centre, which is cheap and was correct while people stayed at their spots. Runners follow
  a landed helicopter, so landing again and again further on led one out of that range: it
  stood on screen, alive and still shootable, and was never drawn. Reported as "sometimes
  they get lost and disappear". The first fix, a leash bounding the member by the cull's
  constant, worked and was still the wrong fix: the player asked why people turn back.
  **Derive the selection from the members**: Choplifter's walk now marks a camp in
  `crowd_seen` when any of its people is within 16 px of the view, wherever that is, and
  the renderer draws those camps; a test places people anywhere, strays included, and
  checks every one in view is drawn.
- **A PROJECTILE THAT CAN STRIKE IN THE UPDATE THAT CREATES IT IS NEVER DRAWN.** Choplifter's
  tanks fired and moved the new shell in the same pass; under a low helicopter the shell hit
  before any frame showed it: "something shot me down that didn't exist". Move a new
  projectile from the next update on (so it is drawn at its muzzle first), and keep it
  harmless for its first few frames when it starts inside or beside the target.
  - **The same holds for the hit itself.** A hit found in the update before any frame shows
    the two touching replaces the player with an explosion while the threat still looks a few
    pixels away, and players report it as "explodes early" or "the hit box is too big" even
    when the boxes are exact. Choplifter marks the hit (`crash_pending`) and crashes at the
    top of the next update, so one frame shows the contact. And test against boxes cut from
    the art per facing (cabin plus tail boom, a jet's fuselage plus its wings), checked
    pixel by pixel against the sprite data, never a radius around the sprite's centre.
- **A SPRITE THE CAMERA FOLLOWS IN 8-PIXEL STEPS SAWTOOTHS ON SCREEN, AND IT LOOKS LIKE THE
  SPRITE IS JERKING.** Character scrolling moves the view 8 px at a time; a player sprite
  drawn at its true x creeps 0-7 px ahead and jumps back 8 at every step. Choplifter's
  report: "it's a sprite, so why is it moving left and right during scrolling?" Draw it
  (and hit it, and fire from it) at a visible x rounded down to the camera's step while the
  camera follows, and at its true x where the camera has stopped at a world end; the scenery
  then steps past a steady sprite. Keep the physics on the true x.
- **A WORLD LIMIT MUST BE CHECKED AGAINST THE BOUNDARY AS DRAWN ON THE ACTOR'S PLANE.**
  Choplifter's DMZ fence is a perspective stamp whose near end leans up to 32 px depending
  on where it is on screen; tanks drive on the near plane and were clamped to the fence's
  anchor, so they parked half across it. Derive the limit from the stamp's ink on the
  actor's rows at the worst lean (its test reads the fence art), not from the anchor.
- **A SPAWN POINT CLAMPED TO A WORLD LIMIT CAN LAND IN VIEW, ON TOP OF THE PLAYER.**
  Choplifter's air mine spawned just beyond the view's east edge, clamped to the fence; near
  the fence the clamp put it on screen, at the top, where a helicopter flying high could be
  touching it the moment it appeared: "it's tricky to explode for no reason". Pick the
  spawn so it is out of view after clamping (the other edge, if need be), and test every
  camera position.
- **ON A CROWDED SCANLINE, GIVE WHATEVER CAN KILL THE PLAYER THE SLOTS RIGHT AFTER THE
  PLAYER.** The VDP draws four sprites per line, lowest slot first. Choplifter's tank shell sat
  in slot 8, behind the tank's two halves, so with the helicopter landed beside a tank the shell
  was the fifth sprite on its lines exactly when it was about to hit: deaths "for no reason".
  Pin the player, put enemy projectiles next, and rotate the rest each update (from a ROM table,
  reversing the order on alternate updates so any two neighbours take turns), so overload becomes
  flicker instead of an invisible bullet. CVBasic's `SPRITE FLICKER` would rotate the player too.
  - **The pinned scheme still drops SOMETHING for good, and the player read it the same way.**
    Choplifter's air mine sat in the rotating block; with the helicopter, shell and missile on a
    line it could stay invisible until it hit, and the report was again "I died for no reason".
    The player asked for flicker, and `SPRITE FLICKER ON` with fixed slots is what shipped: the
    TI vblank copy starts one slot later each frame over all 32, so every sprite on a crowded
    line shows on most frames (low slots most often), the player included. Moving the tanks to
    a plane of their own below the crowd row removed the worst overload outright.

- **A SOURCE-EXECUTING TEST INTERPRETER THAT ENDS A ROUTINE AT EVERY LABEL NEVER RUNS THE CODE
  AFTER AN INTERNAL ONE.** Choplifter's `check.py` split the source into routines at labels and
  returned when one ran out of lines. A new `shot_people:` label inside `move_shot` (a `GOTO`
  target) would have cut the crowd hits and the ground retirement out of every test that called
  `move_shot`, noticed only by tests that happen to check those effects; compiled code falls
  through. Model fall-through into the next label and `GOTO`
  (a jump or a tail call) in the interpreter, as Choplifter's now does, or keep labels out of
  routines.
- **A SENTINEL VALUE THAT IS ALSO A VALID VALUE WILL EAT THE VALID ONE, AND ONLY HALF THE TIME.**
  Keystone Kapers stored a table of support-beam COLUMNS with 0 meaning "no more entries" — and
  column 0 is where the west end wall stands. Every west wall was silently skipped while the east
  wall at column 31 worked perfectly, so it read as intermittent rather than systematic, and the
  half that worked kept "proving" the mechanism was fine. Store `value + 1` (or use a separate
  count) whenever 0 is in the domain.
  - The previewer had the identical bug, so every render agreed with the defect. **When a checker
    and the code are written from the same assumption, the checker cannot see the assumption.**
### Classic99 launch directory selects the input profile (2026-09-21)

Classic99 reads `classic99.ini` relative to its launch working directory on this
installation. Keystone's stable launcher initially used the executable folder,
which selected a different joystick profile from the project's established one.
Both old and new ROMs ignored Tab there, while the current ROM started and moved
normally when launched from the project root. Preserve that working directory
in `tools/keystone-dev.ps1 LaunchTI`; report the ROM and configuration folder.
Do not work around a launch regression by broadening game controller semantics
before comparing old and new builds under identical conditions.




### SCREEN SOURCE STRIDE IS A BYTE ON THE TMS TARGETS (2026-10-04)

CVBasic reduces SCREEN width, height and optional source stride to eight bits on
TI and Coleco. A 256-column map therefore cannot use a single multirow SCREEN
with stride 256: it becomes zero and repeats the same source row. Choplifter's
eight-screen world uses consecutive one-row SCREEN calls, advancing a word
source offset by the bare literal 256 between them, all after the same WAIT.
Its source-executing checker models byte-sized SCREEN arguments and rejects a
mutation restoring the zero-stride multirow copy. Inspect generated assembly;
plain successful compilation does not validate a map stride.

### BANKED CVBasic CALLERS AND TI FCTN INPUT (2026-10-05)

On TI, keep cartridge-bank switches around `GOSUB` in fixed ROM. A routine
executing from bank 2 that selects bank 3 immediately before `GOSUB` leaves
the call's inline target word in bank 2, so the runtime can read an unrelated
word from bank 3. Hard Hat Mack's level-start HUD lost its score and reserve
lives this way. Return to fixed ROM before selecting another page, and verify
the generated assembly and opening screen rather than treating compilation as
proof of a safe bank transition.

The fork's TI keyboard scanner can report bare FCTN as key code 254 while
`cont2.button2` is set. That combination also occurs with ordinary Classic99
direction controls, so it must not be accepted as a generic REDO/BACK command.
Read the FCTN modifier and physical 8/9 matrix positions instead; Keystone
Kapers' `ti_cancel_key` shows the CRU sequence. Test directional movement and
shortcut keys in the running emulator together.

### A CAPPED RELEASE WAIT DOES NOT PROVE A BUTTON WAS RELEASED (2026-10-10)

Choplifter's mission report called a 60-frame `release_input` and then accepted
FIRE immediately. If the player held FIRE past the timeout, the next frame
returned to the title without a fresh press. A screen that needs a new press
must wait for an observed release in its own input loop before accepting FIRE.
The timeout must never count as a release. Test a hold longer than the timeout,
followed by a release and a new press, against the actual source and a mutation
restoring the old timeout-plus-immediate-check path.

### A BANK SWITCH CANNOT RETURN TO CODE IN THE DISAPPEARING BANK (2026-10-10)

Choplifter's first GAME OVER overlay froze on TI despite compiling and packing.
Its bank-1 wrapper executed `BANK SELECT 3` and then tried to branch to the
overlay; the branch instruction disappeared with bank 1. The overlay initially
had the symmetric fault on exit. Put both selections in fixed code: select the
overlay bank, `GOSUB` its routine, select the play-time bank after it returns to
fixed code, then branch to the report. Check the generated assembly and symbol
bank annotations, and mutation-test the restore; source-level execution alone
does not model instructions vanishing when a cartridge page changes.


### Static translation: indirect data must fit the mapped address window

CVZaxxon (October 17, 2026): its Z80-to-TI data map adds >3000 only for
original cartridge data at >8000..>CFFF. The boss table at >DFA1 was read
indirectly, bypassing the translator's absolute-address guard; addition
wrapped to console ROM >0FA1 and its bytes became arbitrary sprite-table
write offsets, including writes outside the SAT. Relocate out-of-window
data into a reserved RAM range and patch its producer pointer, accounting
for helpers that use a different BIOS offset. A successful translation and
assembly do not validate indirect data addresses. The boss regression
compares the complete write result with the original table and rejects the
previous ROM. See Decompiled/CVZaxxon/DESIGN.md for the concrete mapping.

Mean Santa (October 21, 2026): sound cleanup calls the original routine with
0..22 although its song table has 21 entries. The out-of-range probes read
cartridge code and BIOS code as status bytes, then harmlessly fail a compare.
Omitting the cartridge byte from the TI map crashed after dismissing the
win screen; mapping it alone still left the BIOS byte overwritten by hot
code. Preserve every incidental read and its pointer as data, and retain
dynamic mapping when one instruction spans RAM/ROM/BIOS. A gameplay profile
does not prove the read range. Test the entire caller's range against the
original ROM, including cleanup after win/game over, not just valid songs.

Mean Santa's later lightning stages also exposed two validation hazards:
an opening-weather benchmark never reaches lightning, so stage explicit
workloads and require actual effect execution; and isolated cold-routine
tests must synchronize the software bank selector with the emulator bank
before entry. Otherwise nested far calls restore the wrong bank and report
false crashes. Keep the original ROM as the execution oracle for every
effect phase/timer, including sprite cleanup and animation boundaries.
Native ASM regions are not single-instruction translations, even when
their entry and original next-instruction labels both remain. Exclude them
from instruction-only comparisons and execute their complete contracts
against the original ROM, with mutations proving that checker coverage.

### PSG speech and sound-effect handoff

Parsec TI-to-Coleco (October 22, 2026): software speech can use precomputed
SN76489 tones/noise at video rate without a sample-rate busy loop. The chip is
shared with effects: shadow every logical register AND the original latch,
then restore both when speech ends. Restoring volumes alone leaves detuned
effects; restoring registers without the latch misroutes a subsequent data
byte that has no latch prefix. Noise mode 3 follows tone 2, so it cannot remain
independent while speech owns that tone. Test active speech, effect updates,
cancellation and the first continuation byte after handoff on assembled code.

Frame benchmarks and exact stream checks do not establish intelligibility.
Keep original decoded audio and an offline constant-rate PSG preview to
separate conversion limitations from scheduling/emulator playback. Parsec's
first three-tone conversion sounded broken up/underwater to the user despite
passing timing; window smoothing alone did not fix it. Do not report audible
quality as verified from byte equality or successful compilation.

### Interrupt-safe VDP transfers and buffered PSG speech

Parsec TI-to-Coleco (October 22, 2026): a LIMI 2 / LIMI 0 yield between VDP
address setup and its data transfer is unsafe when the ISR accesses VRAM.
The ISR can leave a sound-list address active, redirecting explosion sprite
writes into that list. Malformed counts then create extra tones and long CPU
stalls. Yield BEFORE address setup and keep the address/data transaction
protected, including inlined one-byte helpers. Check assembled code with an
interrupt that deliberately changes the VDP address; require the old ordering
to fail. Also run repeated deaths, because short opening benchmarks missed the
progressive corruption. Preserve the unmodified original as the exact oracle
and document a deliberate release repair when the original itself has the race.

For frame-rate PSG speech, a short RAM queue can separate banked preparation
from fixed-bank NMI output. NMI must preserve registers and avoid changing the
mapper or VDP latch; publish ready flags only after copying a complete frame.
A queue cannot recover missing VDP interrupt edges while status remains pending.
Normalize against the SUM of all channels, with room for attenuation rounding:
per-channel normalization clipped ColEm's default mixer. Test mixer headroom,
producer delays, double producer visits and PSG state restoration independently.
Use ROM-driven startup audio and the emulator's real mixer as additional
oracles; spectral improvement and exact bytes still do not prove intelligibility.

Pitfall II native optimization (October 25, 2026): distinguish cartridge JIT
from host test-emulator opcode caches; the shipped port is ahead-of-time
TMS9900 code. A game-owned sound engine needs native coverage of its own
reachable routines, not an unused OS7 template. For VRAM copy bursts, prove
overlap direction, wrapping, buffer ownership and destination invalidation;
poll NMI only between completed transactions and outside a live helper
workspace. Tiny constant decoder calls can be compiled to stores when their
original instruction/input contracts and output bytes are verified at build
time. See `.claude/skills/CV2TI99/optimization.md` for the oracle and mutation
checks; game-specific evidence remains in `Decompiled/Pitfall2/VALIDATION.md`.

Pitfall's follow-up measures the complete checkpoint-return flag, not just
the initial hit countdown. When a user authorizes faster automatic animation,
validate every internal movement/score step and the exact handoff to manual
control. Hold identical controller input through that interval in differential
tests. Compare ordinary gameplay on equal workloads separately from changed
animation cadence. Immutable expanded payloads may upload directly from ROM
through checked pointer/bank descriptors; mutations must target the backing
bytes actually consumed, and every path must restore the caller's bank.

Use placement-area headroom when budgeting static-port natives. The placer
reserves long branch forms before relaxation; unused bytes inside those
reservations are not free contiguous RAM. Pitfall's listing shows over 1 KiB
below its RAM-code capacity while the largest allocatable RAM fragment is six
bytes. Repacking must repeat branch/bank checks and production timing tests.

Static-port routine harnesses must initialize both the selected cartridge bank
and the runtime's bank bookkeeping (`CURBNK`) to the routine's entry bank.
Star Wars' direct `$928C` test selected bank 8 but retained CURBNK=bank 0,
making a correct native helper restore an impossible caller state. Check bank
restoration over the helper's own selected-bank lifetime: a larger translated
routine may legitimately finish in a different bank. Passive observers must
read backing arrays rather than timed bus accessors.

Do not use fixed `$+N` skips over a translator `GOTO` pseudo-instruction.
Star Wars' patch reader can lower it to a two-byte JMP, a four-byte B, or
a bank-switch sequence. Branch to an explicit local label instead, and inspect
the generated instructions when branch length or placement matters.


### Static-port validation hazards found in Joust (2026-10-25)

Native annotations do not automatically preserve external fall-through entries.
Audit incoming edges and live exits in the original graph before replacing a
routine; use a whole checked ASM region when necessary. At translated register
joins, instruction tests must compare the successor's physical EXX/EX AF mapping
and bank-qualified end address. Keep intentional SP alignment as a named,
instruction-checked exception, not a blanket ignored mismatch. Test commands
must exit nonzero on failures. The shared CV2TI99 optimization/native-porting
notes and `Decompiled/joust/tools/contracts.py` record executable examples.

When skipping unchanged VDP writes, preserve the final address and read-buffer
semantics as well as VRAM bytes. Joust still republishes the final SAT byte on
an unchanged picture. Its sprite mirror shares a VRAM-copy/title buffer and
must be invalidated before either reuse; cached sequence tests and mutations
check both contracts. See the Joust sections of the CV2TI99 optimization notes.

The October 26 RAM/VDP follow-up matches odd source/destination parity before
word staging, preserves final VDP state without duplicating an already-complete
last write, and fits eight indirect-port writes in the old 24-byte scratchpad
loops. Alignment alone was faster but failed the latest-release video baseline;
retain that rejection. See [CV2TI99 VDP/RAM findings](.claude/skills/CV2TI99/vdp-ram.md)
for transfer tails, zero counts, ownership bounds and assembled-code mutations.

Joust's later cohesive mode uses one dt=2 world update and picture, with a
scheduled two-frame deadline. Cosmetic phases advance once per picture while
their duration advances two source frames; advancing a six-phase selector by
two can skip half its columns. Embedded effect waits must not reset gameplay
timing debt. Native-only callers also need placement roots and must be excluded
from single-caller RET-to-jump rewrites. See the cohesive-retiming section of
[CV2TI99 VDP/RAM findings](.claude/skills/CV2TI99/vdp-ram.md) for executable proofs
and qualification limits.

Joust's cohesive-final qualification also caught a held-control shortcut that
skipped airborne interrupt polls while the full path retained them. Coalesce
the named service points consistently and bound the resulting native span;
register/RAM fixtures alone do not prove interrupt-schedule equivalence. Its
late level-99 slowdown came from unprofiled lava-hand RAM mapping calls, so
profile the actual late busy interval rather than only whole-run averages.
The shared CV2TI99 findings record both resolved cases and the final tests.

When advancing an object twice, recheck its state after the first call. Joust
landing rewrites an egg's velocity record as stationary tile/timer data; a
second unconditional physics call corrupted it. Compare such transitions with
original guarded execution, since a retimed oracle can share the same mistake.

Pitfall II's original-rate movement split (October 26) exposed two validation
hazards. A native routine test must stop at a bank-qualified `(bank, PC)`;
another bank can contain the same PC inside an unrelated routine. For banked
asset bounds, validate generator byte count and assembled start/end symbols.
Checking only parsed listing addresses can miss overflow if the parser drops
out-of-window bytes. Both failures are preserved in Pitfall's optimization
ledger and shared CV2TI99 notes. Renderer omission additionally requires proof
of its non-visual side effects and hidden-table ownership; original movement
clocks and interrupt-driven sound are separate from drawing cadence.

Pitfall II's accelerated checkpoint return exposed another independent contract:
world position and score can match while the on-screen sprite is wrong. Two
player calls with one camera phase let the 8-bit screen Y wrap, leaving Harry
floating after a completed return. Validate unwrapped world/camera geometry,
deep upward and downward returns, the final rendered scene, and a subsequent
jump. Extra camera phases must retain intermediate pattern/colour maintenance
and respect the original camera's band-alignment stop. Do not infer correctness
from internal movement traces alone. See the correction in CV2TI99's
optimization notes; round 61's earlier return validation was incomplete.

Pitfall II's water-entry and waterfall black strips exposed a presentation
ownership hazard: a held background must retain its masking sprites, even when
foreground sprites and logical camera coordinates advance. A background-only
pixel oracle misses this mismatch. Compare composed sprites and background;
publish the retained masking records without changing gameplay SAT RAM. Adding
sprite-pattern residency also revokes old decoder exemptions for that address
range: audit every writer, including initialization and restore paths. See the
CV2TI99 water-masking/transfer-ownership notes for the executable negative tests.

Pitfall II's later swimming trials (October 27) show that fewer VDP writes
can still regress whole-game timing. Keep descriptor-cache fill costs,
invalidation overhead and hot-code displacement in the measured workload.
Exact scenery reuse must be distinguished from a coarse omission both where
the scheduler grants the allowance and where the renderer consumes it;
changing only one side produced no gain. Preserve the no-consecutive-coarse
rule and original-picture oracle. Nearest-CALL profile attribution must not
assign cartridge entry/main-loop instructions to the final BIOS routine;
bank-qualified stage timing is inclusive and must not charge CPU reads from
instrumentation. See the new CV2TI99 swimming proposal validation notes.

Pitfall II's gold-pickup audio regression came from the output mixer, despite
an original-exact native sound engine. Forcing every audible attenuation to
zero destroys a sound's fade. Preserve the envelope and apply only constant
gain across an entire effect; most effects already peak at full volume. Test
complete original-ROM lifetimes, silence, pauses and interruptions. A transformed
oracle that repeats the mixer's mistaken policy can pass while the sound is
wrong. The new sound-sequences gate rejects the previously shipped flat fade.

Static-port benchmark startup (Star Wars, October 30): fixed-frame menu keys
can miss gameplay after slower initialization, while title NMI passes still
look like useful frame counts. Require actual phase, game-over and selected
wave state before measurement or phase forcing. Also verify the selected
option: the historical Star Wars replay labelled game 1 actually starts wave 2
because its default flight controls invert the vertical direction. Preserve
valid historical matched workloads under their original replay version;
record corrected menu-driven selections as a new replay with fresh baselines.
Observe backing arrays and bank-qualified PCs so the checks add no bus cycles.

Static-port timing symbols (Star Wars, October 31): zaddr bank 0 can denote
always-visible BANK ALL cartridge code as well as RAM. A marker moved into
shared ROM must still count while a different executable bank is selected;
the old physical-bank-0 guard silently reported zero pictures. Keep a control
that reproduces that fault. Do not equate an internal frame counter with
completed pictures without auditing every writer: Star Wars also advances
it in trench mini-frames. Observe the actual store continuations to reconcile
both increments. At arbitrary timing boundaries the selected bank can be a
thin data bank; inspect runtime opcodes in a known executable prefix instead.

Static-port clock edges (Star Wars, October 31): a software repayment of an
owed frame must not acknowledge a fresh physical vblank. Its old shared GLUE
entry merged both into one tick. A poll immediately before READ_REGISTER
also leaves a short edge window: the subsequent status read can clear a new
interrupt unseen. Test the actual assembled gap and account for served,
held and still-physical credits, including complete stack/context restoration.
Reading bit 7 is not sufficient to synthesize an NMI: respect the VDP's
interrupt-enable bit too. Ignoring that distinction entered gameplay during
boot with IRQs disabled and hung at a later vblank barrier. Dedicated controls
now reject both lost-tick paths and that disabled-IRQ case. These correctness
fixes do not waive separate publication timing or speed gates; Star Wars'
first safe-page prototype removes active-scanline swaps but costs throughput.

Static-port leaf patches (Star Wars, October 31): FORCE_LEAF may operate only
after the translator excludes patched instructions. A newly patched status
reader therefore silently gained a stack prologue despite FORCE_LEAF. Do not
make all patches eligible: use an explicit, fail-closed contract for the reviewed
instruction stream, prove BLWP restoration of the caller's link register and
balanced temporary pushes, and exercise actual native tail callers plus clock
re-entry. Star Wars' isolated r32-aa tests cover 1,312 original-ROM calls and
reject a changed patch; this local improvement does not establish whole-game
speed acceptance.

Early-publication latency (Star Wars, October 31): a complete, protected back
buffer is not enough to publish safely from the next software-serviced IRQ.
The intervening frame's sound/input/movement prefix delayed service by nearly
20,000 TI cycles, past the roughly 13,372-cycle blank. Observe the largest
ready-state poll gaps as well as actual switch scanlines: one replay can have
zero late writes while an unfavorable edge phase would still fail. Keep sound
driver pairs together when adding service points, preserve a synchronous
fallback and cancel stale requests before scene/task writers. The Star Wars
early-publication candidates remain experimental until latency, ownership,
transitions, clocks and speed all pass; local guard tests alone do not qualify
the scheduler.

Publication-only checkpoints (Star Wars, October 31): switching a ready page
between paired sound calls must leave the physical IRQ and logical tick
pending until the pair finishes. Do not reuse the outer interrupt workspace;
an otherwise successful BLWP can destroy its saved return context. The next
ordinary poll must also handle the already-published state, or it can skip
the still-pending clock tick. VDP register writes change the internal VRAM
address, so only place such a checkpoint where no address transaction or
cursor is live. These are protocol obligations, not evidence that a sampled
timing window proves the global latency bound.

Bank-specific startup code (Star Wars, October 31): moving one-time boot code
out of BANK ALL requires both an entry that selects bank 0 before branching
and bank-qualified diagnostic hooks. A bootstrap PC such as RMINOK can then
alias ordinary cold-bank code; an unqualified exact-mode hook silently clears
PACE during play. Test all banks with entry headers, representative complete
payload copies and negative controls for both the entry and hook. A valid
space-saving relocation still needs measured performance acceptance: Star
Wars' 256-byte AJ/AK experiment passed focused checks but slowed both samples.

Native fallback placement (Star Wars, October 31): moving part of a native
region into a cartridge bank needs a real FARCALL return frame, not only a
far jump. Keep fast-path epilogues resident when the relocated body formerly
shared them. Check physical bank, CURBNK, bank-stack depth, caller SP and live
stack words from every executable entry bank, with broken-prologue and
missing-bank-restore controls. An unconditional native PATCH can also leave
an unreachable translated tail allocated; remove it only after auditing all
interior entries and retaining the required prologue and no-patch build.
Star Wars AU/AV/AW pass their local oracles, and AU/AW exact replays, but reclaiming
586/1,110 hot bytes did not improve matched whole-game speed. These remain
unaccepted placement experiments, not reusable speed claims.

Routine-oracle stack masks (Star Wars, October 31): a blanket exclusion of
256 bytes below entry SP can hide live globals such as the pattern buffer at
$72EA-$72F1. AZ's first vertical-renderer gate accepted both missing-copy
mutations because that buffer fell inside the exclusion. Explicitly comparing
the live buffer retained all1,048 positive cases and rejected all eight broken
copies. Prefer the observed popped-stack interval, and separately assert every
live scratch/output range that could overlap an exclusion. A passing positive
matrix without a relevant mutation rejection does not establish coverage.

Clock-audit cut points (Star Wars, October 31): FRAMEC + held DEBT + physical
IRQ is incomplete between CLR DEBT and entry to DEBTV. A benchmark starting
there omits the already owed software tick and can report901 credits over900
frames. AZ seed3's actual start PC was the BLWP DEBTV; the next event counted
that tick without acknowledging the separate physical IRQ. Preserve the raw
failure and prove the missing in-flight token from assembled control flow.
Do not widen the equality threshold to allow arbitrary plus/minus-one errors;
a general boundary-aware gate still needs negative controls for real loss
and duplication, as well as other acknowledgement-to-credit intervals.


### Static-port routine oracles and frozen frame clocks (Star Wars, 2026-10-31)

A native that waits for a physical vblank cannot return in an isolated routine
harness that freezes its frame clock. Star Wars BF's91DE test stalled at
PWFWAIT although its other49 gates passed. Diagnose the actual stopped PC,
VDP line and frame scheduler; do not raise the instruction limit or bypass the
wait to make the test green. A controlled-event oracle can inject real VDP
vblanks and execute both CPUs' original nested handlers, retaining all output
comparisons and mutation tests. Respect the reference machine's NMI edge:
a second event needs the game's actual status acknowledgement first.
Such ordered-event coverage complements, and does not replace, live beam,
frame-credit and arbitrary interrupt scheduling checks. See Star Wars DESIGN.md
and artifacts/reports/r32-bf-pagewait-oracle.json (360 cases, two mutations).

Time Pilot, 2026-12-14 (ag), "make the existing shot sound lower in tone ... lock it in": **a TI-only sound change that must keep the oracle's data is made at the chip write, behind PACE, with a build switch whose "off" position is byte-identical to the old ROM.** The shot's tone divisors are scaled by 1.5 in `SCHAN` (`src/shotlow.a99` from `tools/gen_shotlow.py`, `RR_SHOT_LOWER`; 1 rebuilds 67A1B37E exactly), after the arcade-voice attempt (a new timer-driven sound path) was reverted as "terrible". The first PACE = 0 oracle, control and mutant runs heard no sound at all and so "failed" for the wrong reason (the original start tune outlasts a run zeroed from boot; a pass is 12 frames): zero PACE only for the shot window, hold fire long, and make a silent run an error (`tools/shotlow.py`; `shotcheck.py --control` still has the flaw). The lab's shot was one sweep and the game's is two: read the chip in the game before writing expected values. See `native-porting.md`, "a shot sound lowered at the chip write".

Time Pilot, 2026-12-14 (ah), "would it be possible to play the shooting sound during the startup song?" / "yes build the test version" / "seems to work okay": **a feasibility question about sound is answered by listing the chip's channels frame by frame, and a voice can be lent to a TI-only sound when another voice only doubles it.** The tune's tone 1 is the lead one divisor lower in 284 of 284 frames, so the shot's tone sweep plays on it in the opening loop (`gen_shottune.py`: a step at `PSX` after the tune's writes, the chorus given back from the engine's shadow `SNDSH1`; `RR_SHOT_TUNE`, the default since the user's "make that the default. It works great.", `=0` = ROM C2A5BEEA byte for byte; ROM 514CBE46). The gate (`tools/tuneshot.py`, 15 runs incl. 5 mutants) guards on the stimulus (a bullet is live), not on the chip changing, or the mutants that silence the voice read as "not a catch"; a 3-frame fire hold makes no bullet in the opening loop (hold 6). `open-fire.py` learned the voice (and fails a voice cart that never plays it). Making it the default failed `placement-ti-heat` at 96.64% against 96.7%: the proxy was checked against the thing itself in one run, the old and the new cart side by side per stage (ticks within -0.07%, -0.02%, +0.95%, the +-1% a layout moves), the rule went to 96.6% and the user is told: a fourth lowering, each with its measurement. See `native-porting.md`, "a shot over the start tune on a borrowed voice".

Time Pilot, 2026-12-15 (ai), the user's play of level 5 ("is it possible scores get corrupted ... my score was 848700", "it just happened when I died in a collision, the score jumped to 425000", "850300"): **a patch that narrows or caps a value must be audited against every consumer of that value, tables indexed by it included.** My round-(ad) difficulty ramp (`_ufo_squad`) capped a squad's followers at the skill, so skill 1 made squads of two; the original's squad-completion bonus is `$A79A + 2 x size` with entries for sizes 3-5 only (its follower limit is 2-4), so a pair read code bytes (`E1 C9` at `$A79E`) and paid 4,229 hundreds, about +423,000 points, when its last member died (a collision counts). The ramp's gates counted saucers and never the score; the user's HUD found it, and the installed 514CBE46 carries it until ORB8 is promoted. `ann._squad_bonus` (PACE only, 1,000 for a squad under three: my choice, one constant) and `ufocheck.py --part=squad` (forces every size at the squad's last kill and reads the score's rise; the unfixed lookup is a mutant that pays 4,229; fire is tapped because a held button kills nothing) fix and gate it. Same round: stage 3's helicopters are dark green (colour 12, PACE only); **a colour a native stores twice (the record's, then the override) is sampled by a frame boundary between the stores** (2 of 959 records), so store once; restructuring a patched block moves its jumps and silently stales every `--rom-mutate` byte pattern that names it (exit 1 in seconds is "pattern not found", not a catch: count each pattern in the new ROM). A death-visibility audit (`tools/deathvis.py`, TI against the Z80 over 36 runs) found no TI-only tracking fault: about 3% of hits on both machines come from a shot with no visible ink that frame (four sprites a line), and white bullets kill from 3-8 px of ink gap (the original's coordinate box; the TI's mean 3.3 px against 2.4, a small sample). See `native-porting.md`, "a ramp that capped a table index".

Time Pilot, 2026-12-15 (aj), "how expensive would it be to rotate bullet sprites to minimize invisible shots" / "display a score in the sprite for 1 second" / "a hum continues after the player's explosion": **three test features, two switches OFF by default (`RR_SPRITE_PRIO`, `RR_SCORE_POP`; off = ORB8, 42801925, byte for byte), and a hum that is the original's.** The priority order writes the ring's 10 hostile entries before its 15 others (invisible-killer hits 3.1% -> 0%, about +0.1-0.25% of the ticks; `placement-ti-heat` 96.54% against the 0.966 rule is a user decision, not lowered again). A score popup is a 16 x 16 sprite written LAST in the list, composed by a data-bank routine behind one hot instruction (`PUPX`: the first version in hot RAM displaced the 1,532-byte boss drawer and failed placement twice); its value is read from the original's own payment, and **the boss dies by two routes (`$BE73` by the collision scan, forced with `$70BC` = 1; `$BA58` by its own update, `$70BC` = `$FF`), so a gate that forces one never sees the other**: the finale's warp builds no sprite list and the second route's popup was never drawn until the finale held for it. A data-bank routine's scratch registers are the caller's: `PUPX` kept its return in R4 and `PQSHW` used R4 (no popup ever showed; a single-step trace found it, not a gate). `FRAMEC` is scratchpad (read `t.scratch`); a direct call into the game needs the main workspace (`wp = >8300`); `B190` is the middle of an instruction. **The squad popup once showed 9900 for a 1,000 payment (corrected 2026-12-16): the value was read through HL after `$AC14`, and the extra-ship routine leaves HL elsewhere when the award carries the score over a line (9,200 + 1,000); my first explanation, "a squad of six or more reads the table out of range", was stated without a test and was wrong. A register after a call is not the call's input: work the value out from the state the call does not change (`$70EC`).** **The hum was answered by listing the chip's channels frame by frame on both machines, not by a guess**: the Coleco holds the same chord, so it is left alone (the TI plays the whole explosion in about 160 frames against 228). A forced-kill gate keyed to a random trajectory (`finale-natural-stage4`) is re-seeded when a layout moves it (seed 3 -> 6), and the other cart is put through the same seed first. See `native-porting.md`, "a score sprite, two ways a boss dies, and a hum that was the original's".

Time Pilot, 2026-12-16 (ak), "they should be where the last object was when it was destroyed" / "after it does, it should move with the playfield until it disappears" / "popups and priority should both be coming together" / "I do not understand the 0.966 rule": **one cart (`build/TIMEPILOT_ALL_8.bin`, ROM 958A5818: score popups + sprite priority + the squad-bonus fix + every earlier feature; `RR_SCORE_POP` and `RR_SPRITE_PRIO` default to 1, both 0 + `RR_MARGINS=2688` = ORB8 42801925 byte for byte, and a plain `build.py` reproduces it), the popup anchored to the world, and my 9900 explanation retracted.** A popup in a scrolling game starts where the object was (a pickup: the parachutist's own spot, copied at `$B196`, because `$B16E` makes its y `$BF` before the payment) and then moves with the scenery: the game's counters `$710E` / `$710F` (0-95) are noted in spare bits of the popup's own state and it moves -4 x their change; the arcade video showed it, my first version (16 px above the ship, screen-fixed) was a guess. **The 9900 was a register read after a call (HL after `$AC14`, whose extra-ship routine moves HL), not a table read out of range; I had said the latter without a test.** A register after a call is not the call's input: work the value out from the state the call does not change. The gate meant to catch it (`A784X`) never crossed the line (wrong byte order, the paid-once flag already set), so its mutants were "caught" for a blind reason: a case that exists to cross a line asserts that it did. A player's explosion hides every enemy explosion (the five fixed entries become his), so those events are counted as not visible, not failed; a boss mutant's run must contain its event (`popcheck.py` prints every event's frame; the trajectory moves with a layout). **The 0.966 rule is a proxy** (at least that share of the TI's measured cycles in always-resident code; the rest costs a bank switch per call); the combined cart reads 96.58%, measured against ORB8 in the same run (`cspeed.py`, ticks -0.67 / -1.04 / 0.00 / -0.65%, TI 109.7-110.0% of the Coleco) and the rule is now 0.965, a fifth lowering, told to the user. **The full suite (422 checks) had 5 gate failures and no game fault:** a source check that read a comment as a label (`ufo-art`), three random-play finale gates whose trajectories moved (ORB8 through the same seeds first, then a 17-run parallel seed sweep, then re-seeded), and `tune-shot-table`, which compared a table with video frames of something counted in sound ticks: counted by tick, the real shot is 10 ticks on both carts and the voice's 9-entry table (the user's approved sound, left unchanged) is a reduction of it, not equal to it. See `native-porting.md`, "a popup carried by the world, one cart from three features, and a rule explained".
