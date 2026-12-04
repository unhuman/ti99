#!/usr/bin/env python3
"""Keystone Kapers art -- sprites and store characters.

Two things here are load-bearing and are documented in DESIGN.md rather than
being obvious from the pixels:

1. EVERY SPRITE IS 16x16. Sprite size and magnification are GLOBAL on the
   TMS9918, so a shopping cart is not an 8x8 sprite -- it is a cart drawn 16
   wide and 8 tall inside a 16x16 box. There is no mixing sizes.

2. EVERY 8-PX OBJECT IS DRAWN IN ROWS 8-15 OF ITS BOX, and so is ducking Kelly.
   That makes ONE placement rule serve the whole game: an object's bottom edge
   is always `y + 16`, so a thing resting on the floor is at `y = FLOORY - 16`
   whether it is standing Kelly, a ducked Kelly, a cart or a radio. Getting
   this wrong per-object is how a hazard ends up floating or buried.

Sprite bytes are QUADRANT-ORDERED for the VDP: 16 rows of the left half, then
16 rows of the right half.

Every DATA BYTE block here is an EVEN number of bytes. An odd run leaves the
assembler's location counter odd and silently misaligns every word table
defined after it (CLAUDE.md 3A) -- the failure mode is one array index
returning plausible garbage, for ever.

Run:  python3 genart.py      writes ../src/art.bas
"""

import os

# --------------------------------------------------------------------------
# SPRITES.  16 rows of 16 columns.  '#' on, '.' off.
# --------------------------------------------------------------------------

# Officer Kelly and Harry are TWO SPRITES TALL -- 24 px, built from a 16 px top
# sprite and the top half of a second one below it.  They used to be 16 px, and
# at that size they read as tokens rather than as a policeman chasing a crook.
#
# THE HEIGHT IS NOT FREE, AND THE ARITHMETIC WAS CHECKED BEFORE THE ART WAS
# DRAWN.  A band gives 32 px of air over the floor line, plus the 7 px of the
# ceiling row that sits below THAT row's 1 px slab line -- 39 px of real
# headroom.  A 24 px figure with the 14 px jump needs 38.  It fits, with one
# pixel spare, and every window in DESIGN.md 5a is unchanged: jumpable at a ball
# height of <= 8, duckable at >= 6, three pixels of overlap, and nothing free
# below 22.  Dropping the jump to 10 px to "make room" would have opened a DEAD
# BAND at 5 -- so the apex is load-bearing and must stay 14.
#
# The two sprites never share a scanline with each other, so a band still costs
# Kelly 1 + Harry 1 + two obstacles = four per line, which is the VDP's limit.

# KELLY_TOP is read from assets/kelly-run2.txt -- see _kelly_pose
# below, which is also where the row/colour contract is
# enforced.

# THE ARMS SWING, AND THEY DO IT IN THE TUNIC'S OWN SPRITE. The reference
# swings them plainly enough to see at this size -- a skin-coloured hand
# appears beside the face on half the cycle -- but a hand of its own would be a
# fourth box on those rows, and four is the whole per-line budget with Harry
# present. Moving the ARMS inside the blue tunic pattern costs one extra
# pattern per facing and no boxes at all: they lift and spread on the frames
# where the legs are at full stride, and hang on the passing frames.
# KELLY_TOP_B is read from assets/kelly-run1.txt -- see _kelly_pose
# below, which is also where the row/colour contract is
# enforced.
# THREE COLOURS PER FIGURE, AND THE HARDWARE DECIDES WHERE THE SEAMS GO.
# A TMS9918 sprite carries one colour, so a hat, a face and a body mean three
# sprites -- and the VDP counts sprite BOXES per scanline, not pixels, so an
# empty overlap costs exactly as much as a full one. Three 16 px boxes stacked
# inside a 24 px figure therefore overlap three-deep somewhere, and Kelly plus
# Harry would be SIX on the lines where they meet -- the endgame chase -- with
# two silently dropped.
#
# The arrangement that fits: TWO sprites share the top box (rows 0-15) and ONE
# sits in the bottom box (rows 16-23). Those two boxes never share a scanline,
# so an actor costs at most 2 and a meeting costs 4 -- exactly the limit, which
# is also why obstacles are suppressed on Harry's floor (DESIGN.md 5).
#
# The consequence is the interesting part: the top box holds only TWO colours,
# and the face sits between the hat and the torso. So HAT AND TORSO MUST SHARE
# A COLOUR. Kelly is a black hat over a black tunic with blue trousers; Harry
# is a striped cap over a striped body. It is not a stylistic choice.
#
# ONE COLOUR PER ROW is what keeps the bands legible: no scanline may carry
# pixels from two of an actor's sprites, or they would fight for the cell.
def band(art, keep):
    """Keep only rows in `keep`; blank the others. One sprite, one colour."""
    rows = art.strip("\n").split("\n")
    return "\n" + "\n".join(
        r if i in keep else "." * len(r) for i, r in enumerate(rows)) + "\n"


# A SPRITE'S BOX ONLY HAS TO COVER THE ROWS IT USES. The first version parked
# every band at the figure's top y, so all three boxes spanned rows 0-15 and an
# actor cost three boxes on every line of its upper half -- six with two actors,
# and one of them had to be sacrificed. But the y is free: a band whose pixels
# sit at figure rows 3-5 can be drawn at y-10 with the pattern pushed to the
# BOTTOM of its box, and then the box covers rows -10..5 and nothing lower.
# Placing each band's box over just its own rows brings a meeting down to FOUR
# boxes on the worst line, which is exactly the VDP's limit -- so nothing has
# to drop and Harry keeps his stripes.
def shift(art, n):
    """Slide the pattern n rows DOWN inside its 16-row box (negative = up)."""
    nl = chr(10)
    rows = art.strip(nl).split(nl)
    blank = "." * len(rows[0])
    out = []
    for i in range(16):
        j = i - n
        out.append(rows[j] if 0 <= j < len(rows) else blank)
    return nl + nl.join(out) + nl


# THE RUN IS FOUR FRAMES AND IT LEANS. Only rows 0-7 are used: the figure is
# 24 px, not 32.
#
# It was two frames, and both were SYMMETRIC about the centre line -- so the
# legs said nothing about which way he was going, and mirroring them for the
# other facing produced the identical pattern. Measured off the reference
# video (DESIGN.md 0g) the original runs a four-pose cycle with a clear
# forward lean: a long contact stride, a passing pose with the trailing leg
# swung under the body, and then the same two with the feet swapped.
#
# THE SWAP IS A MIRROR, WHICH IS WHY FOUR POSES COST TWO DRAWINGS. In a side
# view, "left foot forward" is the horizontal mirror of "right foot forward" --
# the facing lives in the hat, face and tunic, not in the legs. So the cycle is
#
#     A, B, mirror(A), mirror(B)
#
# and the same four patterns serve BOTH facings, just entered at a different
# point. Four real poses for the price of the two the symmetric pair already
# cost.
# KELLY_LEG1 is read from assets/kelly-run1.txt -- see _kelly_pose
# below, which is also where the row/colour contract is
# enforced.

# KELLY_LEG2 is read from assets/kelly-run2.txt -- see _kelly_pose
# below, which is also where the row/colour contract is
# enforced.

# DUCKED: drawn in a single sprite placed at FLOORY - 8.
#
# HE HAS TO KEEP HIS MASS. The first crouch narrowed to five pixels through the
# middle, so ducking did not read as a man bending -- it read as the figure
# shrinking to a smudge and then coming back. A crouch does not lose volume, it
# REDISTRIBUTES it: the back rounds up and the haunches thicken as the height
# comes down. So the widest rows here are wider than his standing torso, not
# narrower, and nothing tapers below the shoulders except the legs.
#
# The body is the WHOLE silhouette, head to heel, and the hat and face are
# drawn OVER it from lower slots -- so widening it can only ever add visible
# bulk at the edges, never disturb the two features that say "Kelly".
#
# IT HAS A FRONT NOW. The old crouch was a symmetric blob -- mirroring it for
# the other facing produced a nearly identical shape, so ducking read as the
# figure being squashed rather than as him dropping into a crouch and still
# looking where he is going. The brim is the tell: it reaches further FORWARD
# than back, the head is tucked down behind it, the back hunches over the
# leading knee and the feet trail. Mirrored, all of that swaps and the crouch
# faces the other way.
#
# The three grids that used to sit here are assets/kelly-duck.txt
# now -- see _kelly_duck() below. This commentary stays because it
# is about the DESIGN of the pose, which the file's own header does
# not repeat.
# original Kelly is 8 clocks by about 19 scanlines and reads:
#
#     rows 0-2  crown, 4 of 8 wide          rows 5-7   face, 3 of 8
#     row  3    brim, the FULL 8            rows 9-17  body, 6-7 of 8
#
# -- so his HEAD IS 42% OF HIS HEIGHT and the brim is a flat line right across
# him. Ours was a small head on a long thin body with wire arms and separated
# legs: a different character entirely, which is what "it does not look like
# the video" meant. These row sets are that 42% carried onto our 24 px figure,
# and the art above is the same silhouette at twice the horizontal resolution.
HAT = set(range(0, 6))          # crown, the full-width brim, and its back
FACE = set(range(6, 11))        # the one skin band
TORSO = set(range(11, 16))      # shoulders and tunic; the legs sprite is 16-23


# KELLY'S POSES ARE READ FROM assets/kelly-run{1,2}.txt, NOT TRANSCRIBED.
#
# They used to be triple-quoted blocks up above, with dumpkelly.py writing the
# .txt files out of them and `--check` confirming the two still matched. That is
# a one-way street: editing the .txt changed nothing, the next build was
# identical, and the edit looked like it had simply not taken effect -- which is
# exactly how it was reported. The file is the drawing now.
#
# THE GRID IS 16 WIDE BY 32 TALL and splits into two sprite boxes: rows 0-15 are
# the head-and-torso block, rows 16-31 the legs. Blank rows at the end are
# optional; a short file is padded.
#
# AND THE INK CHARACTER MUST MATCH THE ROW, because a band IS a sprite and a
# TMS9918 sprite carries exactly one colour. '#' only in HAT rows, '-' only in
# FACE rows, '0' everywhere below. Skin on a tunic row would need a fourth
# sprite and the per-scanline budget has none, so it is refused here with the
# row named rather than drawn in the wrong colour.
# The slot the fourth run beat vacated. It is kept rather than removed so the
# block stays nine sprites and nothing downstream renumbers; four patterns are
# the price of that, and they are reclaimable the day something wants them.
BLANK16 = "\n" + "\n".join(["." * 16] * 16) + "\n"


def _kelly_pose(fname):
    """(top 16 rows, leg 16 rows) from an editable 16x32 grid."""
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), fname)
    rows = [l.rstrip() for l in open(path, encoding="utf-8")]
    # A ROW THAT IS ALMOST 16 WIDE IS A TYPO, NOT A COMMENT.
    #
    # The reader takes any line of exactly 16 '.#-0' as art and ignores
    # everything else, which is what lets the file carry this header. The
    # failure mode is that a row which LOSES ONE CHARACTER stops being art and
    # is silently DROPPED -- so every row below it shifts up one, and the
    # figure below the typo is rebuilt out of its neighbours' rows.
    #
    # It does not look like a missing line. kelly-run2.txt lost the last dot of
    # two rows and the report was "the buttons on the shirt are all messed up"
    # and "one of the arms sort of disappears" -- two separate drawing
    # complaints from one shifted block, with nothing anywhere naming a line.
    # Nothing failed: the file still had 17+ art rows, every band check passed,
    # and the generator, the assembler and the cart were all perfectly happy.
    #
    # So a line made only of art characters must be 16 wide or the build stops.
    for n, r in enumerate(rows, 1):
        if r and set(r) <= set(".#-0") and len(r) != 16:
            raise SystemExit(
                "%s line %d is %d characters wide, and art rows must be "
                "exactly 16:\n    |%s|\n"
                "A line of '.#-0' that is not 16 wide would be silently "
                "skipped, shifting every row below it up one and scrambling "
                "the figure. Add or remove a character; to make the line a "
                "comment instead, start it with ';'."
                % (fname, n, len(r), r))
    art = [r for r in rows if len(r) == 16 and set(r) <= set(".#-0")]
    if not 16 < len(art) <= 32:
        raise SystemExit("%s has %d art rows, expected up to 32 (at least 17)"
                         % (fname, len(art)))
    art += ["." * 16] * (32 - len(art))
    for i, r in enumerate(art):
        want = "#" if i in HAT else "-" if i in FACE else "0"
        stray = set(r) - {".", want}
        if stray:
            band = ("HAT (black)" if i in HAT else
                    "FACE (skin)" if i in FACE else "BODY (blue)")
            raise SystemExit(
                "%s row %d draws %s, but row %d belongs to the %s sprite and "
                "can only carry '%s'. One sprite is one colour on this "
                "hardware; moving a band means changing HAT/FACE/TORSO in "
                "genart.py too."
                % (fname, i, "".join(sorted(stray)), i, band, want))
    ink = ["".join("#" if c != "." else "." for c in r) for r in art]
    return ("\n" + "\n".join(ink[:16]) + "\n",
            "\n" + "\n".join(ink[16:]) + "\n")




KELLY_TOP, KELLY_LEG2 = _kelly_pose("kelly-run2.txt")   # arm forward, legs passing
KELLY_TOP_B, KELLY_LEG1 = _kelly_pose("kelly-run1.txt")  # arm back, full stride
# THE CROUCH IS A FILE NOW TOO (assets/kelly-duck.txt), for the same reason the
# run poses are: it was three triple-quoted strings up at the top of this file,
# which meant "edit the crouch" was a Python edit and the drawing lived where
# nobody would look for it.
KELLY_DTOP, KELLY_DLEG = _kelly_pose("kelly-duck.txt")

# KELLY'S HAT IS ITS OWN SPRITE NOW, and that is what buys Harry a striped cap.
# While hat and tunic shared a slot, that slot's box had to span rows 0-15 and
# sat across every line of the upper body -- which left no room for a second
# stripe colour up at the cap. Split, each box covers only its own band:
# hat -13..2, face -10..5, tunic 6..21. The hat can also be BLACK again, which
# is what the reference has.
KELLY_HAT = shift(band(KELLY_TOP, HAT), 10)             # drawn at y-10
KELLY_BODY = shift(band(KELLY_TOP, TORSO), -11)         # drawn at y+11
KELLY_BODY_B = shift(band(KELLY_TOP_B, TORSO), -11)     # the arm-back frame
# THE FACE COMES FROM RUN 1, AND THE BATON FRAME HAS ITS OWN.
#
# There is one face sprite for every pose, so anything drawn in the FACE band
# is on screen the whole time -- and kelly-run2.txt puts a raised baton there,
# a skin column beside the head. Taken from run2 the way the hat is, the Kop
# carried it while standing, while ducking and on every other beat of the run.
#
# So the DEFAULT face is run1's, which has no baton, and run2's is a second
# sprite that draw_actors selects on the same counter bit that picks the run2
# body. It sits at patterns 244.. -- outside Kelly's block, in the only free
# run in the table -- precisely so nothing else renumbers: dropping it in
# beside KFACE would have moved every pattern in the game up by eight and every
# hand-written P_ constant with it.
KELLY_FACE = shift(band(KELLY_TOP_B, FACE), 5)          # run 1 -- no baton
KELLY_FACE2 = shift(band(KELLY_TOP, FACE), 5)           # run 2 -- baton up

