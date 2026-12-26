# The function the C match handler calls, as wrapper(id, from, to, flags),
# under R_ToplevelExec() (src/vectorscan.c), which hides the caller's
# handlers and restarts. It calls `callback(id, from, to, flags, context)`
# with `context` as a value (#77), and stops the scan only when the callback
# returns a single TRUE (#84). What the callback raises is kept in its
# state, to be re-signalled once the scan has returned (finish_callback()):
# an error stops the scan and is re-raised as it is; warnings and messages
# are muffled here and signalled again, in order, to the caller's handlers
# (#103).
make_match_callback <- function(callback, database, context) {
  if (is.null(callback)) {
    return(NULL)
  }

  if (!is.function(callback)) {
    stop_argument("`callback` must be a function or `NULL`.")
  }

  force(callback)
  force(database)
  force(context)
  state <- new.env(parent = emptyenv())
  state$conditions <- list()
  keep <- function(condition, restart) {
    state$conditions[[length(state$conditions) + 1L]] <- condition
    tryInvokeRestart(restart)
  }
  wrapper <- function(id, from, to, flags) {
    withCallingHandlers(
      tryCatch(
        {
          from <- normalize_match_from(database, id, from)
          isTRUE(callback(id, from, to, flags, context))
        },
        error = function(e) {
          state$error <- e
          TRUE
        }
      ),
      warning = function(w) keep(w, "muffleWarning"),
      message = function(m) keep(m, "muffleMessage")
    )
  }
  attr(wrapper, "state") <- state
  wrapper
}

# After the scan: the callback's warnings and messages, then its error.
finish_callback <- function(callback) {
  state <- attr(callback, "state", exact = TRUE)
  if (is.null(state)) {
    return(invisible())
  }
  resignal_callback_conditions(state)
  if (!is.null(state$error)) {
    stop(state$error)
  }
  invisible()
}

resignal_callback_conditions <- function(state) {
  conditions <- state$conditions
  state$conditions <- list()
  for (condition in conditions) {
    if (inherits(condition, "warning")) {
      warning(condition)
    } else {
      message(condition)
    }
  }
}

# Raised from C (finish_scan() in src/vectorscan.c) when the callback left
# the scan other than by returning: an interrupt, or a restart such as
# "abort". Vectorscan has stopped and freed what it used; what the callback
# raised is re-signalled, then a condition of class `interrupt`, which the
# caller's interrupt handlers see. Unhandled, it returns to the top level
# as an interrupt does (#80).
signal_callback_exit <- function(callback) {
  resignal_callback_conditions(attr(callback, "state", exact = TRUE))
  condition <- structure(
    list(
      message = paste(
        "A callback was interrupted, or left the scan by a restart;",
        "the scan was stopped."
      ),
      call = NULL
    ),
    class = c("vectorscan_interrupt", "interrupt", "condition")
  )
  signalCondition(condition)
  invokeRestart("abort")
}

normalize_match_from <- function(database, ids, from) {
  # HS_OFFSET_PAST_HORIZON (~0ULL): the start of match lies beyond the SOM
  # horizon of a stream-mode database, so it is unknown.
  from[!is.na(from) & from >= 1.8e19] <- NA_real_
  if (length(ids) == 0L || length(database$pattern_ids) == 0L) {
    return(from)
  }

  # A start is known only when every pattern with the id has
  # HS_FLAG_SOM_LEFTMOST (#74).
  from[!som_known(database, ids)] <- NA_real_
  from
}

as_match_data_frame <- function(matches, database) {
  out <- data.frame(
    id = as.integer(matches$id),
    from = as.numeric(matches$from),
    to = as.numeric(matches$to),
    flags = as.integer(matches$flags)
  )
  out$from <- normalize_match_from(database, out$id, out$from)
  out
}

