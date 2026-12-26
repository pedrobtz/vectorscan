/* fuzz_scan: Vectorscan's block, stream and vectored modes against each
   other, on input the fuzzer chooses (roadmap Stage 4c, #31).

   A fixed set of trusted patterns is compiled once, in each of the three
   modes. Each input is a subject and a list of cuts:

     byte 0          bits 0 to 3: the number of cuts, k
                     bits 4 to 6: how the stream is carried across each
                     cut: 1 compressed and expanded into a new stream,
                     2 copied, 3 copied onto a fresh stream with
                     hs_reset_and_copy_stream(), 4 compressed and expanded
                     onto a fresh stream with hs_reset_and_expand_stream(),
                     anything else as it is
                     bit 7: end the stream with hs_reset_stream() rather
                     than hs_close_stream()
     bytes 1 to k    the lengths of the first k pieces (each clamped to
                     what is left of the subject)
     the rest        the subject; the last piece is whatever the cuts
                     leave

   The subject is scanned whole in block mode, piece by piece in stream
   mode (hs_scan_stream() per piece, then hs_close_stream(), the stream
   carried across the cuts as the header says), and as the
   pieces in vectored mode. All three must report the same matches: the
   same pattern ids and end offsets, and the same start offsets for the
   patterns with HS_FLAG_SOM_LEFTMOST. A difference aborts, which
   libFuzzer reports as a finding. The one difference allowed is #60's
   (upstream VectorCamp/vectorscan#452): stream and vectored mode can
   report a match of block mode's again, at an end offset within one byte
   of a cut or of the end of the subject, and the stream only in a later
   call; see agree(). -DFUZZ_SCAN_STRICT allows nothing, to see #60. The UTF-8 patterns (HS_FLAG_UTF8) only
   see subjects that vctrsn_utf8_invalid_at() accepts, as in the package
   (design D8): Vectorscan's results on invalid UTF-8 are undefined.

   Matches are collected with the package's own vctrsn_matches_handler()
   (src/core.c), so the fuzzer drives that too.

   Serialized databases are not fuzzed: they are trusted input (design
   D9).

   Built with -DFUZZ_SCAN_BREAK, the stream scan skips the first byte of
   every piece after the first, a cut moved by one byte; the harness then
   finds a difference within seconds, which shows the comparison is live. */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "core.h"
#include "hs_compile.h"
#include "hs_runtime.h"

typedef struct {
  const char *expression;
  unsigned int flags;
} pattern_t;

#define SOM HS_FLAG_SOM_LEFTMOST

/* Patterns chosen to reach Vectorscan's engines: literals (FDR, HWLM),
   anchored and end-anchored patterns, classes and bounded repeats (LimEx
   NFAs, Castle), unbounded repeats, start of match (SOM), case folding,
   multi-line anchors and word boundaries. */
static const pattern_t bytes_patterns[] = {
    {"foo", 0},
    {"abc", SOM},
    {"a[bc]+d", SOM},
    {"^xyz", 0},
    {"x.{3,10}y", HS_FLAG_DOTALL},
    {"(ab|cd)*ef", 0},
    {"\\d{2}-\\d", SOM},
    {"[^\\n]{20}", 0},
    {"\\bword\\b", HS_FLAG_CASELESS},
    {"^line$", HS_FLAG_MULTILINE},
    {"a.*b.*c", 0},
    {"hello", HS_FLAG_CASELESS | SOM},
    {"(?:ab){3,}", 0},
    {"[a-f]{5}z", SOM},
    {"\\x00\\xff", 0},
    {"q{40,}", 0},
    {"end$", 0},
    {"zz", HS_FLAG_SINGLEMATCH},
    {"[0-9a-f]{8}-[0-9a-f]{4}", 0},
    {"(?i)get /[a-z]+ http", SOM},
    {"k[a-z]{30,60}m", 0},
    {"(foo|bar)\\d{15,30}", 0},
    {"z[xy]{8,}w", SOM},
    {"[a-c]+d[a-c]{3,5}e", SOM},
    {"t(?:ab|c){20,40}u", 0},
    {"\\s{50,100}z", 0},
    {"r.{5,9}s.{20}", SOM},
    {"(a|b)[^c]*c{2,}d", SOM},
    {"foo[a-z]{20,30}", 0},
    {"bar[a-z]{25,35}", 0},
    {"x.{0,12}y.{0,12}z.{0,12}w.{0,12}v.{0,12}u", HS_FLAG_DOTALL},
    {"(?:a|bc|def){4,9}[^a-f]{3}g", 0},
    /* #60's shapes: an ordinary match and an end-anchored or word-boundary
       one at the same end, which stream and vectored mode repeat at a cut
       or the end. */
    {"c|c$", 0},
    {"ab|b\\b", 0},
    {"g|hg$", SOM},
    {"e$", HS_FLAG_MULTILINE},
};

