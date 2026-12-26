#' Create a Vectorscan database handle
#'
#' Creates an empty database handle. Compile patterns into the handle with
#' `hs_compile()`.
#'
#' @param mode The compile mode: exactly one of `HS_MODE_BLOCK`,
#'   `HS_MODE_STREAM` or `HS_MODE_VECTORED`. A stream-mode database whose
#'   patterns use [HS_FLAG_SOM_LEFTMOST] also needs a start-of-match horizon,
#'   one of the `HS_MODE_SOM_HORIZON_*` constants OR-ed in with [bitwOr()]
#'   (see [vectorscan-constants]).
#' @param platform Reserved for future platform-specific compile options.
#' @return An `hs_database` object.
#' @export
#' @examples
#' db <- hs_database()
#' db
hs_database <- function(mode = HS_MODE_BLOCK, platform = NULL) {
  if (!is.null(platform)) {
    stop_argument(
      "`platform` is reserved for a future release.",
      class = "vectorscan_error_platform"
    )
  }

  new_hs_database(check_mode(mode))
}

new_hs_database <- function(mode = NA_integer_) {
  database <- new.env(parent = emptyenv())
  database$ptr <- NULL
  database$scratch <- NULL
  database$mode <- mode
  database$pattern_ids <- integer()
  database$pattern_flags <- integer()
  database$patterns <- character()
  database$pattern_names <- character()
  class(database) <- "hs_database"
  database
}

# A copy of the handle as it is now: the same database and scratch pointers,
# and the metadata that goes with them. Whatever must keep working on these
# pointers (a stream, a scan whose callback may recompile the handle) uses
# the copy, so a later hs_compile() on the handle cannot change what it sees.
snapshot_database <- function(database) {
  copy <- list2env(
    as.list.environment(database, all.names = TRUE),
    parent = emptyenv()
  )
  class(copy) <- class(database)
  copy
}

check_mode <- function(mode) {
  mode <- check_integerish(mode, "mode", len = 1L)
  check_nonnegative(mode, "mode")

  base_modes <- c(HS_MODE_BLOCK, HS_MODE_STREAM, HS_MODE_VECTORED)
  selected <- bitwAnd(mode, Reduce(bitwOr, base_modes))
  if (!selected %in% base_modes) {
    stop_argument(
      "`mode` must contain exactly one of HS_MODE_BLOCK, HS_MODE_STREAM, or HS_MODE_VECTORED.",
      class = "vectorscan_error_mode"
    )
  }

  mode
}

#' @export
print.hs_database <- function(x, ...) {
  compiled <- is_hs_database_compiled(x)
  # A handle restored by readRDS() looks compiled, but its pointer is gone and
  # asking for the size fails. Printing it must not.
  size <- if (compiled) {
    tryCatch(hs_database_size(x), error = function(e) NULL)
  }
  state <- if (!compiled) {
    "empty"
  } else if (is.null(size)) {
    "invalid"
  } else {
    "compiled"
  }

  cat(sprintf("<hs_database: %s, %s>\n", state, mode_label(x$mode)))
  if (state == "invalid") {
    cat("  the handle is no longer valid; compile or load it again\n")
    return(invisible(x))
  }

  # A compiled database holds at least one pattern, so no ids means they were
  # not restored (serialized bytes without hs_serialize()'s attributes).
  count <- length(x$pattern_ids)
  count <- if (compiled && count == 0L) "unknown" else sprintf("%d", count)
  cat(sprintf("  patterns: %s\n", count))
  if (compiled) {
    cat(sprintf("  size: %.0f bytes\n", size))
  }
  invisible(x)
}

mode_label <- function(mode) {
  if (length(mode) != 1L || is.na(mode)) {
    return("unknown mode")
  }

  if (bitwAnd(mode, HS_MODE_BLOCK) != 0L) {
    "block mode"
  } else if (bitwAnd(mode, HS_MODE_STREAM) != 0L) {
    "stream mode"
  } else if (bitwAnd(mode, HS_MODE_VECTORED) != 0L) {
    "vectored mode"
  } else {
    "unknown mode"
  }
}

is_hs_database <- function(database) {
  inherits(database, "hs_database")
}

is_hs_database_compiled <- function(database) {
  is_hs_database(database) && !is.null(database$ptr)
}

check_database <- function(database, compiled = FALSE) {
  if (!is_hs_database(database)) {
    stop_argument("`database` must be an `hs_database` object.")
  }

  if (compiled && !is_hs_database_compiled(database)) {
    stop_argument("`database` has not been compiled.")
  }

  invisible(database)
}

