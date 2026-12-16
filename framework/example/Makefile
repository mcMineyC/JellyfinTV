# FRKit example appliance for Apple TV 3 (iOS 8.4.x, armv7). Run `make` inside framework/example.
# Uses the SDK that tools/setup-sdk.sh puts in the repository's vendor/ folder, and needs ldid.
#
#   make                   build build/ExampleTV.frappliance (makes Resources/AppIcon.png first if missing)
#   make install IP=...    copy it to a jailbroken Apple TV and restart its UI
#   make log IP=...        follow the app log
#   make icon              regenerate Resources/AppIcon.png (needs `swift`)
#
# The app shows an "Example" icon in the main menu. It opens a gallery: a menu of every FRKit
# component with one scene per feature (src/Scenes.m).

SDK      ?= ../../vendor/sdk/iPhoneOS9.3.sdk
TARGET   := armv7-apple-ios8.0
NAME     := ExampleTV
BUNDLE   := build/$(NAME).frappliance
SRCS     := $(wildcard src/*.m)
OBJS     := $(patsubst src/%.m,build/obj/%.o,$(SRCS))
CFLAGS   := -target $(TARGET) -isysroot $(SDK) -fobjc-arc -Os -g -Wall -Wno-unused-function \
            -Wno-deprecated-declarations -Wno-objc-property-no-attribute
LDFLAGS  := -target $(TARGET) -isysroot $(SDK) -bundle -undefined dynamic_lookup \
            -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics \
            -framework AVFoundation -framework CoreMedia -framework CoreVideo -Wl,-w
DEST     := /Applications/AppleTV.app/Appliances/$(NAME).frappliance
KEY      := com.apple.frontrow.appliance.exampletv
ICON     := Resources/AppIcon.png

# The toolkit: framework.mk lives one level up.
FRK_DIR  := ..
include $(FRK_DIR)/framework.mk
CFLAGS   += $(FRK_CFLAGS)
OBJS     += $(FRK_OBJS)

all: $(BUNDLE)

$(SDK):
	@echo "SDK missing: run tools/setup-sdk.sh from the repository root first"; exit 1

build/obj/%.o: src/%.m src/Gallery.h $(FRK_HDRS) | $(SDK)
	@mkdir -p build/obj
	clang $(CFLAGS) -c $< -o $@

$(ICON): make-icon.swift
	@mkdir -p $(dir $(ICON))
	swift make-icon.swift $(dir $(ICON))

icon:
	@mkdir -p $(dir $(ICON))
	swift make-icon.swift $(dir $(ICON))

$(BUNDLE): $(OBJS) Info.plist $(ICON)
	@rm -rf $(BUNDLE) && mkdir -p $(BUNDLE)
	clang $(LDFLAGS) -o $(BUNDLE)/$(NAME) $(OBJS)
	cp Info.plist $(BUNDLE)/Info.plist
	cp $(ICON) $(BUNDLE)/AppIcon.png
	ldid -S $(BUNDLE)/$(NAME)
	@echo "built $(BUNDLE)"

install: $(BUNDLE)
	@test -n "$(IP)" || (echo "usage: make install IP=<apple tv address>"; exit 1)
	COPYFILE_DISABLE=1 tar -C build -cf - $(NAME).frappliance | ../../tools/atv.sh $(IP) '\
	  set -e; \
	  mkdir -p $(dir $(DEST)); rm -rf $(DEST); \
	  tar -C $(dir $(DEST)) -xf -; \
	  chown -R root:wheel $(DEST); \
	  if [ -f $(DEST)/AppIcon.png ]; then \
	    cp $(DEST)/AppIcon.png /Applications/AppleTV.app/$(KEY)@720p.png; \
	    cp $(DEST)/AppIcon.png /Applications/AppleTV.app/$(KEY)@1080p.png; \
	    mkdir -p /var/mobile/Library/Caches/AppleTV/MainMenu; \
	    cp $(DEST)/AppIcon.png /var/mobile/Library/Caches/AppleTV/MainMenu/$(KEY)@720.png; \
	    cp $(DEST)/AppIcon.png /var/mobile/Library/Caches/AppleTV/MainMenu/$(KEY)@1080.png; \
	    chown -R mobile:mobile /var/mobile/Library/Caches/AppleTV/MainMenu; \
	  fi; \
	  rm -f /var/mobile/Library/Caches/$(NAME).boot; \
	  killall AppleTV 2>/dev/null || true; \
	  echo installed'

log:
	@test -n "$(IP)" || (echo "usage: make log IP=<apple tv address>"; exit 1)
	../../tools/atv.sh $(IP) 'tail -n 200 -f /var/mobile/Library/Logs/$(NAME).log'

clean:
	rm -rf build

.PHONY: all install log icon clean