static const pattern_t utf8_patterns[] = {
    {"\xc3\xa9+", HS_FLAG_UTF8},                     /* é+ */
    {"[^A-Za-z]{2}", HS_FLAG_UTF8},                  /* upstream #420 */
    {"\\w+\xc3\xbc", HS_FLAG_UTF8 | HS_FLAG_UCP},    /* \w+ü */
    {"\xe6\x97\xa5\xe6\x9c\xac", HS_FLAG_UTF8 | SOM}, /* 日本 */
    {".{2}\xe2\x82\xac", HS_FLAG_UTF8 | HS_FLAG_DOTALL}, /* .{2}€ */
    {"[\\x{100}-\\x{10FFFF}]{3}", HS_FLAG_UTF8},
    {"\\p{L}{4}", HS_FLAG_UTF8 | HS_FLAG_UCP},
    {"[^\\x00-\\x7f]{2}x", HS_FLAG_UTF8 | SOM},
    {"stra\xc3\x9f" "e", HS_FLAG_UTF8 | HS_FLAG_CASELESS}, /* straße */
};

#define NPATTERNS(x) (sizeof(x) / sizeof((x)[0]))

typedef struct {
  const pattern_t *patterns;
  unsigned int n;
  hs_database_t *block, *stream, *vectored;
  hs_scratch_t *scratch; /* fits all three */
} set_t;

static set_t sets[2];

static hs_database_t *compile_one(const pattern_t *p, unsigned int n,
                                  unsigned int mode) {
  const char *expressions[64];
  unsigned int flags[64], ids[64];
  for (unsigned int i = 0; i < n; i++) {
    expressions[i] = p[i].expression;
    flags[i] = p[i].flags;
    ids[i] = i;
  }
  hs_database_t *db = NULL;
  hs_compile_error_t *err = NULL;
  if (hs_compile_multi(expressions, flags, ids, n, mode, NULL, &db, &err) !=
      HS_SUCCESS) {
    fprintf(stderr, "fuzz_scan: pattern %d (%s) does not compile in mode %u: %s\n",
            err ? err->expression : -1,
            err && err->expression >= 0 ? p[err->expression].expression : "?",
            mode, err ? err->message : "?");
    abort();
  }
  return db;
}

static void compile_set(set_t *s, const pattern_t *p, unsigned int n) {
  s->patterns = p;
  s->n = n;
  s->block = compile_one(p, n, HS_MODE_BLOCK);
  s->stream = compile_one(p, n, HS_MODE_STREAM | HS_MODE_SOM_HORIZON_LARGE);
  s->vectored = compile_one(p, n, HS_MODE_VECTORED);
  s->scratch = NULL;
  if (hs_alloc_scratch(s->block, &s->scratch) != HS_SUCCESS ||
      hs_alloc_scratch(s->stream, &s->scratch) != HS_SUCCESS ||
      hs_alloc_scratch(s->vectored, &s->scratch) != HS_SUCCESS) {
    fprintf(stderr, "fuzz_scan: scratch allocation failed\n");
    abort();
  }
}

int LLVMFuzzerInitialize(int *argc, char ***argv) {
  (void)argc;
  (void)argv;
  compile_set(&sets[0], bytes_patterns, NPATTERNS(bytes_patterns));
  compile_set(&sets[1], utf8_patterns, NPATTERNS(utf8_patterns));
  return 0;
}

typedef struct {
  unsigned int id;
  unsigned long long from, to;
  unsigned int call; /* the stream call that reported it; not compared */
} match_t;

static int match_cmp(const void *a, const void *b) {
  const match_t *x = a, *y = b;
  if (x->to != y->to) return x->to < y->to ? -1 : 1;
  if (x->id != y->id) return x->id < y->id ? -1 : 1;
  if (x->from != y->from) return x->from < y->from ? -1 : 1;
  return 0;
}

/* The collected matches, sorted by end, id and start, with the start
   offset kept only where the pattern asks for it (without
   HS_FLAG_SOM_LEFTMOST it is unspecified). `calls`, when given, holds
   the match count after each stream call, so that each match is tagged
   with the call that reported it. `*n` is set to how many there are. */
static match_t *sorted(const set_t *s, const vctrsn_matches_t *m,
                       const size_t *calls, unsigned int ncalls, size_t *n) {
  match_t *out = malloc((m->count ? m->count : 1) * sizeof(match_t));
  if (out == NULL) abort();
  unsigned int call = 0;
  for (size_t k = 0; k < m->count; k++) {
    while (calls != NULL && call + 1 < ncalls && k >= calls[call]) call++;
    out[k].id = (unsigned int)m->ids[k];
    out[k].to = (unsigned long long)m->to[k];
    out[k].from = out[k].id < s->n && (s->patterns[out[k].id].flags & SOM)
                      ? (unsigned long long)m->from[k]
                      : 0;
    out[k].call = call;
  }
  qsort(out, m->count, sizeof(match_t), match_cmp);
  *n = m->count;
  return out;
}

