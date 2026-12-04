#!/usr/bin/env bash
# ALTERNATE NES BUILD for real-hardware comparison: the text is WHITE instead of
# gold (gold on dark blue is the worst chroma contrast on composite video).
# Built in a throw-away copy so the production source and src/ are untouched.
# Output: build/keystone_whitetext.nes  (compare with src/keystone.nes, gold text).
set -e
cd "$(dirname "$0")"
HERE="$(pwd)"
W=../KS_ALT_WORK
rm -rf "$W"; mkdir -p "$W"
tar --exclude=./build -cf - . | ( cd "$W" && tar -xf - )
cd "$W"
cat > edit_whitetext.py <<'PY'
p = 'src/KEYSTONE.bas'
s = open(p, newline='').read()
def once(old, new):
    global s
    if s.count(old) != 1:
        raise SystemExit('KEYSTONE.bas changed; cannot make the white-text variant: ' + repr(old))
    s = s.replace(old, new)
# title: the text and the logo sit on P2 index 3; make it white while the title is up
once("\tPALETTE 9,1\t\t\t' title paper in P2\n",
     "\tPALETTE 9,1\t\t\t' title paper in P2\n\tPALETTE 11,48\t\t' WHITE-TEXT VARIANT: title ink\n")
# ...and put the sky's gold back for the game
once("\tPALETTE 9,38\t\t\t' lower skyline orange\n",
     "\tPALETTE 9,38\t\t\t' lower skyline orange\n\tPALETTE 11,40\t\t' WHITE-TEXT VARIANT: windows gold again\n")
# P3 is the store's counter slab (a test ties it to P0's gold): left alone
open(p, 'w', newline='').write(s)
PY
export PATH=/c/cygwin64/bin:$PATH
MSYS2_ARG_CONV_EXCL='*' /c/cygwin64/bin/python3.9.exe -B edit_whitetext.py
KK_WHITETEXT=1 ./build-nes.sh
mkdir -p "$HERE/build"
cp src/keystone.nes "$HERE/build/keystone_whitetext.nes"
cd "$HERE/.." && rm -rf KS_ALT_WORK
ls -l "$HERE/build/keystone_whitetext.nes"
