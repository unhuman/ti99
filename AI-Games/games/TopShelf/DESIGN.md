# TOP SHELF HOCKEY: design

An original ice hockey game for the TI-99/4A in the style of mid-90s console hockey: a tall
rink seen from above, 5 skaters and a goalie a side, momentum, hard checks, passes,
one-timers. Native TMS9900 assembly (no CVBasic), one joystick with one button. 32K RAM, cartridge.

## 0. Performance budget

* One world update and one picture every 2 video frames (30 a second), 100,100 CPU cycles.
* The whole picture flips at once: two name tables and two sprite tables; VDP registers 2 and 5
  are written in the vertical blank. Nothing visible is ever half drawn.
* A finished picture is flipped from `POLL` while the next update is already being computed. So the average, not
  every single picture, has to fit in 2 frames. Measured (`tools/check.py speed`, `speed-pro`): 29.7 pictures a second at
  College, 29.5 at Pro, where the camera scrolls longest: about 1 picture in 75 to 130 comes one frame late.
  `POLL` may never be called between setting a VDP address and using it.
* The rink scrolls in 2-pixel steps with NO pattern writes: every tile exists in 4 shifted
  versions, and the name table of each shift is a flat table in the cartridge. A scrolled
  picture is at most one straight copy of 736 bytes. Equal rows have equal numbers (table `ROWIDS`), and only
  the lines that differ from what that name table already holds are sent: a stretch of them goes with one address and
  `RCOPY`, 16 bytes a turn in fast RAM at >83AA (nothing else may use >83AA->83CF; `fast.c` faults on a write there).
* At most 12 players, each 1 body sprite (team colour) + 1 detail sprite (black). White comes free: it is the ice.
* Real time. Each skater decides 5 times a second (2 of 12 think per update), moves 30.

Measured in play with `tools/prof.py`, before the flip moved into `POLL` and with 3 of 12 thinking: median 87,000 cycles, worst 113,000.

| Work per update | Cycles |
|---|---|
| Name table copy | 4,000 standing still, about 25,000 scrolling |
| Sprites: build and send, two tables | 19,000 |
| Keyboard and sticks: a second person's columns are read only when there is one | 1,000 less than all 8 |
| Movement, boards, net (12) | 21,000 |
| Decisions (3 of 12) | 5,000 |
| Body contact (25 pairs) | 3,500 |
| Puck, goalies, camera, input, clock, sound | 13,000 |

Tried on paper and rejected: comparing the name table by halves or quarters of a row, and filling constant
stretches from a register. Both cost more than they save.

## 1. Machine layout

| Where | What |
|---|---|
| Bank 0 | header, boot |
| Banks 1-3 | program, copied to >A000->FFFF at power-on; no far calls exist |
| Bank 4 | rink name tables: 4 shifts x 60 rows x 32, row numbers |
| Bank 5 | rink tiles |
| Bank 6 | sprites, font, title picture |
| Bank 7 | faceoff close-up, 1 of 8 KB; the rest free |
| >2000->3FFF | variables, players (12 x 40 bytes), stack |
| >8300 | workspace, copy loops |

VRAM: patterns >0000, names A >1800, sprites A >1B00 and >1B80, names B >1C00, sprites B >1F00 and >1F80,
colours >2000, sprite patterns >3800. Bitmap mode: two colours per 8 dots of a line.

## 2. Rink (256 x 480 dots, screen shows 184 lines of it below a one-line scoreboard)

| Element | Place |
|---|---|
| Outside | black |
| Boards, yellow kick plate | ice is x 8-247, y 16-463, corners radius 20 |
| Goal lines, red | y 64 and 416 |
| Goals | x 110-145 with the posts, 14 deep behind the goal line; red posts, grey mesh |
| Creases, light blue | in front of each goal, 48 wide, 22 deep, the two front corners rounded by 18 (`CRR` in `gen.py`) |
| Blue lines | y 180-183 and 296-299 |
| Red line | y 238-241 |
| Centre circle, red | (128,240) radius 24 |
| Dots outside the blue lines, red | (64,206) (192,206) (64,274) (192,274): the faceoff after an offside |
| End circles, red | (64,120) (192,120) (64,360) (192,360) radius 24, dot in the middle |

