# P1 socketbuf：注入 Wine（x86_64 / Rosetta）进程的 macOS dylib
CC ?= clang
CFLAGS ?= -O2 -Wall -Wextra -fPIC
TARGET = libsky_socketbuf.dylib

all: $(TARGET)

$(TARGET): libsky_socketbuf.c
	$(CC) -arch x86_64 -dynamiclib $(CFLAGS) -o $@ $<

clean:
	rm -f $(TARGET)

.PHONY: all clean
