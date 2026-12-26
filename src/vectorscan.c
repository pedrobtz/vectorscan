#include <R.h>
#include <R_ext/Memory.h>
#include <R_ext/Utils.h>
#include <Rinternals.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "vectorscan.h"

#ifndef HAVE_HS

/* Raised by stop_unavailable() (R/errors.R), so that the error carries the
   class vectorscan_error_unavailable. It does not return. */
static SEXP unavailable(void) {
  SEXP call = PROTECT(Rf_lang1(Rf_install("stop_unavailable")));
  SEXP name = PROTECT(Rf_mkString("vectorscan"));
  SEXP ns = PROTECT(R_FindNamespace(name));
  Rf_eval(call, ns);
  UNPROTECT(3);
  return R_NilValue;
}

SEXP vctrsn_hs_available(void) { return Rf_ScalarLogical(FALSE); }

SEXP vctrsn_hs_version(void) { return Rf_ScalarString(NA_STRING); }

SEXP vctrsn_hs_header_constants(void) { return unavailable(); }

SEXP vctrsn_hs_stream_size(SEXP database_xptr) { return unavailable(); }

SEXP vctrsn_hs_compile(SEXP expressions,
                        SEXP ids,
                        SEXP flags,
                        SEXP mode,
                        SEXP ext,
                        SEXP literal) {
  return unavailable();
}

SEXP vctrsn_hs_scan(SEXP database_xptr,
                    SEXP scratch_xptr,
                    SEXP data,
                    SEXP callback) {
  return unavailable();
}

SEXP vctrsn_hs_scan_vector(SEXP database_xptr,
                           SEXP scratch_xptr,
                           SEXP data,
                           SEXP callback) {
  return unavailable();
}

SEXP vctrsn_hs_stream_open(SEXP database_xptr, SEXP database_env) {
  return unavailable();
}

SEXP vctrsn_hs_stream_scan(SEXP stream_xptr,
                           SEXP scratch_xptr,
                           SEXP data,
                           SEXP callback) {
  return unavailable();
}

SEXP vctrsn_hs_stream_close(SEXP stream_xptr,
                            SEXP scratch_xptr,
                            SEXP callback) {
  return unavailable();
}

/* No stream can be opened without Vectorscan, so any is a copy. */
SEXP vctrsn_hs_stream_state(SEXP stream_xptr) {
  return Rf_mkString("invalid");
}

SEXP vctrsn_hs_info(SEXP database_xptr) { return unavailable(); }

SEXP vctrsn_hs_database_size(SEXP database_xptr) { return unavailable(); }

SEXP vctrsn_hs_serialize(SEXP database_xptr) { return unavailable(); }

SEXP vctrsn_hs_deserialize(SEXP bytes) { return unavailable(); }

SEXP vctrsn_hs_scan_many(SEXP database_xptr,
                         SEXP scratch_xptr,
                         SEXP x,
                         SEXP first_only,
                         SEXP check) {
  return unavailable();
}

SEXP vctrsn_test_matches(SEXP fail_next) { return Rf_ScalarInteger(0); }

SEXP vctrsn_test_match_capacity(SEXP max) { return R_NilValue; }

#else

#include <hs/hs.h>

/* The stream borrows no scratch: scans and close are given the scratch of
   the database snapshot the stream's external pointer protects (#26).

   `stopped`: a scan of it was terminated (a callback returned TRUE, raised
   an error or was interrupted, or its matches could not be kept), after
   which Vectorscan scans and reports nothing more on it. A later scan is
   refused with HS_SCAN_TERMINATED and a close only frees it (#73).
   `closed`: Vectorscan has freed it; set only when hs_close_stream()
   succeeded (#76). This struct is the stream's state; R reads it with
   vctrsn_hs_stream_state(). */
typedef struct {
  hs_stream_t *stream;
  int closed;
  int stopped;
} vctrsn_stream_t;

/* Matches collected by a scan without a callback: a vctrsn_matches_t
   (core.h). Its buffers belong to an external pointer made before the
   scan (matches_owner()), so an R error raised while they exist (the
   result's allocation, an interrupt) leaves them to its finalizer instead
   of leaking them (#56).

   `callback` is the R wrapper from make_match_callback() (R/scan.R), called
   as callback(id, from, to, flags): it holds the user's callback and its
   context, so the context is passed as a value, never evaluated (#77).
   `callback_exit`: the callback left R_ToplevelExec() other than by
   returning (an interrupt, a restart such as "abort"). */
typedef struct {
  SEXP callback;
  vctrsn_matches_t *matches; /* NULL when there is a callback */
  R_xlen_t count;
  int callback_exit;
} vctrsn_scan_context_t;

static void database_finalizer(SEXP xptr) {
  hs_database_t *database = (hs_database_t *)R_ExternalPtrAddr(xptr);
  if (database != NULL) {
    hs_free_database(database);
    R_ClearExternalPtr(xptr);
  }
}

static void scratch_finalizer(SEXP xptr) {
  hs_scratch_t *scratch = (hs_scratch_t *)R_ExternalPtrAddr(xptr);
  if (scratch != NULL) {
    hs_free_scratch(scratch);
    R_ClearExternalPtr(xptr);
  }
}