# HARRY WEARS STRIPES, AND HE CAN AFFORD THEM. Two colours alternating down a
# figure needs a second sprite over the same rows, which is a THIRD box in his
# top half -- five with Kelly's two, one past the VDP's four. He gets away with
# it because obstacles are suppressed on his floor (DESIGN.md 5), so the only
# line that can ever overflow is one where he is level with Kelly, and the
# overflow is arranged to drop the STRIPE sprite: it is the highest-numbered
# slot on those rows, so he degrades to plain white rather than losing a limb.
# HARRY IS STRIPED FROM CAP TO HEM. Both stripe colours run the full height of
# his upper half, so both boxes span rows 0-15 and neither can be tucked out of
# the way -- that is affordable only because Kelly's hat moved into its own
# box. His face is pushed DOWN instead (box 3..18) so it clears the cap rows,
# where his two stripe boxes and Kelly's two already make four.
# HARRY IS SHORTER AND HIS FACE IS BIGGER. Measured the same way: about 16
# scanlines, of which the face is a third -- a flat white cap with one black
# band, a big skin face, a striped body and legs that split wide apart. His
# stripes are horizontal bands about one scanline each, so at our resolution
# they are single rows.
# HARRY IS SHORTER AND HIS FACE IS BIGGER. Measured the same way (DESIGN.md
# 0h): about 17 scanlines, of which the FACE is a third -- a flat white cap
# with one black band across it, a big skin face, a striped body, and legs that
# split wide apart. That face is the thing that makes him read as a different
# character to Kelly at this size, and ours had it at half the size.
# HE IS STRIPED FROM SHOULDER TO HEM, which is what the reference shows: a
# stack of alternating light and dark bands, and the ARMS ARE THOSE SAME BANDS
# EXTENDED SIDEWAYS. That is what makes them read as arms rather than as lumps
# beside the body -- see the note over HARRY_TOP.
#
# Bands on 10, 12 and 14 leave white on 9, 11, 13 and 15, so the torso is seven
# rows of alternating stripe. It used to be {3, 13, 15}: two bands down near the
# waist and nothing above them, which read as a belt rather than as a shirt.
#
# Row 3 is the CAP's black band and is not part of the shirt.
HSTRIPE = {0, 2, 10, 12, 14}
HCAP = set(range(0, 3))       # the hat is THREE rows now, and has no brim
HFACEB = set(range(3, 9))       # was 4-10: his head was 44% of the figure;
                                # starts at 3 now that the brim row is gone
HBODYB = set(range(9, 16))      # shoulders down, so the arms are IN the body
# Harry Hooligan.  Flat cap and a sack over the shoulder -- "not a cop" from
# the silhouette alone, which is all you get at this size.
HARRY_TOP = """
.....#####......
.....#####......
.....#####......
....######......
....#####.......
....######......
....#####.......
....####........
.....####.......
...########.....
....#########...
..########..###.
###.######......
....######......
....######......
...########.....
"""

HARRY_TOP_B = """
.....#####......
.....#####......
.....#####......
....######......
....#####.......
....######......
....#####.......
....####........
.....####.......
...########.....
..########......
###.#########...
....######..###.
....######......
....######......
...########.....
"""

HARRY_LEG1 = """
................
...########.....
................
..###....###....
................
.###......###...
###.......###...
................
................
................
................
................
................
................
................
................
"""

HARRY_LEG2 = """
................
...########.....
................
..###....###....
................
.###.....###....
.###............
................
................
................
................
................
................
................
................
................
"""

HARRY_ARMS = """
................
................
................
................
................
................
................
................
................
................
..........###...
..##........###.
###.............
................
................
................
"""

HARRY_ARMS_B = """
................
................
................
................
................
................
................
................
................
................
..##............
###.......###...
............###.
................
................
................
"""

HARRY_TORSO = """
.....#####......
.....#####......
.....#####......
....######......
....#####.......
....######......
....#####.......
....####........
.....####.......
...########.....
....######......
....######......
....######......
....######......
....######......
...########.....
"""

HARRY_LEG1S = """
...########.....
................
..###....###....
................
.###......###...
................
................
####......####..
................
................
................
................
................
................
................
................
"""

HARRY_LEG2S = """
...########.....
................
..###...###.....
................
.###......###...
................
........###.....
#####...........
................
................
................
................
................
................
................
................
"""

def split_stripes(top, arms, bands):
    """Split a figure into its WHITE half and its BLACK half.

    A striped figure is drawn as TWO sprites whose pixels never overlap -- the
    stripe shows through holes in the body, it is not painted over it. That is
    forced by the hardware: the lower-numbered sprite wins every shared pixel,
    so a black sprite BEHIND a solid white one is simply invisible. (Harry's
    trousers stayed white through two builds for exactly this reason: the leg
    stripes were a whole sprite drawn under a solid leg.)

    Ordinary cells take the colour of their row -- black on a band row, white
    between. WHERE AN ARM CROSSES THE BODY THE TWO INVERT, so the arm reads as
    a limb passing in front of him rather than vanishing into the torso: a
    white row shows a black sleeve, a black band shows a white one.
    """
    trows = top.strip(chr(10)).split(chr(10))
    arows = arms.strip(chr(10)).split(chr(10))
    white, black = [], []
    for i, (tr, ar) in enumerate(zip(trows, arows)):
        wr, br = [], []
        for j, tc in enumerate(tr):
            # THE FACE HAS ITS OWN SPRITE, so its rows must be blank in both of
            # these or the skin band and the white band fight for the same
            # pixels. band() used to do this implicitly by only keeping
            # HCAP | HBODYB; splitting cell by cell has to say it out loud.
            if tc != "#" or i in HFACEB:
                wr.append(".")
                br.append(".")
                continue
            dark = i in bands
            # a cell that is BOTH arm and body is a crossing -- invert it
            if ar[j] == "#" and TORSO_MASK[i][j] == "#":
                dark = not dark
            wr.append("." if dark else "#")
            br.append("#" if dark else ".")
        white.append("".join(wr))
        black.append("".join(br))
    nl = chr(10)
    return (nl + nl.join(white) + nl, nl + nl.join(black) + nl)


# ==========================================================================
# HARRY'S RUN COMES FROM 1.txt .. 4.txt -- four hand-drawn 16x24 poses.
#
# OUR HEAD, THEIR BODY. The drawn frames carry their own head, and it is not
# the one the rest of the game was built around -- the cap sits differently and
# the face band would land on the wrong rows, which would break HFACEB and the
# separate face sprite with it. So rows 0-7 are taken from the HARRY_TOP art
# above (unchanged, still the head we drew) and rows 8-23 from the new frame.
# The seam is row 8, which is the neck in both, so nothing has to be redrawn to
# make them meet.
#
# WHAT EACH FRAME PROVIDES:
#   rows  0-7   head      -- discarded, ours is used instead
#   rows  8-15  torso and arms  -> the TOP sprite's lower half
#   rows 16-23  legs            -> the LEG sprite
#
# FOUR LEG POSES, ONE PER FILE, and this is the real gain. The cycle in
# KEYSTONE.bas already indexes four (hanim AND 8, AND 16) but only two were
# ever drawn -- HLEG3/HLEG4 were the first two MIRRORED, which is a decent
# cheat for a stride but reads as a limp next to four genuine poses. Now each
# beat is its own drawing and no mirroring is involved.
#
# TWO BODY POSES, from files 1 and 3 -- the extremes of the arm swing. The
# source picks the body on `hanim AND 8`, so it can only use two; taking the
# extremes rather than adjacent frames makes the swing read at that rate.


NL = chr(10)


def _load_run(n):
    """One of Harry's four running frames -- 24 rows of 16 characters.

    Written by assets/sheet2harry.py from the run-cycle sheet in ref2600/, with
    our own head already grafted on. Kept as TEXT so that (a) nothing in the
    build depends on an imaging library, and (b) the frames can be edited by
    hand without regenerating anything.
    """
    p = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                     "harryrun%d.txt" % n)
    rows = [r.rstrip(NL).rstrip("\r") for r in open(p, encoding="utf-8")]
    rows = [(r + "." * 16)[:16] for r in rows if r.strip() != ""]
    if len(rows) != 24:
        raise SystemExit("harryrun%d.txt has %d rows, expected 24" % (n, len(rows)))
    return rows


NL = chr(10)
_BLANK16 = NL + NL.join(["." * 16] * 16) + NL


def _top(n):
    """Rows 0-15: our cap and face, then the frame's torso and arms."""
    return NL + NL.join(_load_run(n)[:16]) + NL


def _leg_split_rows(rows):
    """One leg pose, split into its WHITE half and its DARK half.

    Two rules, and the second is the one that took two attempts:

      * TROUSERS ARE STRIPED like the shirt -- alternate rows dark.
      * THE SHOE IS WHERE A LIMB ENDS, found by looking for it. "The lowest
        two pixels of each column" sounds right and turns the whole leg black:
        a diagonal leg has only one or two pixels per column, so every one of
        them is among its column's lowest two. A pixel is a limb END if
        nothing is set on the row below within one column either side; the
        shoe is every end plus the row above it. Local to each leg, so a
        splayed stride gets a shoe on both feet at whatever heights they are.

    The two halves never share a pixel, which is required rather than tidy:
    the lower-numbered sprite wins, so a dark sprite behind a solid white one
    is simply invisible (see split_stripes).
    """
    def on(r, c):
        return 0 <= r < 8 and 0 <= c < 16 and rows[r][c] == "#"

    ends = {(r, c) for r in range(8) for c in range(16)
            if on(r, c) and not any(on(r + 1, c + d) for d in (-1, 0, 1))}
    shoe = ends | {(r - 1, c) for (r, c) in ends}

    white, dark = [], []
    for r in range(8):
        wr, dr = [], []
        for c in range(16):
            if not on(r, c):
                wr.append(".")
                dr.append(".")
            elif (r, c) in shoe or (r % 2) == 0:
                wr.append(".")
                dr.append("#")
            else:
                wr.append("#")
                dr.append(".")
        white.append("".join(wr))
        dark.append("".join(dr))
    pad = ["." * 16] * 8
    return (NL + NL.join(white + pad) + NL, NL + NL.join(dark + pad) + NL)


def _legs(n):
    return _leg_split_rows(_load_run(n)[16:24])


# FOUR REAL POSES, NO MIRRORS. The sheet supplies contact, drive, passing and
# reach as four separate drawings, so the body swings with the legs instead of
# alternating on its own clock -- which is what made the old two-frame body
# read as flapping. Mirroring was correct while there were only two poses to
# work with; with four drawn ones it is simply worse.
HARRY_TOP = _top(1)
HARRY_TOP2 = _top(2)
HARRY_TOP3 = _top(3)
HARRY_TOP4 = _top(4)

# NO ARM MASK. It existed so a sleeve crossing the torso could invert its
# stripe and read as a limb in front of the body. These poses draw the arms
# outside the torso silhouette, so there is nothing to cross -- and a mask that
# no longer matches the art would invert pixels at random.
HARRY_ARMS = _BLANK16

def _load_stand():
    """Harry standing still -- assets/harrystand.txt, same 24x16 form.

    HE RIDES ESCALATORS STANDING, and every one of his four drawings is
    mid-stride: there is no passing pose among them with the feet together, so
    none of them can stand in. Head rows are the same grafted cap and face as
    the run frames, so this meets them at row 8 like they meet each other.
    """
    p = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                     "harrystand.txt")
    rows = [r.rstrip(NL).rstrip("\r") for r in open(p, encoding="utf-8")]
    rows = [(r + "." * 16)[:16] for r in rows if r.strip() != ""]
    if len(rows) != 24:
        raise SystemExit("harrystand.txt has %d rows, expected 24" % len(rows))
    return rows


HARRY_STAND = _load_stand()
HARRY_STAND_TOP = NL + NL.join(HARRY_STAND[:16]) + NL
HARRY_SLEG, HARRY_SLEGS = _leg_split_rows(HARRY_STAND[16:24])

HARRY_LEG1, HARRY_LEG1S = _legs(1)
HARRY_LEG2, HARRY_LEG2S = _legs(2)
HARRY_LEG3, HARRY_LEG3S = _legs(3)
HARRY_LEG4, HARRY_LEG4S = _legs(4)

HARRY_SBODY, HARRY_SSTRIPE = split_stripes(HARRY_STAND_TOP, _BLANK16,
                                           HSTRIPE)

TORSO_MASK = HARRY_TORSO.strip(chr(10)).split(chr(10))
HARRY_BODY, HARRY_STRIPE = split_stripes(HARRY_TOP, HARRY_ARMS, HSTRIPE)
HARRY_BODY2, HARRY_STRIPE2 = split_stripes(HARRY_TOP2, HARRY_ARMS, HSTRIPE)
HARRY_BODY3, HARRY_STRIPE3 = split_stripes(HARRY_TOP3, HARRY_ARMS, HSTRIPE)
HARRY_BODY4, HARRY_STRIPE4 = split_stripes(HARRY_TOP4, HARRY_ARMS, HSTRIPE)
# ONE STRIPE ART FOR BOTH FRAMES, so no stripe may sit on a row where the arms
# move. They swing on rows 10-12; the stripes are on 13 and 15, which are torso
# in both frames, plus the cap band on row 3. Put one on a swing row and the
# frame without an arm there gets a black bar hanging in mid-air beside him.
# ONE STRIPE ART PER FRAME, not one shared between them. It used to be shared,
# which forced every stripe off the rows the arms move on -- and with the arms
# now three rows deep and the bands every other row, that would have left the
# whole middle of him blank. A second drawing costs ONE MORE SPRITE PATTERN
# and NO extra sprite box (the stripe is already its own box), so the per-line
# budget in DESIGN.md 5 is untouched: it is 32 bytes of pattern table.
# THE FACE BOX IS PUSHED TO THE BOTTOM OF ITS SPRITE so that the box covers
# rows -7..8 instead of 3..18. The VDP counts BOXES per scanline, not pixels, so
# where that box reaches is what costs -- and reaching down to row 18 put a
# third Harry box on every torso row. Against Kelly's two that is five on a
# line, one over the limit, and the VDP drops the highest: his STRIPES. They
# vanished exactly when the two actors were level, which is most of the game.
#
# With the box lifted, the torso rows carry body + stripe only. Harry costs two
# there, a meeting is four, and nothing drops. What is left is rows 0-8, where
# the only stripe is the hat's two bands -- so if anything still overflows, he
# loses the band on his cap and keeps every stripe on his body.
HARRY_FACE = shift(band(HARRY_TOP, HFACEB), 7)          # drawn at y-7


def cut(a, b):
    """Remove b's pixels from a -- the same hole-punching the torso needs."""
    nl = chr(10)
    ra = a.strip(nl).split(nl)
    rb = b.strip(nl).split(nl)
    return nl + nl.join(
        "".join("." if y == "#" else x for x, y in zip(x_row, y_row))
        for x_row, y_row in zip(ra, rb)) + nl


# (HARRY_LEG1/2 are already the white half -- see leg_stripe in the note above
# the leg art. cut() stays because it is the general tool for punching one
# sprite out of another.)

