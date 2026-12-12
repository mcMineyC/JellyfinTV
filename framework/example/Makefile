# FRKit example appliance for Apple TV 3 (iOS 8.4.x, armv7). Run `make` inside framework/example.
# Uses the SDK that tools/setup-sdk.sh puts in the repository's vendor/ folder, and needs ldid.
#
#   make                   build build/ExampleTV.frappliance
#   make install IP=...    copy it to a jailbroken Apple TV and restart its UI
#
# Not yet built or run: see REFACTOR_PROGRESS.md.

SDK      ?= ../../vendor/sdk/iPhoneOS9.3.sdk
TARGET   := armv7-apple-ios8.0
NAME     := ExampleTV
BUNDLE   := build/$(NAME).frappliance
OBJS     := build/obj/Example.o
CFLAGS   := -target $(TARGET) -isysroot $(SDK) -fobjc-arc -Os -g -Wall -Wno-unused-function \
            -Wno-deprecated-declarations -Wno-objc-property-no-attribute
LDFLAGS  := -target $(TARGET) -isysroot $(SDK) -bundle -undefined dynamic_lookup \
            -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -Wl,-w
DEST     := /Applications/AppleTV.app/Appliances/$(NAME).frappliance

# The toolkit: framework.mk lives one level up.
FRK_DIR  := ..
include $(FRK_DIR)/framework.mk
CFLAGS   += $(FRK_CFLAGS)
OBJS     += $(FRK_OBJS)

all: $(BUNDLE)

$(SDK):
	@echo "SDK missing: run tools/setup-sdk.sh from the repository root first"; exit 1

build/obj/%.o: src/%.m $(FRK_HDRS) | $(SDK)
	@mkdir -p build/obj
	clang $(CFLAGS) -c $< -o $@

$(BUNDLE): $(OBJS) Info.plist
	@rm -rf $(BUNDLE) && mkdir -p $(BUNDLE)
	clang $(LDFLAGS) -o $(BUNDLE)/$(NAME) $(OBJS)
	cp Info.plist $(BUNDLE)/Info.plist
	ldid -S $(BUNDLE)/$(NAME)
	@echo "built $(BUNDLE)"

install: $(BUNDLE)
	@test -n "$(IP)" || (echo "usage: make install IP=<apple tv address>"; exit 1)
	../../tools/atv.sh $(IP) 'rm -rf $(DEST)'
	scp -r $(BUNDLE) root@$(IP):$(dir $(DEST))
	../../tools/atv.sh $(IP) 'killall AppleTV'

clean:
	rm -rf build

.PHONY: all install clean
