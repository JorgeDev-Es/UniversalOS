CC      := gcc
CFLAGS  := -O2 -Wall -Wextra -Wno-unused-parameter

.PHONY: all clean

all: libuniversalos-wl-noop-rebuilt.so universalos-bootd-rebuilt

libuniversalos-wl-noop-rebuilt.so: src/universalos_wl_noop.c
	$(CC) $(CFLAGS) -fPIC -shared -o $@ $< $(shell pkg-config --cflags --libs wayland-server)

universalos-bootd-rebuilt: src/universalos_bootd.c
	$(CC) $(CFLAGS) -o $@ $< $(shell pkg-config --cflags --libs libdrm)

clean:
	rm -f libuniversalos-wl-noop-rebuilt.so universalos-bootd-rebuilt
