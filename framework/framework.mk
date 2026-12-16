# FRKit build rules. Include this from your appliance's Makefile *after* defining
# SDK, CFLAGS and OBJS:
#
#   FRK_DIR := framework          # where this file lives (default)
#   include $(FRK_DIR)/framework.mk
#   CFLAGS  += $(FRK_CFLAGS)
#   OBJS    += $(FRK_OBJS)
#   # app objects should depend on the headers:  build/obj/%.o: src/%.m $(FRK_HDRS) | $(SDK)
#
# It only adds a pattern rule, so it does not change your default target.
# FRK_LDFLAGS lists the system frameworks the toolkit needs.

FRK_DIR     ?= framework
FRK_SRCS    := $(wildcard $(FRK_DIR)/*/*.m)
FRK_OBJS    := $(patsubst $(FRK_DIR)/%.m,build/obj/frk/%.o,$(FRK_SRCS))
FRK_HDRS    := $(wildcard $(FRK_DIR)/*.h $(FRK_DIR)/*/*.h)
FRK_CFLAGS  := -I$(FRK_DIR)
FRK_LDFLAGS := -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics \
               -framework AVFoundation -framework CoreMedia -framework CoreVideo

build/obj/frk/%.o: $(FRK_DIR)/%.m $(FRK_HDRS) | $(SDK)
	@mkdir -p $(dir $@)
	clang $(CFLAGS) $(FRK_CFLAGS) -c $< -o $@