static void stream_finalizer(SEXP xptr) {
  vctrsn_stream_t *stream = (vctrsn_stream_t *)R_ExternalPtrAddr(xptr);
  if (stream != NULL) {
    /* Without a match callback hs_close_stream() only frees the stream: it
       reads neither the scratch nor the database, so the order in which the
       GC finalizes them does not matter. */
    if (!stream->closed && stream->stream != NULL) {
      hs_close_stream(stream->stream, NULL, NULL, NULL);
    }
    stream->closed = 1;
    R_Free(stream);
    R_ClearExternalPtr(xptr);
  }
}

/* Raised by stop_invalid_handle() (R/errors.R), so that the error carries
   the class vectorscan_error_invalid_handle. It does not return. */
static void stop_invalid_handle(const char *what) {
  SEXP text = PROTECT(Rf_mkString(what));
  SEXP call = PROTECT(Rf_lang2(Rf_install("stop_invalid_handle"), text));
  SEXP name = PROTECT(Rf_mkString("vectorscan"));
  SEXP ns = PROTECT(R_FindNamespace(name));
  Rf_eval(call, ns);
  UNPROTECT(4);
}

/* The bytes of a raw vector, as Vectorscan is given them. R gives an empty
   vector the data pointer 1, and Vectorscan's prefetch_data() computes
   data + length - 24 for every block and stream write, which wraps around
   from there (undefined behaviour, reported by UBSan; #124). An empty input
   is passed as a pointer 24 bytes into a static buffer instead, so that the
   arithmetic stays inside it. Nothing is read: the length is 0. */
static const char *scan_bytes(SEXP raw) {
  static const char empty_input[32];
  return XLENGTH(raw) > 0 ? (const char *)RAW(raw) : empty_input + 24;
}

static hs_database_t *database_addr(SEXP xptr) {
  if (TYPEOF(xptr) != EXTPTRSXP) {
    Rf_error("Internal error: database pointer is invalid.");
  }

  hs_database_t *database = (hs_database_t *)R_ExternalPtrAddr(xptr);
  if (database == NULL) {
    stop_invalid_handle("Database");
  }

  return database;
}

static hs_scratch_t *scratch_addr(SEXP xptr) {
  if (TYPEOF(xptr) != EXTPTRSXP) {
    Rf_error("Internal error: scratch pointer is invalid.");
  }

  hs_scratch_t *scratch = (hs_scratch_t *)R_ExternalPtrAddr(xptr);
  if (scratch == NULL) {
    stop_invalid_handle("Scratch");
  }

  return scratch;
}

static vctrsn_stream_t *stream_addr(SEXP xptr) {
  if (TYPEOF(xptr) != EXTPTRSXP) {
    Rf_error("Internal error: stream pointer is invalid.");
  }

  vctrsn_stream_t *stream = (vctrsn_stream_t *)R_ExternalPtrAddr(xptr);
  if (stream == NULL || stream->closed || stream->stream == NULL) {
    stop_invalid_handle("Stream");
  }

  return stream;
}

static SEXP make_external_database(hs_database_t *database) {
  SEXP xptr = PROTECT(R_MakeExternalPtr(database, R_NilValue, R_NilValue));
  R_RegisterCFinalizerEx(xptr, database_finalizer, TRUE);
  UNPROTECT(1);
  return xptr;
}

static SEXP make_external_scratch(hs_scratch_t *scratch) {
  SEXP xptr = PROTECT(R_MakeExternalPtr(scratch, R_NilValue, R_NilValue));
  R_RegisterCFinalizerEx(xptr, scratch_finalizer, TRUE);
  UNPROTECT(1);
  return xptr;
}

static SEXP get_named(SEXP list, const char *name) {
  SEXP names = Rf_getAttrib(list, R_NamesSymbol);
  if (names == R_NilValue) {
    return R_NilValue;
  }

  for (R_xlen_t i = 0; i < XLENGTH(list); ++i) {
    if (strcmp(CHAR(STRING_ELT(names, i)), name) == 0) {
      return VECTOR_ELT(list, i);
    }
  }

  return R_NilValue;
}

static unsigned long long scalar_ull(SEXP x) {
  if (TYPEOF(x) == INTSXP) {
    return (unsigned long long)INTEGER(x)[0];
  }

  return (unsigned long long)REAL(x)[0];
}

static unsigned int scalar_uint(SEXP x) {
  if (TYPEOF(x) == INTSXP) {
    return (unsigned int)INTEGER(x)[0];
  }

  return (unsigned int)REAL(x)[0];
}

static void fill_ext(SEXP ext, hs_expr_ext_t *out) {
  memset(out, 0, sizeof(hs_expr_ext_t));

  out->flags = scalar_ull(get_named(ext, "flags"));
  out->min_offset = scalar_ull(get_named(ext, "min_offset"));
  out->max_offset = scalar_ull(get_named(ext, "max_offset"));
  out->min_length = scalar_ull(get_named(ext, "min_length"));
  out->edit_distance = scalar_uint(get_named(ext, "edit_distance"));
  out->hamming_distance = scalar_uint(get_named(ext, "hamming_distance"));
}

