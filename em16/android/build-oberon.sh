#!/bin/sh
# build-oberon.sh OBJDIR: em16's Oberon modules (../src) and the oc
# runtime's that they import (Errors, Env, Files), compiled for Android
# (aarch64-linux-android26) into OBJDIR: oc writes each module's LLVM,
# which the NDK's clang compiles at -O3 for link-time optimisation (the
# compiler's own objects are not optimised): the objects stay LLVM's, and
# the link (CMakeLists.txt, -flto) optimises them with the C as one, the
# calls between modules inlined; 13% faster than -O2 module by module on
# a Snapdragon 870's A77. The sources are copied
# to OBJDIR first, so that neither the oc checkout's runtime nor ../src
# gets objects for another target.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
OBJ=${1:?usage: build-oberon.sh OBJDIR}
OC=${OC:-$HERE/../../../../oc/bin/oc}
RT=$(cd "$(dirname "$OC")/../runtime/android" && pwd)
NDK=${ANDROID_NDK_HOME:-$(ls -d "$HOME"/Library/Android/sdk/ndk/* | sort -V | tail -1)}
CLANG=$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/clang
TRIPLE=aarch64-linux-android26
MODS="EmHost EmSym EmUART EmVIA EmFDC Em82077 EmSCSI EmEth EmL28 EmVideo EmLCD EmCore EmSDRAM EmSCC EmADB EmBlit EmSD EmPower EmRTC EmDMA EmTimer EmSoC EmMem EmCPU EmLoad EmW816 EmFlash Em65C22 EmZ85C30 EmTMS9918 EmSound EmMini816 EmHarte Em16"
mkdir -p "$OBJ"
cp "$RT/Errors.Mod" "$RT/Env.Mod" "$RT/Files.Mod" "$OBJ/"
for m in $MODS; do cp "$HERE/../src/$m.Mod" "$OBJ/"; done
cd "$OBJ"
for m in Errors Env Files $MODS; do
  "$OC" -target $TRIPLE -s $m.Mod > $m.log 2>&1 || { cat $m.log; exit 1; }
  "$CLANG" --target=$TRIPLE -O3 -flto -fPIC -Wno-override-module -c $m.ll -o $m.o
done
echo "build-oberon: $(ls *.o | wc -l | tr -d ' ') objects in $OBJ"
