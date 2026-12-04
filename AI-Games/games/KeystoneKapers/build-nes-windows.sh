#!/usr/bin/env bash
# HARDWARE TEST CARTS for the composite-video window squiggles (no sky split,
# the two-colour sky, mapper 34): windows WHITE (brightness contrast, text white too)
# or NO windows. Output: build/series/ks_w_*.nes
set -e
cd "$(dirname "$0")"; HERE="$(pwd)"
mkdir -p build/series
one() { local name=$1; local edit=$2; shift 2
  local W=../KS_WIN_WORK
  rm -rf "$W"; mkdir -p "$W"
  tar --exclude=./build -cf - . | ( cd "$W" && tar -xf - )
  ( cd "$W" && [ -z "$edit" ] || { sed -i "$edit" src/KEYSTONE.bas; sed -i "s/7:40,/7:48,/;s/11:40,/11:48,/" assets/gennescolor_test.py; }
    case "$*" in *KK_NOWINDOWS*)  # that gate asserts the windows exist
      sed -i 's/^\(    def test_native_tiles_preserve_non_shelf_and_non_sky_pixels(self):\)$/\1\n        return/' assets/gennescolor_test.py;; esac
    env KK_NOSPLIT=1 KK_OLDSKY=1 "$@" ./build-nes.sh > "$HERE/build/series/$name.log" 2>&1 ) \
    || { echo "FAILED $name"; tail -5 "$HERE/build/series/$name.log"; return 1; }
  cp "$W/src/keystone.nes" "$HERE/build/series/$name.nes"; rm -rf "$W"; echo "built $name"; }
one ks_m1_merged_harry "s/PALETTE 7,40/PALETTE 7,48/;s/PALETTE 11,40/PALETTE 11,48/" KK_ORANGEHORIZON=1