/* list(database, scratch) of external pointers with their finalizers and
   no addresses yet. Made before the native objects exist, so that once
   they do, every exit, an R error included, leaves them to a finalizer. */
static void stop_hs_error(hs_error_t hs_err, const char *operation);

static SEXP compiled_database_shell(void) {
  SEXP out = PROTECT(Rf_allocVector(VECSXP, 2));
  SEXP names = PROTECT(Rf_allocVector(STRSXP, 2));
  SET_STRING_ELT(names, 0, Rf_mkChar("database"));
  SET_STRING_ELT(names, 1, Rf_mkChar("scratch"));
  Rf_setAttrib(out, R_NamesSymbol, names);
  SET_VECTOR_ELT(out, 0, make_external_database(NULL));
  SET_VECTOR_ELT(out, 1, make_external_scratch(NULL));
  UNPROTECT(2);
  return out;
}

/* Gives the shell its database and a scratch for it. */
static void fill_compiled_database(SEXP shell, hs_database_t *database) {
  SEXP database_xptr = VECTOR_ELT(shell, 0);
  R_SetExternalPtrAddr(database_xptr, database);

  hs_scratch_t *scratch = NULL;
  hs_error_t hs_err = hs_alloc_scratch(database, &scratch);
  if (hs_err != HS_SUCCESS) {
    database_finalizer(database_xptr);
    stop_hs_error(hs_err, "scratch allocation");
  }
  R_SetExternalPtrAddr(VECTOR_ELT(shell, 1), scratch);
}

/* An external pointer that free()s its address, for memory a Vectorscan
   call hands back: set its address as soon as the memory exists. */
static void free_finalizer(SEXP xptr) {
  void *p = R_ExternalPtrAddr(xptr);
  if (p != NULL) {
    R_ClearExternalPtr(xptr);
    free(p);
  }
}

static SEXP free_owner(void) {
  SEXP xptr = PROTECT(R_MakeExternalPtr(NULL, R_NilValue, R_NilValue));
  R_RegisterCFinalizerEx(xptr, free_finalizer, TRUE);
  UNPROTECT(1);
  return xptr;
}

/* Native errors are raised by R functions (R/errors.R), so that they carry
   a condition class per Vectorscan error code. Callers free their native
   resources first: the R function does not return. */
static void call_r_stop(SEXP fun_name, SEXP arg1, SEXP arg2) {
  SEXP call = PROTECT(arg2 == R_NilValue ? Rf_lang2(fun_name, arg1)
                                         : Rf_lang3(fun_name, arg1, arg2));
  SEXP name = PROTECT(Rf_mkString("vectorscan"));
  SEXP ns = PROTECT(R_FindNamespace(name));
  Rf_eval(call, ns);
  UNPROTECT(3);
}

static void stop_hs_error(hs_error_t hs_err, const char *operation) {
  SEXP code = PROTECT(Rf_ScalarInteger((int)hs_err));
  SEXP op = PROTECT(Rf_mkString(operation));
  call_r_stop(Rf_install("stop_native_error"), code, op);
  UNPROTECT(2);
}

static void stop_compile_error(int expression, const char *message) {
  SEXP index = PROTECT(Rf_ScalarInteger(expression));
  SEXP text = PROTECT(Rf_mkString(message));
  call_r_stop(Rf_install("stop_compile_error"), index, text);
  UNPROTECT(2);
}

/* Match buffers not yet freed, and a failure to inject once they exist:
   both for the tests (vctrsn_test_matches()). `next_capacity`, when not 0,
   is the most matches the next match buffer may hold, once
   (vctrsn_test_match_capacity()): a buffer that cannot grow, as when
   realloc() fails in the match handler. */
static int live_matches = 0;
static int fail_after_matches = 0;
static size_t next_capacity = 0;

static void matches_finalizer(SEXP xptr) {
  vctrsn_matches_t *m = (vctrsn_matches_t *)R_ExternalPtrAddr(xptr);
  if (m != NULL) {
    R_ClearExternalPtr(xptr);
    vctrsn_matches_free(m);
    live_matches--;
  }
}

/* An external pointer owning a new, empty match buffer. Made before
   anything is malloc()ed, so that nothing leaks if R cannot allocate it. */
static SEXP matches_owner(int with_inputs, int with_flags) {
  SEXP xptr = PROTECT(R_MakeExternalPtr(NULL, R_NilValue, R_NilValue));
  R_RegisterCFinalizerEx(xptr, matches_finalizer, TRUE);
  size_t max = next_capacity > 0 ? next_capacity : (size_t)R_XLEN_T_MAX;
  next_capacity = 0;
  vctrsn_matches_t *m = vctrsn_matches_new(with_inputs, with_flags, max);
  if (m == NULL) {
    stop_hs_error(HS_NOMEM, "match collection");
  }
  R_SetExternalPtrAddr(xptr, m);
  live_matches++;
  UNPROTECT(1);
  return xptr;
}

