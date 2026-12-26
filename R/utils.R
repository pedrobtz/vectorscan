`%||%` <- function(x, y) {
  if (is.null(x)) {
    y
  } else {
    x
  }
}

#' Is Vectorscan or Hyperscan available?
#'
#' Reports whether this installation was compiled with native
#' Vectorscan/Hyperscan support.
#'
#' @return A single `TRUE` or `FALSE`.
#' @export
#' @examples
#' hs_available()
hs_available <- function() {
  .Call(vctrsn_hs_available)
}

#' @rdname hs_available
#' @return `hs_version()`: the version string of the Vectorscan library the
#'   package was built with (bundled or system), or `NA` in a build without
#'   one.
#' @export
#' @examples
#' hs_version()
hs_version <- function() {
  .Call(vctrsn_hs_version)
}

# Whole numbers that fit R's integer type, as integers. A value outside
# [-.Machine$integer.max, .Machine$integer.max], or not finite, would become
# NA in as.integer() with only a warning, so it is refused (#78).
check_integerish <- function(x, name, len = NULL) {
  if (!is.numeric(x)) {
    stop_argument(sprintf("`%s` must be numeric.", name))
  }

  if (!is.null(len) && length(x) != len) {
    stop_argument(sprintf("`%s` must have length %d.", name, len))
  }

  if (anyNA(x)) {
    stop_argument(sprintf("`%s` must not contain missing values.", name))
  }

  if (any(!is.finite(x)) || any(abs(x) > .Machine$integer.max)) {
    stop_argument(sprintf(
      "`%s` must be within R's integer range (at most %d in absolute value).",
      name,
      .Machine$integer.max
    ))
  }

  if (any(x != floor(x))) {
    stop_argument(sprintf("`%s` must contain whole numbers.", name))
  }

  as.integer(x)
}

check_nonnegative <- function(x, name) {
  if (any(x < 0, na.rm = TRUE)) {
    stop_argument(sprintf("`%s` must be non-negative.", name))
  }

  x
}

# A logical argument: TRUE or FALSE, nothing else (#92).
check_flag <- function(x, name) {
  if (!is.logical(x) || length(x) != 1L || is.na(x)) {
    stop_argument(sprintf("`%s` must be TRUE or FALSE.", name))
  }

  x
}

recycle_or_check <- function(x, n, name) {
  if (length(x) == 1L && n != 1L) {
    rep(x, n)
  } else if (length(x) == n) {
    x
  } else {
    stop_argument(sprintf("`%s` must have length 1 or %d.", name, n))
  }
}

# Vectorscan takes scan lengths as unsigned int, so one block or stream chunk
# holds at most 2^32 - 1 bytes. A longer raw vector is refused rather than
# truncated modulo 2^32 (#36). A string is at most 2^31 - 1 bytes in R, so
# only raw input can reach the limit. A function, so the tests can lower it.
scan_input_limit <- function() 2^32 - 1

check_input_length <- function(data, name) {
  limit <- scan_input_limit()
  if (length(data) > limit) {
    stop_vectorscan(
      sprintf(
        "`%s` must be at most %.0f bytes; scan longer input in stream mode, in chunks.",
        name,
        limit
      ),
      class = "vectorscan_error_input_length"
    )
  }
  data
}

# Strings become the bytes scan_subjects() gives them, so `check` (from
# utf8_check()) refuses invalid UTF-8 for a UTF-8 database. Raw vectors are
# scanned as they are.
as_hs_raw <- function(data, name = "data", check = "none") {
  if (is.raw(data)) {
    return(check_input_length(data, name))
  }

  if (is.character(data) && length(data) == 1L && !is.na(data)) {
    return(charToRaw(scan_subjects(data, check, name)))
  }

  stop_argument(sprintf("`%s` must be a raw vector or a string.", name))
}

as_hs_raw_list <- function(data, name = "data", check = "none") {
  if (is.raw(data)) {
    return(list(check_input_length(data, name)))
  }

  if (is.character(data)) {
    if (anyNA(data)) {
      stop_argument(sprintf("`%s` must not contain missing strings.", name))
    }
    return(lapply(scan_subjects(data, check, name), charToRaw))
  }

  if (is.list(data)) {
    return(lapply(seq_along(data), function(i) {
      as_hs_raw(data[[i]], sprintf("%s[[%d]]", name, i), check)
    }))
  }

  stop_argument(
    sprintf("`%s` must be a raw vector, character vector, or list.", name)
  )
}

# The PCRE2 behind hs_capture(): list(version, jit, source), or NULL when the
# package was built without one.
pcre2_info <- function() {
  .Call(vctrsn_pcre2_info)
}
