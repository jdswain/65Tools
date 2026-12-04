# Makefile for em16, the 65C816 emulator, written in Oberon.
#
# The sources in src/ are compiled by the Oberon compiler of the oc
# repository (the LLVM compiler, bin/oc there) and linked with its POSIX
# runtime, the C host interface (EmHost_rt.c, EmNet_rt.c, EmNat.c, EmFont.c) and
# the Mac's own (mac/: the Cocoa windows, EmCocoa.m, and vmnet,
# EmVmnet.c) into ../bin/em16. The Android app is android/ (its README). The SoC target (-fpga) is
# EmSoC and the modules after EmCore in MODS; see README.md. Override OC to use another
# checkout:
#
#   make OC=/path/to/oc/bin/oc
#
# The compiler writes its .smb/.o/.ll files beside the source, so the
# sources are copied to obj/ and compiled there. Edit the files in src/.
#
# The C++ em16 this was ported from (em16-c) is in git's history.

OC     ?= ../../../oc/bin/oc
OC     := $(abspath $(OC))
RT     := $(dir $(OC))../runtime/posix
SRCDIR := src
OBJDIR := obj
BINDIR := ../bin
TARGET := $(BINDIR)/em16

# In order of import
MODS := EmHost EmSym EmUART EmVIA EmFDC Em82077 EmSCSI EmEth EmL28 EmVideo EmLCD EmCore EmSDRAM EmSCC EmADB EmBlit EmSD EmPower EmRTC EmDMA EmTimer EmSoC EmMem EmCPU EmLoad EmW816 EmFlash Em65C22 EmZ85C30 EmTMS9918 EmSound EmMini816 EmHarte Em16
OBJS := $(MODS:%=$(OBJDIR)/%.o)
CSRC := $(SRCDIR)/EmHost_rt.c $(SRCDIR)/EmNet_rt.c $(SRCDIR)/EmNat.c $(SRCDIR)/EmFont.c mac/EmCocoa.m mac/EmVmnet.c mac/EmAudio.c

RT_SMB := $(RT)/Errors.smb $(RT)/Out.smb $(RT)/Files.smb $(RT)/Env.smb

.PHONY: all test clean

.SECONDARY: $(MODS:%=$(OBJDIR)/%.Mod)

all: $(TARGET)

$(RT)/Errors.smb: $(RT)/Errors.Mod
	$(OC) -s $<
$(RT)/Out.smb: $(RT)/Out.Mod
	$(OC) -s $<
$(RT)/Env.smb: $(RT)/Env.Mod
	$(OC) -s $<
$(RT)/Files.smb: $(RT)/Files.Mod $(RT)/Errors.smb
	$(OC) -s $<

$(OBJDIR) $(BINDIR):
	mkdir -p $@

$(OBJDIR)/%.Mod: $(SRCDIR)/%.Mod | $(OBJDIR)
	cp $< $@

# The compiler's own object files are not optimised; the LLVM it leaves
# beside them is compiled again with clang, which makes em16 about three
# times faster. At -O3 -flto the objects stay LLVM's, and the link
# (OPT, below) optimises them and the C as one, the calls between
# modules inlined: another 7-8% over -O2 module by module.
OPT := -O3 -flto

$(OBJDIR)/%.o: $(OBJDIR)/%.Mod $(RT_SMB)
	cd $(OBJDIR) && $(OC) -s $*.Mod
	cd $(OBJDIR) && clang $(OPT) -Wno-override-module -c $*.ll -o $*.o