static vctrsn_matches_t *matches_addr(SEXP owner) {
  return (vctrsn_matches_t *)R_ExternalPtrAddr(owner);
}

/* The point where the result is allocated, with the buffers live: a test
   can make it fail, as an allocation failure there would. */
static void matches_checkpoint(void) {
  if (fail_after_matches) {
    fail_after_matches = 0;
    Rf_error("Injected failure with the match buffers allocated.");
  }
}

typedef struct {
  vctrsn_scan_context_t *ctx;
  unsigned int id;
  unsigned long long from;
  unsigned long long to;
  unsigned int flags;
  int stop;
} vctrsn_callback_call_t;

/* Run under R_ToplevelExec(), so that nothing here, the allocations
   included, can longjmp through Vectorscan's frames. The arguments are
   values (scalars), so evaluating the call evaluates none of them. Only a
   single TRUE stops the scan (#84): the wrapper returns isTRUE() of the
   callback's value. */
static void run_callback(void *data) {
  vctrsn_callback_call_t *call = (vctrsn_callback_call_t *)data;
  SEXP id_s = PROTECT(Rf_ScalarInteger((int)call->id));
  SEXP from_s = PROTECT(Rf_ScalarReal((double)call->from));
  SEXP to_s = PROTECT(Rf_ScalarReal((double)call->to));
  SEXP flags_s = PROTECT(Rf_ScalarInteger((int)call->flags));
  SEXP expr =
      PROTECT(Rf_lang5(call->ctx->callback, id_s, from_s, to_s, flags_s));
  SEXP result = Rf_eval(expr, R_GlobalEnv);
  call->stop = TYPEOF(result) == LGLSXP && XLENGTH(result) == 1 &&
               LOGICAL(result)[0] == TRUE;
  UNPROTECT(5);
}

static int match_handler(unsigned int id,
                         unsigned long long from,
                         unsigned long long to,
                         unsigned int flags,
                         void *context) {
  vctrsn_scan_context_t *ctx = (vctrsn_scan_context_t *)context;
  ctx->count++;

  if (ctx->matches != NULL) {
    return vctrsn_matches_add(ctx->matches, id, from, to, flags) ? 0 : 1;
  }

  vctrsn_callback_call_t call = {ctx, id, from, to, flags, 0};
  if (!R_ToplevelExec(run_callback, &call)) {
    ctx->callback_exit = 1;
    return 1;
  }
  return call.stop;
}

/* Starts a scan: with no callback, the external pointer that owns its
   match buffers (PROTECT it), else R_NilValue. */
static SEXP scan_begin(vctrsn_scan_context_t *ctx, SEXP callback) {
  memset(ctx, 0, sizeof(*ctx));
  ctx->callback = callback;
  if (callback != R_NilValue) {
    return R_NilValue;
  }
  SEXP owner = matches_owner(0, 1);
  ctx->matches = matches_addr(owner);
  return owner;
}

static void scan_release(SEXP owner) {
  if (owner != R_NilValue) {
    matches_finalizer(owner);
  }
}

static SEXP matches_result(vctrsn_matches_t *m) {
  SEXP ids = PROTECT(Rf_allocVector(INTSXP, (R_xlen_t)m->count));
  SEXP from = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t)m->count));
  SEXP to = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t)m->count));
  SEXP flags = PROTECT(Rf_allocVector(INTSXP, (R_xlen_t)m->count));
  if (m->count > 0) {
    memcpy(INTEGER(ids), m->ids, m->count * sizeof(int));
    memcpy(REAL(from), m->from, m->count * sizeof(double));
    memcpy(REAL(to), m->to, m->count * sizeof(double));
    memcpy(INTEGER(flags), m->flags, m->count * sizeof(int));
  }

  SEXP out = PROTECT(Rf_allocVector(VECSXP, 4));
  SEXP names = PROTECT(Rf_allocVector(STRSXP, 4));
  SET_STRING_ELT(names, 0, Rf_mkChar("id"));
  SET_STRING_ELT(names, 1, Rf_mkChar("from"));
  SET_STRING_ELT(names, 2, Rf_mkChar("to"));
  SET_STRING_ELT(names, 3, Rf_mkChar("flags"));
  Rf_setAttrib(out, R_NamesSymbol, names);
  SET_VECTOR_ELT(out, 0, ids);
  SET_VECTOR_ELT(out, 1, from);
  SET_VECTOR_ELT(out, 2, to);
  SET_VECTOR_ELT(out, 3, flags);
  UNPROTECT(6);
  return out;
}

/* A callback left the scan other than by returning: signal_callback_exit()
   (R/scan.R) re-signals what the callback raised, then an interrupt, after
   the scan (#80). It does not return. */
static void signal_callback_exit(SEXP callback) {
  call_r_stop(Rf_install("signal_callback_exit"), callback, R_NilValue);
}

/* Every exit frees the match buffers before raising; the result is
   allocated while `owner` still holds them. */
