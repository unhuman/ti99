	' ==========================================================================
	' KEYSTONE KAPERS -- CVBasic, dual target TI-99/4A + ColecoVision.
	'
	' Garry Kitchen's 1983 Activision game. See DESIGN.md; 0 records the
	' research and the four places the sources disagree.
	'
	' Fifty seconds to run Harry Hooligan down inside a department store eight
	' screens wide and four levels tall, before he reaches the roof.
	'
	' THE THREE DECISIONS THIS FILE IS BUILT ON, all from DESIGN.md:
	'
	'   * THE VIEW FLIPS, IT DOES NOT SCROLL. Eight discrete screens; crossing
	'     an edge blits the next one. The per-frame budget never pays for the
	'     store at all -- RallyX repaints 576 chars every camera cell and had
	'     to have all its movement rewritten to survive that.
	'   * A SCREEN IS EXACTLY 256 PX, so an actor's x within its screen is one
	'     unsigned byte. No 16-bit world coordinate exists in this program.
	'   * ZERO PER-FRAME VDP READS. An actor's floor is an index into flry(),
	'     never a question asked of the screen, so the Ms. Pac-Man trap
	'     (actors x per-actor search) is absent by construction.
	'
	' The rules that shaped the code, all from CLAUDE.md 3A, because every one
	' of them fails SILENTLY:
	'
	'   * A plain variable is 8-BIT and a CONST over 255 TRUNCATES. Every
	'     name-table offset past row 7 is a #var or a bare literal.
	'   * Every #var comparison is UNSIGNED.
	'   * `<cmp> AND <cmp>` is miscompiled by the 9900 backend. Nested IFs.
	'   * A sprite at y=208 TERMINATES the sprite list. Hidden sprites go 209.
	'   * A GOSUB left by GOTO never pops. Death, catch and escape are STATES
	'     set in a routine and acted on at the top of the main loop.
	'   * MPY clobbers r0. Nothing here multiplies into an index -- the tables
	'     tsrc()/bdst()/lv8() exist precisely so that no multiply is needed on
	'     a path that reads the result back.
	' ==========================================================================

	' ---------------------------------------------------------------- BANKING
	' THE ART AND THE STORE MAP LIVE IN ROM BANK 1 ON THE TI. The fixed area
	' is 24,336 bytes -- three 8,112-byte loader pages -- and unbanked this
	' program filled 24,304 of them, so there was no room left for anything at
	' all. `linkticart` does not warn when you exceed it; it silently discards
	' the top of the image, and what goes missing is whatever sits nearest the
	' end, usually a DATA block rather than code. Nothing errors.
	'
	' WHAT IS SAFE TO BANK. Everything moved here is read at SETUP (the
	' DEFINE CHAR / DEFINE SPRITE calls) or on a screen crossing (the template
	' blit and the escalator's phase tables) -- and, because there is exactly
	' ONE data bank and it is selected ONCE at startup and never switched, it
	' stays mapped for the life of the program. The rule in CLAUDE.md 3A is
	' about SWITCHING inside a frame or under the vblank ISR; with a single
	' permanently-selected bank there is no switch to miss. A missed
	' BANK SELECT would return bytes from the wrong page with no error at
	' build or run time, which is why there is only one and it is set before
	' anything reads from it.
	'
	' BANK ROM 128 sizes ColecoVision's Megacart mapper, NOT the TI cart --
	' that comes from how many bank files the assembler emits -- and it is
	' one of only four values the compiler accepts (128/256/512/1024).
	' The whole thing is gated on TI994A: the Coleco build is Z80 and roughly
	' half the size, so it neither needs banking nor wants to become a
	' Megacart image.
	#if TI994A
	BANK ROM 128
	#endif
	#if NES
	' 240 ON THE NES, AND THIS WAS THE FLICKER. There is no sprite-list
	' terminator on that machine -- y is simply a row -- so 209 is a VISIBLE
	' one, and every "hidden" sprite was being drawn in a heap near the bottom
	' of the screen with pattern 0, which is Kelly's hat. Two dozen of them on
	' the same scanlines swamped the eight-per-scanline budget and took the
	' real actors down with them. $F0 is what the prologue's own
	' clear_sprites uses.
	CONST SPRHID = 240
	#else
	CONST SPRHID = 209		' NOT 208 -- 208 terminates the sprite list
	#endif

	' ------------------------------------------------------------- geometry
	' A band is 5 rows: 4 rows of air (32 px) over one floor slab. Standing
	' Kelly is 16 px, so headroom is 16 px and the jump apex is 14 -- two
	' short of the ceiling, because an arc that bonks is silently truncated.
	' 4 px/frame = 240 px/s. At 2 it was not merely sluggish, it was
	' ARITHMETICALLY TOO SLOW: the climb is three traverses = 6,144 px, which
	' at 2 px/frame is 51 seconds of pure running against a 50-second clock,
	' before a single obstacle, escalator ride or catch. At 3 it is 34 s --
	' and 34 s was still wrong, for a reason a per-actor speed check cannot
	' see: HARRY'S CLIMB IS ALSO 34 s (DESIGN.md 4a). Kelly being 1.5x faster
	' bought nothing, because Harry's route is two thirds the length of
	' Kelly's -- he spawns beside floor 2's escalator and effectively skips a
	' traverse. A chase resolves on PATH / SPEED, not on speed, and the two
	' quotients were equal, so pursuit on foot could never close. At 4 the
	' climb is 25 s against Harry's 45, and the elevator buys back more.
	CONST WALKSP = 4		' px per PASS -- the old unit, kept only for
					' the checkers' arithmetic and the comments
					' that quote it. Nothing moves by it now.
	' SIXTY-FOURTHS OF A PIXEL PER FRAME, which is what he actually walks by.
	'
	' HIS OLD BEST-CASE SPEED, MADE CONSTANT -- not his old average. WALKSP was
	' 4 px per loop PASS, so what he actually did depended on the screen: 104 px/s
	' on a light one at 26 passes/s, 80 px/s on the lift and escalator screens at
	' 20. Matching the MEASURED AVERAGE of 23.8 passes/s gave 95.6 px/s (102/64),
	' which is the same average and an 8% loss on exactly the screens a chase
	' spends most of its time crossing -- the crook was already per-frame and did
	' not change, so the ratio that decides the chase quietly dropped. Played, it
	' read as only just catching him on the last screen.
	'
	' 111/64 is 104.1 px/s: his best case, everywhere. He is now at least as fast
	' as he ever was on any screen rather than faster on some and slower on
	' others, and the chase margin goes from 10.6 s to 17.3 s.
	CONST KWALK64 = 111
	' The bounce phase, in sixty-fourths of a phase per frame. 32 phases at
	' 25/64 per frame is 1.37 s an arc, against the 1.35 s one phase per pass
	' gives at 23.8 passes a second.
	CONST BOUNCE64 = 25
	CONST XWALL = 232		' furthest left edge at the store's east wall
	' AND THE ROOF HAS NO EAST WALL, so the crook runs two characters further.
	' Floors 1-3 end in an ENDWALL character at column 31 and XWALL stops an
	' actor just short of it. The roof does not have one -- its east end is the
	' edge of the BUILDING, the skyline carries on to the screen edge, and the
	' round ends with him going over it.
	'
	' 252 IS FOUR PIXELS SHORT OF THE LAST COLUMN, and that is the point: his
	' sprite is 16 px wide, so at 240 he stands flush against the edge FULLY
	' VISIBLE and then simply stops existing -- `do_escape` runs `hide_all` on
	' the same pass. At 252 twelve of those sixteen pixels are already clipped
	' off the screen when he goes, so he reads as having walked off the roof
	' rather than having been deleted from it. The arrival test allows 6 px of
	' slack, so the last frame he is drawn on shows between one and four
	' columns of him.
	'
	' 255 is the true ceiling and buys three more pixels; 252 keeps a little
	' headroom for an off-by-one in whatever edits this next.
	'
	' This is only reachable because the EXIT DOOR that stood at columns 28-30
	' was removed (genstore.py, the roof's east template). Six cells of white
	' box on dark blue, reading on screen as purple dots -- it was asked about
	' as a graphical fault, it says he leaves through a doorway rather than off
	' a roof, and it was exactly where he used to stop.
	CONST XROOF = 252
	CONST XWALW = 8			' nearest left edge at the west wall
	CONST STANDH = 24		' Kelly standing -- TWO SPRITES tall
	CONST JUMPTUCK = 2		' run-2 jump pose ends two rows above run-1 feet
	' KELLY DUCKED. It was 8 px, which is not a crouch -- it is a squash, with
	' no room to draw a figure bending in a DIRECTION. 11 px is, and the
	' biplane is raised to match (obh below, and the hitbox in coll_obst):
	' with the plane at 16..22 an 11 px crouch passes five pixels under it and
	' a 24 px standing Kop does not. The apex is 14, so a jump still cannot
	' clear it either -- the plane stays the one obstacle that must be ducked.
	'
	' AND 11 IS THE CEILING, not a preference. Duckable means the obstacle
	' clears the crouch, jumpable means it clears under the apex; raising the
	' crouch raises the duckable floor, so past 11 a band of beach-ball
	' heights is neither. A sweep of every crouch height against every ball
	' hitbox puts the limit at 11, and shrinking the ball does not move it --
	' the apex is what binds. assets/checkball.py fails the build on it.
	CONST DUCKH = 11		' Kelly ducked -- what he COLLIDES as
	' AND WHAT HE IS DRAWN AS, WHICH IS NOT THE SAME NUMBER YET.
	'
	' The crouch was redrawn with the head and hat at FULL SIZE on top of a
	' squatting body, which is what the reference does -- and the standing head
	' alone is 11 px, the whole of DUCKH. The figure is 16.
	'
	' These two must converge and today they do not, so a ball between 11 and
	' 16 px passes through his hat without hitting him. That is a visible lie
	' and it is deliberate for now: with one constant the crouch would instead
	' be drawn with its feet five pixels THROUGH the floor, which cannot be
	' reviewed at all. Closing it needs the jump apex and the ball hitbox to
	' move (see DUCKH above and assets/checkball.py), which is a decision about
	' how the game plays rather than how it looks.
	CONST DUCKDRAW = 17
	CONST CATCHR = 12
	' HOW CLOSE VERTICALLY A CATCH NEEDS. A floor is a whole storey apart, so
	' anything under a character row means they are genuinely level; a rider
	' eight pixels up a flight is already clear of a Kop standing beside it.
	CONST CATCHV = 8		' catch / hit radius, centre to centre

	' Kelly states
	CONST ST_RUN = 0
	CONST ST_JUMP = 1
	CONST ST_DUCK = 2
	CONST ST_ESC = 3		' riding an escalator -- no input, invincible
	CONST ST_ELEV = 4		' inside the car     -- no input, invincible

	' obstacle kinds, matching assets/genstore.py
	CONST OB_CART = 1
	CONST OB_BALL = 2
	CONST OB_RADIO = 3
	CONST OB_PLANE = 4

	' sprite patterns (DEFINE SPRITE index n -> pattern n*4)
	' THE VDP CANNOT MIRROR A SPRITE -- there is no flip bit -- so every actor
	' that runs both ways carries a second set of frames. assets/genart.py
	' generates the left ones from the right ones so the two directions are
	' guaranteed identical.
	' KELLY AND HARRY ARE 24 PX -- a 16 px top sprite with the top half of a
	' second sprite below it. A band gives 32 px of air plus the 7 px of the
	' ceiling row under its 1 px slab line = 39 px, and 24 + the 14 px jump is
	' 38. The apex CANNOT be reduced to buy room: at 10 px the ball's jump and
	' duck windows stop overlapping and a dead band opens (DESIGN.md 5a).
	'
	' The two sprites never share a scanline, so a band still costs Kelly 1 +
	' Harry 1 + two obstacles = four per line.
	' Pattern numbers are genart.py's SPRITES order x 4. Move one there and
	' this table must move with it -- nothing checks the correspondence.
	' SPRITE PATTERNS, laid out by genart.py so the selection code is three
	' statements rather than two mirrored branches. Everything that FACES comes
	' in a RIGHT block and then a LEFT block of the same shape, so changing
	' facing is one fixed offset; the LEGS do not face and are shared.
	CONST P_KHAT = 0		' Kelly RIGHT: hat, black
	CONST P_KFACE = 4		'              face, skin
	' AND THE SAME HEAD WITH THE BATON RAISED, drawn only on the run-2 beat.
	'
	' It used to sit at 244, in a two-sprite block of its own at the far end of
	' the table, because Kelly's block is followed by every other actor and
	' inserting a sprite here would have moved all of them. That cost a rule
	' nobody could state simply: its left twin was +4 rather than P_KFACING, so
	' the one place that applies a facing needed a branch for it alone.
	'
	' Dropping the mirrored run beats left two holes INSIDE Kelly's block,
	' exactly P_KFACING apart, and this moved into them. The offset is uniform
	' again -- hat, face and body all take +36 -- and the branch is gone.
	CONST P_KFACE2 = 16
	' THE RUN IS FOUR FRAMES AND EACH IS ONE SPRITE, tunic and legs together.
	'
	' KELLY IS THREE SPRITES, NOT FOUR. The tunic and the legs were separate
	' boxes only because the art is authored as one block carved into bands by
	' row -- the tunic came out as a band and the legs were drawn apart. They
	' span figure rows 24-28 and 29-36: THIRTEEN ROWS, contiguous, inside one
	' 16-row sprite, and both are C_KELLY, so there was never a colour reason
	' either. The crouch had already proved it -- P_KDBODY is the whole
	' crouched figure in one sprite.
	'
	' Consecutive, so a frame is P_KRUN1 + 4*phase, exactly as the legs were.
	' Both facings no longer share them: the legs travel with the tunic they
	' are drawn on, which is what Harry's legs already had to do.
	CONST P_KRUN1 = 8		'              run frame 1: arm back + leg 1
	' RUN FRAME 2 -- arm forward, legs passing (assets/kelly-run2.txt). Named
	' because the JUMP borrows it; the run alternates it with P_KRUN1 on one
	' bit of the animation counter.
	CONST P_KRUN2 = 12
	' AND STANDING IS RUN FRAME 1, so there is no third constant here.
	'
	' The run used to be four frames: 1, 2, and the two of them with the LEGS
	' MIRRORED. That was invisible while the legs were near-symmetric and read
	' as the figure turning round once both poses were redrawn with real
	' strides, so the mirrored beats are gone. Their slots briefly carried a
	' separate standing pose from assets/kelly-stand.txt -- which was a copy of
	' run frame 1 and stayed byte-identical to it, so it was the same sixteen
	' rows loaded twice. Patterns 16..23 and 52..59 are FREE.
	CONST P_KDHAT = 24		'              ducked: the brim, black
	CONST P_KDFACE = 28		'              ducked: face
	CONST P_KDBODY = 32		'              ducked: the crouch, blue
	CONST P_KFACING = 36		' add this for Kelly's LEFT set
	' FOUR TORSOS AND FOUR STRIPE LAYERS, consecutive: a beat is
	' P_HBODY + 4*phase, the same arithmetic as P_KRUN1 and P_HLEG1. They come
	' from the run-cycle sheet (assets/sheet2harry.py -> harryrun1..4.txt), so
	' the arms and shoulders are DRAWN for each beat rather than being one
	' torso with its arms flipped.
	CONST P_HBODY = 72		' Harry RIGHT: cap + body, white, 4 beats
	CONST P_HSTRIPE = 88		'              the stripes, cap to hem, 4 beats
	CONST P_HFACE = 104		'              face, skin
	' 36, NOT 20: the right-hand set grows an entry every time Harry gains a
	' frame, and the left set starts after ALL of it. It went 12 -> 16 when he
	' got a second torso frame, 16 -> 20 when the stripes stopped being one
	' drawing shared by both frames, and 20 -> 36 when the run went to four
	' drawn beats (4 bodies + 4 stripes + 1 face = 9 patterns of 4).
	' renumber.py rewrites every other P_ constant from genart's table but
	' deliberately leaves this one alone -- it is an OFFSET between two
	' groups, not a pattern number, and there is nothing in the table to
	' look it up from. checkchars.py is what holds it honest.
	CONST P_HFACING = 36		' add this for Harry's LEFT set
	CONST P_HLEG1 = 144
	CONST P_HLEGS1 = 160		' the same four poses again, in BLACK: the
					' stripes carrying on down the legs, and
					' the shoes
	' 32: four white poses plus four black ones, so the LEFT set starts after
	' both. The legs used to share one set between the facings -- fine while
	' the stride stayed inside the body's width, and plainly wrong once the
	' sheet's poses reached the full 16 columns: he ran left with his back
	' foot leading. Applied to hq and hqs together, in the same IF that turns
	' the torso round, so a facing can never be half-applied.
	CONST P_HLEGFACING = 32
	' THE FOUR SLOTS HARRY BORROWS WHILE HE RIDES -- his own four RIGHT-
	' FACING RUNNING BODIES, sprites 18..21.
	'
	' The pattern table holds 64 sprites and the game uses 63, so a standing
	' pose cannot have slots of its own: it is eight patterns, because a
	' striped figure is split across complementary sprites and needs both
	' facings. It does not need any. Only ONE facing is live during a ride,
	' and while he stands NONE of his running bodies is drawn -- draw_harry
	' points every one of his sprites at the borrowed patterns instead. So
	' esc_stand copies the standing art over 18..21 and esc_run puts the
	' running bodies back.
	'
	' THEY ARE ADJACENT ON PURPOSE, and that is what makes it affordable. A
	' sprite can be pointed at any pattern, so the borrowed slots need not
	' hold the kind of thing they normally hold: body, stripes, legs and leg
	' stripes go into 18, 19, 20, 21 in that order and one DEFINE SPRITE
	' moves all four. Borrowing the four slots that NORMALLY hold those kinds
	' meant four separate copies per swap -- twelve calls, and 132 bytes more
	' than the fixed area had.
	' THE MARQUEE'S FOUR LAMP CHARACTERS, one per phase of the chase.
	'
	' Every cell of the title's frame is one of these -- the dark ones too.
	' Three ship lit and BULB3 ships blank, which draws the static
	' three-and-one rhythm; the chase then moves the dark cell round the sign
	' by REDEFINING which pattern is blank, so nothing in the name table is
	' ever rewritten. Two DEFINE CHARs per step against ninety-two pokes.
	'
	' They are consecutive by construction (genart emits them together) but
	' the numbers are still written out, because checkchars.py verifies each
	' against genart's own table and would catch a renumber.
	CONST CH_BULB0 = 181
	CONST CH_BULB1 = 182
	CONST CH_BULB2 = 183
	CONST CH_BULB3 = 184
	CONST BULBFR = 6		' frames per chase step -- 10 a second

	' THE STANDING POSE HAS CODES OF ITS OWN HERE, RATHER THAN BORROWING.
	'
	' These sit OVER the running body on BOTH machines: esc_stand writes the
	' standing art into 72..87 as he steps onto a flight and esc_run puts the
	' run back as he steps off.
	'
	' THEY WERE BRIEFLY MADE RESIDENT AT 176..207 AND THAT WAS A BUG. The
	' reasoning was sound -- on the NES this swap went through nes_def, which
	' turns rendering off for about two frames every time he mounts, and that
	' is a visible flash -- but the premise was not: 176..207 is not a free
	' gap. It is HLLEG1..4 and HLLEGS1..4, **Harry's own left-facing leg
	' bands**. The setup upload wrote the standing pose straight over them, so
	' running LEFT drew standing art in the leg slots: a detached striped block
	' a dozen pixels below his feet, alternating with the run cycle.
	'
	' Only 244..255 is actually free -- twelve patterns, and the pose needs
	' sixteen per facing -- so residency was never available. The flash is
	' fixed by how the upload travels instead (see nes_swp16), not by where it
	' lands. **Check genart's SPR table before calling any pattern range free.**
	CONST P_HSTB = 72		' over HBODY
	CONST P_HSTS = 76		' over HBODY2
	CONST P_HSTL = 80		' over HBODY3
	CONST P_HSTLS = 84		' over HBODY4
	CONST P_RADCAR = 220		' the radar's lift car
	CONST C_RCAR = 14		' grey, like the furniture it replaced
	CONST P_RADDOT = 224		' the radar marker, both actors
	' BLACK ON THE SCANNER WORKS ON THE TI AND DISAPPEARS ON THE NES. The Kop's
	' dot is a SPRITE and nes_spal sends TMS 1 to sprite palette 1, which is
	' black -- against a scanner canvas that is nearly black here, so the
	' player simply had no marker while the crook's white one showed fine.
	' TMS 4 lands on sprite palette 0, the blue Kelly's own trousers use, so
	' the dot reads as the player and still contrasts with the crook's white.
	' BLACK AGAIN, AND THE CANVAS IS WHY. This was briefly blue on the NES
	' because the scanner's background was black there and a black marker had
	' nothing to show against. The canvas is green now (scan_wipe), so black
	' is both visible and the colour the TI uses -- one target, one answer.
	CONST C_RKOP = 1		' the Kop, black on the scanner
	CONST C_RCROOK = 15		' the crook, white
	CONST P_CART = 208
	CONST P_BALL = 212
	' THE PLANE IS ONE SPRITE, AND THE PROPELLER IS DRAWN INTO IT. It used to
	' be two overlapping sprites at the same x and y -- a light green body
	' and a black propeller -- because a TMS9918 sprite carries exactly one
	' colour, so a second tone costs a second sprite.
	'
	' AND A SECOND SCANLINE SLOT, which is what made the trade wrong. The
	' hardware shows FOUR sprites per line and drops the fifth outright: a
	' band already spends Kelly 1 + Harry 1 + two obstacles, so a plane's
	' detail layer was the fifth thing on its own line. The art comment in
	' genart.py had argued exactly this and concluded the plane should be one
	' sprite -- and then the second one was added anyway, which is how the
	' comment and the code came to disagree.
	'
	' Two phases per facing, the propeller merged into each: four patterns
	' where there were six, and sprite slots 16-23 now go unused.
	CONST P_PLANE = 228		' phase A, facing right
	CONST P_PLANEL = 232		' phase A, facing left
	CONST P_PLANEB = 236		' phase B, facing right
	CONST P_PLANEBL = 240		' phase B, facing left

	CONST C_KELLY = 4		' the Kop's blue trousers
	' THE HAT IS BLACK AGAIN, as the reference has it. It went blue because
	' it shared a sprite with the tunic and the elevator shaft was black, so
	' the Kop vanished in the one place the game most wants you to go. Both
	' halves of that are now fixed: the hat has its own sprite, and the shaft
	' is GREY -- the reference's dark green is indistinguishable from the
	' store's own ground on this VDP, so it needed replacing anyway. That is
	' MORE true now, not less: the store's ground has since moved to dark
	' green itself (genart's STORE_BG), so a dark-green shaft would now be
	' the identical byte.
	CONST C_KHAT = 1
	CONST C_SKIN = 11		' the one skin band, both actors
	CONST C_HSTRIPE = 1		' Harry's stripes -- the sprite that is
					' allowed to drop when he is level with Kelly
	CONST C_HARRY = 15		' white -- and the white dot on the scanner
	' WHITE. The reference's carts are white wire baskets, and grey put them
	' a shade off the pillars and the roof deck they cross.
	CONST C_CART = 15
	' RED, measured off gameplay video (DESIGN.md 0b) -- it was light yellow,
	' which came from a static screenshot. Red also happens to be the most
	' legible choice on the green store, and this is the obstacle whose right
	' answer changes in mid-air, so it is the one the player most needs to see.
	CONST C_BALL = 8
	' THE ONE THING THAT KILLS GETS ITS OWN COLOUR. Everything else in the
	' store costs nine seconds; the biplane costs a Kop, and a player has no
	' way to learn that except by losing one. Red says it before they do.
	' YELLOW BODY OVER A BLACK DETAIL LAYER -- cockpit and spinning propeller.
	' One TMS9918 sprite has one colour, so this takes two, and the second is
	' affordable because of PRIORITY: it goes in a HIGH slot (16-23), and the
	' VDP drops the highest-numbered sprites on an overfull scan line. So the
	' thing that vanishes when Kelly, a plane and a high ball share a line is
	' the detail -- cosmetic -- and never the plane the player must dodge.
	'
	' The body is HOLED where the cockpit goes. A lower slot number wins, so
	' the black layer can only show through where the yellow has nothing.
	CONST C_PLANE = 11		' yellow body
	' C_PROP is gone with the second sprite -- the plane is one colour now.

	' store chars
	' THE FLIGHT'S COLOUR, as (fg << 4) | DGREEN. The colour table only knows
	' ROWS, and a flight has to be black on a row whose base is grey, so
	' scan_escc writes this into the flight's own character. It is the only
	' run-time colour left -- the two actors are sprites and carry theirs.
	CONST SC_KOP = 28		' black on dark green
	CONST CH_SHELFT = 99		' a counter's top half -- what wipe_shelf walks
	CONST CH_COUNTR = 107		' a pillar/counter column: the ONLY thing a
					' fixture may erase (renumber.py fills this)
	CONST CH_SLAB = 96
	' THE VICTROLA IS FOUR CELLS. Its top-right cell has two versions and the
	' sound marks live there, so the pulse is one VPOKE of a different
	' CHARACTER CODE -- not a DEFINE CHAR, which in bitmap mode is LDIRVM3's
	' triple copy (CLAUDE.md 3A) and would cost three times its size every
	' time it blinked.
	CONST CH_RADTL0 = 101
	CONST CH_RADTL1 = 103
	CONST CH_RADTR0 = 102
	CONST CH_RADTR1 = 104
	CONST CH_RADBL = 105
	CONST CH_RADBR = 106
	CONST CH_ROOFS = 165		' the roof surface
	CONST CH_SLABE = 97		' the bar with BRICK carried up through it
	CONST CH_ROOFSE = 98		' and the roof deck likewise
	CONST CH_ROOFSP = 166		' the roof with a beam under it
	' THE TWO CHARACTERS THAT CARRY THE SUNSET'S LAST BAND. Named here only
	' because the NES re-sends them with a colour table of their own -- see
	' setup_rest -- and a number written by hand is exactly what checkchars
	' exists to catch.
	CONST CH_SKY2 = 153		' the open sky of the skyline's bottom row
	CONST CH_BLDGL = 169		' the short building that starts halfway down it
	CONST CH_SLABP = 180		' the same bar with a beam under it
	CONST CH_ECAR = 109
	CONST CH_EDOOR = 108
	CONST CH_WALL = 154
	CONST CH_KOPIC = 155
	CONST CH_ECARS = 173		' the car's row-3 sill
	' THE OPEN CAR IS NOW THREE CHARACTERS, NOT NINE. Its end columns used to
	' carry four pixels of jamb apiece -- a 32px box with a 24px opening --
	' and each of those needed a header twin and a sill twin. The jambs moved
	' out into the wall column either side (EJAMBL/EJAMBR, drawn by t_elev and
	' never touched at run time), so every doorway column is now plain car:
	' the opening is the full 32px and six constants went with the six
	' characters.
	CONST CH_EDOORS = 174		' and the SHUT door's own sill: the threshold
					' belongs to the landing, not to the car
	' HOW FAR THE RIDER RISES, WHICH IS NOT THE SAME NUMBER, and conflating
	' the two is what left Kelly a pixel short of being in the car.
	'
	' ELSTEP is a fact about the ART: the lip is two character-graphics pixels
	' proud of the shop floor, exact and unambiguous. ELRIDE is where the
	' SPRITE has to sit to look like it is standing on that lip -- and a
	' sprite is not placed the way a character is. The VDP puts a sprite's
	' top line at y + 1, so a rider lifted by exactly the drawn step height
	' renders one pixel into it rather than on it.
	'
	' Keeping them as one constant made that impossible to express: the
	' comment even claimed the shared value meant "the drawing and the
	' standing height can only ever agree", when agreeing is precisely what
	' they must not do.
	CONST ELRIDE = 3		' ELSTEP + the VDP's one-line sprite bias
	CONST CH_ECART = 175		' half doorway below (renumber.py fills these)
	CONST CH_SCANBK = 179		' blank black, the strip either side of the radar
	CONST CH_BAGTL = 157		' the prizes are 2x2 now
	CONST CH_BAGTR = 158
	CONST CH_BAGBL = 159
	CONST CH_BAGBR = 160
	CONST CH_CASETL = 161
	CONST CH_CASETR = 162
	CONST CH_CASEBL = 163
	CONST CH_CASEBR = 164
	' NAMED, because this was the literal 113 and the escalator rework
	' renumbered the character table underneath it. 113 became EXITC, so
	' the second collectible quietly drew an EXIT DOOR in the aisle -- a
	' plausible-looking box, no error, and nothing to connect it to a
	' change made somewhere else entirely.

	' the elevator doorway, in pixels and columns
	CONST ELXL = 112
	CONST ELXR = 143
	CONST ELCOL = 14		' first of 4 doorway columns
	CONST ELWAIT = 100		' frames stopped at a floor
	' TWO SECONDS BETWEEN FLOORS. `elt` counts down by `fdv`, the FRAME
	' delta, so this is real frames and not loop passes -- 120 of them is
	' 2.0 s on both 60 Hz targets, and it stays 2.0 s when the loop gets
	' busy. It was 45 (0.75 s), which is faster than a lift has any business
	' being and gave the doors barely time to read as opening.
	CONST ELMOVE = 120		' frames in transit between floors
	' HOW FAR THE SECOND HAZARD ON A FLOOR TRAILS THE FIRST, in pixels.
	'
	' THERE ARE ONLY TWO SAFE ANSWERS. Kelly closes on an oncoming hazard at
	' (KWALK64 + its speed)/64 px a FRAME -- 2.53 at the slow speed, 2.92 at
	' the fast one -- and the jump arc holds its apex for 9 frames and is
	' airborne for 28. So:
	'
	'   <= 22 px   ONE JUMP CLEARS BOTH -- the pair drifts under the apex
	'   >= 82 px   he can LAND BETWEEN them -- a whole jump fits in the gap
	'
	' Anything in between is the dangerous middle: too far to clear together,
	' too close to land between. The gap shipped at 46 px west of the lift and
	' 70 px east of it -- 46 is inside the first window and 70 is squarely in
	' that middle, which is the asymmetry that got reported. It then shipped at
	' 20, in the first window, which is a pair taken as ONE obstacle.
	'
	' 104 IS MEASURED FROM THE ORIGINAL, not chosen. A frame-by-frame census of
	' a full 2600 playthrough (assets/ref2600/hazards.md) finds that two moving
	' hazards on one floor are NEVER closer than 108 px in our scale -- not once
	' in 21 levels -- and that its static radios come as close as 54. Our own
	' arc independently puts the land-between threshold at 82 px for a mover and
	' 49 for a static one, so the original sits just above both, from evidence
	' that knows nothing about this jump. That is the run / jump / run / jump
	' the reviewer described, and it is what the 20 px pair was not.
	'
	' THE PRICE IS SLOT 0's JITTER, and it is arithmetic, not a choice. `stag`
	' is distance from the FAR edge, so the second hazard sits GAP px nearer the
	' wall the player walks in through. He needs a reaction budget there
	' (checkspace.py's WARNPX, 120 px), and 120 + 104 = 224 of the 240 px of
	' placeable floor -- so the pair can only slide 16 px. Hence HAZMASK below.
	' That is not less faithful than what it replaces: the original places its
	' radios on exactly THREE fixed positions per floor, so it has no jitter at
	' all. assets/checkspace.py checks the gap, the entry distance and the
	' offset rule together, and checkspace_test.py proves it still rejects 70
	' and 176 -- and now 71, which only the FASTEST hazard can see.
	CONST HAZGAP = 104
	' Slot 0's stagger mask ONCE A FLOOR CAN CARRY TWO. Before that a floor has
	' one hazard, the pair arithmetic above does not apply, and slot 0 keeps its
	' full 64 px of jitter -- which is most of the early game, where the player
	' meets the fewest hazards and variety is worth the most.
	CONST HAZMASK = 15
	CONST ELDOOR = 15		' frames the doors spend part-open
	CONST ELOPEN = 85		' = ELWAIT - ELDOOR, as a literal: a CONST
					' built from other CONSTs is exactly the
					' folded-constant trap in CLAUDE.md 3A

	' escalator boarding zones, in CENTRE-x pixels
	' ESCALATOR BOARDING ZONES, IN PIXELS, AND THEY TRACK THE ART.
	' The flight is drawn as four rows of two characters stepping two columns
	' per row: west runs cols 1-2 (top) down to 7-8 (foot), east runs 29-30
	' (top) down to 23-24 (foot). These zones ARE those columns x8. When the
	' escalator art changed from a filled triangle to a stepped flight the
	' foot moved, and a boarding zone left where it was would put the player
	' on a staircase that is not under them -- no error, just a floor that
	' teleports you when you walk over an empty patch of it.
	' THESE ARE THE DRAWN STEPS, in screen pixels. The flight is fifteen
	' characters wide: its foot tread sits at x 95-103 (west) and 152-160
	' (east), its head tread at 23-31 and 224-232. An actor rides between
	' those, so the numbers here are the ART's, and moving the art without
	' moving them puts the rider beside the escalator rather than on it.
	' THE RIDER STANDS ON A STEP, and everything about the ride follows from
	' WHICH ONE. The staircase is a straight line -- a step 4 px higher is 8
	' px further along it -- so one number, the step's height above the floor
	' being left, fixes both the rider's x and the rest of the ride:
	'
	'     west  klx = 99 - 2*height        east  klx = 140 + 2*height
	'
	' The bottom step is 4 px up, so a rider walking on boards at klx = 91
	' (west) or 148 (east); the head step is 40 up, so the ride ends at 19 or
	' 220. Those are the ART's numbers -- the foot tread is drawn at x 95-103
	' west and 152-160 east, the head tread at 23-31 and 224-232 -- so moving
	' the art without moving these puts the rider beside the staircase.
	'
	' THE PHASE MATTERS. The steps climb 1 px a frame and the animation runs
	' four 1 px phases, so the bottom step is 4 + escp px up, not 4. Boarding
	' without that term leaves the feet up to 3 px out of register with the
	' tread and the whole ride drifts, which is exactly what "he floats
	' beside the steps" looked like.
	CONST ESCFX = 91		' west foot: rider's x when boarding
	CONST ESCFXE = 148		' east foot
	CONST ESCHX = 19		' west head: rider's x on arrival
	CONST ESCHXE = 220		' east head
	CONST ESCRISE = 40		' floor to floor, and the ride's length

	' TIMER UNITS PER KROOK, AND A UNIT IS NOT A SECOND. Measured off the
	' reference video (DESIGN.md 0m): the original counts 50 down to 0 and a
	' unit lasts 1.99 s, so a round is about 100 seconds. TICKFR below is
	' what makes it so here.
	CONST TIMEL = 50		' timer units per Krook
	' FRAMES PER TIMER UNIT. 120, not 60, and this is not cosmetic -- it is
	' what makes a round finishable. Everything that MOVES in this game is
	' paced per loop PASS, and the loop runs about 25 passes a second, so
	' Kelly's 4 px a pass is ~100 px/s (the reference's Kelly is 102, so the
	' speeds match). The timer, though, is paced by the frame DELTA -- real
	' wall-clock time. At 60 frames a unit the round was 50 real seconds
	' while Kelly's route to the roof takes about 72, so the clock ran out
	' before either of them could get there and every round ended on a
	' timeout. checkchase.py hid it by assuming 60 passes a second; it now
	' models the real rate.
	CONST TICKFR = 120
	' NINE TIMER UNITS -- not ten, and not nine seconds. Every source says a
	' cart, ball or radio costs "9 seconds", and what they mean is the number
	' on the HUD, because that is what the manual calls seconds. So the
	' DISPLAYED count drops by 9. A unit is about two real seconds
	' (DESIGN.md 0m), which makes one careless cart cost roughly eighteen --
	' close to a fifth of the round, and the reason the refractory latch
	' below matters so much.
	CONST HITPEN = 9		' timer units a cart / ball / radio costs
	' HOW LONG A HIT SOUNDS, IN LOOP PASSES -- and therefore how long the
	' store stands still for one. The two are the same number on purpose:
	' the freeze is meant to last exactly as long as the noise, so a change
	' to one that did not move the other would leave either a silent pause
	' or a sound playing over a resumed game. Passes, not frames, because
	' both counters are spent once per pass in sfx_tick and the main loop.
	CONST HITSND = 20
	CONST HITREF = 45		' frames before the SAME obstacle can charge
					' again. See coll_obst -- clearing the latch
					' on the first non-overlapping frame is not
					' enough, because a bouncing ball leaves
					' contact between bounces.

	' ---------------------------------------------------------------- tables
	DIM flry(4)			' floor surface y, by level
	DIM #bdst(4)			' band name-table offset, by level
	DIM #tsrc(15)			' template source offset, by template id
	' THE NES CANNOT READ ITS OWN VIDEO MEMORY BACK, so anything this
	' program does as read-modify-write needs the "read" to come from RAM
	' instead. WRTVRM on that target does not touch the PPU at all -- it
	' queues into PPUBUF for the NMI to flush -- so a read would be both
	' illegal during rendering and blind to everything still in the queue.
	'
	' The radar is the only read-modify-write on the PATTERN table: it ORs
	' pixel rows into its canvas characters, 208-255, eight bytes each.
	' 384 bytes of the NES's 1,227 free, and nothing on the other targets.
	#if NES
	DIM nsc(768)			' radar canvas pattern shadow, 48 tiles x 16
	DIM nesb(96)			' the escalator's six characters, staged for the NMI
	#endif
	DIM lv8(4)			' lv*8, so no multiply lands on an index
	DIM rhaz(16)			' packed hazard map, retained across deaths
	#if NES
	DIM jarc(30)			' 30 frames exactly: kjf wraps past 29, and NES RAM is full
	#else
	DIM jarc(32)			' the jump arc: 30 frames, apex 14
	#endif
	DIM msk(8)

	' EIGHT obstacle slots -- TWO per band, and that number is forced.
	'
	' The VDP shows four sprites per scanline and DROPS the rest by slot
	' order; it does not flicker them, they simply are not there. Three per
	' band was sized against Kelly alone (1 + 3 = 4) and forgot that HARRY
	' can be on that band too -- and when he is, the fifth sprite on his
	' scanline is the highest-numbered obstacle, which vanishes while still
	' being solid. An invisible thing that costs nine seconds is the worst
	' failure in the game and it only happens when the crook is next to you,
	' which is exactly when you are not looking at the floor.
	'
	' Kelly (slot 0) + Harry (slot 1) + two obstacles = four. Provably never
	' dropped, on any band, in any situation.
	'
	' ...AND THAT CAP IS ABOUT SPRITES, WHICH A RADIO IS NOT. The scanline
	' limit is the whole argument above, and it does not reach the radio: a
	' radio is four CHARACTERS stamped into the name table by draw_radios, it
	' costs no sprite, and the VDP will happily draw a hundred of them on one
	' line. The original puts up to THREE on a floor (assets/ref2600/hazards.md
	' measures them at three fixed positions), and the reason we had two was
	' this comment being read as a limit on hazards when it is a limit on
	' sprites.
	'
	' So there are TWELVE slots in two groups, and the split is deliberate:
	'
	'   0-7    two per band, band*2 + slot -- ANY kind, and these are the ones
	'          that own sprites 8-15 (propellers 16-23). Untouched.
	'   8-11   ONE per band, 8 + band -- RADIO OR EMPTY, never a sprite.
	'
	' Keeping the new slots in their own block rather than making the stride
	' three is what leaves draw_obst's `FOR di = 0 TO 7` and its `ds = di + 8`
	' exactly as they were. A stride of three would have scattered the
	' sprite-bearing slots to 0,1,3,4,6,7,9,10 and every sprite number in the
	' game would have had to be recomputed -- to place a thing that does not
	' use one.
	DIM obk(12)			' kind, 0 = empty
	DIM obx(12)			' x within the screen
	DIM obd(12)			' 0 = moving left, 1 = right
	DIM obh(12)			' art-bottom height above the slab
	DIM obc(12)			' cell column, radios only -- they are chars
	DIM obp(12)			' bounce phase, balls only
	DIM obht(12)			' hit refractory, per obstacle -- see coll_obst

	DIM cok(4)			' this screen's collectible, per band
	DIM coc(4)			' its column
	DIM takn(4)			' 32 bits: which bands have been cleaned out

	' ---------------------------------------------------------------- state
	' Kelly
	' klv 0..3 (0 = floor 1, 3 = roof), klsc 0..7, klx 0..255
	' Harry the same. NOTHING in this program is a world coordinate.

	' EVERYTHING IS BUILT BEFORE THE TITLE IS DRAWN, NOT BEHIND IT.
	'
	' The opposite order was tried first, on the reasoning that only the font
	' is needed to put text on a screen: draw the title immediately, then
	' define the store characters, the store colours, the escalator deck, the
	' radar canvas and eight sprite sets while the player reads it. None of
	' that is touched until new_game, so nothing was out of order.
	'
	' IT MADE THE TITLE APPEAR SOONER AND ARRIVE DEAD. A third of a second of
	' a finished screen that was not yet reading the keyboard -- long enough to
	' swallow the first digit of 8-3-8, and reported as a start press that did
	' not take. A menu the player cannot act on is not up yet, whatever is
	' painted on it.
	'
	' So the work moved back in front. The screen appears later and is live on
	' the frame it appears, and the prompt printed on it is honest rather than
	' hopeful. The cost lands once, on a black screen at power-on, where there
	' is nothing to act on anyway.
	'
	' And it stays once: `GOTO boot` after a game over re-enters BELOW this, so
	' a second game reaches its title in a single redraw.
	#if TI994A
	BANK SELECT 1		' THE ONLY BANK SWITCH: one bank, mapped for good
	GOSUB lz_setup		' the setup tables into RAM first
	#endif
	GOSUB setup_font
	GOSUB setup_rest
	GOSUB init_tables
	#if TI994A
	GOSUB lz_probe		' unpack the play tables into RAM (bank 1)
	GOSUB init_jarc
	#endif

boot:
	' Coming back from a game over the store is still on screen, so the title
	' has to be redrawn; the first time through, this is its first draw.
	GOSUB title_draw
	' Every way back to the title comes through here -- first boot, game
	' over, the cancel key -- so the tune starts in one place. It stops in
	' one place too: title_input returns only to start a game, including a
	' start from the 838 setup page.
	GOSUB title_music_on
	GOSUB title_input
	GOSUB snd_off
	' LET GO OF FIRE BEFORE PLAY BEGINS.
	'
	' title_input returns ON the press, so the button is still down when the
	' round starts and read_input sees it on the very first pass. jrel is
	' supposed to absorb that -- start_krook clears it, so the latch demands a
	' release before the first jump -- and in play it did not, reported twice.
	' Rather than keep reasoning about the order of two latches, this waits
	' for the thing itself: the key that said "start" is not in the buffer any
	' more when the loop begins.
	'
	' CAPPED AT A SECOND, AND THAT IS THE WHOLE POINT OF THE COUNTER. A stuck
	' or shorted fire line would otherwise hang the game on a black screen for
	' ever, which is exactly the mistake the ALPHA LOCK check made in its first
	' version -- refusing to start until a condition cleared that never would.
	' A survivable input quirk must not become a dead game, so after sixty
	' frames it gives up and plays anyway.
	brw = 0
btn_rel:
	WAIT
	brw = brw + 1
	IF brw > 60 THEN GOTO btn_go
	IF cont1.button THEN GOTO btn_rel
	#if NES
	IF cont1.key = 11 THEN GOTO btn_rel
	' A starts a game too, and A jumps -- so it is let go of here as well.
	IF cont1.button2 THEN GOTO btn_rel
	#endif
btn_go:
	GOSUB new_game
	GOTO main

	' The marquee lamp for title_wait. tbon = 1 lit. It was a fixed-area
	' bank switch while the title lived in bank 2; with one bank it is only
	' the DEFINE (DESIGN.md section 57).
	'
	' TI ONLY: ColecoVision keeps its original inline DEFINE and the NES its
	' nes_escd; the music work changes nothing on either.
	#if TI994A
title_bulb:
	IF tbon THEN DEFINE CHAR bcode,1,bulb_lit ELSE DEFINE CHAR bcode,1,bulb_off
	RETURN
	#endif

	' ---------------------------------------------------------------- TITLE MUSIC
	' STREET from the tunes bench (sound/tunes), TI only. assets/genmusic.py
	' renders it into titlemusic.bas for the ColecoVision and NES; the TI
	' carries the same bytes LZSS-compressed and plays them from lzbuf in RAM
	' (assets/genlzss.py, DESIGN.md section 56).
	'
	' THE TI PLAYER RECORDS THE PAGE MAPPED AT `PLAY` (>7FFE) and maps it
	' back for every row it reads under the ISR. With one bank, selected at
	' power-on and never switched, that page is always the right one -- and a
	' tune in RAM would not care anyway. Read cvbasic_9900_prologue.asm
	' (int_handler, music_play, music_generate) before adding a second bank.
	'
	' STOPPING IS TWO STATEMENTS AND BOTH MATTER. PLAY OFF silences the tune,
	' but the ISR keeps rewriting the chip every frame while a play MODE is
	' set (Structris' level_up note: its channels stuck) -- which would stomp
	' every sound effect in the game. PLAY NONE clears the mode, and the ISR
	' then leaves the chip alone. snd_off after it, so nothing the tune left
	' latched rings into the round.
title_music_on:
	IF musen = 0 THEN RETURN	' M on the title turned music off
	PLAY FULL
	PLAY title_tune
	RETURN

	' Every sound shutdown stops the music too: snd_off calls this, so the
	' title's exit, every round end and the cancel key all go through it.
	' gms = 0 lets music_duck start game_tune again on the next round's
	' first pass.
music_stop:
	PLAY OFF
	PLAY NONE
	' PLAY OFF only QUEUES silence for the next interrupt, and PLAY NONE
	' stops the interrupt touching the chip before it gets there -- so the
	' note the tune was holding rang on through pause_beat (the long beep at
	' TIME UP). Silence channels 0 and 1 here, except one a jump (swt) or a
	' hit (sht) owns: the music was ducked for those, and the effect must
	' ring out. snd_off silences everything after this anyway.
	#if NES
	' ON THE NES CHANNEL 0 ALSO CARRIES THE EXTRA-LIFE BUGLE (spt) AND CHANNEL 1
	' THE PRIZE (spz); the TI and ColecoVision put both on channel 2.
	IF swt = 0 THEN IF spt = 0 THEN SOUND 0,,0
	IF sht = 0 THEN IF spz = 0 THEN SOUND 1,,0
	' AND THE IN-ROUND BASS IS ON THE TRIANGLE (nes_mus_simple in
	' assets/nes_apu.asm), which no effect uses during a round -- so it is
	' always the tune's, and always silenced here.
	SOUND 2,,0
	#else
	IF swt = 0 THEN SOUND 0,,0
	IF sht = 0 THEN SOUND 1,,0
	#endif
	#if NES
	nai = 2			' NES: the music state lives in nai -- see music_duck
	#else
	gms = 0
	#endif
	RETURN


	' ======================================================================
	' MAIN LOOP -- one WAIT per frame, O(1) per actor, no VDP reads.
	' ======================================================================
	#if NES
nes_cancel:
	GOSUB snd_off
	kops0 = 0
	krk0 = 0
	GOTO boot
	#endif
	#if COLECOVISION
cv_cancel:
	GOSUB snd_off
	kops0 = 0
	krk0 = 0
	GOTO boot
	#endif
main:
	WAIT
	#if TI994A
	#else
	' MATCH THE TI'S LOOP RATE, AND DO IT HERE RATHER THAN ANYWHERE ELSE.
	'
	' Three things in this game are paced per LOOP PASS and must stay locked to
	' one another: the escalator's four-phase step animation, Kelly riding it
	' and Harry riding it. CLAUDE.md 3A is explicit that a cyclic animation can
	' only be stepped by ONE phase per pass -- step it by two and the direction
	' becomes unreadable, by three and the staircase visibly runs backwards --
	' so the riders have to be on the pass clock too, and changing any ONE of
	' the three decouples a rider from the tread he is standing on.
	'
	' The NES and Coleco builds run more passes per second than the TI, so the
	' escalator ran at that rate: correct, coupled, and far too fast. The only
	' change that keeps all three together is to the LOOP RATE itself. The TI
	' measures ~24 passes a second (CLAUDE.md 3A: 2,335 passes over ~98 s), so
	' a pass is 2.5 frames, and `nespw` alternates 2 and 3 to average it.
	'
	' IT IS A FLOOR, NOT A CEILING. A pass that already took longer than nespw
	' frames waits for nothing, so a heavy screen still runs at whatever rate
	' it can -- exactly as on the TI.
nes_pace:
	#fd = FRAME - #lf
	IF #fd < nespw THEN
		WAIT
		GOTO nes_pace
	END IF
	nespw = 5 - nespw
	#endif
	#if TI994A
	GOSUB ti_cancel_key
	IF tk THEN GOTO boot
	#endif
	#if NES
	' CVBasic maps NES SELECT to keypad 10, START to keypad 11.
	IF cont1.key = 10 THEN GOTO nes_cancel
	#endif
	#if COLECOVISION
	IF cont1.key = 10 THEN GOTO cv_cancel
	IF cont1.key = 11 THEN GOTO cv_cancel
	#endif
	#fd = FRAME - #lf
	#lf = FRAME
	IF #fd > 6 THEN #fd = 6		' a long stall must not teleport anyone
	fdv = #fd
	IF fdv = 0 THEN fdv = 1
	fphs = fphs + 1			' the flash's OWN phase. A timer that
					' decrements by a variable delta has no
					' usable parity.

	' THE STORE STOPS FOR A HIT. THE CHASE DOES NOT.
	'
	' Nine seconds off the clock is the heaviest thing that happens in this
	' game and it used to happen in silence and in motion: the number
	' changed, a flash played, and the player kept running. Holding the
	' screen for exactly as long as the hit SOUNDS makes the penalty an event
	' rather than a bookkeeping entry -- the arcade's own idiom, and the
	' reason the 2600 original pauses here too.
	'
	' WHAT KEEPS RUNNING IS THE POINT. Harry is still escaping and the clock
	' is still burning, so the freeze is a cost and not a rest: stopping
	' those as well would turn the penalty into free time. It also keeps the
	' two things the player is racing on their own clocks, which is the whole
	' argument of section 0f-ter -- a pause that stopped the timer would make
	' the price of a hit depend on how long the pause happened to be.
	'
	' esc_tick stays with Harry, not with the store. He rides the escalator
	' on the animation's clock (CLAUDE.md: a rider and its cyclic animation
	' share one clock or the rider drifts off it), so freezing the steps
	' under a moving Harry would slide him up a stationary staircase.
	'
	' Kelly cannot be hit on an escalator or in the lift -- obstacles live on
	' floor bands -- so nothing that IS frozen has a rider on it.
	IF hfz = 0 THEN
		kprev = klst		' pose actually held during the preceding interval
		GOSUB read_input
		GOSUB radio_tick
		GOSUB move_kelly
		GOSUB upd_elev
	END IF
	' OBSTACLES RUN THROUGH THE FREEZE, BUT DO NOT TRAVEL. They used to be
	' inside the guard above, so a hit stopped a ball dead in mid-air and the
	' store looked switched off for twenty frames. upd_obst now zeroes the
	' three travel speeds while hfz is up: the horizontal block is skipped and
	' the bounce phase still advances, so a ball bounces where it is and carts
	' and planes hold position. The world is stopped, not dead.
	'
	' `coll_obst` stays inside the guard, so a ball bouncing in place cannot
	' hit him a second time while he is still being told about the first.
	GOSUB upd_obst
	GOSUB move_harry
	IF hfz = 0 THEN
		GOSUB coll_obst
		GOSUB coll_prize
	END IF
	GOSUB coll_harry
	GOSUB draw_actors
	GOSUB tick_timer
	GOSUB scan_tick
	GOSUB esc_tick
	#if TI994A
	GOSUB music_duck
	#endif
	#if COLECOVISION
	GOSUB music_duck
	#endif
	#if NES
	GOSUB music_duck
	#endif
	GOSUB sfx_tick

	' AND THE FLOOR CLEARS WHEN THE FREEZE ENDS, not when the hit lands.
	' Doing it on the hit wiped the hazards out from under a player who was
	' still being told they had been hit -- the thing that hit them vanished
	' before the sound for it had finished. Deferring it means the freeze
	' shows the collision standing still, and the mercy arrives with the
	' resumption rather than instead of it.
	IF hfz > 0 THEN
		hfz = hfz - 1
		IF hfz = 0 THEN GOSUB haz_gone
	END IF

	' STATES, NOT JUMPS. Every one of these is reached with no outstanding
	' GOSUB frames; leaving a collision routine by GOTO would never pop its
	' return address -- invisible on the TI's 7 KB of stack, fatal on
	' ColecoVision's 1 KB.
	IF caught = 1 THEN GOTO do_catch
	IF escapd = 1 THEN GOTO do_escape
	IF tout = 1 THEN GOTO do_death
	IF dead = 1 THEN GOTO do_death
	GOTO main

	' ======================================================================
	' ONE-TIME SETUP
	' ======================================================================
setup_rest:
	#if NES
	' Native 2bpp permits four colours on a row, including shelf book spines.
	#nsrc = VARPTR store_nes_chr(0)
	nchr = 96
	ncnt = 89
	ntab = 1
	GOSUB nes_def_raw
	' A separate range holds the door seams, header, handrail and floor trim.
	' It is outside the title font, reserve hat and radar patterns.
	' Pattern ownership is checked from the generator's detail range.
	#nsrc = VARPTR detail_nes_chr(0)
	nchr = 200
	ncnt = 8
	ntab = 1
	GOSUB nes_def_raw
	' Independent suitcase outline, using spare background-table tile pairs.
	' Its sprite palette supplies red without recolouring nearby scenery.
	' Keep this static upload outside the gameplay/vblank path.
	#nsrc = VARPTR suitcase_nes_chr(0)
	nchr = 92
	ncnt = 4
	ntab = 1
	GOSUB nes_def_raw

	' AND THE FOUR MARQUEE LAMPS, THE SAME WAY THE MARQUEE WILL SEND THEM.
	'
	' THIS IS THE TITLE'S COLOUR SHIFT ON A COLD BOOT. The store load above
	' gives BULB0..3 their colour bytes out of store_col, where the lamps are
	' white on DARK BLUE -- and dark blue maps to index 1, which on the title
	' page is P0's entry 1: GREEN. So the marquee came up as gold lamps on a
	' green ribbon.
	'
	' It then fixed itself, one lamp at a time, because title_wait re-sends the
	' two lamps it changes with `#ncol = 0` and `nink = 3` -- ink 3 on index 0,
	' the backdrop. After two full rotations all four had been rewritten and
	' the green was gone. Measured on a cold boot: green pixels peak eight
	' frames in and reach zero eleven frames later, which is exactly "something
	' is initialised later".
	'
	' Sending them here in the form the marquee uses means the first frame of
	' the title is the same as every frame after it. Nothing else in the store
	' set is drawn on the title page, so nothing else needs this.
	' The four lamps as shipped (CH_BULB0..3). The NES carries only these 32
	' bytes of store_pat -- genart.py emits them as lamp_nes_pat.
	#nsrc = VARPTR lamp_nes_pat(0)
	nchr = CH_BULB0
	ncnt = 4
	ntab = 1
	#ncol = 0
	nink = 3
	GOSUB nes_def
	' HUD hats use the black sprite palette, independent of the pink sky.
	' CHR 198/199 are otherwise free; the second tile is transparent.
	#nsrc = VARPTR hud_hat_pat(0)
	nchr = 198
	ncnt = 2
	ntab = 1
	#ncol = 0
	nink = 1
	GOSUB nes_def
	#else
	DEFINE CHAR 96,89,store_pat
	#endif
	#if NES
	' no colour table on this machine -- see nes_setup
	#else
	DEFINE COLOR 96,89,store_col
	#endif
	' WHICH MARQUEE LAMP IS DARK, matching what the DEFINE above just loaded:
	' genart ships BULB0..2 lit and BULB3 blank. This is the only place the
	' two have to agree, and they must -- with `bphs` left at 0 the first step
	' would light a lamp that is already lit and darken a second one, and the
	' sign would lose a lamp on every pass round.
	bphs = 3
	GOSUB esc_deck_col
	GOSUB floor0_colour

	GOTO after_deck

	' THE ROOF CROSSING, COLOURED FOR SCREEN THIRD 0 ONLY.
	'
	' A flight crossing into the roof shows the grey-and-white DECK behind
	' it; one crossing into a shop floor shows the yellow FLOOR BAR. Same
	' pixels, different surface -- and the two surfaces are never in the same
	' third, because a roof crossing is screen row 5 and a shop one is row 10
	' or 15. So both use the same characters, DEFINE COLOR paints them as the
	' floor bar in all three thirds, and this repaints third 0 as the deck.
	'
	' Worth a loop because those characters ANIMATE: two sets meant rewriting
	' nine patterns a pass on the west screen instead of six, and define_char
	' triples every byte (see esc_tick).
esc_deck_col:
	#if NES
	' NO COLOUR TABLE ON THE NES -- attributes are per 16x16
	' block and cannot say what this says. See nes_setup.
	RETURN
	#endif
	#eda = VARPTR esc_deck(0)
	FOR edi = 0 TO 5
		edc = PEEK(#eda)
		#eda = #eda + 1
		#edb = 8192			' third 0's colour table
		#edb = #edb + edc * 8.
		FOR edj = 0 TO 7
			edv = PEEK(#eda)
			#eda = #eda + 1
			VPOKE #edb,edv
			#edb = #edb + 1
		NEXT edj
	NEXT edi
	RETURN

after_deck:
	#if NES
	#nsrc = VARPTR spr_kelly(0)
	nchr = 0
	ncnt = 72
	ntab = 0
	#ncol = 0
	nink = 1
	GOSUB nes_def
	#else
	DEFINE SPRITE 0,18,spr_kelly
	#endif	' 0..68  two facing blocks of nine
	#if NES
	#nsrc = VARPTR spr_harry(0)
	nchr = 72
	ncnt = 136
	ntab = 0
	#ncol = 0
	nink = 1
	GOSUB nes_def
	' MERGED HARRY (NES only, see assets/nes_chr.asm): the white body and the
	' black stripes become ONE two-colour sprite, which takes four NES sprites
	' off every torso/leg line -- the cap-and-torso, the legs, in both facings.
	' Each body block's stripes are the 16 tiles (128 bytes) after it.
	#nsrc = VARPTR spr_harry(0)
	nchr = 72
	ncnt = 16
	ntab = 0
	GOSUB nes_defm
	#nsrc = VARPTR spr_harry(0)
	#nsrc = #nsrc + 288
	nchr = 108
	ncnt = 16
	ntab = 0
	GOSUB nes_defm
	#nsrc = VARPTR spr_harry(0)
	#nsrc = #nsrc + 576
	nchr = 144
	ncnt = 16
	ntab = 0
	GOSUB nes_defm
	#nsrc = VARPTR spr_harry(0)
	#nsrc = #nsrc + 832
	nchr = 176
	ncnt = 16
	ntab = 0
	GOSUB nes_defm
	#else
	DEFINE SPRITE 18,34,spr_harry
	#endif	' 72..100, two torso frames each way
	#if NES
	#nsrc = VARPTR spr_cart(0)
	nchr = 208
	ncnt = 4
	ntab = 0
	#ncol = 0
	nink = 1
	GOSUB nes_def
	#else
	DEFINE SPRITE 52,1,spr_cart
	#endif	' pattern 104
	#if NES
	#nsrc = VARPTR spr_ball(0)
	nchr = 212
	ncnt = 4
	ntab = 0
	#ncol = 0
	' THREE, NOT ONE -- see PALETTE 27. One bitplane means the upload picks the
	' colour index and the OAM byte only picks the palette, so writing the ball
	' into index 3 is what makes it red rather than skin-coloured.
	nink = 3
	GOSUB nes_def
	#else
	DEFINE SPRITE 53,1,spr_ball
	#endif	' pattern 108
	#if NES
	#nsrc = VARPTR spr_radio(0)
	nchr = 216
	ncnt = 4
	ntab = 0
	#ncol = 0
	nink = 1
	GOSUB nes_def
	#else
	DEFINE SPRITE 54,1,spr_radio
	#endif	' pattern 112
	#if NES
	' INK 2, NOT 1, SO THE LIFT CAR CAN BE GREY.
	'
	' An NES sprite palette holds THREE colours and this game only ever used
	' the first, because its sprites are one bitplane and every pattern is
	' uploaded with nink = 1. That made four sprite colours look like the whole
	' budget -- blue, black, skin, white -- and grey unobtainable.
	'
	' It is not. Uploading this one pattern with nink = 2 puts its pixels on
	' colour TWO of whatever palette the slot selects, which nothing else uses.
	' The car takes sprite palette 2 (see nes_spal entry 14) and reads its
	' second entry, so PALETTE 26 below is the car's own colour and the faces
	' on entry 1 are untouched.
	#nsrc = VARPTR spr_radcar(0)
	nchr = 220
	ncnt = 4
	ntab = 0
	#ncol = 0
	nink = 2
	GOSUB nes_def
	#else
	DEFINE SPRITE 55,1,spr_radcar
	#endif
	#if NES
	#nsrc = VARPTR spr_raddot(0)
	nchr = 224
	ncnt = 4
	ntab = 0
	#ncol = 0
	nink = 1
	GOSUB nes_def
	#else
	DEFINE SPRITE 56,1,spr_raddot
	#endif	' the radar marker, both actors
	#if NES
	#nsrc = VARPTR spr_plane(0)
	nchr = 228
	ncnt = 16
	ntab = 0
	#ncol = 0
	nink = 1
	GOSUB nes_def
	#else
	DEFINE SPRITE 57,4,spr_plane
	#endif	' phase A R/L, phase B R/L -- prop is in
	' KELLY'S BATON HEAD NEEDS NO UPLOAD OF ITS OWN ANY MORE. It was a
	' two-sprite block at 244 and is now patterns 16 and 52, inside spr_kelly,
	' which the DEFINE above already loads whole. See P_KFACE2.
					' the body now, so four and not six
	RETURN

	#if TI994A
init_jarc:
	' The jump arc, copied out of lzbuf once lz_probe has unpacked it. Split
	' from init_tables, which runs before lz_probe while lzbuf still holds
	' the setup tables.
	#jat = VARPTR jarc_tbl(0)
	FOR ji = 0 TO 29
		#jaa = #jat + ji
		jarc(ji) = PEEK(#jaa)
	NEXT ji
	RETURN
	#endif

floor0_colour:
	' TWO CHARACTERS, THE SAME THREE SCAN LINES, ONE ROUTINE. Both blocks
	' were written out in full and differed only in which character and which
	' colour byte -- eleven statements twice, including the multiply-by-eight
	' done by doubling (`*` compiles to a real TMS9900 MPY, which clobbers r0,
	' CLAUDE.md 3A).
	f0c = CH_SLAB
	f0v = 177			' LYELL on BLACK -- no ink, so the
	GOSUB f0_rows			' background is all that shows
	f0c = CH_SLABE
	f0v = 225			' GRAY brick on BLACK
	GOSUB f0_rows
	RETURN

	' The last three scan lines of character f0c, in the BOTTOM SCREEN THIRD
	' only -- which is why this cannot be a DEFINE COLOR: that always writes
	' all three thirds (define_color takes the LDIRVM3 path unconditionally).
f0_rows:
	#if NES
	' NO COLOUR TABLE ON THE NES -- attributes are per 16x16
	' block and cannot say what this says. See nes_setup.
	RETURN
	#endif
	#f0a = 12288			' colour table, bottom screen third
	#f0b = f0c
	#f0b = #f0b + #f0b
	#f0b = #f0b + #f0b
	#f0b = #f0b + #f0b		' f0c * 8
	#f0a = #f0a + #f0b
	#f0a = #f0a + 5			' its last three scan lines
	FOR f0i = 0 TO 2
		VPOKE #f0a,f0v
		#f0a = #f0a + 1
	NEXT f0i
	RETURN


	' ======================================================================
	' TITLE
	' ======================================================================
	' DRAWING THE TITLE AND WAITING ON IT ARE TWO ROUTINES, because the boot
	' does something between them: the rest of setup runs while this is on
	' screen. They used to be one, which is why the title could not be shown
	' until everything was ready.
	' THE TITLE IS A DISPLAY LIST IN A ROM BANK, not twelve PRINT ATs.
	'
	' CVBasic embeds a string literal in the FIXED AREA, which is the only
	' budget that cannot be grown -- linkticart writes exactly three loader
	' pages and discards the rest, and they are the 32K expansion's RAM at
	' >A000 rather than cart ROM. 190 characters of title text were sitting
	' in the scarcest place in the program.
	'
	' AND THE REAL POINT IS WHAT IT COSTS NEXT TIME. With the text in a
	' table, changing what the title says or where it sits is an edit to
	' assets/gentitle.py and a rebuild. It costs bank bytes, of which there
	' are thousands, instead of fixed-area bytes, of which there are tens.
	'
	' The table is `row, col, length, bytes...` with 255 to end. ROW AND
	' COLUMN rather than a 16-bit screen offset, because reassembling one
	' from two bytes needs a multiply, and on the TMS9900 MPY clobbers r0 --
	' the next line that reads the product's variable gets the HIGH word
	' (CLAUDE.md 3A). Five doublings have no such hazard and are smaller.
	#if NES
title_background:
	' CLS resets attributes to green P0. Both title and setup need blue P2.
	#nav = 9152			' $23C0
	FOR nai = 0 TO 63
		VPOKE #nav,170
		#nav = #nav + 1
	NEXT nai
	RETURN
	#endif

	' THE WALKER, CALLED WITH #tta ALREADY SET. The title screen and the
	' end-of-round message boxes are the same shape -- runs of characters at
	' fixed positions -- so they are the same data format and the same dozen
	' statements. A caller sets the address and calls; nothing here knows
	' which screen it is drawing.
run_list:
tt_run:
	ttr = PEEK(#tta)
	IF ttr = 255 THEN RETURN
	#tta = #tta + 1
	ttc = PEEK(#tta)
	#tta = #tta + 1
	ttn = PEEK(#tta)
	#tta = #tta + 1
	' row * 32 + col, by doubling. Then the name table's own base -- added as
	' its OWN step, never folded into a constant expression, because a folded
	' constant over 255 truncates (CLAUDE.md 3A).
	#ttd = ttr
	#ttd = #ttd + #ttd
	#ttd = #ttd + #ttd
	#ttd = #ttd + #ttd
	#ttd = #ttd + #ttd
	#ttd = #ttd + #ttd
	#ttd = #ttd + ttc
	#if NES
	#ttd = #ttd + 8288
	#else
	#ttd = #ttd + 6144
	#endif
	' A FILL RUN, NES ONLY: a length of 128 or more writes its ONE byte
	' (length - 128) times (gentitle.py). ttr, the row, is spent by now and
	' holds the flag -- a new variable would cost NES RAM it does not have.
	#if NES
	ttr = 0
	IF ttn > 127 THEN
		ttn = ttn - 128
		ttr = 1
	END IF
	#endif
tt_ch:
	ttv = PEEK(#tta)
	VPOKE #ttd,ttv
	#if NES
	IF ttr = 0 THEN #tta = #tta + 1
	#else
	#tta = #tta + 1
	#endif
	#ttd = #ttd + 1
	ttn = ttn - 1
	IF ttn > 0 THEN GOTO tt_ch
	#if NES
	IF ttr THEN #tta = #tta + 1
	#endif
	GOTO tt_run

new_game:
	GOSUB score_start
	GOSUB reset_prizes
	' THE LIFT STARTS WHERE HARRY DOES, ONCE A GAME. It used to be set in
	' start_krook, which runs at the top of every round and every life, so
	' the car snapped back to floor 1 whenever anything ended -- a fixture
	' of the store teleporting between levels. It keeps running across a
	' round boundary now: wherever it was when the Krook was caught is
	' where it is when the next one starts.
	elvl = 1
	elst = 0
	elt = ELWAIT
	eldn = 0
	GOSUB start_krook
	RETURN

' Refill once per new Krook, not on a death/retry or a screen crossing.
reset_prizes:
	takn(0) = 0
	takn(1) = 0
	takn(2) = 0
	takn(3) = 0
	IF krk > 16 THEN
		#if TI994A
		#endif
		GOSUB random_level
		#if TI994A
		#endif
	END IF
	RETURN

random_get:
	lrp = lix / 2
	lby = rhaz(lrp)
	IF (lix AND 1) = 0 THEN
		lby = lby AND 15
	ELSE
		lby = lby / 16
	END IF
	RETURN

start_krook:
	#if NES
	ASM JSR nes_fast_begin
	#endif
	' Kelly starts MID-SCREEN on the first floor's east end. He used to start
	' at x 224, hard against the east wall at 232 -- the far end of the store
	' from floor 1's escalator, which made the climb three full traverses.
	'
	' Standing in the corner is a bad first frame: a quarter of the screen
	' behind him is wall he can never use, and the round opens with the player
	' pinned rather than placed. 120 is the middle of the walkable range
	' (XWALW 8 to XWALL 232), so he starts with room on both sides and the
	' first thing he does is a choice rather than the only move available.
	'
	' It shortens his route by about a hundred pixels, which the chase can
	' afford -- see checkchase.py, and DESIGN.md 0f-quater for the margin.
	klv = 0
	klsc = 7
	klx = 120
	kldir = 0
	entdir = 1			' he starts at the east entrance, so the
					' first floor's traffic comes at him from
					' the west -- the way he has to go
	klst = ST_RUN
	kjf = 0
	kjh = 0
	' THE FIRE THAT STARTED THE ROUND IS NOT ALSO A JUMP. jrel is the jump's
	' release latch -- the button has to come UP between jumps -- and it was
	' never reset when play began, so it carried its value in from whatever
	' happened last. Press FIRE on the title with jrel left at 1 and Kelly
	' jumps on the first frame of the round, having been told to do so by the
	' keypress that only meant "start".
	'
	' It hid on the very first game of a session, because CVBasic zeroes its
	' variables and jrel = 0 already means "wait for a release" -- so it only
	' appeared on the SECOND round onwards, which reads as intermittent.
	'
	' start_krook is the one place worth doing this: new_game, losing a life
	' and advancing a Krook all pass through here, so every entry into play
	' demands a fresh press.
	jrel = 0
	kanim = 0

	' HARRY STARTS ON FLOOR 2 AT THE WEST EDGE OF SCREEN 7, and that is as
	' far left as the clock allows. The research says "the second-floor
	' elevator door", which is screen 3, and it cannot be done:
	'
	'   spawn      escape     round
	'   screen 3   119.9 s    100 s   -- impossible
	'   screen 5   108.1 s    100 s   -- impossible
	'   screen 6   102.3 s    100 s   -- impossible
	'   screen 7    96.4 s    100 s   -- 3.6 s of room
	'
	' HE STARTS AT THE LIFT NOW, AND THAT COST HIM A SPEED CHANGE.
	'
	' His escape route ZIGZAGS -- east along floor 2 to its escalator, WEST
	' along floor 3 to that one, then east again along the roof to the door.
	' From the lift on screen 3 that is 5,120 px against the 4,208 he walked
	' from screen 7, so at his old 1.75 px a pass he needed 105 s of a 100 s
	' round: he could never escape at all, and one of the two loss conditions
	' would quietly have stopped existing. This block used to say exactly that
	' and conclude the lift was impossible. It was impossible AT THAT SPEED.
	'
	' AND QUARTER-PIXELS COULD NOT EXPRESS THE ANSWER. A quarter of a pixel
	' per pass is worth about TEN SECONDS of his route, so the two candidate
	' values straddled the buzzer with nothing in between:
	'
	'   2.00 px/pass   escapes at 102.4 s of a 100 s round   never escapes
	'   2.25 px/pass   escapes at  91.0 s                    nine seconds early
	'
	' Worse, 2.25 was not reachable at all: the accumulator below had two
	' drain steps and therefore a hard ceiling of 2 px a pass, so hsp4 = 9
	' silently delivered 2.00 and he fell two thirds of a screen short of his
	' own escape. See the accumulator comment for the full account.
	'
	' Sixteenths with three drains put the step at about 2.5 s instead of 10,
	' and hsp64 = 35 (2.1875 px/pass) lands him at 96.3 s of the 100 --
	' escaping as the timer expires, which is what was asked for.
	'
	' 35 AND NOT 34, AND THE DIFFERENCE IS THE PLAYER'S OWN SCREEN. Measured
	' in play at 34: standing on an ordinary screen he escaped with one timer
	' unit left, and standing on the ELEVATOR screen he ran out of clock --
	' same route, same constant, decided by where the player happened to be.
	' Everything that moves is paced per loop PASS while the clock is paced in
	' real FRAMES, so a busy screen slows Harry in real time and the clock does
	' not slow with him. A whole round measured 2,335 passes over about 98 s --
	' 23.8 a second, not the 25 the model assumes -- and the heavy screens are
	' slower again. 35 buys the margin that covers the worst of them. The
	' underlying split is recorded in DESIGN.md 0f-ter; this constant only
	' papers over it.
	'
	' The margin
	' that remains is the ROUND's, not the chase's: Kelly still has to get
	' there first, and does. assets/checkchase.py walks both routes out of
	' these constants, models the drain ceiling, and fails the build if the
	' configured speed is one the accumulator cannot deliver.
	hlv = 1
	hsc = 3
	hx = 128
	hdir = 1
	hst = 0
	hsy = 0
	GOSUB esc_run
	hrun = 0
	hrund = 0

	' THE LIFT IS NOT RESET HERE -- see new_game. It is part of the
	' building, and the building does not rearrange itself because a Krook
	' got away or a Kop was lost. Putting the car back on floor 1 with its
	' doors just opening at the top of every round also made its cycle
	' predictable in a way it is not meant to be: the player learned one
	' arrival time and it was right every round.
	tsec = TIMEL
	tfr = TICKFR
	tout = 0
	dead = 0
	caught = 0
	escapd = 0
	hfz = 0
	tflon = 1		' the TIME field starts drawn
	sct = 0
	fphs = 0

	' Which bounce arc this Krook uses. THE APEX IS THE ONLY THING THAT
	' CHANGES: low balls have to be jumped, high ones cannot be jumped at
	' all and have to be ducked, and the arc is capped below standing height
	' so no ball is ever free to run under. See DESIGN.md 5a.
	' TALL BALLS FROM KROOK 5, which is where the original swaps them in --
	' "levels 1-4 short bouncing balls, level 5 tall" (DESIGN.md 0p). The
	' third arc is ours, and it waits until 10.
	arcs = 0
	IF krk > 4 THEN arcs = 1
	IF krk > 9 THEN arcs = 2
	#arcb = #stac
	IF arcs = 1 THEN #arcb = #arcb + 32
	IF arcs = 2 THEN #arcb = #arcb + 64

	' Measured longplay progression: balls stay slow; carts double at 7,
	' then return to their original speed when pairs arrive at 11. Planes
	' step up at 8 and 12. Late planes are capped for three footsteps
	' between ducks; see DESIGN.md section 34 for the playability override.
	' These are 1/64 px/frame, except opsp which counts TWO-pixel steps.
	' The plane's half-resolution accumulator keeps every byte addition
	' below 256 even during a slow update.
	obsp = 48
	ocsp = 96
	IF krk > 6 THEN ocsp = 192
	IF krk > 10 THEN ocsp = 96
	opsp = 48
	IF krk > 7 THEN opsp = 96
	IF krk > 11 THEN opsp = 132

	' HARRY'S SPEED IS IN QUARTER PIXELS, AND IT DOES NOT RAMP. It used to be
	' 2 px/frame against Kelly's 3, which sounds like a comfortable 1.5x --
	' and Kelly still lost the race to the roof by ELEVEN SECONDS, every
	' round, because the two routes are not the same length. Kelly runs
	' 7,992 px (three traverses plus the roof); Harry runs 4,104, because he
	' spawns beside floor 2's escalator and so skips a traverse. A chase
	' resolves on PATH / SPEED, and Kelly needs to be more than TWICE
	' Harry's speed before he is ahead at all. See DESIGN.md 4a.
	'
	' 1.75, AND THE NUMBER IS MEASURED, NOT GUESSED. Tracked off the
	' reference video (DESIGN.md 4a), the 2600's Kelly covers 0.40 screen
	' widths a second and its Harry 0.193 -- a ratio of 2.07. At 1.5 ours
	' was 2.67 and the crook visibly strolled. 1.75 brings it to 2.29.
	'
	' 2.0 would match the original exactly and still cannot be used, because
	' OUR routes are not the original's: Kelly's is 1.95x Harry's here, so a
	' speed ratio of 2.0 leaves him 5.2 s ahead at the escape edge -- less
	' than one beach ball (9 s). At 1.75 he is 10.1 s ahead, which absorbs a
	' hit. That figure counts the LIFT, which is on his way and carries him
	' two floors; the foot-only route is 5 s worse and is not the route
	' anybody takes.
	'
	' THE PER-KROOK DIAL IS STILL NOT HIS SPEED. It is the obstacles, which
	' is also the only dial the manual names (`obsp` above, and the ball
	' arcs). assets/checkchase.py checks all of this mechanically -- run it
	' if you touch these numbers.
	hsp64 = 57			' 0.891 px per FRAME, every Krook
	hacc = 0
	hspd = 2

	#if NES
	' NO CLS HERE, AND THIS IS THE FULL-SCREEN FLASH.
	'
	' draw_screen repaints the sky, every band and the scanner, so clearing
	' first was always redundant -- it just was not VISIBLE while text had no
	' paper, because a cleared cell then showed the black backdrop and the
	' screen went black for the frame or two before the bands landed. Now that
	' the font has a paper (see its upload) a cleared cell shows its palette's
	' index 1, so the same old CLS became a flat field of blue and green:
	' caught in an 888-frame recording as two frames where the name table is
	' all spaces and the attribute colours are still correct.
	'
	' Reported as flashes "at indeterminate intervals with nothing special
	' going on" -- the interval is a round or a screen crossing, which is not
	' special to look at.
	#else
	CLS
	#endif
	GOSUB draw_screen
	GOSUB scan_canvas
	GOSUB hud_all
	#if NES
	ASM JSR nes_fast_end
	#endif
	#lf = FRAME
	RETURN

	' ======================================================================
	' DRAWING THE STORE -- four blits, once per screen crossing
	' ======================================================================
	' This is the whole cost of the flip, and it is paid on a discrete event
	' rather than every frame. RallyX's pan repaints 576 chars every time the
	' camera moves one cell; this repaints 640 about once every two seconds
	' of running.
	' SPRITES OFF BEFORE THE BLIT, NOT AFTER IT. This routine WAITs between
	' bands -- one band a frame, because a burst of VDP writes past a few
	' dozen in one frame is silently dropped -- so painting the new screen
	' takes several frames, and for all of them the OLD screen's actors and
	' obstacles were still sitting on top of it. Following Harry through a
	' seam showed him and every cart from the floor he had just left,
	' standing on a shop that was assembling itself underneath them.
	'
	' They are put back by the normal draw on the same pass, so the crossing
	' reads as a cut rather than as a dissolve with ghosts in it.
	' EACH BAND IS FINISHED BEFORE THE FRAME IT IS DRAWN IN ENDS, and the
	' bands go TOP DOWN. Both halves of that matter.
	'
	' The blit paints the template -- shelves, pillars and all -- and the
	' radios and prizes then take out the fixtures they stand in. Those two
	' used to be four frames apart: all four bands blitted with a WAIT
	' between them, and only afterwards the clearing. So every screen change
	' showed its counters and beams for several frames and then erased them,
	' which reads as the shop flickering rather than as it being drawn.
	'
	' TOP DOWN because a band's beam tops are stamped into the SLAB ROW OF
	' THE BAND ABOVE. Going bottom-up, band 1's blit would paint over the
	' beam tops band 0 had just put there. Going top-down the band above is
	' always already drawn, so everything a band needs -- its own cells and
	' the row it borrows overhead -- is final by the time its WAIT arrives.
	'
	' `3 - dq` rather than `FOR dlv = 3 TO 0 STEP -1`: dlv is an unsigned
	' byte, so counting down past zero wraps to 255 and the loop never ends
	' (CLAUDE.md 3A).
draw_screen:
	#if NES
	ASM JSR nes_fast_begin
	' Drawing pauses sfx_tick: mute the held jump note until updates resume.
	' Keep swt/swf so the remaining warble continues after the screen is ready.
	SOUND 0,,0
	' End the current footstep instead of stretching its hiss across the redraw.
	SOUND 3,0,0
	sot = 0
	' AND BLACK BACK FOR THE STORE -- see the note in title_draw. Index 0 is
	' the universal backdrop, so the dark blue the title sets would otherwise
	' tint every outline, the HUD row and the ground under the scanner.
	'
	' A DARK BLUE BACKDROP WAS TRIED HERE, to give the sunset a fourth band
	' (see nes_inkmap in assets/nes_chr.asm). It works, and it costs the
	' escalator, the radar ground and every black outline in the store, all of
	' which ride on index 0. One sky band is not worth the store's line work.
	PALETTE 0,16			' shared GREY: buildings and pillars
	PALETTE 9,38			' lower skyline orange
	WAIT
	ASM JSR nes_attrs_begin
	#endif
	GOSUB hide_play
	GOSUB load_band
	FOR dq = 0 TO 3
		' WAIT FIRST, NOT LAST. A band is blitted and then corrected -- the
		' beam top stamped on, the pillar under a radio taken off -- and the
		' raster does not stop while that happens. Starting the burst in the
		' middle of a frame let the raster pass the band between the blit and
		' the correction, so the uncorrected version was shown for a frame:
		' at round start, after CLS, that reads as a support beam appearing
		' and being rubbed out. Beginning at vblank gives the whole burst a
		' clear run at the rows before the beam reaches them. It also still
		' gives each band its own frame, which is what stops a VDP write
		' burst past a few dozen from being silently dropped.
		WAIT
		dlv = 3 - dq
		dix = lv8(dlv)
		dix = dix + klsc
		#dta = #stix + dix
		dt = PEEK(#dta)
		#dsrc = #tsrc(dt)
		#ddst = #bdst(dlv)
		#if NES
		#ddst = #ddst + 96		' three rows down -- see the overscan note
		' Two vblanks per band: 96 then 64 bytes. Each SCREEN row
		' has its own descriptor; keep both transfers isolated.
		SCREEN stor_tpl,#dsrc,#ddst,32,3,32
		WAIT
		#dsrc = #dsrc + 96
		#ddst = #ddst + 96
		SCREEN stor_tpl,#dsrc,#ddst,32,2,32
		WAIT
		#else
		SCREEN stor_tpl,#dsrc,#ddst,32,5,32
		#endif
		' finish this band before the frame ends -- see the note above
		bt = dlv
		GOSUB beam_one
		rdall = 1
		rbn = dlv
		GOSUB radio_band
		plv = dlv
		GOSUB prize_one
	NEXT dq
	GOSUB esc_cap_draw
	GOSUB draw_car
	#if NES
	GOSUB nes_attr
	#endif
	RETURN

	' A SUPPORT BEAM HAS TO REACH THE FLOOR IT HOLDS UP, AND THAT FLOOR IS
	' NOT IN ITS OWN BAND. A beam fills its band's four air rows, so its top
	' pixel sits under the slab row of the band ABOVE -- and a slab row is
	' five pixels of bar over three of green (see SLAB), so the beam stopped
	' three pixels short of the bar on every storey. It read as a beam that
	' misses the floor, which is exactly what it was.
	'
	' It cannot be drawn into either template. The beam belongs to the band
	' below and the row belongs to the band above, and the two templates are
	' chosen independently per screen, so no template knows both. So the
	' band blits go down first and the tops are stamped afterwards, from a
	' per-template column table -- the same shape as the escalator's head cap.
	'
	' Bands 0 and 1 only. Band 2's top row is the ROOF DECK, which is grey
	' over grey with no green to bridge, and the roof itself has no band
	' above it at all.
	' BANDS 0 TO 2 -- ALL THREE SHOPPING FLOORS. It used to stop at 1,
	' because band 2's ceiling is the ROOF DECK and the deck had no green
	' under it: a beam there already ran straight into grey and needed
	' nothing. Giving the roof its three green rows (so the lift shaft stops
	' under it, like every other floor) took that away, and the top floor's
	' beams started falling three pixels short.
	'
	' So the roof gets its own version of the stamp. A beam HOLDS THE ROOF
	' UP and must reach it; the shaft merely stops beneath it.
beam_one:
	IF bt > 2 THEN RETURN		' the roof has no band above it
	bti = lv8(bt)
	bti = bti + klsc
	#bta = #stix + bti
	#btp = #stpl + PEEK(#bta) * 4.
	#btr = #bdst(bt)
	#if NES
	#btr = #btr + 8256
	#else
	#btr = #btr + 6112		' 6144 - 32: the row ABOVE the band
	#endif
	FOR btj = 0 TO 3
		btc = PEEK(#btp)
		#btp = #btp + 1
		IF btc > 0 THEN
			' STORED AS COLUMN PLUS ONE. Zero is the terminator and
			' column 0 is a real place -- the west end wall -- so the
			' raw column could not be used for both.
			btc = btc - 1
			#btw = #btr + btc
			' A WALL'S TOP IS BRICK; A PILLAR'S IS SOLID. The end walls
			' are the only beams at the extreme columns, and cutting
			' the brick pattern into the bar above them carries the
			' bond through instead of capping it with a grey block.
			btk = CH_SLABP
			IF bt = 2 THEN btk = CH_ROOFSP
			IF btc = 0 THEN
				btk = CH_SLABE
				IF bt = 2 THEN btk = CH_ROOFSE
			END IF
			IF btc = 31 THEN
				btk = CH_SLABE
				IF bt = 2 THEN btk = CH_ROOFSE
			END IF
			VPOKE #btw,btk
		END IF
	NEXT btj
	RETURN

	' THE HANDRAIL'S TOP TURN BELONGS TO THE FLOOR ABOVE. The staircase fills
	' this band's air; the rail carries on over the top of it, which puts one
	' row of cells in the storey above. It is two or three characters wide and
	' the reference crosses the floor bar in the same place, so the bar losing
	' those few pixels is the picture, not damage.
esc_cap_draw:
	FOR ec = 0 TO 2
		#eca = #stes + ec
		ecs = PEEK(#eca)
		IF ecs < 2 THEN
			ecx = 0
			ecb = 0
			IF ecs = 1 THEN
				ecx = 7
				ecb = 32
			END IF
			' FLOOR 3 CLIMBS TO THE ROOF, which is grey where a shopping
			' floor is green, so its crossing needs its own composites.
			IF ec = 2 THEN ecb = 64
			IF ecx = klsc THEN
				FOR ecr = 0 TO 1
					#ecp = #stcp
					#ecp = #ecp + ecb
					IF ecr = 1 THEN #ecp = #ecp + 16
					ecn = 0
					WHILE ecn < 8
						ecc = PEEK(#ecp)
						#ecp = #ecp + 1
						ecv = PEEK(#ecp)
						#ecp = #ecp + 1
						ecn = ecn + 1
						IF ecc > 0 THEN
							' Row 0 lands on the band above's AIR
							' (its row 3), row 1 on its FLOOR (row
							' 4). Row 1's characters carry the floor
							' colours themselves, so the bar shows
							' through instead of being erased.
							#if NES
							#ecw = 8288
							#else
							#ecw = 6144
							#endif
							#ecw = #ecw + #bdst(ec + 1)
							#ecw = #ecw + 96
							IF ecr = 1 THEN #ecw = #ecw + 32
							#ecw = #ecw + ecc
							VPOKE #ecw,ecv
						END IF
					WEND
				NEXT ecr
			END IF
		END IF
	NEXT ec
	RETURN

	' ---------------------------------------------- this screen's obstacles
	' Obstacles belong to a SCREEN BAND, not to the world, and they run only
	' while their screen is shown. That falls straight out of the flip, and
	' it is what keeps the moving-actor count at 14 instead of 96.
load_band:
	' DOES THIS KROOK GET A THIRD RADIO? Constant for the whole screen, so it
	' is asked once here rather than once per band -- and folding it into
	' `lrad` below leaves the third-radio block with a single test.
	l3rd = 0
	IF krk > 7 THEN l3rd = 1
	' THIS KROOK'S ROW OF THE LEVEL TABLE.
	'
	' The whole difficulty ramp is data now (assets/genstore.py, `stor_lvl`):
	' one byte per band per Krook, kind in bits 0-2 and "a second one here" in
	' bit 3. It used to be a ladder of `IF krk < n` gates right here, and those
	' gates could only say things about (Krook, floor, kind) -- so "this screen
	' is empty" and "this floor has a cart here and a plane there" were not
	' expressible at all, and the original does both. See DESIGN.md 0p-octies.
	'
	' Krook 12 and up reuse row 11: the measured original stops changing there.
	lrow = krk
	IF lrow > 11 THEN lrow = 11
	lrow = lrow - 1
	' row * 32, by doubling. `*` on a plain variable is a real TMS9900 MPY and
	' reading the variable back afterwards returns the product's HIGH word
	' (CLAUDE.md 3A); five adds cannot be got wrong that way.
	#lrb = lrow
	#lrb = #lrb + #lrb
	#lrb = #lrb + #lrb
	#lrb = #lrb + #lrb
	#lrb = #lrb + #lrb
	#lrb = #lrb + #lrb
	#lrb = #lrb + #stlv
	FOR llv = 0 TO 3
		lb = llv + llv			' lb = llv*2, two slots per band
		lix = lv8(llv)
		lix = lix + klsc
		' ONE BYTE PER BAND, so the band index IS the offset -- the six-byte
		' stride and the repeated-addition walk that stepped over it are both
		' gone, and with them the `FOR 1 TO 0` guard they needed.
		#loa = #lrb + lix
		lby = PEEK(#loa)
		IF krk > 16 THEN GOSUB random_get
		FOR ls = 0 TO 1
			' Slot 0 is the band's kind; slot 1 is the same kind again,
			' and only if bit 3 says this band carries two. Which kinds
			' may double, and from which Krook, is decided in the
			' generator -- radios 6, balls 9, carts 11, biplanes never.
			lk = lby AND 7
			IF ls = 1 THEN
				IF lby < 8 THEN lk = 0
			END IF
			li = lb + ls
			' (THE ARRIVAL GATES STOOD HERE and are now in the table.
			' They read `IF lk = OB_RADIO THEN / IF krk < 2 THEN
			' lk = OB_BALL`, one per kind -- a hazard that had not
			' arrived was DOWNGRADED TO A BEACH BALL rather than
			' removed, so that a floor was never empty.
			'
			' That single decision is what the reviewer reported as
			' "you put balls on every screen on the 1st and 3rd
			' floors". On Krook 1 the radio, cart and plane all became
			' balls, and floors 0 and 2 had no occupancy gate at all,
			' so both carried one on every populated screen forever.
			' It was provable from the gates, not a tuning accident.
			' The original shows a MEDIAN OF ZERO hazards on level 1.
			'
			' The generator decides arrivals now, per band, and can
			' write 0 -- which is the thing the gates could not say.)
			' (THE DOUBLING LADDER AND THE OCCUPANCY GATES STOOD HERE
			' TOO. The first was an `ldbl` threshold per kind -- radios
			' 6, balls 9, carts 11, biplanes 99 -- and the second was
			' `IF krk < 2 THEN IF llv = 1 THEN lk = 0`, plus the same
			' for the roof at 3. Both are decisions about a LEVEL, and
			' both are in the generator now, where they can be made per
			' screen as well as per floor. Bit 3 of the table byte,
			' tested above, is all that is left of the first.)
			' NO SPRITE HAZARD ON THE FLOOR THE CROOK IS STANDING ON,
			' AND THE DECISION IS MADE HERE -- once, as the screen is
			' drawn, and never revisited while it is on screen.
			'
			' It was a test in the draw loop and another in the
			' collision test, both re-evaluated every frame, so the
			' hazards came and went as Harry walked on and off the
			' screen: run him to the edge and a floor's worth of balls
			' appeared out of nothing behind him. A rule about what
			' this screen CONTAINS cannot be a per-frame question --
			' the answer changes while the player is looking at it.
			'
			' Zeroing the kind here also makes both of those tests
			' unnecessary: an obstacle that was never loaded cannot be
			' drawn and cannot hit anybody.
			'
			' Radios are exempt. They are characters rather than
			' sprites, they do not move, and a fixture the crook runs
			' past is not what this rule is about.
			IF lk <> OB_RADIO THEN
				IF hsc = klsc THEN
					IF hlv = llv THEN lk = 0
				END IF
			END IF
			obk(li) = lk
			' DOES THIS BAND CARRY RADIOS? Slot 2 is decided two
			' iterations later and `lk` is overwritten by then, so the
			' answer is remembered here -- after every gate above, so
			' it reflects what the band ACTUALLY got rather than what
			' the table asked for.
			IF ls = 0 THEN
				lrad = 0
				IF lk = OB_RADIO THEN
					IF lby > 7 THEN lrad = l3rd
				END IF
			END IF
			' A RADIO NEEDS A CELL, NOT A PIXEL, because it is drawn as
			' characters. Divided by repeated subtraction: `/` compiles
			' to a real TMS9900 DIV (CLAUDE.md 3A), and this runs once
			' per screen where the divide would run per obstacle -- so
			' the loop is the cheaper of the two, and the only one that
			' cannot be got wrong by a rounding rule.
			obc(li) = 0
			' PER KIND, not one global speed (see start_krook).
			' THE SPEED IS A PROPERTY OF THE KIND, and obs() only ever
			' held a copy of it -- set from the kind here, zeroed for a
			' radio below, and read in one place. upd_obst derives it
			' from obk() instead, which is 8 bytes of RAM back and one
			' fewer thing that can disagree with itself.
			' THEY COME FROM THE FAR SIDE. Kelly walked into this screen
			' from one edge, so the obstacles start at the OTHER edge and
			' run toward him. Crossing a seam then always presents an
			' ONCOMING stream, never a set of backs he has to catch up
			' with -- and it means the direction he is travelling is
			' always the direction the danger comes from.
			'
			' The table's x becomes a stagger from that edge rather than
			' an absolute position, and the slot index spreads them out
			' so they arrive in sequence instead of as one wall.
			'
			' THE SECOND ONE IS A FIXED DISTANCE BEHIND THE FIRST, AND
			' THAT DISTANCE IS SET BY THE JUMP.
			'
			' It used to be `(lx AND 63) + 64` -- a masked byte out of
			' the placement table plus a constant -- so the gap between
			' the two hazards was whatever those two bytes happened to
			' differ by. Measured across the five populated screens it
			' came out 46, 46, 70, 70, 70 px. Screens 2 and 4 flank the
			' elevator, so the store had a visibly tighter pair on one
			' side of it than the other, which is exactly how it was
			' reported from play.
			'
			' Both numbers are too small, which is the real fault. Kelly
			' closes on an oncoming hazard at (KWALK64 + its speed)/64
			' px a FRAME, and the jump is airborne 28 frames, so a jump
			' eats 82 px of closing distance at the fastest hazard. At
			' 46 or 70 there is NO screen where he can land between the
			' two: he clears the first and comes down on the second.
			'
			' HAZGAP is that distance with margin, and it agrees with
			' the original to within 4 px (see the CONST). The pairing
			' is now a fact about the jump rather than an accident of
			' two bytes. assets/checkspace.py measures it and fails the
			' build.
			' THE SECOND SLOT IS MEASURED FROM THE FIRST, not from its
			' own table byte. Adding HAZGAP to its own `lx AND 63` would
			' still leave the GAP varying by up to 63 px between screens
			' -- the same fault in a politer form, and the reason the two
			' sides of the elevator differed in the first place. Holding
			' slot 0's stagger and adding to that makes the gap exactly
			' HAZGAP on every screen, while slot 0 still lands wherever
			' the table puts it, so the placement variety is untouched.
			' DERIVED FROM THE BAND, not stored. The table used to carry
			' an x byte per slot; slot 1's was ignored outright (it is
			' `stg0 + HAZGAP`) and slot 0's only reached the game as its
			' low six bits. `lix` is the band index, already in hand,
			' and three of it spreads the thirty-two bands across the
			' range without lining neighbouring screens up.
			stag = lix + lix
			stag = stag + lix
			stag = stag AND 63
			' NARROW THE JITTER ONLY ONCE A FLOOR CAN BE PAIRED. The
			' pair spans HAZGAP and still has to leave the player his
			' reaction distance at the entry wall, which leaves 16 px
			' to slide in; before Krook 6 nothing is paired, so slot 0
			' keeps the full range. Krook 6 is the FIRST doubling of any
			' kind (radios) -- see the generator's DOUBLE table.
			IF krk > 5 THEN stag = stag AND HAZMASK
			IF ls = 0 THEN stg0 = stag
			IF ls = 1 THEN stag = stg0 + HAZGAP
			IF entdir = 0 THEN
				obd(li) = 0			' from the EAST, heading west
				obx(li) = 240 - stag
			ELSE
				obd(li) = 1			' from the WEST, heading east
				obx(li) = stag
			END IF
			obh(li) = 0
			' THE BALL IS ON THE GROUND WHEN HE GETS TO IT.
			'
			' The bounce phase used to be `lx AND 31` -- a byte out of
			' the placement table, which is to say arbitrary. Run onto
			' a screen and the first ball might be at the bottom of its
			' arc, where a jump clears it, or at the top, where it has
			' to be ducked, and nothing on the way in told you which.
			' Sometimes you could keep running and jump it; sometimes
			' the same approach at the same speed could not be jumped
			' at all. That is not difficulty, it is a coin toss.
			'
			' So the phase is worked BACKWARDS from the meeting. He
			' closes 4 px a pass and the ball 2, so they meet in
			' (gap / 6) passes; the phase advances one a pass and wraps
			' at 32, so seeding it with the NEGATIVE of that lands it on
			' phase 0 -- the ground -- exactly as they arrive.
			'
			' The gap is the same either way round: he enters at one
			' wall and the ball starts `stag` in from the other, so it
			' is 232 - stag whichever direction the floor runs.
			'
			' It stays forgiving rather than exact. The arc is flat near
			' the bottom, so anything within eight passes either side is
			' still under the jump; and it only holds for an unbroken
			' run, which is the case the player is entitled to read off
			' the screen. Duck, stop or take a hit and everything after
			' is out of step again -- which is the game.
			' obp is a BALL-only field: upd_obst reads it under an
			' IF uk = OB_BALL and nothing else touches it, and every
			' ball has it computed below. It was seeded here from a
			' table byte that no longer exists, and for anything but
			' a ball that seed was never read.
			IF lk = OB_BALL THEN
				obg = 232 - stag
				GOSUB ball_phase
				' A TALL BALL MEETS HIM AT ITS APEX, NOT AT ITS
				' FOOT -- which is the whole difference between a
				' ball you jump and a ball you duck.
				'
				' The seeding above lands the ball on phase 0, the
				' ground, exactly as he arrives. For a short ball
				' that is the point: it is the frame a jump clears,
				' and it is deterministic rather than a coin toss.
				' Applied to the TALL arcs it hands out a free jump
				' every single time -- reported from play as "it is
				' easy to just keep running and jump over it", and
				' the apex had nothing to do with it. Raising the
				' arc alone would not have touched this.
				'
				' Half a cycle later is the apex, so the same
				' deterministic seeding puts the ball at its
				' highest point on arrival instead. It stays
				' readable on the approach -- tall ball, duck --
				' and the answer is simply the other one.
				IF arcs > 0 THEN
					obq = obq + 16
					IF obq > 31 THEN obq = obq - 32
				END IF
				obp(li) = obq
			END IF
			obht(li) = 0
			' FLIES FOUR PIXELS HIGHER THAN IT USED TO, 20 rather
			' than 16 above the slab. coll_obst's ohb/oht moved with
			' it -- art and hitbox that disagree mean being hit by
			' the air under a plane that visibly passed over.
			IF lk = OB_PLANE THEN obh(li) = 20
			IF lk = OB_RADIO THEN
				' PLACED, NOT STAGGERED. A radio does not move, so
				' the oncoming-stream stagger the rolling hazards
				' use says nothing about it -- it just puts a
				' fixture at an arbitrary offset. The original
				' CENTRES a lone one and SPLITS a pair
				' symmetrically about the centre; measured off the
				' reference, two sit at 0.26 and 0.68 of the
				' screen (midpoint 0.47) and one sits near the
				' middle.
				'
				' A RACK OF THREE, AND THE REST IS ARITHMETIC.
				' The positions are columns 7, 15 and 23 -- eight
				' apart -- and the pixel x is just the column times
				' eight: 56, 120, 184, midpoint 128, dead centre.
				' So the only thing to decide is WHICH of the three
				' this radio takes, and both numbers fall out of
				' it. A lone radio takes the middle, a pair takes
				' the ends, three fill the rack.
				'
				' This was three literal x values chosen by a
				' nest of cases, and then a runtime DIVIDE -- by
				' repeated subtraction, up to fifteen laps -- to
				' recover the column from the pixel. Both are the
				' same fact written twice: the pixels were always
				' multiples of eight because they were always
				' columns. rad_col existed solely for this call and
				' is gone with it.
				lrp = 2
				IF ls = 0 THEN
					lrp = 0
					IF lby < 8 THEN lrp = 1
				END IF
				lrc = lrp * 8
				lrc = lrc + 7
				obc(li) = lrc
				obx(li) = lrc * 8
			END IF
		NEXT ls
		' ------------------------------------------- the THIRD radio
		' Past the two table slots the band has one more, at 8+llv, and
		' it is A RADIO OR NOTHING. Its kind does NOT come from the
		' table: the two bytes for slot 2 are still there and still
		' skipped, so the six-byte stride and every placement in
		' store.bas are untouched.
		'
		' It is synthesised from the band's own slot 0 instead -- a
		' third radio appears only where that band already has radios,
		' which is what "a floor carries one, two or three of them"
		' means. Reading a kind out of the table here would have let a
		' third BALL through, and a third ball is a fifth sprite on the
		' scanline, the one thing the two-slot cap exists to prevent.
		'
		' Krook 8, measured: assets/ref2600/hazards.md counts the
		' original's radios at three fixed positions and finds the third
		' arriving two rounds after the second.
		'
		' ONLY THE FIELDS THAT ARE EVER READ BACK are written. obd, obh,
		' obp and obc are write-only at 8-11 -- draw_obst and the
		' obstacle update both stop at 7, and coll_obst reads obh only
		' for a BALL, which this slot can never hold. obht IS read: it
		' is the hit refractory, and a stale one carried across a screen
		' change would eat the first hit.
		li = 8 + llv
		obk(li) = 0
		obht(li) = 0
		IF lrad = 1 THEN
			obk(li) = OB_RADIO
			' THE MIDDLE OF THE THREE. Slots 0 and 1 already sit at
			' 56 and 184 once radios double, so the third takes the
			' centre the LONE radio uses: 64 px between neighbours,
			' against the 49 px a jump needs to land between two
			' STATIC hazards. Evenly spaced and symmetric about the
			' centre, which is how the original places its three.
			obx(li) = 120
			' Column 15 and pixel 120: rack position 1, the same
			' middle slot a LONE radio takes. Constants, because
			' unlike slots 0 and 1 this one has no other option.
			obc(li) = 15
		END IF
	NEXT llv
	RETURN

ball_phase:
	obq = 0
bp_loop:
	IF obg < 6 THEN GOTO bp_done
	obg = obg - 6
	obq = obq + 1
	IF obq > 31 THEN obq = 0
	GOTO bp_loop
bp_done:
	IF obq > 0 THEN obq = 32 - obq
	RETURN

	' ------------------------------------------------- collectibles as CHARS
	' Not sprites: a band already carries Kelly plus three obstacles, which is
	' exactly four per scanline, and the VDP drops the fifth outright. A prize
	' that vanishes when the floor gets busy would read as a scoring bug.
prize_one:
	pix = lv8(plv)
	pix = pix + klsc
	#pca = #stco + pix
	#pca = #pca + pix		' 2 bytes per band
	pk = PEEK(#pca)
	#pcb = #pca + 1
	pc = PEEK(#pcb)
	' already collected this Krook?
	pby = plv
	pbi = klsc
	pmk = msk(pbi)
	IF takn(pby) AND pmk THEN pk = 0
	cok(plv) = pk
	coc(plv) = pc
	IF pk > 0 THEN
		' TWO BY TWO, standing on the slab: band rows 2 and 3, the
		' same two the radios use. One character could not say
		' "money bag" rather than "yellow blob", and everything
		' else on the floor is sixteen pixels.
		' WHICH BAND THE ERASE ROUTINES ARE WORKING IN. On the NES they
		' answer from the template and the pillar table instead of
		' reading the PPU, and neither lookup can be done without the
		' band. It is set here rather than passed, because CVBasic has
		' no parameters -- and it must be set at EVERY caller of
		' wall_clear, beam_clear or wipe_shelf, which is this routine
		' and radio_band.
		#if NES
		nbl = plv
		#endif
		#if NES
		#pva = 8288
		#else
		#pva = 6144
		#endif
		#pva = #pva + #bdst(plv)
		#pva = #pva + 64		' row 2 of the band
		#pva = #pva + pc
		' AND THE FIXTURE BEHIND IT GOES AWAY, for the same reason
		' a radio's does: a pillar fills all four air rows, so a
		' prize on one would leave its top half hanging above.
		GOSUB fixture_clear
		pch = CH_BAGTL
		IF pk = 2 THEN pch = CH_CASETL
		VPOKE #pva,pch
		pch = CH_BAGTR
		IF pk = 2 THEN pch = CH_CASETR
		#pvb = #pva + 1
		VPOKE #pvb,pch
		pch = CH_BAGBL
		IF pk = 2 THEN pch = CH_CASEBL
		#pvb = #pva + 32
		VPOKE #pvb,pch
		pch = CH_BAGBR
		IF pk = 2 THEN pch = CH_CASEBR
		#pvc = #pvb + 1
		VPOKE #pvc,pch
	END IF
	RETURN

	' ----------------------------------------------------- the elevator car
	' The car is 4 chars wide and 3 tall -- no sprite here can be that, and
	' it does not need to be, because it only ever occupies whole cells.
draw_car:
	IF klsc <> 3 THEN RETURN
	#if NES
	' Twelve row descriptors total 48 tiles / 1272 copy cycles.
	' Isolate them from radar, fixtures and animated CHR traffic.
	WAIT
	#endif
	FOR clv = 0 TO 2
		' 0 shut, 1 part-open, 2 open -- and only ONE floor is ever anything
		' but shut, because there is only one car.
		cst = 0
		IF clv = elvl THEN cst = eldp
		#if NES
		#cva = 8288
		#cva = #cva + #bdst(clv)
		#cva = #cva + ELCOL
		#ddst = #cva - 8192		' SCREEN takes a name-table offset
		#dsrc = cst * 16.
		SCREEN lift_nes_cells,#dsrc,#ddst,4,4,4
		#else
		FOR crw = 0 TO 3
			#cva = 6144
			#cva = #cva + #bdst(clv)
			IF crw > 0 THEN #cva = #cva + 32
			IF crw = 2 THEN #cva = #cva + 32
			IF crw = 3 THEN #cva = #cva + 64
			#cva = #cva + ELCOL
			FOR ccl = 0 TO 3
				GOSUB car_cell
				VPOKE #cva,ccw
				#cva = #cva + 1
			NEXT ccl
		NEXT crw
		#endif
	NEXT clv
	#if NES
	WAIT
	#endif
	RETURN

	' ONE CELL OF THE DOORWAY, from its column (ccl 0-3), its band row
	' (crw 0-3) and the door state (cst). Four columns and four rows, so
	' sixteen cells, and the three interesting things about a cell are all
	' edges: column 0 and column 3 carry the JAMB, row 0 carries the LINTEL
	' and row 3 the SILL.
	'
	' THE SILL IS REVEALED AS THE DOORS PART, which falls out of this rather
	' than being arranged: shut, every cell is plain door and there is no
	' sill to see; part-open, only the middle two columns show car and sill;
	' open, all four do. A sill sitting under a shut door would be a ledge
	' with nothing behind it.
	'
	' Nested IFs, never `ccl > 0 AND ccl < 3` -- the 9900 backend miscompiles
	' a compare-AND-compare (CLAUDE.md 3A).
car_cell:
	#if NES
	' Native tiles share the same three door states and collision geometry.
	ccw = PEEK(VARPTR lift_nes_cells(0) + cst * 16. + crw * 4. + ccl)
	RETURN
	#else
	ccw = CH_EDOOR
	' THE SILL IS THERE WHETHER THE DOORS ARE OR NOT. Set before the door
	' states so a shut door gets it, and so do the two OUTER columns of a
	' part-open one -- which the cst=1 branch below never touches. The step
	' is then continuous across all four columns of the opening on every
	' floor, including the three the car is not on. It spans the opening and
	' not the jambs: EJAMBL/EJAMBR sit in the wall column either side and
	' stand on the floor beside the threshold, which is where a door post
	' goes.
	IF crw = 3 THEN ccw = CH_EDOORS
	' PART-OPEN: the middle two columns are car, the outer two are still door.
	' Identical to the open state below except for which columns it covers,
	' which is what a door sliding back into its pockets looks like -- and it
	' is only expressible now that the jambs have moved out into the wall and
	' left all four doorway columns free.
	IF cst = 1 THEN
		IF ccl > 0 THEN
			IF ccl < 3 THEN
				ccw = CH_ECAR
				IF crw = 0 THEN ccw = CH_ECART
				IF crw = 3 THEN ccw = CH_ECARS
			END IF
		END IF
	END IF
	IF cst = 2 THEN
		ccw = CH_ECAR
		IF crw = 0 THEN ccw = CH_ECART
		IF crw = 3 THEN ccw = CH_ECARS
	END IF
	RETURN
	#endif

	' ======================================================================
	' INPUT
	' ======================================================================
read_input:
	inl = 0
	inr = 0
	inu = 0
	ind = 0
	inb = 0
	IF cont1.left THEN inl = 1
	IF cont1.right THEN inr = 1
	IF cont1.up THEN inu = 1
	IF cont1.down THEN ind = 1
	IF cont1.button THEN inb = 1
	#if NES
	' EITHER FIRE BUTTON JUMPS ON THE NES: cont1.button is B, cont1.button2 A.
	' One inb for both, so holding one and pressing the other is still the
	' same held button to jrel, not a second jump.
	IF cont1.button2 THEN inb = 1
	#endif
	' A direction the title measured as stuck is the ALPHA LOCK key, not the
	' player. Dropping it here rather than at each use means duck, elevator
	' entry and elevator exit all get the same treatment automatically.
	RETURN

	' ======================================================================
	' KELLY
	' ======================================================================
move_kelly:
	' --- riding: no input, invincible, and the ride finishes itself
	IF klst = ST_ESC THEN
		' HE IS STANDING ON A STEP, so he moves at the STEP's rate: 2 px
		' across and 1 up PER PASS -- the staircase's own slope, and exactly
		' what one phase of esc_tick moves the pattern by.
		'
		' NOT `fdv`, WHICH IS THE WHOLE POINT. Everything else in this loop
		' is paced by the frame delta, and pacing him that way too made him
		' outrun the steps the moment a pass cost more than one frame: his
		' feet started planted on a tread and ended floating above it.
		' Pacing the ANIMATION by fdv instead is worse -- four phases cannot
		' be stepped by 2 or 3 without aliasing, and the staircase runs
		' backwards (see esc_tick). The only arrangement that cannot drift
		' is the one where both are driven by the same fixed step, so the
		' rider is clocked by the pass, like the steps he is standing on.
		'
		' THE FIRST FEW PASSES ARE THE STEP ON. Walking on, his feet are on
		' the floor and the bottom tread is 4 to 7 px above them, so he
		' climbs at 2 px a pass until he catches it (the tread is rising at
		' 1, so the gap closes at 1 a pass) and then rides with it. Jumping
		' on he lands ON a tread, so eson is 0 and this never runs.
		IF esy < eson THEN esy = esy + 1
		esy = esy + 1
		IF esxr = 1 THEN klx = klx + 2 ELSE klx = klx - 2
		IF esy >= ESCRISE THEN
			klv = klv + 1
			klst = ST_RUN
			IF esxr = 1 THEN klx = ESCHXE ELSE klx = ESCHX
		END IF
		RETURN
	END IF
	IF klst = ST_ELEV THEN
		klv = elvl
		IF elst = 0 THEN
			IF ind = 1 THEN
				klst = ST_RUN
				kjh = 0
			END IF
		END IF
		RETURN
	END IF


	' --- jumping: the arc is a table, so the apex is exactly 14
	IF klst = ST_JUMP THEN
		' (`kjp = kjh` stood here, saving the previous jump height for a
		' rising/falling test that no longer exists. CVBasic itself has
		' been printing "variable 'KJP' assigned but never read" on every
		' build since -- a dead store the compiler was pointing at, paid
		' for once per frame of every jump.)
		kjf = kjf + fdv
		IF kjf > 29 THEN
			kjf = 0
			kjh = 0
			klst = ST_RUN
		ELSE
			kjh = jarc(kjf)
		END IF
	END IF

	' --- starting a jump. A RUNNING jump is the same arc with the
	'     horizontal speed kept, which is what the manual describes.
	IF klst = ST_RUN THEN
		IF inb = 1 THEN
			IF jrel = 1 THEN
				' LATCH THE ARC'S DIRECTION HERE, once, and fly
				' it -- see the note over the running block.
				kjdx = 0
				IF inr = 1 THEN kjdx = 1
				IF inl = 1 THEN kjdx = 2
				klst = ST_JUMP
				kjf = 1
				kjh = jarc(1)
				jrel = 0
				sfj = 1
				' HE HAS NOT BEEN OVER A FLIGHT YET. esyp is
				' what tells a landing from a walk UNDER the
				' stairs -- see try_esc.
				esyp = 0
			END IF
		END IF
	END IF
	IF inb = 0 THEN jrel = 1

	' --- ducking. Only from the ground, and it costs horizontal movement --
	'     it is a height change, not a dodge.
	IF klst = ST_RUN THEN
		IF ind = 1 THEN klst = ST_DUCK
	END IF
	IF klst = ST_DUCK THEN
		IF ind = 0 THEN klst = ST_RUN
		RETURN
	END IF

	' --- entering the elevator
	IF klst = ST_RUN THEN
		IF inu = 1 THEN GOSUB try_elev
	END IF
	IF klst = ST_ELEV THEN RETURN

	' --- running
	' THE END WALLS ARE MOVEMENT LIMITS, NOT A CLAMP APPLIED AFTERWARDS.
	'
	' They used to be the latter, and that is the whole bug: on screen 7 Kelly
	' walked on to x = 254, the crossing routine then noticed there was no
	' screen 8 and set him to 232 -- a 22 px snap BACKWARDS. He reached the
	' wall and was thrown off it. Testing the limit BEFORE the step means he
	' arrives at the wall and stays there, which is what a wall does.
	' IN THE AIR HE IS BALLISTIC. The horizontal direction is fixed at
	' take-off and the stick is ignored until he lands: steering in mid-air
	' is not a jump, it is flight, and it also let him flip which way he was
	' facing halfway through an arc. kjdx is 0 for a standing jump, 1 for a
	' running one to the right, 2 to the left.
	IF klst = ST_JUMP THEN
		inl = 0
		inr = 0
		IF kjdx = 1 THEN inr = 1
		IF kjdx = 2 THEN inl = 1
	END IF

	' HIS STEP FOR THIS PASS, IN WHOLE PIXELS. Computed whether or not he is
	' moving: the accumulator drains in the same pass it fills, so standing
	' still banks nothing and he cannot lurch on the first pass of a walk.
	pacc = kacc
	psp64 = KWALK64
	GOSUB pace_step
	kacc = pacc
	kspd = pspd

	kmv = 0
	IF inl = 1 THEN
		kldir = 0
		kmv = 1
		IF klsc = 0 THEN
			IF klx > XWALW THEN
				kroom = klx - XWALW
				IF kroom < kspd THEN klx = XWALW ELSE klx = klx - kspd
			END IF
		ELSE
			IF klx < kspd THEN
				GOSUB cross_west
			ELSE
				klx = klx - kspd
			END IF
		END IF
	END IF
	IF inr = 1 THEN
		kldir = 1
		kmv = 1
		IF klsc = 7 THEN
			IF klx < XWALL THEN
				kroom = XWALL - klx
				IF kroom < kspd THEN klx = XWALL ELSE klx = klx + kspd
			END IF
		ELSE
			kroom = 255 - klx
			IF kroom < kspd THEN
				GOSUB cross_east
			ELSE
				klx = klx + kspd
			END IF
		END IF
	END IF
	IF kmv = 1 THEN
		' THE FIRST STEP OFF THE MARK IS ALWAYS HEARD. sfw is a distance --
		' a step every fifteen pixels -- so a short tap of the stick moved
		' him a few pixels and made NO sound at all. That does not read as
		' a short step, it reads as the controls being ignored, and it is
		' worst exactly where a player taps rather than holds: lining up a
		' jump, or edging around a hazard.
		'
		' Priming the accumulator to the threshold makes the very next pass
		' fire. It does not cheat the RATE: the trigger subtracts fifteen
		' rather than zeroing, so the pixels actually travelled still carry
		' into the following step and a held run comes out at 6.9 a second
		' either way.
		IF kmvl = 0 THEN sfw = 15
		' AN ODOMETER, NOT A CLOCK -- pixels travelled, exactly like
		' Harry's hanim. It counted PASSES once, which made his legs cycle
		' slower on the escalator screens while he still ran at the same
		' speed; that was fixed by counting the frame DELTA instead, which
		' traded one mismatch for another -- his legs then kept wall-clock
		' time while his body still moved once per pass, so his stride
		' slipped against the ground whenever the loop was busy.
		'
		' Distance settles it. A pose per 8 px at any frame rate, and a
		' footstep is a stride rather than a tick.
		kanim = kanim + kspd
		sfw = sfw + kspd
	END IF
	' Whether he moved THIS pass, for the test above to compare against next
	' pass. Set unconditionally and after the block, so a pass spent standing
	' still re-arms the first step for whenever he sets off again.
	kmvl = kmv

	' --- boarding an escalator happens by TOUCHING it, per the manual
	IF klst = ST_RUN THEN GOSUB try_esc
	IF klst = ST_JUMP THEN GOSUB try_esc
	RETURN

	' ---------------------------------------------------- screen crossings
	' EIGHT PIXELS OF HYSTERESIS. Landing on x = 0 after crossing east would
	' put Kelly one step from re-crossing, and the store would re-blit every
	' frame at the seam. Landing on 8 makes the seam four frames of running
	' wide in each direction.
	' THE STORE HAS WALLS. Clamping to 255 put Kelly's 16 px sprite entirely
	' past the right edge of the screen -- he vanished, and since nothing
	' moved him back it read as having walked out of the world and got stuck.
	' 232 leaves him standing against the wall the end templates now draw.
cross_east:
	IF klsc = 7 THEN
		klx = 232
		RETURN
	END IF
	klsc = klsc + 1
	klx = 8
	entdir = 0			' he entered at the WEST edge heading east,
					' so the obstacles come from the east
	GOSUB draw_screen
	#if NES
	ASM JSR nes_fast_end
	#endif
	RETURN

cross_west:
	IF klsc = 0 THEN
		klx = 8
		RETURN
	END IF
	klsc = klsc - 1
	klx = 247
	entdir = 1			' entered at the EAST edge heading west
	GOSUB draw_screen
	#if NES
	ASM JSR nes_fast_end
	#endif
	RETURN

	' ------------------------------------------------------------ escalator
	' ONE working escalator per floor, at that floor's alternating end --
	' west, east, west. An escalator drawn where none works would be a step
	' the player runs to and nothing happens.
	' ESCALATORS RUN BOTH WAYS. Stand at the foot and you are carried up;
	' stand at the head of the flight that arrives from the floor below and
	' you are carried down. It is one staircase used from either end, not two
	' -- which is also why the down zone on a floor is the UP zone of the
	' floor beneath it, offset by one band.
	' UP ONLY. Riding down was built at one point and has been taken out
	' again at the reviewer's direction -- these only ever climb.
	'
	' Losing it also removed the re-board lock, which existed solely because
	' stepping off at the head put you inside the zone that rode the same
	' flight back down. With no down ride there is no such zone: a floor's
	' escalator is at the opposite end from the one below it, so arriving at
	' the top of one never lands you on the foot of another.
try_esc:
	IF klv = 3 THEN RETURN			' the roof climbs nowhere
	#esa = #stes + klv
	esd = PEEK(#esa)
	IF esd = 255 THEN RETURN
	kcx = klx + 8
	' HOW FAR ALONG THE FLIGHT HE IS, measured from its head, in the flight's
	' own x. A step's centre sits at 8 x its index, so the bottom step (9)
	' owns 68..76, the one above it 60..68, and so on up. Both directions
	' land on the same numbers because the east flight is the west one
	' mirrored. The `+ escp` terms are the animation: the whole staircase
	' slides 2 px along and 1 px up per phase, and a rider who ignores that
	' boards up to 3 px out of register and drifts for the whole ride.
	IF esd = 0 THEN
		IF klsc <> 0 THEN RETURN
		esw = kcx + escp
		esw = esw + escp
		' left of the head this underflows, which the range tests below
		' catch: it comes out around 240, not around 0
		esw = esw - 27
	ELSE
		IF klsc <> 7 THEN RETURN
		esw = 228
		esw = esw + escp
		esw = esw + escp
		IF kcx > esw THEN RETURN
		esw = esw - kcx
	END IF

	' --- WALKING ON. The whole foot of the flight boards, as it always did,
	'     and it is always the bottom step: he is on the floor, and the
	'     bottom step is the only one his feet can reach from there.
	IF klst = ST_RUN THEN
		IF esw > 86 THEN RETURN
		IF esw < 60 THEN RETURN
		esy0 = 4
		esy0 = esy0 + escp
	ELSE
		' --- COMING DOWN ON IT. The arc is allowed to finish and the
		'     staircase is simply what he lands on. This used to share
		'     the walking path, which boarded the instant he entered
		'     the foot's 24 px zone: that zeroed his height in mid-air
		'     and dropped him at the bottom of the flight, so a jump
		'     aimed at the steps was cut short every time.
		'
		'     Only the bottom three steps are in reach of a 14 px apex
		'     at 4 px a step, so this is a ladder, not a divide.
		IF esw > 76 THEN RETURN
		' THE SURFACE UNDER HIM, ANYWHERE ON THE FLIGHT -- not just the
		' bottom three treads. A 14 px apex can only LAND on 4, 8 and 12,
		' which is why the ladder used to stop there, and that is what let
		' an arc go through the staircase: it flew over those three and
		' met the riser of the fourth, at 16, which is above the apex and
		' cannot be cleared. Nothing was watching that far up the flight,
		' so he passed from above the treads to below them and came down
		' on the floor underneath. Reported from play as "I was able to
		' jump through the escalator", and rare because it needs a
		' launch inside a 40 px band.
		esy0 = 4
		IF esw < 68 THEN esy0 = 8
		IF esw < 60 THEN esy0 = 12
		IF esw < 52 THEN esy0 = 16
		IF esw < 44 THEN esy0 = 20
		IF esw < 36 THEN esy0 = 24
		IF esw < 28 THEN esy0 = 28
		IF esw < 20 THEN esy0 = 32
		IF esw < 12 THEN esy0 = 36
		IF esw < 4 THEN esy0 = 40
		esy0 = esy0 + escp
		' ABOVE THE SURFACE: not a landing, but remember that he was up
		' there. This is the whole state the rule needs.
		IF kjh > esy0 THEN
			esyp = 1
			RETURN
		END IF
		' AT OR BELOW IT, AND HE HAS BEEN ABOVE IT -- so he has arrived on
		' the staircase from outside, either by falling onto a tread or by
		' running into a riser on the way up. Both are landings.
		'
		' THE OLD TEST WAS "he must be coming down", and that is what is
		' gone. It is true of the ordinary case and false of the one that
		' broke: a riser is hit while still RISING. Descent was never the
		' point -- having been outside the staircase is.
		'
		' AT OR BELOW IT AND NEVER ABOVE IT is the floor beneath the
		' flight, which is walkable and always was. esyp = 0 leaves it
		' alone, so a jump taken under the stairs stays under them.
		IF esyp = 0 THEN RETURN
	END IF
	GOSUB esc_ride
	RETURN

	' HE STANDS ON THE STAIRS, IN A SLOT HE BORROWS.
	'
	' hsw is which art is resident: 0 running, 1 standing-right, 2
	' standing-left. Both routines return immediately when nothing has to
	' change, so a ride costs one set of copies rather than one per pass.
	'
	' THE FACING COMES FROM THE FLIGHT, NOT FROM hdir. Riding UP he travels
	' towards the flight's head -- west for a west flight -- and riding DOWN
	' he travels the other way along the same staircase, so the direction is
	' the pair (hst, hesd) and not either one alone. hdir is set from it here
	' so the FACE, which is not borrowed, agrees with the body.
	'
	' Nested IFs rather than `hst = 1 AND hesd = 1`: CVBasic's 9900 backend
	' miscompiles a compound comparison (CLAUDE.md 3A).
esc_stand:
	hsd = 0
	IF hst = 1 THEN
		IF hesd = 1 THEN hsd = 1
	END IF
	IF hst = 2 THEN
		IF hesd = 0 THEN hsd = 1
	END IF
	hdir = hsd
	hsd = hsd + 1
	IF hsw = hsd THEN RETURN
	hsw = hsd
	#if NES
	' THE SAME SWAP, THROUGH THE NMI QUEUE INSTEAD OF A BLANKED SCREEN.
	#nsrc = VARPTR spr_hstand(0)
	IF hsd <> 2 THEN #nsrc = VARPTR spr_hstandl(0)
	GOSUB nes_swp16
	#else
	IF hsd = 2 THEN
		DEFINE SPRITE 18,4,spr_hstand
	ELSE
		DEFINE SPRITE 18,4,spr_hstandl
	END IF
	#endif
	RETURN

	' AND THE RUN GOES BACK. Called when he steps off, and again from
	' start_krook -- a round can end while he is still on a flight, and a
	' borrowed slot nobody gave back would put a standing Harry into the
	' middle of the next round's run cycle. Same shape as snd_off: the
	' routine that stops a thing has to run on every path out, not just the
	' tidy one.
esc_run:
	IF hsw = 0 THEN RETURN
	hsw = 0
	#if NES
	' spr_harry, not spr_hbod4: the first 128 bytes are the same bodies, and
	' nes_chrq merges the stripes (128 bytes on) into them when it sees it.
	#nsrc = VARPTR spr_harry(0)
	GOSUB nes_swp16
	#else
	DEFINE SPRITE 18,4,spr_hbod4
	#endif
	RETURN

	' ------------------------------------------------------ getting on one
	' ONE ROUTINE FOR BOTH WAYS ON, because everything follows from esy0 --
	' the height above this floor of the step being boarded. The staircase is
	' a straight line, so a step 4 px higher is 8 px further along it:
	'
	'     west  klx = 99 - 2*esy0        east  klx = 140 + 2*esy0
	'
	' Walking on, the feet are still on the floor and have to climb onto that
	' step, so the ride starts at 0 and `eson` runs the catch-up. Jumping on,
	' he is already at the step's height, so it starts there with none.
esc_ride:
	kjh = 0
	esy = esy0
	eson = 0
	' WALKING ON is exactly "klst is still ST_RUN", tested before it is
	' changed below -- no separate flag needed.
	IF klst = ST_RUN THEN
		esy = 0
		eson = esy0 + esy0
	END IF
	klst = ST_ESC
	esxr = esd			' esd is already 0 west / 1 east
	klx = 99 - esy0 - esy0
	IF esd = 1 THEN klx = 140 + esy0 + esy0
	RETURN

	' ------------------------------------------------------------- elevator
	' The car serves floors 1-3 and NOT the roof. If it reached the roof it
	' would replace the whole climb and the three traverses would mean
	' nothing. It is the only way DOWN, and the only shortcut.
try_elev:
	IF klsc <> 3 THEN RETURN
	IF klv > 2 THEN RETURN
	IF elst <> 0 THEN RETURN		' doors only open when stopped
	IF klv <> elvl THEN RETURN
	kcx = klx + 8
	IF kcx < ELXL THEN RETURN
	IF kcx > ELXR THEN RETURN
	klst = ST_ELEV
	kjh = 0
	klx = 120
	sfe = 1
	RETURN

	' ======================================================================
	' THE ELEVATOR CAR
	' ======================================================================
upd_elev:
	elt = elt - fdv
	IF elt > 200 THEN elt = 0		' 8-bit underflow guard
	' THE DOORS: 0 shut, 1 part-open, 2 open. Redrawn ONLY when the phase
	' actually changes, so the whole animation costs four short VDP bursts
	' per stop instead of one every frame.
	elph = 0
	IF elst = 0 THEN
		elph = 2
		IF elt < ELDOOR THEN elph = 1
		IF elt > ELOPEN THEN elph = 1
	END IF
	IF elph <> eldp THEN
		eldp = elph
		IF klsc = 3 THEN GOSUB draw_car
	END IF
	IF elt > 0 THEN RETURN
	IF elst = 0 THEN
		elst = 1
		elt = ELMOVE
		IF klsc = 3 THEN GOSUB draw_car
		RETURN
	END IF
	' arrived
	IF eldn = 0 THEN
		elvl = elvl + 1
		IF elvl >= 2 THEN eldn = 1
	ELSE
		elvl = elvl - 1
		IF elvl = 0 THEN eldn = 0
	END IF
	elst = 0
	elt = ELWAIT
	IF klsc = 3 THEN GOSUB draw_car
	RETURN

	' THE VICTROLA, AS CHARACTERS. It never moves, so a sprite spent a
	' scan-line slot on something that can be painted once when the screen is
	' drawn -- and at one 16x16 sprite it could only ever be one colour and
	' one size. Four cells is twice the area for no sprite at all.
	'
	' It stands ON the slab, so it fills the band's rows 2 and 3; row 4 is
	' the floor bar itself -- and a PRIZE uses those same two rows.
	'
	' THEY CAN SHARE A BAND, AND THE CLAIM THAT USED TO BE HERE WAS WRONG.
	' It said the two never share a screen because "genstore keeps prizes off
	' the screens that carry hazards". That stopped being true the moment
	' hazard placement moved into the per-Krook stor_lvl table, and nothing
	' noticed, because the prize table is not part of the level table and
	' every check was written about one object at a time. Two money bags ended
	' up standing on a radio -- not fighting it, since the two routines poke
	' different cells and the later writer simply wins, so they read as one
	' merged object.
	'
	' WHAT KEEPS THEM APART IS COLUMNS. A radio stands at column 7, 15 or 23
	' (see lrc below); genstore's _off_the_rack nudges a prize clear of all
	' three, and checklevels.py reads that arithmetic back out of THIS file
	' and fails the build on any overlap.
	'
	' rdall = 1 paints all four cells, 0 repaints only the top-right one --
	' the pulse. Same address arithmetic either way, so the two cannot drift.
	' A BEAM TOP HANGS OUT OF THE FLOOR ABOVE, and the beam it belongs to has
	' just been taken away. `beam_tops` stamps SLABP -- the floor bar with the
	' support carried up through its lower three pixel rows -- into the slab
	' row above every pillar, and it runs BEFORE the radios and prizes are
	' placed. Clearing a pillar's own cells therefore left three grey pixels
	' dangling from the ceiling with nothing under them.
	'
	' TESTED, NOT ASSUMED: only SLABP is put back to SLAB. The row above the
	' top shopping floor is the ROOF DECK, a different character altogether,
	' and writing a floor bar over it would punch a hole in the roof.
	' A SHELF RUN IS FIVE CELLS WIDE and a radio covers two, so one standing
	' on a counter punched a hole through its middle and left the ends either
	' side -- the same incoherence the dangling pillar had, and worse, because
	' a counter reads as one object. The whole unit goes: walk outward along
	' the band's row 2 while the cell is still a shelf top, clearing it and
	' its bottom half together.
	'
	' Bounded at eight steps. The runs are five, so eight is slack rather
	' than a guess -- and an unbounded walk would run off the end of the row
	' if the name table ever held something unexpected.
	#if NES
	' WHAT THE TEMPLATE PUT IN THIS CELL, for a target that cannot read its
	' own video memory back. #nta is the offset INSIDE the band (0-159) and
	' nbl is the band; the answer is the byte SCREEN blitted there.
	'
	' This is the same arithmetic the blit itself does in draw_band --
	' template id out of stor_ix for (band, screen), times 160, plus the
	' offset -- so the two cannot disagree about what is on screen. It is
	' reading what the cell MEANS, not guessing from where the cell is: a
	' coordinate is a fact about this layout, the character is a fact about
	' the world, and only the second is safe to erase on.
	' SIXTEEN PATTERNS INTO THE BORROWED SLOTS, ONE VBLANK EACH.
	'
	' This is what esc_stand and esc_run cost on this machine. Four sprites is
	' 16 patterns and **a tile here is SIXTEEN bytes** -- two bitplanes -- so
	' the swap is 256 bytes. Three ways to spend that, and only one works:
	'
	'   nes_def         rendering off, ~2 frames of DARK SCREEN every mount.
	'                   This is the flash that was reported for three sessions.
	'   resident art    no upload at all -- but it needs 16 free patterns per
	'                   facing and there are only twelve free in the whole
	'                   table. Tried, and it overwrote Harry's left-facing legs.
	'   queued, chunked <- this. 64 bytes a vblank, four vblanks, picture up
	'                   the whole time.
	'
	' FOUR CHUNKS BECAUSE ONE WILL NOT FIT. The NMI's copy loop runs to the end
	' of its descriptor whatever the raster is doing, and the PPUADDR/PPUSCROLL
	' restore that follows it re-points the PPU mid-frame if it runs late --
	' which is the whole picture jumping for a frame. About 1679 cycles are
	' available after OAM DMA and a copy costs 50 + 14 a byte, so 64 bytes
	' (946) is comfortable and 256 (3634) is not. The WAITs are load-bearing:
	' PPUBUF accumulates for a whole pass, so without them all four descriptors
	' would flush in one vblank and cost exactly what the single call did.
	' checkvblank.py sums the descriptors BETWEEN WAITs for this reason.
	'
	' The cost is four frames at a mount or a dismount, once each, against two
	' frames of black. The caller sets #nsrc; nes_chrinit copies nchr, ncnt,
	' #ncol and nink into zero page rather than consuming the variables, so
	' they only need setting once.
	'
	' THE INTERMEDIATE STATE IS VISIBLE and that is accepted: for a frame or
	' two Harry is part standing and part running. He is stepping onto a
	' staircase at the time, which is exactly when a limb changing shape reads
	' as him changing pose.
nes_swp16:
	' HARRY COMES OFF THE SCREEN FIRST, because this takes four frames.
	'
	' The swap is 256 bytes and a vblank carries about a hundred, so it goes as
	' four queued chunks with a WAIT between them (see below). The game loop is
	' stopped for those frames but the PPU is not, so whatever is half-written
	' is on screen: for a frame or two Harry was part standing and part
	' running -- reported as a glitch when he steps off a flight, and it is
	' one. All four of his sprites differ between the two poses, so there is no
	' ordering of the chunks that stays coherent.
	'
	' He is hidden instead. Four frames of absence at the exact moment he steps
	' on or off a staircase reads as nothing at all, where a figure assembled
	' out of two poses reads as a fault. draw_actors puts him back on its next
	' pass -- no flag to clear, because it writes all four slots every time.
	'
	' AND THE OAM MIRRORS WITH HIM. nes_oam2 copies slots 0-27 into 28-55 to
	' make each 16x16 actor two NES sprites, and it only runs at the end of
	' draw_actors -- which is not running during these WAITs. Without the call
	' below his left half would vanish and his RIGHT half would stay, which is
	' a worse artefact than the one being fixed.
	SPRITE 4,SPRHID,0,0,0
	SPRITE 5,SPRHID,0,0,0
	SPRITE 6,SPRHID,0,0,0
	SPRITE 7,SPRHID,0,0,0
	ASM JSR nes_oam2
	ASM JSR nes_suitcases
	nchr = P_HSTB
	ntab = 0
	#ncol = 0
	nink = 1
	ncnt = 4
	WAIT
	GOSUB nes_escd
	#nsrc = #nsrc + 32		' four patterns of source art, 8 bytes each
	nchr = nchr + 4
	WAIT
	GOSUB nes_escd
	#nsrc = #nsrc + 32
	nchr = nchr + 4
	WAIT
	GOSUB nes_escd
	#nsrc = #nsrc + 32
	nchr = nchr + 4
	WAIT
	GOSUB nes_escd
	RETURN

nes_def_raw:
	' Setup only, just like nes_def; never called from the play loop.
	ASM JSR nes_chrraw
	RETURN

nes_defm:
	' Setup only: nes_def's merged twin (body = plane 0, stripes = plane 1).
	ASM JSR nes_chrupm
	RETURN

nes_escm:
	' nes_escd's merged twin, through the NMI queue (the escalator swap).
	ASM JSR nes_chrqm
	RETURN

nes_def:
	' WHAT DEFINE WOULD HAVE DONE. CVBasic implements no DEFINE at all for the
	' NES, on the reading that patterns live in cartridge CHR ROM -- but an
	' iNES header with a CHR-bank count of ZERO asks for 8 KB of CHR-RAM
	' instead, and that is the header CVBasic emits whenever the program uses
	' no BITMAP/CHRROM statement. So the pattern table here is ordinary VRAM
	' and this is the write. assets/nes_chr.asm carries the routine and the
	' reasoning; the caller sets #nsrc, nchr, ncnt and ntab.
	ASM JSR nes_chrup
	RETURN

	' AND THE SAME THING WITHOUT LOSING A FRAME. nes_def turns rendering off
	' and waits for a vblank the NMI therefore never services, so the game's
	' own WAIT then waits for the one after -- about two frames a call. That
	' is free at setup and ruinous anywhere that runs repeatedly. It builds
	' the same bytes into `nesb` and hands the NMI a single copy descriptor
	' instead. See assets/nes_chr.asm.
	'
	' THE NAME IS HISTORICAL: it was written for esc_tick, which redefines six
	' characters EVERY PASS on the two escalator screens and ran visibly slow
	' on nes_def. Nothing about it is escalator-specific -- it takes the same
	' inputs as nes_def plus #nesb, and the title's marquee uses it too, where
	' nes_def was switching the picture off twice a step and reading as a
	' flashing title screen.
	'
	' #nesb must point at a buffer of at least ncnt*16 bytes and is set once
	' in init_tables, which runs before boot: and therefore before the title.
nes_escd:
	ASM JSR nes_chrq
	RETURN

nes_tpl:
	nti = lv8(nbl)
	nti = nti + klsc
	#ntb = #stix + nti
	ntd = PEEK(#ntb)
	#ntc = #tsrc(ntd)
	#ntc = #ntc + #nta
	#ntc = #ntc + #sttp
	ntv = PEEK(#ntc)
	RETURN
	#endif

wipe_shelf:
	wsn = 8
ws_loop:
	IF wsn = 0 THEN RETURN
	#if NES
	#nta = #wsa - 8288
	#nta = #nta - #bdst(nbl)
	GOSUB nes_tpl
	wsv = ntv
	#else
	wsv = VPEEK(#wsa)
	#endif
	IF wsv <> CH_SHELFT THEN RETURN
	wsc = CH_WALL
	VPOKE #wsa,wsc
	#wsb = #wsa + 32
	VPOKE #wsb,wsc
	IF wsd = 0 THEN #wsa = #wsa - 1 ELSE #wsa = #wsa + 1
	wsn = wsn - 1
	GOTO ws_loop

	' A PILLAR'S CAP MAY BE CLEARED; AN END WALL'S MAY NOT. beam_one stamps
	' both into the slab row of the band above, but they mean different
	' things. SLABP is the top of a free-standing pillar: a radio or a prize
	' stands in front of the pillar, so leaving its cap up there hangs a grey
	' stub over the fixture and that is what this routine exists to remove.
	' SLABE and ROOFSE are written ONLY at column 0 and column 31 -- read
	' beam_one, they are the two edge cases -- and there they are the
	' BUILDING'S OUTSIDE WALL, carrying its brick bond up through the floor
	' above. Clearing those took the support out from under the storey above
	' at the very edge of the screen, so the second floor visibly rested on
	' nothing.
	'
	' It could only ever show on the ESCALATOR screens, which is exactly how
	' it was reported -- one side, then mirrored on the other. The flight
	' fills the middle of an escalator band, so that screen's radio or prize
	' is pushed right out against the end wall; on every other screen no
	' fixture sits close enough for the two-cell clear at #bca and #bca+1 to
	' reach column 0 or 31.
beam_clear:
	' A BEAM TOP IS NOT IN THE TEMPLATE. beam_one VPOKEs it into the row
	' ABOVE each band, out of the pillar-column table -- so on the NES this
	' asks that same table rather than the PPU, and #bca sits one row above
	' the band, which is why it cannot go through nes_tpl.
	'
	' IT ALSO REPRODUCES beam_one'S EXCLUSION OF COLUMNS 0 AND 31. Those
	' carry SLABE/ROOFSE, the building's OUTSIDE WALL, not a pillar cap --
	' and clearing structure because an erase routine could not tell the
	' two apart is the fault that once deleted the second floor's support.
	#if NES
	#nbc = #bca - 8288
	#nbc = #nbc + 32
	#nbc = #nbc - #bdst(nbl)
	nbcol = #nbc
	bcv = 0
	nbi = lv8(nbl)
	nbi = nbi + klsc
	#nbb = #stix + nbi
	#nbp = #stpl + PEEK(#nbb) * 4.
	FOR nbj = 0 TO 3
		nbt = PEEK(#nbp)
		#nbp = #nbp + 1
		IF nbt > 0 THEN
			nbt = nbt - 1
			IF nbt = nbcol THEN
				IF nbt > 0 THEN
					IF nbt < 31 THEN
						bcv = CH_SLABP
						IF nbl = 2 THEN bcv = CH_ROOFSP
					END IF
				END IF
			END IF
		END IF
	NEXT nbj
	#else
	bcv = VPEEK(#bca)
	#endif
	IF bcv = CH_SLABP THEN
		bcw = CH_SLAB
		VPOKE #bca,bcw
	END IF
	IF bcv = CH_ROOFSP THEN
		bcw = CH_ROOFS
		VPOKE #bca,bcw
	END IF
	RETURN

	' THE SAME DISTINCTION ONE ROW LOWER. A radio or a prize stands in the
	' bottom half of a band, so the two cells above it have to be cleared or
	' the pillar it covers keeps its top half hanging in the air. That clear
	' used to be an unconditional green VPOKE, which is only correct when the
	' cell really is a pillar: at column 0 and 31 it is the OUTSIDE WALL, and
	' on the roof it is the SKYLINE. Painting green over either punched a
	' two-row hole through the building -- and because the band is blitted and
	' then corrected within the same pass, you could watch it happen at round
	' start: the wall went up and was taken straight back down again.
	'
	' So it tests for the thing it is allowed to remove rather than trusting
	' the position. COUNTR is a pillar or a counter; anything else stays.
wall_clear:
	#if NES
	#nta = #wca - 8288
	#nta = #nta - #bdst(nbl)
	GOSUB nes_tpl
	wcv = ntv
	#else
	wcv = VPEEK(#wca)
	#endif
	IF wcv = CH_COUNTR THEN
		wcw = CH_WALL
		VPOKE #wca,wcw
	END IF
	RETURN

fixture_clear:
	#if NES
	ASM JSR nes_fixture_pal
	#endif
	' Input #pva: fixture top-left; nbl: NES band. Called at screen setup.
	' Prize/radio callers share this scratch; callees leave #pva intact.
	#wca = #pva - 64
	GOSUB wall_clear
	#wca = #wca + 1
	GOSUB wall_clear
	#wca = #pva - 32
	GOSUB wall_clear
	#wca = #wca + 1
	GOSUB wall_clear
	' and the beam top hanging above it
	#bca = #pva - 96
	GOSUB beam_clear
	#bca = #bca + 1
	GOSUB beam_clear
	' and the rest of the counter it stands in
	#wsa = #pva - 1
	wsd = 0
	GOSUB wipe_shelf
	#wsa = #pva + 2
	wsd = 1
	GOSUB wipe_shelf
	RETURN

	' ONE BAND'S RADIOS. rbn is the band; its slots are rbn*2, rbn*2+1 and
	' 8+rbn, so the caller does not have to know the mapping.
radio_band:
	rlo = rbn + rbn
	' THREE SLOTS, AND THE THIRD IS NOT NEXT TO THE OTHER TWO -- it lives at
	' 8 + band so the sprite-bearing slots can stay contiguous (see the DIM
	' block). Remapping the index inside the loop keeps ONE copy of the body
	' below; a separate call for the third would have duplicated twenty-odd
	' VPOKEs into a fixed area with two hundred bytes left in it.
	FOR rn = 0 TO 2
		ri = rlo + rn
		IF rn = 2 THEN ri = 8 + rbn
		IF obk(ri) = OB_RADIO THEN
			' the other caller of the erase routines -- see prize_one
			#if NES
			nbl = rbn
			#endif
			#if NES
			#rva = 8288
			#else
			#rva = 6144
			#endif
			#rva = #rva + #bdst(rbn)
			#rva = #rva + 64		' band row 2
			#rva = #rva + obc(ri)
			' BOTH top cells carry the pulse now -- the sound comes
			' out of the crown, so it is symmetric about it.
			rch = CH_RADTL0
			IF rphs = 1 THEN rch = CH_RADTL1
			VPOKE #rva,rch
			#rvb = #rva + 1
			rch = CH_RADTR0
			IF rphs = 1 THEN rch = CH_RADTR1
			VPOKE #rvb,rch
			IF rdall = 1 THEN
				' THE FIXTURE IT STANDS IN FRONT OF GOES AWAY.
				' A pillar fills its band's four air rows and the
				' radio covers only the lower two, so a radio
				' placed on one left the pillar's top half
				' hanging in the air above it -- a grey stub with
				' nothing under it. Shelves are covered outright
				' by the radio's own two rows, so only the rows
				' ABOVE need clearing.
				#pva = #rva
				GOSUB fixture_clear
				#rvb = #rva + 32
				rch = CH_RADBL
				VPOKE #rvb,rch
				#rvb = #rvb + 1
				rch = CH_RADBR
				VPOKE #rvb,rch
			END IF
		END IF
	NEXT rn
	RETURN

	' THE SOUND PULSE. Driven off fphs, which already ticks once per pass and
	' is immune to the frame delta, and repainted only when the phase BIT
	' actually flips -- otherwise this would be eight VDP writes every pass
	' for a picture that had not changed (CLAUDE.md 3A: bursts past a few
	' dozen a frame are silently dropped).
	' EVERY BAND'S RADIOS -- what the pulse needs, since it repaints the top
	' cells wherever they are.
radio_draw:
	FOR rbn = 0 TO 3
		GOSUB radio_band
	NEXT rbn
	RETURN

	' THE BAND'S HAZARDS COME OFF THE FLOOR AFTER A HIT (do_hit). It lives
	' beside radio_band because the radio half of it is the awkward half.
haz_gone:
	rgi = klv + klv
	GOSUB haz_off
	rgi = rgi + 1
	GOSUB haz_off
	' AND THE THIRD SLOT. "A hit clears the floor -- ALL of it" (DESIGN.md
	' 0p-ter) is the promise; a third radio left standing after a hit would be
	' the one hazard you still have to walk back out through, which is exactly
	' what this routine exists to prevent.
	rgi = 8 + klv
	GOSUB haz_off
	RETURN

	' ONE SLOT OFF THE FLOOR. Zeroing the kind is the whole job for a SPRITE
	' hazard -- a cart, a ball, a biplane -- because the draw pass reads the
	' kind and simply stops putting it anywhere.
	'
	' A RADIO ALSO HAS TO BE UNDRAWN, which is the only reason this is not one
	' line. It is four CHARACTERS in the name table, so zeroing the kind alone
	' stops it hurting you while leaving it sitting there in plain sight.
	' CH_WALL goes back, exactly as it does for a collected prize -- and since
	' the counter or pillar it stood in front of was already cleared to make
	' room for it (radio_band), there is nothing underneath to restore.
haz_off:
	IF obk(rgi) = 0 THEN RETURN
	IF obk(rgi) = OB_RADIO THEN
		w2c = obc(rgi)
		GOSUB wipe_2x2
	END IF
	obk(rgi) = 0
	RETURN

	' ERASING A 2x2 PROP, AND THERE ARE TWO OF THEM: a collected prize and a
	' radio taken off the floor by a hit. Same four cells, same band row, same
	' CH_WALL going back -- the only thing that differs is the column, so the
	' column is the argument and the band is always the player's own.
	'
	' 6208 IS 6144 + 64 FOLDED, which is legal because it is a bare literal
	' rather than a CONST (CLAUDE.md 3A: a CONST over 255 is truncated to its
	' low byte, a literal is not).
wipe_2x2:
	#if NES
	#w2a = 8352
	#else
	#w2a = 6208				' name table, band row 2
	#endif
	#w2a = #w2a + #bdst(klv)
	#w2a = #w2a + w2c
	w2w = CH_WALL
	VPOKE #w2a,w2w
	#w2b = #w2a + 1
	VPOKE #w2b,w2w
	#w2b = #w2a + 32
	VPOKE #w2b,w2w
	#w2b = #w2b + 1
	VPOKE #w2b,w2w
	RETURN

radio_tick:
	rnow = 0
	IF fphs AND 8 THEN rnow = 1
	IF rnow <> rphs THEN
		rphs = rnow
		rdall = 0
		GOSUB radio_draw
	END IF
	RETURN

	' ======================================================================
	' OBSTACLES
	' ======================================================================
upd_obst:
	' ONE ACCUMULATOR PER KIND, NOT PER SLOT. Every hazard of a kind moves at
	' that kind's speed, so three calls a pass serve all eight slots.
	'
	' Per-slot would have meant up to eight calls of O(fdv) work every pass --
	' the positive feedback loop CLAUDE.md 3A warns about, where a slow pass is
	' made slower by the very code meant to take the loop rate out of the
	' game's behaviour. It also saves the eight bytes an obacc() would cost,
	' and ColecoVision RAM is the tighter budget.
	pacc = oacb
	psp64 = obsp
	GOSUB pace_step
	oacb = pacc
	ospb = pspd
	pacc = oacc
	psp64 = ocsp
	GOSUB pace_step
	oacc = pacc
	ospc = pspd
	pacc = oacp
	psp64 = opsp
	GOSUB pace_step
	oacp = pacc
	ospp = pspd + pspd		' plane accumulator units are two pixels
	' THE BOUNCE PHASE, ON THE SAME CLOCK AS THE JUMP AND AT ITS OLD PERIOD.
	'
	' The jump has always advanced by the frame delta (`kjf = kjf + fdv`) while
	' the bounce advanced once per PASS -- so whether a jump cleared a ball
	' depended on how busy the screen was, and the frame-by-frame property
	' checkball.py proves was exact only at fdv = 1.
	'
	' Stepping the phase by fdv directly would fix the clock and wreck the
	' game: a 32-phase arc would drop from about 1.35 s to 0.55 s, balls
	' bouncing 2.4x faster everywhere. So it gets a fraction of its own --
	' 25/64 of a phase per frame is 23.4 phases a second, against the 23.8 it
	' runs at today. Same bounce, now the same clock as the thing that has to
	' clear it.
	pacc = obac
	psp64 = BOUNCE64
	GOSUB pace_step
	obac = pacc
	obph = pspd
	' FROZEN MEANS NO TRAVEL, NOT NO MOTION. With the three speeds at zero the
	' `IF us > 0` block below is skipped, so nothing moves along its band --
	' but obph has already been computed, so the ball's phase still advances
	' and it goes on bouncing where it stands.
	'
	' ZEROED HERE, AFTER pace_step AND NOT BEFORE IT. pace_step drains the
	' fractional accumulators; letting them drain means the distance not
	' travelled is genuinely LOST rather than banked, so nothing lurches
	' forward on the pass the freeze lifts.
	IF hfz > 0 THEN
		ospb = 0
		ospc = 0
		ospp = 0
	END IF
	FOR ui = 0 TO 7
		uk = obk(ui)
		IF uk > 0 THEN
			us = 0
			IF uk = OB_BALL THEN us = ospb
			IF uk = OB_CART THEN us = ospc
			IF uk = OB_PLANE THEN us = ospp
			IF us > 0 THEN
				' THEY WRAP. They do not turn round at the wall.
				' A bouncing obstacle is a pendulum: it has a near
				' end and a far end, and the player learns to stand
				' at the far one and wait. Wrapping makes the floor
				' a STREAM that keeps arriving from the same side,
				' so standing still is never the answer and the
				' player has to keep moving -- which is the whole
				' shape of the original.
				IF obd(ui) = 0 THEN
					IF obx(ui) < us THEN
						up = us - obx(ui)
						obx(ui) = 240 - up
					ELSE
						obx(ui) = obx(ui) - us
					END IF
				ELSE
					' Subtract the distance to the seam BEFORE adding: a
					' late plane can move 30 px, so 240+us would wrap
					' the byte before the old >240 test could see it.
					up = 240 - obx(ui)
					IF us > up THEN obx(ui) = us - up ELSE obx(ui) = obx(ui) + us
				END IF
			END IF
			' The bounce. obh is the ART bottom above the slab; the
			' hitbox is the middle 4 px of the 8 px art, which is
			' what opens the three-pixel seam in DESIGN.md 5a.
			IF uk = OB_BALL THEN
				' obph, not 1 -- and the wrap SUBTRACTS 32 rather
				' than zeroing, because a clamped catch-up pass can
				' advance the phase by as much as five and zeroing
				' would quietly restart the arc from its foot.
				up = obp(ui) + obph
				IF up > 31 THEN up = up - 32
				obp(ui) = up
				#uaa = #arcb + up
				obh(ui) = PEEK(#uaa)
			END IF
		END IF
	NEXT ui
	RETURN

	' ONE STEP OF A FRACTIONAL SPEED, FOR WHOEVER IS MOVING.
	'
	' `pacc` in and out, `psp64` in (sixty-fourths of a pixel per FRAME),
	' `pspd` out (whole pixels this pass). CVBasic has no locals, so the caller
	' stages its own accumulator in and takes it back out; that costs four
	' statements against the fourteen this used to be, written out per actor.
	'
	' Harry had the only copy. Kelly, the hazards and the bounce phase all need
	' the same thing -- everything the round clock judges has to advance by
	' ELAPSED FRAMES, or the loop rate becomes a difficulty dial and where the
	' player stands decides the outcome (DESIGN.md 0f-ter).
	'
	' Three drains support up to 192/64 units per frame. The remainder
	' is below 64, so the byte addition cannot exceed 255. Planes use
	' two-pixel units and double the result outside this shared routine.
	' Other actors retain pixel units and their existing movement rates.
	'
	' FIVE FRAMES, AND THREE WAS TOO FEW. At 2 px a frame five frames is 10 px,
	' and to skip a position window an actor must start outside it on one side
	' and land outside on the other, which needs 12. Three was the original bug
	' in miniature: the lift screen runs at almost exactly 20 passes a second,
	' which IS fdv = 3, so every hitch there lost a frame. The clamp exists for
	' a genuine stall and at five it only fires for one.
pace_step:
	pfd = fdv
	IF pfd > 5 THEN pfd = 5
	pspd = 0
	FOR pfi = 1 TO pfd
		pacc = pacc + psp64
		IF pacc > 63 THEN
			pspd = pspd + 1
			pacc = pacc - 64
		END IF
		IF pacc > 63 THEN
			pspd = pspd + 1
			pacc = pacc - 64
		END IF
		IF pacc > 63 THEN
			pspd = pspd + 1
			pacc = pacc - 64
		END IF
	NEXT pfi
	RETURN

	' ======================================================================
	' HARRY -- two comparisons, no search
	' ======================================================================
	' Get to this floor's up-point, take it, repeat; on the roof, run east
	' for the edge. He never goes down and he never reconsiders.
move_harry:
	' ONE RIDE, READ FROM EITHER END.
	'
	' HE RIDES ON THE STEPS rather than beside them -- he used to hold still
	' for the whole flight and then appear at the top, which read as him
	' teleporting up a floor. Same fixed 2-across-per-1-up PER PASS as the
	' player, clocked by the animation for the same reason (see move_kelly):
	' a rider and the cyclic animation he stands on must share one clock, and
	' that clock cannot be the frame delta.
	'
	' GOING DOWN IS SOMETHING KELLY CANNOT DO. An escalator only ever carries
	' you up, so the flight whose TOP lands on this floor is a one-way exit
	' belonging to the crook alone: he steps on at the head and rides it the
	' wrong way.
	'
	' AND THE TWO WERE THE SAME CODE TWICE. Identical statements over
	' identical variables, differing only in the sign of the horizontal step
	' and the direction of the level change -- which is what "the same
	' staircase from the other end" means arithmetically. `romclones.py` could
	' not see it, because it compares text and these two read differently;
	' that is why it now normalises identifiers.
	IF hst > 0 THEN
		IF hsy < hson THEN hsy = hsy + 1
		hsy = hsy + 1
		' WHICH WAY ALONG THE FLIGHT. Riding UP he travels towards the
		' head, riding DOWN towards the foot, so the same `hesd` means
		' opposite directions in the two cases -- one negation is the
		' entire difference between the two rides.
		hew = hesd
		IF hst = 2 THEN hew = 1 - hew
		IF hew = 0 THEN hx = hx - 2 ELSE hx = hx + 2
		IF hsy >= ESCRISE THEN
			IF hst = 1 THEN
				hlv = hlv + 1
				IF hesd = 0 THEN hx = ESCHX ELSE hx = ESCHXE
			ELSE
				hlv = hlv - 1
				hsy = 0
				IF hesd = 0 THEN hx = ESCFX ELSE hx = ESCFXE
				' AND HE KEEPS GOING. A flight's foot IS its
				' boarding point, so landing there put him back
				' on the step he had just ridden down -- next
				' pass he stepped on and climbed straight into
				' the Kop who had chased him off it. The escape
				' was a loop with a free catch at the end.
				'
				' So he runs for the far end and will not board
				' anything while he does. Away from the flight
				' is also away from the Kop, who is still up on
				' the floor above and has to come down after
				' him. It is a FLAG, not a count -- see the two
				' things that clear it, both of which the player
				' can see happen.
				hrun = 1
				hrund = 1
				IF hesd = 1 THEN hrund = 0
			END IF
			hst = 0
			GOSUB esc_run
		END IF
		RETURN
	END IF

	' WHERE IS HE GOING? Up, always. He runs for this floor's up-point and
	' takes it, floor after floor, and nothing deflects him -- he is not
	' patrolling, he is escaping, and every frame he is not climbing is a
	' frame he is losing.
	IF hlv = 3 THEN
		htsc = 7
		' THE EDGE OF THE ROOF, and it must be a place he can actually
		' STAND: the arrival test below is `within 6 px of htx`, so a
		' target past the limit his own movement clamps him to is a crook
		' who never escapes and a loss condition that silently stops
		' existing. It was 224 -- two characters short, because the exit
		' door was drawn there. Both moved together; XROOF is the clamp
		' as well as the target, so they cannot drift apart.
		htx = XROOF
	ELSE
		#hea = #stes + hlv
		hesd = PEEK(#hea)
		IF hesd = 0 THEN
			htsc = 0
			htx = ESCFX
		ELSE
			htsc = 7
			htx = ESCFXE
		END IF
	END IF

	' THE ONE THING THAT CHANGES HIS MIND is Kelly arriving on his floor.
	' Then he stops heading for the escalator and simply runs AWAY, because
	' a thief who keeps walking calmly toward a fixed point while a policeman
	' closes on him is not a thief, he is a train.
	'
	' It is still two comparisons, and it costs nothing: the flee direction is
	' just "opposite whichever side Kelly is on", compared screen-first then
	' pixel-within-screen, because there is no world coordinate to subtract.
	'
	' The consequences are all good ones and none of them are special-cased.
	' Fleeing may carry him TOWARD his escalator, in which case he climbs and
	' escapes the floor -- fine, he earned it. It may carry him away from it
	' into a corner, in which case he is trapped against the end wall -- also
	' fine, that is the catch. And it never makes him stop trying, so it does
	' not read as broken AI the way a fleeing ENEMY would
	' (`difficulty-dial-must-not-invert-goal`): running is what this character
	' is FOR.
	hmv = 0
	IF hlv = klv THEN
		hkw = 0
		IF klsc < hsc THEN hkw = 1
		IF klsc > hsc THEN hkw = 2
		IF klsc = hsc THEN
			' A DEAD BAND, or he dithers. Comparing raw positions makes
			' him flip direction every time Kelly crosses his centre by
			' one pixel, which on screen is not fleeing, it is a
			' vibration -- and it reads as the crook being broken
			' rather than as being cornered. 16 px of slack means he
			' commits to a direction and keeps it.
			IF klx + 16 < hx THEN hkw = 1
			IF klx > hx + 16 THEN hkw = 2
		END IF
		IF hkw > 0 THEN
			IF hkw = 1 THEN hfd = 1 ELSE hfd = 2
		END IF
		IF hfd = 0 THEN hfd = 2
		hmv = hfd
	ELSE
		hfd = 0
		IF hsc < htsc THEN hmv = 1
		IF hsc > htsc THEN hmv = 2
		IF hsc = htsc THEN
			IF hx < htx THEN hmv = 1
			IF hx > htx THEN hmv = 2
		END IF
	END IF

	' THE SIXTEENTH-PIXEL ACCUMULATOR. hx is one unsigned byte per screen
	' (2), so there is nowhere to keep a fraction -- the fraction lives here
	' and is spent as whole pixels. THREE IFs, not a loop and not a divide:
	' `%` and `/` both compile to a real TMS9900 DIV (CLAUDE.md 3A) and this
	' runs every pass.
	'
	' THE NUMBER OF DRAINS IS A CEILING ON THE SPEED, AND THAT IS THE WHOLE
	' POINT OF THIS COMMENT. Each IF can spend one whole pixel, so N drains
	' cap hspd at N px per pass NO MATTER WHAT hsp64 SAYS. The invariant is:
	'
	'     hacc is under 16 on entry, and hsp64 is at most 48,
	'     so hacc is under 64 here and three drains always suffice.
	'
	' KEEP hsp64 <= 48. This was quarter-pixels with TWO drains and the same
	' invariant written the same way -- "hsp4 is at most 8, so it can never
	' need a third" -- and it was correct until somebody set hsp4 = 9 without
	' re-reading it. The crook then ran at a flat 2.0 px/pass while every
	' comment, the design table and assets/checkchase.py all said 2.25, and
	' the surplus quarter leaked into hacc and wrapped the byte every 256
	' passes. Nothing failed; he simply arrived two thirds of a screen short
	' of his own escape. checkchase.py now counts these IFs and refuses a
	' speed the drains cannot deliver.
	'
	' 7, NOT 6, AND THE REASON IS MEASURED. Tracked off the reference video
	' (DESIGN.md 4a), the 2600's Kelly covers 0.40 screen widths a second and
	' its Harry 0.193 -- a ratio of 2.07. At hsp4 = 6 ours was 2.67, and the
	' crook visibly strolled. 7 brings it to 2.29. 8 would match the original
	' exactly and cannot be used: Kelly's route here is 1.95x Harry's, so a
	' speed ratio of 2.0 leaves the on-foot chase 0.2 s of slack, which is no
	' chase at all. checkchase.py holds the line.
	' STILL RUNNING FROM THE STAIRS -- and this has to come BEFORE the move,
	' not after it. It sat below the two `IF hmv` blocks, where all it could
	' still reach was the animation counter: he faced the right way, played
	' the run cycle and did not travel a pixel. He stood at the foot of the
	' flight looking busy.
	'
	' TWO THINGS END THE RUN, AND BOTH ARE VISIBLE ON SCREEN.
	'
	' THE KOP ARRIVING ON THIS FLOOR OUTRANKS IT. This used to override the
	' flee as well as the climb, so for the whole of the run he held one
	' heading no matter where Kelly was -- and ran straight into him without
	' appearing to notice he was there. The flee above has already worked out
	' which way is away; clearing the run simply lets it stand.
	'
	' AND REACHING THE END WALL ENDS IT. It used to be a count of passes,
	' which expired somewhere in the middle of a floor and turned him round
	' for no reason the player could see. Running until the wall means every
	' change of direction has something on screen behind it.
	IF hrun > 0 THEN
		IF hlv = klv THEN
			hrun = 0
		ELSE
			hmv = 1
			IF hrund = 0 THEN hmv = 2
			IF hrund = 1 THEN
				IF hsc = 7 THEN
					IF hx >= XWALL THEN hrun = 0
				END IF
			ELSE
				IF hsc = 0 THEN
					IF hx <= XWALW THEN hrun = 0
				END IF
			END IF
		END IF
	END IF

	' HE WALKS BY REAL TIME, NOT BY LOOP PASS -- one accumulate-and-drain per
	' ELAPSED FRAME rather than per pass. Everything that moves here used to be
	' per pass while the CLOCK is paced by the frame delta, so a busy screen
	' slowed Harry in real seconds and the clock did not slow with him: the
	' same uninterrupted escape finished with nine timer units in hand from a
	' light screen and none at all from the lift screen, decided by where the
	' player happened to be standing. Now he covers the same ground per second
	' wherever anybody is (DESIGN.md 0f-ter).
	'
	' A LOOP, NOT A MULTIPLY. `*` compiles to a real TMS9900 MPY, and reading a
	' 16-bit variable straight after one returns the product's HIGH word
	' (CLAUDE.md 3A). fdv is 1..3 here, so this is at most three adds.
	'
	' SIXTY-FOURTHS, AND ONLY TWO DRAINS -- both fall out of accumulating per
	' FRAME instead of per pass. He covers under a pixel a frame, so two drains
	' are ample where the per-pass version needed three; and the finer unit is
	' what makes the speed tunable at all. In sixteenths one step was about six
	' SECONDS of his route, so nothing landed near the buzzer; in sixty-fourths
	' it is about one and a half. Keep hsp64 <= 128: hacc is under 64 on entry,
	' so 64 + 128 stays inside a byte and two drains always suffice.
	'
	' AND THE STEP IS CLAMPED TO THREE FRAMES' WORTH, WHICH IS NOT A DETAIL.
	' Two tests sample his position once a pass and neither interpolates:
	'
	'   ARRIVAL   `hdx < 6` around the escalator or the roof door -- an ELEVEN
	'             pixel window. A step over 10 px can jump clean across it and
	'             he never arrives at all.
	'   THE CATCH `hdd < CATCHR` is 12, a 23-wide band, and Kelly closes 4 of
	'             it himself -- so Harry over ~18 px could pass through the Kop
	'             between two passes without either sample being inside it.
	'
	' The clamp and the drains live in pace_step now, with the reasoning; the
	' numbers above are what sized them. Measured: TIME 02 on the lift screen
	' against TIME 04 on a light one when the clamp was 3, and 00 against 09
	' before any of this.
	'
	' The ESCALATOR RIDE is deliberately untouched: it returns above this,
	' clocked one step per pass to stay locked to the moving staircase. A rider
	' advanced by the frame delta either drifts off the treads or makes the
	' steps run backwards (CLAUDE.md 3A, DESIGN.md 0f). It is about 3% of his
	' journey.
	'
	' `hanim` still advances by hspd and is still an ODOMETER -- pixels
	' travelled, not time -- so the run cycle stays locked to the ground at any
	' rate. A 9 px step moves it exactly one pose of its 8 px beat.
	pacc = hacc
	psp64 = hsp64
	GOSUB pace_step
	hacc = pacc
	hspd = pspd

	IF hmv = 1 THEN
		hdir = 1
		IF hsc = 7 THEN
			' the east wall stops him too -- he does not slide off the
			' edge of the world any more than the player does.
			' EXCEPT ON THE ROOF, which has no east wall: there the
			' limit is the edge of the building, two characters further
			' east, and going over it is how the round ends. Same
			' constant the escape target uses, so the place he stops
			' and the place he escapes from cannot disagree.
			' MEASURE THE ROOM, THEN STEP -- and never add past the
			' limit, so this is exact for ANY limit up to 255.
			'
			' The obvious `hx = hx + hspd : IF hx > hlim THEN hx = hlim`
			' is a byte or two cheaper and quietly caps XROOF at 245.
			' `pace_step` can emit two pixels a frame over five frames,
			' so hspd reaches 10; at hlim 252 the sum is 262, which in
			' eight bits is 6, and `IF 6 > 252` is false -- the crook
			' would TELEPORT TO THE WEST WALL on his last stride. Only
			' at a speed nobody has set yet, which is the worst kind.
			'
			' The `IF hx < hlim` guard this used to carry is dropped:
			' hx <= hlim is invariant (every path that sets hx puts him
			' at a screen edge or an escalator foot), so the subtraction
			' cannot underflow, and dropping it pays for the roof test.
			hlim = XWALL
			IF hlv = 3 THEN hlim = XROOF
			hroom = hlim - hx
			IF hroom < hspd THEN hx = hlim ELSE hx = hx + hspd
		ELSE
			hroom = 255 - hx
			IF hroom < hspd THEN
				hsc = hsc + 1
				hx = 8
			ELSE
				hx = hx + hspd
			END IF
		END IF
	END IF
	IF hmv = 2 THEN
		hdir = 0
		IF hsc = 0 THEN
			IF hx > XWALW THEN
				hroom = hx - XWALW
				IF hroom < hspd THEN hx = XWALW ELSE hx = hx - hspd
			END IF
		ELSE
			IF hx < hspd THEN
				hsc = hsc - 1
				hx = 247
			ELSE
				hx = hx - hspd
			END IF
		END IF
	END IF
	' THE CYCLE ADVANCES BY PIXELS TRAVELLED, NOT BY TIME. This was `+ fdv`,
	' which is a clock -- and Harry's speed is a QUARTER-PIXEL ACCUMULATOR, so
	' hspd is 0 on a third of his frames. On every one of those the legs took
	' another step while the ground did not move, which is precisely what
	' scrubbing your feet looks like. It is the classic foot-slip: the legs
	' and the world running off two different clocks.
	'
	' Advancing by hspd locks the stride to the floor -- he cannot take a step
	' without covering ground, or cover ground without taking one, at any
	' speed, including the frames where the accumulator gives him nothing.
	IF hmv > 0 THEN hanim = hanim + hspd

	' CORNERED, HE DROPS A FLOOR. Running him into an end wall used to be the
	' end of it -- the chase always finished in the same corner, and a crook
	' with nowhere left to go is not much of a chase. The flight coming UP to
	' this floor lands at one of the two ends, and he can ride it back down;
	' Kelly cannot follow, because an escalator only goes up.
	'
	' Only while FLEEING. Left alone he is climbing, and a crook who rode
	' down every stairhead he passed would never reach the roof at all.
	IF hlv > 0 THEN
		IF hlv = klv THEN
			IF hst = 0 THEN
				GOSUB harry_down
			END IF
		END IF
	END IF

	' arrived: board, or go over the edge
	IF hsc = htsc THEN
		hdx = hx - htx
		IF hx < htx THEN hdx = htx - hx
		IF hdx < 6 THEN
			IF hlv = 3 THEN
				escapd = 1
			ELSE
				' not while he is still clearing the stairs --
				' see the note over hrun above. The roof escape
				' is deliberately NOT guarded: that is the round
				' ending, not a boarding.
				IF hrun > 0 THEN RETURN
				' ON THE BOTTOM STEP, not wherever he happened to
				' stop. He walks to within 6 px of the foot, which
				' is not close enough to stand on a tread.
				' ON THE BOTTOM STEP, not wherever he stopped:
				' he walks to within 6 px of the foot, which is
				' not close enough to stand on a tread.
				hst = 1
				GOSUB esc_stand
				hsy = 0
				hson = 8
				hson = hson + escp
				hson = hson + escp
				hx = ESCFX - escp - escp
				IF hesd = 1 THEN hx = ESCFXE + escp + escp
			END IF
		END IF
	END IF
	RETURN

	' Is he standing at the head of the flight that comes UP to his floor?
	' That flight belongs to the floor BELOW, so its side is read one entry
	' back down the table, and 255 there means that floor has none.
harry_down:
	#hda = #stes + hlv
	#hda = #hda - 1
	hdsd = PEEK(#hda)
	IF hdsd > 1 THEN RETURN
	hdsc = 0
	IF hdsd = 1 THEN hdsc = 7
	IF hsc <> hdsc THEN RETURN
	hdtx = ESCHX
	IF hdsd = 1 THEN hdtx = ESCHXE
	IF hx > hdtx THEN hddx = hx - hdtx ELSE hddx = hdtx - hx
	IF hddx > 10 THEN RETURN
	hesd = hdsd
	hst = 2
	GOSUB esc_stand
	hsy = 0
	hson = 8
	hson = hson + escp
	hson = hson + escp
	RETURN

	' ======================================================================
	' COLLISIONS -- pure arithmetic against RAM, no VDP reads
	' ======================================================================
	' Kelly's box is [kfh, kfh + kh) above the slab; an obstacle's is
	' [ohb, oht). The ball's inset hitbox is what makes 8..10 avoidable both
	' ways -- without it there is a height at which the ball can be neither
	' jumped nor ducked, and an unavoidable hazard is not difficulty.
	' ONE HIT PER CONTACT, WITH A REFRACTORY PERIOD.
	'
	' The overlap test is true on every frame the player is touching
	' something, so with no latch at all one clumsy cart charges nine seconds
	' several times over -- and what the player sees is the clock jumping by
	' 27, from which the only available conclusion is that the penalty is
	' broken.
	'
	' A latch that clears on the first non-overlapping frame is still not
	' enough, and the case that breaks it is the BOUNCING BALL: it rises off
	' the player between bounces, which is a genuine loss of contact, so a
	' player standing still under one is taxed on every single bounce while
	' being given no opportunity to do anything about it. Technically two
	' collisions; in play, one situation.
	'
	' So obht() is a countdown, not a flag. A hit sets it to HITREF; it ticks
	' down only while the player is CLEAR, and the same obstacle cannot charge
	' again until it reaches zero. Contact holds the count up, so parking
	' inside something never earns a second penalty either.
coll_obst:
	IF klst = ST_ESC THEN RETURN		' riding is invincible, per the
	IF klst = ST_ELEV THEN RETURN		' manual: "until you step out"
	kfh = kjh
	kh = STANDH
	IF klst = ST_DUCK THEN kh = DUCKH
	ktop = kfh + kh
	' Keep the hat boundary; only the tucked-up feet leave the hitbox.
	IF klst = ST_JUMP THEN kfh = kfh + JUMPTUCK
	' Both centres add 8, so compare origins: the offsets cancel.
	' Adding first wraps Kelly's byte at x248..255 onto the opposite edge.
	kcx = klx

	cb = klv + klv
	' THREE SLOTS PER BAND, the third at 8+band -- same remap as radio_band.
	' A radio that is drawn and cannot hurt you is worse than one that is not
	' drawn at all, so this loop and radio_band have to cover exactly the same
	' set. It also ticks obht(), the per-obstacle hit refractory, which the
	' third slot needs like any other.
	FOR ci = 0 TO 2
		cj = cb + ci
		IF ci = 2 THEN cj = 8 + klv
		ck = obk(cj)
		chit = 0
		IF ck > 0 THEN
			ocx = obx(cj)
			IF kcx > ocx THEN cdx = kcx - ocx ELSE cdx = ocx - kcx
			' Fast traffic can cross Kelly between loop passes. Test its
			' travelled centre segment as well as its final position.
			' ohb is scratch here; the vertical hitbox resets it below.
			' Kelly moves less than CATCHR per pass, so this cannot
			' invent a crossing when both endpoints stayed clear.
			IF cdx >= CATCHR THEN
				ohb = 0
				IF ck = OB_CART THEN ohb = ospc
				IF ck = OB_PLANE THEN ohb = ospp
				' A new pose cannot retroactively collide with a travelled path.
				' Current-position overlap above still applies after a transition.
				IF klst <> kprev THEN ohb = 0
				' A wrapped path never extends beyond the hazard's x240 limit.
				' Partial sprite overlap there is covered by the distance test.
				IF kcx > 240 THEN ohb = 0
				IF cdx < ohb THEN
					IF obd(cj) = 0 THEN
						IF ocx < kcx THEN cdx = 0
					ELSE
						IF ocx > kcx THEN cdx = 0
					END IF
				END IF
			END IF
			IF cdx < CATCHR THEN
				ohb = 0
				' 8 IS THE RADIO'S HEIGHT, and it is the default
				' because a radio is the only 8 px obstacle left.
				' A CART IS 12 -- its basket was deepened and the
				' hitbox has to follow the art, or the player
				' clips through the top of a trolley they can
				' plainly see. The jump apex is 14 and holds for
				' nine frames, so 12 still clears on 16 of the
				' arc's 30 frames. checkcart.py holds the three
				' numbers together.
				oht = 8
				IF ck = OB_CART THEN oht = 12
				IF ck = OB_BALL THEN
					ohb = obh(cj) + 2
					oht = ohb + 4
				END IF
				IF ck = OB_PLANE THEN
					' FIVE PIXELS OF DAYLIGHT OVER THE CROUCH,
					' not one. At 12 the plane cleared an 11 px
					' crouch by a single pixel, so a duck that
					' plainly worked still looked like a squeak
					' and a duck a frame late was a hit. 16 is
					' as high as it can go and still catch a
					' 24 px standing Kop, and 14 (the apex) is
					' under it, so it stays unjumpable.
					' THESE TRACK obh(li) IN load_band AND THE
					' ART'S OWN HEIGHT, and all three have to
					' be moved together. The plane flies 20
					' above the slab and its drawing is ten
					' pixels tall (rows 6-15 of the box), so
					' it occupies 20 to 30.
					'
					' TWO BOUNDS PIN THIS, one on each side:
					'
					'   ohb < STANDH (24) or a STANDING Kelly
					'   stops being hit and the plane quietly
					'   becomes harmless. At 20 there are four
					'   pixels left -- another lift of four
					'   would delete the hazard outright.
					'
					'   ohb > DUCKH (11) or ducking no longer
					'   clears it, which is the one mechanic
					'   this obstacle exists to teach.
					'
					' Nothing jumps it either way: the apex is
					' 14, well under oht.
					'
					' No checker covers this -- checkball.py
					' is about balls, whose hitbox comes from
					' the bounce arc rather than the sprite.
					' Re-measure the art whenever it moves.
					ohb = 20
					oht = 30
				END IF
				IF kfh < oht THEN
					IF ohb < ktop THEN chit = 1
				END IF
			END IF
		END IF
		IF chit = 1 THEN
			IF obht(cj) = 0 THEN
				IF ck = OB_PLANE THEN
					dead = 1
					sfj = 2
				ELSE
					GOSUB do_hit
				END IF
				obht(cj) = HITREF
			END IF
		ELSE
			' ticks down only while the player is CLEAR of it
			IF obht(cj) > 0 THEN
				IF obht(cj) > fdv THEN obht(cj) = obht(cj) - fdv ELSE obht(cj) = 0
			END IF
		END IF
	NEXT ci
	RETURN

	' A cart, ball or radio costs NINE SECONDS -- the manual's number, and
	' the reason the clock is the real enemy rather than the obstacles.
do_hit:
	IF tsec > HITPEN THEN tsec = tsec - HITPEN ELSE tsec = 0
	IF tsec = 0 THEN tout = 1
	' ONE PASS LONGER THAN THE SOUND, because the sound does not start here.
	' sfh is a latch that sfx_tick consumes on the NEXT pass, so the note
	' runs passes 2..HITSND+1 of the freeze and this ends with it.
	hfz = HITSND + 1
	' THE FLOOR CLEARS WHEN YOU ARE HIT, and stays clear until you re-enter
	' the screen. Nine seconds is a heavy penalty on a fifty-unit clock, and
	' taking it while still standing among the things that charged it -- with
	' a second hazard 48 px behind the first -- is how one mistake becomes
	' three. Clearing the row makes the penalty a single event you can walk
	' away from.
	'
	' BOTH SLOTS, WHATEVER IS IN THEM. Radios used to be exempt: they are
	' CHARACTERS stamped into the name table rather than sprites, so zeroing
	' the kind would have stopped them colliding while leaving them plainly
	' visible on the shelf, and a fixture that is still there has to still be
	' there. That was a reason to UNDRAW them, not a reason to keep them --
	' and it left the one hazard that cannot leave on its own as the only one
	' the mercy did not cover. haz_off now takes the characters with it.
	'
	' NOTHING RESTORES IT HERE. load_band repopulates the band from the
	' template, and it runs only on a seam crossing or a round start, so
	' "until the screen is re-entered" costs no state and no timer: leave and
	' come back and the hazards are simply placed again.
	'
	' THE CALL ITSELF IS IN THE MAIN LOOP, at the end of the freeze -- see
	' the hfz block there for why.
	' A HIT DOES NOT END A JUMP. This used to force ST_RUN and zero the arc,
	' which dropped him straight down out of mid-air onto whatever he happened
	' to be over -- and since the arc is ballistic and ignores the stick once
	' he is airborne (0l), that read as the game taking the controls away
	' rather than as a hit landing. The penalty is the nine units and the
	' hit sound; where he comes down is still his own arc.
	'
	' A ducking Kop is still stood up, because the crouch is a held pose and
	' there is nothing to interrupt.
	IF klst <> ST_JUMP THEN
		klst = ST_RUN
		kjf = 0
		kjh = 0
	END IF
	sfh = 1
	GOSUB hud_time
	RETURN

	' ------------------------------------------------------- money and cases
coll_prize:
	pk = cok(klv)
	IF pk = 0 THEN RETURN
	kcx = klx + 8
	pcx = coc(klv)
	pcx = pcx + pcx
	pcx = pcx + pcx
	pcx = pcx + pcx				' pcx = column * 8
	pcx = pcx + 4
	IF kcx > pcx THEN pdx = kcx - pcx ELSE pdx = pcx - kcx
	IF pdx > 10 THEN RETURN
	cok(klv) = 0
	' remember it is gone, so it does not come back on the next crossing
	pmk = msk(klsc)
	takn(klv) = takn(klv) OR pmk
	' ALL FOUR CELLS. It erased one, which is what a prize used to be; the
	' other three stayed on screen as three quarters of a money bag that no
	' longer scored anything.
	w2c = coc(klv)
	GOSUB wipe_2x2
	#addv = 5				' 50 points, in units of ten
	GOSUB add_score
	sfp = 1
	RETURN

	' ----------------------------------------------------------- got him
coll_harry:
	IF hlv <> klv THEN RETURN
	IF hsc <> klsc THEN RETURN
	' AND THEY HAVE TO BE AT THE SAME HEIGHT, NOT MERELY ON THE SAME FLOOR.
	'
	' `hlv` does not change until a ride ENDS -- a crook stepping onto a
	' flight keeps the floor he left until he arrives at the next one. So
	' while he was most of a storey up or down the stairs he still counted as
	' standing on the floor he started from, and a Kop who ran over the head
	' of the flight arrested him through the floor. Reported from play:
	' "I run over top of him, even though we do not touch".
	'
	' It is the same shape of bug as the catch that fired at MAXIMUM
	' separation: a test that is right about one axis and silent about the
	' other, where the silent one happens to be true nearly all the time.
	'
	' UNSIGNED-SAFE. Riding up is above the shared floor and riding down is
	' below it, which is a signed quantity, and CVBasic's variables are not.
	' So both are collected as POSITIVE heights on opposite sides -- Kelly's
	' climb plus Harry's descent on one side, Harry's climb on the other --
	' and the difference is taken between two numbers that cannot go
	' negative. Two riders passing on the same flight measure the sum of
	' their heights, which is exactly the distance between them.
	hva = 0
	IF klst = ST_ESC THEN hva = esy
	IF hst = 2 THEN hva = hva + hsy
	hvb = 0
	IF hst = 1 THEN hvb = hsy
	IF hva > hvb THEN hvd = hva - hvb ELSE hvd = hvb - hva
	IF hvd >= CATCHV THEN RETURN
	' NO +8 ON EITHER SIDE, AND THAT IS THE FIX RATHER THAN A TIDY-UP. Both
	' centres are the left edge plus eight, so the eight cancels in the
	' difference -- but adding it first OVERFLOWED THE BYTE. Harry walks to
	' x 253 before he crosses a seam, and 253 + 8 wraps to 5, so a Kop
	' standing at the far LEFT of the screen measured five pixels to a crook
	' walking off the far RIGHT and arrested him across the whole store.
	'
	' Nothing warned: both are plain 8-bit variables, the wrap is silent, and
	' the catch it produces looks like a generous hitbox rather than like
	' arithmetic. The obstacle test has the same shape but cannot reach it --
	' obx tops out at 240 and klx at XWALL, so neither sum passes 255.
	IF klx > hx THEN hdd = klx - hx ELSE hdd = hx - klx
	IF hdd < CATCHR THEN caught = 1
	RETURN

	' ======================================================================
	' DRAWING THE ACTORS
	' ======================================================================
draw_actors:
	' RIDING WITH THE DOORS SHUT: HIDE HIM AND DO NOT DRAW HIM AT ALL.
	'
	' This test used to sit AFTER his sprites had been written, so every pass
	' placed him at his old floor and then hid him again. That is not free.
	' CVBasic's SPRITE writes a RAM mirror which the vblank ISR copies to
	' VRAM, so a vblank landing BETWEEN the draw and the hide latches the
	' visible state for a frame -- and draw_actors is long (Kelly, Harry,
	' eight obstacles) while a pass on the lift screen spans two or three
	' frames, so it happened constantly. He flickered at the floor he had
	' just left, which reads as a drawing bug rather than as a journey.
	'
	' Deciding BEFORE drawing costs one test and cannot race the ISR at all:
	' the mirror never holds a position to be caught with.
	IF klst = ST_ELEV THEN
		IF eldp = 0 THEN
			' THREE BOXES, NOT FOUR -- slot 3 was the trousers and
			' nothing writes it any more, so there is nothing there
			' to hide. hide_play still blanks 0-23 at setup, which
			' is what leaves it clear for good.
			SPRITE 0,SPRHID,0,0,0
			SPRITE 1,SPRHID,0,0,0
			SPRITE 2,SPRHID,0,0,0
			GOTO draw_harry
		END IF
	END IF
	' Hit feedback is the HUD and sound; hfz controls the actual hit freeze.
	' KELLY IS SPRITES 0, 1 AND 2 and nothing else ever is -- the VDP drops
	' the highest-numbered sprites on an over-full scanline, so the lowest
	' slots are the ones that can never disappear, and the player is the one
	' thing that must never disappear.
	'
	' Each pose picks a base y and three patterns; facing and drawing follow.
	ky = flry(klv)
	ky = ky - STANDH
	ky = ky - kjh
	IF klst = ST_ESC THEN
		' Standing on a step: esy IS the height of that step above the floor
		' he boarded from, so his feet are exactly on its tread. klv is still
		' the band being LEFT until the ride completes.
		ky = flry(klv)
		ky = ky - STANDH
		ky = ky - esy
	END IF

	' RIDING, HE STANDS ON THE STEP. The lip is two pixels proud of the shop
	' floor, so a rider whose feet stayed at floor level would be standing
	' through it. Lifting him is what turns boarding into stepping UP into
	' the car.
	'
	' BY ELRIDE, NOT ELSTEP -- three pixels, not the two the doorway grew.
	' See the constants: the extra one is the VDP's sprite placement, not a
	' fudge, and using the drawn step height directly left him a pixel short
	' of being in the car.
	IF klst = ST_ELEV THEN ky = ky - ELRIDE

	IF klst = ST_DUCK THEN
		' Three crouch bands share the run pose's offsets and facing below.
		ky = flry(klv)
		ky = ky - DUCKDRAW
		kp = P_KDHAT
		kf = P_KDFACE
		kb = P_KDBODY
	ELSE
		' TWO RUN FRAMES FROM ONE BIT of the animation counter, and no
		' divide -- `/` compiles to a real TMS9900 DIV (CLAUDE.md 3A) and
		' this is per-frame code.
		'
		' IT WAS FOUR FRAMES FROM TWO BITS, and the second pair were the
		' first pair with the LEGS MIRRORED. That worked only while the legs
		' were near-symmetric: both poses have since been redrawn with real
		' strides, and a mirrored stride reads as the figure TURNING ROUND,
		' which is exactly how it was reported. Two honest frames beat four
		' where half are a lie.
		'
		' ONE PATTERN FOR THE WHOLE BODY. This picked a leg frame here and
		' a tunic twenty lines below, and drew them as two sprites. The
		' merged run bodies carry both, so the two ladders are one and the
		' fourth SPRITE call is gone.
		kb = P_KRUN1
		' BIT 3 -- A POSE EVERY 8 PIXELS, which is Harry's beat (hanim AND 8)
		' and means the same thing, because both counters hold pixels
		' travelled rather than passes. A stride has to cover about a
		' stride's worth of ground or the figure skates; on a per-pass beat
		' an odometer would have flipped his legs every single pass at 4 px
		' a pass, which is a blur rather than a run. checkanim reads this bit
		' out of the source and fails if two bands of one figure run on
		' different ones.
		IF kanim AND 8 THEN kb = P_KRUN2
		' AND HE STANDS WHENEVER HE IS NOT RUNNING.
		'
		' There used to be no standing pose at all: kanim advances by kspd, so
		' the counter FREEZES when he stops and he held whatever beat he
		' happened to be on -- a Kop stopped in mid-stride, with the baton up
		' half the time. Whichever beat that was, it was not a decision.
		'
		' STANDING IS RUN FRAME 1, which is not a shortcut. It was drawn as a
		' separate pose and the drawing came back byte-identical to run 1, so
		' the alias says what is true and the second sprite is not loaded.
		'
		' kmv is "a direction was held this pass", so releasing the key is
		' standing and so is the first frame of a round. The two RIDING states
		' are tested SEPARATELY rather than trusted to kmv: both RETURN out of
		' move_kelly before kmv is cleared, so it still holds whatever he was
		' doing when he stepped on, and he would ride the escalator and the
		' lift in mid-stride.
		'
		' Separate IFs rather than an OR -- the 9900 backend miscompiles a
		' compound comparison (CLAUDE.md 3A).
		IF kmv = 0 THEN kb = P_KRUN1
		IF klst = ST_ESC THEN kb = P_KRUN1
		IF klst = ST_ELEV THEN kb = P_KRUN1
		' IN THE AIR HE HOLDS A POSE. Cycling the legs through a jump reads
		' as running on nothing; the reference holds one stride for the
		' whole arc.
		' THE JUMP HOLDS RUN FRAME 2, arm forward and legs passing. It used
		' to hold frame 1, the arm-back pose with the legs at full stride --
		' which is the stance of someone pushing off, not of someone in the
		' air. Frame 2's gathered legs read as a leap.
		IF klst = ST_JUMP THEN kb = P_KRUN2
		kp = P_KHAT
		kf = P_KFACE
		' THE BATON COMES UP ON EVERY FOURTH BEAT, NOT EVERY OTHER ONE.
		'
		' There is ONE face sprite for every pose, so anything drawn in the
		' FACE band is on screen the whole time -- and kelly-run2.txt puts a
		' raised baton there. The default face is run1's, without it.
		'
		' Riding it on the run-2 BODY put it up half the time, which is a man
		' waving rather than a man running with a stick. The body still
		' alternates on bit 3; the baton needs bit 4 as well, so it appears on
		' one beat in four and the arm has three beats to come back down.
		'
		' Nested IFs, not a compound condition -- the 9900 backend miscompiles
		' `<cmp> AND <cmp>` (CLAUDE.md 3A). And the test is on the POSE rather
		' than on the counter a second time, because kanim FREEZES when he
		' stops: reading it again is what left him standing still holding the
		' baton up on whichever beat he happened to halt on.
		IF kb = P_KRUN2 THEN
			IF kanim AND 16 THEN kf = P_KFACE2
		END IF
		' AND THE JUMP ALWAYS GETS IT. The jump holds P_KRUN2, but kanim does
		' not advance during a standing jump (no direction is held, so nothing
		' adds to it) -- so the bit-4 test above would give whatever it held at
		' take-off. This is an explicit override rather than a subtlety about
		' which beat he jumped on.
		IF klst = ST_JUMP THEN kf = P_KFACE2
	END IF
	' One facing offset and one emission path for all three Kelly bands.
	IF kldir = 0 THEN
		kp = kp + P_KFACING
		kb = kb + P_KFACING
		kf = kf + P_KFACING
	END IF
	' Staggered boxes: hat -10..5, face -5..10, body 11..26.
	' At most two boxes occupy any scanline, including while crouched.
	khy = ky - 10
	SPRITE 0,khy,klx,kp,C_KHAT
	kfy = ky - 5
	SPRITE 1,kfy,klx,kf,C_SKIN
	kby = ky + 11
	SPRITE 2,kby,klx,kb,C_KELLY

draw_harry:
	' Harry: sprites 3, 4 and 5, banded the same way
	hy = flry(hlv)
	hy = hy - STANDH
	IF hst = 1 THEN
		hy = hy - hsy
	END IF
	IF hst = 2 THEN
		hy = hy + hsy		' going the other way down the same flight
	END IF
	' Same four-frame cycle and the same shared legs as Kelly -- see the note
	' over his, and the constants.
	hq = P_HLEG1
	' BITS 3 AND 4: one pose per 8 px of travel, a 32 px four-beat cycle.
	' `hanim` advances by `hspd`, which is PIXELS MOVED THIS PASS, so a pose
	' is a DISTANCE and not a duration -- it cannot drift with the frame rate
	' or scrub his feet at any speed.
	'
	' HALVING THIS WAS TRIED AND IS WORSE. Bits 4 and 5 put a pose on 16 px
	' and the cycle on 64, which is closer to a real stride for a figure 24 px
	' tall and was rejected on sight. Do not re-derive it from his height; the
	' faster cadence is what the reference reads like at this size.
	IF hanim AND 8 THEN hq = hq + 4
	IF hanim AND 16 THEN hq = hq + 8
	' THE LEG STRIPES AND THE SHOES ARE THE SAME POSE IN BLACK, and they are
	' derived FROM hq rather than reproducing the two IFs. Two copies of the
	' same phase arithmetic is two clocks, and the day one of them changed
	' the shoes would walk half a stride behind the feet.
	hqs = hq - P_HLEG1
	hqs = hqs + P_HLEGS1
	' HIS ARMS SWING, on the same bit of the animation counter that picks the
	' legs -- so the arm that is forward is the one opposite the leading leg,
	' which is what running looks like.
	' THE ARMS SWING ONCE PER FULL LEG CYCLE, ON BIT 16 -- not on bit 8.
	'
	' Bit 8 is one BEAT, and the legs take four of them (bits 8 and 16). So an
	' arm swing keyed to bit 8 completed twice for every one pass of the legs:
	' the top half of him flapping at double the speed of the bottom half.
	' That is the jig. It is not a drawing problem and no amount of redrawing
	' the legs would have touched it.
	'
	' On bit 16 the arms hold through beats 1-2 and swap for 3-4, which is
	' also the right PHASE: beat 1 leads with one leg and beat 3 with the
	' other, so the arm opposite the leading leg is forward in each -- which
	' is what running looks like.
	' THE TORSO RUNS ON THE SAME TWO BITS AS THE LEGS. With four drawn poses
	' the shoulders and arms swing WITH the stride; the old two-frame body had
	' a clock of its own, which is what read as a flap rather than a run.
	hp = P_HBODY
	IF hanim AND 8 THEN hp = hp + 4
	IF hanim AND 16 THEN hp = hp + 8
	hf = P_HFACE
	' THE STRIPES SWING WITH HIM. His bands run shoulder to hem and his arms
	' are those same bands extended sideways, so the stripe drawing changes
	' between frames exactly as the body does -- it is not one shared picture
	' any more (genart.py, over HARRY_STRIPE). Same bit of the counter, so the
	' two can never disagree.
	' Same bit as the body, necessarily -- the stripes ARE the body, drawn in
	' the other colour. Keyed to a different bit they would swing apart from
	' the shirt they belong to.
	' DERIVED FROM hp, not recomputed. The stripe layer IS the body layer in
	' the other colour, so a second copy of the beat arithmetic would be a
	' second clock -- and the day one of them changed, his stripes would swing
	' half a stride behind his shirt. Same reason hqs comes from hq.
	hs = hp - P_HBODY
	hs = hs + P_HSTRIPE
	IF hdir = 0 THEN
		hp = hp + P_HFACING
		hf = hf + P_HFACING
		hs = hs + P_HFACING
		hq = hq + P_HLEGFACING
		hqs = hqs + P_HLEGFACING
	END IF
	' ON A FLIGHT HE STANDS, and the pose is in the borrowed slots -- AFTER
	' the facing block, because the borrowed art already carries the facing
	' (esc_stand wrote the mirror the ride needs). The FACE keeps its own
	' facing above and is not borrowed: it does not change between running
	' and standing, so there is nothing to swap.
	IF hst > 0 THEN
		hp = P_HSTB
		hs = P_HSTS
		hq = P_HSTL
		hqs = P_HSTLS
	END IF
	' HE IS STRIPED FROM CAP TO HEM. Both stripe colours run the whole upper
	' half, so both boxes span rows 0-15 and neither can be tucked away --
	' affordable only because Kelly's hat moved into a box of its own. His
	' FACE is pushed DOWN instead (hy+3, box 3..18) so it clears the cap
	' rows, where his two stripe boxes plus Kelly's hat and face already
	' make four. Worst line of a meeting: exactly four, nothing dropped.
	' HE RISES A PIXEL ON THE RECOVERY BEATS. A runner is highest at mid-flight
	' and lowest at contact; with the body pinned at a constant y, alternating
	' legs under a motionless torso reads as a dance rather than as travel.
	'
	' One pixel is enough at this size, and it lifts the BODY ONLY -- the legs
	' keep their y, so the planted foot stays on the floor and the figure
	' stretches at the waist instead of hopping. Lifting the legs too would be
	' a jump.
	'
	' Beats 2 and 4 are the recoveries, which is exactly `hanim AND 8` -- the
	' cycle's LOW beat bit. IT MUST MOVE WITH THE BEAT BITS ABOVE IT: on the
	' wrong bit he rises and falls twice per stride, a second clock inside one
	' figure, which is the flapping of DESIGN.md 0j2 in the vertical.
	'
	' Safe because HARRY'S COLLISION HAS NO VERTICAL COMPONENT: he is caught on
	' `same level AND |dx| < CATCHR`. Doing this to Kelly would desynchronise
	' his sprite from the ball and biplane windows in DESIGN.md 5a, which is
	' why it is not done to him.
	' THE WHOLE FIGURE RISES, legs included, rather than the body stretching
	' away from the feet. Two reasons, and the second was not the first plan:
	'
	'   * It is what a run does. Mid-flight BOTH feet are off the ground, so
	'     lifting the legs with the body is the correct pose, not a compromise.
	'   * Lifting the body alone opens a one-pixel gap at the waist, and the
	'     torso's bottom row and the legs' top row do not align across it --
	'     green shows through and he reads as coming apart.
	'
	' It also keeps `hfy = hy - 7` and `hy2 = hy + 16` LITERAL, which is not a
	' cosmetic concern: assets/checkbands.py reads each band's draw offset by
	' parsing those exact expressions. Bobbing a differently-named variable
	' made them unreadable and the gate failed the build -- correctly. A
	' checker that can no longer see what it checks has to fail, not shrug.
	' THE RECOVERY LIFT IS A RUNNING THING. Standing on a step he would
	' bob a pixel against a staircase that is itself moving, which reads as
	' the step dropping out from under him.
	IF hst = 0 THEN
		IF hanim AND 8 THEN hy = hy - 1
	END IF
	IF hsc = klsc THEN
		SPRITE 4,hy,hx,hp,C_HARRY
		' y-7, with the pattern at the BOTTOM of its box. The face occupies
		' figure rows 3-8 either way; what changes is where the BOX reaches,
		' and the VDP counts boxes. Drawn at y+3 it spanned rows 3-18 and put
		' a third Harry box on every torso row -- five on a line with Kelly's
		' two, so the VDP dropped his stripes whenever they were level. Drawn
		' at y-7 the box spans -7..8 and the torso rows carry two boxes.
		hfy = hy - 7
		SPRITE 5,hfy,hx,hf,C_SKIN
		#if NES
		' RUNNING, THE STRIPES RIDE IN THE BODY SPRITE (plane 1, palette 3's
		' second colour) -- see nes_chr.asm "MERGED SPRITES". Standing on a
		' flight the borrowed art is the old four layers.
		IF hst = 0 THEN
			SPRITE 6,SPRHID,0,0,0
		ELSE
			SPRITE 6,hy,hx,hs,C_HSTRIPE
		END IF
		#else
		SPRITE 6,hy,hx,hs,C_HSTRIPE
		#endif
		hy2 = hy + 16
		SPRITE 7,hy2,hx,hq,C_HARRY
		' SLOT 27, AND NOT 8. THE SLOTS ARE ALLOCATED IN BLOCKS: 0-3 Kelly,
		' 4-7 Harry, 8-15 the obstacles, 16-23 their propellers, 24-26 the
		' radar. Slot 8 is the FIRST OBSTACLE, and the obstacle pass runs later
		' in this same routine -- so his leg stripes were written and then
		' overwritten every single frame, and his trousers stayed white with no
		' error anywhere. The free block starts at 27.
		'
		' Being the highest-numbered of his four is also what we want: down on
		' the leg rows he has only these two boxes (the other three are sixteen
		' rows up), so meeting Kelly is two against two, exactly the per-line
		' limit -- and if anything ever does overflow, the VDP keeps the four
		' LOWEST, so what goes is the stripe. He loses his shoes, not his legs.
		#if NES
		IF hst = 0 THEN
			SPRITE 27,SPRHID,0,0,0
		ELSE
			SPRITE 27,hy2,hx,hqs,C_HSTRIPE
		END IF
		#else
		SPRITE 27,hy2,hx,hqs,C_HSTRIPE
		#endif
	ELSE
		SPRITE 4,SPRHID,0,0,0
		SPRITE 5,SPRHID,0,0,0
		SPRITE 6,SPRHID,0,0,0
		SPRITE 7,SPRHID,0,0,0
		SPRITE 27,SPRHID,0,0,0
	END IF

	' Obstacles: slots 8-15, TWO per band. An actor costs two sprite BOXES on
	' any scanline (see the note above), so a line carries at most Kelly 2 +
	' 2 obstacles, or -- on Harry's floor, where obstacles are suppressed --
	' Kelly 2 + Harry 2. Either way four, which is the VDP's limit.
	FOR di = 0 TO 7
		dk = obk(di)
		ds = di + 8			' 0-3 Kelly; 4-7 Harry
		' 16-23 USED TO BE THE PROPELLERS and are now unused. hide_play
		' still blanks 0-23, so they are left hidden and stay hidden --
		' nothing writes them after the plane became one sprite.
		dbn = 0
		IF di > 1 THEN dbn = 1
		IF di > 3 THEN dbn = 2
		IF di > 5 THEN dbn = 3
		' NO SPRITE HAZARD ON THE FLOOR THE CROOK IS STANDING ON -- but
		' only while he is on THIS SCREEN. Once you are face to face the
		' round is a foot race you can see, and a ball arriving in the
		' middle of it costs nine seconds for reasons that have nothing to
		' do with the chase.
		'
		' THE SCREEN TEST IS WHAT MAKES IT INVISIBLE. Clearing his whole
		' floor regardless of screen meant the cleared band moved with him,
		' so every time he changed storeys one floor's hazards vanished and
		' another's appeared in the same instant -- and with all four bands
		' in view at once that reads as objects hopping between levels. Now
		' it only happens on the screen he is actually on, where the reason
		' for it is standing right there.
		'
		' Radios are unaffected: they are characters, drawn straight into
		' the name table, and a fixture the crook happens to run past is
		' not the thing this rule is about.
		' THE RADIO IS NOT A SPRITE ANY MORE -- it is four characters,
		' stamped by draw_radios after the band blit. Zeroing the local
		' copy hides both its slots; obk() is untouched, so coll_obst
		' still sees it and it still costs nine seconds.
		IF dk = OB_RADIO THEN dk = 0
		IF dk = 0 THEN
			SPRITE ds,SPRHID,0,0,0
		ELSE
			dy = flry(dbn)
			dy = dy - 16
			dy = dy - obh(di)
			dp = P_CART
			dc = C_CART
			IF dk = OB_BALL THEN dp = P_BALL : dc = C_BALL
			IF dk = OB_PLANE THEN
				' THE PROP SPINS INSIDE THE BODY PATTERN. A
				' static arc reads as a decal painted on the
				' nose; two phases alternating between a
				' near-solid disc and broken blades is what makes
				' it a toy that is flying at you. It used to be a
				' second sprite so it could be black -- now it is
				' merged into the plane, so the phase picks a
				' whole aeroplane and costs no extra slot.
				'
				' fphs is the existing flash phase: it ticks once
				' per PASS and is immune to the frame delta,
				' which a cyclic animation has to be or it
				' aliases and the blades appear to stand still.
				IF obd(di) = 0 THEN
					dp = P_PLANEL
					IF fphs AND 4 THEN dp = P_PLANEBL
				ELSE
					dp = P_PLANE
					IF fphs AND 4 THEN dp = P_PLANEB
				END IF
				dc = C_PLANE
			END IF
			dxx = obx(di)
			SPRITE ds,dy,dxx,dp,dc
		END IF
	NEXT di
	#if NES
	' AND THE RIGHT-HAND HALF OF EVERY ACTOR. An NES sprite is 8x16 where a
	' TMS one is 16x16, so each of the twenty-eight slots above needs a twin.
	' Done here in one call rather than as a second SPRITE statement beside
	' each of them, which is twenty-eight places for the halves to drift
	' apart. assets/nes_chr.asm explains why the art needs no repacking.
	ASM JSR nes_oam2
	ASM JSR nes_suitcases
	#endif
	RETURN

	' THE PLAYFIELD'S SPRITES ONLY -- 0-23. The radar's three (24-26) belong
	' to the instrument rather than to the screen: blinking them out on every
	' crossing would put a new fault where the old one was, and the radar is
	' the one thing that should be steady while the store changes around it.
hide_play:
	FOR hi = 0 TO 23
		SPRITE hi,SPRHID,0,0,0
	NEXT hi
	' Harry's leg stripes live at 27, outside the 0-23 block, because 8-23
	' belong to the obstacles and their propellers. The loop cannot simply be
	' widened -- 24-26 are the RADAR, which this routine must leave alone.
	SPRITE 27,SPRHID,0,0,0
	#if NES
	ASM JSR nes_oam2
	#endif
	RETURN

hide_all:
	GOSUB hide_play
	FOR hi = 24 TO 26
		SPRITE hi,SPRHID,0,0,0
	NEXT hi
	#if NES
	ASM JSR nes_oam2
	#endif
	RETURN

	' ======================================================================
	' THE SCANNER
	' ======================================================================
	' Rows 21-23, 16 chars wide, centred: 48 characters whose PATTERNS are
	' poked directly, so a moving dot costs two writes and no name-table
	' traffic. With the flip (DESIGN.md 2a) this is how you know where Harry
	' is at all -- he can be one pixel off-screen and completely invisible.
	'
	' Rows 21-23 all sit in the THIRD screen third, so every scanner pattern
	' is at base 4096 and no third-selection arithmetic is needed.
	'
	' BOTH DOTS ARE WHITE and Kelly's BLINKS. The manual wants Kelly black
	' and Harry white, but this is the TMS9918's two-colours-per-8x1-cell
	' mode: a black dot and a white dot on the same pixel row of the same
	' character cannot both exist. Blinking distinguishes them with one
	' colour, which is what RallyX does with its player dot.
	' THE STEPS MOVE, AND EVERY ESCALATOR ON SCREEN MOVES WITH THEM. A flight
	' is twelve characters -- six per direction, sliced out of a rendered
	' 64x40 bitmap by genart.py -- so rewriting those twelve PATTERNS animates
	' the lot: 96 bytes, no name-table traffic, and the same cost whether one
	' flight is visible or ten. The phases slide the cells ALONG the slope, so
	' the steps travel up the flight rather than drifting sideways.
esc_tick:
	' ONLY SCREENS 0 AND 7 CARRY A FLIGHT, so six screens in eight skip this
	' entirely -- which is what makes rewriting the cells every frame
	' affordable. Nested, not `klsc > 0 AND klsc < 7`: the 9900 backend
	' miscompiles a compare-AND-compare (CLAUDE.md 3A).
	IF klsc > 0 THEN
		IF klsc < 7 THEN RETURN
	END IF
	' ONE PHASE PER PASS, AND NEVER MORE. There are four phases covering an
	' 8 px period, so advancing by the frame delta ALIASES: at fdv 2 the
	' pattern flips between two positions half a period apart and the
	' direction stops being readable, and at fdv 3 the sequence runs 0,3,2,1
	' -- the staircase visibly runs BACKWARDS, carrying its steps down while
	' the rider goes up. That is the wagon-wheel effect, and no amount of
	' phase arithmetic fixes it: a 4-phase cycle can only be stepped by 1.
	'
	' So the ANIMATION is the clock here, and the rider is paced from it --
	' see move_kelly, which advances him by the same fixed 2-and-1 per pass
	' rather than by fdv. Locking the two together is the only way they
	' cannot drift, and it is what "the player moves at the rate the steps
	' carry him" actually means. The cost is that a ride takes 36 passes
	' rather than 36 frames, so it slows down when the loop does -- which is
	' the honest behaviour for a machine that is carrying you.
	escp = escp + 1
	IF escp > 3 THEN escp = 0
	#if NES
	' A VBLANK OF ITS OWN, AND THIS IS THE WHOLE-SCREEN FLASH.
	'
	' PPUBUF is not flushed when it is written -- it ACCUMULATES for the whole
	' pass and the NMI empties it in one go, so every VPOKE the radar makes,
	' every HUD digit and this upload all land in the SAME vblank. And the
	' handler's copy loop does not stop when vblank ends: it runs to the end of
	' the descriptor and then writes PPUADDR and both PPUSCROLLs, which
	' mid-frame re-points the PPU's own render address. The rest of that frame
	' is drawn from the wrong place. On screen that is not a dropped tile, it
	' is the ENTIRE PICTURE jumping for a frame -- which is what has been
	' reported, repeatedly, as the screen flashing on an escalator.
	'
	' The arithmetic says it cannot be anything else. NTSC vblank is about
	' 2273 CPU cycles; NMI entry, the flicker test and OAM DMA spend ~560 of
	' them before a single byte is copied. A copy descriptor costs ~50 cycles
	' plus 14 a byte, so these six characters -- 96 bytes, because a tile is
	' SIXTEEN bytes in two bitplanes, not eight -- are ~1400 on their own.
	' That leaves about 270 cycles, or SIX single-byte pokes, for everything
	' else the pass queued. The radar alone beats that whenever a dot moves.
	'
	' Nothing smaller fixes it, because the overrun is per FRAME, not per
	' second: slowing the animation down just makes the bad frames rarer.
	' Splitting the six characters across two frames tears the staircase, and
	' only three of the six have a constant second bitplane, so dropping a
	' plane does not buy a frame's worth either. What DOES work is giving the
	' upload a vblank with nothing else in it: this WAIT flushes the pass's
	' radar and HUD writes, and the descriptor queued below is then almost all
	' the next vblank has to carry -- ~1960 cycles of 2273, inside the window
	' with room to spare.
	'
	' IT COSTS ONE FRAME A PASS, on the two screens that carry a flight and
	' nowhere else -- esc_tick has already returned on the other six. The
	' rider is paced from the animation rather than from the frame delta (see
	' below), so a slower pass slows the ride too and the two cannot drift.
	WAIT
	#endif
	' ONLY THE CELLS THAT MOVE, AND ONLY THIS SCREEN'S. genart.py measures
	' which cells move -- the step cells and the COMPOSITE copies of them
	' that cross a floor -- and groups them WEST then EAST, because only one
	' direction is ever on screen: screen 0 carries a west flight and screen
	' 7 an east one.
	'
	' THIS IS THE ONLY PER-PASS WORK UNIQUE TO THESE TWO SCREENS, and it is
	' `define_char`, which in bitmap mode is LDIRVM3 -- the TRIPLE copy, once
	' per screen third. It therefore costs three times what the character
	' count suggests, which is why these screens run slower than the rest.
	'
	' THE WEST SCREEN USED TO COST HALF AS MUCH AGAIN, because it carries TWO
	' flights: floor 1's crosses into a shop floor and floor 3's into the
	' roof, so it needed both composite sets -- nine characters against the
	' east's six, 216 bytes a pass against 144. It measured 20 passes a
	' second where the east screen managed 24-26. The two sets are
	' PIXEL-IDENTICAL and are never wanted in the same screen THIRD, so they
	' share their characters now and are told apart by the per-third colour
	' table (see esc_deck_col in setup). Six either side.
	'
	' The handrail and the frame sit past the end of both ranges and never
	' move at all.
	IF klsc = 0 THEN
		#if NES
		nchr = 110
		ncnt = 6
		ntab = 1
		#nsrc = VARPTR esc_phw0(0)
		IF escp = 1 THEN #nsrc = VARPTR esc_phw1(0)
		IF escp = 2 THEN #nsrc = VARPTR esc_phw2(0)
		IF escp = 3 THEN #nsrc = VARPTR esc_phw3(0)
		' THE SAME COLOURS THE SETUP LOAD GAVE THESE CHARACTERS: store_col's
		' bytes for the escalator run, which is all of store_col the NES
		' carries -- genart.py emits it as nes_esc_col, sliced from the codes
		' (ESC_FIRST), so a renumber moves it with them. 110 is its first.
		#ncol = VARPTR nes_esc_col(0)
		GOSUB nes_escd
		#else
		IF escp = 0 THEN DEFINE CHAR 110,6,esc_phw0
		IF escp = 1 THEN DEFINE CHAR 110,6,esc_phw1
		IF escp = 2 THEN DEFINE CHAR 110,6,esc_phw2
		IF escp = 3 THEN DEFINE CHAR 110,6,esc_phw3
		#endif
	ELSE
		#if NES
		nchr = 116
		ncnt = 6
		ntab = 1
		#nsrc = VARPTR esc_phe0(0)
		IF escp = 1 THEN #nsrc = VARPTR esc_phe1(0)
		IF escp = 2 THEN #nsrc = VARPTR esc_phe2(0)
		IF escp = 3 THEN #nsrc = VARPTR esc_phe3(0)
		#ncol = VARPTR nes_esc_col(0)
		#ncol = #ncol + 48		' character 116, six on from 110
		GOSUB nes_escd
		#else
		IF escp = 0 THEN DEFINE CHAR 116,6,esc_phe0
		IF escp = 1 THEN DEFINE CHAR 116,6,esc_phe1
		IF escp = 2 THEN DEFINE CHAR 116,6,esc_phe2
		IF escp = 3 THEN DEFINE CHAR 116,6,esc_phe3
		#endif
	END IF
	RETURN

scan_canvas:
	' THREE CHAR ROWS, on 21-23, of which the middle sixteen pixel rows
	' carry the instrument and the outer eight are margin -- four above and
	' four below. The canvas has to be three rows because the four levels
	' need four pixel rows each and 16 px does not fit in two; the margin is
	' what is left over, and putting it there rather than at one end is what
	' stops the radar touching the shop floor above and the screen edge
	' below.
	#if NES
	' THE STRIP RUNS TO THE BOTTOM OF THE SCREEN, and the instrument sits in
	' the middle of it.
	'
	' The NES name table is THIRTY rows where the TI's is twenty-four, so below
	' the scanner there were three rows this game never drew in. They are blank
	' cells, and a blank cell is all paper -- which used to be the black
	' backdrop and became the store's GREEN when the font gained a paper. A
	' green shelf under the instrument.
	'
	' Filling them with CH_SCANBK carries the grey to the edge, and the scanner
	' is then a row too high in it, so it moves down one (8320, not 8288). The
	' TI cannot follow: its name table ENDS at row 23 and the scanner already
	' sits on the last three rows, which is why this is NES-only rather than a
	' change to the shared offset.
	'
	' One row above and two below, a row per frame like the canvas itself -- a
	' burst past a few dozen VDP writes in one frame is silently dropped.
	FOR sr = 0 TO 2
		#sva = 8960			' row 24, then rows 28 and 29
		IF sr = 1 THEN #sva = 9088
		IF sr = 2 THEN #sva = 9120
		sv2 = CH_SCANBK
		FOR sq = 0 TO 31
			VPOKE #sva,sv2
			#sva = #sva + 1
		NEXT sq
		WAIT
	NEXT sr
	#endif
	FOR sr = 0 TO 2
		#if NES
		#sva = 8320			' one row lower than the TI -- see above
		#else
		#sva = 6144
		#endif
		#sva = #sva + 672		' row 21
		IF sr = 1 THEN #sva = #sva + 32
		IF sr = 2 THEN #sva = #sva + 64
		' 208, NOT 160. The store's own characters reached 158 with the
		' scanner starting at 160, which left one code free and no room
		' for a prize worth looking at. The scanner wants 48 contiguous
		' codes and 208..255 is 48 exactly, so it moved to the top and
		' the store got 96..207.
		sc2 = 208
		IF sr = 1 THEN sc2 = 224
		IF sr = 2 THEN sc2 = 240
		' ALL 32 COLUMNS, not just the canvas's 16. The eight cells at each
		' end held the SPACE character, whose colour is black on CYAN --
		' right for the HUD on row 0, wrong here, because it left the radar
		' sitting in a cyan strip. The black margin then stopped at the
		' canvas's own edges and read as a border drawn round a panel
		' rather than as space around an instrument. CH_SCANBK is one blank
		' black cell; the strip is black all the way across now, which is
		' how the original has it.
		FOR sq = 0 TO 31
			sv2 = CH_SCANBK
			IF sq > 7 THEN
				IF sq < 24 THEN sv2 = sc2 + sq - 8
			END IF
			VPOKE #sva,sv2
			#sva = #sva + 1
		NEXT sq
		WAIT
	NEXT sr
	GOSUB scan_wipe
	GOSUB scan_furn
	RETURN

	' ------------------------------------------------- the scanner's furniture
	' Without this the scanner is two dots in a void: you can see THAT Harry is
	' somewhere, but not what he is near, which is the one thing you actually
	' need when he is off-screen. Floor lines say which level, the slashes say
	' where that floor's escalator is, and the bar says where the elevator is --
	' exactly the three things the manual lists.
	'
	' FURNITURE AND DOTS ARE SEGREGATED BY PIXEL ROW ON PURPOSE, and a level
	' band is now FOUR rows, one per colour, because a pixel row carries
	' exactly one colour here:
	'
	'   +0  GREY    escalator head, and the elevator car
	'   +1  GREY    the air of that floor
	'   +2  GREY
	'   +3  YELLOW  the floor line -- and NOTHING else goes here
	'
	' THE FIRST THREE ROWS ARE THE FLOOR'S AIR AND EVERYTHING LIVES IN THEM:
	' the escalator's three-step diagonal, the lift car, and both actors, all
	' three pixels tall. They are grey in the table, and the Kop and the
	' crook recolour their own CHARACTER as they move (scan_mark) -- which is
	' what lets both of them fill the band instead of getting a pixel row
	' each. Eight pixels of this canvas is half a screen of the store, so
	' they are almost never in one character; when they are, they merge.
	'
	' Shrinking from six rows bought eight empty pixel rows, four above the
	' instrument and four below, so it no longer butts against the shop floor
	' above it or the bottom of the screen.
	'
	' The dots are erased by ANDing their bits out, so anything sharing a row
	' with one is rubbed away wherever an actor has passed -- which is why
	' scan_escs and scan_elev redraw every tick rather than once.
scan_furn:
	FOR fl = 0 TO 3
		GOSUB scan_base
		' the floor itself: a full-width line at the bottom of the band
		#if NES
		say = fbase + 5			' the last row of a six-row band
		#else
		say = fbase + 3
		#endif
		FOR fc = 0 TO 15
			sccol = fc
			GOSUB scan_pat
			VPOKE #sda,255
			#if NES
			' THE FLOOR LINE IS GOLD, AND THAT IS THE SECOND BITPLANE.
			' Plane 0 is already set here (the canvas is wiped to green,
			' see scan_wipe), so adding plane 1 lifts these eight pixels
			' from index 1 to index 3 -- the same entry the store's floor
			' bars use. Plane 1 lives eight bytes on in the same tile.
			#sdb = #sda + 8
			VPOKE #sdb,255
			#endif
		NEXT fc
		' THE ESCALATOR DIAGONALS USED TO BE DRAWN HERE TOO, and it was dead
		' work: scan_escs runs immediately below and draws the same three rows
		' for the same three floors. Every input is a pure function of fl --
		' scan_base, the side lookup, the masks, scan_pat -- and scan_or1 is an
		' OR, so doing it twice cannot differ from doing it once. Sixteen
		' statements, about 320 bytes, and nine VDP writes a floor that nothing
		' on screen could reflect.
		'
		' It is the shape a routine takes when a feature is split out and the
		' original is left behind -- scan_escs is this block plus the colour
		' write that was added later, and it carried a copy of the explanatory
		' comment as well as the code.
		'
		' A SCREENSHOT COULD NOT HAVE SETTLED IT: the radar is three pixel rows
		' tall and Classic99 clips the bottom of the screen. It was proved by
		' replaying both versions against a model of the pattern table for all
		' eight escalator-side combinations.
		WAIT
	NEXT fl
	GOSUB scan_escs
	RETURN

	' The escalator diagonals, redrawn as a unit. They live on the same pixel
	' rows the moving dots occupy, so every dot erase rubs at them and they
	' have to be put back -- see scan_tick.
scan_escs:
	FOR fl = 0 TO 2
		GOSUB scan_base
		#fea = #stes + fl
		fes = PEEK(#fea)
		' A DIAGONAL, AND IT LEANS THE WAY THE FLIGHT RUNS. The HEAD goes
		' on the upper row and the FOOT on the lower, so a west escalator
		' reads as climbing to the left and an east one to the right --
		' which is what you need when deciding which way to run.
		' THREE STEPS, one per row of the band's air. Two pixels on each
		' of two rows was a lean nobody could read at this size; three
		' rows of two, each two pixels further along, is a diagonal. It
		' stops at band row 2 -- row 3 is the floor line and nothing
		' may touch that.
		IF fes = 0 THEN
			sccol = 0
			fm1 = 192		' x 0-1, head (top row)
			fm2 = 48		' x 2-3
			fm3 = 12		' x 4-5, foot
		ELSE
			sccol = 15
			fm1 = 3			' x 126-127, head
			fm2 = 12		' x 124-125
			fm3 = 48		' x 122-123, foot
		END IF
		' THE DIAGONAL HANGS FROM THE FLOOR LINE, not from the top of the
		' band -- it is a staircase coming down to this floor, so on a
		' six-row band it moves down two with the line rather than leaving
		' a gap above it.
		#if NES
		say = fbase + 2
		#else
		say = fbase
		#endif
		GOSUB scan_pat
		GOSUB scan_or1
		GOSUB scan_escc
		#if NES
		say = fbase + 3
		#else
		say = fbase + 1
		#endif
		GOSUB scan_pat
		fm1 = fm2
		GOSUB scan_or1
		GOSUB scan_escc
		#if NES
		say = fbase + 4
		#else
		say = fbase + 2
		#endif
		GOSUB scan_pat
		fm1 = fm3
		GOSUB scan_or1
		GOSUB scan_escc
	NEXT fl
	RETURN

	' THE FLIGHT IS BLACK, and it has to be written per character because the
	' colour table only knows rows -- the same reason the two actors carry
	' their own colour (scan_mark).
	'
	' This runs BEFORE the markers every tick, which is the whole ordering
	' the radar needs: the lift car is painted first and the flights next, so
	' a Kop or a crook standing on either of them paints over it. Nothing
	' moves aside to make room -- the pixels are simply ORed together and the
	' last colour written wins, so an actor in the lift shaft shows as an
	' actor rather than shifting anywhere.
scan_escc:
	#if NES
	' NO COLOUR TABLE ON THE NES -- attributes are per 16x16
	' block and cannot say what this says. See nes_setup.
	RETURN
	#endif
	#sdx = #sda + 8192
	VPOKE #sdx,SC_KOP
	RETURN

	' fbase = the top pixel row of level fl's FOUR px band, without a
	' multiply. Four levels at four rows is 16 of the canvas's 24 pixel
	' rows, and the other eight are deliberately empty -- four above and
	' four below -- so the instrument sits in the black with air around it
	' instead of butting against the shop floor above and the screen edge
	' below. The +4 is that top margin.
scan_base:
	' A LEVEL BAND IS SIX PIXEL ROWS ON THE NES AND FOUR ON THE TI.
	'
	' It was six everywhere once. It shrank to four to buy eight empty pixel
	' rows -- four above the instrument and four below -- so the scanner did
	' not butt against the shop floor above it and the bottom of the screen.
	'
	' On the NES that margin now comes from somewhere else: the name table is
	' thirty rows to the TI's twenty-four, so the strip runs past the canvas to
	' the bottom edge and the grey either side of the instrument is real cells
	' rather than blank rows inside it. That gives the band its two rows back,
	' and the instrument goes from 16 pixels tall to 24 -- half again, which is
	' what "not quite so vertically thin" asks for.
	'
	' The TI cannot follow: its name table ENDS at row 23, the scanner is on
	' the last three rows, and there is nowhere to put the margin. So the band
	' height is per-target and every row offset below is derived from it.
	'
	' An IF ladder rather than arithmetic: four levels, and x6 needs a temp
	' this program has no RAM for (two bytes free).
	#if NES
	fbase = 0
	IF fl = 0 THEN fbase = 18
	IF fl = 1 THEN fbase = 12
	IF fl = 2 THEN fbase = 6
	#else
	fbase = 3 - fl
	fbase = fbase + fbase
	fbase = fbase + fbase		' (3-fl)*4
	fbase = fbase + 4
	#endif
	RETURN

scan_or1:
	' THE ONE READ-MODIFY-WRITE ON THE PATTERN TABLE. The radar ORs a
	' pixel row into a canvas character, so it has to know what is already
	' there. On the NES that read comes from nsc, which scan_wipe zeroed
	' and which only this routine writes -- so it is exact, not an
	' approximation of what the PPU holds.
	' AND ON THE NES IT CLEARS RATHER THAN SETS, WHICH IS NOT A TYPO.
	'
	' This routine only ever draws the escalator flights (three call sites,
	' all in scan_escs). On the TI they are drawn as INK and coloured black by
	' scan_escc, so the bits go IN. Here the canvas is wiped to green -- plane
	' 0 set everywhere, see scan_wipe. Black is index 2: clear plane 0 and
	' set plane 1 for the same pixels. Preserve the caller's pattern address.
	'
	' 255 - fm1 is NOT fm1: a byte subtracted from all-ones never borrows, so
	' it is the bitwise complement without needing one.
	#if NES
	#nsi = #sda - #nsb
	sva = nsc(#nsi)
	fmn = 255 - fm1
	sva = sva AND fmn
	nsc(#nsi) = sva
	VPOKE #sda,sva
	#nsi = #nsi + 8
	sva = nsc(#nsi)
	sva = sva OR fm1
	nsc(#nsi) = sva
	#sda = #sda + 8
	#else
	sva = VPEEK(#sda)
	sva = sva OR fm1
	#endif
	VPOKE #sda,sva
	#if NES
	#sda = #sda - 8
	#endif
	RETURN

	' (sccol 0..15, say 0..23) -> pattern address #sda
scan_pat:
	scrow = say / 8
	scpr = say AND 7
	sc3 = 208
	IF scrow = 1 THEN sc3 = 224
	IF scrow = 2 THEN sc3 = 240
	sc3 = sc3 + sccol
	#sda = 4096
	#sda = #sda + sc3 * 8.
	#if NES
	' AND AGAIN FOR THE SECOND BITPLANE'S WORTH OF STRIDE. An NES tile is
	' sixteen bytes where a TMS pattern is eight; the canvas characters sit at
	' the same address 4096 they had in the TMS bitmap mode's third screen
	' third (see nes_bgbank), so only the stride differs. Written as the same
	' step twice rather than as *16, so there is one expression to keep right.
	#sda = #sda + sc3 * 8.
	#endif
	#sda = #sda + scpr
	RETURN

	' Blank the canvas by WRITING zeros rather than copying 384 of them out
	' of ROM. This runs twice a game -- at setup and on a new Krook -- so a
	' loop costs nothing anybody can perceive, and it hands the fixed area
	' back the best part of half a kilobyte, which is the budget that
	' actually binds. Paced in bursts: a few hundred VDP writes in a single
	' frame are silently dropped (CLAUDE.md 3A).
scan_wipe:
	' THIS ADDRESS IS A CHARACTER CODE IN DISGUISE, AND IT WENT STALE.
	' 4096 is the pattern table's BOTTOM THIRD -- rows 16-23, which is
	' band 0 and the radar together -- and the canvas characters begin at
	' genart's SCAN_FIRST, so the base is 4096 + SCAN_FIRST*8. It was
	' written out by hand as 4096 + 160*8 when SCAN_FIRST was 160; art
	' added later moved SCAN_FIRST to 208 and nothing moved this with it,
	' so the wipe zeroed the 48 characters BELOW the canvas and never
	' touched the canvas at all.
	'
	' Two of those forty-eight are STRUCTURE. ENDWALL is the building's
	' outside wall and SLABP is a pillar's cap. Blanking a pattern in ONE
	' THIRD leaves a character that draws correctly everywhere else and
	' falls back to its own background colour here -- so the GROUND FLOOR's
	' outside wall turned into plain green while the identical wall one
	' storey up was perfect, and the ground floor's pillars lost the brick
	' carried up through the bar above them. ENDWALL appears only on
	' screens 0 and 7, which is exactly why it was reported as happening
	' only on the escalator screens, mirrored side to side.
	'
	' The name table was correct the whole time. Probing it said so, four
	' times. It was the GLYPH that was empty, in one third only -- which a
	' probe that copies the character somewhere else to look at it cannot
	' see, because the copy renders from a different third's pattern.
	'
	' renumber.py rewrites this line from genart.SCAN_FIRST, and
	' checkstruct.py fails the build if the two disagree.
	#swa = 5760			' 4096 + SCAN_FIRST*8, the canvas patterns
	#if NES
	' AN NES TILE IS SIXTEEN BYTES, NOT EIGHT -- two bitplanes. DERIVED FROM
	' THE LINE ABOVE rather than written out again: renumber.py rewrites that
	' literal out of genart.SCAN_FIRST and checkstruct.py checks it, and a
	' second hand-kept copy of the same number is exactly the fault recorded
	' in the comment above this routine.
	#swa = #swa + #swa
	#swa = #swa - 4096
	#endif
	' THE SHADOW TAKES ITS BASE FROM THE LINE ABOVE, never from a second
	' copy of the number. renumber.py rewrites that literal out of
	' genart.SCAN_FIRST, and a hand-kept duplicate of it is precisely the
	' fault recorded in the comment above -- one copy moved, the other did
	' not, and the wipe spent months clearing the wrong forty-eight
	' characters. 6 x 64 is 384, which is the size of nsc.
	#if NES
	#nsb = #swa
	#nsi = 0
	#endif
	#if NES
	' Clear the shadow and CHR together in three direct 256-byte copies.
	' scan_wipe is called only inside the full-redraw transaction on NES.
	ASM JSR nes_scan_clear
	#else
	FOR swj = 0 TO 5
		FOR swi = 0 TO 63
			VPOKE #swa,0
			#swa = #swa + 1
		NEXT swi
		WAIT
	NEXT swj
	#endif
	RETURN

	' One actor per tick, at about 10 Hz: erase where it was, draw where it
	' is. Six VDP ops a tick, which is nothing.
scan_tick:
	sct = sct + fdv
	IF sct < 6 THEN RETURN
	sct = 0

	' THE TWO ACTORS ARE SPRITES; EVERYTHING ELSE IS CHARACTERS.
	'
	' That split is what makes the instrument simple. The floor lines, the
	' flights and the lift car do not move relative to the canvas, so they
	' are pixels in the scanner's own characters and cost nothing to keep.
	' The Kop and the crook DO move, and as sprites they need no colour
	' table, no erase and no priority arithmetic -- they draw over the
	' furniture because sprites always do, and nothing shifts to make room.
	'
	' IT ALSO REMOVED THE BLINK. Kelly flashed because a pixel row of this
	' canvas can only carry one colour, so at close range the two markers
	' merged and the blink was the only thing left to tell them apart. Two
	' sprites are two colours wherever they stand.
	'
	' The furniture is drawn ONCE, by scan_furn. It used to be redrawn every
	' tick because erasing a character-based marker ANDed bits out of
	' whatever it was standing on; there is nothing left to rub it away. The
	' car still redraws itself, because the car actually moves.
	' -- the lift car. IT WAS FLICKERING, and the cause was not the drawing
	' but the ERASING: scan_elev cleared its three cells and put them back
	' every tick, whether or not the car had moved, so several times a second
	' there was a window with the pixels off. A sprite has no erase at all --
	' it is placed, and the VDP does the rest -- and slot 26 sits BELOW the
	' two markers, so the Kop and the crook pass over it without either of
	' them having to know the car exists.
	' THE BAND TOP, then two rows in so the car sits just above the floor
	' line like the escalator does. See scan_base for the band height.
	#if NES
	' THE WHOLE ROW: the car is five pixels tall, band top to the pixel above
	' the floor line (the markers stay two rows in and three tall).
	say = 0
	IF elvl = 0 THEN say = 18
	IF elvl = 1 THEN say = 12
	IF elvl = 2 THEN say = 6
	#else
	say = 3 - elvl
	say = say + say
	say = say + say				' (3-lv) * 4
	say = say + 4				' the top margin, then band row 0
	#endif
	sdy = 167
	#if NES
	' THREE ROWS FOR THE PICTURE AND A FOURTH FOR THE SCANNER, which sits one
	' row lower here so it is centred in a strip that reaches the bottom of a
	' thirty-row name table. A sprite's y is a SCREEN coordinate and knows
	' nothing about where the canvas was drawn, so it has to be told -- at BOTH
	' sites, the crook's dot and the lift car's bar.
	sdy = sdy + 32
	#endif
	sdy = sdy + say
	' 118, NOT 120, AND THE TWO HAVE TO BE WORKED OUT THE SAME WAY. A marker
	' is three pixels wide and the car is five, so putting both left edges at
	' the same x leaves their CENTRES two apart -- and an actor standing dead
	' centre in the lift read as standing at its left-hand edge.
	'
	' An actor in the shaft is at store x 120 on screen 3, which is canvas
	' 3*16 + 120/16 = 55, so his three pixels are screen 119-121 and his
	' centre is 120. Five pixels centred on 120 start at 118. The character
	' version had the same two-pixel error (char column 7, bits 248, screen
	' 120-124) and the sprite inherited it.
	SPRITE 26,sdy,118,P_RADCAR,C_RCAR

	' -- the two markers. dotx 0..127 across the store, doty 0..23 down it;
	' the canvas is characters 8-23 of rows 21-23, so screen x is 64 + dotx.
	'
	' ONE DOT, FROM A SCREEN, AN X AND A FLOOR. Kelly and the crook are the
	' same thirteen statements of arithmetic with different inputs, and they
	' were written out twice.
	sdsc = klsc
	sdxp = klx
	sdlv = klv
	GOSUB scan_dot
	SPRITE 24,sdy,sdx,P_RADDOT,C_RKOP
	sdsc = hsc
	sdxp = hx
	sdlv = hlv
	GOSUB scan_dot
	SPRITE 25,sdy,sdx,P_RADDOT,C_RCROOK
	#if NES
	' NORMALISE WHAT WE JUST WROTE, IN THE SAME FRAME.
	'
	' draw_actors ends with nes_oam2 and runs BEFORE this routine, so the three
	' radar slots were left holding the raw TMS colour until the next frame's
	' pass. The PPU reads only bits 0-1 of that byte, so for one frame a marker
	' renders as `colour AND 3` and afterwards as nes_spal's answer -- and where
	' those two disagree the marker changes colour every time it is rewritten.
	' The lift car did exactly that, orange for one frame in six and white for
	' the other five, which reads as a blinking sprite.
	'
	' nes_spal is now self-consistent for every colour this game uses, so this
	' call is belt and braces -- but it is the thing that makes the invariant
	' TRUE rather than merely arranged: no slot is ever left un-normalised.
	ASM JSR nes_oam2
	ASM JSR nes_suitcases
	#endif
	RETURN

	' sdsc/sdxp/sdlv in, sdx/sdy out. The bias and the row meanings that used
	' to be explained twice are explained here once.
	'
	' 167, NOT 168. The VDP puts a sprite's top line at y + 1, so a sprite
	' asked for the canvas's own row lands one pixel low -- which on a
	' three-pixel marker in a three-pixel band means its bottom row sits on the
	' yellow floor line. The character markers this replaced were poked
	' straight into the pattern table and needed no such bias, which is exactly
	' why it was easy to carry the old number across.
scan_dot:
	sax = sdsc
	sax = sax + sax
	sax = sax + sax
	sax = sax + sax
	sax = sax + sax				' screen * 16
	sxf = sdxp / 16
	sax = sax + sxf
	' As the lift car above: the band top, then two rows in so the marker
	' stands on the floor line rather than floating at the top of the band.
	#if NES
	say = 2
	IF sdlv = 0 THEN say = 20
	IF sdlv = 1 THEN say = 14
	IF sdlv = 2 THEN say = 8
	#else
	say = 3 - sdlv
	say = say + say
	say = say + say				' (3-lv) * 4
	say = say + 4				' the top margin, then band row 0.
	#endif
						' Rows 0-2 are that floor's air; row 3
						' is the yellow line and the marker
						' must not touch it.
	sdx = 64
	sdx = sdx + sax
	sdy = 167
	#if NES
	' THREE ROWS FOR THE PICTURE AND A FOURTH FOR THE SCANNER, which sits one
	' row lower here so it is centred in a strip that reaches the bottom of a
	' thirty-row name table. A sprite's y is a SCREEN coordinate and knows
	' nothing about where the canvas was drawn, so it has to be told -- at BOTH
	' sites, the crook's dot and the lift car's bar.
	sdy = sdy + 32
	#endif
	sdy = sdy + say
	RETURN

	' ======================================================================
	' HUD
	' ======================================================================
hud_all:
	' TWO COLUMNS IN FROM THE LEFT. The score line ran hard against the
	' screen edge, which the TI's overscan eats on a real set.
	#if NES
	PRINT AT 2 + 64,"SCORE"
	#else
	PRINT AT 2,"SCORE"
	#endif
	#if NES
	PRINT AT 16 + 64,"TIME"
	#else
	PRINT AT 16,"TIME"
	#endif
	GOSUB hud_score
	sud = scmark AND 1
	GOSUB score_mark		' static until the HUD is drawn again
	GOSUB hud_time
	GOSUB hud_kops
	RETURN

	' Score is in UNITS OF TEN with a fixed trailing zero, so a 16-bit
	' counter reaches 655,350 -- and the x300 bonus band can pay 15,000 for
	' one capture, which is already past a byte and well on the way to a word.
hud_score:
	#psv = #score
	' A RAW NAME-TABLE ADDRESS IS A PORTING HAZARD IN DISGUISE. On the NES the
	' name table is at 8192, not 6144, and the picture sits 96 bytes lower
	' again -- so this constant was pointing at $1808, which is inside the
	' PATTERN table. The digits were not merely invisible: every score update
	' was writing them over the artwork of a store character.
	#if NES
	#psa = 8264
	#else
	#psa = 6152
	#endif
	' AND IT FALLS THROUGH -- no RETURN here. scr_at is the body this routine
	' used to have inline; the title screen needs the same six digits at two
	' other addresses, so it is a label rather than a copy. Fall-through is
	' ordinary control flow in CVBasic, and checkdead.py models it.

	' SIX DIGITS AT #psa, FROM #psv. The caller sets both.
scr_at:
	#psd = 10000
	' BLANK THE LEADING ZEROS. 000050 reads as a six-digit number that happens
	' to be small; 50 reads as a score. Every arcade cabinet this is imitating
	' does the latter.
	'
	' All five digits may be blanked, not four: the fixed trailing zero below
	' is always printed, so a score of nothing still shows a "0" and the field
	' is never empty.
	pszs = 1
	GOSUB prt_digits
	VPOKE #psa,48				' the fixed trailing zero
	RETURN

hud_time:
	' NOT WHILE THE FIELD IS BLANKED. Every caller here -- the tick, the
	' nine-second penalty, the bonus tally -- wants the digits to show the
	' current value, and none of them knows about the low-time flash. If
	' they wrote regardless, a tick landing in a blank phase would put the
	' number back on its own and leave the word missing.
	'
	' Nothing is lost by skipping: the next on-phase calls time_show, which
	' comes straight back here and draws whatever the value is by then.
	IF tflon = 0 THEN RETURN
	#psv = tsec
	#if NES
	#psa = 8277
	#else
	#psa = 6165
	#endif
	#psd = 10
	' THE CLOCK STAYS PADDED. A countdown is a fixed-width field the player
	' glances at -- "05" holds its place where "5" jumps a column, and a
	' number that moves while it falls is harder to read at speed. Only the
	' score is suppressed.
	pszs = 0
	GOSUB prt_digits
	RETURN

	' THE INDICATOR SHOWS SPARES, not total Kops -- CLAUDE.md 7A, and the
	' manual agrees in its own words ("three reserve Kops"). This routine IS
	' called with kops = 0 on the last life, so the subtraction is guarded:
	' a bare kops-1 wraps to 255 and lights every icon exactly when the
	' player has none.
hud_kops:
	spare = 0
	IF kops > 0 THEN spare = kops - 1
	' Five cells, columns 25..29: two blanks after TIME and at the right.
	' Six or more reserves use one hat, lowercase x (font slot 42), count.
	#if NES
	#pla = 8281
	#else
	#pla = 6169
	#endif
	FOR pli = 0 TO 4
		sud = 32
		#if NES
		' Icons are sprites; keep their background cells blue.
		#else
		IF spare < 6 THEN
			IF pli + spare > 4 THEN sud = CH_KOPIC
		ELSE
			IF pli = 2 THEN sud = CH_KOPIC
		END IF
		#endif
		VPOKE #pla,sud
		#pla = #pla + 1
	NEXT pli
	IF spare > 5 THEN
		#pla = #pla - 2
		VPOKE #pla,42
		#pla = #pla + 1
		sud = spare + 48
		VPOKE #pla,sud
	END IF
	#if NES
	ASM JSR nes_hats
	#endif
	RETURN

#if NES
	' ----------------------------------------------------------------------
	' Attributes select a palette per 16x16 quadrant. gennescolor.py derives
	' eight screen tables; draw_screen stages one in nesb, masks fixtures,
	' then uploads all 64 bytes through nes_attrs_put within one vblank.
	' A MESSAGE BOX GOES GOLD ON DARK BLUE, and the caller says which four
	' bytes in #nav.
	'
	' The text's paper is index 1 and its ink index 3 (see the font upload);
	' over the store those are P0's green and gold -- the same green the box is
	' sitting on, which is what made the messages hard to read. P1 is the HUD's
	' palette, dark blue and gold, so pointing the box's attribute bytes at it
	' gives a message the same treatment as the score line.
	'
	' FOUR BYTES AND NOT ONE MORE. An attribute byte covers four characters by
	' four, and the box is sized and placed to cover exactly four of them
	' (gentitle.py BOX_ROW/BOX_COL/BOX_W): byte columns 2..5, which is name
	' columns 8..23. Anything wider would recolour shop floor beside the box.
	'
	' THIS IS A ROUTINE BECAUSE IT WAS WRITTEN OUT TWICE AND MISSED A THIRD
	' TIME. GOT HIM! kept the store's colours while the other boxes changed,
	' and nothing failed -- it is a readable message in the wrong palette.
	' checkmsg.py now fails the build if a message box is drawn without one of
	' these beside it.
	'
	' Nothing puts them back, because nothing needs to: every path out of a
	' message box redraws the screen, and draw_screen calls nes_attr, which
	' rewrites all sixty-four.
nes_boxatt:
	' THE RESULT BOX (#nav 9170) IS PPU ROWS 9-11, ONE ATTRIBUTE ROW: its upper
	' quadrants hold the roof slab (row 8) and the box's top row, its lower
	' ones the text and the bottom row. Upper = P3, which is P0 with black
	' swapped for the box's navy, so the slab keeps its green and gold and the
	' top row, drawn in CH_ECAR (solid index 2), is navy; lower = P1, whose
	' paper IS that navy. 95 = P1 under P3, and nothing else is touched.
	'
	' GAME OVER (9178) is PPU rows 14-16: the same 95 on attribute row 3 (P3
	' over rows 12-13, where the counters already use P3; black goes navy
	' there while it is up), and P3 over P0 (15) on row 4 for its navy bottom
	' row. The lower half of row 4 is P0 on every screen (skymessage_test.py).
	WAIT
	FOR nai = 0 TO 3
		VPOKE #nav,95
		IF #nav > 9177 THEN
			#nsrc = #nav + 8
			VPOKE #nsrc,15
		END IF
		#nav = #nav + 1
	NEXT nai
	#nsrc = 8488			' PPU row 9 col 8, the result box's TOP row
	IF #nav = 9182 THEN #nsrc = 8712	' GAME OVER's bottom row, 16
	FOR nai = 0 TO 15
		VPOKE #nsrc,CH_ECAR
		#nsrc = #nsrc + 1
	NEXT nai
	WAIT
	RETURN

nes_attr:
	' nesb holds attributes only during draw_screen; flush before reuse by
	' escalator or marquee CHR uploads. One 64-byte copy fits one vblank.
	WAIT
	ASM JSR nes_attrs_put
	' Replace the title's SCORE/HI row with upper sky: 64+32 bytes,
	' two descriptors, 1444 cycles. Avoid 32 individual queued pokes.
	SCREEN blank_nes_row,0,96,32,1,32
	WAIT
	' Only the ground-floor bar gets this variant; its quadrants use P3.
	SCREEN floor_nes_row,0,736,32,1,32
	WAIT
	RETURN
#endif

	' Repeated subtraction rather than a divide: four steps, cheaper than a
	' DIV on this CPU, and only run when the value actually changes.
prt_digits:
prt_dloop:
	psn = 0
prt_dsub:
	IF #psv < #psd THEN GOTO prt_dout
	#psv = #psv - #psd
	psn = psn + 1
	GOTO prt_dsub
prt_dout:
	psv2 = 48 + psn
	' pszs: 0 = pad, 1 = still blanking leading zeros, 2 = past them. The
	' caller sets 0 or 1 and this walks it to 2 at the first digit that
	' matters, so a zero INSIDE the number (the 0 of 1024) still prints.
	IF pszs = 1 THEN
		IF psn = 0 THEN
			psv2 = 32
		ELSE
			pszs = 2
		END IF
	END IF
	VPOKE #psa,psv2
	#psa = #psa + 1
	' ONE DIVIDE INSTEAD OF A FOUR-STEP LADDER.
	'
	' This was `IF #psd = 10000 THEN #psd = 1000 : GOTO prt_dloop` and three
	' more like it -- four compares, four assignments and four jumps to walk a
	' number down one decimal place. A DIV does it in one instruction.
	'
	' CLAUDE.md 3A says to hand-convert `/` and `%` away, and that rule is about
	' SPEED in per-frame code. This is not per-frame code: the score is drawn
	' when it changes and the clock once a second, so the cost is a handful of
	' DIVs a second against roughly sixty bytes of the one budget that is full.
	' The trade runs the other way here, and it is worth saying so rather than
	' letting the next reader "fix" it back.
	IF #psd = 1 THEN RETURN
	#psd = #psd / 10
	GOTO prt_dloop

	' #addv (units of ten) into the score, with the bonus Kop check
add_score:
	#score = #score + #addv
	GOSUB hud_score
	IF #score >= #nextk THEN
		#nextk = #nextk + 1000
		IF kops < 9 THEN
			kops = kops + 1
			GOSUB hud_kops
			sfk = 1
		END IF
	END IF
	RETURN

	' ======================================================================
	' THE CLOCK
	' ======================================================================
	' Counted down BY FRAME DELTA, never once per loop pass: a per-pass
	' counter is not a clock, and a warning cue that drifts under load is
	' least reliable exactly when the frame is busiest.
tick_timer:
	IF tfr > fdv THEN
		tfr = tfr - fdv
	ELSE
		tfr = tfr + TICKFR
		tfr = tfr - fdv
		IF tsec = 0 THEN
			tout = 1
			RETURN
		END IF
		tsec = tsec - 1
		GOSUB hud_time
		IF tsec = 0 THEN tout = 1
	END IF
	' falls through to the flash -- no GOTO, so the whole routine stays on
	' one traceable path
	' The flash runs off fphs, its OWN counter. Keying it on the parity of a
	' timer that decrements by a VARIABLE delta would freeze the moment the
	' delta happened to be even -- so the warning would die exactly when the
	' frame is busiest, which is when the player needs it most.
tick_flash:
	IF tsec > 9 THEN
		GOSUB time_show
		RETURN
	END IF
	tfl = 0
	IF fphs AND 16 THEN tfl = 1
	IF tfl <> tflon THEN
		' BOTH THE LABEL AND THE NUMBER. Blinking the word alone left the
		' digits sitting there steady, so the thing that was actually
		' running out was the one part of the HUD not asking to be looked
		' at -- and with the beep gone this is the only warning there is.
		'
		' Two writes rather than one seven-character blank across both:
		' the label is columns 16-19 and the number 21-22, and a single
		' string spanning them would overlap what hud_time writes, which
		' is exactly what checklayout.py exists to catch.
		IF tfl = 1 THEN
			GOSUB time_show
		ELSE
			tflon = 0
			#if NES
			PRINT AT 16 + 64,"    "
			#else
			PRINT AT 16,"    "
			#endif
			#if NES
			PRINT AT 21 + 64,"  "
			#else
			PRINT AT 21,"  "
			#endif
		END IF
	END IF
	RETURN

	' THE WHOLE FIELD BACK UP, WORD AND DIGITS TOGETHER. tflon is not just
	' "is the flash on", it is "is the TIME field currently drawn" -- and
	' hud_time honours it, which is what keeps the two halves in step.
	'
	' They used to drift apart. tick_timer calls hud_time on EVERY tick,
	' including ticks that land in a blank phase, so the digits were
	' repainted while the word stayed blank. It showed at the worst moment:
	' the round ending on `00` with no TIME beside it, because the tick that
	' wrote the last 00 happened to fall in a blank and the loop then
	' stopped, leaving the field frozen half-drawn.
time_show:
	IF tflon = 1 THEN RETURN
	tflon = 1
	#if NES
	PRINT AT 16 + 64,"TIME"
	#else
	PRINT AT 16,"TIME"
	#endif
	GOSUB hud_time
	RETURN

	' ======================================================================
	' OUTCOMES -- all reached by GOTO from the main loop with no GOSUB
	' frames outstanding, and all leaving the same way.
	' ======================================================================
do_catch:
	caught = 0
	' THE SAME BOX THE LOSSES GET. It was one line at row 10 column 11, a
	' different width in a different place from HE GOT AWAY and TIME UP -- so
	' the good outcome and the bad ones did not look like the same kind of
	' announcement, and the odd one out was the one the player earns.
	'
	' Thirteen wide at column 10, blank dark blue above and below: every font
	' character is black on HUD_BG, so a row of spaces is a solid bar and the
	' frame costs two strings and no new characters (see lose_kop).
	#if NES
	' no actor may stand on the box (assets/nes_chr.asm)
	ASM JSR nes_boxhide
	#else
	GOSUB box_hide		' no actor may stand on top of the box
	#endif
	#if NES
	' FLUSH THE PASS BEFORE DRAWING A BOX. PPUBUF accumulates for a whole loop
	' pass and is emptied by one NMI, so a message box -- sixty-four cells,
	' sixty-four single-byte descriptors -- was landing in the same vblank as
	' every radar poke and HUD digit the pass had made. The copy then ran past
	' the end of vblank and the tail was DISCARDED at the PPU: a box with
	' characters missing, and the cut moving from run to run, which is why it
	' read as intermittent corruption.
	'
	' One WAIT here empties the buffer; the box's own writes then self-pace,
	' because WRTVRM waits when PPUBUF fills. That is also why the TITLE never
	' needed this and must not have it: it is drawn at boot with nothing else
	' queued, and a WAIT per run made its twelve runs appear one frame at a
	' time -- a logo that visibly assembled itself.
	WAIT
	#endif
	#tta = VARPTR msg_gothim(0)
	GOSUB run_list
	#if NES
	' nes_boxatt supplies a matching bottom margin without a fourth row.
	#nav = 9170			' the third-floor box -- see nes_boxatt
	GOSUB nes_boxatt
	#endif
	GOSUB life_finish		' finish a life just earned on the catch frame
	GOSUB snd_off			' nothing rings on through the count
	' THE CAST STAYS ON SCREEN FOR THE COUNT. Hiding everything first threw
	' away the picture the player had just earned -- Kelly stood over Harry
	' where the catch happened -- and turned the bonus into a separate screen
	' that could have belonged to any round. They stay, the clock empties into
	' the score, and only then does the board clear.
	GOSUB bonus_count
	' Read the tally while finishing even an award on its very last tick.
	FOR bwi = 1 TO 21
		WAIT
		WAIT
		WAIT
		GOSUB life_tick
	NEXT bwi
	GOSUB snd_off
	GOSUB hide_all
	krk = krk + 1
	GOSUB reset_prizes
	GOSUB start_krook
	GOTO main

	' THE BONUS IS COUNTED OUT, NOT AWARDED. Dropping the whole sum into the
	' score in one frame tells the player a number; ticking the clock down a
	' unit at a time, with the score climbing and a beat under each step,
	' tells them what the number was FOR. It is the pay-off for every second
	' they saved, and every arcade game of this era spends a moment on it.
	'
	' It also costs nothing to get right: the loop already has to run down
	' `tsec`, so the animation IS the calculation, and the repeated-addition
	' note below stops applying -- each step adds one band's worth.
	'
	' x100 for Krooks 1-9, x200 for 10-15, x300 from 16. Two independent
	' sources agree on those bands; the manual's own wording suggests
	' 1-8 / 9-16 / 17+ and DESIGN.md 0 records the disagreement.
	'
	' IN UNITS OF TEN, WHICH IS WHAT THE SCORE IS COUNTED IN, so the bands are
	' 10 / 20 / 30 and not 100 / 200 / 300.
	'
	' They were 100 / 200 / 300 and paid TEN TIMES the right bonus -- 1,000 a
	' time unit where the original pays 100. `add_score` takes `#addv` in units
	' of ten (the prize beside it is `#addv = 5` for fifty points, and the bonus
	' Kop threshold is `#nextk = 1000` for ten thousand), so writing the band in
	' POINTS here shifted every tally one decimal place. Reported from play as
	' "it seems like you awarded 1000 per time unit left" -- exactly right.
	'
	' Nothing failed: 1,000 a unit is a plausible-looking number, the digits
	' all line up, and the only symptom is a score that runs away. The tell is
	' a constant written in a different unit from the routine it is passed to,
	' which is the same class of fault as the px-per-pass speeds in 3A.
	'
	' (This is also why the old comment here said "#bval MUST BE 16-BIT: 300
	' does not fit in a byte". At 10 / 20 / 30 it would, but it stays 16-bit
	' because `#addv` is, and a byte here would buy two bytes of ROM in
	' exchange for a truncation trap the next time somebody edits a band.)
bonus_count:
	' THE CLOCK IS ABOUT TO BE COUNTED DOWN, so the field has to be up --
	' the round can end on any phase of the low-time flash, and a tally
	' running into a blanked field would draw nothing at all.
	GOSUB time_show
	#bval = 10
	IF krk > 9 THEN #bval = 20
	IF krk > 15 THEN #bval = 30
bn_loop:
	IF tsec = 0 THEN RETURN
	tsec = tsec - 1
	GOSUB hud_time
	#addv = #bval
	GOSUB add_score
	GOSUB life_tick
	' TESTSOUNDS TALLY B -- a blip that COUNTS rather than a buzz that
	' ratchets. Two frames on and two off at 1,036 Hz (divisor 108), against
	' the 373 Hz it was: the pitch is what separates a count from the
	' timer's own low tick, and the shorter gap makes ten of them a run
	' rather than a queue.
	'
	' NES uses a lower 415 Hz pulse tick (divisor 270); the full catch path
	' in iNES was silent at divisor 108. snd_off has freed channel 1.
	' Other targets keep channel 2. The effect table uses it for the upper voice of a
	' two-note effect, so a tick here cannot cancel a sustained tone on
	' channel 1 (CLAUDE.md 3A: two SOUNDs on one channel back to back just
	' cancel the first). The bench plays B on channel 0 because the bench
	' has nothing else running.
	#if NES
	' iNES needs control/volume before the pitch write to start a note.
	IF spt = 0 THEN
		SOUND 1,,12
		SOUND 1,270
	END IF
	#else
	IF spt = 0 THEN SOUND 2,108,12
	#endif
	FOR bwi = 1 TO 2
		WAIT
	NEXT bwi
	#if NES
	IF spt = 0 THEN SOUND 1,0,0
	#else
	IF spt = 0 THEN SOUND 2,0,0
	#endif
	FOR bwi = 1 TO 2
		WAIT
	NEXT bwi
	GOTO bn_loop

	' AND IT ENDS ON ITS LAST BLIP -- there is no closing accent.
	'
	' Two were tried. The bench's own ending for this variant rose a fourth,
	' to 2,542 Hz, and a square wave there is a shriek -- the same fault the
	' pickup was rewritten for. Dropping it an OCTAVE BELOW the ticks, to
	' 518 Hz, was reported the same way, and that one cannot be too high by
	' any measure: it is the lowest note in the effect.
	'
	' So the complaint is not the pitch, it is the extra note. A tally is
	' arithmetic, and arithmetic finishes when the last term is added; a
	' flourish after it is a second event the player has to interpret, and
	' the HUD has already said the clock is empty. The count stops when the
	' counting stops.

	' `calc_bonus` USED TO LIVE HERE and computed the whole sum by repeated
	' addition, to dodge two hazards at once: `tsec * bmul` is an 8-bit
	' product (a 50-unit capture in the x300 band pays 15,000, six times past
	' a byte), and multiplying properly lands on the MPY/r0 hazard where a
	' 16-bit variable read straight after being multiplied returns the
	' product's high word. Counting the bonus out a unit at a time (above)
	' removes the multiply entirely rather than working around it -- the loop
	' the player watches IS the arithmetic.
	'
	' It also fixed the last-tick case for free: `bn_loop` tests `tsec = 0`
	' on entry, where the old `FOR bi = 1 TO tsec` would have run its body
	' once and paid a full multiplier for no time at all (CLAUDE.md 3A).

do_escape:
	escapd = 0
	rsn = 0
	GOTO lose_kop

	' Two ways to lose a Kop here, and the message has to be read BEFORE the
	' flags are cleared -- clearing first made the biplane test dead code and
	' every biplane death say TIME UP.
do_death:
	rsn = 2
	IF dead = 1 THEN rsn = 1
	tout = 0
	dead = 0
lose_kop:
	' AND THE SAME BEFORE THE MESSAGE BOX. Losing on the clock means the
	' flash was running, so without this the last thing the player sees is
	' whichever half of the field the final pass happened to leave behind.
	GOSUB time_show
	' THE CAST IS NOT TAKEN AWAY YET -- hide_all now runs AFTER the beat.
	'
	' It used to run here, so the moment the clock emptied, Harry and the
	' thing that had just hit him vanished and the sound played over an empty
	' store. The hit that ENDS a round is the worst case: `do_hit` sets tout
	' before the freeze starts and the main loop leaves on the very next pass,
	' so the hit sound gets one tick and everything is already gone.
	'
	' The pause drains the sound; leaving the actors up means it drains over
	' the picture that caused it. Nothing is moving -- the pause ticks sfx_tick
	' and nothing else -- so it is a held tableau, not a frozen game.
	' THE MESSAGE BOX, ON THE GAME SCREEN AND NOT INSTEAD OF IT.
	'
	' It used to CLS before GAME OVER, so the last thing the player saw was
	' the store being deleted and then two words on an empty field -- which
	' reads as the program ending rather than as the game ending. The store
	' stays; the message sits in the middle of it.
	'
	' THE BOX IS THE FONT'S OWN BACKGROUND. Every font character is black on
	' HUD_BG (dark blue), so a row of SPACES is a solid dark blue bar. A blank
	' row above and below the text is a frame for the price of two strings and
	' no new characters, and it reads against the store because nothing else on
	' the playfield is that colour.
	'
	' THIRTEEN WIDE, WHICH IS THE LONGEST MESSAGE PLUS ONE EITHER SIDE.
	' HE GOT AWAY and THE BIPLANE are both eleven. Every string below is padded
	' to exactly thirteen so the box has straight edges, and column 10 puts it
	' at columns 10-22 -- centre 16, the screen's.
	'
	' THE REASON IS ALWAYS ON THE SAME ROW, and that is what lets one layout
	' serve both cases. Losing a life draws three rows around it; losing the
	' last one draws two more ON TOP, so GAME OVER appears above the reason
	' rather than replacing it. Printing the reason at a different row for each
	' case would need `PRINT AT` with a variable, and every other PRINT in this
	' program uses a constant.
	#if NES
	' no actor may stand on the box (assets/nes_chr.asm)
	ASM JSR nes_boxhide
	#else
	GOSUB box_hide		' no actor may stand on top of the box
	#endif
	#if NES
	' FLUSH THE PASS BEFORE DRAWING A BOX. PPUBUF accumulates for a whole loop
	' pass and is emptied by one NMI, so a message box -- sixty-four cells,
	' sixty-four single-byte descriptors -- was landing in the same vblank as
	' every radar poke and HUD digit the pass had made. The copy then ran past
	' the end of vblank and the tail was DISCARDED at the PPU: a box with
	' characters missing, and the cut moving from run to run, which is why it
	' read as intermittent corruption.
	'
	' One WAIT here empties the buffer; the box's own writes then self-pace,
	' because WRTVRM waits when PPUBUF fills. That is also why the TITLE never
	' needed this and must not have it: it is drawn at boot with nothing else
	' queued, and a WAIT per run made its twelve runs appear one frame at a
	' time -- a logo that visibly assembled itself.
	WAIT
	#endif
	#tta = VARPTR msg_timeup(0)
	IF rsn = 0 THEN #tta = VARPTR msg_away(0)
	IF rsn = 1 THEN #tta = VARPTR msg_plane(0)
	GOSUB run_list
	#if NES
	' nes_boxatt supplies a matching bottom margin without a fourth row.
	#nav = 9170			' the third-floor box -- see nes_boxatt
	GOSUB nes_boxatt
	#endif
	' The reason is read during THIS beat, before anything else happens. It
	' used to be printed ahead of the pause and the pause is what makes it
	' readable, so the box has to be drawn first and the Kop taken away after.
	GOSUB pause_beat
	' NOW the cast goes. The beat above has drained whatever was sounding, so
	' the picture survives exactly as long as the sound it belongs to -- and
	' the GAME OVER beats below run on a cleared field, as they always did.
	GOSUB hide_all
	IF kops > 0 THEN kops = kops - 1
	GOSUB hud_kops
	IF kops = 0 THEN
		#if NES
		WAIT				' as above -- flush before the box
		#endif
		#tta = VARPTR msg_over(0)
		GOSUB run_list
		#if NES
		#nav = 9178			' GAME OVER begins at PPU row 14
		GOSUB nes_boxatt
		#endif
		GOSUB pause_beat
		GOSUB pause_beat
		' THE HIGH SCORE IS SETTLED HERE AND NOWHERE ELSE.
		'
		' One comparison at the end of a game, not a test beside every
		' award: the score only ever goes up, so the largest value it
		' reaches IS its value when the last Kop is gone. Checking it on
		' every capture would run the compare thousands of times to learn
		' the same thing, in the fixed area, which has no room for it.
		'
		' #hi survives until the console is switched off. There is no
		' storage on either cartridge to keep it longer.
		#if TI994A
		#endif
		GOSUB score_record
		#if TI994A
		#endif
		' 8-3-8 IS FORGOTTEN WHEN THE GAME ENDS. krk0 and kops0 are
		' globals, so a starting Krook or Kop count typed on the setup
		' screen otherwise applied to every game after it -- including one
		' started by somebody who never saw the screen and had no way to
		' know why they began on level 12 with two Kops. Zeroing them lets
		' new_game's own defaults take over; typing 8-3-8 again sets them
		' again, which is the only place they should ever come from.
		krk0 = 0
		kops0 = 0
		GOTO boot
	END IF
	GOSUB start_krook
	GOTO main

	' Silence every channel FIRST. SOUND latches, and the per-channel decay
	' counters are not ticked inside this loop -- a tone still sounding when
	' the pause starts would hang for its whole duration, which is the classic
	' CVBasic sticky-audio failure.
	' EVERY CHANNEL OFF, AND THE DECAY COUNTERS WITH THEM. The counters are
	' ticked by the main loop, so anything still sounding when the loop stops
	' -- for a capture, a death, the bonus count -- sustains for as long as
	' whatever replaced the loop takes. That is where the long beep over the
	' bonus tally came from: not the tally's own note, which turns itself off
	' after every unit, but a footstep or a hit that was still ringing when
	' Harry was caught.
snd_off:
	GOSUB music_stop
	' EVERY CHANNEL sfx_tick CAN WRITE, AND CHANNEL 3 IS ONE OF THEM. This
	' routine was written when the footstep was a pair of tones on channel 0
	' and it still named only 0, 1 and 2 after the footstep moved to the
	' NOISE channel. So a step ringing when Harry was caught was never turned
	' off: it hissed through the whole bonus tally and did not stop until the
	' next round's first footstep happened to reset it.
	'
	' Zeroing sot does NOT silence it. The counter only emits its note-off on
	' the pass it reaches zero, so setting it to zero by hand skips the very
	' write that would have stopped the sound.
	SOUND 0,0,0
	SOUND 1,0,0
	SOUND 2,0,0
	SOUND 3,0,0
	' AND EVERY COUNTER, INCLUDING THE ARPEGGIO'S. spz walks the prize's
	' three notes over thirteen passes and was the one counter this list
	' never learned about -- so a prize collected in the last moments of a
	' round survived the silence and played its remaining notes on the first
	' pass of the NEXT one, arriving as a ding over a level that had just
	' been drawn.
	sot = 0
	sht = 0
	spt = 0
	swt = 0
	spz = 0
	' The warble's phase, so a jump after a round break always starts on the
	' same note rather than on whichever one the last jump left behind.
	swf = 0
	' Which channel-1 effect is playing. Stale, it would step the NEXT round's
	' held tone down the hit's scale.
	shf = 0
	' AND THE EFFECTS THAT HAVE NOT HAPPENED YET. A set sf* flag is a sound
	' waiting for the next pass of the main loop -- and between a capture and
	' the next Krook the main loop does not run, so anything latched during
	' the round (a hit as Harry was caught, the bonus Kop the tally just
	' awarded) survived the silence and fired on the first pass of the NEW
	' round. Silencing the channels does not help: the flag plays a fresh
	' note afterwards, with a fresh decay counter, which is why it came out
	' as one long tone over the start of a level that had earned nothing.
	'
	' THIS HALF HAS ITS OWN ENTRY POINT, because clearing what is PENDING and
	' silencing what is SOUNDING are two different jobs and pause_beat wants
	' only the first: it clears the latches so nothing new starts, then drains
	' the sounds already in flight, and silences the channels afterwards.
	'
	' snd_pend is reached BOTH by GOSUB and by falling out of snd_off above.
	' That is ordinary control flow here, not a trick -- but a reachability
	' sweep that models only explicit jumps will report the fall-through half
	' as dead code, exactly as one did for tick_flash (CLAUDE.md 3A).
snd_pend:
	sfj = 0
	sfh = 0
	sfp = 0
	sfe = 0
	sfk = 0
	sfw = 0
	RETURN

	' A SOUND STILL PLAYING WHEN THE ROUND ENDS IS ALLOWED TO FINISH.
	'
	' This used to open with a bare `GOSUB snd_off`, which cut it dead. That
	' was not an accident: the decay counters are ticked by the MAIN LOOP, and
	' this pause REPLACES the main loop, so a tone left latched with nothing
	' ticking it hangs for the full ninety frames -- the sticky-audio failure
	' this game has already shipped twice. The answer is to DRAIN the counters
	' rather than to stop silencing.
	'
	' CLEAR THE PENDING LATCHES FIRST. sf* flags are sounds that have not
	' happened yet; left set, the drain below would START one and the pause
	' would end with a fresh note ringing into the next round.
	'
	' THEN TICK sfx_tick WHOLE, not some decay-only part of it. The five
	' counters do not all live in one place: sot, sht and spt are a block at
	' the tail, but spz (the prize arpeggio) and swt (the jump warble) tick up
	' among the code that starts sounds. Draining only the tail would finish a
	' footstep and still cut the arpeggio, which is the one effect with a
	' phrase worth saving. Calling the whole routine also leaves the write
	' order on CHANNEL 2 alone, which spz and spt share.
	'
	' EVERY THIRD FRAME, because the main loop runs about 2.5 frames per pass
	' and this loop waits one frame per turn. Ticking every frame would play
	' everything at two and a half times its tuned speed. Three frames a tick
	' is ~17% slow and gives 30 ticks against the longest effect's 20 passes.
	'
	' THE LOOP COUNTS TICKS, NOT FRAMES, which is what makes the pacing free.
	' Counting 91 frames and firing on every third needs a second counter, an
	' increment and a test -- 48 bytes, on a fixed area with 66 left. Counting
	' 31 TICKS of three WAITs each is the same 93 frames and the same three
	' frames per tick, with none of that. The duration changes by two frames.
	'
	' snd_off still runs at the END, as the backstop for anything the drain
	' did not finish.
pause_beat:
	GOSUB music_stop
	GOSUB snd_pend
	' TWICE AS LONG AS IT WAS, AND IN ONE PLACE. The reason box waits one beat
	' and GAME OVER two, so doubling the beat doubles both and keeps them in
	' proportion -- where adding a third and a fourth `GOSUB pause_beat` at the
	' call sites would have cost code to say the same thing worse.
	'
	' THE LOOP COUNT AND NOT THE WAITS. sfx_tick runs once per pass, so it
	' would tick half as often per frame if the three WAITs became six -- the
	' decay counters are in frames and every effect would ring twice as long.
	' Doubling the passes leaves that ratio alone.
	FOR pbi = 0 TO 61
		WAIT
		WAIT
		WAIT
		GOSUB sfx_tick
	NEXT pbi
	GOSUB snd_off
	RETURN

	' ======================================================================
	' SOUND
	' ======================================================================
	' Every effect gets an explicit note-off. SOUND latches -- with no
	' `SOUND ch,f,0` the last tone sustains for ever. And the second argument
	' is a 10-BIT DIVISOR, max 1023: SMALLER IS HIGHER, so a rising sweep is
	' written as a falling number and anything over 1023 is silently masked
	' to an unrelated pitch.
sfx_tick:
	' ONE FLAG WITH TWO VALUES, not two flags. 1 is the jump, 2 is the
	' biplane; they share the warbler, so sharing its trigger costs three
	' fewer statements -- and the fixed area was 14 bytes OVER when they were
	' written separately. Nothing else sets sfj, and if a jump and a plane
	' landed in one pass the last writer would win, which is academic: the
	' plane ends the round.
	IF sfj > 0 THEN
		swf = 0
		swt = 8
	' THE BIPLANE, which is TESTSOUNDS 5H with its tail trimmed off.
	'
	' 5H is the warble held low and long -- 235 Hz against 188, twelve half
	' cycles -- followed by 16 frames of 188 sitting there on its own. That
	' last step is the "extended beep" after the warble stops being a warble,
	' and it is the one part of the effect that is not doing any work: the
	' plane costs a KOP rather than nine seconds, and the round ends on the
	' spot, so there is nothing for a tail to decay over.
	'
	' IT RIDES THE JUMP'S WARBLE RATHER THAN BRINGING ITS OWN. The two share
	' their LOW note -- 5H's 596 and the jump's 595 are both 188 Hz, a quarter
	' of a hertz apart -- so the only thing that differs is the high note and
	' the length. One flag and one extra assignment buy the whole effect,
	' against sixty-odd bytes for a second warbler in a budget with eighty.
		IF sfj = 2 THEN
			swt = 12
			' BIT 1 OF swf CARRIES THE PITCH, so the biplane needs no
			' variable of its own. It had one, and ONE BYTE of new scalar
			' pushed an array past the end of NES RAM -- scalars allocate
			' below the arrays, so adding any moves them all up, and
			' checknesram.py failed the build. swf was already a 0/1 phase
			' toggle with six bits going spare.
			swf = 2
		END IF
		sfj = 0
	END IF
	' A HIT FALLS -- testsounds variant 5B. Five steps down, 666 -> 411 -> 294
	' -> 235 -> 188 Hz, fading 13 -> 10 as it goes.
	'
	' It was ONE held tone at divisor 900 (124 Hz), which said "something
	' happened" and nothing else. A fall is the mirror of the prize arpeggio's
	' rise, and that pairing is the point: the two events the player causes are
	' now a descent and an ascent, distinguishable with eyes shut.
	'
	' shf marks WHICH channel-1 effect is playing. sht is the shared note-off
	' timer for this channel and `sfe` uses it too, for a single held tone --
	' stepping the pitch off sht alone would drag that one down the scale with
	' this one.
	IF sfh = 1 THEN
		sfh = 0
		#if NES
		' THE OWNER BEFORE THE NOTE, ON THE NES. Its music player reads sht in
		' the vblank interrupt to know whether pulse 2 is the tune's or this
		' effect's (nes_mus_simple). A vblank between the note and `sht =`
		' would hand the channel back to the melody for that frame and
		' overwrite the note just written.
		sht = HITSND
		shf = 1
		SOUND 1,168,13
		#else
		SOUND 1,168,13
		sht = HITSND
		shf = 1
		#endif
	END IF
	' A PRIZE IS AN ARPEGGIO -- testsounds PICKUP C. C5, E5, G5, then a fade
	' on the top note: it RISES, which is what makes it read as a reward
	' rather than as an event, and it ARRIVES, because a major triad resolves
	' where an arbitrary rise just stops.
	'
	' It was two notes struck together on two channels and held. That needed
	' both channels for one sound, said nothing in particular, and had no
	' shape at all -- a chord is a texture, and this wants to be a phrase.
	'
	' NOT THE MEASURED ONE, ON PURPOSE. The 2600 tops its pickup out at
	' 2543 Hz, and a square wave there is a shriek; TIA's softer timbre
	' carries it and the SN76489's does not. This peaks at 784 Hz. Copying the
	' recording would have been faithful and unpleasant, and the player earns
	' this sound dozens of times a round.
	IF sfp = 1 THEN
		sfp = 0
		spz = 13
	END IF
	' ONE CHANNEL, WALKED THROUGH BY A COUNTDOWN. sfx_tick runs once a pass at
	' about 42 ms, so thirteen passes is the bench's 550 ms; the note and the
	' volume are chosen from the count rather than stored in a table, which
	' for six phases is smaller than the table would be.
	'
	' Divisors: C5 523 Hz = 214, E5 659 = 170, G5 784 = 143.
	#if NES
	' Prize uses pulse 1 beside jump on pulse 0; a hit/escape owns pulse 1.
	IF sht > 0 THEN spz = 0
	#else
	IF spt > 0 THEN spz = 0
	#endif
	IF spz > 0 THEN
		pzd = 143			' G5, the note it lands and fades on
		pzv = 12
		IF spz > 11 THEN pzd = 214	' C5
		IF spz > 9 THEN IF spz < 12 THEN pzd = 170	' E5
		IF spz < 7 THEN pzv = 10
		IF spz < 5 THEN pzv = 7
		IF spz < 3 THEN pzv = 4
		#if NES
		' iNES needs control/volume before the pitch write to start a note.
		SOUND 1,,pzv
		SOUND 1,pzd
		#else
		SOUND 2,pzd,pzv
		#endif
		spz = spz - 1
		#if NES
		IF spz = 0 THEN SOUND 1,0,0
		#else
		IF spz = 0 THEN SOUND 2,0,0
		#endif
	END IF
	IF sfe = 1 THEN
		sfe = 0
		#if NES
		' The owner before the note, as for the hit above -- and here it
		' matters more: this tone is written ONCE, so a note the melody
		' overwrote would stay wrong for all sixteen passes.
		sht = 16
		shf = 0
		SOUND 1,400,10
		#else
		SOUND 1,400,10
		sht = 16
		' a held tone, not the hit's fall -- see shf above
		shf = 0
		#endif
	END IF

	' the jump sweep: divisor falling = pitch rising
	' THE JUMP IS A WARBLE, NOT A SWEEP -- testsounds variant A, measured off
	' the 2600 at about 415 Hz alternating with 188 for roughly 280 ms.
	'
	' It used to be a rising sweep, 500 down to 120 in steps of 40. That was
	' invented rather than measured, and it had the wrong SHAPE: a sweep reads
	' as something departing, which is a fine idea and is not what the original
	' does. Eight ticks alternating is four cycles of warble, which is what the
	' recording shows.
	'
	' 270 is 415 Hz and 595 is 188 Hz (divisor = 3579545 / (32 * f), so a
	' SMALLER divisor is a HIGHER note -- the pair reads backwards from how it
	' is written).
	IF swt > 0 THEN
		swt = swt - 1
		' XOR RATHER THAN 1 - swf, which would wipe bit 1 -- the biplane
		' would warble at the jump's pitch from its second tick onward.
		swf = swf XOR 1
		#swp = 270
		' 476 is 235 Hz -- 5H's high note, a fifth below the jump's 415.
		' The LOW note is shared, so it is set once below for both.
		IF swf AND 2 THEN #swp = 476
		IF swf AND 1 THEN #swp = 595
		#if NES
		IF spt = 0 THEN SOUND 0,#swp,12
		IF spt = 0 THEN IF swt = 0 THEN SOUND 0,0,0
		#else
		SOUND 0,#swp,12
		IF swt = 0 THEN SOUND 0,0,0
		#endif
	END IF

	' THE LOW-TIME WARNING IS SILENT. There was a beep a second under ten, and
	' it was the wrong instrument for the job: the last ten seconds are the
	' busiest part of a round, so a repeating tone arrives exactly when the
	' player most needs to hear the hazards, and it fought the prize arpeggio
	' for channel 2 as well. The flash says the same thing and says it in the
	' place the player is already looking.

	' FOOTSTEPS ARE NOISE, AND ON THE NOISE CHANNEL -- testsounds variant A.
	'
	' They were two alternating TONES on channel 0, which is neither what the
	' original does nor a good use of a channel: the recording says a footstep
	' is a short burst of white noise, and channel 3 was sitting unused while
	' the footsteps and the jump sweep shared channel 0 and had to take turns.
	'
	' TESTSOUNDS RUN D: a SHORT tick at the measured RATE.
	'
	' The two dials are independent and both were tried at the bench. The
	' 2600 plays a 64 ms burst every 165 ms -- six a second -- and variant A
	' copies both. Ten a second was tried on the way here and reads as
	' hurrying rather than running. What D changes is not the cadence but the
	' TICK: two frames rather than four, and a notch louder to carry at half
	' the length. Same six a second, less of it.
	'
	' EIGHT A SECOND, AND THE ACCUMULATOR NOW CARRIES ITS REMAINDER.
	'
	' sfw counted pixels and the trigger did `sfw = 0`, THROWING AWAY whatever
	' was past the threshold. kspd is about four pixels a pass, so a threshold
	' of 17 did not fire at 17 -- it fired at the first multiple past it, about
	' 20, and every rate this was ever set to came out slower than the number
	' said: the "six a second" was 5.2 and the "ten" that read as hurrying was
	' really 8.7. Subtracting the threshold instead keeps the fraction, so the
	' rate is what it claims to be at any walking speed.
	'
	' MEASURED OFF THE COLECOVISION: 14 px, about 7.4 a second.
	'
	' It was 15 px and 6.9 a second, picked between an 8.0 that read as
	' slightly hurried and a 6.1 that read as trudging -- a judgement between
	' two other judgements, with nothing underneath it. The ColecoVision
	' recording settles it: footfalls land every 0.130 s across a twelve-second
	' continuous run, which is 7.7 a second, and that is the one finding in the
	' whole sound analysis the method resolves EXACTLY -- a rhythm rather than a
	' pitch, counted off the RMS track rather than inferred from a spectrum.
	' (colecosounds variant 1A; assets/sfx/sfxref-coleco.md has the working.)
	'
	' 104 px/s over 14 px is 7.43 a second. 13 px would give 8.00, and 7.7 sits
	' almost exactly between them -- so this is the nearer of the two, and it is
	' also the one that does not walk back into the 8.0 that was rejected by ear.
	'
	' WHY THE GAME KEEPS A DISTANCE AND THE BENCH KEEPS A CADENCE. The bench
	' plays a fixed eight frames between steps because it has no walking to tie
	' them to; the game accumulates PIXELS TRAVELLED, so the feet keep time with
	' the legs when he is slowed or stopped. Matching "7.4 a second" therefore
	' means matching it AT HIS WALKING SPEED, and assumes the ColecoVision's
	' crook walks at ours -- which the recording cannot confirm.
	'
	' The dial is this one constant and the subtraction below, which must stay
	' threshold + 1 or the carry is wrong.
	'
	' SOT = 2 IS THE SHORTEST TICK THERE IS, and 1 is SILENCE. The decay block
	' below runs LATER IN THE SAME sfx_tick, so a count of 1 is decremented to
	' zero on the pass that set it and the note-off fires before the sound has
	' lasted any time at all. 2 survives to the next pass, which is one pass of
	' sound -- about 42 ms against the bench's 33, as close as a per-pass timer
	' gets, and the reason the bench and the game cannot sound identical.
	'
	' Register 4 is white noise at the fastest rate.
	'
	' VOLUME 9, WHICH IS UNDER EVERYTHING ELSE ON PURPOSE. The hit, the prize
	' and the jump are 12 and 13, and they happen ONCE; footsteps play for the
	' whole round. At 13 they were level with the events they are supposed to
	' sit beneath, so the effects that carry information had nothing to stand
	' out from. The tone version was 7 for the same reason -- noise does read
	' quieter than a tone at the same number, which is why this is 9 and not
	' back to 7.
	IF sfw > 13 THEN
		sfw = sfw - 14
		' STILL SILENT DURING THE JUMP, but now that is a CHOICE rather than
		' a channel conflict -- he is off the ground, so there is nothing to
		' make a footstep with.
		IF swt = 0 THEN
			SOUND 3,4,9
			sot = 2
		END IF
	END IF

	' per-channel decay. Ticked after EVERY frame, including the ones inside
	' animation pauses, or a tone hangs.
	IF sot > 0 THEN
		sot = sot - 1
		IF sot = 0 THEN SOUND 3,0,0
	END IF
	IF sht > 0 THEN
		sht = sht - 1
		' THE HIT'S FALL, STEPPED OFF THE SHARED COUNTER. The bench holds its
		' five steps for 4, 4, 5, 6 and 8 frames -- 27 frames, about 450 ms.
		' HITSND is 20 PASSES and cannot change, because the hit freeze is
		' hfz = HITSND + 1 and the two end together; so the bench's
		' proportions are scaled onto 20 rather than its frame counts copied,
		' giving 3, 3, 4, 4, 6. The shape survives, the length is the game's.
		IF shf = 1 THEN
			#shp = 168
			shv = 13
			IF sht < 17 THEN #shp = 272
			IF sht < 14 THEN #shp = 380 : shv = 12
			IF sht < 10 THEN #shp = 476 : shv = 11
			IF sht < 6 THEN #shp = 596 : shv = 10
			SOUND 1,#shp,shv
		END IF
		IF sht = 0 THEN SOUND 1,0,0
	END IF
	GOSUB life_tick
	RETURN

	' A short reveille-style bugle call: G3 C4 E4 G4 E4 C4 G4.
	' Twenty sound ticks, reusing spt and the hit's recomputed pitch/volume scratch.
	' Called after other voices, during bonus ticks, and while the tally settles.
life_tick:
	IF sfk = 1 THEN
		sfk = 0
		spt = 21
	END IF
	IF spt = 0 THEN RETURN
	spt = spt - 1
	#shp = 286
	IF spt > 6 THEN #shp = 428
	IF spt > 8 THEN #shp = 340
	IF spt > 10 THEN #shp = 286
	IF spt > 14 THEN #shp = 340
	IF spt > 16 THEN #shp = 428
	IF spt > 18 THEN #shp = 571
	shv = 13
	IF spt = 0 THEN shv = 0
	#if NES
	' Pulse 0 takes priority over the jump; prizes/hits/tally keep pulse 1.
	SOUND 0,,shv
	SOUND 0,#shp
	#else
	SOUND 2,#shp,shv
	#endif
	RETURN

	' A catch must not erase a life awarded on the same gameplay pass.
life_finish:
	GOSUB life_tick
	IF spt = 0 THEN RETURN
	WAIT
	WAIT
	WAIT
	GOTO life_finish

	' EVERYTHING BELOW THIS LINE IS ASSEMBLED INTO BANK 1 ON THE TI -- the
	' cart's ONE data bank, so the cart is 32 KB (DESIGN.md section 57).
	'
	' It holds the code that runs once or rarely (setup, the title, the 838
	' page, the random level generator, the music hooks) and the two LZSS
	' streams, which lz_setup and lz_probe unpack into lzbuf in RAM. Every
	' table the game reads is read from RAM. Power-on selects the bank once
	' and nothing ever switches it: a missed BANK SELECT returns bytes from
	' the wrong page with no error at build or run time, so the safest
	' number of switches is one.
	'
	' It was two banks and a 64 KB cart until the tables were compressed.
	' A second bank would double the cart again (five pages round up to
	' eight): assets/bankfill.py fails a bank image over 8,192 bytes.
	#if TI994A
	BANK 1
	#endif
setup838:
	#if NES
	' The keypad version below is compiled unchanged on TI and Coleco.
	SCREEN DISABLE
	WAIT				' NES applies display disable on the next frame
	CLS
	GOSUB title_background
	PRINT AT 260,"KOPS 1-9"
	SCREEN ENABLE
	sk = 3
	sut = 9
	#sua = 8465
	ASM JSR nes_choose
	IF sk = 255 THEN RETURN
	kops0 = sk
	PRINT AT 324,"LEVEL 01-17"
	sk = 1
	sut = 17
	#sua = 8529
	ASM JSR nes_choose
	IF sk = 255 THEN RETURN
	krk0 = sk
	RETURN
	#else
	CLS
	' ONE PROMPT AT A TIME, NOTHING ELSE ON THE SCREEN, AND NO NUMBERS UNTIL
	' THEY ARE TYPED. There is no heading and no instructions: a page showing
	' exactly one question does not need to explain that one digit answers it,
	' and the second question does not exist until the first is answered.
	'
	' Showing the CURRENT values first was the obvious thing and it cost more
	' than it gave -- two draw routines, a "fire keeps what is shown" escape to
	' make the display mean something, and the defaults had to be applied here
	' as well as in new_game so the page had numbers to show at all. None of it
	' survives: every digit on screen is one the player just typed. Four
	' strings became two, a two-field loop became a straight line, and the page
	' got SMALLER while getting quieter.
	PRINT AT 164,"KOPS 1-9"
	' DEBOUNCE THE 8 THAT OPENED THIS PAGE. cont1.key still reports it on the
	' first pass in here, so the Kops field read it as the answer and the page
	' came up showing 8 before the player had touched anything -- typing 8-3-8
	' set the Kop count to 8 as a side effect of the cheat code. Waiting for the
	' key to be RELEASED is the whole fix, and the same wait sits before every
	' later digit so one held key cannot answer two questions.
	GOSUB su_rel
	IF sk = 255 THEN RETURN
	GOSUB su_key
	IF sk = 255 THEN RETURN
	' 0 is not a playable count, so it CLAMPS like the level does rather than
	' being ignored, which would look like a dropped keypress.
	kops0 = sk
	IF kops0 < 1 THEN kops0 = 1
	#sua = 6321			' row 5, col 17 -- one extra blank beside KOPS
	sud = 48 + kops0
	VPOKE #sua,sud
	GOSUB su_rel
	IF sk = 255 THEN RETURN
	PRINT AT 228,"LEVEL 01-17"
	' The TENS digit is echoed as it is typed, so the field is never half a
	' number with nothing on screen to say so. 6385 is row 7 column 17 -- the
	' same column as the Kop count above it, so the two values line up.
	GOSUB su_key
	IF sk = 255 THEN RETURN
	sud1 = sk
	#sua = 6385
	sud = 48 + sk
	VPOKE #sua,sud
	GOSUB su_rel
	IF sk = 255 THEN RETURN
	GOSUB su_key
	IF sk = 255 THEN RETURN
	' sud1 * 10 BY ADDITION. `*` compiles to a real TMS9900 MPY, which clobbers
	' r0 and makes the next read of the multiplied variable return the
	' product's high word (CLAUDE.md 3A). Doubling and adding is ten times with
	' none of that, and the largest value it can build is 99 -- inside a byte.
	krk0 = sud1 + sud1
	sud1 = krk0 + krk0
	sud1 = sud1 + sud1
	krk0 = krk0 + sud1
	krk0 = krk0 + sk
	IF krk0 < 1 THEN krk0 = 1
	IF krk0 > 17 THEN krk0 = 17
	' BOTH LEVEL DIGITS ARE REDRAWN, because the clamp may have changed the one
	' already on screen. The clamp is silent by design -- there is no error to
	' dismiss and nothing to retype -- so 80 typed for 08 has to be SEEN landing
	' on 17, or it reads as the page ignoring the second digit. The wait below
	' is what gives it time to be read.
	#sua = 6385
	sut = krk0
	sud = 48
su_tens:
	IF sut < 10 THEN GOTO su_ones
	sut = sut - 10
	sud = sud + 1
	GOTO su_tens
su_ones:
	VPOKE #sua,sud
	#sua = #sua + 1
	sud = 48 + sut
	VPOKE #sua,sud
	FOR sud = 0 TO 40
		WAIT
	NEXT sud
	RETURN

	' TYPING THE LAST DIGIT STARTS THE GAME -- there is no confirm step and no
	' way to back out. Someone who has typed a Kop count and a level has already
	' decided to play, and it means the page is left with KEYS ALONE: fire on
	' the TI is TAB, which Windows may treat as a focus change, and "do not make
	' FIRE the only way out" (CLAUDE.md 3A) applies here as much as on the
	' title. The clamp is what makes that safe -- no typed pair can be refused,
	' so there is no state to be stuck in.
su_rel:
	GOSUB su_poll
	IF sk = 255 THEN RETURN
	IF sk <> 15 THEN GOTO su_rel
	RETURN

su_key:
	GOSUB su_poll
	IF sk = 255 THEN RETURN
	IF sk > 9 THEN GOTO su_key
	RETURN
	#endif

	#if TI994A
su_poll:
	WAIT
	GOSUB ti_cancel_key
	sk = cont1.key
	IF tk THEN sk = 255
	RETURN
	#endif
	#if COLECOVISION
su_poll:
	WAIT
	sk = cont1.key
	IF sk = 10 THEN sk = 255
	IF sk = 11 THEN sk = 255
	RETURN
	#endif
	#if TI994A
ti_cancel_key:
	' Read the physical FCTN+8/9 combinations, not KSCAN ASCII codes.
	' CVBasic's first-key scan stops at FCTN; 11 is Enter and 15 is idle.
	tk = 0
	' Keep the interrupt keyboard scanner out of this short CRU transaction.
	ASM LIMI 0
	ASM LI R12,>0024
	ASM CLR R0
	ASM LDCR R0,3
	ASM SRC R12,7
	ASM LI R12,>0006
	ASM STCR R2,8
	ASM LI R1,>1000
	ASM CZC R1,R2
	ASM JNE ti_cancel_done
	' Column 1 row 3 is 9 (BACK); column 2 row 3 is 8 (REDO).
	ASM LI R12,>0024
	ASM LI R0,>0100
	ASM LDCR R0,3
	ASM SRC R12,7
	ASM LI R12,>0006
	ASM STCR R2,8
	ASM LI R1,>0800
	ASM CZC R1,R2
	ASM JEQ ti_cancel_pressed
	ASM LI R12,>0024
	ASM LI R0,>0200
	ASM LDCR R0,3
	ASM SRC R12,7
	ASM LI R12,>0006
	ASM STCR R2,8
	ASM CZC R1,R2
	ASM JNE ti_cancel_done
	ASM ti_cancel_pressed:
	ASM LI R0,>0100
	ASM MOVB R0,@cvb_TK
	ASM ti_cancel_done:
	ASM LIMI 2
	' The compiler caches tk in R0 across ASM. Refresh both value and flags.
	ASM MOVB @cvb_TK,R0
	IF tk THEN
		GOSUB snd_off
		kops0 = 0
		krk0 = 0
	END IF
	RETURN
	#endif
score_start:
	' Bit 0 marks this game's setup origin; bit 1 belongs to the high score.
	' Test before installing defaults: entering 838 counts even with 3 / 1.
	scmark = scmark AND 2
	IF kops0 > 0 THEN scmark = scmark OR 1
	IF kops0 = 0 THEN kops0 = 3	' one active Kop and two in reserve
	IF krk0 = 0 THEN krk0 = 1
	kops = kops0
	krk = krk0
	#score = 0			' in UNITS OF TEN, with a fixed trailing
					' zero -- the x300 bonus band alone can
					' pay 15,000 for one capture
	#nextk = 1000			' bonus Kop every 10,000 points
	RETURN

score_mark:
	' The digit writer leaves #psa on the trailing zero. The next cell is free.
	#psa = #psa + 1
	IF sud THEN
		sud = 60			' small asterisk in the unused less-than font slot
	ELSE
		sud = 32
	END IF
	VPOKE #psa,sud
	RETURN

	' THE TITLE SCREEN'S TWO NUMBERS -- last game and best so far.
	'
	' Row 0, which the card was moved two rows down to free. The labels are
	' part of the title display list (gentitle.py's TITLE); only the
	' digits are written here, because they are the only part that changes.
	'
	' The title list puts row 0 at the NES picture offset (+3 rows, the base
	' the walker uses), NOT the HUD's +2 -- so these are 8192+96+col and not
	' the 8264/8277 the in-game row uses.
title_score:
	#psv = #score
	#if NES
	#psa = 8296
	#else
	#psa = 6152
	#endif
	GOSUB scr_at
	sud = scmark AND 1
	GOSUB score_mark
	#psv = #hi
	#if NES
	#psa = 8311
	#else
	#psa = 6167
	#endif
	GOSUB scr_at
	sud = scmark AND 2
	GOSUB score_mark
	RETURN

score_record:
	' An ordinary game wins a tie against a setup-mode record.
	IF #score = #hi THEN
		IF scmark = 2 THEN scmark = 0
	END IF
	IF #score > #hi THEN
		#hi = #score
		scmark = scmark AND 1
		IF scmark THEN scmark = 3
	END IF
	RETURN

random_level:
	' Only new games / wins call reset_prizes. A death keeps this packed map.
	' End screens stay clear. Each aisle gets independent choices, with at
	' most nine individual hazards across its four bands (radios can be three).
	FOR lrp = 0 TO 15
		rhaz(lrp) = 0
	NEXT lrp
	FOR sk = 1 TO 6
		spare = 9
		lix = sk
		FOR sut = 0 TO 3
			lrc = RANDOM(8)
			IF sut = 3 THEN lrc = (lrc AND 3) + 8
			#loa = VARPTR random_hazards(0)
			#loa = #loa + lrc
			lby = PEEK(#loa)
			' A radio rack would obstruct the elevator; choose a plane there.
			IF sk = 3 THEN
				IF (lby AND 7) = 3 THEN lby = 4
			END IF
			plv2 = 0
			IF lby > 0 THEN plv2 = 1
			IF lby > 7 THEN plv2 = 2
			IF lby = 11 THEN plv2 = 3
			IF plv2 > spare THEN
				lby = 0
				plv2 = 0
			END IF
			spare = spare - plv2
			GOSUB random_set
			lix = lix + 8
		NEXT sut
	NEXT sk
	RETURN

random_set:
	lrp = lix / 2
	lrc = rhaz(lrp)
	IF (lix AND 1) = 0 THEN
		lrc = lrc AND 240
	ELSE
		lrc = lrc AND 15
		' Four doubles avoid the TI backend's plain-variable MPY hazard.
		lby = lby + lby
		lby = lby + lby
		lby = lby + lby
		lby = lby + lby
	END IF
	rhaz(lrp) = lrc OR lby
	RETURN

	' Shopping bands: empty, single types, paired carts/balls, triple radios.
	' Roof bands: empty, one cart, or two carts. Even length for TI word data.
random_hazards:
	DATA BYTE 0,1,2,3,4,9,10,11,0,1,9,9

	' ---------------------------------------------------------------- GAME MUSIC
	' CHASE (game_tune, genmusic.py) plays during a round on PLAY SIMPLE NO
	' DRUMS: TWO voices on channels 0 and 1 only. The TI effects split by
	' channel -- 0 the jump warble (swt), 1 hits and the escape (sht), 2
	' prizes/lives/tally, noise the footsteps -- so only jumps and hits
	' collide, and those DUCK the music: PLAY NONE freezes the player where
	' it is (it only clears music_mode; the song position is untouched), and
	' PLAY SIMPLE NO DRUMS resumes from the same note once they end. That is
	' the TI and ColecoVision; the NES does not duck at all (see its branch).
	'
	' The test runs BEFORE sfx_tick writes anything, and counts the pending
	' latches (sfj/sfh/sfe) as well as the running counters, so the player
	' has let go of the channel before the effect's first write -- otherwise
	' the next vblank would stomp that first frame.
	'
	' Called from the main loop only, never from pause_beat: the round-end
	' pause is effects-only (pause_beat stops the music on entry).
	'
	' ON THE TI IT LIVES IN THE BANK: the fixed area's UNOPTIMISED first
	' pass had 156 bytes left and this body did not fit.
music_duck:
	IF musen = 0 THEN RETURN	' M on the title turned music off
	#if NES
	' THE NES DOES NOT DUCK: IT ONLY STARTS THE TUNE. Its player keeps the
	' in-round tune off the effects' way instead (nes_mus_simple in
	' assets/nes_apu.asm, hooked in by assets/musicown.py): the bass is on the
	' triangle, which no effect uses in a round, the melody on pulse 2, and
	' pulse 1 belongs to the jump, the biplane and the bugle. While a hit, the
	' escape tone or the prize sounds (sht, spz) the melody lends pulse 2 to
	' it and the tune keeps time, so nothing pauses and the bass never drops.
	'
	' It used to stop the tune for every effect -- PLAY NONE, which FREEZES
	' the song where it is -- and every NES effect is on a pulse, so the
	' music stopped and started all through a round.
	'
	' NES RAM IS FULL TO THE BYTE, so the NES keeps no gms: its music state is
	' nai -- 0 playing, 2 not started. nai is NES scratch that is idle here:
	' the title's SELECT toggle uses it (and treats 2 like a held SELECT), and
	' the round-end message boxes use it only after the round's music is over
	' and before music_stop sets it back to 2.
	IF nai = 2 THEN nai = 0 : PLAY SIMPLE NO DRUMS : PLAY game_tune
	RETURN
	#else
	IF gms = 0 THEN
		gms = 1
		gmp = 0
		PLAY SIMPLE NO DRUMS
		PLAY game_tune
	END IF
	gmb = 0
	IF swt > 0 THEN gmb = 1
	IF sht > 0 THEN gmb = 1
	IF sfj > 0 THEN gmb = 1
	IF sfh > 0 THEN gmb = 1
	IF sfe > 0 THEN gmb = 1
	IF gmb = gmp THEN RETURN
	gmp = gmb
	IF gmb = 0 THEN PLAY SIMPLE NO DRUMS : RETURN
	PLAY NONE
	SOUND 0,,0
	SOUND 1,,0
	RETURN
	#endif

	' ---------------------------------------------------------------- MUSIC ON/OFF
	' M on the title toggles all music, title and in-game, the way 1 does on
	' Bust-A-Bobble's title. musen is the setting (see init_tables for why it
	' persists). The key is M on the TI, 0 on the ColecoVision keypad (* and #
	' cancel, 8 and 3 are 8-3-8) and SELECT on the NES (title_wait).
	' Row 19 col 10, under the credit (row 17 on these two, a row higher than
	' the NES -- CREDIT_ROW in gentitle.py) and a clear
	' row above FIRE TO START (21); both strings 11 characters so each
	' overwrites the other.
	#if TI994A
prt_musen:
	IF musen THEN PRINT AT 618,"M=MUSIC ON " ELSE PRINT AT 618,"M=MUSIC OFF"
	RETURN
	#endif
	#if NES
	' SELECT on the NES, so 16 characters, not 11: two columns further left
	' (col 8) to stay centred like the others, and still both the same length.
prt_musen:
	IF musen THEN PRINT AT 616 + 96,"SELECT=MUSIC ON " ELSE PRINT AT 616 + 96,"SELECT=MUSIC OFF"
	RETURN
	#endif
	#if COLECOVISION
prt_musen:
	IF musen THEN PRINT AT 618,"0=MUSIC ON " ELSE PRINT AT 618,"0=MUSIC OFF"
	RETURN
	#endif

mus_toggle:
	musen = 1 - musen
	GOSUB prt_musen
	' snd_off stops the tune and silences it.
	IF musen THEN GOSUB title_music_on ELSE GOSUB snd_off
	RETURN

	' ---------------------------------------------------------------- BOX_HIDE
	' A RESULT BOX IS TEXT, AND THE VDP ALWAYS DRAWS SPRITES OVER TEXT. The
	' end-of-round boxes (GOT HIM!, HE GOT AWAY, THE BIPLANE, TIME'S UP!) stand
	' on the third floor, rows 6-8 by columns 8-23 (DESIGN.md section 59) --
	' where anyone on that floor stands, and where a jump from the floor
	' below reaches -- so the cast was drawn straight across the words. The cast otherwise STAYS for the
	' beat (see the GOT HIM! tally), so only what touches the box goes.
	'
	' A FIGURE GOES WHOLE. Kelly is three sprites and Harry five; testing them
	' one by one would leave a hat, or a pair of legs, standing beside the box,
	' so each figure is tested over its whole height. Each obstacle is one
	' sprite and is tested on its own. Coordinates are the
	' ones draw_actors last wrote; a figure already hidden (Kelly in a shut
	' lift, Harry on another screen, an empty obstacle slot) is simply hidden
	' again. GAME OVER needs none of this: hide_all runs before it.
	'
	' NO NEW VARIABLES: it borrows draw_actors' scratch (dxx, dy, ds, di, dbn,
	' dk), which is idle while a box is up.
	'
	' THE NES RUNS nes_boxhide (assets/nes_chr.asm) instead: the same rule in
	' hand-written 6502, because this compiles to ~226 bytes there and the PRG
	' had 31 free (DESIGN.md section 58).
	#if NES
	#else
box_hide:
	' KELLY, 0-2: lines ky-9 .. ky+27 against the box's 48..71, so ky 21..80.
	' Tested on kby (= ky + 11, 32..91) because it cannot wrap: khy does, when
	' he jumps on the roof.
	dxx = klx
	dy = kby
	dbn = 60
	GOSUB box_ovl
	IF dk THEN
		FOR ds = 0 TO 2
			SPRITE ds,SPRHID,0,0,0
		NEXT ds
	END IF
	' HARRY, 4-7 and 27: lines hy-6 .. hy+32, so hy 16..77, and hy2 (= hy +
	' 16) 32..93.
	dxx = hx
	dy = hy2
	dbn = 62
	GOSUB box_ovl
	IF dk THEN
		FOR ds = 4 TO 7
			SPRITE ds,SPRHID,0,0,0
		NEXT ds
		SPRITE 27,SPRHID,0,0,0
	END IF
	' Obstacles 8-15, two to a floor, at draw_actors' own y: one sprite
	' each, lines y+1..y+16, so y 32..70.
	dbn = 39
	FOR ds = 8 TO 15
		di = ds - 8
		dxx = obx(di)
		dy = di / 2
		dy = flry(dy)
		dy = dy - 16
		dy = dy - obh(di)
		GOSUB box_ovl
		IF dk THEN SPRITE ds,SPRHID,0,0,0
	NEXT ds
	RETURN

	' dk = 1 if a figure at x dxx, whose tested y is 32 or more and under
	' 32 + dbn, touches the box: columns 64-191 are x 49..191 for a 16-pixel
	' sprite, and 32 is the first y whose lines (y+1..y+16) reach line 48.
	' Single comparisons only (CLAUDE.md 3A).
box_ovl:
	dk = 0
	IF dxx < 49 THEN RETURN
	IF dxx > 191 THEN RETURN
	IF dy < 32 THEN RETURN
	dy = dy - 32
	IF dy < dbn THEN dk = 1
	RETURN
	#endif

	' ---------------------------------------------------------------- TITLE
	' title_draw, title_input, title_wait and title_setup run only while the
	' title is up, so on the TI they live in the bank, out of the fixed area,
	' which they left to make room for the music player. run_list stays
	' fixed: the round-end message boxes use it too.
title_draw:
	#if NES
	SCREEN DISABLE
	ASM JSR nes_hats_hide
	' THE TITLE SITS ON DARK BLUE, AND THE BACKDROP IS THE ONLY WAY TO SAY SO.
	'
	' Palette index 0 is the UNIVERSAL backdrop -- every background palette's
	' entry 0 is the same colour, so it cannot be set per region the way the
	' sky and the store are. It was never written at all, which is why every
	' cell that maps to index 0 came out black, the title page included.
	'
	' Writing it here and putting it back in draw_screen costs two statements
	' and no art: the title is almost entirely index 0, so the backdrop IS its
	' background. draw_screen restores grey for buildings, pillars and the
	' scanner margins; black outlines now use palette index 2.
	PALETTE 0,1			' title backdrop
	PALETTE 9,1			' title paper in P2
	WAIT				' hide the clear and restore blue in the same vblank
	' AND EVERY BLOCK ON P2, because the font now has a PAPER.
	'
	' The title's text used to sit on index 0 and index 0 was this backdrop, so
	' it needed no attribute table at all and simply inherited whatever the
	' last game screen left. Now that paper is index 1, "FIRE TO START" would
	' take index 1 of each block it happens to cross -- the store's green under
	' one row, the sunset's orange under another.
	'
	' P2 is the palette that already fits: its index 1 is the same dark blue as
	' the backdrop, so the paper is invisible, and its index 3 is the yellow the
	' logo and the marquee lamps are drawn in. $AA is all four quadrants on P2.
	' draw_screen calls nes_attr and puts the game's own table back.
	#endif
	GOSUB hide_all
	CLS
	#if NES
	' AFTER THE CLS, WHICH CLEARS THE ATTRIBUTE TABLE TOO. Written before it,
	' this was wiped and the title came up with its text on the store's GREEN --
	' the paper index falling through to palette 0.
	GOSUB title_background
	#endif
	' The display list is in lzbuf on the TI (unpacked by lz_probe).
	#tta = VARPTR title_tbl(0)
	GOSUB run_list
	GOSUB title_score
	' NOTHING TO RESET BUT THE COUNTER. Every rotation of the four lamps is a
	' valid three-and-one, so a title reached after a game over simply carries
	' on from wherever the last chase stopped -- and `bphs` still names the
	' dark one, so the state is already consistent. Re-lighting all four here
	' would cost four DEFINEs to change nothing.
	bfr = BULBFR
	#if NES
	SCREEN ENABLE
	#endif
	RETURN


	' NO ALPHA LOCK CALIBRATION, AND THERE USED TO BE ONE.
	'
	' The premise was that ALPHA LOCK shares a line with the joystick's
	' VERTICAL axis, so a latched key reports a direction that is never
	' released -- fatal here, where down is the duck and up is the lift. The
	' guard sampled the axis for forty frames before listening and then
	' ignored any direction that had been held for essentially all of them.
	'
	' IT WAS REMOVED BECAUSE THE PREMISE DOES NOT HOLD UP.
	'
	'   * CLAUDE.md claimed every other game here dodged the problem by not
	'     reading up/down. EIGHT of them do read it -- Adventire, Astiroids,
	'     HardHatMack, Ms. Pac-Man, RallyX, Structris, UFO, Bust-A-Bobble --
	'     and not one has a calibration or has ever shown the fault.
	'   * It never fired on the machine this is developed on: the notice it
	'     prints when it detects a stuck axis has never appeared.
	'   * The original evidence was that the game "came up and would not
	'     start" -- and the first version BLOCKED until the axis cleared. That
	'     symptom is indistinguishable from the several input bugs since found
	'     and fixed for real: keys arriving at a screen that was not listening
	'     yet. The diagnosis was probably one of those.
	'
	' It also cost two bugs of its own: forty frames of a drawn but deaf title
	' screen, which swallowed the first digit of 8-3-8, and a wrong theory
	' about keyboard noise that led to a filter which ate real presses.
	'
	' If a stuck axis ever does appear it will be obvious -- the player will
	' duck or ride the lift without asking -- and the guard is in the history.

title_input:
	' THE PROMPT IS PRINTED HERE, NOT WITH THE REST OF THE TITLE, because
	' this is the moment the game starts listening -- and it is a whole
	' second after the title appears.
	'
	' title_draw runs early on purpose (DESIGN.md 0d-nonies) so the screen
	' arrives instead of filling in, but setup_rest, init_tables and the
	' ALPHA LOCK sample all run AFTER it. For about a second the title is up,
	' finished, and completely deaf. A player types 8-3-8 into that window and
	' the first digit lands in nothing -- then a following 3-8 completes the
	' code, because the 8 they typed second is still standing as state. That
	' is exactly how it was reported, twice, and it is not noise: it is the
	' screen lying about being ready.
	'
	' RallyX and Bust-A-Bobble never showed this because they draw their
	' titles when they are already listening. Keystone cannot -- the whole
	' point of the early draw is that it is early -- so the PROMPT waits
	' instead, and its arrival is the cue that the screen is awake.
	#if NES
	' START is the NES's own start button (A and B start too). Same 13
	' characters as the TMS prompt, so it sits in the same place.
	PRINT AT 681 + 96,"START TO PLAY"
	#else
	PRINT AT 681,"FIRE TO START"
	#endif
	#if TI994A
	GOSUB lz_report		' KK_LZ_SELFTEST=1 builds print it; else a RETURN
	#endif
	GOSUB prt_musen
	#if NES
	tkl = 0
	t838 = 0
	nai = 1
	#else
	tkl = 15
	#endif
title_wait:
	WAIT
	' THE MARQUEE CHASES WHILE THE TITLE WAITS.
	'
	' ONLY TWO CHARACTERS CHANGE PER STEP. At any moment exactly one of the
	' four lamps is blank; a step lights the one that was blank and blanks the
	' next one round. Redefining all four would be twice the work for the same
	' picture.
	'
	' IT IS BELOW THE INPUT READS, deliberately. This loop's history is input
	' bugs -- a screen that was drawn but not listening, a keypress eaten by a
	' stability filter -- so nothing that is merely decoration goes in front of
	' the polling. A dropped frame of animation is invisible; a dropped
	' keypress is what took three sessions to find.
	' `bphs` IS WHICH LAMP IS DARK, and a step is: light that one, move on,
	' darken the next. The character number is arithmetic rather than a
	' four-way branch -- DEFINE CHAR takes an expression, so the whole chase
	' is two calls and no `IF` ladder. The ladder version was eight DEFINE
	' CHARs across four branches and cost about three hundred bytes for the
	' same picture.
	'
	' TWO CALLS, NOT FIVE. Lighting all four and then darkening one is the
	' same result and reads more simply, but two separate DEFINEs can have a
	' vblank between them, so the sign would show ALL lamps lit for a frame
	' every step -- a flash rather than a chase. Only ever changing the two
	' lamps that actually change cannot do that.
	bfr = bfr - 1
	IF bfr = 0 THEN
		bfr = BULBFR
		bcode = CH_BULB0 + bphs
		#if NES
		' QUEUED, NOT BLANKED -- AND THIS IS WHAT MADE THE TITLE FLASH.
		'
		' nes_def turns rendering OFF and waits for a vblank the NMI
		' therefore never services, so the game's own WAIT then waits for
		' the one after: about two frames with the picture switched off.
		' Twice a marquee step, for ever, on the one screen the player
		' looks at longest. It reads as the whole title flashing, not as
		' the bulbs animating.
		'
		' nes_escd hands the NMI a copy descriptor instead. Nothing is
		' turned off and no frame is lost -- and both bulbs land in the
		' SAME vblank, which also settles the worry in the note above:
		' there is no longer a frame in which all four lamps are lit.
		#nsrc = VARPTR bulb_lit(0)
		nchr = bcode
		ncnt = 1
		ntab = 1
		#ncol = 0
		nink = 3
		GOSUB nes_escd
		#endif
		#if COLECOVISION
		DEFINE CHAR bcode,1,bulb_lit
		#endif
		#if TI994A
		tbon = 1
		GOSUB title_bulb
		#endif
		bphs = bphs + 1
		IF bphs > 3 THEN bphs = 0
		bcode = CH_BULB0 + bphs
		#if NES
		' A SECOND STAGING AREA, AND THIS IS THE WHOLE MARQUEE BUG.
		'
		' nes_escd does NOT copy anything. It builds the tile into the RAM
		' buffer `#nesb` and hands the NMI a five-byte descriptor holding a
		' POINTER to it; the copy happens at the next vblank. Both marquee
		' writes happen in the same pass, so with one buffer the darken call
		' overwrote the staged LIT bytes before the NMI had read either --
		' and then BOTH descriptors copied bulb_off.
		'
		' So every step darkened two lamps and lit none, and the sign walked
		' itself out: "it animates a little bit and goes out". Nothing fails,
		' because both writes are perfectly valid and land exactly where they
		' were addressed -- they just carry the same sixteen bytes.
		'
		' The lit call staged at nesb(0); this one stages sixteen bytes up.
		' nesb is 96 bytes for the escalator's six characters and the
		' escalator never runs on the title screen, so the room is free. The
		' pointer is put back immediately: esc_tick stages at offset 0 and
		' would otherwise write its six characters one tile off.
		#nesb = #nesb + 16
		#nsrc = VARPTR bulb_off(0)
		nchr = bcode
		ncnt = 1
		ntab = 1
		#ncol = 0
		nink = 3
		GOSUB nes_escd			' queued -- see the note above
		#nesb = #nesb - 16
		#endif
		#if COLECOVISION
		DEFINE CHAR bcode,1,bulb_off
		#endif
		#if TI994A
		tbon = 0
		GOSUB title_bulb
		#endif
	END IF
	' Edge-triggered: cont1.key returns the same value on every pass while a
	' key is held, so without this one press would be read as many.
	'
	' NO FRAME FILTER. There was one -- a key had to hold for three passes to
	' count -- added to defend against ALPHA LOCK noise that turned out not to
	' be the problem. It cost real presses instead: 8-3-8 needed a retry and
	' the FIRE button could be missed outright. The diagnosis was wrong and
	' the cure was worse than the disease.
	'
	' The reset below is RallyX's: anything that is not the next digit puts
	' the sequence back to 0, so 8,5,3,8 does not open the page. That is
	' proven code and it is not what was failing here.
	#if NES
	ASM JSR nes_title_code
	IF t838 = 4 THEN GOTO title_setup
	IF cont1.key = 11 THEN RETURN
	' SELECT toggles music (CVBasic reports NES SELECT as key 10, START as 11).
	' In play SELECT is the cancel key, so the press that quit a game is still
	' down when this screen starts listening -- which is why the edge state
	' starts at "held" (title_input sets nai = 1, and music_stop leaves 2,
	' which reads the same): a SELECT must be let go before it toggles.
	' The edge state lives in nai -- NES scratch, idle while the title waits
	' (see title_background, nes_choose and the round-end message boxes): NES
	' RAM is full to the byte.
	IF cont1.key = 10 THEN
		IF nai = 0 THEN nai = 1 : GOSUB mus_toggle
	ELSE
		nai = 0
	END IF
	' EITHER FIRE BUTTON STARTS, as either one jumps (read_input): A is
	' cont1.button2, B is cont1.button (tested below for every target).
	IF cont1.button2 THEN RETURN
	#endif
	#if COLECOVISION
	tk = cont1.key
	IF tk <> tkl THEN
		tkl = tk
		IF tk < 10 THEN
			tnx = 0
			IF tk = 8 THEN tnx = 1
			IF t838 = 1 THEN IF tk = 3 THEN tnx = 2
			IF t838 = 2 THEN IF tk = 8 THEN tnx = 3
			t838 = tnx
		END IF
		IF tk = 0 THEN GOSUB mus_toggle	' 0 on the keypad
	END IF
	IF t838 = 3 THEN GOTO title_setup
	#endif
	#if TI994A
	tk = cont1.key
	IF tk <> tkl THEN
		tkl = tk
		IF tk < 10 THEN
			tnx = 0
			IF tk = 8 THEN tnx = 1
			IF t838 = 1 THEN IF tk = 3 THEN tnx = 2
			IF t838 = 2 THEN IF tk = 8 THEN tnx = 3
			t838 = tnx
		END IF
		IF tk = 77 THEN GOSUB mus_toggle	' M
		IF tk = 109 THEN GOSUB mus_toggle	' m, if ALPHA LOCK is up
	END IF
	IF t838 = 3 THEN GOTO title_setup
	#endif
	IF cont1.button THEN RETURN
	GOTO title_wait

title_setup:
	t838 = 0
	GOSUB setup838
	IF sk <> 255 THEN RETURN
	kops0 = 0
	krk0 = 0
	GOSUB title_draw
	' setup838 was entered from title_wait, after title_input printed the
	' prompt. Redraw that prompt when setup is cancelled; boot is not involved
	' on this path, so relying on title_input would otherwise leave it absent.
	#if NES
	' The same prompt, key reset and music line title_input sets up before
	' falling into title_wait (prt_musen touches none of tkl/t838/nai, so the
	' order is immaterial) -- one copy, not two, on the byte-starved NES.
	GOTO title_input
	#else
	PRINT AT 681,"FIRE TO START"
	tkl = 15
	GOSUB prt_musen
	GOTO title_wait
	#endif

	' 8-3-8 IS EDGE-TRIGGERED AND ANY STRAY DIGIT RESETS IT (see title_wait).
	'
	' It used to read cont1.key raw every pass and test only for the digit it
	' wanted next. That worked -- but only because 8-3-8 ALTERNATES, so holding
	' 8 cannot advance past the first step. It is an accident of the sequence
	' rather than a design, and it had two costs: 8,5,3,9,8 opened this page as
	' readily as 8,3,8, and a key that READS as held for many frames got a free
	' walk through the state machine.
	'
	' That second one is not hypothetical on this machine. ALPHA LOCK shorts a
	' keyboard line -- and Classic99 defaults to invertcaps, so it reads DOWN
	' with the host's Caps Lock UP -- and this page was reached twice from
	' single keypresses while testing an unrelated change.
	'
	' The reset is the DEFAULT rather than a test for a particular wrong digit:
	' Bust-A-Bobble resets only on a stray 3 and still lets 8,5,3,8 through.
	' ------------------------------------------------------- 838 setup page
	' ======================================================================
	' A NEW GAME / A NEW KROOK
	' ======================================================================

	' ---------------------------------------------------------------- RUN ONCE
	' setup_font and init_tables run ONCE, at power-on, so on the TI they live
	' in the bank. They moved out of the fixed area to make room for the TI
	' music player (title music, ~1.2 KB of runtime): with it, the
	' UNOPTIMISED first assembly ran past >FFFF and xas99 rejected branches
	' before shortbranches.py could run (CLAUDE.md 3A, TI short-branch note).
	' On ColecoVision and NES this is ordinary code.
setup_font:
	' Flicker stays OFF. CVBasic's is all-or-nothing -- it rotates all 32
	' slots, so Kelly would strobe too, and he is the one thing the player
	' must never lose. He is sprite 0 instead: the VDP drops the
	' HIGHEST-numbered sprites on an over-full scanline, so slot 0 is the
	' one slot that can never disappear.
	SPRITE FLICKER OFF

	#if NES
	' No BORDER on this machine: the area outside the picture is the backdrop,
	' palette entry 0, which title_draw and draw_screen already set.
	#else
	' DARK BLUE, NOT BLACK. The TMS border is the strip outside the 256x192
	' picture, and on a real set it is a good part of what the player sees --
	' left at the default black it made a hard frame around the shop. Dark blue
	' is the sky's own colour and the paper every piece of text sits on, so the
	' picture runs out to the edge of the tube instead of stopping at it.
	BORDER 4
	#endif

	#if NES
	' THE NES'S TWO STRUCTURAL DIFFERENCES, SETTLED ONCE, HERE.
	'
	' 1. WHERE THE PATTERNS LIVE. In 8x16 sprite mode the sprite pattern table
	'    is chosen by bit 0 of each OAM tile byte and the PPUCTRL bit is
	'    ignored -- and every pattern number in this game is a multiple of
	'    four, so that bit is always 0 and the sprites are nailed to $0000.
	'    nes_bgbank therefore moves the BACKGROUND to $1000 rather than trying
	'    to move the sprites, which also lands the background patterns at
	'    address 4096, exactly where the TMS bitmap mode's third screen third
	'    had them -- so the radar's pattern writes need a stride and nothing
	'    else.
	'
	' 2. COLOUR DOES NOT MAP AND IS NOT PRETENDED TO. The NES colours in 16x16
	'    attribute blocks; this game colours per character, two colours a
	'    cell. So the store is drawn in ONE ink and the actors get four
	'    palettes, picked by the low two bits of the colour argument the
	'    SPRITE statements already pass -- 1 (black) -> dark grey, 4/8 (blue)
	'    -> blue, 14 (grey) -> grey, 11/15 (skin, white) -> white. Nothing in
	'    the game source has to know.
	ASM JSR nes_bgbank
	ASM JSR nes_apuon

	' Grey is shared index 0 during gameplay. Other indices are per region.
	' gennescolor.py assigns P3 only to counter quadrants, retaining green
	' wall and gold floor colours. Fixtures with black outlines use P0.
	PALETTE 1,26			' P0: green, black, gold
	PALETTE 2,15			' black escalators and fixture outlines
	PALETTE 3,40
	PALETTE 5,1			' P1 HUD/upper skyline: blue, pink, gold
	PALETTE 6,36
	PALETTE 7,40
	PALETTE 9,38			' P2 lower skyline: orange, black, gold
	PALETTE 10,1			' skyline index 2: navy; the skyline boxes are gone (DESIGN 59)
	PALETTE 11,40
	PALETTE 13,26			' P3 counters: green, blue, gold
	PALETTE 14,1			' same navy in counter quadrants
	PALETTE 15,40

	' AND FOUR FOR THE ACTORS, which DO get one each because a sprite carries
	' its own palette number. nes_spal maps the TMS colour every SPRITE
	' statement already passes onto these four.
	PALETTE 17,18			' 0 -- blue   Kelly's trousers
	PALETTE 21,15			' 1 -- black  hats, Harry's stripes, the Kop's dot.
					' FIFTEEN, NOT ZERO: on this palette $0F is
					' black and $00 is a dark GREY, so every hat
					' and every stripe was coming out grey.
	PALETTE 22,23			' black sprite palette, index 2: brown suitcase outline
	PALETTE 25,39			' 2 -- skin   faces and the biplane
	PALETTE 26,16			' 2 colour 2 -- GREY, the lift car on the radar
	' AND THE BALL IS RED, which it already is on the TI: C_BALL is TMS 8,
	' medium red. nes_spal sends that to sprite palette 2, and palette 2's
	' colour ONE is the skin tone -- so on this machine the ball came out the
	' same pale orange as a face.
	'
	' A sprite here is ONE bitplane, so its pixels are whichever index the
	' upload writes and the OAM byte only chooses the palette. The lift car on
	' the radar already solved this: it is uploaded with `nink = 2` and reads
	' palette 2's second entry. The ball does the same with the THIRD, which
	' nothing else uses.
	PALETTE 27,22			' 2 colour 3 -- RED, the bouncing balls
	PALETTE 29,48			' 3 -- white  Harry, the carts, the lift car
	PALETTE 30,15			' 3 colour 2 -- BLACK, Harry's stripes (merged sprite)

	#endif
	#if TI994A
	#else
	nespw = 2			' NES/Coleco start on a 2-frame pass
	#endif

	' THE FONTS COME FROM lzbuf ON THE TI: lz_setup unpacked the setup
	' tables there at power-on, before this runs (DESIGN.md section 55).
	' If that ever goes wrong it goes wrong loudly -- the title's text is
	' garbage, immediately and unmistakably.

	#if NES
	' THE FONT IS SENT WITH A COLOUR TABLE SO ITS PAPER IS NOT THE BACKDROP.
	'
	' With `#ncol = 0` the uploader puts ink `nink` on index 0 -- the UNIVERSAL
	' backdrop, black in the game -- so every character of text sat in its own
	' black box. The score line was a black strip across the top of a blue sky.
	'
	' Index 0 cannot be set per region (it is one colour for the whole screen),
	' so the only way to give text a ground is to put its PAPER on another
	' index, and paper is written into the second bitplane when the character
	' is uploaded. Hence a table: $B4 is light yellow on dark blue, which
	' nes_inkmap sends to index 3 and index 1.
	'
	' ONE FONT, NOT TWO. The first attempt at this made a SECOND copy of the
	' font at codes 197.. so the HUD could differ from the message boxes, and
	' that was both unnecessary and impossible: in game the HUD and the boxes
	' are the same text and want the same treatment, and 197..207 is only
	' ELEVEN free codes -- 208 up is the radar canvas (genart's SCAN_FIRST),
	' which scan_wipe rewrites as raw pattern memory every frame. The 59-char
	' copy appeared to upload and was scribbled over from its twelfth character
	' on. See checkpat.py, which now knows the canvas owns those codes.
	'
	' What index 1 IS comes from the attribute table, per region: the HUD row
	' is on P1 (dark blue, below) and the store is on P0.
	#nsrc = VARPTR font_bits(0)
	nchr = 32
	ncnt = 59
	ntab = 1
	' THE FONT'S COLOUR, $B4 on every row of all 59 characters: light yellow
	' on dark blue, ink index 3 on paper index 1, and which colours those are
	' is then the attribute table's business, per region. It used to be a
	' 472-byte table of that one value (nes_fcol), kept because "ROM is not
	' the scarce budget" -- on the NES it is. A #ncol under $100 is the
	' colour byte itself (assets/nes_chr.asm, nes_chrinkrow).
	#ncol = $B4
	nink = 3
	GOSUB nes_def
	#else
	DEFINE CHAR 32,59,font_bits
	#endif
	' Without this the font keeps whatever CVBasic left in the colour table --
	' white on transparent -- which over a green store made the HUD unreadable.
	'
	' THIS WAS A VPOKE LOOP AND IT WAS THE SLOWEST THING IN THE BOOT: 1,416
	' writes of one constant, paced by 24 WAITs, which is what made the title
	' fill in visibly instead of appearing. DEFINE COLOR does the same job in a
	' single call with interrupts off, and it writes all three screen thirds
	' itself -- define_color always takes the LDIRVM3 triple-copy path, which is
	' also why esc_deck_col and floor0_colour below CANNOT use it: they patch
	' one third each.
	'
	' The table is 472 identical bytes (genfont.py emits it beside the glyphs).
	' It reads as waste and is not: it lives in the data bank, which had 860
	' bytes spare, while the loop it replaced cost time in the one place the
	' player is made to wait.
	#if NES
	' no colour table on this machine -- see nes_setup
	#else
	DEFINE COLOR 32,59,font_col
	#endif

	' AND THE TITLE'S DISPLAY FACE, WHICH IS HERE FOR THE SAME REASON THE
	' FONT IS. Forty characters -- ten letters, four cells each -- drawn at
	' 16x16 so the game's name reads as a name rather than as a line of body
	' text. It is 640 bytes of pattern and colour and bank 1 had 370 free, so
	' it could not go there; it did not need to, because it is read ONCE, by
	' these two statements, and never again.
	'
	' On the TI it is in lzbuf with the other setup tables.
	' IN TWO PIECES, AND THE SPLIT IS NOT TIDINESS. The character table has
	' 0..31, 91..95 and 182..207 free -- sixty-three codes, but the longest
	' run is thirty-two and the face needs forty. Loading it as one block at
	' 182 ran it into the RADAR CANVAS at 208, and S and T came out as the
	' scanner's green diagonals on a screen with no radar on it.
	'
	' The arguments come from titleface.FREE_RUNS; gentitle.py prints them
	' into the top of titlefont.bas and checkchars.py verifies them.
	#if NES
	#nsrc = VARPTR tfont_pat0(0)
	nchr = 0
	ncnt = 32
	ntab = 1
	#ncol = 0
	nink = 3
	GOSUB nes_def
	#else
	DEFINE CHAR 0,32,tfont_pat0
	#endif
	#if NES
	' no colour table on this machine -- see nes_setup
	#else
	DEFINE COLOR 0,32,tfont_col0
	#endif
	#if NES
	#nsrc = VARPTR tfont_pat1(0)
	nchr = 185
	ncnt = 12
	ntab = 1
	#ncol = 0
	nink = 3
	GOSUB nes_def
	#else
	DEFINE CHAR 185,12,tfont_pat1
	#endif
	#if NES
	' no colour table on this machine -- see nes_setup
	#else
	DEFINE COLOR 185,12,tfont_col1
	#endif
	' French title lowercase is included in the shared font's unused punctuation.

	' Radar colours are expanded in the setup bank, before later overrides.
	#if NES
	' NES attributes are initialized by nes_setup.
	#else
	DEFINE COLOR 208,48,scan_cols
	#endif

	' AND BACK TO BANK 1 FOR THE REST OF THE PROGRAM. Everything below this
	' line -- setup_rest's DEFINEs, the template blits, every table read in
	' the main loop -- comes out of bank 1, and nothing switches away from it
	' again.
	RETURN

	' EVERYTHING THE TITLE DOES NOT NEED -- and it still runs BEFORE the
	' title, because a title that is up and not listening is worse than one
	' that is a second late. Kept separate from setup_font because `boot`
	' re-enters below it: a game over redraws the title without rebuilding a
	' store that is already defined.

init_tables:
	' MUSIC ON by default. Set here, once at power-on, and never again --
	' boot re-enters BELOW init_tables after a game over, so M's choice
	' holds from game to game until the machine is switched off.
	musen = 1
	' Floor surface y, by level. An actor standing here has its FEET at this
	' pixel, and every 16 px sprite sits at y = flry - 16 - height.
	flry(0) = 160			' floor 1, slab on row 20
	flry(1) = 120			' floor 2, row 15
	flry(2) = 80			' floor 3, row 10
	flry(3) = 40			' roof,    row 5
	#if NES
	' AND THE SPRITES FOLLOW THE PICTURE DOWN. The NES name table is 32x30
	' where the TMS one is 32x24, and its top and bottom eight scan lines are
	' under the bezel on any real set, so this port draws the store THREE ROWS
	' lower (see the overscan note on the SCREEN destination). A sprite's y is
	' a SCREEN coordinate and knows nothing about that, so leaving these alone
	' left every actor twenty-four pixels above the floor he was standing on.
	'
	' IT IS ONE PLACE BECAUSE flry IS ONE PLACE. Kelly, Harry and all eight
	' obstacles derive their y from this table -- `ky = flry(klv)` and the like
	' -- so the whole cast moves with the store from four lines. The radar's
	' marker is the only sprite that does not, and it is adjusted beside its
	' own literal in scan_mark.
	'
	' The TI values above are left byte-for-byte: checkball.py, checkjump.py
	' and checkride.py all read them, and they model the TI screen.
	flry(0) = flry(0) + 24
	flry(1) = flry(1) + 24
	flry(2) = flry(2) + 24
	flry(3) = flry(3) + 24
	#endif

	' Band destination offsets, name-table relative. Three of the four are
	' over 255, so they live in #vars -- as a CONST each would truncate to
	' its low byte and every band would blit over the top one.
	#bdst(0) = 512			' row 16
	#bdst(1) = 352			' row 11
	#bdst(2) = 192			' row 6
	#bdst(3) = 32			' row 1

	' Template source offsets. A LOOKUP, not `tpl * 160`: reading a 16-bit
	' var straight after a multiply returns the product's high word.
	' Build all fifteen word offsets once, using the arc-copy scratch.
	#jaa = 0
	FOR ji = 0 TO 14
		#tsrc(ji) = #jaa
		#jaa = #jaa + 160
	NEXT ji

	lv8(0) = 0
	lv8(1) = 8
	lv8(2) = 16
	lv8(3) = 24

	msk(0) = 1
	msk(1) = 2
	msk(2) = 4
	msk(3) = 8
	msk(4) = 16
	msk(5) = 32
	msk(6) = 64
	msk(7) = 128
	#if TI994A
	#else
	#jat = VARPTR jarc_tbl(0)
	FOR ji = 0 TO 29
		#jaa = #jat + ji
		jarc(ji) = PEEK(#jaa)
	NEXT ji
	#endif

	' THE JUMP ARC IS A TABLE, not integration. That makes the 14 px apex a
	' property of the data rather than of a fixed-point velocity that has to
	' be tuned, and it keeps every comparison in the jump 8-bit and unsigned.
	' DESIGN.md 5a depends on the apex being exactly 14.
	'
	' THIRTY FRAMES WITH NINE OF THEM AT THE APEX. The first version was 24
	' frames that touched 14 for only four, which made every jump a timing
	' test rather than a decision -- you had to leave the ground on exactly
	' the right frame or clip the thing you were jumping. Widening the
	' plateau rather than raising the apex keeps the ball arithmetic in
	' DESIGN.md 5a intact (the apex is what that depends on) while making the
	' window forgiving: the player still has to CHOOSE to jump, but no longer
	' has to be frame-perfect about it.
	' THE ARC IS A TABLE, not thirty assignments -- each of those compiled to
	' several bytes of code, and the fixed area is the binding budget.

	#stix = VARPTR stor_ix(0)
	#stlv = VARPTR stor_lvl(0)
	#stco = VARPTR stor_co(0)
	#stes = VARPTR stor_esc(0)
	#stpl = VARPTR stor_pil(0)
	' THE TEMPLATES, ADDRESSABLE. Everywhere else stor_tpl is handed to
	' SCREEN as a label and never read by hand, so its address was never
	' taken. On the NES the fixture-erase routines have to ask the template
	' what a cell holds instead of asking the PPU, which means PEEKing it.
	#if NES
	#sttp = VARPTR stor_tpl(0)
	#nesb = VARPTR nesb(0)
	#endif
	#stac = VARPTR stor_arc(0)
	#stcp = VARPTR esc_cap(0)
	RETURN

	' THE FONT'S COLOUR TABLE WAS 472 BYTES OF ONE REPEATED VALUE, which is a
	' fifth of what the fixed area had left. DEFINE COLOR copies such a table
	' out of ROM into all three screen thirds; writing the constant straight
	' into the colour table does the same job for the price of a loop, and
	' the loop runs once, at boot.
	'
	' The colour table is at >2000 and the VDP mirrors it once per screen
	' third, >800 apart. Both numbers were read out of the GENERATED assembly
	' -- define_color's `ai r0,>2000` and LDIRVM3's `ai r0,>0800` -- rather
	' than assumed, because a wrong base here would paint over the pattern
	' table and the failure would look like corrupt artwork.
	'
	' Paced: a few hundred VDP writes in one frame are silently dropped.
	' THE SCANNER'S COLOURS ARE THREE BLOCKS REPEATED SIXTEEN TIMES EACH, so
	' the table shipped 384 bytes to say 24 bytes' worth. Same trick as the
	' font: write the colour table directly. >2000 is the colour table's base
	' and >800 the stride between screen thirds -- the same layout DEFINE COLOR
	' walks for us in setup_font, which this cannot use because it is cheaper to
	' expand 24 bytes here than to ship 384 in the bank.
	' NOTHING IS UNDER THE GROUND FLOOR, SO NOTHING SHOULD BE GREEN THERE.
	' A floor bar is five pixels of yellow over three of the green air
	' belonging to the floor BELOW it (see SLAB), which is right for three of
	' the four bars and wrong for the last one: below floor 0 there is no
	' floor, only the scanner, and the green read as a strip of shop with
	' nothing in it.
	'
	' NO NEW CHARACTER IS NEEDED, BECAUSE THE COLOUR TABLE HAS THREE COPIES
	' -- one per eight screen rows -- and the bands land such that each bar
	' sits in a different third:
	'
	'     band 0 roof   rows  1-5    bar row  5   third 0
	'     band 1        rows  6-10   bar row 10   third 1
	'     band 2        rows 11-15   bar row 15   third 1
	'     band 3 GROUND rows 16-20   bar row 20   third 2
	'
	' so recolouring SLAB in third 2 alone reaches the ground floor's bar and
	' nothing else. The same third also holds the scanner, but the scanner
	' does not use these characters. This is the same mechanism that once hid
	' a bug for months (CLAUDE.md 3A, the blanked-in-one-third note) used
	' deliberately for once.
	'
	' Only the three bottom lines change, and only their BACKGROUND: SLAB has
	' no ink there and SLABE's brick keeps its grey.

	INCLUDE "font.bas"
	INCLUDE "titlefont.bas"
	' AND THE TITLE'S DISPLAY LIST, walked by title_draw at boot and on a
	' return to the title. (The TI's copy is in lzbuf.) Its message boxes
	' are the same format and live in title.bas, below.
	' scan_cols is the TMS radar's colour table; its one reader, the DEFINE
	' COLOR in the non-NES setup path, does not exist on the NES, so neither
	' does the table (384 bytes the NES PRG could not spare).
	#if NES
	INCLUDE "nescolor.bas"
	#else
	INCLUDE "scancol.bas"
	#endif
	INCLUDE "titledl.bas"
	' THE TITLE TUNE, TI only -- the other targets have no title music, and an
	' INCLUDE inside a false #if is never opened. Read under the ISR while the
	' title is up, which is safe from a bank the program switches away from;
	' see title_music_on. Even length, asserted by genmusic.py.
	INCLUDE "titlemusic.bas"
	INCLUDE "title.bas"
	INCLUDE "art.bas"
	INCLUDE "store.bas"
	' THE TI'S PLAY TABLES, compressed, and the decoder that unpacks them into
	' RAM at power-on (DESIGN.md section 53). Their ROM copies are gone from
	' this build: genlzss.py takes them out of the TI's view and points each
	' table's symbol into lzbuf, so every reader follows them to RAM.
	#if TI994A
	INCLUDE "lzss_play.bas"
	#endif
	' ---------------------------------------------------------------- LZSS (TI)
	' THE DECODER for assets/lzss.py's format: a flag byte governs eight items,
	' least significant bit first; 1 = a literal byte, 0 = a two-byte match,
	' big-endian (offset << 6 | length - 3), offset 1..1023 back into the
	' output. #lzs = the compressed stream, #lzd = the RAM destination, #lzn =
	' the output length (it stops there, so a stream's padding is never read).
	' R1-R9 only: R10 is CVBasic's stack pointer and R11 its return link.
	' It lives in BANK 1 with its stream, which must be selected (power-on
	' selects it before calling lz_probe), and needs no fixed-area room.
	#if TI994A
lz_unpack:
	ASM MOV @cvb__LZS,R1
	ASM MOV @cvb__LZD,R2
	ASM MOV R2,R4
	ASM A @cvb__LZN,R4
	ASM lz_blk:
	ASM C R2,R4
	ASM JHE lz_done
	ASM MOVB *R1+,R5
	ASM SRL R5,8
	ASM LI R6,8
	ASM lz_item:
	ASM C R2,R4
	ASM JHE lz_done
	ASM SRL R5,1
	ASM JNC lz_match
	ASM MOVB *R1+,*R2+
	ASM JMP lz_next
	ASM lz_match:
	ASM MOVB *R1+,R7
	ASM MOVB *R1+,R8
	ASM SRL R8,8
	ASM ANDI R7,>FF00
	ASM SOC R8,R7
	ASM MOV R7,R8
	ASM ANDI R8,>003F
	ASM AI R8,3
	ASM SRL R7,6
	ASM MOV R2,R9
	ASM S R7,R9
	ASM lz_copy:
	ASM MOVB *R9+,*R2+
	ASM DEC R8
	ASM JNE lz_copy
	ASM lz_next:
	ASM DEC R6
	ASM JNE lz_item
	ASM JMP lz_blk
	ASM lz_done:
	RETURN

	' lz_setup, lz_probe and lz_report are generated into lzss_play.bas.
	#endif