$(OBJDIR)/EmUART.o $(OBJDIR)/EmFDC.o $(OBJDIR)/EmL28.o $(OBJDIR)/EmLCD.o: $(OBJDIR)/EmHost.o
$(OBJDIR)/EmSDRAM.o: $(OBJDIR)/EmVideo.o $(OBJDIR)/EmHost.o
$(OBJDIR)/EmTimer.o: $(OBJDIR)/EmHost.o
$(OBJDIR)/EmSCC.o $(OBJDIR)/EmADB.o $(OBJDIR)/Em82077.o $(OBJDIR)/EmSCSI.o $(OBJDIR)/EmEth.o: $(OBJDIR)/EmHost.o
$(OBJDIR)/EmBlit.o: $(OBJDIR)/EmSDRAM.o
$(OBJDIR)/EmSD.o $(OBJDIR)/EmPower.o $(OBJDIR)/EmRTC.o: $(OBJDIR)/EmHost.o
$(OBJDIR)/EmDMA.o: $(OBJDIR)/EmHost.o $(OBJDIR)/EmSDRAM.o $(OBJDIR)/EmEth.o $(OBJDIR)/Em82077.o $(OBJDIR)/EmSCSI.o
$(OBJDIR)/EmSoC.o: $(OBJDIR)/EmCore.o $(OBJDIR)/EmSDRAM.o $(OBJDIR)/EmSCC.o $(OBJDIR)/EmADB.o \
                   $(OBJDIR)/EmBlit.o $(OBJDIR)/EmSD.o $(OBJDIR)/EmFDC.o $(OBJDIR)/Em82077.o $(OBJDIR)/EmSCSI.o $(OBJDIR)/EmEth.o \
                   $(OBJDIR)/EmDMA.o $(OBJDIR)/EmTimer.o $(OBJDIR)/EmPower.o $(OBJDIR)/EmRTC.o $(OBJDIR)/EmVideo.o
$(OBJDIR)/EmMem.o: $(OBJDIR)/EmUART.o $(OBJDIR)/EmVIA.o $(OBJDIR)/EmFDC.o $(OBJDIR)/EmL28.o \
                   $(OBJDIR)/EmVideo.o $(OBJDIR)/EmLCD.o $(OBJDIR)/EmSoC.o
$(OBJDIR)/EmCPU.o: $(OBJDIR)/EmMem.o $(OBJDIR)/EmSym.o
$(OBJDIR)/EmSym.o: $(OBJDIR)/EmHost.o
$(OBJDIR)/EmLoad.o: $(OBJDIR)/EmCPU.o
$(OBJDIR)/EmCore.o: $(OBJDIR)/EmSym.o
$(OBJDIR)/EmHarte.o: $(OBJDIR)/EmCore.o $(OBJDIR)/EmW816.o
$(OBJDIR)/EmW816.o: $(OBJDIR)/EmHost.o
$(OBJDIR)/EmFlash.o $(OBJDIR)/EmZ85C30.o $(OBJDIR)/EmSound.o: $(OBJDIR)/EmHost.o
$(OBJDIR)/EmMini816.o: $(OBJDIR)/Em82077.o $(OBJDIR)/EmHost.o $(OBJDIR)/EmW816.o $(OBJDIR)/EmFlash.o $(OBJDIR)/Em65C22.o $(OBJDIR)/EmZ85C30.o $(OBJDIR)/EmSD.o $(OBJDIR)/EmTMS9918.o $(OBJDIR)/EmSound.o
$(OBJDIR)/Em16.o: $(OBJDIR)/EmLoad.o $(OBJDIR)/EmHarte.o $(OBJDIR)/EmMini816.o $(OBJDIR)/EmSoC.o $(OBJDIR)/Em82077.o $(OBJDIR)/EmSCSI.o $(OBJDIR)/EmSD.o $(OBJDIR)/EmEth.o $(OBJDIR)/EmRTC.o

$(TARGET): $(OBJS) $(CSRC) | $(BINDIR)
	cd $(OBJDIR) && $(OC) -o $(abspath $(TARGET)) Em16.Mod \
	    $(abspath $(CSRC)) $(OPT) -framework Cocoa -framework vmnet -framework GameController -framework AudioToolbox

test: $(TARGET)
	@sh test/disks.sh
	@sh test/dma.sh
	@sh test/timer.sh
	@sh test/pattern.sh
	@sh test/expand.sh
	@sh test/sd.sh
	@sh test/eth.sh
	@sh test/power.sh
	@sh test/rtc.sh
	@sh test/romsize.sh
	@sh test/banked.sh
	@sh test/core832.sh
	@sh test/hd.sh
	@sh test/mini816.sh
	@sh test/mini816b.sh
	@sh test/mini816sd.sh
	@sh test/mini816vdp.sh
	@sh test/mini816snd.sh
	@sh test/mini816fd.sh

clean:
	rm -rf $(OBJDIR)
	rm -f $(TARGET)