#' Compile expressions into a database
#'
#' Patterns can be given as a character vector, optionally named, or as a
#' data frame of rules with a `pattern` column and optional `id`, `flags`,
#' `name` and `ext` columns, each read as the argument of the same name
#' (`ext` a list column of [hs_ext()] objects or `NULL`s, as
#' [hs_read_patterns()] writes it). Names label the patterns in the output of
#' [hs_match()][hs_verbs], [hs_detect()][hs_verbs] and friends; a `name`
#' column is character, a factor, or whole numbers (written out in full).
#'
#' Vectorscan reports only a match's id, so patterns that share an id cannot
#' be told apart in the results. `hs_compile()` allows it, as Vectorscan does
#' (a single `ids` value is recycled to every pattern), but the verbs that
#' report which pattern matched refuse such a database (see [hs_verbs]), and
#' a match's start offset is known only when every pattern with its id has
#' [HS_FLAG_SOM_LEFTMOST].
#'
#' `hs_compile(expressions)`, without a database, compiles into a new
#' block-mode database and returns it.
#'
#' @param database An `hs_database` object, or the expressions themselves to
#'   compile into a new block-mode database.
#' @param expressions Character vector of regular expressions, or a data frame
#'   of rules (see Details).
#' @param ids Optional non-negative integer ids, recycled from length 1.
#'   Defaults to zero-based pattern positions.
#' @param flags Optional flags, recycled from length 1: integers built from the
#'   `HS_FLAG_*` constants, or strings of flag letters or names read by
#'   [hs_flags()], such as `"i"` or `"caseless|dotall"`.
#' @param ext Optional `hs_ext()` object, used for every pattern, or a list
#'   of `hs_ext()` objects (`NULL` for none), recycled from length 1.
#' @param literal `TRUE` or `FALSE`. If `TRUE`, the expressions are plain
#'   strings to find, not regular expressions: `"a.b"` matches only `"a.b"`.
#'   Literals compile faster and into smaller databases, and only the flags
#'   `HS_FLAG_CASELESS`, `HS_FLAG_SINGLEMATCH` and `HS_FLAG_SOM_LEFTMOST`
#'   apply; `ext` cannot be used.
#' @return The compiled `hs_database`, invisibly: `database` itself, or a
#'   new block-mode database in the one-call form `hs_compile(patterns)`.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database()
#'   hs_compile(db, "foo")
#'   hs_scan(db, "foo")
#'
#'   # One call, named patterns
#'   db <- hs_compile(c(greeting = "hel+o", number = "[0-9]+"))
#'   hs_match(db, c("hello 42", "nothing"))
#'
#'   # Flags as letters, and plain strings instead of regular expressions
#'   db <- hs_compile(c("Error", "a.b"), flags = "i", literal = TRUE)
#'   hs_detect(db, c("ERROR: x", "a.b", "axb"))
#' }
hs_compile <- function(
  database,
  expressions,
  ids = NULL,
  flags = NULL,
  ext = NULL,
  literal = FALSE
) {
  if (
    !is_hs_database(database) &&
      missing(expressions) &&
      (is.character(database) || is.data.frame(database))
  ) {
    expressions <- database
    database <- hs_database()
  }
  check_database(database)

  check_flag(literal, "literal")

  rules <- normalize_rules(expressions, ids, flags, ext)
  expressions <- rules$pattern
  ids <- rules$id
  flags <- rules$flags
  ext <- rules$ext

  n <- length(expressions)

  ids <- ids %||% seq.int(0L, length.out = n)
  ids <- check_integerish(ids, "ids")
  ids <- recycle_or_check(ids, n, "ids")
  check_nonnegative(ids, "ids")

  flags <- normalize_flags(flags %||% HS_FLAG_NONE)
  flags <- recycle_or_check(flags, n, "flags")

  ext <- normalize_ext_list(ext, n)
  if (literal && !is.null(ext)) {
    stop_argument("`ext` cannot be used with `literal = TRUE`.")
  }

  compiled <- .Call(
    vctrsn_hs_compile,
    enc2utf8(expressions),
    ids,
    flags,
    database$mode,
    ext,
    literal
  )

  # A pattern whose leading verbs turn UTF-8 on is matched as UTF-8 without
  # the flag, so the flags the handle caches say so too: utf8_check() reads
  # them, and hs_serialize() and hs_save() keep them (#83).
  if (!literal) {
    inline <- inline_utf8(expressions)
    flags[inline] <- bitwOr(flags[inline], HS_FLAG_UTF8)
  }

  database$ptr <- compiled$database
  database$scratch <- compiled$scratch
  database$pattern_ids <- ids
  database$pattern_flags <- flags
  database$patterns <- expressions
  database$pattern_names <- rules$name

  invisible(database)
}