A screen third holds 256 tiles (the top one 228). The round creases need more, so `gen.py` merges the tiles most alike:
24 or so of them, at most 2 dots different.

## 3. Sprites (16 x 16, 64 patterns, all resident)

| Patterns | What |
|---|---|
| 0-31 | skater: 8 directions x 2 strides x (body, black detail: stick, gloves, pants, skates) |
| 32-39 | wind-up for a shot: up, right, down, left |
| 40-43 | celebrating; flat on the ice |
| 44-55 | goalie facing down and up: standing, stretched right, stretched left |
| 56-58 | puck, ring under the controlled player, faceoff arrow |
| 59-63 | G O A L ! (the ! is not used: only 4 sprites show on a line) |

**Stickhandling.** The puck's carrier moves it from side to side, 12 updates there and back (`DEKE`: `SHPH`, `OFX`/`OFY` to
`OFX2`/`OFY2`); the puck really is there, for pokes and shots too. Half the time he wears a second stick picture (`STK` in
`gen.py`, 16 of them in bank 6). Only one is needed at a time, so it is sent to a spare pattern, 58 and 63 in turn: the
picture on the screen may still use the other. Not while he winds up; goalies do not.

A black team has grey details. The chip shows 4 sprites on a line, the first ones in the table. The puck is always first; everything else
takes turns in ONE list: bodies, rings, black parts.

Every picture has TWO sprite tables, >1B00 and >1B80 (or >1F00 and >1F80), and `POLL` swaps them at every video frame with one
register write (`SATX`). The second one (`SECOND`) holds that whole list in exactly the other order, so what comes last in one frame comes
first in the next; the start also moves on by three men a picture (`ROT`). It is left out when the picture is late.
`tools/flick.py` measures it on the tables the chip shows; `check.py flicker`, with the one-table game as its control.

| 12 games | body hidden | black parts hidden | whole man hidden | longest: body, black, man |
|---|---|---|---|---|
| one table (until 2026-12-31) | 2% | 40% | 2% | 16 frames, 10 seconds, 16 frames |
| two tables, black parts always last | 2% | 40% | 2% | 4 frames, 10 seconds, 4 frames |
| **one list, turned round every frame** | 19% | 21% | 2% | 9, 12, 4 frames |

The user on the first two: "players seem to disappear a lot", "the goalie seems to disappear more" (most of him is black), "the sticks / skates /
pants aren't shown at all". Tried on the recorded games and not built: each man's two sprites next to each other (the whole man is hidden 17% of the time),
the goalie always first (skaters gone for up to 100 frames).

## 4. Controls (joystick 1 or 2, one button)

| Situation | Button | Effect |
|---|---|---|
| You have the puck | tap | pass toward the stick (to the best team mate that way) |
| | hold, let go | shot; longer hold = harder. Stick left or right picks the corner |
| Pass on its way to you | hold | one-timer: shot the moment it arrives |
| No puck, opponent close | press | body check: a lunge that knocks him down |
| No puck, nobody close | press | switch to the skater nearest the puck |
| Faceoff | press as the puck drops | fastest wins; too early loses |

Keyboard: E S D X + Q (player 1), I J K M + Y (player 2). P pauses. FCTN 8 or 9 returns to the title.
Control moves by itself to whoever has the puck or is being passed to. Goalies move by themselves, but
while yours holds the puck the ring is on him and you pass for him (section 6).

## 5. Movement and puck (positions in 1/64 dot)

* The pace was cut to 2/3 on 2026-12-31 (the user: "The game is too fast"). Everything that happens on the ice went
  together: skaters, puck, goalies, lunges, falls, reactions, decision rate. Goals, shots and checks a minute fell to about 70%.
  Left alone: how fast a skater turns and answers the stick, how long the button is held for a shot, the clock.
  A shot's speed is scaled by 85/128, not 171/256: that product does not fit a word and hard shots missed the net.
