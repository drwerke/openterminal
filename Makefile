# SPDX-License-Identifier: GPL-3.0-or-later
# OpenTerminal per iOS 6 (armv7), compilato su Linux.
#   make          -> debs/io.github.drwerke.openterminal_<versione>_iphoneos-arm.deb
#   make test     -> test sul PC (make -j4 test per farli in parallelo)
#   make check    -> traduzioni, architettura, minos, simboli, firma, percorsi, contenuto del deb
#   make device   -> build/ot-selftest, i test di motore e pty da eseguire sul telefono
# TC: cartella con linux/iphone e iPhoneOS9.3.sdk
TC ?= ../toolchain
B := $(TC)/linux/iphone/bin/
SDK ?= $(TC)/iPhoneOS9.3.sdk
VERSION := 0.1.2
NAME := OpenTerminal
BUNDLE := io.github.drwerke.openterminal
FLAGS := -target armv7-apple-ios6.0 -arch armv7 -isysroot $(SDK) -miphoneos-version-min=6.0
# difetto di clang 11 su armv7: senza queste due opzioni può scambiare una scrittura e una lettura
SAFE := -mllvm -enable-aa-sched-mi=false -mllvm -post-RA-scheduler=false
WARN := -Wall -Wextra -Wno-unused-parameter -Wno-sign-compare -Werror=unguarded-availability -Werror=implicit-function-declaration
INC := -Isrc -Ithird_party/libvterm/include -Ithird_party/libvterm/src
CFLAGS = $(FLAGS) -std=gnu99 -O2 $(SAFE) $(WARN) $(INC) -ffile-prefix-map=$(CURDIR)=.
LDFLAGS = $(FLAGS) -Wl,-dead_strip -fuse-ld=$(abspath $(B)ld)
FRAMEWORKS := -framework UIKit -framework Foundation -framework CoreFoundation -framework CoreGraphics \
              -framework CoreText -framework QuartzCore -framework AudioToolbox
BUILD := build/armv7
CORE := $(wildcard src/*.c third_party/libvterm/src/*.c)
APP := $(wildcard app/*.m)
HDR := $(wildcard src/*.h app/*.h third_party/libvterm/src/*.h third_party/libvterm/include/*.h tests/*.h)
COREOBJ := $(patsubst %.c,$(BUILD)/%.o,$(CORE))
$(BUILD)/third_party/%.o: WARN += -w
APPOBJ := $(patsubst %.m,$(BUILD)/%.o,$(APP))
APPDIR := build/$(NAME).app

.PHONY: all deb test check device clean
all: deb

$(BUILD)/%.o: %.c $(HDR)
	@mkdir -p $(@D)
	$(B)clang $(CFLAGS) -c $< -o $@
$(BUILD)/%.o: %.m $(HDR)
	@mkdir -p $(@D)
	$(B)clang $(CFLAGS) -x objective-c -fobjc-arc -c $< -o $@
# senza -fobjc-arc nel collegamento: cercherebbe libarclite
$(BUILD)/$(NAME): $(COREOBJ) $(APPOBJ)
	$(B)clang $(LDFLAGS) -o $@ $^ $(FRAMEWORKS) 2>$@.log; \
	  rc=$$?; grep -vE 'built for iOS Simulator|iOS 6.0.0 is deprecated' $@.log >&2; exit $$rc

$(APPDIR)/$(NAME): $(BUILD)/$(NAME) app/Info.plist $(wildcard res/*/*) LICENSE Makefile
	rm -rf $(APPDIR)
	mkdir -p $(APPDIR)
	sed 's/@VERSION@/$(VERSION)/g' app/Info.plist > $(APPDIR)/Info.plist
	cp res/img/*.png res/fonts/*.ttf res/fonts/LICENSE-DejaVu.txt $(APPDIR)/
	cp -r res/*.lproj $(APPDIR)/
	cp LICENSE $(APPDIR)/LICENSE.txt
	cp third_party/libvterm/LICENSE $(APPDIR)/LICENSE-libvterm.txt
	$(B)strip -S -x -o $@ $(BUILD)/$(NAME)
	$(B)ldid -S -I$(BUNDLE) $@

deb: $(APPDIR)/$(NAME)
	sh tools/make_deb.sh $(APPDIR) $(VERSION)

test:
	$(MAKE) -f tests/run.mk test

device: build/ot-selftest
build/ot-selftest: tests/device/selftest.c tests/test_engine.c tests/test_pty.c $(COREOBJ) $(HDR)
	$(B)clang $(CFLAGS) -Itests -Dmain=engine_main -c tests/test_engine.c -o $(BUILD)/st_engine.o
	$(B)clang $(CFLAGS) -Itests -Dmain=pty_main -c tests/test_pty.c -o $(BUILD)/st_pty.o
	$(B)clang $(CFLAGS) -c tests/device/selftest.c -o $(BUILD)/st_main.o
	$(B)clang $(LDFLAGS) -o $@ $(BUILD)/st_main.o $(BUILD)/st_engine.o $(BUILD)/st_pty.o $(COREOBJ) 2>$@.log; \
	  rc=$$?; grep -vE 'built for iOS Simulator|iOS 6.0.0 is deprecated' $@.log >&2; exit $$rc
	$(B)strip -S -x $@
	$(B)ldid -S $@

check: deb device
	python3 -B tools/check_strings.py
	sh tools/check.sh $(APPDIR) $(B) $(VERSION)

clean:
	rm -rf build debs