#' Scan one block of data
#'
#' @param database A compiled block-mode `hs_database`.
#' @param data A raw vector or string. A string is scanned as its UTF-8
#'   bytes (a `"bytes"` string as its bytes); when a pattern has
#'   [HS_FLAG_UTF8], invalid UTF-8 in it is an error of class
#'   `vectorscan_error_invalid_utf8`, as for the [verbs][hs_verbs]. A raw
#'   vector is scanned as it is, unchecked.
#' @param callback Optional function called as
#'   `callback(id, from, to, flags, context)` for each match. Return `TRUE`
#'   (a single `TRUE`) to stop scanning; any other value, `NULL`, `NA` and
#'   `1` included, continues. See "Callbacks".
#' @param context Optional object passed to `callback` as it is, never
#'   evaluated: a symbol or a call arrives as itself.
#' @return Without `callback`, a data frame with one row per match and
#'   columns `id` (the pattern's id), `from` (the zero-based byte offset at
#'   which the match starts: `NA` unless every pattern with that id was
#'   compiled with [HS_FLAG_SOM_LEFTMOST]), `to` (the offset just past its
#'   end) and `flags` (Vectorscan's match flags, always 0). With
#'   `callback`, the number of callback invocations, invisibly.
#' @section Callbacks:
#' The callback runs inside Vectorscan's scan, where the caller's condition
#' handlers and restarts cannot be reached directly, so what it raises is
#' passed on once the scan has returned:
#'
#' * an error stops the scan and is re-raised as it was, with its class;
#' * warnings and messages do not stop it, and are signalled again, in the
#'   order they were raised, so `suppressWarnings()`,
#'   `withCallingHandlers()` and the like around the scan see them, after
#'   the scan rather than while it runs;
#' * an interrupt, or a restart such as `invokeRestart("abort")`, stops the
#'   scan and is signalled as a condition of class `vectorscan_interrupt`,
#'   which inherits from `interrupt`; unhandled, it returns to the top level
#'   as an interrupt does.
#'
#' Other conditions (from `signalCondition()`) and restarts set up around
#' the scan are not seen from inside the callback.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database()
#'   hs_compile(db, "foo")
#'   hs_scan(db, "foo")
#'
#'   # Stop at the first match
#'   hs_scan(db, "foo foo", callback = function(id, from, to, flags, context) {
#'     TRUE
#'   })
#' }
hs_scan <- function(database, data, callback = NULL, context = NULL) {
  check_database(database, compiled = TRUE)
  # A callback may recompile the handle; the scan and its results stay on
  # the database as it was when the scan started.
  database <- snapshot_database(database)

  has_callback <- !is.null(callback)
  callback <- make_match_callback(callback, database, context)
  matches <- .Call(
    vctrsn_hs_scan,
    database$ptr,
    database$scratch,
    as_hs_raw(data, check = utf8_check(database)),
    callback
  )
  finish_callback(callback)

  if (has_callback) {
    return(invisible(matches))
  }

  as_match_data_frame(matches, database)
}

#' Scan vectored data
#'
#' @inheritParams hs_scan
#' @param data A raw vector, character vector, or list of raw vectors/strings.
#'   Strings are scanned and checked as in [hs_scan()]. Zero blocks
#'   (`character()`, `list()`) are scanned as empty input.
#' @return The same as [hs_scan()]; offsets count from the start of the
#'   first block, as if the blocks were concatenated.
#' @inheritSection hs_scan Callbacks
#' @section Repeated matches:
#' Vectorscan can report a match more than once in vectored mode where block
#' mode reports it once (#60, upstream VectorCamp/vectorscan#452). It
#' happens when the match ends at the end of a block, or one byte before a
#' final newline, and the pattern can also end there through `$`, `\z`,
#' `\Z`, `\b` or `\B`: `c|c$` on `"c"`, or `e$` with [HS_FLAG_MULTILINE] on
#' `"e\n"`, for example. The copies have the same `id` and `to`. The
#' package passes each one on as Vectorscan reports it, to a callback as
#' well as in the data frame.
#'
#' To get block mode's matches, use
#' `m <- m[order(m$from), ]; m[!duplicated(m[c("id", "to")]), ]`. The sort
#' matters only under [HS_FLAG_SOM_LEFTMOST], where the copies can have
#' different starts and the smaller is block mode's. Patterns that share an
#' id can make block mode itself report an `id` and `to` twice, and the
#' recipe drops those too.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database(HS_MODE_VECTORED)
#'   hs_compile(db, "foobar")
#'   hs_scan_vector(db, c("foo", "bar"))
#' }
hs_scan_vector <- function(database, data, callback = NULL, context = NULL) {
  check_database(database, compiled = TRUE)
  # A callback may recompile the handle; the scan and its results stay on
  # the database as it was when the scan started.
  database <- snapshot_database(database)

  has_callback <- !is.null(callback)
  callback <- make_match_callback(callback, database, context)
  matches <- .Call(
    vctrsn_hs_scan_vector,
    database$ptr,
    database$scratch,
    as_hs_raw_list(data, check = utf8_check(database)),
    callback
  )
  finish_callback(callback)

  if (has_callback) {
    return(invisible(matches))
  }

  as_match_data_frame(matches, database)
}