static SEXP finish_scan(hs_error_t hs_err,
                        vctrsn_scan_context_t *ctx,
                        SEXP owner,
                        const char *operation) {
  if (ctx->callback_exit) {
    scan_release(owner);
    signal_callback_exit(ctx->callback);
  }

  if (ctx->matches != NULL && ctx->matches->failed) {
    scan_release(owner);
    stop_hs_error(HS_NOMEM, operation);
  }

  if (hs_err != HS_SUCCESS && hs_err != HS_SCAN_TERMINATED) {
    scan_release(owner);
    stop_hs_error(hs_err, operation);
  }

  if (ctx->matches == NULL) {
    /* The callback count, a double past INT_MAX rather than wrapped (#36). */
    if (ctx->count > INT_MAX) {
      return Rf_ScalarReal((double)ctx->count);
    }
    return Rf_ScalarInteger((int)ctx->count);
  }

  matches_checkpoint();
  SEXP out = PROTECT(matches_result(ctx->matches));
  scan_release(owner);
  UNPROTECT(1);
  return out;
}

SEXP vctrsn_hs_available(void) { return Rf_ScalarLogical(TRUE); }

SEXP vctrsn_hs_compile(SEXP expressions,
                        SEXP ids,
                        SEXP flags,
                        SEXP mode,
                        SEXP ext,
                        SEXP literal) {
  R_xlen_t n = XLENGTH(expressions);
  int is_literal = Rf_asLogical(literal) == TRUE;
  SEXP out = PROTECT(compiled_database_shell());

  /* R_alloc(): reclaimed by R on every exit, an error included. */
  const char **exprs = (const char **)R_alloc(n, sizeof(const char *));
  size_t *lens = (size_t *)R_alloc(n, sizeof(size_t));
  unsigned int *ids_c = (unsigned int *)R_alloc(n, sizeof(unsigned int));
  unsigned int *flags_c = (unsigned int *)R_alloc(n, sizeof(unsigned int));
  hs_expr_ext_t *ext_c = NULL;
  const hs_expr_ext_t **ext_ptrs = NULL;

  for (R_xlen_t i = 0; i < n; ++i) {
    SEXP expression = STRING_ELT(expressions, i);
    exprs[i] = CHAR(expression);
    lens[i] = (size_t)LENGTH(expression);
    ids_c[i] = (unsigned int)INTEGER(ids)[i];
    flags_c[i] = (unsigned int)INTEGER(flags)[i];
  }

  if (ext != R_NilValue) {
    ext_c = (hs_expr_ext_t *)R_alloc(n, sizeof(hs_expr_ext_t));
    ext_ptrs =
        (const hs_expr_ext_t **)R_alloc(n, sizeof(const hs_expr_ext_t *));
    for (R_xlen_t i = 0; i < n; ++i) {
      fill_ext(VECTOR_ELT(ext, i), &ext_c[i]);
      ext_ptrs[i] = &ext_c[i];
    }
  }

  hs_database_t *database = NULL;
  hs_compile_error_t *compile_error = NULL;
  hs_error_t hs_err;
  if (is_literal) {
    hs_err = hs_compile_lit_multi(exprs, flags_c, ids_c, lens, (unsigned int)n,
                                  (unsigned int)INTEGER(mode)[0], NULL,
                                  &database, &compile_error);
  } else {
    hs_err = hs_compile_ext_multi(exprs, flags_c, ids_c, ext_ptrs,
                                  (unsigned int)n,
                                  (unsigned int)INTEGER(mode)[0], NULL,
                                  &database, &compile_error);
  }

  if (hs_err != HS_SUCCESS) {
    if (compile_error != NULL) {
      /* Copy the message out first: it belongs to compile_error, which must
         be freed before Rf_error() longjmps away. */
      char message[1024];
      snprintf(message, sizeof(message), "%s",
               compile_error->message == NULL ? "unknown compiler error"
                                              : compile_error->message);
      int expression = compile_error->expression;
      hs_free_compile_error(compile_error);
      stop_compile_error(expression, message);
    }
    stop_hs_error(hs_err, "compile");
  }

  fill_compiled_database(out, database);
  UNPROTECT(1);
  return out;
}

SEXP vctrsn_hs_scan(SEXP database_xptr,
                    SEXP scratch_xptr,
                    SEXP data,
                    SEXP callback) {
  hs_database_t *database = database_addr(database_xptr);
  hs_scratch_t *scratch = scratch_addr(scratch_xptr);
  vctrsn_scan_context_t ctx;
  SEXP owner = PROTECT(scan_begin(&ctx, callback));

  hs_error_t hs_err =
      hs_scan(database, scan_bytes(data), (unsigned int)XLENGTH(data),
              0, scratch, match_handler, &ctx);

  SEXP out = finish_scan(hs_err, &ctx, owner, "block scan");
  UNPROTECT(1);
  return out;
}