# DUCKED, KELLY KEEPS HIS BRIM, and that is worth a third sprite. The crouch
# used to be two bands -- hat and body together in BLUE, face in skin -- which
# made the one feature that says "Kelly" at this size, the flat black brim
# right across him, disappear the moment he ducked. He stopped looking like
# himself and started looking like a blue lump.
#
# Three bands is three boxes on those eight rows instead of two. It is
# affordable because he does not need to duck on Harry's floor -- obstacles are
# suppressed there (DESIGN.md 5), so no biplane ever appears on it -- and if he
# ducks there anyway the VDP drops the HIGHEST-numbered sprites, which are
# Harry's, so the degradation lands on the crook and not on the player.
# assets/checkbands.py checks the count rather than trusting this paragraph.
# HE BENDS OVER NOW, HE DOES NOT SQUASH -- and 11 px is exactly as tall as the
# crouch can be. Duckable means the obstacle's hitbox clears the crouch;
# jumpable means it clears under the 14 px apex. Raise the crouch and the
# duckable floor rises with it, so past 11 there is a band of beach-ball
# heights that is NEITHER -- assets/checkball.py refuses that, and a sweep of
# every crouch height and every ball hitbox says 11 is the ceiling. Shrinking
# the ball does not help: the apex is what binds.

# --------------------------------------------------------------------------
# Obstacles.  All 8 px tall, all in rows 8-15.  See the note at the top.
# --------------------------------------------------------------------------

# A WIRE BASKET, and you can see through it. The reference cart is a mesh of
# uprights between two rails on a solid wheeled base; the first version was a
# plain hollow rectangle, which reads as a box rather than as a trolley.
# TWELVE PIXELS TALL, NOT EIGHT, and the extra four are all BASKET. The rail,
# the solid base, the post and the wheels are untouched; the mesh goes from two
# rows to six. That keeps the silhouette the reference established and just
# makes the trolley deeper, which is what "bigger" means for a cart -- a new
# shape at a new size would be a different object.
#
# IT GROWS UPWARD, because rule 2 at the top of this file fixes every obstacle's
# bottom edge at `y + 16`. Row 15 stays the floor line, so no placement, no y
# and no band arithmetic changes -- only rows 4-7 stop being blank.
#
# AND THE HITBOX GREW WITH IT. coll_obst gives a cart its own `oht = 12`; the
# default of 8 stays for the radio, which is still an 8 px object. Art and
# hitbox have to move together or the player clips through the top of a cart
# they can plainly see -- checkcart.py fails the build if the two disagree.
# FOURTEEN WIDE, WHICH IS THE BALL'S WIDTH AND NOT A COINCIDENCE. The hit test
# is `cdx < CATCHR` on CENTRES, taken before any per-kind branch, and CATCHR is
# ALSO what decides when Kelly catches Harry -- so a cart cannot be given a
# wider hit radius without changing the arrest. Width is therefore bounded by
# honesty rather than by the 16 px box: Kelly is 16, so a hazard of width w
# overlaps him once the centres are within 8 + w/2, while the hit only fires
# inside 12. At 12 px the cart had 2 px that look like a hit and are not; at 14
# it has 3, exactly what the ball has shipped with all along. At the full 16 it
# would have 4, worse than anything else in the game.
CART = """
................
................
................
................
.##############.
.#.#.#.#.#.#..#.
.#.#.#.#.#.#..#.
.#.#.#.#.#.#..#.
.#.#.#.#.#.#..#.
.#.#.#.#.#.#..#.
.#.#.#.#.#.#..#.
.##############.
.##############.
..#..........#..
.###........###.
.###........###.
"""

# SOLID, not a ring. The reference ball is a filled disc; drawn as an outline
# it read as a doughnut and, worse, the store showed through the middle of it,
# which made it look like scenery rather than something in your way.
BALL = """
................
................
................
................
................
................
................
................
.....######.....
...##########...
..############..
.##############.
.##############.
..############..
...##########...
.....######.....
"""

# A CATHEDRAL RADIO IS A DOME WITH AN AERIAL, not a box with a hole in it.
# The first version was a rectangle with an inner rectangle, which reads as a
# crate or a window -- and this is a thing you must JUMP, so what it is has to
# be legible in the half second before you reach it. The reference is an arched
# case, widest at the foot, with two little prongs on top.
RADIO = """
................
................
................
................
................
................
................
................
....##....##....
.....######.....
...##########...
..############..
..############..
..############..
..############..
..############..
"""

# Toy biplane.  Flies at head height; the only thing in the store that kills.
#
# THE PROPELLER ARC IS IN THE PATTERN, NOT A SECOND SPRITE. Video (DESIGN.md
# 0b) shows a dark green body with a LIGHT green dashed prop above the nose,
# and a TMS9918 sprite carries exactly ONE colour -- two tones means two
# sprites. The scanline budget forbids that: 1 record says a band already
# costs Kelly 1 + Harry 1 + two obstacles = four, which is the hardware's
# per-line limit, and a fifth sprite drops out. Dropping THE ONE OBSTACLE THAT
# KILLS is a worse bug than a colour compromise, so the whole plane is light
# green: right hue family, the dashed arc still reads as a spinning prop, and
# it stays visible against the medium green store.
#
# AN ACTUAL BIPLANE, 16 WIDE AND 12 TALL. It was a 7 px lozenge that read as a
# dart or a paper plane -- nothing said "aeroplane" and certainly nothing said
# two wings. What makes a biplane legible at this size is not detail but the
# STACK: two parallel wings with visible struts between them, which no other
# silhouette in the game has. Everything else is subordinate to that.
#
# THE BOTTOM EDGE IS STILL ROW 15, so rule 2 at the top of this file holds and
# the plane's y needs no change -- it grew UPWARD, into air that was already
# there. Bands sit 40 px apart with an 8 px floor bar, so there are 32 px of
# air above a slab; at obh = 16 the sprite's drawn rows span 17 to 28 px above
# it, which fits with four to spare.
#
# THE HITBOX FOLLOWED IT, AND ONLY AT THE TOP. coll_obst keeps ohb = 16 -- the
# duck window is `ohb < ktop` against a ducked height of 11, so 16 is what makes
# ducking clear it, and moving that would silently change the one mechanic this
# obstacle exists to teach. oht went 22 -> 28 to cover the taller art. Nothing
# can jump it either way: the apex is 14.
# THE FUSELAGE SITS BETWEEN THE WINGS, and that is what took two attempts.
# The first version ran the body as a ONE-PIXEL LINE with both wings above it,
# identical in length and offset -- which renders as two parallel shelves with
# tabs hanging off them. Nothing about it said aircraft. Three things fix it
# and all three are structural rather than detail:
#
#   o THE BODY IS TWO ROWS AND SOLID, at the vertical middle. A single row of
#     pixels between two heavy wings disappears.
#   o THE WINGS BRACKET IT, one above and one below, each joined by struts.
#     Two wings ABOVE a line is a shelf; a wing above and a wing below a body
#     is a biplane, and the struts are what stop them reading as separate
#     objects.
#   o THE FIN RISES AT THE TAIL. Without something vertical at the back the
#     silhouette has no direction, and a plane that does not say which way it
#     is flying is the wrong shape for an obstacle coming at you.
# PROPORTION IS WHAT MAKES IT AN AEROPLANE, and it took three goes to see it.
#
#   Attempt 1: a one-pixel body with both wings above it. Two parallel shelves.
#   Attempt 2: body between the wings, but all three bars nearly the same
#              length and centred -- scaffolding. No front, no back.
#
# THE WING IS SEEN EDGE-ON AND IS THEREFORE SHORT. The fuselage is the long
# element, six pixels longer than either wing, and that difference is the whole
# read: a short bar over a long one is an aeroplane, two equal bars are a
# shelf. The wings also sit FORWARD of centre, where they belong on a biplane.
#
# AND THE FIN GIVES IT DIRECTION. It steps 1-2-3 px up from the tail, a
# diagonal no other object in the game has, so the silhouette says which way it
# is flying. An obstacle coming at you that does not say which way it faces is
# the wrong shape for the job.
# FOUR ATTEMPTS, AND THE ONE THING THAT FIXED IT WAS OVERHANG.
#
#   1: one-pixel body, both wings above it      -> two parallel shelves
#   2: body between the wings, all bars equal   -> scaffolding, no front
#   3: short wings, long body, stepped fin      -> an anchor, or a bird
#
# What every failure had in common is that the FUSELAGE STOPPED WHERE THE WINGS
# STOPPED. On a side view the body runs out past the wing at BOTH ends -- nose
# in front, tail behind -- and that overhang is the whole difference between a
# stack of bars and an aircraft. Here the wings are 7 px and the body is 15.
#
# The rest is ordinary biplane grammar and none of it works without the above:
# two wings of EQUAL length stacked with a clear gap (unequal reads as one
# swept wing), struts ONE pixel wide so they join the wings instead of
# competing with them, and a fin at the tail so the silhouette says which way
# it is flying.
# DRAWN BY THE REVIEWER, not by me, and transcribed rather than interpreted.
# Supplied as TI Extended BASIC CALL CHAR hex -- four 8x8 characters in the
# TI's sprite quadrant order (top-left, bottom-left, top-right, bottom-right):
#
#   0000000000000FC3 C2FFFF7C1F000000 000000000000FC11 B1DDFF1DFD091C0C
#
# FOUR OF MY ATTEMPTS WENT IN THE BIN FIRST, and the failures are worth keeping
# because they were all the same mistake in different clothes:
#
#   1: one-pixel body, both wings above it    -> two parallel shelves
#   2: body between the wings, all bars equal -> scaffolding, no front or back
#   3: short wings, long body, stepped fin    -> an anchor, or a bird
#   4: struts boxing a gap between the wings  -> a window frame
#
# I was iterating by eye on a silhouette whose defining feature -- two stacked
# horizontal bars -- is also the shape of every shelf and counter in this
# store, and eyeballing is exactly what this repo's own rule says not to do
# with reference art. The answer was to be handed the drawing.
#
# WHAT MAKES THIS ONE WORK, since the next person will want to know: the wings
# are at DIFFERENT lengths and different offsets (upper 4-13, lower 3-13), the
# fuselage is two solid rows through the middle rather than a line, the tail
# fin is a 2x3 block that squares off the back, and there is an undercarriage
# hanging below the lower wing. Nothing is centred, so the shape has a front.
#
# The envelope is 16 x 10, rows 6-15, so the bottom edge is still row 15 and
# rule 2 at the top of this file holds -- the plane's y needs no change.
# THE BODY, WITHOUT THE PROPELLER -- column 15 is left to PROP_A/PROP_B, which
# is why row 10 stops at column 14 here.
#
# Revised by the reviewer in assets/plane1.txt after the first transcription:
# the cowling at row 11 lost a pixel at column 11, tapering it, and my addition
# of a propeller pixel on row 6 was removed.
PLANE_R = """
................
................
................
................
................
................
....##########..
##....##...#....
##....#.#.##....
##########.###..
###############.
.#####......##..
...###########..
............#...
...........###..
............##..
"""

# Propeller phase 2. THE PROP IS THE ONLY MOVING PART A TOY PLANE HAS, and a
# static dashed arc reads as a decal rather than as a spinning blade. Two
# frames alternating between a broken arc and a solid disc is the whole trick
# -- it is how every 8-bit game has ever drawn a propeller, and it costs one
# extra pattern pair per facing.
# THE BLADE SEEN EDGE-ON: a short bar off the nose at column 15, which is also
# what takes the merged sprite to the full 16 px of its box.
# THE BLADE SWEPT INTO A DISC -- the full bar as supplied, column 15 from row 7
# to row 13. overlay(PLANE_R, PROP_A) reproduces the hex above byte for byte,
# which is the point of keeping the two layers apart rather than drawing the
# merged pattern out: phase A IS the reviewer's drawing, provably, and the
# second phase is the only thing invented here.
# SEVEN PIXELS, CENTRED ON THE NOSE ROW. The nose reaches column 14 on row 10
# and nowhere else, so row 10 is the axis: three blade above it, three below.
#
# I balanced this against the two-row fuselage BAR instead (rows 9 and 10) and
# got it wrong in both directions -- first 2 above / 3 below, then 4 / 3 after
# "fixing" it. The bar is the visual mass but the nose is the axle, and the eye
# goes with the axle. The reviewer drew it; this is transcribed, not derived.
PROP_A = """
................
................
................
................
................
................
................
...............#
...............#
...............#
...............#
...............#
...............#
...............#
................
................
"""

# AND THE SAME BLADE SWEPT INTO A DISC, half a turn later. THE BAR IS SOLID,
# and the first attempt was not: separated tips at rows 7 and 13 sit three rows
# clear of the fuselage with nothing joining them, and at sixteen pixels that
# does not read as a propeller, it reads as dirt on the screen. What carries
# the spin is the LENGTH changing against a continuous blade, not the pattern
# of the blades themselves -- there is no room for that here.
# AND THE SAME BLADE EDGE-ON, three pixels about the hub. THE HUB STAYS PUT at
# row 10, on the thrust line, and only the LENGTH changes -- that is what reads
# as a spin at this size. Two earlier tries moved the blade tips around
# instead, and separated pixels a few rows clear of the fuselage read as dirt
# on the screen rather than as a propeller.
# AND THREE PIXELS, on the same axis: one above the nose row, one below. The
# length alternating about a fixed hub is what reads as rotation at this size.
PROP_B = """
................
................
................
................
................
................
................
................
................
...............#
...............#
...............#
................
................
................
................
"""

'''Money bags and suitcases are CHARACTERS, not sprites -- see CHARS below.

A band already carries Kelly plus three obstacles, which is exactly the VDP's
four-sprites-per-scanline limit. A fifth sprite on that line does not flicker,
it VANISHES -- and the highest-numbered slot is the one dropped, which would
have been the collectible. A prize that disappears when the floor gets busy is
worse than no prize at all, and it would look like a scoring bug rather than a
sprite bug. They are static and sit on the slab, so a character costs nothing.
'''


# --------------------------------------------------------------------------
# THE ESCALATOR IS RENDERED, NOT HAND-DRAWN.
#
# Four hand-drawn characters gave a bare diagonal staircase -- no band, no
# rails, no depth -- and it never looked like the reference no matter how the
# treads were nudged. The reference is a PARALLELOGRAM: two parallel rails
# eight pixels apart running at 1:2, closed at both ends, with white step
# wedges inside it -- a flat tread with a riser dropping from its leading end.
#
# That shape does not decompose into a small repeating tile by hand, because
# the band crosses character boundaries at a different offset in every column.
# So it is drawn once as a 64x40 bitmap -- the true size of a flight, eight
# characters across and five down -- and SLICED into characters, with the
# distinct cells deduplicated. The store templates then place the cells from
# the same grid, so the art and the placement can never drift apart.
# THE FLIGHT IS TRANSCRIBED FROM THE COLECOVISION SCREENSHOT, PIXEL BY PIXEL.
#
# Dumping that shot as ASCII settled three things I had been getting wrong by
# reasoning about it instead of reading it:
#
#  1. THE SLOPE IS 1:2 -- eight pixels across per four down. The 2.7 I measured
#     earlier came from a bounding box that included the flat end caps, so I
#     flattened a correct angle into a wrong one.
#  2. EACH STEP IS DRAWN IN PERSPECTIVE, not as a flat block. Per step: the
#     TREAD's left edge holds still while its right edge pulls in two pixels a
#     row (9, 7, 5, 3), and the RISER is a constant 8-wide block sliding two
#     pixels left a row. That pair is what reads as a staircase seen from the
#     side; a filled band with a stepped edge never will.
#  3. A separate 3-pixel BALUSTRADE runs 18 px to the left of each tread.
#
# Offsets below are measured off rows 100-104 of cv327.png: tread left 122,
# riser left 134 (+12), balustrade 104 (-18), the next step 8 px on.
#
# IT OCCUPIES THE BAND'S AIR ONLY -- four rows, never the floor bar. A cell
# holding both the flight and a floor bar would need four colours in one 8x1
# row and the VDP gives two, so anything drawn over a bar ERASES it: that is
# what wiped the floor and the storey above it. Reaching from the top of one
# bar to the underside of the next is what connects the floors.
FLIGHT_W, FLIGHT_H = 120, 48
FLIGHT_COLS, FLIGHT_ROWS = 15, 6
STEP_RUN, STEP_RISE = 8, 4
# TEN STEPS, RISING THE FULL 40 PX BETWEEN FLOOR SURFACES, so the top tread
# lands ON the floor bar above exactly as the reference does.
#
# I dropped this to eight once, on the belief that a character carrying both a
# floor bar and the flight needed FOUR colours in one 8x1 scan line. That was
# simply wrong. Colour here is per scan line, and any single line of such a
# character needs only TWO: whatever the floor shows on that line, and black
# for the flight. So the cells that land on the bar get COMPOSITE colours --
# the floor's, line for line -- and the bar survives underneath the stairs.
# Shortening the flight instead also dragged the handrail up away from the
# steps, because the cap keeps its offset above the staircase.
STEPS = 10
TREAD_W = 9              # at the top of a step, narrowing by 2 a row
RISER_W = 8
RISER_OFF = 12           # riser left, relative to the tread's left edge
BALU_OFF = 18            # balustrade left, the other way
BALU_W = 3
TREAD_X = 96             # origin, chosen so nothing lands at a negative x

