/* C tests of the R-free core (src/core.c), outside R.

   Built by tools/ctest/Makefile against a libhs from
   tools/fuzz/build-libhs.sh, and run by mutation.yaml under Mull, which
   counts a mutant killed when this program exits non-zero. Every check
   compares with something that knows the answer: a second UTF-8 decoder
   written from RFC 3629's table, the growth rule, a naive search, or the
   values put in.

   core.c is compiled with realloc and calloc renamed to the counting
   wrappers below (see the Makefile), so a test can make the k-th
   allocation fail. */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "core.h"
/* hs.h needs the generated hs_version.h; these two do not. */
#include "hs_compile.h"
#include "hs_runtime.h"

static int failures = 0;

#define CHECK(cond, ...)                                    \
  do {                                                      \
    if (!(cond)) {                                          \
      failures++;                                           \
      fprintf(stderr, "%s:%d: %s: ", __FILE__, __LINE__, #cond); \
      fprintf(stderr, __VA_ARGS__);                         \
      fputc('\n', stderr);                                  \
    }                                                       \
  } while (0)

/* ---- allocation wrappers ------------------------------------------------ */

static long alloc_calls = 0;  /* realloc() and calloc() calls so far */
static long fail_at = -1;     /* the call that fails, counted from 0 */

void *ctest_realloc(void *p, size_t n) {
  if (alloc_calls++ == fail_at) return NULL;
  return realloc(p, n);
}

void *ctest_calloc(size_t k, size_t n) {
  if (alloc_calls++ == fail_at) return NULL;
  return calloc(k, n);
}

static void alloc_reset(long fail) {
  alloc_calls = 0;
  fail_at = fail;
}

/* ---- UTF-8 -------------------------------------------------------------- */

/* A second decoder, from RFC 3629's definition rather than its byte
   table: the length from the lead byte's high bits, every continuation
   10xxxxxx, then the code point decoded and refused when overlong, a
   surrogate or past U+10FFFF. */
static size_t ref_invalid_at(const unsigned char *s, size_t n) {
  static const uint32_t min_cp[5] = {0, 0, 0x80, 0x800, 0x10000};
  size_t i = 0;
  while (i < n) {
    unsigned c = s[i];
    size_t len;
    uint32_t cp;
    if ((c & 0x80) == 0) {
      i++;
      continue;
    } else if ((c & 0xE0) == 0xC0) {
      len = 2;
      cp = c & 0x1F;
    } else if ((c & 0xF0) == 0xE0) {
      len = 3;
      cp = c & 0x0F;
    } else if ((c & 0xF8) == 0xF0) {
      len = 4;
      cp = c & 0x07;
    } else {
      return i;
    }
    if (n - i < len) return i;
    for (size_t k = 1; k < len; k++) {
      if ((s[i + k] & 0xC0) != 0x80) return i;
      cp = (cp << 6) | (s[i + k] & 0x3F);
    }
    if (cp < min_cp[len] || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
      return i;
    }
    i += len;
  }
  return n;
}

static void check_utf8_one(const unsigned char *s, size_t n) {
  size_t got = vctrsn_utf8_invalid_at(s, n);
  size_t want = ref_invalid_at(s, n);
  CHECK(got == want, "%zu bytes starting %02X: got %zu, want %zu", n, s[0],
        got, want);
}

static void test_utf8(void) {
  unsigned char s[8];

  CHECK(vctrsn_utf8_invalid_at(s, 0) == 0, "empty input is valid");

  /* Every string of one and two bytes, and every three-byte string that
     starts with a three-byte form's lead byte (E0 to EF): any other
     three-byte string is decided by its first byte or splits into the
     shorter cases. Kept to about a million calls, because Mull runs this
     once per mutant, under a timeout. */
  for (unsigned a = 0; a < 256; a++) {
    s[0] = (unsigned char)a;
    check_utf8_one(s, 1);
    for (unsigned b = 0; b < 256; b++) {
      s[1] = (unsigned char)b;
      check_utf8_one(s, 2);
      if (a < 0xE0 || a > 0xEF) continue;
      for (unsigned c = 0; c < 256; c++) {
        s[2] = (unsigned char)c;
        size_t got = vctrsn_utf8_invalid_at(s, 3);
        if (got != ref_invalid_at(s, 3)) check_utf8_one(s, 3);
      }
    }
  }

  /* Four bytes: every lead byte from F0, against the edges of each
     continuation range. */
  static const unsigned char edge[] = {0x00, 0x7F, 0x80, 0x8F, 0x90,
                                       0x9F, 0xA0, 0xBF, 0xC0, 0xFF};
  size_t ne = sizeof(edge);
  for (unsigned a = 0xF0; a < 0x100; a++) {
    for (size_t b = 0; b < ne; b++) {
      for (size_t c = 0; c < ne; c++) {
        for (size_t d = 0; d < ne; d++) {
          s[0] = (unsigned char)a;
          s[1] = edge[b];
          s[2] = edge[c];
          s[3] = edge[d];
          check_utf8_one(s, 4);
          check_utf8_one(s, 3); /* truncated */
        }
      }
    }
  }

  /* The offset is the lead byte of the first bad sequence, after a valid
     prefix of every width. */
  const unsigned char text[] = "a\xC3\xA9\xE2\x82\xAC\xF0\x9F\x98\x80";
  size_t len = sizeof(text) - 1;
  CHECK(vctrsn_utf8_invalid_at(text, len) == len, "valid text");
  for (size_t cut = 0; cut <= len; cut++) {
    check_utf8_one(text, cut);
    unsigned char buf[32];
    memcpy(buf, text, cut);
    buf[cut] = 0x80; /* a stray continuation byte */
    check_utf8_one(buf, cut + 1);
  }

  /* Random strings, mostly near-valid. */
  srand(1);
  for (int t = 0; t < 50000; t++) {
    unsigned char r[16];
    size_t n = (size_t)(rand() % 16);
    for (size_t k = 0; k < n; k++) {
      int pick = rand() % 4;
      r[k] = pick == 0 ? (unsigned char)(rand() % 0x80)
             : pick == 1 ? (unsigned char)(0x80 + rand() % 0x40)
                         : (unsigned char)(0xC0 + rand() % 0x40);
    }
    if (n > 0) check_utf8_one(r, n);
  }
}

/* ---- match buffers ------------------------------------------------------ */

/* The capacity the growth rule gives after `count` matches: 64, then
   doubling, clamped to `max`. */
static size_t want_capacity(size_t count, size_t max) {
  if (count == 0) return 0;
  size_t c = 64;
  while (c < count) c *= 2;
  return c < max ? c : max;
}

static void test_matches_growth(void) {
  vctrsn_matches_t *m = vctrsn_matches_new(1, 1, SIZE_MAX);
  CHECK(m != NULL, "new");
  CHECK(m->count == 0 && m->capacity == 0, "empty at first");
  CHECK(m->ids == NULL && m->inputs == NULL && m->flags == NULL, "no arrays");

  size_t n = 100000;
  alloc_reset(-1);
  for (size_t k = 0; k < n; k++) {
    m->input = (int)(k % 7) + 1;
    int ok = vctrsn_matches_add(m, (unsigned)(k % 13), k, k + 3,
                                (unsigned)(k % 5));
    CHECK(ok == 1, "add %zu", k);
    CHECK(m->capacity == want_capacity(k + 1, SIZE_MAX),
          "after %zu matches capacity %zu, want %zu", k + 1, m->capacity,
          want_capacity(k + 1, SIZE_MAX));
    if (failures > 20) break;
  }
  /* Doubling from 64 to 2^17 is 12 growths of five arrays. */
  CHECK(alloc_calls == 12 * 5, "%ld reallocations for %zu matches",
        alloc_calls, n);
  CHECK(m->count == n, "count %zu", m->count);
  CHECK(!m->failed, "not failed");
  for (size_t k = 0; k < n; k++) {
    if (m->ids[k] != (int)(k % 13) || m->from[k] != (double)k ||
        m->to[k] != (double)(k + 3) || m->inputs[k] != (int)(k % 7) + 1 ||
        m->flags[k] != (int)(k % 5)) {
      CHECK(0, "match %zu kept as added", k);
      break;
    }
  }
  vctrsn_matches_free(m);

  /* Without inputs and flags those arrays stay NULL. */
  m = vctrsn_matches_new(0, 0, SIZE_MAX);
  alloc_reset(-1);
  for (int k = 0; k < 65; k++) vctrsn_matches_add(m, 1, 0, 1, 9);
  CHECK(m->inputs == NULL && m->flags == NULL, "inputs and flags unused");
  CHECK(alloc_calls == 2 * 3, "%ld reallocations of three arrays",
        alloc_calls);
  vctrsn_matches_free(m);
  vctrsn_matches_free(NULL);

  /* Offsets past 2^32 and up to 2^53 arrive exactly. */
  m = vctrsn_matches_new(0, 1, SIZE_MAX);
  unsigned long long big = 9007199254740992ULL; /* 2^53 */
  vctrsn_matches_add(m, 4294967295u, 4294967296ULL, big, 0xFFFFu);
  CHECK(m->ids[0] == (int)4294967295u, "id");
  CHECK(m->from[0] == 4294967296.0, "from past 2^32");
  CHECK(m->to[0] == 9007199254740992.0, "to at 2^53");
  CHECK(m->flags[0] == 0xFFFF, "flags");
  vctrsn_matches_free(m);
}

/* `max` straddled: max - 1 and max matches fit, max + 1 fails and keeps
   what was there. */
static void test_matches_max(void) {
  static const size_t maxes[] = {1, 63, 64, 65, 100, 128, 129};
  for (size_t t = 0; t < sizeof(maxes) / sizeof(maxes[0]); t++) {
    size_t max = maxes[t];
    vctrsn_matches_t *m = vctrsn_matches_new(1, 0, max);
    for (size_t k = 0; k < max; k++) {
      m->input = (int)k;
      CHECK(vctrsn_matches_add(m, (unsigned)k, 0, k, 0) == 1,
            "max %zu: match %zu fits", max, k + 1);
    }
    CHECK(m->count == max && m->capacity == max && !m->failed,
          "max %zu: full, count %zu capacity %zu", max, m->count,
          m->capacity);
    CHECK(vctrsn_matches_grow(m) == 0, "max %zu: no growth past max", max);
    CHECK(vctrsn_matches_add(m, 7, 0, 7, 0) == 0, "max %zu: one past", max);
    CHECK(m->failed == 1 && m->count == max, "max %zu: failed, count kept",
          max);
    CHECK(m->ids[max - 1] == (int)(max - 1) &&
              m->inputs[max - 1] == (int)(max - 1) &&
              m->to[max - 1] == (double)(max - 1),
          "max %zu: last match kept", max);
    vctrsn_matches_free(m);
  }

  vctrsn_matches_t *m = vctrsn_matches_new(0, 0, 0);
  CHECK(vctrsn_matches_add(m, 1, 0, 1, 0) == 0 && m->failed,
        "max 0 holds nothing");
  vctrsn_matches_free(m);
}

/* A failed allocation at each point of a growth: the add fails with
   `failed` set, the capacity is unchanged, and every match already there
   is kept. */
static void test_matches_alloc_failure(void) {
  alloc_reset(0);
  CHECK(vctrsn_matches_new(1, 1, SIZE_MAX) == NULL, "calloc() failure");

  for (int with = 0; with < 2; with++) {
    int arrays = with ? 5 : 3;
    for (int k = 0; k < arrays; k++) {
      alloc_reset(-1);
      vctrsn_matches_t *m = vctrsn_matches_new(with, with, SIZE_MAX);
      for (int j = 0; j < 64; j++) {
        m->input = j + 1;
        vctrsn_matches_add(m, (unsigned)j, (unsigned)j, (unsigned)j + 1, 3);
      }
      /* the 65th match grows to 128: fail its k-th reallocation */
      alloc_reset(k);
      CHECK(vctrsn_matches_add(m, 99, 0, 99, 0) == 0,
            "fails at realloc %d of %d", k, arrays);
      CHECK(m->failed == 1, "failed set at realloc %d", k);
      CHECK(m->count == 64 && m->capacity == 64,
            "realloc %d: count %zu capacity %zu", k, m->count, m->capacity);
      CHECK(m->ids[63] == 63 && m->from[63] == 63.0 && m->to[63] == 64.0,
            "realloc %d: matches kept", k);
      if (with) {
        CHECK(m->inputs[63] == 64 && m->flags[63] == 3,
              "realloc %d: inputs and flags kept", k);
      }
      vctrsn_matches_free(m);
    }
  }
  alloc_reset(-1);
}

static void test_matches_handler(void) {
  vctrsn_matches_t *m = vctrsn_matches_new(0, 0, 2);
  CHECK(vctrsn_matches_handler(1, 0, 1, 0, m) == 0, "continue");
  m->first_only = 1;
  CHECK(vctrsn_matches_handler(2, 0, 2, 0, m) == 1, "stop after first");
  m->first_only = 0;
  CHECK(vctrsn_matches_handler(3, 0, 3, 0, m) == 1 && m->failed,
        "stop when full");
  CHECK(m->count == 2 && m->ids[0] == 1 && m->ids[1] == 2, "two kept");
  vctrsn_matches_free(m);
}

/* ---- scans through the handler ------------------------------------------ */

typedef struct {
  unsigned id;
  double from, to;
} match_t;

static int match_cmp(const void *a, const void *b) {
  const match_t *x = a, *y = b;
  if (x->to != y->to) return x->to < y->to ? -1 : 1;
  if (x->id != y->id) return x->id < y->id ? -1 : 1;
  if (x->from != y->from) return x->from < y->from ? -1 : 1;
  return 0;
}

/* Literal patterns with HS_FLAG_SOM_LEFTMOST, matched as Vectorscan
   reports them: every occurrence, overlapping ones too, with its start. */
static const char *literals[] = {"ab", "aba", "bb", "cab", "a"};
#define NLIT (sizeof(literals) / sizeof(literals[0]))

static size_t naive(const char *s, size_t n, match_t *out) {
  size_t k = 0;
  for (size_t p = 0; p < NLIT; p++) {
    size_t len = strlen(literals[p]);
    for (size_t i = 0; i + len <= n; i++) {
      if (memcmp(s + i, literals[p], len) == 0) {
        out[k].id = (unsigned)p + 10;
        out[k].from = (double)i;
        out[k].to = (double)(i + len);
        k++;
      }
    }
  }
  return k;
}

static void test_scans(void) {
  unsigned ids[NLIT], flags[NLIT];
  for (size_t p = 0; p < NLIT; p++) {
    ids[p] = (unsigned)p + 10;
    flags[p] = HS_FLAG_SOM_LEFTMOST;
  }
  hs_database_t *db = NULL;
  hs_compile_error_t *err = NULL;
  if (hs_compile_multi(literals, flags, ids, NLIT, HS_MODE_BLOCK, NULL, &db,
                       &err) != HS_SUCCESS) {
    CHECK(0, "compile: %s", err ? err->message : "?");
    hs_free_compile_error(err);
    return;
  }
  hs_scratch_t *scratch = NULL;
  CHECK(hs_alloc_scratch(db, &scratch) == HS_SUCCESS, "scratch");

  srand(2);
  char s[300];
  match_t want[300 * NLIT], got[300 * NLIT];
  for (int t = 0; t < 2000; t++) {
    size_t n = (size_t)(rand() % 300);
    for (size_t i = 0; i < n; i++) s[i] = "abc"[rand() % 3];

    /* every match, tagged with its input; a small max forces growth */
    vctrsn_matches_t *m = vctrsn_matches_new(1, 1, SIZE_MAX);
    m->input = t + 1;
    hs_error_t e = hs_scan(db, s, (unsigned)n, 0, scratch,
                           vctrsn_matches_handler, m);
    CHECK(e == HS_SUCCESS, "scan %d: %d", t, e);
    size_t nw = naive(s, n, want);
    CHECK(m->count == nw, "scan %d: %zu matches, want %zu", t, m->count, nw);
    if (m->count == nw) {
      for (size_t k = 0; k < nw; k++) {
        got[k].id = (unsigned)m->ids[k];
        got[k].from = m->from[k];
        got[k].to = m->to[k];
        CHECK(m->inputs[k] == t + 1, "scan %d: input tag", t);
        CHECK(m->flags[k] == 0, "scan %d: flags", t);
      }
      qsort(got, nw, sizeof(match_t), match_cmp);
      qsort(want, nw, sizeof(match_t), match_cmp);
      size_t same = 0;
      while (same < nw && match_cmp(&got[same], &want[same]) == 0) same++;
      CHECK(same == nw, "scan %d: match %zu is id %u [%g, %g), want %u [%g, %g)",
            t, same, got[same].id, got[same].from, got[same].to,
            want[same].id, want[same].from, want[same].to);
    }
    vctrsn_matches_free(m);

    /* first_only: one match, the earliest end, and the scan stopped */
    m = vctrsn_matches_new(0, 0, SIZE_MAX);
    m->first_only = 1;
    e = hs_scan(db, s, (unsigned)n, 0, scratch, vctrsn_matches_handler, m);
    if (nw == 0) {
      CHECK(e == HS_SUCCESS && m->count == 0, "scan %d: no match", t);
    } else {
      CHECK(e == HS_SCAN_TERMINATED, "scan %d: terminated, %d", t, e);
      CHECK(m->count == 1 && m->to[0] == want[0].to,
            "scan %d: first match ends at %g, want %g", t,
            m->count ? m->to[0] : -1.0, want[0].to);
    }
    vctrsn_matches_free(m);

    /* a full buffer stops the scan with `failed` set */
    if (nw > 3) {
      m = vctrsn_matches_new(0, 0, 3);
      e = hs_scan(db, s, (unsigned)n, 0, scratch, vctrsn_matches_handler, m);
      CHECK(e == HS_SCAN_TERMINATED && m->failed && m->count == 3,
            "scan %d: stopped when full", t);
      vctrsn_matches_free(m);
    }
    if (failures > 20) break;
  }
  hs_free_scratch(scratch);
  hs_free_database(db);
}

int main(void) {
  test_utf8();
  test_matches_growth();
  test_matches_max();
  test_matches_alloc_failure();
  test_matches_handler();
  test_scans();
  if (failures) {
    fprintf(stderr, "%d check(s) failed\n", failures);
    return 1;
  }
  printf("ctest: all checks passed\n");
  return 0;
}
