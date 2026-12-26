#' Errors raised by vectorscan
#'
#' Every error the package raises is a condition of class `vectorscan_error`,
#' so `tryCatch(..., vectorscan_error = ...)` catches them all. More specific
#' classes sit in front of it:
#'
#' * `vectorscan_error_argument`: an argument is not what the function takes
#'   (the wrong type, length or range, a missing value, an integer outside
#'   R's integer range, `TRUE` or `FALSE` expected). Some argument errors
#'   carry a more specific class in front of this one:
#'   * `vectorscan_error_mode`: a `mode` without exactly one of the base
#'     modes, or a database of the wrong mode for the call;
#'   * `vectorscan_error_platform`: `platform` given to [hs_database()];
#'   * `vectorscan_error_flags`: an unknown flag letter or name in
#'     [hs_flags()];
#'   * `vectorscan_error_duplicate_ids`: patterns that share an id where the
#'     result needs to tell them apart (a verb's `pattern` labels or
#'     `per_pattern` columns), with field `ids` (the repeated ids);
#'   * `vectorscan_error_unknown_ids`: `per_pattern = TRUE` on a database
#'     whose pattern ids are unknown (deserialized without them).
#' * `vectorscan_error_compile`: a pattern did not compile. The condition
#'   has fields `expression` (the zero-based index of the offending pattern)
#'   and `reason` (the library's message). Errors from PCRE2
#'   ([hs_capture()]) also have `offset`, PCRE2's zero-based byte offset in
#'   the pattern.
#' * `vectorscan_error_native`: any other error returned by the Vectorscan
#'   library, with fields `code` and `operation`, and one class per error
#'   code: `vectorscan_error_invalid`, `_nomem`, `_scan_terminated`,
#'   `_compiler`, `_db_version`, `_db_platform`, `_db_mode` (for example, a
#'   stream opened on a block-mode database), `_bad_align`, `_bad_alloc`,
#'   `_scratch_in_use`, `_arch`, `_insufficient_space` and `_unknown`.
#' * `vectorscan_error_nomem`: memory ran out, in Vectorscan, while the
#'   package collected the matches, or for PCRE2's match data.
#' * `vectorscan_error_invalid_utf8`: an element of the input is not valid
#'   UTF-8 and the patterns are matched as UTF-8 (a pattern has
#'   [HS_FLAG_UTF8] or starts with `(*UTF8)` or `(*UTF)`, the database's
#'   flags are unknown, or the call is [hs_capture()]). Nothing is scanned.
#'   The condition has fields `index` (every invalid element) and `byte`
#'   (the 1-based position of the first invalid byte in the first of them),
#'   and its message names the one-line ways to make those elements `NA` or
#'   to repair them.
#' * `vectorscan_error_input_length`: input longer than a scan can take (a
#'   raw vector over 2^32 - 1 bytes, or a character vector over
#'   `.Machine$integer.max` elements for the verbs).
#' * `vectorscan_error_invalid_handle`: a database, stream or capture
#'   pattern whose native pointer is gone (restored by [readRDS()] or
#'   [load()]); compile or load it again.
#' * `vectorscan_error_file`: [hs_save()], [hs_load()] or
#'   [hs_read_patterns()] cannot read or write the file, or it is not a
#'   valid database file; the field `path` names it.
#' * `vectorscan_error_pattern_file`: a line of a pattern file cannot be
#'   read; the field `line` is its line number.
#' * `vectorscan_error_unavailable`: the build has no Vectorscan (or, for
#'   [hs_capture()], no PCRE2).
#'
#' An error raised inside a match callback is not wrapped: the scan stops
#' and the callback's own condition is re-raised, with its class and
#' message. Its warnings and messages are signalled again after the scan.
#' An interrupt or a restart out of a callback is signalled as
#' `vectorscan_interrupt`, which inherits from `interrupt` and is not a
#' `vectorscan_error` (see the Callbacks section of [hs_scan()]).
#'
#' @name vectorscan-errors
#' @examples
#' if (hs_available()) {
#'   err <- tryCatch(hs_compile("a(b"), vectorscan_error_compile = function(e) e)
#'   err$expression
#'   err$reason
#' }
NULL

# Fields in `...` become fields of the condition. `class` is the specific
# class (or classes) in front of vectorscan_error.
stop_vectorscan <- function(message, class = NULL, ...) {
  condition <- structure(
    list(message = message, call = NULL, ...),
    class = c(class, "vectorscan_error", "error", "condition")
  )
  stop(condition)
}

# An argument that is not what the function takes (#109). `class` adds a
# more specific class in front of vectorscan_error_argument.
stop_argument <- function(message, class = NULL, ...) {
  stop_vectorscan(
    message,
    class = c(class, "vectorscan_error_argument"),
    ...
  )
}