# THE ENDS ARE NOT THE MIDDLE, and leaving them off is what made this read as
# a repeating texture rather than a staircase. Measured off cv327.png:
#
#   FOOT  (rows 114-119) the balustrade stops descending and becomes a 2 px
#         VERTICAL NEWEL POST for six rows -- the rail curling down to meet
#         the floor.
#   HEAD  (rows 81-88) it runs HORIZONTAL for 16 px, starting 14 px right of
#         the diagonal's top, and then drops as a 3 px post at the far end.
#
# The head cap sits ABOVE the diagonal, which is why the flight is five rows
# where the staircase alone is four. That top row is the only part that
# overlaps the floor bar above -- two or three characters wide -- and the
# reference overwrites the bar in exactly the same place.
HEAD_LIFT = 8            # rows of head cap above the staircase
HEAD_BAR_OFF = 14        # horizontal rail start, right of the diagonal top
HEAD_BAR_W = 16
POST_W = 2               # the foot's newel post
POST_ROWS = 6


def _flight_bitmap(step_shift=0):
    """One west flight (head at the LEFT), as rows of bits.

    Built in the reference's own orientation -- head at the RIGHT -- and then
    mirrored, so every transcribed offset stays exactly as measured.

    THE FRAME IS DRAWN FIRST AND NEVER MOVES; the stairs slide through it and
    are CLIPPED to it. Extending the step run past both ends is what lets steps
    enter and leave, but without a clip they simply ran out past the top of the
    escalator -- stairs hanging in the air beyond the handrail.
    """
    px = [[0] * FLIGHT_W for _ in range(FLIGHT_H)]

    def span(x0, w, y):
        for x in range(x0, x0 + w):
            if 0 <= x < FLIGHT_W and 0 <= y < FLIGHT_H:
                px[y][x] = 1

    # The frame's geometry, worked out before anything is drawn because it is
    # what bounds the stairs.
    top_x = TREAD_X - BALU_OFF                  # balustrade at the top step
    bar_x = top_x + 2 * (HEAD_LIFT - 2) + 2     # the head rail's left end
    last = FLIGHT_H - POST_ROWS - 1
    fk, fm = divmod(last - HEAD_LIFT, STEP_RISE)
    post_x = TREAD_X - STEP_RUN * fk - BALU_OFF - 2 * fm - 2
    frame_l = post_x                            # the foot's newel post
    frame_r = bar_x + HEAD_BAR_W                # just past the head's post

    def stepspan(x0, w, y):
        """A run of step, clipped to the frame at both ends and at the top."""
        if y < HEAD_LIFT:
            return
        for x in range(max(x0, frame_l), min(x0 + w, frame_r)):
            if 0 <= x < FLIGHT_W and 0 <= y < FLIGHT_H:
                px[y][x] = 1

    # THE STEPS TRAVEL ALONG THE SLOPE, not sideways. Shifting only x sheared
    # the staircase horizontally -- the stairs slid across the frame instead of
    # climbing it. A step moves STEP_RUN across for STEP_RISE up, so the shift
    # carries half as much vertical as horizontal.
    for k in range(-2, STEPS + 2):
        tl = TREAD_X - STEP_RUN * k + step_shift
        for m in range(STEP_RISE):
            y = HEAD_LIFT + STEP_RISE * k + m - step_shift // 2
            stepspan(tl, TREAD_W - 2 * m, y)                 # the tread
            stepspan(tl + RISER_OFF - 2 * m, RISER_W, y)     # its riser

    # The balustrade is FRAME, so it is drawn once and statically. It used to
    # be emitted inside the step loop, which slid it along with them -- which
    # happened to look right only because a straight line shifted along its own
    # direction is indistinguishable from itself.
    for y in range(HEAD_LIFT, FLIGHT_H - POST_ROWS):
        span(TREAD_X - BALU_OFF - 2 * (y - HEAD_LIFT), BALU_W, y)

    # THE FOOT'S NEWEL POST picks up exactly where the diagonal stopped, two
    # pixels further left.
    for y in range(FLIGHT_H - POST_ROWS, FLIGHT_H):
        span(post_x, POST_W, y)

    # THE HEAD CAP IS A CONTINUOUS LOOP: the diagonal keeps climbing above the
    # top step, turns horizontal, and a post drops from the far end of that
    # rail back down to meet the staircase.
    for y in range(2, HEAD_LIFT):
        span(top_x + 2 * (HEAD_LIFT - y), BALU_W, y)
    span(bar_x, HEAD_BAR_W, 0)
    span(bar_x, HEAD_BAR_W, 1)
    for y in range(2, HEAD_LIFT + 1):
        span(bar_x + HEAD_BAR_W - 1, 2, y)

    return [list(reversed(r)) for r in px]                  # head to the LEFT


def _cellpat(px, r, c):
    """One 8x8 character out of a flight bitmap."""
    out = []
    for y in range(8):
        b = 0
        for x in range(8):
            if px[r * 8 + y][c * 8 + x]:
                b |= 0x80 >> x
        out.append(b)
    return tuple(out)


def _mirror_bitmap(px):
    return [list(reversed(r)) for r in px]


# FOUR PHASES OF 2 PX. The step pattern repeats every 8 across and 4 down, so
# four even shifts cover one full cycle and each carries a whole pixel of
# vertical. Two phases cannot work at all: a half-period shift is symmetric,
# so there is no telling up from down and the eye reads it as shaking. Three
# would need a shift of 8/3, and half of that is not a pixel.
PHASES = 4


def _slice_phases(mirrored):
    """Cut every animation phase at once, and share a character between two
    grid positions ONLY IF THEY MATCH IN ALL OF THEM.

    Deduplicating on phase 0 alone is wrong and the round-trip check caught it:
    a clipped cell at the end of the flight can happen to equal an interior
    cell while the steps are at rest, and then diverge the moment they move --
    so one of the two positions draws the other's picture. Keying on the whole
    phase set makes that impossible by construction.
    """
    bitmaps = []
    for p in range(PHASES):
        # POSITIVE: the steps travel toward the HEAD, which is the way an
        # up escalator carries you. Negative ran them backwards down it.
        # Even shifts only: a diagonal step needs half as much vertical
        # as horizontal, and half of an odd number is not a pixel.
        px = _flight_bitmap(2 * p)
        bitmaps.append(_mirror_bitmap(px) if mirrored else px)

    keys, grid = [], []
    for r in range(FLIGHT_ROWS):
        row = []
        for c in range(FLIGHT_COLS):
            key = tuple(_cellpat(px, r, c) for px in bitmaps)
            if not any(any(pat) for pat in key):
                row.append(None)
            else:
                if key not in keys:
                    keys.append(key)
                row.append(keys.index(key))
        grid.append(row)
    # phases[p][i] is the pattern for cell i at phase p
    phases = [[list(k[p]) for k in keys] for p in range(PHASES)]
    return phases, grid


ESC_W_PHASES, ESC_W_GRID = _slice_phases(False)
ESC_E_PHASES, ESC_E_GRID = _slice_phases(True)
ESC_W_CELLS = ESC_W_PHASES[0]
ESC_E_CELLS = ESC_E_PHASES[0]


ESC_E_PHASES, ESC_E_GRID = _slice_phases(True)
ESC_W_CELLS = ESC_W_PHASES[0]
ESC_E_CELLS = ESC_E_PHASES[0]


def mirror(art):
    """Flip 16-wide art left-to-right. THE VDP CANNOT MIRROR A SPRITE -- there
    is no flip bit -- so every actor needs both facings drawn out in full."""
    nl = chr(10)
    rows = art.strip(nl).split(nl)
    return nl + nl.join("".join(reversed((r + "." * 16)[:16]))
                        for r in rows) + nl


def overlay(base, top):
    """Draw `top` onto `base`, both 16 wide -- TWO SPRITES BECOME ONE PATTERN.

    A TMS9918 sprite carries exactly ONE colour, so a two-tone object costs two
    overlapping sprites AND A SCANLINE SLOT EACH. Merging the layers spends the
    second colour to buy the slot back, which is the right trade for anything
    that must never be the sprite the hardware drops.

    Done here rather than by drawing the combined art out by hand, so the
    merged pattern cannot drift from the layers it came from."""
    nl = chr(10)
    b = base.strip(nl).split(nl)
    t = top.strip(nl).split(nl)
    out = []
    for i in range(16):
        rb = ((b[i] if i < len(b) else "") + "." * 16)[:16]
        rt = ((t[i] if i < len(t) else "") + "." * 16)[:16]
        out.append("".join("#" if rb[c] != "." or rt[c] != "." else "."
                           for c in range(16)))
    return nl + nl.join(out) + nl


def sprite_bytes(art):
    """16x16 art -> 32 bytes, QUADRANT-ORDERED for the VDP: sixteen rows of the
    LEFT half, then sixteen rows of the right. Read it as sequential rows and
    every sprite comes out shredded into vertical stripes."""
    nl = chr(10)
    rows = art.strip(nl).split(nl)
    if len(rows) != 16:
        raise SystemExit("sprite needs 16 rows, got %d" % len(rows))
    left, right = [], []
    for r in rows:
        r = (r + "." * 16)[:16]
        lb = rb = 0
        for c in range(8):
            if r[c] == "#":
                lb |= 0x80 >> c
            if r[c + 8] == "#":
                rb |= 0x80 >> c
        left.append(lb)
        right.append(rb)
    return left + right


def char_bytes(art):
    """Art rows, or a ready-made list of 8 pattern bytes."""
    if isinstance(art, (list, tuple)):
        return list(art)
    nl = chr(10)
    rows = art.strip(nl).split(nl)
    if len(rows) != 8:
        raise SystemExit("char needs 8 rows, got %d" % len(rows))
    out = []
    for r in rows:
        r = (r + "." * 8)[:8]
        b = 0
        for c in range(8):
            if r[c] == "#":
                b |= 0x80 >> c
        out.append(b)
    return out


def colour_block(name, fg, bg):
    """EIGHT colour bytes per char: this mode colours each 8x1 scan line
    separately. One byte per char reads ROM as colour data (CLAUDE.md 3A).

    fg and bg may each be one colour or a list of eight -- the per-row form is
    what lets a character carry THREE colours, which the floor bar needs.
    """
    fgs = list(fg) if isinstance(fg, (list, tuple)) else [fg] * 8
    bgs = list(bg) if isinstance(bg, (list, tuple)) else [bg] * 8
    if len(fgs) != 8 or len(bgs) != 8:
        raise SystemExit("%s: colour lists must be 8 long, got %d/%d"
                         % (name, len(fgs), len(bgs)))
    return [(f << 4) | b for f, b in zip(fgs, bgs)]


def emit(fh, label, data, comment=""):
    """One DATA BYTE block. EVERY BLOCK MUST BE AN EVEN NUMBER OF BYTES: an odd
    run leaves the assembler's location counter odd and silently misaligns
    every word table defined after it (CLAUDE.md 3A)."""
    if len(data) % 2:
        raise SystemExit("%s is %d bytes -- ODD blocks misalign every word "
                         "table after them" % (label, len(data)))
    fh.write("\n%s:%s\n" % (label, ("\t' " + comment) if comment else ""))
    for i in range(0, len(data), 8):
        fh.write("\tDATA BYTE %s\n"
                 % ",".join("$%02X" % b for b in data[i:i + 8]))


# KELLY'S TUNIC AND LEGS ARE ONE SPRITE, NOT TWO.
#
# They were split because the art is authored as one 16x16 block carved into
# HAT / FACE / TORSO bands by row, so the tunic arrived as a band and the legs
# were drawn separately. NEITHER GEOMETRY NOR COLOUR EVER REQUIRED THE SPLIT:
# the tunic occupies figure rows 24-28 and the legs 29-36, which is 13 rows,
# contiguous, and fits one 16-row sprite with three to spare -- and both are
# C_KELLY blue, so there is not even a second colour to justify a second box.
#
# THE CROUCH HAD ALREADY PROVED IT. KELLY_DBODY is the whole crouched figure,
# head to heel, in a single sprite. The run simply never followed.
#
# What it buys, measured rather than assumed:
#
#   * FIXED-AREA CODE, which is the only budget that cannot grow. draw_actors
#     loses a whole SPRITE call, the `ky + 16` offset, and one of its two
#     pattern-selection ladders; the crouch arm stops having to hide slot 3.
#   * BANK 1 ON WHAT COMES NEXT. A standing or jumping pose is now ONE drawing
#     per facing instead of a torso AND a leg pose, so the planned poses cost
#     half of what they would have.
#   * A sprite slot: Kelly is 3 boxes, not 4.
#
# It is NOT a scanline win, which is worth saying because it looks like one:
# the VDP counts sprite BOXES, and helmet+face already overlapped as a pair and
# tunic+legs as another, so Kelly cost at most two boxes on any line before and
# still does.
#
# WHAT IT COSTS is independence. Every torso/leg COMBINATION now has to be
# drawn, so the four run frames are four merged pictures rather than two
# torsos crossed with four leg poses. For the run that is the same eight
# sprites it always was; it would only lose if a torso had to vary against
# every leg frame separately.
KELLY_RUN1 = overlay(KELLY_BODY_B, shift(KELLY_LEG1, 5))
KELLY_RUN2 = overlay(KELLY_BODY, shift(KELLY_LEG2, 5))

# THE CROUCH IS CARVED THE SAME WAY THE RUN IS, and drawn at the same offsets.
#
# It used to be three 16x16 grids all drawn at ONE y, overlapping, with the
# helmet winning shared pixels -- which needed a reader of its own and cost
# THREE sprites on every scanline the figure touched, because the VDP counts
# sprite BOXES and not the ink in them.
#
# Staggered like the run (hat drawn at y-10, face at y-5, body at y+11) the
# three boxes span -10..5, -5..10 and 11..26: the face and the body never share
# a scanline, so no line carries more than two. With two obstacles that is four,
# which is exactly the VDP's limit -- the crouch stopped being the thing that
# pushed a line over it.
KELLY_DHAT = shift(band(KELLY_DTOP, HAT), 10)           # drawn at y-10
KELLY_DFACE = shift(band(KELLY_DTOP, FACE), 5)          # drawn at y-5
KELLY_DBODY = overlay(shift(band(KELLY_DTOP, TORSO), -11),
                      shift(KELLY_DLEG, 5))             # drawn at y+11

