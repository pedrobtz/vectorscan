#' Create extended expression parameters
#'
#' `hs_ext()` creates extended compile parameters for one expression. Each
#' is a non-negative whole number, at most 2^53, or `NULL` to leave it unset.
#'
#' @param min_offset,max_offset Optional bounds on the end offset of a match:
#'   it must end at least `min_offset` and at most `max_offset` bytes into
#'   the data.
#' @param min_length Optional minimum length of a match in bytes, from its
#'   start to its end.
#' @param edit_distance,hamming_distance Optional distances: a match may be
#'   within this many edits (insertions, deletions, substitutions) or
#'   substitutions of the expression.
#' @return An object of class `hs_ext`, for `hs_compile()`'s `ext` argument
#'   or a rules data frame's `ext` column.
#' @export
#' @examples
#' hs_ext(min_length = 3)
hs_ext <- function(
  min_offset = NULL,
  max_offset = NULL,
  min_length = NULL,
  edit_distance = NULL,
  hamming_distance = NULL
) {
  flags <- 0L

  min_offset <- normalize_ext_value(min_offset, "min_offset")
  max_offset <- normalize_ext_value(max_offset, "max_offset")
  min_length <- normalize_ext_value(min_length, "min_length")
  edit_distance <- normalize_ext_value(edit_distance, "edit_distance")
  hamming_distance <- normalize_ext_value(hamming_distance, "hamming_distance")

  if (!is.null(min_offset)) {
    flags <- bitwOr(flags, HS_EXT_FLAG_MIN_OFFSET)
  }
  if (!is.null(max_offset)) {
    flags <- bitwOr(flags, HS_EXT_FLAG_MAX_OFFSET)
  }
  if (!is.null(min_length)) {
    flags <- bitwOr(flags, HS_EXT_FLAG_MIN_LENGTH)
  }
  if (!is.null(edit_distance)) {
    flags <- bitwOr(flags, HS_EXT_FLAG_EDIT_DISTANCE)
  }
  if (!is.null(hamming_distance)) {
    flags <- bitwOr(flags, HS_EXT_FLAG_HAMMING_DISTANCE)
  }

  structure(
    list(
      flags = flags,
      min_offset = min_offset %||% 0,
      max_offset = max_offset %||% 0,
      min_length = min_length %||% 0,
      edit_distance = edit_distance %||% 0,
      hamming_distance = hamming_distance %||% 0
    ),
    class = "hs_ext"
  )
}

normalize_ext_value <- function(x, name) {
  if (is.null(x)) {
    return(NULL)
  }

  # Offsets are 64-bit in Vectorscan, so values past .Machine$integer.max
  # are kept as doubles rather than turned into NA by as.integer().
  if (!is.numeric(x)) {
    stop_argument(sprintf("`%s` must be numeric.", name))
  }
  if (length(x) != 1L) {
    stop_argument(sprintf("`%s` must have length 1.", name))
  }
  if (is.na(x)) {
    stop_argument(sprintf("`%s` must not contain missing values.", name))
  }
  if (x != floor(x)) {
    stop_argument(sprintf("`%s` must contain whole numbers.", name))
  }
  check_nonnegative(x, name)
  if (x > 2^53) {
    stop_argument(sprintf("`%s` must be at most 2^53.", name))
  }
  x
}

normalize_ext_list <- function(ext, n) {
  if (is.null(ext)) {
    return(NULL)
  }

  if (inherits(ext, "hs_ext")) {
    return(rep(list(ext), n))
  }

  if (!is.list(ext)) {
    stop_argument("`ext` must be an `hs_ext()` object or list of them.")
  }

  ext <- recycle_or_check(ext, n, "ext")
  ext[vapply(ext, is.null, logical(1))] <- list(hs_ext())
  bad <- !vapply(ext, inherits, logical(1), "hs_ext")
  if (any(bad)) {
    stop_argument("Every element of `ext` must be an `hs_ext()` object.")
  }

  ext
}
