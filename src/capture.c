/* PCRE2, the engine behind hs_capture(). Built only when configure found a
   PCRE2 (system or vendored); see .agents/capture-groups.md. */

#define R_NO_REMAP
#include <R.h>
#include <Rinternals.h>
#include <stdlib.h>
#include <string.h>

/* Raises the condition the R function `fun` (R/errors.R) makes of `arg`,
   or of nothing when `arg` is NULL. It does not return. */
static void call_r_stop(const char *fun, SEXP arg) {
  SEXP call = PROTECT(arg == NULL ? Rf_lang1(Rf_install(fun))
                                  : Rf_lang2(Rf_install(fun), arg));
  SEXP name = PROTECT(Rf_mkString("vectorscan"));
  SEXP ns = PROTECT(R_FindNamespace(name));
  Rf_eval(call, ns);
  UNPROTECT(3);
}

#ifdef HAVE_PCRE2

#ifndef PCRE2_CODE_UNIT_WIDTH
#define PCRE2_CODE_UNIT_WIDTH 8
#endif
#include <pcre2.h>

/* list(version = "10.48 2026-...", jit = TRUE/FALSE, source = "system" or
   "vendored"). `jit` is whether this PCRE2 was built with JIT support; a
   pattern can still fall back to the interpreter at run time. */
SEXP vctrsn_pcre2_info(void) {
  char version[64] = "";
  pcre2_config(PCRE2_CONFIG_VERSION, version);
  uint32_t jit = 0;
  pcre2_config(PCRE2_CONFIG_JIT, &jit);

  SEXP out = PROTECT(Rf_allocVector(VECSXP, 3));
  SEXP names = PROTECT(Rf_allocVector(STRSXP, 3));
  SET_STRING_ELT(names, 0, Rf_mkChar("version"));
  SET_STRING_ELT(names, 1, Rf_mkChar("jit"));
  SET_STRING_ELT(names, 2, Rf_mkChar("source"));
  Rf_setAttrib(out, R_NamesSymbol, names);
  SET_VECTOR_ELT(out, 0, Rf_mkString(version));
  SET_VECTOR_ELT(out, 1, Rf_ScalarLogical(jit != 0));
#ifdef VCTRSN_PCRE2_VENDORED
  SET_VECTOR_ELT(out, 2, Rf_mkString("vendored"));
#else
  SET_VECTOR_ELT(out, 2, Rf_mkString("system"));
#endif
  UNPROTECT(2);
  return out;
}

/* -- compiled patterns ------------------------------------------------------ */

static void pcre2_code_finalizer(SEXP xptr) {
  pcre2_code *code = (pcre2_code *)R_ExternalPtrAddr(xptr);
  if (code != NULL) {
    pcre2_code_free(code);
    R_ClearExternalPtr(xptr);
  }
}

/* Raised by stop_invalid_handle() (R/errors.R), so that the error carries
   the class vectorscan_error_invalid_handle. It does not return. */
static void stop_invalid_handle(const char *what) {
  SEXP text = PROTECT(Rf_mkString(what));
  call_r_stop("stop_invalid_handle", text);
  UNPROTECT(1);
}

/* A malloc() for PCRE2 failed: vectorscan_error_nomem, the class of
   Vectorscan's HS_NOMEM (stop_native_error() in R/errors.R). */
static void stop_nomem(const char *operation) {
  SEXP code = PROTECT(Rf_ScalarInteger(-2));
  SEXP op = PROTECT(Rf_mkString(operation));
  SEXP call = PROTECT(Rf_lang3(Rf_install("stop_native_error"), code, op));
  SEXP name = PROTECT(Rf_mkString("vectorscan"));
  SEXP ns = PROTECT(R_FindNamespace(name));
  Rf_eval(call, ns);
  UNPROTECT(5);
}

/* pcre2_compile() refused the pattern: vectorscan_error_compile, with the
   offset and PCRE2's message (stop_pcre2_compile_error() in R/errors.R). */
static void stop_pcre2_compile_error(PCRE2_SIZE offset, const char *reason) {
  SEXP offset_s = PROTECT(Rf_ScalarInteger((int)offset));
  SEXP reason_s = PROTECT(Rf_mkString(reason));
  SEXP call = PROTECT(Rf_lang3(Rf_install("stop_pcre2_compile_error"),
                               offset_s, reason_s));
  SEXP name = PROTECT(Rf_mkString("vectorscan"));
  SEXP ns = PROTECT(R_FindNamespace(name));
  Rf_eval(call, ns);
  UNPROTECT(5);
}

