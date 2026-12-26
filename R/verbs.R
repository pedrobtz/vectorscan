#' Vectorized matching over a character vector
#'
#' These functions scan every element of a character vector against a set of
#' patterns in one call, in C, reusing one scratch space. They are the
#' R-shaped layer over [hs_scan()]:
#'
#' * `hs_detect()` -- does any pattern match each element? Like [grepl()] for
#'   many patterns at once.
#' * `hs_count()` -- how many matches in each element.
#' * `hs_match()` -- every match, as a data frame with the element, the
#'   pattern, the byte offsets and the matched text.
#' * `hs_extract()` -- the matched text for each element, as a list.
#'
#' `patterns` is either a compiled block-mode [hs_database()] or the patterns
#' themselves, in any form [hs_compile()] accepts (a character vector,
#' possibly named, or a rules data frame). Given patterns, `hs_match()` and
#' `hs_extract()` compile them with [HS_FLAG_SOM_LEFTMOST] so that start
#' offsets, and hence the matched text, are known; pass `som = FALSE` to skip
#' that. Vectorscan cannot combine that flag with [HS_FLAG_SINGLEMATCH],
#' [HS_FLAG_PREFILTER], [HS_FLAG_QUIET] or [HS_FLAG_COMBINATION], nor give it
#' to the sub-expressions of a combination, so those patterns are compiled
#' without it. Given a database, start offsets exist only for patterns
#' compiled with that flag. `from` and `match` are `NA` for the others.
#'
#' Vectorscan reports only the id of the pattern that matched, so
#' `hs_match()`, `hs_extract()` and `per_pattern = TRUE` need each pattern
#' to have its own id: given patterns or a database in which two patterns
#' share an id, they fail with an error of class
#' `vectorscan_error_duplicate_ids`. `per_pattern = TRUE` also needs the
#' database's pattern ids, which a database deserialized without them lacks
#' (`vectorscan_error_unknown_ids`).
#'
#' Offsets are zero-based byte offsets into the UTF-8 encoding of each
#' element: `from` is where the match starts and `to` where it ends, so the
#' match is bytes `from + 1` to `to`. Vectorscan reports every position at
#' which a pattern matches, so `a+` matches three times in `"aaa"` (ending at
#' 1, 2 and 3); use [HS_FLAG_SINGLEMATCH] to report each pattern once per
#' element.
#'
#' `NA` elements give `NA` results.
#'
#' @section Encodings and invalid UTF-8:
#' Each element is scanned as the bytes of its UTF-8 form: latin1 and other
#' native strings are translated first, and strings marked `"bytes"` are
#' scanned as their bytes, untranslated. A native string that the session's
#' locale cannot translate (any non-ASCII string in the C locale, for
#' example, such as a line [readLines()] read from a UTF-8 file there) is
#' scanned as its bytes too, as if it were marked `"bytes"`. When a pattern
#' is compiled with [HS_FLAG_UTF8] or starts with `(*UTF8)` or `(*UTF)` (or
#' a database's flags are unknown, as after
#' [hs_deserialize()] of bytes without their attributes), every element must
#' be valid UTF-8, as [validUTF8()] has it: Vectorscan's results on invalid
#' UTF-8 are undefined. Otherwise the call fails, before anything is scanned,
#' with an error of class `vectorscan_error_invalid_utf8` whose `index` field
#' lists the invalid elements (see [vectorscan-errors]). To scan the rest,
#' make them `NA` (`x[!validUTF8(x)] <- NA`), or repair them
#' (`iconv(x, "UTF-8", "UTF-8", sub = "byte")`), or compile without
#' [HS_FLAG_UTF8] to match bytes.
#'
#' @param patterns A compiled block-mode `hs_database`, or patterns to compile
#'   (see Details).
#' @param x A character vector to scan, of at most `.Machine$integer.max`
#'   elements.
#' @param per_pattern `TRUE` or `FALSE`. For `hs_detect()` and `hs_count()`:
#'   return a matrix with one column per pattern instead of one value per
#'   element.
#' @param som `TRUE` or `FALSE`. For `hs_match()` and `hs_extract()` when
#'   `patterns` are compiled on the fly: request start-of-match offsets.
#' @return
#' * `hs_detect()`: a logical vector the length of `x`, or with
#'   `per_pattern = TRUE` a logical matrix with a column per pattern.
#' * `hs_count()`: an integer vector, or an integer matrix.
#' * `hs_match()`: a data frame with columns `input` (index into `x`), `id`,
#'   `pattern` (the pattern's name, or the expression if it has none),
#'   `from`, `to` and `match`. A `match` that is valid UTF-8 is marked
#'   `"UTF-8"`; one that is not (a match that ends inside a character,
#'   without [HS_FLAG_UTF8]) is marked `"bytes"`.
#' * `hs_extract()`: a list the length of `x` of character vectors, marked
#'   as `hs_match()`'s `match` is.
#' @name hs_verbs
#' @examples
#' if (hs_available()) {
#'   x <- c("apple pie", "banana split", NA, "cherry")
#'   rules <- c(fruit = "apple|banana", dessert = "pie|split")
#'
#'   hs_detect(rules, x)
#'   hs_count(rules, x, per_pattern = TRUE)
#'   hs_match(rules, x)
#'   hs_extract(rules, x)
#'
#'   # Compile once, scan many times
#'   db <- hs_compile(rules)
#'   hs_detect(db, x)
#' }
NULL

