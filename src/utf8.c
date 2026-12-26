/* Scan subjects: what a character vector's elements are as bytes, and the
   UTF-8 check that runs before Vectorscan or PCRE2 sees them (#35).

   This is a pre-pass. It runs before a scan allocates anything of its own,
   and every R call that can raise an error (translation, the error itself)
   happens here, so no malloc()ed buffer is ever live across one (#56). */

#include <R.h>
#include <Rinternals.h>
#include <limits.h>
#include <string.h>

#include "vectorscan.h"

/* The 0-based offset of the first byte of `s` that is not part of valid
   UTF-8, or `n` if all of it is valid. Valid means RFC 3629, as R's
   validUTF8() has it: no overlong forms, no surrogates (U+D800 to U+DFFF),
   nothing past U+10FFFF, no 5- or 6-byte forms. An offset into a truncated
   or broken sequence is that of the sequence's lead byte. */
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

/* Raised by stop_invalid_utf8() (R/utf8.R), with the class
   vectorscan_error_invalid_utf8. It does not return. */
static void stop_invalid_utf8(SEXP index, R_xlen_t byte, SEXP arg,
                              SEXP check) {
  SEXP byte_s = PROTECT(Rf_ScalarReal((double)byte));
  SEXP call = PROTECT(Rf_lang5(Rf_install("stop_invalid_utf8"), index, byte_s,
                               arg, check));
  SEXP name = PROTECT(Rf_mkString("vectorscan"));
  SEXP ns = PROTECT(R_FindNamespace(name));
  Rf_eval(call, ns);
  UNPROTECT(4);
}

/* The elements of `x` as the bytes a scan reads, in a character vector
   whose element i is scanned as CHAR() and LENGTH() of element i, with no
   translation left to do:

   - NA stays NA, and ASCII stays as it is;
   - UTF-8 (declared, or native in a UTF-8 locale) stays as it is;
   - "bytes" strings are their bytes, never translated;
   - latin1, and native strings in another locale, are translated to UTF-8.

   With `check` other than "none", every element must then be valid UTF-8,
   or the call fails with vectorscan_error_invalid_utf8 naming every bad
   element; a valid "bytes" element is then marked UTF-8, so that PCRE2's
   translateCharUTF8() takes it as it is. `x` itself is returned when no
   element changes. */
SEXP vctrsn_prepare_subjects(SEXP x, SEXP check, SEXP arg) {
  if (TYPEOF(x) != STRSXP) {
    Rf_error("Internal error: subjects must be a character vector.");
  }
  int checking = strcmp(CHAR(STRING_ELT(check, 0)), "none") != 0;
  R_xlen_t n = XLENGTH(x);

  SEXP out = x;
  SEXP bad = R_NilValue;
  R_xlen_t nbad = 0;
  R_xlen_t first_byte = 0;
  PROTECT_INDEX out_index, bad_index;
  PROTECT_WITH_INDEX(out, &out_index);
  PROTECT_WITH_INDEX(bad, &bad_index);

  for (R_xlen_t i = 0; i < n; ++i) {
    SEXP element = STRING_ELT(x, i);
    if (element == NA_STRING || Rf_charIsASCII(element)) {
      continue;
    }

    const void *vmax = vmaxget();
    SEXP replacement = R_NilValue;
    PROTECT_INDEX replacement_index;
    PROTECT_WITH_INDEX(replacement, &replacement_index);
    const char *bytes;
    size_t length;
    int is_bytes = Rf_getCharCE(element) == CE_BYTES;
    if (is_bytes || Rf_charIsUTF8(element)) {
      bytes = CHAR(element);
      length = (size_t)LENGTH(element);
    } else {
      bytes = Rf_translateCharUTF8(element);
      length = strlen(bytes);
      replacement = Rf_mkCharLenCE(bytes, (int)length, CE_UTF8);
      REPROTECT(replacement, replacement_index);
    }

    if (checking) {
      size_t at = vctrsn_utf8_invalid_at((const unsigned char *)bytes, length);
      if (at < length) {
        if (bad == R_NilValue) {
          bad = Rf_allocVector(LGLSXP, n);
          REPROTECT(bad, bad_index);
          memset(LOGICAL(bad), 0, (size_t)n * sizeof(int));
          first_byte = (R_xlen_t)at + 1;
        }
        LOGICAL(bad)[i] = 1;
        nbad++;
      } else if (is_bytes) {
        replacement = Rf_mkCharLenCE(bytes, (int)length, CE_UTF8);
        REPROTECT(replacement, replacement_index);
      }
    }

    if (replacement != R_NilValue) {
      if (out == x) {
        out = Rf_allocVector(STRSXP, n);
        REPROTECT(out, out_index);
        for (R_xlen_t k = 0; k < n; ++k) {
          SET_STRING_ELT(out, k, STRING_ELT(x, k));
        }
      }
      SET_STRING_ELT(out, i, replacement);
    }
    UNPROTECT(1);
    vmaxset(vmax);
  }

  if (nbad > 0) {
    SEXP index = PROTECT(Rf_allocVector(REALSXP, nbad));
    R_xlen_t k = 0;
    for (R_xlen_t i = 0; i < n; ++i) {
      if (LOGICAL(bad)[i]) {
        REAL(index)[k++] = (double)(i + 1);
      }
    }
    stop_invalid_utf8(index, first_byte, arg, check);
    UNPROTECT(1);
  }

  UNPROTECT(2);
  return out;
}