SEXP vctrsn_hs_scan_vector(SEXP database_xptr,
                           SEXP scratch_xptr,
                           SEXP data,
                           SEXP callback) {
  hs_database_t *database = database_addr(database_xptr);
  hs_scratch_t *scratch = scratch_addr(scratch_xptr);
  R_xlen_t n = XLENGTH(data);

  /* R_alloc(): reclaimed by R on every exit, an error included. At least
     one slot: R_alloc(0) is NULL, which Vectorscan refuses, where zero
     blocks are empty input (#91). */
  size_t slots = n > 0 ? (size_t)n : 1;
  const char **blocks = (const char **)R_alloc(slots, sizeof(const char *));
  unsigned int *lengths = (unsigned int *)R_alloc(slots, sizeof(unsigned int));
  for (R_xlen_t i = 0; i < n; ++i) {
    SEXP block = VECTOR_ELT(data, i);
    blocks[i] = scan_bytes(block);
    lengths[i] = (unsigned int)XLENGTH(block);
  }

  vctrsn_scan_context_t ctx;
  SEXP owner = PROTECT(scan_begin(&ctx, callback));
  hs_error_t hs_err = hs_scan_vector(database, blocks, lengths, (unsigned int)n,
                                     0, scratch, match_handler, &ctx);

  SEXP out = finish_scan(hs_err, &ctx, owner, "vectored scan");
  UNPROTECT(1);
  return out;
}

SEXP vctrsn_hs_stream_open(SEXP database_xptr, SEXP database_env) {
  hs_database_t *database = database_addr(database_xptr);

  /* The external pointer and its wrapper exist before the stream does, so
     that no failure after hs_open_stream() can leak it. */
  SEXP xptr = PROTECT(R_MakeExternalPtr(NULL, R_NilValue, database_env));
  R_RegisterCFinalizerEx(xptr, stream_finalizer, TRUE);
  vctrsn_stream_t *wrapper = R_Calloc(1, vctrsn_stream_t);
  wrapper->stream = NULL;
  wrapper->closed = 1;
  wrapper->stopped = 0;
  R_SetExternalPtrAddr(xptr, wrapper);

  hs_stream_t *stream = NULL;
  hs_error_t hs_err = hs_open_stream(database, 0, &stream);
  if (hs_err != HS_SUCCESS) {
    stop_hs_error(hs_err, "stream open");
  }
  wrapper->stream = stream;
  wrapper->closed = 0;

  UNPROTECT(1);
  return xptr;
}

/* A stopped stream is refused, as Vectorscan would refuse it; a scan
   Vectorscan terminated (a callback stopped it, or its matches could not be
   kept) stops the stream before anything is raised (#73). */
SEXP vctrsn_hs_stream_scan(SEXP stream_xptr,
                           SEXP scratch_xptr,
                           SEXP data,
                           SEXP callback) {
  vctrsn_stream_t *stream = stream_addr(stream_xptr);
  hs_scratch_t *scratch = scratch_addr(scratch_xptr);
  if (stream->stopped) {
    stop_hs_error(HS_SCAN_TERMINATED, "stream scan");
  }
  vctrsn_scan_context_t ctx;
  SEXP owner = PROTECT(scan_begin(&ctx, callback));

  hs_error_t hs_err = hs_scan_stream(
      stream->stream, scan_bytes(data), (unsigned int)XLENGTH(data), 0,
      scratch, match_handler, &ctx);
  if (hs_err == HS_SCAN_TERMINATED) {
    stream->stopped = 1;
  }

  SEXP out = finish_scan(hs_err, &ctx, owner, "stream scan");
  UNPROTECT(1);
  return out;
}

/* The stream is closed only once hs_close_stream() has freed it: on
   failure (HS_SCRATCH_IN_USE from a callback on the same database) it stays
   open, so a later close works (#76). A stopped stream has no matches to
   report, so it is freed without the handler, and gives none (#73). */
SEXP vctrsn_hs_stream_close(SEXP stream_xptr,
                            SEXP scratch_xptr,
                            SEXP callback) {
  vctrsn_stream_t *stream = stream_addr(stream_xptr);
  hs_scratch_t *scratch = scratch_addr(scratch_xptr);
  vctrsn_scan_context_t ctx;
  SEXP owner = PROTECT(scan_begin(&ctx, callback));

  hs_error_t hs_err =
      stream->stopped
          ? hs_close_stream(stream->stream, NULL, NULL, NULL)
          : hs_close_stream(stream->stream, scratch, match_handler, &ctx);
  if (hs_err == HS_SUCCESS) {
    stream->closed = 1;
    stream->stream = NULL;
  }

  SEXP out = finish_scan(hs_err, &ctx, owner, "stream close");
  UNPROTECT(1);
  return out;
}

/* "open", "stopped" or "closed"; "invalid" for a pointer with no stream
   behind it (a copy restored by readRDS()), so that print() never fails
   (#106). */
SEXP vctrsn_hs_stream_state(SEXP stream_xptr) {
  if (TYPEOF(stream_xptr) != EXTPTRSXP) {
    return Rf_mkString("invalid");
  }
  vctrsn_stream_t *stream = (vctrsn_stream_t *)R_ExternalPtrAddr(stream_xptr);
  if (stream == NULL) {
    return Rf_mkString("invalid");
  }
  if (stream->closed) {
    return Rf_mkString("closed");
  }
  return Rf_mkString(stream->stopped ? "stopped" : "open");
}