# Expressions as a character vector (names optional) or a rules data frame,
# returned as pattern / id / flags / name / ext with ids, flags and ext still
# to check.
normalize_rules <- function(expressions, ids, flags, ext = NULL) {
  if (is.data.frame(expressions)) {
    rules <- expressions
    if (!"pattern" %in% names(rules)) {
      stop_argument("A rules data frame needs a `pattern` column.")
    }
    args <- list(id = ids, flags = flags, ext = ext)
    for (col in names(args)) {
      if (col %in% names(rules) && !is.null(args[[col]])) {
        stop_argument(sprintf(
          "Give `%s` as a column of the rules or as an argument, not both.",
          if (col == "id") "ids" else col
        ))
      }
    }
    expressions <- rules$pattern
    if (is.factor(expressions)) {
      expressions <- as.character(expressions)
    }
    ids <- if ("id" %in% names(rules)) rules$id else ids
    flags <- if ("flags" %in% names(rules)) rules$flags else flags
    ext <- if ("ext" %in% names(rules)) rules$ext else ext
    labels <- if ("name" %in% names(rules)) rule_names(rules$name) else NULL
  } else {
    labels <- names(expressions)
  }

  if (!is.character(expressions)) {
    stop_argument("`expressions` must be a character vector.")
  }
  if (length(expressions) == 0L) {
    stop_argument("`expressions` must contain at least one pattern.")
  }
  if (anyNA(expressions)) {
    stop_argument("`expressions` must not contain missing values.")
  }

  labels <- labels %||% rep(NA_character_, length(expressions))
  labels[!is.na(labels) & labels == ""] <- NA_character_

  list(
    pattern = unname(expressions),
    id = ids,
    flags = flags,
    name = unname(labels),
    ext = ext
  )
}

# A rules data frame's `name` column as labels, the same in every session
# (#86): character as it is, a factor as its labels, whole numbers written
# out in full rather than by as.character(), which rounds and uses
# scientific notation by the session's options.
rule_names <- function(name) {
  if (is.factor(name)) {
    return(as.character(name))
  }
  if (is.character(name)) {
    return(name)
  }
  if (is.numeric(name)) {
    known <- !is.na(name)
    if (all(is.finite(name[known]) & name[known] == floor(name[known]))) {
      out <- rep(NA_character_, length(name))
      # + 0 turns -0 into 0.
      out[known] <- sprintf("%.0f", as.numeric(name[known]) + 0)
      return(out)
    }
  }
  stop_argument(
    "The `name` column of the rules must be character, a factor, or whole numbers."
  )
}

# Which expressions turn UTF-8 mode on with a leading (*UTF8) or (*UTF)
# verb, alone or among other leading verbs such as (*UCP) (#83). The verbs
# are read as bytes, not with a regular expression: when an allocation fails
# inside R's TRE engine, it stops on an assertion or crashes instead of
# reporting it, and every hs_compile() call comes here (#125).
inline_utf8 <- function(expressions) {
  out <- logical(length(expressions))
  for (i in which(startsWith(expressions, "(*"))) {
    out[[i]] <- leading_verbs_utf8(charToRaw(expressions[[i]]))
  }
  out
}

# Whether the run of (*NAME) verbs at the start of `bytes`, each NAME made
# of ASCII letters, digits, `_` and `=`, includes (*UTF8) or (*UTF).
leading_verbs_utf8 <- function(bytes) {
  name_bytes <- charToRaw(paste0(
    c(LETTERS, letters, 0:9, "_", "="),
    collapse = ""
  ))
  open <- charToRaw("(*")
  close <- charToRaw(")")
  at <- 1L
  while (at < length(bytes) && identical(bytes[at:(at + 1L)], open)) {
    end <- match(close, bytes[-seq_len(at + 1L)]) + at + 1L
    if (is.na(end) || end == at + 2L) {
      break
    }
    name <- bytes[(at + 2L):(end - 1L)]
    if (!all(name %in% name_bytes)) {
      break
    }
    if (rawToChar(name) %in% c("UTF8", "UTF")) {
      return(TRUE)
    }
    at <- end + 1L
  }
  FALSE
}

# The ids that more than one pattern of `database` has.
duplicate_ids <- function(database) {
  ids <- database$pattern_ids
  sort(unique(ids[duplicated(ids)]))
}

# Whether a match with each of `ids` has a known start offset: every
# pattern of `database` with that id was compiled with HS_FLAG_SOM_LEFTMOST
# (#74). Vectorscan reports only the id, so one pattern without the flag
# makes the start unknown for all that share its id. An id the database
# does not have is FALSE.
som_known <- function(database, ids) {
  has_som <- bitwAnd(database$pattern_flags, HS_FLAG_SOM_LEFTMOST) != 0L
  without <- database$pattern_ids[!has_som]
  ids %in% database$pattern_ids & !ids %in% without
}

#' Get database information
#'
#' @param database A compiled `hs_database` object.
#' @return A single string reported by Vectorscan/Hyperscan.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database()
#'   hs_compile(db, "foo")
#'   hs_info(db)
#' }
hs_info <- function(database) {
  check_database(database, compiled = TRUE)
  .Call(vctrsn_hs_info, database$ptr)
}

#' Get database size
#'
#' @inheritParams hs_info
#' @return A single number: the size of the compiled database in bytes.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database()
#'   hs_compile(db, "foo")
#'   hs_database_size(db)
#' }
hs_database_size <- function(database) {
  check_database(database, compiled = TRUE)
  .Call(vctrsn_hs_database_size, database$ptr)
}
