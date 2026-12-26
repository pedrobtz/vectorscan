/* The R-free core (core.h): the UTF-8 check and the match buffers.

   No R and no Vectorscan headers here: tools/ctest/ and tools/fuzz/ build
   this file without R. */

#include <stdlib.h>

#include "core.h"

size_t vctrsn_utf8_invalid_at(const unsigned char *s, size_t n) {
  size_t i = 0;
  while (i < n) {
    unsigned char c = s[i];
    if (c < 0x80) {
      i++;
      continue;
    }

    size_t len;
    unsigned char lo = 0x80, hi = 0xBF; /* range of the second byte */
    if (c >= 0xC2 && c <= 0xDF) {
      len = 2;
    } else if (c == 0xE0) {
      len = 3;
      lo = 0xA0;
    } else if (c >= 0xE1 && c <= 0xEC) {
      len = 3;
    } else if (c == 0xED) {
      len = 3;
      hi = 0x9F;
    } else if (c >= 0xEE && c <= 0xEF) {
      len = 3;
    } else if (c == 0xF0) {
      len = 4;
      lo = 0x90;
    } else if (c >= 0xF1 && c <= 0xF3) {
      len = 4;
    } else if (c == 0xF4) {
      len = 4;
      hi = 0x8F;
    } else {
      return i; /* a continuation byte, C0, C1 or F5 to FF */
    }

    /* An offset into a truncated or broken sequence is that of its lead
       byte. */
    if (n - i < len) {
      return i;
    }
    if (s[i + 1] < lo || s[i + 1] > hi) {
      return i;
    }
    for (size_t k = 2; k < len; ++k) {
      if (s[i + k] < 0x80 || s[i + k] > 0xBF) {
        return i;
      }
    }
    i += len;
  }
  return n;
}

vctrsn_matches_t *vctrsn_matches_new(int with_inputs, int with_flags,
                                     size_t max) {
  vctrsn_matches_t *m = (vctrsn_matches_t *)calloc(1, sizeof(*m));
  if (m == NULL) {
    return NULL;
  }
  m->with_inputs = with_inputs;
  m->with_flags = with_flags;
  m->max = max;
  return m;
}

void vctrsn_matches_free(vctrsn_matches_t *m) {
  if (m == NULL) {
    return;
  }
  free(m->inputs);
  free(m->ids);
  free(m->from);
  free(m->to);
  free(m->flags);
  free(m);
}

/* Called from the match handler: no R API here. */
int vctrsn_matches_grow(vctrsn_matches_t *m) {
  if (m->capacity >= m->max) {
    return 0;
  }
  size_t capacity = m->capacity == 0 ? 64 : m->capacity * 2;
  if (capacity > m->max || capacity < m->capacity) {
    capacity = m->max;
  }
  int *ids = realloc(m->ids, capacity * sizeof(int));
  if (ids == NULL) return 0;
  m->ids = ids;
  double *from = realloc(m->from, capacity * sizeof(double));
  if (from == NULL) return 0;
  m->from = from;
  double *to = realloc(m->to, capacity * sizeof(double));
  if (to == NULL) return 0;
  m->to = to;
  if (m->with_inputs) {
    int *inputs = realloc(m->inputs, capacity * sizeof(int));
    if (inputs == NULL) return 0;
    m->inputs = inputs;
  }
  if (m->with_flags) {
    int *flags = realloc(m->flags, capacity * sizeof(int));
    if (flags == NULL) return 0;
    m->flags = flags;
  }
  m->capacity = capacity;
  return 1;
}

/* Called from the match handler: no R API here. */
int vctrsn_matches_add(vctrsn_matches_t *m, unsigned int id,
                       unsigned long long from, unsigned long long to,
                       unsigned int flags) {
  if (m->count == m->capacity && !vctrsn_matches_grow(m)) {
    m->failed = 1;
    return 0;
  }
  size_t k = m->count++;
  m->ids[k] = (int)id;
  m->from[k] = (double)from;
  m->to[k] = (double)to;
  if (m->with_inputs) {
    m->inputs[k] = m->input;
  }
  if (m->with_flags) {
    m->flags[k] = (int)flags;
  }
  return 1;
}

int vctrsn_matches_handler(unsigned int id, unsigned long long from,
                           unsigned long long to, unsigned int flags,
                           void *context) {
  vctrsn_matches_t *m = (vctrsn_matches_t *)context;
  if (!vctrsn_matches_add(m, id, from, to, flags)) {
    return 1;
  }
  return m->first_only;
}