static pcre2_code *pcre2_code_addr(SEXP xptr) {
  if (TYPEOF(xptr) != EXTPTRSXP) {
    Rf_error("Internal error: PCRE2 pattern pointer is invalid.");
  }
  pcre2_code *code = (pcre2_code *)R_ExternalPtrAddr(xptr);
  if (code == NULL) {
    stop_invalid_handle("PCRE2 pattern");
  }
  return code;
}

/* Compile `pattern` (a UTF-8 string) as base R's regexec(perl = TRUE) does:
   PCRE2_UTF without PCRE2_UCP. JIT-compile it when this PCRE2 can; a JIT
   failure only means the interpreter runs instead.

   Returns list(ptr, names, jit): `names` has one entry per capture group,
   "" for unnamed groups.

   The external pointer is made, empty, before pcre2_compile() mallocs the
   code, so that no later R allocation can fail with the code unowned
   (#81, design 5.3). */
SEXP vctrsn_pcre2_compile(SEXP pattern, SEXP use_jit) {
  SEXP xptr = PROTECT(R_MakeExternalPtr(NULL, R_NilValue, R_NilValue));
  R_RegisterCFinalizerEx(xptr, pcre2_code_finalizer, TRUE);

  const char *text = Rf_translateCharUTF8(STRING_ELT(pattern, 0));
  int errcode = 0;
  PCRE2_SIZE erroffset = 0;
  pcre2_code *code = pcre2_compile((PCRE2_SPTR)text, PCRE2_ZERO_TERMINATED,
                                   PCRE2_UTF, &errcode, &erroffset, NULL);
  if (code == NULL) {
    PCRE2_UCHAR message[256];
    pcre2_get_error_message(errcode, message, sizeof(message));
    stop_pcre2_compile_error(erroffset, (const char *)message);
  }
  R_SetExternalPtrAddr(xptr, code);

  int jit = Rf_asLogical(use_jit) == TRUE &&
            pcre2_jit_compile(code, PCRE2_JIT_COMPLETE) == 0;

  uint32_t ncap = 0;
  pcre2_pattern_info(code, PCRE2_INFO_CAPTURECOUNT, &ncap);
  SEXP names = PROTECT(Rf_allocVector(STRSXP, ncap));
  for (uint32_t g = 0; g < ncap; ++g) {
    SET_STRING_ELT(names, g, R_BlankString);
  }

  /* Name table entries: a 2-byte group number, then the NUL-terminated
     name, padded to `entry_size`. */
  uint32_t name_count = 0, entry_size = 0;
  PCRE2_SPTR table = NULL;
  pcre2_pattern_info(code, PCRE2_INFO_NAMECOUNT, &name_count);
  pcre2_pattern_info(code, PCRE2_INFO_NAMEENTRYSIZE, &entry_size);
  pcre2_pattern_info(code, PCRE2_INFO_NAMETABLE, &table);
  for (uint32_t k = 0; k < name_count; ++k) {
    PCRE2_SPTR entry = table + (size_t)k * entry_size;
    uint32_t group = ((uint32_t)entry[0] << 8) | entry[1];
    if (group >= 1 && group <= ncap) {
      SET_STRING_ELT(names, group - 1,
                     Rf_mkCharCE((const char *)(entry + 2), CE_UTF8));
    }
  }

  SEXP out = PROTECT(Rf_allocVector(VECSXP, 3));
  SEXP out_names = PROTECT(Rf_allocVector(STRSXP, 3));
  SET_STRING_ELT(out_names, 0, Rf_mkChar("ptr"));
  SET_STRING_ELT(out_names, 1, Rf_mkChar("names"));
  SET_STRING_ELT(out_names, 2, Rf_mkChar("jit"));
  Rf_setAttrib(out, R_NamesSymbol, out_names);
  SET_VECTOR_ELT(out, 0, xptr);
  SET_VECTOR_ELT(out, 1, names);
  SET_VECTOR_ELT(out, 2, Rf_ScalarLogical(jit));
  UNPROTECT(4);
  return out;
}

/* -- capturing over a character vector ------------------------------------- */

/* The match data and match context of one capture loop, on PCRE2's default
   (malloc) allocator. The interpreter allocates its frame vector lazily, on
   the first interpreted pcre2_match(), and keeps it in the match data for
   every later element, so nothing PCRE2 allocates may come from R_alloc(),
   whose per-element vmaxset() would release it mid-loop (#72). They belong
   to an external pointer made, empty, before them, whose finalizer frees
   them if an R error (an interrupt, a failed allocation) leaves the loop
   (#56, design 5.3). */
