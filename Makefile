VALAC ?= valac
BUILD ?= .build
ADMIN = $(wildcard nativo/admin/*.vala)

.PHONY: all
all: $(BUILD)/xfce-win11

$(BUILD)/xfce-win11: $(ADMIN) Makefile
	mkdir -p "$(BUILD)"
	$(VALAC) --directory "$(abspath $(BUILD))" --pkg gio-2.0 --pkg posix --pkg libarchive --pkg libxml-2.0 -X -O2 -o "$(abspath $@)" $(ADMIN)