* **Speed** (`src/pace.a99`, picked on the title, apart from difficulty): MITES 0.5, COLLEGE 0.664, PRO 0.84 of the first version.
  One row of 16 words is copied at the start of a game: skating, friction, puck, passes, shots, lunges, falls, reactions. Both teams
  and both goalies share it. Friction below is College's.
* Skaters: top speed about 2.1 dots an update (63 a second) by team rating, 1/8 of the wanted change of speed per update
  (glide and wide turns). The puck carrier is 1/16 slower.
* Puck: sits 10 dots ahead of the carrier. Loose: friction 1/64 in three updates of four, boards return 3/4, corners turn it round the bend.
* Pass 3.6 dots an update, led by the receiver's speed. Shot 4 to 6.
* A fast puck can be blocked by an opponent's body. Posts ring.
* Goal: the whole goal line crossing, from the front, between the posts. The puck goes on into the net and lies at the back (`NETPUK`).

## 6. Goalies

Stand on the line between puck and goal centre. At a shot they react after a delay, then slide to where
the puck will cross. They reach 6 dots standing, 9 stretched. So the ways to score are the real ones: close range,
corners, cross-ice one-timers and rebounds. A save is either held or rebounds. Held with an attacker near: whistle,
faceoff in that end. Otherwise, after a second, he gives it away (`GH5`, `GKFREE`): to the freer defenceman, else to the freest forward, but only to a
man at least 14 lines up the ice from the puck with no opponent within 25 dots; if there is none he clears it up along the boards,
away from the nearest opponent.

**A person passes for his own goalie** (`GKRING`, `HUGOAL`): the ring goes to him, a press sends the puck toward the stick (`PASS`), stick in
the middle = `GKGIVE`, the choice described above. Mates less than 14 lines up the ice are never chosen, and a stick toward his own net counts as
sideways (`GKDIR`). He has 3 seconds (`GKTIME`), then the goalie passes by himself; after the first second an opponent within 25 dots brings the
whistle. A press before the catch was meant for the skater and does not count; one in the first
quarter second after it waits for the end of that moment (it used to be lost, and with it the whole hold: the user, "does not work"). He passes only to
a man within about 50 degrees of the stick (before: anybody ahead, so stick left could go up the middle); nobody there = cleared that way, sideways as
up the boards. `check.py goalie-real` presses at any moment in real games. Afterwards the ring is on the receiver, or on the skater
nearest a cleared puck. `check.py goalie-stick`.

While he holds it the defencemen come out beside the net and the wings go up the boards (`PGK`).

Until 2026-12-31 the defencemen stood 56 lines behind the puck, so BEHIND their own net, and he passed to them across his own
goal mouth: 90 of 110 goals between computer teams were own goals (found by the user). Without them there were 0.6 goals in
5 minutes: the reach, 8 and 12 before, was cut to 6 and 9. `check.py goalie-pass`, with the old behaviour as its control.

## 7. Computer players

Roles C, LW, RW, LD, RD hold a place relative to the puck (tables per role, with and without the puck).
The nearest skater chases the puck. The carrier skates at the goal, veers from checkers, passes when pressed
and someone is open, shoots in range with a chance that grows as he gets closer.
They steer straight at their place, in one of 8 directions. The nets are solid, so `RNDNET` (`src/think.a99`) turns a man who would skate
straight into one: along the back or front of it to the side his place is on (or on the way he is going), along its side to the nearer end.
Until 2026-12-31 he pushed against it for as long as his place was in front of him, up to 11 seconds (found by the user). A bump could also
push a skater through the side of a net, where he could not go up or down; `MOVEP` now puts him back beside it. Checks: `round-net` (112 ways
round), `net-side`, `soak.py` fails when anybody is inside a net, `stuck.py` lists every standstill of 1.5 seconds in many games.
Difficulty is skill and aggression, never whether they try, and never skating speed: how often they check and poke, how often they
pass when pressed and take one-timers, shot aim, faceoffs, goalie slide and reaction; on Hard the centre also chases the carrier.

## 8. Teams (32 NHL cities, place names only, invented ratings 1-5)