typedef struct {
  pcre2_match_data *md;
  pcre2_match_context *mcontext;
} vctrsn_pcre2_match_t;

static void pcre2_match_finalizer(SEXP xptr) {
  vctrsn_pcre2_match_t *m = (vctrsn_pcre2_match_t *)R_ExternalPtrAddr(xptr);
  if (m != NULL) {
    R_ClearExternalPtr(xptr);
    pcre2_match_data_free(m->md);
    pcre2_match_context_free(m->mcontext);
    free(m);
  }
}

/* The owner of a match data for `code` and a match context, both made. */
static SEXP pcre2_match_owner(pcre2_code *code) {
  SEXP xptr = PROTECT(R_MakeExternalPtr(NULL, R_NilValue, R_NilValue));
  R_RegisterCFinalizerEx(xptr, pcre2_match_finalizer, TRUE);
  vctrsn_pcre2_match_t *m =
      (vctrsn_pcre2_match_t *)calloc(1, sizeof(vctrsn_pcre2_match_t));
  if (m == NULL) {
    stop_nomem("capture");
  }
  R_SetExternalPtrAddr(xptr, m);
  /* NULL contexts: PCRE2's malloc() and free(). */
  m->md = pcre2_match_data_create_from_pattern(code, NULL);
  m->mcontext = pcre2_match_context_create(NULL);
  if (m->md == NULL || m->mcontext == NULL) {
    pcre2_match_finalizer(xptr);
    stop_nomem("capture");
  }
  UNPROTECT(1);
  return xptr;
}

/* Match every element of `x` once (the first match, as regexec() does) and
   fill one character column per capture group in place.

   Returns list(matched, groups, errors):
   - matched: TRUE / FALSE per element, NA for NA input or a PCRE2 error;
   - groups:  list of character vectors, NA where the element did not match
              or the group did not participate;
   - errors:  the PCRE2 error code per element, 0 where there was none. */