# AND THE RUN IS TWO FRAMES, NOT FOUR.
#
# It used to be four: run1, run2, and the two of them again with the LEGS
# mirrored. That worked while the legs were near-symmetric -- mirroring them
# barely showed. Both poses have since been redrawn with real strides, and a
# mirrored stride reads as the figure turning round: the Kop appeared to face
# the wrong way on half his beats, which is exactly what was reported.
#
# So the mirrored-leg beats are gone, and their two slots are BLANK.
#
# They briefly carried a standing pose out of `kelly-stand.txt`. That file was
# drawn as a copy of run frame 1 and stayed byte-identical to it, so the
# standing sprite and the run-1 sprite were the same sixteen rows loaded twice
# -- which is the exact thing this whole section exists to stop. **Standing IS
# run frame 1**, and the source says so by naming P_KRUN1 rather than keeping
# an alias for it.
#
# The slots are kept rather than removed so the block stays nine sprites,
# P_KFACING stays 36, and not one pattern number in the rest of the game moves.
# That leaves EIGHT free patterns per facing sitting in the middle of Kelly's
# block, which is worth knowing while the sprite table is as full as it is:
# they are the cheapest sixteen patterns in the game to claim.

# THE LAYOUT IS A CONTRACT WITH THE SELECTION CODE, and it is arranged so that
# code is three statements instead of two branches:
#
#   * Everything FACES now -- hat, face, body, crouch -- and comes in a RIGHT
#     block followed by a LEFT block of the same shape, so switching facing is
#     one fixed offset added to each (P_KFACING for Kelly, P_HFACING for
#     Harry) rather than a duplicated if/else arm.
#   * THE LEGS USED TO BE SHARED BETWEEN THE FACINGS and are not any more,
#     because they travel with the tunic they are now drawn on. That is a fix
#     rather than a cost: Harry's legs were shared once too, and the run
#     preview is what showed they could not be -- an unmirrored left run puts
#     the back foot in front. Kelly got away with it only because his stride
#     is narrower.
#   * The four run frames are still CONSECUTIVE, so picking one is
#     `first + 4*phase` with the phase from two bits of the animation counter:
#     two IFs adding 4 and 8, and no divide.
SPRITES = [
    ("spr_kelly", [("KHAT", KELLY_HAT), ("KFACE", KELLY_FACE),
                   ("KRUN1", KELLY_RUN1), ("KRUN2", KELLY_RUN2),
                   ("KFACE2", KELLY_FACE2), ("KSPARE2", BLANK16),
                   ("KDHAT", KELLY_DHAT), ("KDFACE", KELLY_DFACE),
                   ("KDBODY", KELLY_DBODY),
                   ("KLHAT", mirror(KELLY_HAT)),
                   ("KLFACE", mirror(KELLY_FACE)),
                   ("KLRUN1", mirror(KELLY_RUN1)),
                   ("KLRUN2", mirror(KELLY_RUN2)),
                   ("KLFACE2", mirror(KELLY_FACE2)),
                   ("KLSPARE2", BLANK16),
                   ("KLDHAT", mirror(KELLY_DHAT)),
                   ("KLDFACE", mirror(KELLY_DFACE)),
                   ("KLDBODY", mirror(KELLY_DBODY))],
     "Kelly: RIGHT hat/face/two merged run bodies/two FREE slots/duck "
     "hat/face/body, then the same LEFT (+36). The run bodies carry tunic "
     "AND legs, so a frame is one sprite, and standing is run frame 1. "
     "Patterns 0..68"),
    # NINE PATTERNS PER FACING, in this order because the source picks a beat
    # with `+4` and `+8` on the animation counter -- the four bodies must be
    # consecutive, and so must the four stripes.
    ("spr_harry", [("HBODY", HARRY_BODY), ("HBODY2", HARRY_BODY2),
                   ("HBODY3", HARRY_BODY3), ("HBODY4", HARRY_BODY4),
                   ("HSTRIPE", HARRY_STRIPE), ("HSTRIPE2", HARRY_STRIPE2),
                   ("HSTRIPE3", HARRY_STRIPE3), ("HSTRIPE4", HARRY_STRIPE4),
                   ("HFACE", HARRY_FACE),
                   ("HLBODY", mirror(HARRY_BODY)), ("HLBODY2", mirror(HARRY_BODY2)),
                   ("HLBODY3", mirror(HARRY_BODY3)), ("HLBODY4", mirror(HARRY_BODY4)),
                   ("HLSTRIPE", mirror(HARRY_STRIPE)), ("HLSTRIPE2", mirror(HARRY_STRIPE2)),
                   ("HLSTRIPE3", mirror(HARRY_STRIPE3)), ("HLSTRIPE4", mirror(HARRY_STRIPE4)),
                   ("HLFACE", mirror(HARRY_FACE)),
                   # THE LEGS NOW TAKE A FACING TOO. They used not to, on the
                   # grounds that a running leg looks the same either way --
                   # true of the old poses, which barely left the body's own
                   # width. The sheet's stride reaches the full 16 columns
                   # with one leg forward and one trailing, so unmirrored legs
                   # made Harry run leftwards with a rightwards gait: back
                   # foot leading, front foot dragging behind him. Eight more
                   # patterns, and the table lands at 63 sprites of 64.
                   ("HLEG1", HARRY_LEG1), ("HLEG2", HARRY_LEG2),
                   ("HLEG3", HARRY_LEG3), ("HLEG4", HARRY_LEG4),
                   ("HLEGS1", HARRY_LEG1S), ("HLEGS2", HARRY_LEG2S),
                   ("HLEGS3", HARRY_LEG3S), ("HLEGS4", HARRY_LEG4S),
                   ("HLLEG1", mirror(HARRY_LEG1)), ("HLLEG2", mirror(HARRY_LEG2)),
                   ("HLLEG3", mirror(HARRY_LEG3)), ("HLLEG4", mirror(HARRY_LEG4)),
                   ("HLLEGS1", mirror(HARRY_LEG1S)), ("HLLEGS2", mirror(HARRY_LEG2S)),
                   ("HLLEGS3", mirror(HARRY_LEG3S)), ("HLLEGS4", mirror(HARRY_LEG4S))],
     "Harry: RIGHT torso/stripes/face, the same LEFT (+P_HFACING), then the "
     "four run frames RIGHT and the same four LEFT (+P_HLEGFACING)"),
    ("spr_cart", [("CART", CART)], "shopping cart -- jump it"),
    ("spr_ball", [("BALL", BALL)],
     "beach ball -- jump it LOW, duck it HIGH"),
    ("spr_radio", [("RADIO", RADIO)], "cathedral radio, stationary"),

    # THE RADAR MARKER. Three by three in the corner of a 16x16 box, which is
    # almost all waste -- and worth it, because as a SPRITE it needs no colour
    # table, no erase, and no priority arithmetic: it simply draws over the
    # furniture. One shape serves both actors; only the colour differs.
    # THE RADAR'S LIFT CAR, five by five on the NES (the whole air of a six-row band;
    # the sprite is NES-only, the TI draws its car in characters). A sprite for the same reason the
    # two markers are: it MOVES, and a moving thing drawn into character
    # patterns has to be erased before it is redrawn.
    ("spr_radcar", [("RADCAR", """#####...........
#####...........
#####...........
#####...........
#####...........
................
................
................
................
................
................
................
................
................
................
................
""")], "radar lift car"),

    ("spr_raddot", [("RADDOT", """###.............
###.............
###.............
................
................
................
................
................
................
................
................
................
................
................
................
................
""")], "radar marker -- Kop and crook"),
    ("spr_plane", [("PLANE", overlay(PLANE_R, PROP_A)),
                   ("PLANEL", mirror(overlay(PLANE_R, PROP_A))),
                   ("PLANEB", overlay(PLANE_R, PROP_B)),
                   ("PLANEBL", mirror(overlay(PLANE_R, PROP_B)))],
     "toy aeroplane -- DUCK. The only thing that kills. ONE SPRITE and one "
     "colour: the propeller is merged into the body in two phases rather "
     "than carried by a second sprite in its own colour. Four patterns where "
     "there were six, and slots 16-23 are free."),
    # THE RUN-2 FACE USED TO LIVE HERE, at patterns 244..251, in a block of its
    # own at the very end of the table. That was the right answer at the time:
    # Kelly's block is followed by every other actor, so inserting a sprite
    # beside KFACE would have pushed Harry, the obstacles and the plane up by
    # eight and stranded every hand-written P_ constant in KEYSTONE.bas.
    #
    # It cost a rule that could not be said simply. Its left twin was +4 rather
    # than Kelly's +36, so the one place that applies a facing offset needed a
    # branch: `IF kf = P_KFACE2 THEN kf = kf + 4 ELSE kf = kf + P_KFACING`.
    #
    # Dropping the mirrored run beats freed two slots INSIDE Kelly's own block,
    # exactly P_KFACING apart, and the face moved into them. The offset is now
    # uniform -- hat, face and body all take +36 -- the branch is gone, and so
    # is a whole DEFINE SPRITE. Nothing renumbered: it moved into a hole.
]

# name -> SPRITE PATTERN NUMBER, which is what KEYSTONE.bas's P_* constants
# have to agree with. A sprite is four patterns wide, so the n-th sprite in
# this table is pattern 4n -- and every one of those numbers is written by
# hand in the source, where nothing but assets/checkchars.py connects the two.
# the third-0 colour override for the deck crossing: (char, 8 colour bytes)
def _deck_table():
    out = []
    for i in ESC_DECK:
        out.append(CODES["ESCWB%d" % i])
        out += [(BLACK << 4) | c for c in DECK_BG]
    return out


# ===========================================================================
# THE SWAP SET -- PATTERNS WITH NO SLOT OF THEIR OWN
# ===========================================================================
#
# The sprite pattern table holds SIXTY-FOUR 16x16 sprites and the game uses
# sixty-three. A standing Harry facing both ways is eight patterns -- body and
# stripe layer, leg and stripe layer, each mirrored -- because a striped figure
# is split across complementary sprites. Eight into one does not go.
#
# SO HE BORROWS. These are emitted as their own labels, outside SPRITES, and
# never loaded at startup. When Harry steps onto a flight the game DEFINE
# SPRITEs the standing art over BEAT 4 of his right-facing set, and puts the
# running art back when he steps off. A ride is a rare, long event -- a few
# seconds, a handful of times a round -- so four 32-byte block copies at each
# end are free, where four permanent slots do not exist at any price.
#
# ONE FACING IS LIVE AT A TIME, which is what makes it fit. He is riding in one
# direction, so only that mirror is needed; the other is simply not resident.
# That is why the target is always the RIGHT-facing beat 4 whichever way he
# rides -- the borrowed slot carries whichever mirror the ride needs, and
# draw_harry points at it after the facing has already been applied.
#
# THE RUN ART HAS TO BE PUT BACK FROM SOMEWHERE, and it cannot be read out of
# the middle of spr_harry -- DEFINE SPRITE takes a label, not an offset into
# one. So beat 4's four patterns appear a second time here under their own
# labels, 128 bytes in the DATA BANK, which is the budget with room in it.
# FOUR CONSECUTIVE SLOTS, so a swap is ONE block copy rather than four.
#
# The loan is Harry's four RIGHT-FACING RUNNING BODIES -- sprites 18..21. They
# are the only thing in the table that is guaranteed idle exactly when it is
# needed: while he is standing on a flight, draw_harry points at the borrowed
# patterns and no running body of his is referenced at all, and nothing else
# in the game ever draws them.
#
# Their being ADJACENT is the whole economy. Body, stripe, leg and leg-stripe
# are four different kinds and live in four different runs of the table, so
# borrowing "the four things standing needs" would have meant four DEFINE
# SPRITEs per swap and three swaps in the source -- twelve calls, which came
# to 132 bytes MORE than the fixed area had. A sprite can be pointed at any
# pattern number, so the four borrowed slots do not have to correspond to what
# they normally hold: standing body, stripe, leg and leg-stripe go into
# 18, 19, 20, 21 in that order and draw_harry reads them from there.
SPRITES_SWAP = [
    ("spr_hstand", [HARRY_SBODY, HARRY_SSTRIPE, HARRY_SLEG, HARRY_SLEGS],
     "standing RIGHT: body, stripes, legs, leg stripes -- over sprites 18-21"),
    ("spr_hstandl", [mirror(HARRY_SBODY), mirror(HARRY_SSTRIPE),
                     mirror(HARRY_SLEG), mirror(HARRY_SLEGS)],
     "the same four, LEFT"),
    ("spr_hbod4", [HARRY_BODY, HARRY_BODY2, HARRY_BODY3, HARRY_BODY4],
     "the four running bodies again, to give the slots back"),
]


SPR = {}
_n = 0
for _label, _arts, _c in SPRITES:
    for _name, _a in _arts:
        SPR[_name] = 4 * _n
        _n += 1
SPR_FIRST = {}
for _label, _arts, _c in SPRITES:
    SPR_FIRST[_label] = SPR[_arts[0][0]]
    SPR_FIRST[_label + "_n"] = len(_arts)


# The TMS9918's sixteen colours. Its two GREENS are nearly the same to the eye
# (12 is (33,176,59), 2 is (33,200,66)) -- 12% down in the green channel and
# nothing at all in red or blue. That closeness is a trap in one direction and
# the whole point in the other: see STORE_BG below.
TRANSP, BLACK, MGREEN, LGREEN = 0, 1, 2, 3
DBLUE, LBLUE, DRED, CYAN = 4, 5, 6, 7
MRED, LRED, DYELL, LYELL = 8, 9, 10, 11
DGREEN, MAGENTA, GRAY, WHITE = 12, 13, 14, 15

# THE STORE'S GROUND, AS A ROLE RATHER THAN A COLOUR. Fifty-six of the eighty-
# seven store characters are drawn on it -- every blank cell, every escalator
# tread, both end walls, the display cases, the radio -- because on this VDP a
# character's "background" IS what an unlit pixel shows. Spelling the colour out
# fifty-six times means the next person to darken the shop has to find all
# fifty-six, and the ones they miss are single cells in the middle of a wall
# that read as dirt rather than as a bug.
#
# SAFE TO SUBSTITUTE BECAUSE MGREEN WAS NEVER A FOREGROUND -- checked over the
# built CHARS table, not assumed: 0 characters ink with it, 56 sit on it. If
# that ever stops being true this cannot stay a rename.
#
# Dark green is the only darker green the hardware has. There is no third
# option, so this dial has exactly two positions.
STORE_BG = DGREEN