SEXP vctrsn_hs_info(SEXP database_xptr) {
  hs_database_t *database = database_addr(database_xptr);
  SEXP owner = PROTECT(free_owner());
  char *info = NULL;
  hs_error_t hs_err = hs_database_info(database, &info);
  if (hs_err != HS_SUCCESS) {
    stop_hs_error(hs_err, "database info");
  }
  R_SetExternalPtrAddr(owner, info);

  SEXP out = PROTECT(Rf_mkString(info));
  free_finalizer(owner);
  UNPROTECT(2);
  return out;
}

SEXP vctrsn_hs_database_size(SEXP database_xptr) {
  hs_database_t *database = database_addr(database_xptr);
  size_t size = 0;
  hs_error_t hs_err = hs_database_size(database, &size);
  if (hs_err != HS_SUCCESS) {
    stop_hs_error(hs_err, "database size");
  }

  return Rf_ScalarReal((double)size);
}

SEXP vctrsn_hs_serialize(SEXP database_xptr) {
  hs_database_t *database = database_addr(database_xptr);
  SEXP owner = PROTECT(free_owner());
  char *bytes = NULL;
  size_t length = 0;
  hs_error_t hs_err = hs_serialize_database(database, &bytes, &length);
  if (hs_err != HS_SUCCESS) {
    stop_hs_error(hs_err, "database serialization");
  }
  R_SetExternalPtrAddr(owner, bytes);

  SEXP out = PROTECT(Rf_allocVector(RAWSXP, (R_xlen_t)length));
  memcpy(RAW(out), bytes, length);
  free_finalizer(owner);
  UNPROTECT(2);
  return out;
}

/* Serialized databases are trusted input only (design D9): Vectorscan
   checks the header and a CRC32C, not the bytecode itself. */
SEXP vctrsn_hs_deserialize(SEXP bytes) {
  SEXP out = PROTECT(compiled_database_shell());
  hs_database_t *database = NULL;
  hs_error_t hs_err = hs_deserialize_database((const char *)RAW(bytes),
                                              (size_t)XLENGTH(bytes),
                                              &database);
  if (hs_err != HS_SUCCESS) {
    stop_hs_error(hs_err, "database deserialization");
  }

  fill_compiled_database(out, database);
  UNPROTECT(1);
  return out;
}

SEXP vctrsn_hs_version(void) { return Rf_mkString(hs_version()); }

/* The HS_FLAG_*, HS_MODE_* and HS_EXT_FLAG_* values of the hs_compile.h this
   file was compiled against, by name, for the test that holds R's copies in
   R/constants.R to them. */
SEXP vctrsn_hs_header_constants(void) {
  static const struct {
    const char *name;
    double value;
  } constants[] = {
      {"HS_FLAG_CASELESS", HS_FLAG_CASELESS},
      {"HS_FLAG_DOTALL", HS_FLAG_DOTALL},
      {"HS_FLAG_MULTILINE", HS_FLAG_MULTILINE},
      {"HS_FLAG_SINGLEMATCH", HS_FLAG_SINGLEMATCH},
      {"HS_FLAG_ALLOWEMPTY", HS_FLAG_ALLOWEMPTY},
      {"HS_FLAG_UTF8", HS_FLAG_UTF8},
      {"HS_FLAG_UCP", HS_FLAG_UCP},
      {"HS_FLAG_PREFILTER", HS_FLAG_PREFILTER},
      {"HS_FLAG_SOM_LEFTMOST", HS_FLAG_SOM_LEFTMOST},
      {"HS_FLAG_COMBINATION", HS_FLAG_COMBINATION},
      {"HS_FLAG_QUIET", HS_FLAG_QUIET},
      {"HS_MODE_BLOCK", HS_MODE_BLOCK},
      {"HS_MODE_STREAM", HS_MODE_STREAM},
      {"HS_MODE_VECTORED", HS_MODE_VECTORED},
      {"HS_MODE_SOM_HORIZON_LARGE", HS_MODE_SOM_HORIZON_LARGE},
      {"HS_MODE_SOM_HORIZON_MEDIUM", HS_MODE_SOM_HORIZON_MEDIUM},
      {"HS_MODE_SOM_HORIZON_SMALL", HS_MODE_SOM_HORIZON_SMALL},
      {"HS_EXT_FLAG_MIN_OFFSET", (double)HS_EXT_FLAG_MIN_OFFSET},
      {"HS_EXT_FLAG_MAX_OFFSET", (double)HS_EXT_FLAG_MAX_OFFSET},
      {"HS_EXT_FLAG_MIN_LENGTH", (double)HS_EXT_FLAG_MIN_LENGTH},
      {"HS_EXT_FLAG_EDIT_DISTANCE", (double)HS_EXT_FLAG_EDIT_DISTANCE},
      {"HS_EXT_FLAG_HAMMING_DISTANCE", (double)HS_EXT_FLAG_HAMMING_DISTANCE},
  };
  R_xlen_t n = (R_xlen_t)(sizeof(constants) / sizeof(constants[0]));
  SEXP out = PROTECT(Rf_allocVector(REALSXP, n));
  SEXP names = PROTECT(Rf_allocVector(STRSXP, n));
  for (R_xlen_t i = 0; i < n; i++) {
    REAL(out)[i] = constants[i].value;
    SET_STRING_ELT(names, i, Rf_mkChar(constants[i].name));
  }
  Rf_setAttrib(out, R_NamesSymbol, names);
  UNPROTECT(2);
  return out;
}