SEXP vctrsn_pcre2_capture_many(SEXP code_xptr, SEXP x, SEXP match_limit,
                               SEXP depth_limit) {
  pcre2_code *code = pcre2_code_addr(code_xptr);
  R_xlen_t n = XLENGTH(x);

  uint32_t ncap = 0;
  pcre2_pattern_info(code, PCRE2_INFO_CAPTURECOUNT, &ncap);

  SEXP matched = PROTECT(Rf_allocVector(LGLSXP, n));
  SEXP errors = PROTECT(Rf_allocVector(INTSXP, n));
  SEXP groups = PROTECT(Rf_allocVector(VECSXP, ncap));
  for (uint32_t g = 0; g < ncap; ++g) {
    SET_VECTOR_ELT(groups, g, Rf_allocVector(STRSXP, n));
  }
  int *matched_p = LOGICAL(matched);
  int *errors_p = INTEGER(errors);

  SEXP owner = PROTECT(pcre2_match_owner(code));
  vctrsn_pcre2_match_t *pm = (vctrsn_pcre2_match_t *)R_ExternalPtrAddr(owner);
  pcre2_match_data *md = pm->md;
  pcre2_match_context *mcontext = pm->mcontext;
  /* NA leaves PCRE2's default. The match limit bounds the work per element
     in both the interpreter and JIT; the depth limit (a heap limit since
     PCRE2 10.30) applies to the interpreter. */
  if (Rf_asInteger(match_limit) != NA_INTEGER) {
    pcre2_set_match_limit(mcontext, (uint32_t)Rf_asInteger(match_limit));
  }
  if (Rf_asInteger(depth_limit) != NA_INTEGER) {
    pcre2_set_depth_limit(mcontext, (uint32_t)Rf_asInteger(depth_limit));
  }

  /* Each subject is scanned from our own buffer with zeroed padding after
     it. PCRE2's JIT scans with wide loads that may read a little past the
     end of the subject (within the same page, so safely); from R's heap
     those bytes are neighbouring objects, which valgrind reports as
     uninitialised. The buffer is R_alloc()ed and only ever grown before the
     per-element vmax mark, so it survives the loop and cannot leak. */
  char *buffer = NULL;
  size_t capacity = 0;
  const size_t padding = 64;

  for (R_xlen_t i = 0; i < n; ++i) {
    if ((i & 1023) == 1023) {
      R_CheckUserInterrupt();
    }

    errors_p[i] = 0;
    SEXP element = STRING_ELT(x, i);
    int rc = PCRE2_ERROR_NOMATCH;
    PCRE2_SIZE *ov = NULL;
    const char *text = NULL;

    if (element != NA_STRING) {
      /* An upper bound on the element's UTF-8 length: translation from any
         R encoding at most quadruples the byte count. */
      size_t need = 4 * (size_t)LENGTH(element) + padding;
      if (need > capacity) {
        capacity = need > 2 * capacity ? need : 2 * capacity;
        buffer = R_alloc(capacity, 1);
      }
    }

    const void *vmax = vmaxget();
    if (element == NA_STRING) {
      matched_p[i] = NA_LOGICAL;
    } else {
      const char *utf8 = Rf_translateCharUTF8(element);
      size_t length = strlen(utf8);
      if (length + padding > capacity) {
        Rf_error("Internal error: UTF-8 string longer than expected.");
      }
      memcpy(buffer, utf8, length);
      memset(buffer + length, 0, padding);
      text = buffer;
      rc = pcre2_match(code, (PCRE2_SPTR)text, length, 0, 0, md, mcontext);
      /* JIT code has a fixed-size stack; a deeply nested match that
         exhausts it is retried in the interpreter, which has none. */
      if (rc == PCRE2_ERROR_JIT_STACKLIMIT) {
        rc = pcre2_match(code, (PCRE2_SPTR)text, length, 0, PCRE2_NO_JIT, md,
                         mcontext);
      }
      /* The frame vector could not grow: out of memory, as an R_alloc()
         failure was, rather than a row PCRE2 gave up on. */
      if (rc == PCRE2_ERROR_NOMEMORY) {
        pcre2_match_finalizer(owner);
        stop_nomem("capture");
      }
      if (rc > 0) {
        matched_p[i] = TRUE;
        ov = pcre2_get_ovector_pointer(md);
      } else if (rc == PCRE2_ERROR_NOMATCH) {
        matched_p[i] = FALSE;
      } else {
        matched_p[i] = NA_LOGICAL;
        errors_p[i] = rc;
      }
    }

    for (uint32_t g = 1; g <= ncap; ++g) {
      SEXP column = VECTOR_ELT(groups, g - 1);
      if (ov != NULL && (int)g < rc && ov[2 * g] != PCRE2_UNSET) {
        SET_STRING_ELT(column, i,
                       Rf_mkCharLenCE(text + ov[2 * g],
                                      (int)(ov[2 * g + 1] - ov[2 * g]),
                                      CE_UTF8));
      } else {
        SET_STRING_ELT(column, i, NA_STRING);
      }
    }
    /* Releases what translateCharUTF8() took. Nothing of PCRE2's is
       R_alloc()ed (#72). */
    vmaxset(vmax);
  }
  pcre2_match_finalizer(owner);

  SEXP out = PROTECT(Rf_allocVector(VECSXP, 3));
  SEXP names = PROTECT(Rf_allocVector(STRSXP, 3));
  SET_STRING_ELT(names, 0, Rf_mkChar("matched"));
  SET_STRING_ELT(names, 1, Rf_mkChar("groups"));
  SET_STRING_ELT(names, 2, Rf_mkChar("errors"));
  Rf_setAttrib(out, R_NamesSymbol, names);
  SET_VECTOR_ELT(out, 0, matched);
  SET_VECTOR_ELT(out, 1, groups);
  SET_VECTOR_ELT(out, 2, errors);
  UNPROTECT(6);
  return out;
}

/* PCRE2's message for an error code, for the warning hs_capture() gives. */
SEXP vctrsn_pcre2_error_message(SEXP code) {
  PCRE2_UCHAR message[256];
  int rc = pcre2_get_error_message(Rf_asInteger(code), message, sizeof(message));
  if (rc < 0) {
    return Rf_mkString("unknown PCRE2 error");
  }
  return Rf_mkString((const char *)message);
}

#else

SEXP vctrsn_pcre2_info(void) { return R_NilValue; }

SEXP vctrsn_pcre2_error_message(SEXP code) { return Rf_mkString("PCRE2 unavailable"); }

/* vectorscan_error_unavailable, raised by stop_no_pcre2() (R/errors.R). */
static SEXP no_pcre2(void) {
  call_r_stop("stop_no_pcre2", NULL);
  return R_NilValue;
}

SEXP vctrsn_pcre2_compile(SEXP pattern, SEXP use_jit) { return no_pcre2(); }

SEXP vctrsn_pcre2_capture_many(SEXP code_xptr, SEXP x, SEXP match_limit,
                               SEXP depth_limit) {
  return no_pcre2();
}

#endif