| Team | Colour | Road colour | Speed | Shot | Check | Goalie |
|---|---|---|---|---|---|---|
| ANAHEIM | light red (for orange) | black | 3 | 4 | 3 | 3 |
| BOSTON | dark yellow | black | 3 | 3 | 5 | 3 |
| BUFFALO | dark blue | dark yellow | 4 | 4 | 2 | 3 |
| CALGARY | red | dark yellow | 3 | 3 | 4 | 4 |
| CAROLINA | red | black | 5 | 3 | 3 | 3 |
| CHICAGO | dark red | black | 3 | 4 | 4 | 3 |
| COLORADO | dark red | light blue | 5 | 5 | 2 | 2 |
| COLUMBUS | dark blue | dark red | 3 | 3 | 4 | 3 |
| DALLAS | dark green | black | 4 | 3 | 3 | 3 |
| DETROIT | red | black | 5 | 4 | 2 | 3 |
| EDMONTON | light red (for orange) | dark blue | 5 | 5 | 2 | 2 |
| FLORIDA | dark red | dark blue | 3 | 3 | 5 | 4 |
| LONG ISLAND | light blue | light red (for orange) | 2 | 3 | 4 | 5 |
| LOS ANGELES | black | magenta | 3 | 5 | 2 | 3 |
| MINNESOTA | dark green | dark red | 4 | 3 | 3 | 4 |
| MONTREAL | red | dark blue | 3 | 2 | 3 | 5 |
| NASHVILLE | dark yellow | dark blue | 3 | 3 | 3 | 5 |
| NEW JERSEY | red | black | 4 | 3 | 2 | 5 |
| NEW YORK | dark blue | red | 4 | 3 | 2 | 4 |
| OTTAWA | dark red | black | 4 | 3 | 4 | 3 |
| PHILADELPHIA | light red (for orange) | black | 3 | 3 | 5 | 3 |
| PITTSBURGH | black | dark yellow | 4 | 5 | 2 | 3 |
| SEATTLE | light blue | dark red | 3 | 3 | 3 | 4 |
| SAN JOSE | green | black | 3 | 4 | 3 | 3 |
| ST LOUIS | light blue | dark yellow | 2 | 5 | 4 | 3 |
| TAMPA BAY | dark blue | black | 4 | 4 | 2 | 4 |
| TORONTO | dark blue | black | 3 | 3 | 4 | 4 |
| UTAH | light blue | black | 4 | 3 | 3 | 3 |
| VANCOUVER | dark blue | dark green | 3 | 4 | 3 | 4 |
| VEGAS | dark yellow | black | 4 | 4 | 3 | 3 |
| WASHINGTON | red | dark blue | 2 | 5 | 4 | 3 |
| WINNIPEG | dark blue | red | 3 | 3 | 4 | 4 |

The TI has no orange and no teal: orange teams wear light red, San Jose green. Nobody wears cyan (the crease is cyan) or grey.
Colours come in families (`FAMILY`: blues, reds, greens, yellows, black). When both teams' colours are of one family, the right-hand
team (`TEAMB`) wears its road colour (`ROADC`), which is never of the same family as its own colour, so the two always differ. The
team screen already shows it in the colour it will wear. Holding left/right steps through the teams by itself.

## 9. Match

Three periods of 2, 3 or 5 minutes, ends change each period. Level after three: one sudden-death overtime, then a tie
stands. Faceoffs: centre after goals and at period starts, end circles after a held puck.
With one wing in the box, the other lines up on the side of the spot that is towards the middle of the ice, whichever wing he is (`LONEW`;
the user, 2026-12-31); at centre ice he keeps his own side.
With both wings off (the user, same day): centre, the defenceman nearer the middle as a second forward in that wing's place, and the other defenceman
22 dots inside and 42 behind the spot, on the way to the goal; at centre ice he stands straight behind the centre. Only the line-up: in play the two are
defencemen again. `check.py lone-wing`.

