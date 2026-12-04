"""Hook the mid-frame sky palette split into the generated NES assembly.

build-nes.sh runs this on src/keystone_nes.asm after the other runtime
patches: it hooks the NMI handler and the title/game entry points, drops
runtime helpers nothing calls (the ROM is full) and appends assets/nes_sky.asm.
Usage: nes_skysplit.py IN.asm OUT.asm (the two may be the same file).
See nes_sky.asm for how the split works.
"""
from pathlib import Path
import os
import sys


def white_text(shim):
    """Alternate build (KK_WHITETEXT=1, build-nes-whitetext.sh): the HUD text is
    WHITE, not gold. P1 colour 3 is also the sky windows' gold, so it is white
    only above the sky: the first split sets it back to gold at line 32 and the
    last one makes it white again for the next frame's HUD. Three palette writes
    per sequence instead of two cost 6 cycles, taken from the delay, and the hit
    is triggered a little earlier to keep the sequence inside the blanking."""
    def once(old, new):
        nonlocal shim
        if shim.count(old) != 1:
            raise ValueError('nes_sky.asm changed; cannot make the white-text variant')
        shim = shim.replace(old, new, 1)
    once("\tLDA #$1A\n\tSTA PPUDATA\n\tLDA #$00\n\tSTA PPUADDR\n\tLDA #$80\n\tSTA PPUADDR\n\tLDA #107",
         "\tLDA #$1A\n\tSTA PPUDATA\n\tLDA #$28\n\tSTA PPUDATA\n\tLDA #$00\n\tSTA PPUADDR\n\tLDA #$80\n\tSTA PPUADDR\n\tLDA #106")
    once("\tLDA #$11\t\t; base colour 2 = medium blue (top of the rainbow)\n\tSTA PPUDATA\n",
         "\tLDA #$11\t\t; base colour 2 = medium blue (top of the rainbow)\n\tSTA PPUDATA\n\tLDA #$30\t\t; colour 3 = WHITE for the HUD text\n\tSTA PPUDATA\n")
    once("\tLDA #204\t\t;", "\tLDA #192\t\t;")
    return shim


def bisect_variants(shim):
    """Hardware bisect switches (build-nes-series.sh); none set = the normal shim.
    KK_TRIGGERONLY  hit wait + OAM rotation only: no $2006/$2007 write at all
    KK_LATE         trigger sprite at x=240 (hit near dot 241)
    KK_RENDEROFF    PPUMASK off around each palette sequence"""
    if os.environ.get('KK_TRIGGERONLY'):
        shim = shim.replace('nes_sky_hit:\n', 'nes_sky_hit:\n\tRTS\n', 1)
    if os.environ.get('KK_LATE') or os.environ.get('KK_RENDEROFF'):
        if shim.count('\tLDA #204\t\t;') != 1:
            raise ValueError('nes_sky.asm changed; cannot build the bisect variant')
        shim = shim.replace('\tLDA #204\t\t;', '\tLDA #240\t\t;', 1)
    if os.environ.get('KK_RENDEROFF'):
        shim = shim.replace('\tSTX PPUADDR\t', '\tLDA #0\n\tSTA PPUMASK\n\tSTX PPUADDR\t')
        for lo in ('$80', '$A0', '$C0'):
            shim = shim.replace('\tLDA #%s\n\tSTA PPUADDR\n' % lo,
                                '\tLDA #%s\n\tSTA PPUADDR\n\tLDA ppu_mask\n\tSTA PPUMASK\n' % lo)
    return shim


def trim_helpers(source):
    """Drop runtime helpers nothing calls (each name occurs once, in its own
    definition) -- the ROM is full. Also run alone (--trim-only) by builds that
    skip the sky split but need the room."""
    for first, stop in (('_abs16:\n', '_neg16:\n'), ('_sgn16:\n', '_peek8:\n'),
                        ('_mul16:\n', '\t; 16-bit signed modulo.\n_mod16s:\n'),
                        ('print_number:\n', 'print_char:\n'),  # the game prints digits itself
                        ('print_char:\n', 'mode_0:\n'),
                        ('LDIRVM4:\n', 'LDIRVM:\n')):       # LDIRVM2 is only LDIRVM4's
        a = source.index(first)
        b = source.index(stop, a)
        source = source[:a] + source[b:]
    # spr_hbod4 (128 bytes): the NES restores Harry's running bodies from spr_harry
    # (merged with their stripes) and nothing else reads it.
    marker = 'cvb_SPR_HBOD4:\n'
    if source.count(marker) == 1 and 'cvb_SPR_HBOD4' not in source.replace(marker, ''):
        a = source.index(marker)
        end, rows = a + len(marker), 0
        while rows < 16:
            nl = source.index('\n', end)
            if source[end:nl].lstrip().startswith('DB '):
                rows += 1
            end = nl + 1
        source = source[:a] + source[end:]
    return source


def patch(source, shim):
    def once(old, new):
        nonlocal source
        if source.count(old) != 1:
            raise ValueError('NES runtime changed; cannot safely hook ' + repr(old))
        source = source.replace(old, new, 1)

    # (hit sprite goes straight into hardware slot 0 from nes_sky_split)
    # OAM DMA starts at the flag (24): shadow slot 58 lands in hardware slot 0
    # and every other sprite keeps its relative priority.
    once('.5:\n\tLDA #$00\n.6:\n\tSTA OAMADDR', '.5:\n\tLDA nes_sky_flag\n.6:\n\tSTA OAMADDR')
    # OAMADDR must be 0 again when rendering starts: with OAMADDR >= 8 the PPU copies
    # the 8 bytes at OAMADDR & $F8 over OAM[0..7] (documented hardware behaviour,
    # emulated by Mesen, NOT by iNES), which replaced the hit sprite in slot 0 with a
    # game sprite -- the split then fired at the wrong lines on real hardware.
    once('\tSTX SPRRAM\t; Use DMA for sprite loading\n',
         '\tSTX SPRRAM\t; Use DMA for sprite loading\n\tLDA #0\n\tSTA OAMADDR\n')
    # The split runs AFTER the music so its timing in the frame is unchanged.
    once('.9:\n    endif\n\t; This is like saving extra registers',
         '.9:\n    endif\n\tJSR nes_sky_split\n\t; This is like saving extra registers')
    once('\n JSR nes_attrs_begin\n', '\n JSR nes_attrs_begin\n JSR nes_sky_on\n')
    once('\n JSR nes_hats_hide\n', '\n JSR nes_hats_hide\n JSR nes_sky_off\n')
    once('\n JSR nes_bgbank\n', '\n JSR nes_bgbank\n JSR nes_sky_init\n')
    # ROM is full: drop runtime helpers nothing calls (each name occurs once,
    # in its own definition). Prototype copy only.
    source = trim_helpers(source)
    if source.count('rom_end:\n') != 1:
        raise ValueError('Missing shim insertion point')
    if os.environ.get('KK_WHITETEXT'):
        shim = white_text(shim)
    shim = bisect_variants(shim)
    return source.replace('rom_end:\n', shim + '\nrom_end:\n')


if __name__ == '__main__':
    if sys.argv[1] == '--trim-only':
        Path(sys.argv[3]).write_text(trim_helpers(Path(sys.argv[2]).read_text()))
        sys.exit(0)
    src, dst = Path(sys.argv[1]), Path(sys.argv[2])
    shim = Path(__file__).with_name('nes_sky.asm').read_text()
    dst.write_text(patch(src.read_text(), shim))
