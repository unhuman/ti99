# Top Shelf Hockey

An original ice hockey game for the TI-99/4A in the style of the mid-90s console games. Native TMS9900 assembly.
Needs 32K RAM. Cartridge: `build/TOPSHELF_8.bin` (64 KB). One player against the computer, or two players.

## Controls (one joystick, one button)

| Situation | Button | What happens |
|---|---|---|
| You have the puck | tap | pass, toward the stick (nobody there: the puck is dumped that way) |
| | hold, let go | shot; hold longer for a harder one, left or right picks the corner |
| A pass is on its way to you | hold | one-timer |
| Your goalie holds it (the ring is on him) | press | pass toward the stick; stick in the middle = to the freest man. After 3 seconds he passes himself |
| No puck, opponent close | press | body check |
| No puck, nobody close | press | switch to the skater nearest the puck |
| Faceoff | in the close-up, press as the referee drops the puck | the quicker one wins. The computer is quicker the higher the level and the game speed; at a higher speed the referee also waits less and the puck falls faster. Too early costs you the draw, except on Easy, where you may still get a second try |

Keyboard: E S D X and Q for player 1, I J K M and Y for player 2. **P** pauses. **FCTN 8** or **FCTN 9** goes back to the title.
The ring is the man you control. When he is off the screen it waits at the edge; press the button to switch.

Title: 1, 2, 3 or left/right pick the level (how good the computer is), 4, 5, 6 or up/down the speed of the game (Mites, College,
Pro), **I** shows six pages of instructions (any key goes on, left goes back), FIRE starts. Teams: all 32 NHL cities; left/right picks a team (hold it to run through them), up/down the length of a period
(2, 3 or 5 minutes), FIRE when ready; then you pick the computer's team. Joystick 2's button joins as player 2.
When both teams have the same sort of colour, the team on the right wears its road colour.

## Offside

Nobody on your team may be over the attacking blue line before the puck. Carry or pass it in with a man ahead and it is
whistled: faceoff outside the line. If you only dump it in, DELAYED OFFSIDE shows and play goes on; stay off the puck until
everybody has come back out. Your team mates hold the line by themselves; the man with the ring is up to you.

## Icing

Send the puck from your own side of the red line all the way over the far goal line, with nobody touching it, and it is ICING:
faceoff in your own end. A team that is a man short may do it.

## Penalties

Checking works like the tilt of a pinball table. Too many knockdowns in a short time, above all on men who do not have the puck,
and you are warned: WARNING - TOO ROUGH. Keep going and the man under your ring is sent off for 30 seconds. Your team plays short
(the scoreboard shows 4-5) until the time is up or the other side scores. Leave everybody alone for ten seconds or so to cool down.
The computer is held to the same rule.

## Build and test

    export PATH=/c/cygwin64/bin:$PATH
    python3.9.exe tools/build.py        # art, sound, assembly, cart
    python3.9.exe tools/check.py        # every check, in parallel, about 15 seconds
    python3.9.exe tools/bot.py          # balance: a stand-in player against each level
    python3.9.exe tools/soak.py 12 1 9000   # computer against computer
    python3.9.exe tools/stuck.py 48 9000    # does anybody stand still for long; --human: random stick
    python3.9.exe tools/spdab.py A.bin B.bin   # pictures a second of two carts, 24 games each
    python3.9.exe tools/flick.py        # how long players are out of sight (4 sprites a line)
    python3.9.exe tools/prof.py         # cycles by routine
    python3.9.exe tools/sndear.py       # can each sound effect be heard over the crowd
    python3.9.exe tools/sndlog.py       # what the sound chip plays in a real game

The tests run on `tools/fast.c`, a small emulator that `check.py emulators` compares with the Python one, cycle for cycle.
`tools/probe99.ps1` starts the cart in its own Classic99, presses keys and takes pictures; `tools/launch-classic99.ps1`
leaves it running. Neither touches another Classic99.

Source: `src/` (`main.a99` includes the rest). Art: `tools/art.txt`, `tools/font.txt`, `tools/title.py`. Sound: `tools/gensnd.py`.
Design: `DESIGN.md`. Work list: `todo.md`.

Between periods the organ plays one of seven old tunes, picked at random. In the last two seconds of a penalty you hear sticks smacked on the boards.