#' @rdname hs_verbs
#' @export
hs_detect <- function(patterns, x, per_pattern = FALSE) {
  check_flag(per_pattern, "per_pattern")
  database <- verb_database(patterns, som = FALSE)
  x <- check_verb_input(x)

  if (!per_pattern) {
    matches <- scan_many(database, x, first_only = TRUE)
    out <- seq_along(x) %in% matches$input
    out[is.na(x)] <- NA
    return(out)
  }

  count_matrix(database, x) > 0L
}

#' @rdname hs_verbs
#' @export
hs_count <- function(patterns, x, per_pattern = FALSE) {
  check_flag(per_pattern, "per_pattern")
  database <- verb_database(patterns, som = FALSE)
  x <- check_verb_input(x)

  if (!per_pattern) {
    matches <- scan_many(database, x, first_only = FALSE)
    out <- tabulate(matches$input, nbins = length(x))
    out[is.na(x)] <- NA_integer_
    return(out)
  }

  count_matrix(database, x)
}

#' @rdname hs_verbs
#' @export
hs_match <- function(patterns, x, som = TRUE) {
  check_flag(som, "som")
  database <- verb_database(patterns, som = som)
  check_distinct_ids(database)
  x <- check_verb_input(x)

  matches <- scan_many(database, x, first_only = FALSE)
  from <- normalize_match_from(database, matches$id, matches$from)

  data.frame(
    input = matches$input,
    id = matches$id,
    pattern = pattern_labels(database, matches$id),
    from = from,
    to = matches$to,
    match = slice_matches(x, matches$input, from, matches$to),
    stringsAsFactors = FALSE
  )
}

#' @rdname hs_verbs
#' @export
hs_extract <- function(patterns, x, som = TRUE) {
  matches <- hs_match(patterns, x, som = som)

  out <- split(matches$match, factor(matches$input, levels = seq_along(x)))
  out <- unname(out)
  out[is.na(x)] <- list(NA_character_)
  out
}

# -- helpers -----------------------------------------------------------------

verb_database <- function(patterns, som) {
  if (is_hs_database(patterns)) {
    check_database(patterns, compiled = TRUE)
    if (!identical(bitwAnd(patterns$mode, HS_MODE_BLOCK), HS_MODE_BLOCK)) {
      stop_argument(
        "`patterns` must be a block-mode database; use hs_stream_scan() or hs_scan_vector() for the other modes.",
        class = "vectorscan_error_mode"
      )
    }
    return(patterns)
  }

  if (!is.character(patterns) && !is.data.frame(patterns)) {
    stop_argument(
      "`patterns` must be an `hs_database`, a character vector or a rules data frame."
    )
  }

  flags <- if (is.data.frame(patterns) && "flags" %in% names(patterns)) {
    normalize_flags(patterns$flags)
  } else {
    HS_FLAG_NONE
  }
  if (som) {
    flags <- with_som(flags, patterns)
  }

  database <- hs_database()
  if (is.data.frame(patterns)) {
    patterns$flags <- flags
    hs_compile(database, patterns)
  } else {
    hs_compile(database, patterns, flags = flags)
  }
  database
}

# HS_FLAG_SOM_LEFTMOST added to the flags of every rule that can take it
# (#88): Vectorscan refuses it with HS_FLAG_SINGLEMATCH, HS_FLAG_PREFILTER,
# HS_FLAG_QUIET and HS_FLAG_COMBINATION, and on a combination's
# sub-expressions (the ids its logical expression names).
with_som <- function(flags, patterns) {
  n <- if (is.data.frame(patterns)) nrow(patterns) else length(patterns)
  flags <- rep_len(flags, n)
  no_som <- Reduce(
    bitwOr,
    c(
      HS_FLAG_SINGLEMATCH,
      HS_FLAG_PREFILTER,
      HS_FLAG_QUIET,
      HS_FLAG_COMBINATION
    )
  )
  ok <- bitwAnd(flags, no_som) == 0L
  combination <- bitwAnd(flags, HS_FLAG_COMBINATION) != 0L
  if (any(combination) && is.data.frame(patterns)) {
    expressions <- as.character(patterns$pattern)
    ids <- if ("id" %in% names(patterns)) {
      patterns$id
    } else {
      seq_len(n) - 1L
    }
    referenced <- unlist(regmatches(
      expressions[combination],
      gregexpr("[0-9]+", expressions[combination])
    ))
    ok <- ok & !ids %in% as.numeric(referenced)
  }
  flags[ok] <- bitwOr(flags[ok], HS_FLAG_SOM_LEFTMOST)
  flags
}

