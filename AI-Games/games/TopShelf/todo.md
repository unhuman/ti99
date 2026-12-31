# Top Shelf Hockey: work list

## Open

* **Sound**: the new effects (2026-12-31) are measured, not yet heard by the user.
* **Speeds and penalties**: Mites/College/Pro and the penalty limits were tuned with the stand-in; waiting for the user.
* **Feel**: difficulty, skating weight, pass and shot speed were tuned with a scripted stand-in, not by a person.
* **Not tried on a real TI-99/4A.** Tested in the two headless emulators and Classic99.
* **Four sprites a line**: a crowd still flickers. Everything but the puck takes turns; bodies and black parts are each hidden about 20% of the time.

## Ideas

* Season or playoff ladder, fights, line changes. Bank 7 and about 8 KB of program space are free.

## Completed

* 2026-12-31: faceoff close-up with a referee who drops the puck (user). 45 tiles, `check.py faceoff`.
* 2026-12-31: all 32 NHL cities with home and road colours (user); 992 pairings checked (`colours`). Holding the stick runs through the teams.
* 2026-12-31: one sprite rotation for everything but the puck (user: goalie and black parts disappeared). Black parts were hidden 40% of the time and for up to 10 seconds; now 21%, 12 frames at most.

* 2026-12-31: less flicker (user: "players seem to disappear a lot"): two sprite tables a picture in opposite order, swapped every video frame. Longest time out of sight 16 frames before, 4 now. 35 checks pass.
* 2026-12-31: skaters no longer get stuck at the nets (user: a player stood still behind the net). They go round a net in their way (`RNDNET`), and a push cannot put one through its side. `tools/stuck.py` looks for standstills.
* 2026-12-31: faceoff dots outside the blue lines (user). They cost 1% of the pictures; a faster row copy won it back. The staged checks now start between two updates (`settle`). 29 checks pass.
* 2026-12-31: icing (user). 29 checks pass.
* 2026-12-31: a scored puck goes to the back of the net (user). 27 checks pass.
* 2026-12-31: changing the settings no longer breaks the title tune (user). 25 checks pass.
* 2026-12-31: goalies no longer pass at their own net; their reach cut so that real goals are scored (user).
* 2026-12-31: crowd noise no longer stays on over the summaries (user). 23 checks pass.
* 2026-12-31: penalties made rarer, always a warning first (user: "too easy to get penalties").
* 2026-12-31: new sound effects that stand clear of the crowd, goal horn with fanfare, quieter crowd (user: "just crowd noise"). 20 checks pass.
* 2026-12-31: stickhandling: puck and stick go from side to side (user).
* 2026-12-31: penalties, like a pinball tilt, with a warning and a man short (user).
* 2026-12-31: speeds Mites / College / Pro apart from difficulty, which is now skill only (user); rounded creases (user).

* 2026-12-31: offside, with delayed offside and computer skaters who stay onside (user). 13 checks pass.
* 2026-12-31: pace cut to 2/3 (user: "too fast"); credit is now `2026 UNHUMAN`. 11 checks pass.
* 2026-12-30: first playable version. 30 pictures a second, all checks pass, runs in Classic99.
* 2026-12-31: you pass for your own goalie: ring on him, stick and button, 3 seconds (check goalie-stick).
* 2026-12-31: seven songs between periods, picked at random (check songs).
* 2026-12-31: sticks smacked on the boards in the last two seconds of a penalty (check smacks).
* 2026-12-31: six instruction pages, I on the title (check manual).
* 2026-12-31: the song between periods now stops when the next period starts (user; control songs-on!).
* 2026-12-31: any key goes on in the instructions, left goes back (user).
* 2026-12-31: a man short, the wing who is left covers the middle at faceoffs (user; check lone-wing).
* 2026-12-31: goalie passing: early presses count, passes go where the stick points (user: "does not work"; check goalie-real).
* 2026-12-31: faceoffs go by game speed and difficulty (user; check draws).
* 2026-12-31: two men short at a faceoff: two forwards and one defenceman inside, towards the goal (user; check lone-wing).
