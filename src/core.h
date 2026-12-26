#ifndef VECTORSCAN_CORE_H
#define VECTORSCAN_CORE_H

/* The R-free core: what the package's C does with bytes and matches that
   needs neither R's headers nor Vectorscan's. vectorscan.c and utf8.c call
   it from R; tools/ctest/ (mutation.yaml) and tools/fuzz/ (fuzz.yaml) build
   it without R, against the same libhs. Keep R and Vectorscan headers out
   of core.c, or those builds break. */

#include <stddef.h>

/* The 0-based offset of the first byte of `s` that is not part of valid
   UTF-8, or `n` if all of it is valid (RFC 3629, as validUTF8()). */
size_t vctrsn_utf8_invalid_at(const unsigned char *s, size_t n);

/* Matches collected by a scan without a callback.

   The buffers grow inside Vectorscan's match handler, where an R error
   would longjmp through Vectorscan's frames, so they are malloc()ed and a
   failed growth sets `failed` and stops the scan instead (#29). `max` is
   the most matches the buffers may hold: R_XLEN_T_MAX from R, smaller in
   the C tests. */
typedef struct {
  int with_inputs;
  int with_flags;
  int input;      /* the tag matches_add() gives each match, with_inputs */
  int first_only; /* the handler stops the scan after one match */
  int failed;
  int *inputs;
  int *ids;
  double *from;
  double *to;
  int *flags;
  size_t count;
  size_t capacity;
  size_t max;
} vctrsn_matches_t;

/* A new, empty buffer, or NULL when calloc() fails. */
vctrsn_matches_t *vctrsn_matches_new(int with_inputs, int with_flags,
                                     size_t max);

/* Frees the buffer and its arrays; NULL is a no-op. */
void vctrsn_matches_free(vctrsn_matches_t *m);

/* Room for at least one more match: 64 at first, then double, never past
   `max`. 1 on success, 0 when `max` is reached or realloc() fails; the
   arrays already there are kept either way. */
int vctrsn_matches_grow(vctrsn_matches_t *m);

/* Appends one match, growing the buffers when full. 0, with `failed` set,
   when they cannot grow. */
int vctrsn_matches_add(vctrsn_matches_t *m, unsigned int id,
                       unsigned long long from, unsigned long long to,
                       unsigned int flags);

/* A Vectorscan match_event_handler with a vctrsn_matches_t as its
   context: non-zero stops the scan, after a failed add or, with
   `first_only`, after the first match. */
int vctrsn_matches_handler(unsigned int id, unsigned long long from,
                           unsigned long long to, unsigned int flags,
                           void *context);

#endif