# The longest character vector the verbs take: the C layer tags each match
# with its element's index as an int (#105). A function, so the tests can
# lower it.
verb_input_limit <- function() .Machine$integer.max

# `x` as the verbs scan it: a character vector, with native strings the
# locale cannot translate marked "bytes" (#82).
check_verb_input <- function(x) {
  if (!is.character(x)) {
    stop_argument("`x` must be a character vector.")
  }
  if (length(x) > verb_input_limit()) {
    stop_vectorscan(
      sprintf(
        "`x` must have at most %.0f elements; scan it in parts.",
        verb_input_limit()
      ),
      class = "vectorscan_error_input_length"
    )
  }
  untranslatable_as_bytes(x)
}

# The verbs that say which pattern matched need each pattern to have its own
# id: Vectorscan reports only the id (#74).
check_distinct_ids <- function(database) {
  repeated <- duplicate_ids(database)
  if (length(repeated) > 0L) {
    stop_argument(
      sprintf(
        "Patterns share the id%s %s, and Vectorscan reports only the id, so the result cannot say which of them matched. Give each pattern its own id, or use hs_detect() or hs_count() without `per_pattern`.",
        if (length(repeated) == 1L) "" else "s",
        paste(repeated, collapse = ", ")
      ),
      class = "vectorscan_error_duplicate_ids",
      ids = repeated
    )
  }
  invisible(database)
}

# Invalid UTF-8 in `x` is refused, in C before anything is scanned, when
# the database matches UTF-8 (utf8_check()).
scan_many <- function(database, x, first_only) {
  .Call(
    vctrsn_hs_scan_many,
    database$ptr,
    database$scratch,
    x,
    first_only,
    utf8_check(database)
  )
}

count_matrix <- function(database, x) {
  ids <- database$pattern_ids
  if (length(ids) == 0L) {
    stop_argument(
      paste(
        "`per_pattern = TRUE` needs the database's pattern ids, and this one was deserialized without them.",
        "Keep them with hs_save() and hs_load(), or keep the attributes of hs_serialize()'s bytes (do not drop them with as.vector())."
      ),
      class = "vectorscan_error_unknown_ids"
    )
  }
  check_distinct_ids(database)
  matches <- scan_many(database, x, first_only = FALSE)

  out <- matrix(0L, nrow = length(x), ncol = length(ids))
  if (length(matches$input) > 0L) {
    cell <- cbind(matches$input, match(matches$id, ids))
    counts <- table(
      factor(cell[, 1], levels = seq_along(x)),
      factor(cell[, 2], levels = seq_along(ids))
    )
    out[] <- as.integer(counts)
  }
  out[is.na(x), ] <- NA_integer_
  colnames(out) <- pattern_labels(database, ids)
  out
}

# The pattern's name if it has one, else its expression, else its id (for a
# database whose expressions are unknown, e.g. deserialized).
pattern_labels <- function(database, ids) {
  idx <- match(ids, database$pattern_ids)
  labels <- as.character(ids)
  if (length(database$patterns) == length(database$pattern_ids)) {
    known <- !is.na(idx)
    names <- database$pattern_names[idx[known]]
    exprs <- database$patterns[idx[known]]
    labels[known] <- ifelse(is.na(names), exprs, names)
  }
  labels
}

# Slice each match out of the bytes its element was scanned as. NA where
# the start offset is unknown. A slice is marked UTF-8 only when it is
# valid UTF-8, else "bytes" (#90).
slice_matches <- function(x, input, from, to) {
  out <- rep(NA_character_, length(input))
  ok <- !is.na(from)
  if (!any(ok)) {
    return(out)
  }

  # Only the elements that matched are converted to bytes.
  used <- unique(input[ok])
  bytes <- lapply(enc2utf8(x[used]), charToRaw)
  slot <- match(input[ok], used)
  out[ok] <- mapply(
    function(i, start, end) {
      if (end <= start) {
        return("")
      }
      rawToChar(bytes[[i]][(start + 1):end])
    },
    slot,
    from[ok],
    to[ok],
    USE.NAMES = FALSE
  )
  valid <- validUTF8(out)
  Encoding(out[valid]) <- "UTF-8"
  Encoding(out[!valid]) <- "bytes"
  out
}