/* Whether stream or vectored mode's matches `b` agree with block mode's
   `a`. Every match of `a` must be in `b`. Beyond them, `b` may hold #60's
   repeats (upstream VectorCamp/vectorscan#452): another copy of an (id,
   end) that `a` has, ending at a cut or the end of the subject or one
   byte before (`bounds`). Under HS_FLAG_SOM_LEFTMOST the copies can start
   in different places, and block mode's start is the smallest, so the
   first copies, in start order, must be block mode's. With `calls`, a
   stream's, no call may report an (id, end) twice: a repeat comes from a
   later call. Built with -DFUZZ_SCAN_STRICT, no repeat is allowed. */
static int agree(const match_t *a, size_t na, const match_t *b, size_t nb,
                 const unsigned long long *bounds, unsigned int nbounds,
                 int calls) {
  size_t i = 0, j = 0;
  while (i < na || j < nb) {
    const match_t *key = i < na && (j >= nb || match_cmp(&a[i], &b[j]) <= 0)
                             ? &a[i]
                             : &b[j];
    unsigned int id = key->id;
    unsigned long long to = key->to;
    size_t ia = i, jb = j;
    while (i < na && a[i].id == id && a[i].to == to) i++;
    while (j < nb && b[j].id == id && b[j].to == to) j++;
    size_t ca = i - ia, cb = j - jb;
    if (cb < ca) return 0; /* a match missing */
    for (size_t k = 0; k < ca; k++) {
      if (a[ia + k].from != b[jb + k].from) return 0;
    }
    if (cb == ca) continue;
#ifdef FUZZ_SCAN_STRICT
    (void)bounds;
    (void)nbounds;
    (void)calls;
    return 0;
#else
    if (ca == 0) return 0; /* not block mode's at all */
    int near = 0;
    for (unsigned int k = 0; k < nbounds; k++) {
      if (to == bounds[k] || to + 1 == bounds[k]) near = 1;
    }
    if (!near) return 0;
    if (calls) {
      for (size_t x = jb; x < j; x++) {
        for (size_t y = x + 1; y < j; y++) {
          if (b[x].call == b[y].call) return 0;
        }
      }
    }
#endif
  }
  return 1;
}

static vctrsn_matches_t *new_matches(void) {
  vctrsn_matches_t *m = vctrsn_matches_new(0, 0, SIZE_MAX);
  if (m == NULL) abort();
  return m;
}

static void check(hs_error_t e, const char *what) {
  if (e != HS_SUCCESS) {
    fprintf(stderr, "fuzz_scan: %s returned %d\n", what, e);
    abort();
  }
}

static void report(const char *mode, const set_t *s, const match_t *a,
                   size_t na, const match_t *b, size_t nb) {
  fprintf(stderr, "fuzz_scan: block and %s mode differ (%s patterns): %zu "
                  "and %zu matches\n",
          mode, s == &sets[0] ? "byte" : "UTF-8", na, nb);
  size_t n = na > nb ? na : nb;
  for (size_t k = 0; k < n && k < 40; k++) {
    char left[64] = "-", right[64] = "-";
    if (k < na)
      snprintf(left, sizeof(left), "id %u [%llu, %llu)", a[k].id, a[k].from,
               a[k].to);
    if (k < nb)
      snprintf(right, sizeof(right), "id %u [%llu, %llu)", b[k].id,
               b[k].from, b[k].to);
    fprintf(stderr, "  %-32s %-32s%s\n", left, right,
            (k < na && k < nb && match_cmp(&a[k], &b[k]) == 0) ? "" : "  <--");
  }
}

/* A stream with the same state as `st`, which is closed without
   reporting anything, made as byte 0 of the input says (`how`, 1 to 4). */