# THE SKYLINE'S BACKDROP, ONE ENTRY PER SCAN LINE, TOP TO BOTTOM. This VDP
# colours an 8x1 line at a time, which is exactly the shape of a vertical
# gradient -- so a sunset behind the city costs nothing but a table. The roof
# band's three sky rows are twenty-four scan lines: light blue at the top,
# then magenta, red, light red and yellow down to the solid wall of buildings
# that closes the band.
#
# IT IS INDEXED BY ROW, WHICH IS WHY THE SKY AND THE PARTIAL BUILDINGS COME IN
# ROW-SPECIFIC VARIANTS. A character does not know where it is placed, so a
# gradient that changes down the screen cannot be one shared cell: SKY0/1/2 and
# BLDGM0/1 exist for that reason and for no other. BLDGL and BLDGH are row 2
# only and BLDGW is solid building, so those need no twin.
# THE HUD'S OWN GROUND. The score line is font characters on dark blue, and
# anything else drawn up there -- the reserve-Kop hats are the only thing --
# has to be on the same colour or it shows as a box of the wrong shade around
# the icon. It was CYAN, left over from when the whole font was.
HUD_BG = DBLUE

# SIX EVEN BANDS OF FOUR SCAN LINES. Dark blue reaches half a character below
# the score line, so the HUD does not stop at a hard edge; light blue drops
# into the top half of what magenta had; and the rest is unchanged. The band
# was LBLUE 4, MAGENTA 8, MRED 4, LRED 4, DYELL 4 -- one band twice the height
# of its neighbours, which is what made it read as a stripe rather than as a
# fade.
SKYGRAD = [
    [DBLUE] * 4 + [LBLUE] * 4,        # roof row 0 -- the HUD's blue, then sky
    [MAGENTA] * 4 + [MRED] * 4,       # roof row 1
    [LRED] * 4 + [DYELL] * 4,         # roof row 2
]

# The buildings themselves are flat GREY, so the colour in the band is the sky
# behind them rather than the city. Their windows stay lit.
BLDG_BODY = GRAY

# THE SUITCASE'S BODY. It is drawn as an OUTLINE -- side walls, a lid band, a
# clasp and two feet -- so everything between the walls was whatever "empty"
# meant, which is the shop floor. On screen that is a red frame with the store
# visible straight through it rather than an object standing in front of it.
#
# It costs NOTHING to fill, and that is a fact about where the outline sits
# rather than luck. Two colours per 8x1 scan line means a row can only have one
# background, so a row that carries BOTH store floor and case interior cannot
# have both. Checked row by row over the 2x2 block: on every interior row the
# outline reaches both outer columns, so those rows contain no store floor at
# all. The rows that DO show floor -- the handle rows above the lid, and the
# gap between the two feet below the base -- carry no interior. The split is
# exactly at the character boundary, four rows each, which is why this is a
# colour-table change and not a redraw.
#
# BLACK rather than a second red: it keeps every line that is already drawn.
# The walls, the clasp and the lid all stay DRED and now read against the body
# instead of against the shop. A lighter red would have been the two-greens
# mistake in another hue -- MRED (252,85,84) against DRED (212,82,77) differs
# in one channel by the same margin that makes the two greens one colour.
CASE_FILL = BLACK

# The palette as RGB, for the offline previewers and checkers. Kept HERE so a
# tool that needs one colour does not have to carry a sixteen-entry table it
# will then have to keep correct -- checkesc.py needed exactly one and had none.
PALETTE_RGB = [
    (0, 0, 0), (0, 0, 0), (33, 200, 66), (94, 220, 120),
    (84, 85, 237), (125, 118, 252), (212, 82, 77), (66, 235, 245),
    (252, 85, 84), (255, 121, 120), (212, 193, 84), (230, 206, 128),
    (33, 176, 59), (201, 91, 186), (204, 204, 204), (255, 255, 255),
]

# --------------------------------------------------------------------------
# STORE CHARACTERS.  8x8 patterns plus an 8-byte colour block each: this is the
# per-8x1-scanline colour mode, so DEFINE COLOR reads EIGHT bytes per character,
# not one (CLAUDE.md 3A).  Supply fewer and it reads whatever follows in ROM as
# colour data.
#
# THE PALETTE IS MEASURED FROM GAMEPLAY VIDEO, not from screenshots and not
# from memory -- see DESIGN.md 0b and 0c for what that corrected. The notes
# that used to sit against each entry were lost when this table was destroyed
# by a bad regex; the bytes below are the recovered originals, so the artwork
# is unchanged. The reasoning that survives:
#
#   * The floor is a THICK OLIVE BAR with a light top row, not a hairline --
#     three colours in one character, which is why some entries carry a LIST
#     of eight colours rather than one pair.
#   * DARK GREEN AND MEDIUM GREEN DO NOT READ AS TWO COLOURS on this VDP (12
#     is (33,176,59), 2 is (33,200,66)). That is why the lift shaft is GREY
#     even though the reference draws it in the other green -- and it is why
#     moving the store's own ground from 2 to 12 (STORE_BG) is a change of
#     shade and not of colour, which is what was wanted. The pair is unusable
#     as a CONTRAST and perfectly good as a single darker ground.
#   * The sky is CYAN because Kelly's tunic is dark blue and he vanished
#     against a dark blue sky on the roof.
#   * Blank cells still need their own code: what they show is their
#     BACKGROUND colour, which is the whole point of them.
#
# Identical entries are merged automatically further down, so listing SHELFB
# beside SHELFT (or ROOFBG beside SHAFT) costs nothing -- they resolve to one
# character code.
# THE TWO MARQUEE PATTERNS, named so the animation can DEFINE CHAR them
# directly. `bulb_lit` and `bulb_off` are emitted as their own blocks in
# art.bas -- in BANK 1, because title_wait reads them every few frames while
# the title is up and bank 1 is the one that is always mapped.
BULB_LIT = """
........
..####..
.######.
.######.
.######.
.######.
..####..
........
"""

BULB_OFF = """
........
........
........
........
........
........
........
........
"""

CHARS_BASE = [
    ("SLAB", 0, """
########
........
........
........
........
........
........
........
""", LYELL, [DYELL, DYELL, DYELL, DYELL, DYELL, STORE_BG, STORE_BG, STORE_BG]),


    ("SLABE", 0, """
########
........
........
........
........
##.#####
##.#####
........
""", [LYELL] * 5 + [GRAY] * 3, [DYELL] * 5 + [STORE_BG] * 3),

    ("ROOFSE", 0, """
########
########
........
........
........
##.#####
##.#####
........
""", [LYELL] * 5 + [GRAY] * 3, [DYELL] * 5 + [STORE_BG] * 3),

    ("SHELFT", 0, """
########
########
########
########
########
########
########
########
""", [CYAN] * 3 + [LBLUE] * 5, LBLUE),

    ("SHELFB", 0, """
########
########
########
########
########
########
########
########
""", LBLUE, LBLUE),


    # THE CATHEDRAL RADIO, drawn by the reviewer as a 16x16 grid (the working
    # copies are assets/radio1-3.txt).
    #
    # THE ARCH IS OPENWORK NOW, not a solid silhouette, and rows 4-6 of it are
    # repeated in BOTH sound-mark frames below. They have to stay identical: the
    # frames alternate several times a second, so a difference of one pixel
    # anywhere below the marks reads as the whole cabinet flickering rather than
    # as the dots pulsing. Only rows 0-2 are allowed to differ between them.
    #
    # Rows 0-2 are WHITE -- the broadcast marks -- and rows 3-7 are BLACK, which
    # is what the split colour list says.
    ("RADTL0", 0, """
........
.......#
...##...
......##
....##..
..##..##
.#..##..
######..
""", [WHITE] * 3 + [BLACK] * 5, STORE_BG),

    ("RADTR0", 0, """
........
#.......
...##...
##......
..##....
##..##..
..##..#.
..######
""", [WHITE] * 3 + [BLACK] * 5, STORE_BG),

    ("RADTL1", 0, """
.....##.
.##.....
........
......##
....##..
..##..##
.#..##..
######..
""", [WHITE] * 3 + [BLACK] * 5, STORE_BG),

    ("RADTR1", 0, """
.##.....
.....##.
........
##......
..##....
##..##..
..##..#.
..######
""", [WHITE] * 3 + [BLACK] * 5, STORE_BG),

    # THE CABINET, latticed all the way down and standing on two wide feet.
    #
    # ONLY BLACK AND THE FLOOR. Two colours per scan line is the whole budget,
    # so `#` is the cabinet and `.` is the shop floor seen through it -- the
    # holes are not a colour of their own, they are the room behind.
    ("RADBL", 0, """
##...###
#######.
##...###
#######.
##...###
########
##..##..
######..
""", BLACK, STORE_BG),

    ("RADBR", 0, """
###...##
.#######
###...##
.#######
###...##
########
..##..##
..######
""", BLACK, STORE_BG),

    ("COUNTR", 0, """
########
########
########
########
########
########
########
########
""", GRAY, GRAY),

    ("SHAFT", 0, """
........
........
........
........
........
........
........
........
""", WHITE, GRAY),

    ("EDOOR", 0, """
........
........
........
........
........
........
........
........
""", WHITE, GRAY),

    ("ECAR", 0, """
........
........
........
........
........
........
........
........
""", WHITE, CYAN),


    ("PARAP", 0, """
..##..##
..##..##
#####.##
########
########
########
########
########
""", MRED, CYAN),

    ("SKY0", 0, """
........
........
........
........
........
........
........
........
""", WHITE, SKYGRAD[0]),

    ("SKY1", 0, """
........
........
........
........
........
........
........
........
""", WHITE, SKYGRAD[1]),

    ("SKY2", 0, """
........
........
........
........
........
........
........
........
""", WHITE, SKYGRAD[2]),


    ("WALL", 0, """
........
........
........
........
........
........
........
........
""", WHITE, STORE_BG),

    # BLACK ON CYAN, which is what the HUD row already is -- `font_colour`
    # paints the whole font black-on-cyan (colour byte 23) and this sits in
    # that row beside the score. White on dark blue made the spare Kops a
    # floating blue tile with a white blob on it rather than three helmets on
    # the same strip as the numbers.
    ("KOPIC", 0, """
...##...
..####..
.######.
.######.
.######.
.######.
########
........
""", BLACK, HUD_BG),

    ("EXITC", 0, """
########
#......#
#.####.#
#.#..#.#
#.#..#.#
#.####.#
#......#
########
""", WHITE, DBLUE),

    # A PRIZE IS 2x2 NOW. One character is eight pixels square, which is not
    # enough to say "money bag" rather than "yellow blob" -- and the hazards it
    # sits among are all sixteen. Four cells apiece, bottom-aligned so they
    # stand on the floor, and named <thing><T|B><L|R>.
    #
    # THE BAG READS AS A BAG BECAUSE OF THE NECK, NOT THE BODY. It used to be a
    # rounded diamond, which at this size is a yellow blob whichever way you
    # squint at it. The silhouette now goes knot -> neck -> black tie -> body,
    # top to bottom, and the tie is what makes the shape above it read as
    # gathered cloth rather than as a lid.
    #
    # THE DOLLAR SIGN COSTS THE BAG ITS SHADING, and that is the trade. Two
    # colours per scan line is the whole budget: on a row carrying the $ they
    # are spent on ink and bag, which leaves none for the green behind. So
    # every row the $ touches (8-14) is FULL WIDTH bag -- there is no green on
    # those rows to run out of. The rows that ARE silhouetted against the store
    # (the knot, the tie, the shoulders, the base) carry no $.
    #
    # WHICH MEANS `#` FLIPS MEANING PART-WAY DOWN THE FIGURE. On rows 0-7 and
    # on row 15, `#` is the bag and `.` is the store floor. On rows 8-14 it is
    # the other way round: `#` is the black $ and `.` is the bag. Both are
    # expressed in the per-row colour lists rather than in the patterns, which
    # is why the bottom half looks inside-out read as art.
    #
    # The glyph is six columns wide at columns 5-10, whose centre is 7.5 -- the
    # figure's own centre, so it is centred exactly rather than nearly.
    ("BAGTL", 0, """
........
..##....
..######
...#####
.....###
..######
.#######
########
""", [LYELL] * 5 + [BLACK] + [LYELL] * 2, STORE_BG),

    ("BAGTR", 0, """
........
....##..
######..
#####...
###.....
######..
#######.
########
""", [LYELL] * 5 + [BLACK] + [LYELL] * 2, STORE_BG),

    ("BAGBL", 0, """
.......#
.....###
.....##.
.....###
........
.....###
.......#
.#######
""", [BLACK] * 7 + [LYELL], [LYELL] * 7 + [STORE_BG]),

    ("BAGBR", 0, """
#.......
###.....
........
###.....
.##.....
###.....
#.......
#######.
""", [BLACK] * 7 + [LYELL], [LYELL] * 7 + [STORE_BG]),

    ("CASETL", 0, """
........
......##
.....#..
.....#..
########
########
##......
##....##
""", DRED, [STORE_BG] * 4 + [CASE_FILL] * 4),

    ("CASETR", 0, """
........
##......
..#.....
..#.....
########
########
......##
##....##
""", DRED, [STORE_BG] * 4 + [CASE_FILL] * 4),

    ("CASEBL", 0, """
##....##
##......
##......
########
########
########
.##.....
........
""", DRED, [CASE_FILL] * 6 + [STORE_BG] * 2),

    ("CASEBR", 0, """
##....##
......##
......##
########
########
########
.....##.
........
""", DRED, [CASE_FILL] * 6 + [STORE_BG] * 2),

    ("ROOFS", 0, """
########
########
........
........
........
........
........
........
""", LYELL, [DYELL] * 5 + [STORE_BG] * 3),

    # THE SAME ROOF WITH A BEAM CARRIED UP THROUGH IT. The green rows above
    # give the top shopping floor its air -- which is right for the lift shaft,
    # which stops under the roof, and wrong for a SUPPORT BEAM, which holds the
    # roof up and has to reach it. Grey all the way down, so the beam's own
    # grey runs into it without a seam. It is SLABP's opposite number: the
    # shop floors get a bar with a beam under it, the roof gets a deck with
    # one under it.
    ("ROOFSP", 0, """
########
########
........
........
........
........
........
........
""", LYELL, [DYELL] * 5 + [GRAY] * 3),

    # THE TALLEST BUILDINGS STOP A QUARTER OF A CHARACTER SHORT. Filling
    # the band outright ran them into the score line, so the sky above the
    # city was a hard edge rather than the top of a fade, and the gradient
    # had nowhere to begin. Two pixels of the HUD's own blue on top of the
    # row-0 cell is the whole change: the buildings read as ending, every
    # column now has some sky under the score line, and those two lines are
    # there to carry a cornice later if one is wanted.
    ("BLDGW0", 0, """
........
.##..##.
.##..##.
........
.##..##.
.##..##.
........
........
""", LYELL, SKYGRAD[0][:2] + [BLDG_BODY] * 6),

    ("BLDGW", 0, """
........
.##..##.
.##..##.
........
.##..##.
.##..##.
........
........
""", LYELL, BLDG_BODY),

    # A building TOP: sky above, wall below. The per-row background is what
    # makes a roofline possible in a single cell -- five rows of sky over
    # three of brick for a low block, two over six for a tall one.
    ("BLDGL", 0, """
........
........
........
........
........
........
.##..##.
........
""", LYELL, SKYGRAD[2][:5] + [BLDG_BODY] * 3),

    ("BLDGH", 0, """
........
........
........
.##..##.
.##..##.
........
.##..##.
........
""", LYELL, SKYGRAD[2][:2] + [BLDG_BODY] * 6),

    # THE HALF-HEIGHT TOP, which is the skyline's second-tallest step. The
    # city is drawn over three rows -- a solid row of wall, a middle row that
    # may be a full storey, and a top row -- and the top row holds either this
    # or a full BLDGW. So the tallest building on the horizon is three whole
    # characters, a full character above the flat roofline, and this is the
    # step just under it.
    #
    # ITS TOP ROW IS SOLID, and that is the whole point of not taking a plain
    # slice off the bottom of the wall. Rows 4-7 of BLDGW are window, window,
    # blank, blank -- so a straight slice cuts the roofline through a row of
    # LIT WINDOWS and the building reads as sawn off rather than finished, with
    # yellow spilling over its top edge. The windows move down one row instead:
    # solid, window, window, blank. BLDGL and BLDGH already do this; BLDGM was
    # added later and brought the fault back with it.
    ("BLDGM0", 0, """
........
........
........
........
........
.##..##.
.##..##.
........
""", LYELL, SKYGRAD[0][:4] + [BLDG_BODY] * 4),

    ("BLDGM1", 0, """
........
........
........
........
........
.##..##.
.##..##.
........
""", LYELL, SKYGRAD[1][:4] + [BLDG_BODY] * 4),


    ("ROOFBG", 0, """
........
........
........
........
........
........
........
........
""", WHITE, GRAY),


    # THE BOTTOM ROW OF THE DOORWAY CARRIES A STEP, and these are the three
    # door states again with it. The lift car's floor does not sit level with
    # the shop floor -- there is a lip, the way a real car stops a fraction
    # high -- so the bottom two pixels of the doorway are the FLOOR BAR's own
    # two colours, light over dark. The doors then open ABOVE the lip rather
    # than through it, and Kelly rises those two pixels as he boards, so he is
    # visibly standing ON something instead of sliding into a hole in the wall.
    #
    # Two pixels is the whole budget: three eats the doorway and one is
    # invisible next to a five-pixel floor bar. The colours are LYELL over
    # DYELL because that is exactly how SLAB lights its own top edge, so the
    # step reads as the same material as the floor it stands on.
    ("ECARS", 0, """
........
........
........
........
........
........
########
........
""", [WHITE] * 6 + [LYELL, LYELL], [CYAN] * 6 + [DYELL, DYELL]),


    # THE SILL IS PART OF THE BUILDING, NOT PART OF THE DOOR, so it is there
    # when the doors are SHUT as well. This is that case: a plain door panel
    # with the step along its bottom two pixels.
    #
    # It was left out on the reasoning that "a sill under a shut door would be
    # a ledge with nothing behind it" -- which sounds right and is wrong. A
    # real lift threshold is a plate set into the floor in front of the doors;
    # it belongs to the landing, not to the car, and you can see it whether the
    # car is there or not. Leaving it off made the doorway sit flush with the
    # wall on every floor the car was not on, so the elevator read as a painted
    # rectangle rather than as something you could walk into.
    #
    # Same two pixels and the same LYELL-over-DYELL as the floor bar's own top
    # edge (see ECARS), so the step is continuous across all four columns of
    # the frame in every door state.
    ("EDOORS", 0, """
........
........
........
........
........
........
########
........
""", [WHITE] * 6 + [LYELL, LYELL], [GRAY] * 6 + [DYELL, DYELL]),

    # THE HEADER ROW, HALF LINTEL AND HALF DOORWAY. The opening used to start
    # at band row 1, so it was 24 px in a 32 px band and Kelly -- 24 px on a
    # 2 px step -- stood with his hat in the lintel. Giving row 0's bottom half
    # to the door makes the opening 28 px and leaves 4 px of lintel above it,
    # which is enough to still read as a frame.
    #
    # One per door state, like the stepped row at the other end: sharing a
    # single header would blink the top of the opening shut for the two frames
    # the doors are moving.

    ("ECART", 0, """
........
........
........
........
........
........
........
........
""", WHITE, [GRAY] * 4 + [WHITE] + [CYAN] * 3),

    # THE JAMBS LIVE IN THE WALL, NOT IN THE DOORWAY -- and this is the second
    # time they have moved. They began as whole columns of their own, which put
    # eight pixels of jamb around thirty-two of opening: a heavier frame than
    # the thing it framed. The fix was to move them INSIDE the doorway's own end
    # columns, four pixels of jamb beside four of door, which narrowed the box
    # from 40 px to 32 -- and narrowed the OPENING from 32 to 24 with it. That
    # second number is the one that mattered: the lift is what the player is
    # trying to get into, and a quarter of it had been spent on its own frame.
    #
    # They are back out in the wall, but as FOUR pixels rather than eight. The
    # column either side of the doorway is ordinary wall (see t_elev), so its
    # inner half can carry the post and its outer half stays shop floor -- two
    # colours in one character, which is all this VDP allows and exactly enough.
    # The box is 40 px again and the opening is the full 32, a third wider than
    # before, and it costs two characters where the inboard version cost six:
    # the jamb is now the same picture on every row and in every door state, so
    # it needs no header twin, no sill twin and no left/right pair per state.
    #
    # AND IT IS STATIC. Being part of the wall rather than part of the car, it
    # is drawn once by the template and never touched again -- car_cell lost
    # both of its column special-cases with it. The frame no longer appears
    # only when the doors open, which is what a door frame should do anyway.
    ("EJAMBL", 0, """
....####
....####
....####
....####
....####
....####
....####
....####
""", GRAY, STORE_BG),

    ("EJAMBR", 0, """
####....
####....
####....
####....
####....
####....
####....
####....
""", GRAY, STORE_BG),

    # ON THE FLOOR'S OWN GREEN, not a darker one. The mortar between the
    # bricks is the BACKGROUND, and it was dark green while the air on every
    # shopping floor is medium -- so the end wall read as a dark green panel
    # set into the shop rather than as brickwork closing it off, and it did so
    # at both ends of the building.
    ("ENDWALL", 0, """
##.#####
##.#####
........
#####.##
#####.##
........
##.#####
##.#####
""", GRAY, STORE_BG),

    # THE STRIP EITHER SIDE OF THE SCANNER. The canvas is 16 chars wide and
    # centred, so eight columns at each end of rows 21-23 are not part of it.
    # They held the SPACE character, whose colour is black on CYAN -- the
    # HUD's sky, on row 0, where it belongs -- so the radar sat in a cyan
    # strip with margins that stopped at its own edges, and the gap above and
    # below it read as a border round a panel rather than as space. The 2600
    # puts its scanner in a grey band the width of the screen, so this is
    # grey. The font's colour cannot be repurposed for these rows: the title
    # screen prints at rows 16, 19 and 21, and recolouring the bottom third
    # of the font would take that text with it. One blank character is
    # cheaper than the alternative and cannot affect anything else.
    ("SCANBK", 0, """
........
........
........
........
........
........
........
........
""", GRAY, GRAY),

    ("SLABP", 0, """
########
........
........
........
........
........
........
........
""", LYELL, [DYELL, DYELL, DYELL, DYELL, DYELL, GRAY, GRAY, GRAY]),

    # FOUR MARQUEE BULBS, ONE PER PHASE OF THE CHASE.
    #
    # One lamp per cell, with a pixel of dark blue all round it so a run reads
    # as separate bulbs rather than a stripe. White on the HUD's own dark blue,
    # which is what the title screen is cleared to, so the frame sits on the
    # field with no panel behind it and no second background colour anywhere --
    # the TMS9918 gives one foreground and one background per character ROW and
    # this uses one pair for the whole cell.
    #
    # WHY FOUR IDENTICAL-LOOKING CHARACTERS. The marquee's rhythm is three lit
    # and one dark, repeating, so every cell of the frame belongs to a phase
    # 0..3 by its position round the perimeter. Give each phase its own
    # CHARACTER CODE and the chase costs no name-table writes at all: rotating
    # which code is blank moves the dark cell all the way round the sign, and
    # that is two DEFINE CHARs per step rather than ninety-two pokes.
    #
    # So three of these ship lit and BULB3 ships blank -- the static frame --
    # and title_wait redefines two of them per step. The COLOURS never change;
    # a blank pattern in white-on-dark-blue is simply a dark cell.
    # LIGHT YELLOW, NOT WHITE -- the same ink as the title's letters beside
    # them, and the same gold the NES gives them. A marquee of white lamps
    # around yellow words read as two signs rather than one.
    ("BULB0", 0, BULB_LIT, LYELL, HUD_BG),
    ("BULB1", 0, BULB_LIT, LYELL, HUD_BG),
    ("BULB2", 0, BULB_LIT, LYELL, HUD_BG),
    ("BULB3", 0, BULB_OFF, LYELL, HUD_BG),

]

