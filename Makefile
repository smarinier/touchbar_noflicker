# Copyright (C) 2026 Sébastien Marinier <seb@smarinier.net>
# SPDX-License-Identifier: AGPL-3.0-or-later
# Licensed under the GNU Affero General Public License v3.0 or later, see LICENSE.
#
# touchbar_noflicker — Touch Bar flicker workaround (MacBook Pro, macOS)
#
#   make                build touchbar_noflicker and probe, universal (Intel + Apple Silicon)
#   make ARCHS=x86_64   build for Intel only
#   make ARCHS=arm64    build for Apple Silicon only
#   make version        show the version (read from the VERSION file)
#   make archs          show the architectures contained in the binaries
#   make install        install the binary and the LaunchAgent, then start it
#   make uninstall      stop and remove the LaunchAgent and the binary
#   make restart        restart the running agent
#   make status         show the agent state and the current Touch Bar state
#   make log            follow the agent log
#   make clean          remove build products
#
# Binaries go to build/universal/, build/x86_64/ or build/arm64/, so builds for
# different architectures never get mixed up. ARCHS applies to every target,
# install included: `make install ARCHS=x86_64` installs the Intel-only build.
#
# No root needed: everything is installed in the user's home directory.

VERSION   := $(shell cat VERSION)

CC        ?= clang
CFLAGS    ?= -O2 -Wall
OBJCFLAGS  = -fobjc-arc
LDLIBS     = -framework Foundation

ARCHS     ?= x86_64 arm64
MACOS_MIN ?= 11.0
ARCHFLAGS  = $(foreach a,$(ARCHS),-arch $(a)) -mmacosx-version-min=$(MACOS_MIN)
ARCHTAG    = $(if $(word 2,$(ARCHS)),universal,$(strip $(ARCHS)))
BUILDDIR   = build/$(ARCHTAG)

PREFIX    ?= $(HOME)/.local
BINDIR    ?= $(PREFIX)/bin
LABEL     ?= net.smarinier.touchbar_noflicker
AGENTDIR  ?= $(HOME)/Library/LaunchAgents
LOGFILE   ?= $(HOME)/Library/Logs/touchbar_noflicker.log

PLIST      = $(AGENTDIR)/$(LABEL).plist
DOMAIN     = gui/$(shell id -u)

PROGS      = $(BUILDDIR)/touchbar_noflicker $(BUILDDIR)/probe

.PHONY: all version archs install uninstall restart status log clean

all: $(PROGS)

$(BUILDDIR):
	mkdir -p $@

$(BUILDDIR)/%: %.m Makefile VERSION | $(BUILDDIR)
	$(CC) $(OBJCFLAGS) $(CFLAGS) $(ARCHFLAGS) -DVERSION='"$(VERSION)"' $< -o $@ $(LDLIBS)

version:
	@echo $(VERSION)

archs: $(PROGS)
	@for p in $(PROGS); do lipo -info $$p; done

build/$(LABEL).plist: touchbar_noflicker.plist.in Makefile
	mkdir -p build
	sed -e 's|@LABEL@|$(LABEL)|g' \
	    -e 's|@BIN@|$(BINDIR)/touchbar_noflicker|g' \
	    -e 's|@LOG@|$(LOGFILE)|g' $< > $@
	plutil -lint $@ >/dev/null

install: $(BUILDDIR)/touchbar_noflicker build/$(LABEL).plist
	install -d $(BINDIR) $(AGENTDIR) $(dir $(LOGFILE))
	install -m 755 $(BUILDDIR)/touchbar_noflicker $(BINDIR)/touchbar_noflicker
	@launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null || true
	install -m 644 build/$(LABEL).plist $(PLIST)
	launchctl bootstrap $(DOMAIN) $(PLIST)
	@echo "Installed: $(BINDIR)/touchbar_noflicker $(VERSION) ($(ARCHTAG)), agent $(LABEL), log $(LOGFILE)"

uninstall:
	@launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null || true
	rm -f $(PLIST) $(BINDIR)/touchbar_noflicker
	@echo "Uninstalled (the log $(LOGFILE) is kept)"

restart:
	launchctl kickstart -k $(DOMAIN)/$(LABEL)

status: $(BUILDDIR)/probe
	@launchctl print $(DOMAIN)/$(LABEL) 2>/dev/null | grep -E '^\s*(state|pid|program|last exit code) =' \
	    || echo "agent $(LABEL) not loaded"
	@$(BUILDDIR)/probe | sed -n 2p
	@tail -n 3 $(LOGFILE) 2>/dev/null || true

log:
	tail -f $(LOGFILE)

clean:
	rm -rf build
