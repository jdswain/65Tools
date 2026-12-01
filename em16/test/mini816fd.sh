#!/bin/sh
# The Mini816's floppy disk controller under em16 -mini816 -disk0:
# test/mini816fd.s drives the 82077AA at $C030, polled, and must print
# "mini816fd: ok" with a 1.44M image (sector s's byte i i + s) and
# "mini816fd: none" without; sector 58 of the image must then hold byte
# i as i EOR $A5.
cd "$(dirname "$0")"
AS=../../bin/as; EM=../../bin/em16
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
"$AS" -o "$work/fd.bin" mini816fd.s > /dev/null || exit 1
python3 -I -c '
import sys
open(sys.argv[1], "wb").write(bytes((i + s) & 255 for s in range(2880) for i in range(512)))
' "$work/disk.img" || exit 1
run() {
  "$EM" -mini816 -turbo -rom "$work/fd.bin" "$@" < /dev/null > "$work/out" 2> /dev/null &
  pid=$!
  i=0
  while [ $i -lt 100 ] && kill -0 $pid 2> /dev/null; do sleep 0.1; i=$((i + 1)); done
  kill $pid 2> /dev/null
  tr -d '\r' < "$work/out" | grep -a '^mini816fd: '
}
disk=$(run -disk0 "$work/disk.img")
none=$(run)
s58=$(od -An -tx1 -j 29696 -N 4 "$work/disk.img" | tr -d ' ')
echo "$disk"
[ "$disk" = "mini816fd: ok" ] && [ "$none" = "mini816fd: none" ] && [ "$s58" = "a5a4a7a6" ] && exit 0
echo "without a disk '$none', sector 58 '$s58'"
exit 1