# The scanner canvas: 48 characters (16 cols x 3 rows) that start blank and are
# drawn into by VPOKEing the PATTERN table directly, so a moving dot costs two
# writes and no name-table traffic at all.

# THE FLIGHT CELLS ARE SPLICED IN AND THE WHOLE TABLE IS RENUMBERED, so no
# character code is ever written down by hand. Hard-coded codes are how the
# second collectible ended up drawing an EXIT DOOR: a renumbering somewhere
# else moved the table underneath a literal 113 that nobody thought to check.
# genstore.py imports CODES from here rather than keeping its own copy.
# ONLY THE CELLS THAT ACTUALLY MOVE ARE RE-DEFINED, AND THAT IS MEASURED, NOT
# ASSUMED. The animated block used to be "everything except the head cap" --
# eighteen cells, of which SIX move. The balustrade, the frame and the foot are
# byte-identical in all four phases, so three quarters of the phase tables said
# nothing at all, at 32 bytes a cell.
#
# The same mistake in the other direction is what froze the top of the flight:
# the row that crosses the floor above is drawn with the COMPOSITE characters
# (same pattern, floor colours -- see BAR_BG below), and those are separate
# character codes. They were never in the animated block, so the top two steps
# of every staircase stood still while the rest climbed. Whether a cell moves
# is a property of its PATTERN, so the composites move exactly when their plain
# twins do, and they belong in the block for the same reason.
def _movers(phases):
    """Indices whose pattern differs between phases -- the steps, and only them."""
    return [i for i in range(len(phases[0]))
            if any(phases[p][i] != phases[0][i] for p in range(1, PHASES))]


_W_MOVE = _movers(ESC_W_PHASES)
_E_MOVE = _movers(ESC_E_PHASES)


def _used(grid):
    return sorted({c for r in grid for c in r if c is not None})


# THE CELLS THAT CROSS A FLOOR GET A SECOND, COMPOSITE COPY: same pattern, but
# coloured line-for-line as the floor is, with black for the flight. Grid row 1
# is the row that lands on the bar; grid row 0 is the head cap's own row.
#
# The floor bar (see SLAB) is one light row, four olive, three green. Drawn
# with those as the BACKGROUND and black as the foreground, a character shows
# the bar wherever the flight is not -- so the floor runs across underneath the
# staircase instead of being punched through by it.
BAR_BG = [LYELL] + [DYELL] * 4 + [STORE_BG] * 3

# THE ROOF'S DECK IS A FLOOR BAR, and now looks like one. It has been white
# over grey, and briefly black over grey, and both read as a different KIND of
# thing from the three bars below it -- which it is not: it is the floor the
# player runs along at the top of the building. It is the same light-yellow
# highlight over olive over the green air of the floor below, and it uses the
# extra height it has to give the highlight TWO rows rather than one.
#
# The air above it is still the skyline, not green, so composites for the
# flight that climbs into this band need this list rather than BAR_BG. Only the
# WEST flight climbs to the roof (floor 3's escalator is at the west end), so
# only it needs them.
DECK_BG = [LYELL] * 2 + [DYELL] * 3 + [STORE_BG] * 3   # roof row 4, and
                                           # the three green rows it owes
                                           # the floor below (see ROOFS)
ROOFAIR_BG = [BLDG_BODY] * 8                    # roof row 3: the skyline's own
                                           # brick, so the flight does not
                                           # cut a grey hole in the city

# (name, cell index, that direction's phases, that direction's movers, bg)
_PLAIN = [("ESCW%d" % i, i, ESC_W_PHASES, _W_MOVE, STORE_BG) for i in _used(ESC_W_GRID)] \
       + [("ESCE%d" % i, i, ESC_E_PHASES, _E_MOVE, STORE_BG) for i in _used(ESC_E_GRID)]

_COMP = []
for _w, _grid, _phs, _mv in (("ESCW", ESC_W_GRID, ESC_W_PHASES, _W_MOVE),
                             ("ESCE", ESC_E_GRID, ESC_E_PHASES, _E_MOVE)):
    for _i in sorted({c for c in _grid[1] if c is not None}):
        _COMP.append(("%sB%d" % (_w, _i), _i, _phs, _mv, BAR_BG))
for _i in sorted({c for c in ESC_W_GRID[0] if c is not None}):
    _COMP.append(("ESCWR%d" % _i, _i, ESC_W_PHASES, _W_MOVE, ROOFAIR_BG))
# THE DECK CROSSING RE-USES THE BAR CHARACTERS, coloured differently PER
# SCREEN THIRD. The two composites are pixel-identical -- same flight pattern,
# different surface behind it -- and the surfaces are never in the same third:
# the roof deck a flight crosses is row 5 and the shop floor is row 15 or 10.
# The TMS9918 colours each third from its own table, so one character can be
# the deck up top and the floor bar lower down.
#
# THAT IS A FRAME-RATE FIX. The west screen carries TWO flights -- floor 1's
# into a shop floor and floor 3's into the roof -- so it needed both composite
# sets and rewrote NINE characters a pass where the east screen rewrote six.
# `define_char` is LDIRVM3, the triple copy, so that was 216 bytes against 144,
# and the west screen measured 20 passes/second against the east's 24-26.
# Sharing the characters brings it to six either side.
#
# `esc_deck` below is the third-0 colour override, applied once at setup.
ESC_DECK = sorted({c for c in ESC_W_GRID[1] if c is not None})

# MOVERS FIRST, AND WEST BEFORE EAST. One DEFINE CHAR per phase covers exactly
# the movers and everything static sits past the end of the range -- but only
# ONE DIRECTION is ever on screen (screen 0 carries a west flight, screen 7 an
# east one), so grouping them by direction lets esc_tick rewrite just that half.
#
# THAT IS A FRAME-RATE FIX, NOT A TIDY-UP. Rewriting all fifteen cells every
# pass is 120 bytes of pattern table, which is the only per-pass work unique to
# those two screens -- and they were the two screens that visibly ran slow, with
# the legs and the footsteps dragging because their counters were per-pass.
# West needs nine cells and east six, so the write drops to 72 or 48 bytes.
def _isw(e):
    return e[0].startswith("ESCW")


ESC_ANIM = ([e for e in _PLAIN + _COMP if e[1] in e[3] and _isw(e)]
            + [e for e in _PLAIN + _COMP if e[1] in e[3] and not _isw(e)])
ESC_ANIM_W = len([e for e in ESC_ANIM if _isw(e)])
ESC_STATIC = [e for e in _PLAIN + _COMP if e[1] not in e[3]]
ESC_ANIM_N = len(ESC_ANIM)
ESC_ANIM_E = ESC_ANIM_N - ESC_ANIM_W

_SPLICED = []
for _e in CHARS_BASE:
    if _e[0] == "PARAP":          # the flight cells go in here
        for _n, _i, _phs, _mv, _bg in ESC_ANIM + ESC_STATIC:
            # BLACK, as the ColecoVision draws it -- a black staircase
            # under a black handrail, with the surface behind showing
            # through: green for the store, the floor bar where it
            # crosses one, grey and white on the roof.
            _SPLICED.append((_n, 0, _phs[0][_i], BLACK, _bg))
    _SPLICED.append(_e)


