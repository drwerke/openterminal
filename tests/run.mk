# SPDX-License-Identifier: GPL-3.0-or-later
# Test sul PC; gruppi indipendenti (make -j).  make -f tests/run.mk -j4
B := build/host
CC ?= cc
VT := $(wildcard third_party/libvterm/src/*.c)
INC := -Isrc -Itests -Ithird_party/libvterm/include -Ithird_party/libvterm/src
SAN := -g -O1 -fsanitize=address,undefined -fno-sanitize-recover=all
FLAGS := -std=gnu99 -D_GNU_SOURCE -Wall -Wextra -Wno-unused-parameter -Wno-sign-compare $(INC)
HDR := $(wildcard src/*.h tests/*.h)
.PHONY: test engine pty fuzz strings
test: engine pty fuzz strings
$(B)/engine: tests/test_engine.c src/ot_term.c $(VT) $(HDR); @mkdir -p $(B); $(CC) $(FLAGS) $(SAN) -o $@ $(filter %.c,$^)
$(B)/fuzz: tests/fuzz.c src/ot_term.c $(VT) $(HDR); @mkdir -p $(B); $(CC) $(FLAGS) $(SAN) -o $@ $(filter %.c,$^)
$(B)/pty: tests/test_pty.c src/ot_session.c src/ot_term.c $(VT) $(HDR); @mkdir -p $(B); $(CC) $(FLAGS) -g -O2 -o $@ $(filter %.c,$^) -lpthread
$(B)/pty-asan: tests/test_pty.c src/ot_session.c src/ot_term.c $(VT) $(HDR); @mkdir -p $(B); $(CC) $(FLAGS) $(SAN) -o $@ $(filter %.c,$^) -lpthread
engine: $(B)/engine; $(B)/engine
fuzz: $(B)/fuzz; timeout 55 $(B)/fuzz 25
pty: $(B)/pty $(B)/pty-asan
	timeout 55 $(B)/pty
	ASAN_OPTIONS=detect_leaks=1 timeout 55 $(B)/pty-asan 2>&1 | grep -v '^flood' 
strings: ; python3 -B tools/check_strings.py
