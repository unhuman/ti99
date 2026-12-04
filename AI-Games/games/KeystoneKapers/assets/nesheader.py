"""iNES header for real hardware: MAPPER 34 (BNROM), one 32 KB PRG bank, CHR-RAM.

  nesheader.py patch IN.asm OUT.asm   set the mapper in the generated assembly
  nesheader.py check ROM.nes          fail unless the finished ROM is mapper 34

WHY MAPPER 34. A BNROM board (mapper 34) has a 32 KB PRG window switched by a
write anywhere in $8000-$FFFF, 8 KB of CHR-RAM and hard-wired mirroring. The
game is exactly one 32 KB bank with its vectors in the last six bytes
($FFFA-$FFFF), so there is nothing to switch and the game never writes to
$8000+ (BNROM has bus conflicts: such a write must match the ROM byte under it).
CVBasic's non-banked NES header says mapper 0 (NROM); a console or loader
set up for a mapper-34 board needs the header to say so.

Header bytes: 4E 45 53 1A | PRG 16K units = 2 | CHR 8K units = 0 (CHR-RAM) |
flags6 = (mapper low nibble 2 << 4) | mirroring | flags7 = mapper high nibble 2.
Mirroring stays what the build already had (NES_NAMETABLE, horizontal).
"""
import sys
from pathlib import Path

OLD = ("\tDB NES_CHR_BANKS\n\tDB $00|NES_NAMETABLE\t; Cartridge type LSB\n"
       "\tDB $00\t; Cartridge type MSB\n")
NEW = ("\tDB NES_CHR_BANKS\n\tDB $20|NES_NAMETABLE\t; Cartridge type LSB: mapper 34 (BNROM)\n"
       "\tDB $20\t; Cartridge type MSB: mapper 34 (BNROM)\n")


def patch(source):
    if source.count(OLD) != 1:
        raise ValueError('CVBasic NES header changed; cannot set mapper 34')
    return source.replace(OLD, NEW, 1)


def check(rom):
    h = rom[:16]
    if h[:4] != b'NES\x1a':
        return 'not an iNES file'
    mapper = (h[6] >> 4) | (h[7] & 0xF0)
    if mapper != 34:
        return 'mapper is %d, not 34' % mapper
    if h[4] != 2 or h[5] != 0:
        return 'PRG/CHR sizes are %d/%d, want 2 x 16K PRG and CHR-RAM' % (h[4], h[5])
    if len(rom) != 16 + 2 * 16384:
        return 'ROM is %d bytes, want %d' % (len(rom), 16 + 2 * 16384)
    vectors = rom[-6:]
    reset = vectors[2] | (vectors[3] << 8)
    if not 0x8000 <= reset <= 0xFFF9:
        return 'reset vector $%04X is outside the PRG window' % reset
    return None


if __name__ == '__main__':
    if sys.argv[1] == 'patch':
        Path(sys.argv[3]).write_text(patch(Path(sys.argv[2]).read_text()))
    elif sys.argv[1] == 'check':
        err = check(Path(sys.argv[2]).read_bytes())
        if err:
            print('ERROR: ' + err)
            sys.exit(1)
        print('NES header OK: mapper 34 (BNROM), 32 KB PRG, CHR-RAM')
    else:
        sys.exit('usage: nesheader.py patch IN OUT | check ROM')