# A file that cannot be read or written, or is not a database file.
stop_file <- function(message, path) {
  stop_vectorscan(message, class = "vectorscan_error_file", path = path)
}

stop_unavailable <- function() {
  stop_vectorscan(
    paste(
      "Vectorscan/Hyperscan is not available in this build:",
      "vectorscan was installed with runtime stubs (VECTORSCAN_ALLOW_STUBS).",
      "Reinstall it without VECTORSCAN_ALLOW_STUBS on a supported platform."
    ),
    class = "vectorscan_error_unavailable"
  )
}

# Vectorscan's error codes (hs_common.h) and what each means.
native_errors <- data.frame(
  code = -(1:13),
  class = c(
    "invalid",
    "nomem",
    "scan_terminated",
    "compiler",
    "db_version",
    "db_platform",
    "db_mode",
    "bad_align",
    "bad_alloc",
    "scratch_in_use",
    "arch",
    "insufficient_space",
    "unknown"
  ),
  text = c(
    "a parameter was invalid",
    "memory allocation failed",
    "the scan was terminated by a callback",
    "pattern compilation failed",
    "the database was built for a different version of Vectorscan",
    "the database was built for a different platform",
    "the database was built for a different mode",
    "a parameter was not correctly aligned",
    "the memory allocator returned misaligned memory",
    "the scratch space is already in use",
    "the CPU does not support the instructions Vectorscan needs",
    "a buffer was too small",
    "an unexpected internal error occurred"
  ),
  stringsAsFactors = FALSE
)

# Raised from C (stop_hs_error() in src/vectorscan.c).
stop_native_error <- function(code, operation) {
  row <- match(code, native_errors$code)
  class <- if (is.na(row)) "unknown" else native_errors$class[[row]]
  text <- if (is.na(row)) {
    "an unknown error occurred"
  } else {
    native_errors$text[[row]]
  }
  condition <- structure(
    list(
      message = sprintf(
        "Vectorscan %s failed: %s (error %d).",
        operation,
        text,
        code
      ),
      call = NULL,
      code = code,
      operation = operation
    ),
    class = c(
      paste0("vectorscan_error_", class),
      "vectorscan_error_native",
      "vectorscan_error",
      "error",
      "condition"
    )
  )
  stop(condition)
}

# Raised from C (database_addr() and its siblings in src/vectorscan.c,
# pcre2_code_addr() in src/capture.c) when an external pointer is NULL: a
# handle restored by readRDS() or load(), or a stream already freed.
stop_invalid_handle <- function(what) {
  condition <- structure(
    list(
      message = sprintf(
        "%s pointer is no longer valid; compile or load it again.",
        what
      ),
      call = NULL
    ),
    class = c(
      "vectorscan_error_invalid_handle",
      "vectorscan_error",
      "error",
      "condition"
    )
  )
  stop(condition)
}

# Raised from C when hs_compile_ext_multi() rejects a pattern.
stop_compile_error <- function(expression, reason) {
  condition <- structure(
    list(
      message = sprintf(
        "Vectorscan compile error at expression %d: %s",
        expression,
        reason
      ),
      call = NULL,
      expression = expression,
      reason = reason
    ),
    class = c(
      "vectorscan_error_compile",
      "vectorscan_error",
      "error",
      "condition"
    )
  )
  stop(condition)
}

# Raised from C (vctrsn_pcre2_compile() in src/capture.c) when PCRE2 rejects
# a capture pattern: vectorscan_error_compile, as for Vectorscan's compiler,
# with `offset` (the zero-based byte offset PCRE2 reports) as well. The C
# compiles one pattern, so `expression` is 0; a caller compiling several
# formats gives the format's own index and `label` (#80).
stop_pcre2_compile_error <- function(
  offset,
  reason,
  expression = 0L,
  label = NULL
) {
  where <- if (is.null(label)) "" else sprintf(" in format %s", label)
  condition <- structure(
    list(
      message = sprintf(
        "Invalid pattern%s at offset %d: %s",
        where,
        offset,
        reason
      ),
      call = NULL,
      expression = as.integer(expression),
      offset = as.integer(offset),
      reason = reason
    ),
    class = c(
      "vectorscan_error_compile",
      "vectorscan_error",
      "error",
      "condition"
    )
  )
  stop(condition)
}

# Raised from C (src/capture.c) in a build without PCRE2 (#80).
stop_no_pcre2 <- function() {
  stop_vectorscan(
    paste(
      "This build of vectorscan has no PCRE2, so capture groups are",
      "unavailable. Reinstall it with a system PCRE2 or the bundled one."
    ),
    class = "vectorscan_error_unavailable"
  )
}
