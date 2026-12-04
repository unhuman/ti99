#!/usr/bin/env bash
# HARDWARE BISECT SERIES: builds several NES carts that differ only in how much of the
# mid-frame sky split runs, so a real NES-101 can show which part misbehaves.
# Output: build/series/ks_*.nes. Each is built in a throw-away copy.
set -e
cd "$(dirname "$0")"; HERE="$(pwd)"
mkdir -p "$HERE/build/series"
one() {  # name, env assignments...
  local name=$1; shift
  local W=../KS_SERIES_WORK
  rm -rf "$W"; mkdir -p "$W"
  tar --exclude=./build -cf - . | ( cd "$W" && tar -xf - )
  ( cd "$W" && env "$@" ./build-nes.sh > "$HERE/build/series/$name.log" 2>&1 ) || { echo "FAILED $name"; tail -5 "$HERE/build/series/$name.log"; return 1; }
  cp "$W/src/keystone.nes" "$HERE/build/series/$name.nes"
  rm -rf "$W"; echo "built $name"
}
one ks_3_triggeronly       KK_TRIGGERONLY=1 KK_OLDSKY=1
one ks_4_late_trigger      KK_LATE=1
one ks_5_renderoff         KK_RENDEROFF=1
one ks_6_full_m34          KK_X=1
one ks_7_full_m0           KK_MAPPER0=1