/* Bytes of stream state each open stream of this database needs. */
SEXP vctrsn_hs_stream_size(SEXP database_xptr) {
  hs_database_t *database = database_addr(database_xptr);
  size_t size = 0;
  hs_error_t hs_err = hs_stream_size(database, &size);
  if (hs_err != HS_SUCCESS) {
    stop_hs_error(hs_err, "stream size");
  }
  return Rf_ScalarReal((double)size);
}

/* Scanning a character vector: one hs_scan() per element, reusing the
   database's scratch, with matches tagged by (1-based) element index.

   vctrsn_prepare_subjects() first turns every element into the bytes to
   scan and, under HS_FLAG_UTF8, refuses invalid UTF-8 (#35). Everything
   that can raise an R error happens there, before the match buffers exist;
   the buffers then belong to an external pointer (matches_owner()), so an
   interrupt or a failed allocation of the result cannot leak them (#56).
   vctrsn_matches_handler() (core.c) collects the matches. */

SEXP vctrsn_hs_scan_many(SEXP database_xptr,
                         SEXP scratch_xptr,
                         SEXP x,
                         SEXP first_only,
                         SEXP check) {
  hs_database_t *database = database_addr(database_xptr);
  hs_scratch_t *scratch = scratch_addr(scratch_xptr);
  int first = Rf_asLogical(first_only) == TRUE;
  SEXP arg = PROTECT(Rf_mkString("x"));
  SEXP subjects = PROTECT(vctrsn_prepare_subjects(x, check, arg));
  R_xlen_t n = XLENGTH(subjects);

  SEXP owner = PROTECT(matches_owner(1, 0));
  vctrsn_matches_t *m = matches_addr(owner);
  m->first_only = first;

  for (R_xlen_t i = 0; i < n; ++i) {
    SEXP element = STRING_ELT(subjects, i);
    if (element == NA_STRING) {
      continue;
    }

    m->input = (int)(i + 1);
    hs_error_t hs_err =
        hs_scan(database, CHAR(element), (unsigned int)LENGTH(element), 0,
                scratch, vctrsn_matches_handler, m);

    if (m->failed) {
      matches_finalizer(owner);
      stop_hs_error(HS_NOMEM, "block scan");
    }
    if (hs_err != HS_SUCCESS && hs_err != HS_SCAN_TERMINATED) {
      matches_finalizer(owner);
      stop_hs_error(hs_err, "block scan");
    }

    /* The scratch is free between elements, and the buffers belong to
       `owner`, so an interrupt here leaves nothing behind. */
    if ((i & 1023) == 1023) {
      R_CheckUserInterrupt();
    }
  }

  matches_checkpoint();
  SEXP inputs = PROTECT(Rf_allocVector(INTSXP, (R_xlen_t)m->count));
  SEXP ids = PROTECT(Rf_allocVector(INTSXP, (R_xlen_t)m->count));
  SEXP from = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t)m->count));
  SEXP to = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t)m->count));
  if (m->count > 0) {
    memcpy(INTEGER(inputs), m->inputs, m->count * sizeof(int));
    memcpy(INTEGER(ids), m->ids, m->count * sizeof(int));
    memcpy(REAL(from), m->from, m->count * sizeof(double));
    memcpy(REAL(to), m->to, m->count * sizeof(double));
  }
  matches_finalizer(owner);

  SEXP out = PROTECT(Rf_allocVector(VECSXP, 4));
  SEXP names = PROTECT(Rf_allocVector(STRSXP, 4));
  SET_STRING_ELT(names, 0, Rf_mkChar("input"));
  SET_STRING_ELT(names, 1, Rf_mkChar("id"));
  SET_STRING_ELT(names, 2, Rf_mkChar("from"));
  SET_STRING_ELT(names, 3, Rf_mkChar("to"));
  Rf_setAttrib(out, R_NamesSymbol, names);
  SET_VECTOR_ELT(out, 0, inputs);
  SET_VECTOR_ELT(out, 1, ids);
  SET_VECTOR_ELT(out, 2, from);
  SET_VECTOR_ELT(out, 3, to);
  UNPROTECT(9);
  return out;
}

/* For the tests: the number of match buffers not yet freed, and with
   `fail_next` TRUE, an error raised by the next scan that collects matches
   once its buffers exist, where a failed allocation of the result would
   raise one. */
SEXP vctrsn_test_matches(SEXP fail_next) {
  if (Rf_asLogical(fail_next) == TRUE) {
    fail_after_matches = 1;
  }
  return Rf_ScalarInteger(live_matches);
}

/* For the tests: the next match buffer holds at most `max` matches, so
   that the match handler's failure to grow it (#29) can be reached. */
SEXP vctrsn_test_match_capacity(SEXP max) {
  double value = Rf_asReal(max);
  next_capacity = value >= 1 ? (size_t)value : 0;
  return R_NilValue;
}

#endif