static hs_stream_t *carry(const set_t *s, hs_stream_t *st, int how) {
  hs_stream_t *next = NULL;
  if (how == 1 || how == 4) {
    size_t need = 0;
    if (hs_compress_stream(st, NULL, 0, &need) != HS_INSUFFICIENT_SPACE) {
      fprintf(stderr, "fuzz_scan: hs_compress_stream() did not size\n");
      abort();
    }
    char *buf = malloc(need ? need : 1);
    size_t used = 0;
    if (buf == NULL) abort();
    check(hs_compress_stream(st, buf, need, &used), "hs_compress_stream");
    if (how == 1) {
      check(hs_expand_stream(s->stream, &next, buf, used), "hs_expand_stream");
    } else {
      check(hs_open_stream(s->stream, 0, &next), "hs_open_stream");
      check(hs_reset_and_expand_stream(next, buf, used, NULL, NULL, NULL),
            "hs_reset_and_expand_stream");
    }
    free(buf);
  } else if (how == 2) {
    check(hs_copy_stream(&next, st), "hs_copy_stream");
  } else {
    check(hs_open_stream(s->stream, 0, &next), "hs_open_stream");
    check(hs_reset_and_copy_stream(next, st, NULL, NULL, NULL),
          "hs_reset_and_copy_stream");
  }
  check(hs_close_stream(st, NULL, NULL, NULL), "hs_close_stream");
  return next;
}

static void scan_set(const set_t *s, const char *subject, size_t n,
                     const char **pieces, const unsigned int *lengths,
                     unsigned int npieces, int how, int end_by_reset) {
  vctrsn_matches_t *block = new_matches();
  check(hs_scan(s->block, subject, (unsigned int)n, 0, s->scratch,
                vctrsn_matches_handler, block),
        "hs_scan");

  vctrsn_matches_t *stream = new_matches();
  size_t calls[17]; /* the match count after each stream call */
  hs_stream_t *st = NULL;
  check(hs_open_stream(s->stream, 0, &st), "hs_open_stream");
  for (unsigned int i = 0; i < npieces; i++) {
    const char *p = pieces[i];
    unsigned int len = lengths[i];
#ifdef FUZZ_SCAN_BREAK
    if (i > 0 && len > 0) {
      p++;
      len--;
    }
#endif
    check(hs_scan_stream(st, p, len, 0, s->scratch, vctrsn_matches_handler,
                         stream),
          "hs_scan_stream");
    calls[i] = stream->count;
    if (how >= 1 && how <= 4 && i + 1 < npieces) st = carry(s, st, how);
  }
  if (end_by_reset) {
    /* reports the end-of-data matches as a close does */
    check(hs_reset_stream(st, 0, s->scratch, vctrsn_matches_handler, stream),
          "hs_reset_stream");
    check(hs_close_stream(st, NULL, NULL, NULL), "hs_close_stream");
  } else {
    check(hs_close_stream(st, s->scratch, vctrsn_matches_handler, stream),
          "hs_close_stream");
  }
  calls[npieces] = stream->count;

  vctrsn_matches_t *vectored = new_matches();
  check(hs_scan_vector(s->vectored, pieces, lengths, npieces, 0, s->scratch,
                       vctrsn_matches_handler, vectored),
        "hs_scan_vector");

  /* Where the pieces end: every cut, and the end of the subject. */
  unsigned long long bounds[16];
  unsigned long long at = 0;
  for (unsigned int i = 0; i < npieces; i++) {
    at += lengths[i];
    bounds[i] = at;
  }

  size_t na, nb, nc;
  match_t *a = sorted(s, block, NULL, 0, &na);
  match_t *b = sorted(s, stream, calls, npieces + 1, &nb);
  match_t *c = sorted(s, vectored, NULL, 0, &nc);
  int bad = 0;
  if (!agree(a, na, b, nb, bounds, npieces, 1)) {
    report("stream", s, a, na, b, nb);
    bad = 1;
  }
  if (!agree(a, na, c, nc, bounds, npieces, 0)) {
    report("vectored", s, a, na, c, nc);
    bad = 1;
  }
  free(a);
  free(b);
  free(c);
  vctrsn_matches_free(block);
  vctrsn_matches_free(stream);
  vctrsn_matches_free(vectored);
  if (bad) abort();
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  if (size == 0) return 0;
  unsigned int k = data[0] & 15;
  int how = (data[0] >> 4) & 7;
  int end_by_reset = (data[0] & 0x80) != 0;
  if (size < 1 + (size_t)k) return 0;
  const char *subject = (const char *)data + 1 + k;
  size_t n = size - 1 - k;

  const char *pieces[16];
  unsigned int lengths[16];
  size_t at = 0;
  for (unsigned int i = 0; i < k; i++) {
    size_t len = data[1 + i];
    if (len > n - at) len = n - at;
    pieces[i] = subject + at;
    lengths[i] = (unsigned int)len;
    at += len;
  }
  pieces[k] = subject + at;
  lengths[k] = (unsigned int)(n - at);

  scan_set(&sets[0], subject, n, pieces, lengths, k + 1, how, end_by_reset);
  if (vctrsn_utf8_invalid_at((const unsigned char *)subject, n) == n) {
    scan_set(&sets[1], subject, n, pieces, lengths, k + 1, how, end_by_reset);
  }
  return 0;
}
