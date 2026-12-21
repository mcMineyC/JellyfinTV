# Jellyfin for Apple TV 3 (Apple TV Software 7.x / iOS 8.4.x, armv7).
# Needs only the Xcode Command Line Tools, ldid (brew install ldid) and vendor/sdk
# (created by tools/setup-sdk.sh).
#
#   make                 build build/JellyfinTV.frappliance
#   make install IP=...  copy it to a jailbroken Apple TV and restart its UI
#   make uninstall IP=.. remove it
#   make log IP=...      follow the app log

SDK      := vendor/sdk/iPhoneOS9.3.sdk
TARGET   := armv7-apple-ios8.0
NAME     := JellyfinTV
BUNDLE   := build/$(NAME).frappliance
SRCS     := $(wildcard src/*.m)
OBJS     := $(patsubst src/%.m,build/obj/%.o,$(SRCS))
CFLAGS   := -target $(TARGET) -isysroot $(SDK) -fobjc-arc -Os -g -Wall -Wno-unused-function \
            -Wno-deprecated-declarations -Wno-objc-property-no-attribute -Isrc
# Linked without -fobjc-arc on purpose: the driver would demand libarclite, which iOS 8 doesn't need.
LDFLAGS  := -target $(TARGET) -isysroot $(SDK) -bundle -undefined dynamic_lookup \
            -framework Foundation -framework UIKit -framework AVFoundation -framework CoreMedia -framework CoreVideo \
            -framework QuartzCore -framework CoreGraphics -Wl,-w
ATV      := tools/atv.sh $(IP)
DEST     := /Applications/AppleTV.app/Appliances/$(NAME).frappliance

# The reusable toolkit (the FRKit submodule): adds its objects, include path and header deps.
# If FRKit/ is empty: git submodule update --init FRKit
FRK_DIR  := FRKit
include $(FRK_DIR)/framework.mk
CFLAGS   += $(FRK_CFLAGS)
OBJS     += $(FRK_OBJS)

all: $(BUNDLE)

$(SDK):
	@echo "SDK missing: run tools/setup-sdk.sh first"; exit 1

$(FRK_DIR)/framework.mk:
	@echo "FRKit missing: run git submodule update --init FRKit"; exit 1

build/obj/%.o: src/%.m src/JF.h src/JFCompat.h $(FRK_HDRS) | $(SDK)
	@mkdir -p build/obj
	clang $(CFLAGS) -c $< -o $@

$(BUNDLE): $(OBJS) Info.plist $(wildcard Resources/* Resources/*/*)
	@rm -rf $(BUNDLE) && mkdir -p $(BUNDLE)
	clang $(LDFLAGS) -o $(BUNDLE)/$(NAME) $(OBJS)
	cp Info.plist $(BUNDLE)/Info.plist
	@if ls Resources/* >/dev/null 2>&1; then cp -R Resources/* $(BUNDLE)/; fi
	ldid -S $(BUNDLE)/$(NAME)
	@echo "built $(BUNDLE)"

install: $(BUNDLE)
	@test -n "$(IP)" || (echo "usage: make install IP=<apple tv address>"; exit 1)
	tools/install.sh $(IP)

uninstall:
	@test -n "$(IP)" || (echo "usage: make uninstall IP=<apple tv address>"; exit 1)
	$(ATV) 'rm -rf $(DEST); killall AppleTV'

log:
	$(ATV) 'tail -n 200 -f /var/mobile/Library/Logs/JellyfinTV.log'

clean:
	rm -rf build

.PHONY: all install uninstall log clean