# IDENTICAL CHARACTERS SHARE ONE CODE. Several of these were the same 8x8 twice
# over -- the top and bottom halves of a counter are both a solid block, and the
# lift shaft, its doorway and the grey roof backdrop are all a blank cell on
# grey. At 16 bytes each (pattern plus its eight colour bytes) in a ROM with a
# few hundred bytes spare, that is worth collecting automatically rather than
# noticing by eye: merging on (pattern, foreground, background) keeps working
# as the art changes, and it costs nothing at run time because a name that
# resolves to a shared code draws exactly the same cell.
CHARS, CODES = [], {}
_seen = {}
for _n, _c, _a, _f, _b in _SPLICED:
    # fg/bg may each be a single colour or a list of eight, so both are
    # normalised before being used as a dictionary key.
    _key = (tuple(char_bytes(_a)),
            tuple(_f) if isinstance(_f, (list, tuple)) else _f,
            tuple(_b) if isinstance(_b, (list, tuple)) else _b)
    # ANIMATED CELLS NEVER SHARE A CODE. Two flight cells can look identical
    # while the steps are at rest and differ the moment they move, so merging
    # them on their phase-0 picture would make one of them draw the other's
    # animation. Cheaper to spend three characters than to reason about it.
    #
    # THE MARQUEE BULBS ARE THE SAME CASE and caught it immediately: BULB0,
    # BULB1 and BULB2 ship with the SAME lit picture and differ only once the
    # chase starts rotating which of the four is dark. Merged, all three
    # resolved to one code, three quarters of the sign would have blinked
    # together, and the chase would have been a flash.
    if _n.startswith("ESCW") or _n.startswith("ESCE") or _n.startswith("BULB"):
        _key = (_n,) + _key
    if _key not in _seen:
        _seen[_key] = 96 + len(CHARS)
        CHARS.append((_n, _seen[_key], _a, _f, _b))
    CODES[_n] = _seen[_key]

# THE MOVING CELLS MUST STAY CONTIGUOUS, AND START THE RUN -- one DEFINE CHAR
# per phase rewrites exactly them, so a gap would animate a bystander and a
# stray would freeze a step. Checked, not assumed: the dedup above runs between
# here and the ordering, and it is the sort of thing that goes wrong quietly.
ESC_FIRST = CODES[ESC_ANIM[0][0]]
ESC_ANIM_CODES = [CODES[_n] for _n, _i, _p, _m, _b in ESC_ANIM]
if ESC_ANIM_CODES != list(range(ESC_FIRST, ESC_FIRST + ESC_ANIM_N)):
    raise SystemExit("moving flight cells are not contiguous: %r"
                     % ESC_ANIM_CODES)
_ESC_ALL = [CODES[_n] for _n, _i, _p, _m, _b in ESC_ANIM + ESC_STATIC]
ESC_N = len(_ESC_ALL)
if sorted(_ESC_ALL) != list(range(ESC_FIRST, ESC_FIRST + ESC_N)):
    raise SystemExit("flight cells are not contiguous: %r" % sorted(_ESC_ALL))

# AND EVERY CELL WHOSE PATTERN CHANGES MUST BE INSIDE THAT RUN. This is the
# check that would have caught the frozen top steps: the composites that cross
# the floor move exactly when their plain twins do, and being outside the run
# is not visible anywhere in the source -- it just leaves part of the staircase
# standing still.
_frozen = [_n for _n, _i, _p, _m, _b in ESC_STATIC if _i in _m]
if _frozen:
    raise SystemExit("these cells MOVE but sit outside the animated run, so "
                     "they would be drawn frozen: %r" % _frozen)

# The scanner canvas sits ABOVE the store characters. It was at 144 and the
# store table grew past it, which would have had the two silently overwriting
# each other's patterns -- so the overlap is now checked, below, rather than
# left to be noticed on screen.
SCAN_FIRST, SCAN_N = 208, 48

# The first pixel row of the instrument inside its 24-row canvas -- the top
# margin. Four levels of four rows is 16, so the same number is left at the
# bottom. KEYSTONE.bas's scan_base adds this to (3-fl)*4; the two have to
# agree, so checkscan.py compares them.
SCAN_TOP = 4

if 96 + len(CHARS) > SCAN_FIRST:
    raise SystemExit(
        "store characters reach %d and the scanner canvas starts at %d -- "
        "they would overwrite each other. Move SCAN_FIRST up (and the "
        "matching bases in KEYSTONE.bas: DEFINE COLOR, scan_canvas, scan_pat, "
        "scan_addr, scan_wipe, scan_colour)."
        % (96 + len(CHARS) - 1, SCAN_FIRST))



def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(here, "..", "src", "art.bas")

    with open(out, "w") as fh:
        fh.write("""\t' Keystone Kapers art -- GENERATED by assets/genart.py. Do not edit; regenerate.
\t'
\t' EVERY SPRITE IS 16x16: sprite size and magnification are GLOBAL on the
\t' TMS9918, so small objects are drawn small INSIDE a 16x16 box rather than
\t' being small sprites.
\t'
\t' EVERY 8-PX OBJECT SITS IN ROWS 8-15 OF ITS BOX, ducked Kelly included, so
\t' one rule places them all: bottom edge = y + 16, and a thing resting on the
\t' floor is at y = FLOORY - 16.
\t'
\t' Sprite bytes are QUADRANT-ORDERED: 16 rows of the left half, then 16 of
\t' the right. Every block is an EVEN number of bytes -- an odd DATA BYTE run
\t' silently misaligns every word table after it (CLAUDE.md 3A).
""")

        total = 0
        pat = 0
        for label, arts, comment in SPRITES:
            data = []
            for _name, a in arts:
                data += sprite_bytes(a)
            emit(fh, label, data, comment)
            total += len(data)
            pat += 4 * len(arts)

        # NOT COUNTED IN `pat`. These have no slot -- they are copied over a
        # borrowed one at runtime. See the note over SPRITES_SWAP.
        fh.write("\n\t' ---------------------------- borrowed at runtime, "
                 "no slot of their own\n")
        for label, arts, comment in SPRITES_SWAP:
            data = []
            for a in arts:
                data += sprite_bytes(a)
            emit(fh, label, data, comment)

        # ------------------------------------------------------------- chars
        fh.write("\n\t' ------------------------------------------------ store characters\n")
        fh.write("\t' Codes 96-115. Loaded as ONE contiguous run, so the order here is\n")
        fh.write("\t' the order of the codes -- a gap would shift every char after it.\n")
        codes = [c for _, c, _, _, _ in CHARS]
        if codes != list(range(96, 96 + len(CHARS))):
            raise SystemExit("store chars must be contiguous from 96: %r" % codes)

        pdata = []
        cdata = []
        for name, code, art, fg, bg in CHARS:
            pdata += char_bytes(art)
            cdata += colour_block(name, fg, bg)
        # THE NES READS 128 OF THESE 1,424 BYTES, so it gets only those. Its
        # store art is store_nes_chr (gennescolor.py); from these tables it
        # needs just the four marquee lamps' patterns, as shipped (setup_rest),
        # and the escalator characters' colours (esc_tick). NES PRG is full,
        # so the rest is freed for music. The #else copy is exactly what every
        # target had before, which keeps the TI and ColecoVision binaries
        # unchanged. Both slices are derived from the codes, not typed.
        lamp0 = (CODES["BULB0"] - 96) * 8
        esc0 = (ESC_FIRST - 96) * 8
        escn = (ESC_ANIM_W + ESC_ANIM_E) * 8
        fh.write("\n#if NES\n")
        emit(fh, "lamp_nes_pat", pdata[lamp0:lamp0 + 32],
             "store_pat's four lamps, CH_BULB0.., for the NES")
        emit(fh, "nes_esc_col", cdata[esc0:esc0 + escn],
             "store_col's %d escalator characters from %d, for the NES"
             % (ESC_ANIM_W + ESC_ANIM_E, ESC_FIRST))
        fh.write("#else\n")
        emit(fh, "store_pat", pdata, "%d chars, 8 bytes each" % len(CHARS))
        emit(fh, "store_col", cdata, "EIGHT colour bytes per char, not one")
        fh.write("#endif\n")

        # THE MARQUEE'S TWO STATES, for the title's chase. Named blocks rather
        # than offsets into store_pat, because DEFINE CHAR takes a label.
        emit(fh, "bulb_lit", char_bytes(BULB_LIT), "a lit marquee lamp")
        emit(fh, "bulb_off", char_bytes(BULB_OFF), "and a dark one")

        # Four phases x four characters x 8 bytes = 128 bytes, and it animates
        # every escalator on the screen at once. Steps travel UP the flight,
        # which is the direction the thing actually carries people.
        art = {n: a for n, _c, a, _f, _b in CHARS}
        # Both directions, in code order, so one DEFINE CHAR covers the lot.
        # The shift runs NEGATIVE so the steps climb: a west flight carries you
        # up to the left, and mirroring turns that into up-to-the-right for an
        # east one. Four phases of two pixels covers the 8 px period.
        for p in range(PHASES):
            for tag, sel, base, n in (
                    ("w", ESC_ANIM[:ESC_ANIM_W], ESC_FIRST, ESC_ANIM_W),
                    ("e", ESC_ANIM[ESC_ANIM_W:],
                     ESC_FIRST + ESC_ANIM_W, ESC_ANIM_E)):
                blk = []
                for _n, i, phs, _mv, _bg in sel:
                    blk += phs[p][i]
                emit(fh, "esc_ph%s%d" % (tag, p), blk,
                     "chars %d-%d, phase %d -- DEFINE CHAR %d,%d,esc_ph%s%d"
                     % (base, base + n - 1, p, base, n, tag, p))
                total += len(blk)
        total += len(pdata) + len(cdata)

        # ---------------------------------------------------- scanner canvas
        fh.write("\n\t' -------------------------------------------------- scanner canvas\n")
        fh.write("\t' Chars %d-%d: 16 cols x 3 rows over screen rows 21-23. Blank to start;\n"
                 "\t' dots are plotted by VPOKEing the PATTERN table (rows 21-23 sit in the\n"
                 "\t' third screen third, so every scanner pattern is at base 4096).\n"
                 % (SCAN_FIRST, SCAN_FIRST + SCAN_N - 1))
        fh.write("\n\t' --------------------------------------------------- font colours\n")
        fh.write("\t' Chars 32-90, EIGHT bytes each. Without this the font keeps whatever\n"
                 "\t' CVBasic left in the colour table, which on a green store made the HUD\n"
                 "\t' unreadable.\n")


        # THE SCANNER IS COLOURED BY PIXEL ROW, WHICH IS THE ONLY REASON IT CAN
        # SHOW FOUR DIFFERENT THINGS AT ONCE. It was white-on-black throughout,
        # so the floor lines, the escalators, the elevator and the two actors
        # were all the same white -- the instrument you navigate by when Harry
        # is off-screen, drawn in one colour, with the player indistinguishable
        # from the furniture.
        #
        # This mode colours each 8x1 scan line separately, and DESIGN.md 6
        # already assigns every pixel row of a level band a fixed job. So the
        # role of a row is known at BUILD time and each one gets its own
        # colour, with no cost at all at run time:
        #
        #   band row 0    escalator head, elevator car   GREY
        #   band row 1    Kelly -- and the escalator FOOT, which the manual
        #                 draws black anyway, so the slash spans both rows
        #   band row 2    Harry                          WHITE
        #   band row 3    the floor line                 YELLOW
        #
        # FOUR PIXELS A LEVEL, AND FOUR IS THE FLOOR. The Kop, the crook, the
        # furniture and the floor lines are four different colours and a
        # colour costs a whole pixel row in this mode, so none of them can
        # share one. It was six, with the escalator taking two rows and one
        # row left clear, and at six the instrument filled all 24 rows of its
        # canvas edge to edge -- touching the shop floor above and the bottom
        # of the screen below. Sixteen pixel rows of content leaves EIGHT
        # empty, and they are split evenly: MARGIN rows above and below.
        #
        # The canvas is 3 char rows of 16, so char ci sits in row ci//16 and
        # its scan line `line` is global pixel row ci//16*8 + line.
        # Three distinct eight-byte blocks, expanded across sixteen columns
        # by this generator. Store the 384-byte result in setup bank 2 so a
        # DEFINE COLOR replaces the game's fixed-area expansion loop.
        # THE MARGIN IS GREY, NOT GREEN, and that is the whole point of it.
        # A margin inked the same as the scanner's own dark-green ground is
        # padding INSIDE the box: the box still runs from the shop floor to
        # the bottom of the screen and still touches both. And the scanner's
        # ground is now EXACTLY the store's (both STORE_BG), so the box does
        # not read as a separate thing at all -- it reads as more
        # THIS IS ONLY THE BASE. Every row of a level's three-pixel band is
        # grey here, and the two actors are recoloured a character at a time as
        # they move (scan_set / scan_clr in the source).
        #
        # WHY IT HAS TO WORK THAT WAY: a colour byte covers one 8x1 scan line
        # of one CHARACTER, so a whole pixel row of the canvas can only be one
        # colour -- which is why the Kop and the crook used to get a row each
        # and stood one pixel high. Filling the band means both want all three
        # rows, and they can have them because they are almost never in the
        # same character: eight pixels of this canvas is half a screen of the
        # store. So the row's colour is set from whoever is standing in that
        # character. When they ARE in one, the later writer wins and they merge
        # -- which is the honest picture anyway, since at that range the Kop is
        # on top of him.
        #
        # Grey is what the 2600 has: measured off the reference video,
        # its scanner is a green box inset in a GREY band the width of the
        # screen, with a few pixels of grey above and below it. (This was
        # briefly black, which reads fine but is not the original.)
        scol = []
        for crow in range(3):
            for line in range(8):
                row = crow * 8 + line
                if row < SCAN_TOP or row >= SCAN_TOP + 16:
                    fg = bg = GRAY
                else:
                    fg = (GRAY, GRAY, GRAY, LYELL)[(row - SCAN_TOP) % 4]
                    bg = DGREEN
                scol.append((fg << 4) | bg)
        # Expand each character row sixteen times. DEFINE COLOR uploads the
        # complete 48-character canvas to all three TMS screen thirds.
        # Separate output: setup bank 2 has space; runtime bank 1 is tight.
        expanded = [v for crow in range(3) for _ in range(16)
                    for v in scol[crow * 8:crow * 8 + 8]]
        with open(os.path.join(here, "..", "src", "scancol.bas"), "w") as scan:
            scan.write("\t' GENERATED by assets/genart.py; setup-bank radar colours.\n")
            emit(scan, "scan_cols", expanded, "48 chars, eight colour bytes each")

        # THE ROOF CROSSING'S COLOURS, for screen third 0 only. See the note
        # over ESC_DECK: the deck and the floor bar share their characters and
        # are told apart by which third they are in.
        emit(fh, "esc_deck", _deck_table(),
             "%d x (char, 8 colour bytes) -- write into the THIRD-0 colour "
             "table at 8192 + char*8, once, at setup" % len(ESC_DECK))
        total += len(_deck_table())

        fh.write("\n\t' code map, for the source to reference:\n")
        for name, code, art, fg, bg in CHARS:
            fh.write("\t'   %-3d %s\n" % (code, name))

    print("wrote %s -- %d sprite patterns, %d chars, %d bytes"
          % (os.path.normpath(out), pat // 4, len(CHARS), total))


if __name__ == "__main__":
    main()