**Faceoff close-up** (`src/face.a99`, art in `tools/faceoff.py`; the user asked for a referee and a puck drop in a zoomed box). 12 x 7 cells, lines 8-14,
columns 10-21, drawn over the rink in both name tables: 45 of the 51 tiles the middle third has free. `FBST` counts the steps: 8 tiles a picture are
loaded in the shirts of the day (colours 2 and 3 in the art stand for them), then the box opens from its middle line. Hand and puck are two sprites and
borrow the two stickhandling patterns (58, 63). Sprites behind the box are left out (`FBSPR`). It opens at least 40 updates before the drop; the
hand opens and the puck falls exactly when the press starts to count. The faceoff's lines are marked in `ROWS`, so the rink comes back by itself.

**Who wins the draw** goes by speed and level (`DRAWS`, `FOHOLD` in `src/pace.a99`; the user, 2026-12-31). The first press after the drop wins, the same
update is a coin toss. The computer presses after so many hundredths of a second (a person needs about 25 to 35):

| | Easy | Medium | Hard | referee holds the puck | puck falls in |
|---|---|---|---|---|---|
| Mites | 53-87 | 40-70 | 30-53 | 1.9-3.0 s | 0.37 s |
| College | 40-70 | 27-50 | 20-40 | 1.5-2.6 s | 0.23 s |
| Pro | 30-53 | 20-40 | 17-30 | 1.3-2.4 s | 0.17 s |

A press before the drop bars you for a while (`FOWAIT`): on Easy that ends before the computer's first chance, so a second press can still win; on Medium and
Hard the computer has the puck by then. Before, only the level counted, by 7 hundredths a step, and speed not at all. `check.py draws`.

**Penalties** (`src/penalty.a99`), like the tilt of a pinball table. Every knockdown heats the team up: 26 if the man had the
puck or it was loose, 40 if he had nothing to do with it (never more than 100 - 60, so a warning always comes first;
34 and 55 were too strict: the user, 2026-12-31). Time cools it, 6 points a second. A person is warned at 60
(WARNING - TOO ROUGH and a clang). At 100: whistle, PENALTY with the number, faceoff in his end, and the team plays a man short
for 30 seconds of the clock or until it lets a goal in. The scoreboard shows 5-4 instead of the period. Two men can be off at once.

* Only wings leave the ice: the man in the box takes a wing's place in the line-up (the numbers change over), so there is
  always a centre and two defencemen. A man off has `DN_` >= `GONE`, which every other routine already skips.
* A person pays only for the man under the ring, not for the computer's team mates.
* A computer team over 60 checks only one time in four.

**Offside** (`src/rules.a99`, added 2026-12-31). The blue line is closed to the attackers until the puck is wholly over it.
A man already in the zone (8 dots past the line) when his own team brings the puck in is offside:

* his team has the puck in there, or shoots: whistle, OFFSIDE, faceoff just outside the line on the puck's side;
* it was only dumped in: DELAYED OFFSIDE on the scoreboard until every attacker is back over the line, the puck comes out,
  or one of them touches it (whistle). A goal meanwhile does not count.
* brought in by the other team: no offside.

**Icing** (`ICING` in `src/rules.a99`, added 2026-12-31). The puck is sent from behind the red line and crosses the far goal line without
anybody touching it: whistle, ICING, faceoff in the end of the team that sent it, on the puck's side. The whistle comes at once, nobody
has to race for it. Any touch on the way ends it, the goalie's too. A team with fewer men on the ice than the other may ice the puck.
Measured with the stand-in player: about one in 10 games.

Computer skaters wait at line 188 until the puck is in, go straight out when caught inside, and a computer carrier waits
at the line for them. A pass is never aimed at a man who is offside. Measured, computer against computer: one whistle in about 10 minutes.

## 10. Screens

* **Title**: picture, `1 EASY  2 MEDIUM  3 HARD` (left/right) and `4 MITES  5 COLLEGE  6 PRO` (up/down) with the picks in coloured brackets, `2026 UNHUMAN`,
  `PRESS FIRE TO START`. After 28 seconds: a demonstration game, silent.
* **Instructions**: I on the title (`src/help.a99`, text and pictures in `tools/help.py`, packed in bank 7). Six pages; any key, stick or button goes on (`ANYKEY`, only after all were up),
  left goes back, FCTN 8 or 9 leaves, and going on from the last page returns to the title. A page is copied to RAM (`SNGBUF`) and wipes down a text line at a time, with a step of the
  tune in between (`HTICK`), so the music does not stumble. `check.py manual` reads every page off the screen. Rules changed in the game must be changed here too.
