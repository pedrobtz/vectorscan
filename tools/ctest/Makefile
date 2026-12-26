# The C tests of src/core.c, outside R (tools/ctest/ctest.c).
#
#   tools/fuzz/build-libhs.sh /tmp/hs        # once: the static libhs
#   make -C tools/ctest HS_OUT=/tmp/hs       # builds and runs ./ctest
#
# mutation.yaml builds with CC="$MULL_CC" and runs tools/ctest/ctest under
# Mull. Each file is compiled by a command of its own, as Mull needs.
# core.c is compiled with realloc() and calloc() renamed to ctest.c's
# counting wrappers, so the tests can fail any one allocation.

ROOT := $(abspath $(CURDIR)/../..)
CC ?= cc
CFLAGS ?= -g -O1 -Wall -Wextra
HS_OUT ?= $(FUZZ_OUT)
HS_LIB ?= $(HS_OUT)/lib/libhs.a
ifeq ($(shell uname -s),Darwin)
LDLIBS ?= -lc++ -lm
else
LDLIBS ?= -lstdc++ -lm
endif
CPPFLAGS := -I$(ROOT)/src -I$(ROOT)/src/vendor/vectorscan/src

.PHONY: check clean

check: ctest
	./ctest

ctest: ctest.o core.o $(HS_LIB)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ ctest.o core.o $(HS_LIB) $(LDLIBS)

ctest.o: $(CURDIR)/ctest.c $(ROOT)/src/core.h
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $(CURDIR)/ctest.c -o $@

core.o: $(ROOT)/src/core.c $(ROOT)/src/core.h
	$(CC) $(CPPFLAGS) $(CFLAGS) -Drealloc=ctest_realloc -Dcalloc=ctest_calloc \
	  -c $(ROOT)/src/core.c -o $@

clean:
	rm -f ctest ctest.o core.o
