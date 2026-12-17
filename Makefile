VALAC ?= valac
BUILD ?= .build
ADMIN = $(wildcard nativo/admin/*.vala)
GIO_VAPI = nativo/win11-gio.vapi

.PHONY: all
all: $(BUILD)/xfce-win11

$(BUILD)/xfce-win11: $(ADMIN) $(GIO_VAPI) Makefile
	mkdir -p "$(BUILD)"
	$(VALAC) --directory "$(abspath $(BUILD))" --target-glib=2.76 --vapidir nativo --pkg win11-gio --pkg gio-2.0 --pkg posix --pkg libarchive --pkg libxml-2.0 -X -O2 -o "$(abspath $@)" $(ADMIN)