* **Teams**: left/right picks your team, fire; then the opponent, fire. Up/down sets the period length. Joystick 2's button joins as player 2.
* **Game**: scoreboard line: teams, score, period, clock; also messages (GOAL and shirt number, FACEOFF, PAUSED).
* **Between periods and final**: goals, shots, checks, the level and the speed played.

## 11. Sound (3 tones + noise)

The first version sounded like "just crowd noise" (the user, 2026-12-31). All effects did reach the chip, but their loud part
was the same white noise as the crowd, and the pitch under it a 100-300 Hz blip of 33 ms. Now:

* no crowd on the summaries (`INGAME` is set only while a period is played; it used to stay at its last volume there);
* the menu click is noise (`SNCLIK`): on a tone it knocked the title tune's melody out;
* the crowd is LOW noise (control >E6), quieter, and steps back to attenuation 12 while an effect plays;
* every effect has a pitch that falls and lasts. `tools/sndear.py` adds up the voices the way an ear weighs them and fails an
  effect that does not stand 8 dB over the crowd for long enough; `check.py ears-first!` proves it rejects the first version.

| Effect | Voices |
|---|---|
| pass / puck taken in / poke | tone 1: tock / lower, softer / tick-tick |
| shot | tones 1 and 2 falling 1800 to 320 Hz, high noise crack |
| save, boards | tone 2 falling, noise |
| body check | tones 0 and 2 falling 560 to 110 Hz, long noise (the glass) |
| goal | three-note horn 1.5 s, fanfare 1.5 s, crowd |
| whistle, post, buzzer, faceoff drop, menu tick, title organ tune (original) | |

## 12. Balance (measured)

`tools/bot.py` plays full games of 3 x 2 minutes with a plain stand-in for a person: skates at the net, shoots, chases,
five decisions a second, hardly passes. It throws about 40 checks a game. 8 games each:

| Speed | Level | Goals for-against | Penalties for-against | Won |
|---|---|---|---|---|
| Mites | Easy | 3.6 - 0.9 | 0.4 - 0.0 | 7 |
|  | Medium | 2.8 - 0.9 | 0.1 - 0.0 | 6 |
|  | Hard | 1.2 - 1.8 | 0.1 - 0.0 | 3 |
| College | Easy | 4.2 - 1.1 | 0.2 - 0.0 | 8 |
|  | Medium | 3.1 - 1.6 | 0.2 - 0.0 | 6 |
|  | Hard | 1.2 - 2.5 | 0.2 - 0.2 | 1 |
| Pro | Easy | 6.1 - 1.4 | 0.4 - 0.0 | 8 |
|  | Medium | 3.8 - 2.8 | 0.0 - 0.0 | 6 |
|  | Hard | 1.2 - 1.9 | 0.0 - 0.2 | 3 |

## Songs between periods

`tools/songs.py` holds seven tunes, all long out of copyright: The Skaters' Waltz, Mexican Hat Dance, the Can-can, the William Tell gallop, In the Hall of
the Mountain King (it speeds up), Entry of the Gladiators, When the Saints. Melody, chord notes and bass on three voices. Bank 7 has them as (time, note)
pairs, 3,186 bytes; `SONG` (src/songs.a99) picks one at random, never the last one again, writes it out as an ordinary effect at `SNGBUF` (>2800, at most
3,228 bytes) and starts it; it goes round until you press fire. After the game the title tune plays, as before. `check.py songs` hears them note for note. `BREAK` stops the song when it ends (the first version
let it play on into the period, found by the user; control `songs-on!`).

## End of a penalty

In the last two seconds of a man's time his bench smacks its sticks on the boards, four times a second (`SMACK`, `SNSMAK`). `BOXTIC` sets `SMKT` once a
second, so play without a penalty pays two instructions. A stopped clock stops them, and a goal that lets him out ends them. `check.py smacks`.
