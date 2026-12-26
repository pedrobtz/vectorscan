#' Open a stream
#'
#' @param database A compiled stream-mode `hs_database`.
#' @return An `hs_stream` object.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database(HS_MODE_STREAM)
#'   hs_compile(db, "foo")
#'   stream <- hs_stream_open(db)
#'   hs_stream_scan(stream, "foo")
#'   hs_stream_close(stream)
#' }
hs_stream_open <- function(database) {
  check_database(database, compiled = TRUE)

  # The stream lives on the database it was opened on. A later hs_compile()
  # replaces the handle's pointers and metadata, so the stream keeps a
  # snapshot of them: its external pointer protects the snapshot, which
  # holds the original database and scratch (#26).
  database <- snapshot_database(database)
  stream <- new.env(parent = emptyenv())
  stream$ptr <- .Call(
    vctrsn_hs_stream_open,
    database$ptr,
    database
  )
  stream$database <- database
  class(stream) <- "hs_stream"
  stream
}

# "open", "stopped", "closed" or "invalid". The state is kept in C, with
# the stream (vctrsn_stream_t), so that a copy restored by readRDS(), whose
# pointer is gone, reads as invalid rather than as a stale flag (#73, #106).
stream_state <- function(stream) {
  .Call(vctrsn_hs_stream_state, stream$ptr)
}

#' @export
print.hs_stream <- function(x, ...) {
  state <- stream_state(x)
  cat(sprintf("<hs_stream: %s>\n", state))
  note <- switch(
    state,
    stopped = "  a scan stopped it, so it scans nothing more; close it to free it",
    invalid = "  the handle is no longer valid; open a new stream",
    NULL
  )
  if (!is.null(note)) {
    cat(note, "\n", sep = "")
  }
  invisible(x)
}

check_stream <- function(stream) {
  if (!inherits(stream, "hs_stream")) {
    stop_argument("`stream` must be an `hs_stream` object.")
  }
  if (identical(stream_state(stream), "closed")) {
    stop_argument("`stream` is already closed.")
  }

  invisible(stream)
}

#' Scan a stream chunk
#'
#' A callback that stops the scan, by returning `TRUE` or by an error or an
#' interrupt, ends the stream: Vectorscan scans nothing more on it, so a
#' later `hs_stream_scan()` fails with an error of class
#' `vectorscan_error_scan_terminated`, and [hs_stream_close()] frees it and
#' returns no matches. `print()` shows such a stream as stopped. So does a
#' scan whose matches could not be kept for lack of memory.
#'
#' @param stream An open `hs_stream`.
#' @param data A raw vector or string, scanned and checked as in
#'   [hs_scan()].
#' @inheritParams hs_scan
#' @return As for [hs_scan()], with offsets counted from the start of the
#'   stream; `from` is also `NA` for a start beyond the database's
#'   start-of-match horizon.
#' @inheritSection hs_scan Callbacks
#' @section Repeated matches:
#' A match that ends at the end of a chunk can be reported twice, by the
#' call that scans that chunk and again by the next call that scans data,
#' when the pattern can also end there through `\b`, `\B` or a multi-line
#' `$` (#60, upstream VectorCamp/vectorscan#452): `c|c\b` on `"c"` then
#' `" x"`, for example. The repeat has the same `id` and `to`, and is passed
#' on as Vectorscan reports it, to a callback too. To drop it, keep the
#' earlier calls' matches whose `to` is the offset where this chunk starts,
#' and skip a match here with the same `id` and `to`. [hs_stream_close()]
#' can repeat a match too.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database(HS_MODE_STREAM)
#'   hs_compile(db, "foo.*bar")
#'   stream <- hs_stream_open(db)
#'   hs_stream_scan(stream, "foo and ")
#'   # A match can span chunks; `to` counts from the start of the stream.
#'   hs_stream_scan(stream, "then bar")
#'   hs_stream_close(stream)
#' }
hs_stream_scan <- function(stream, data, callback = NULL, context = NULL) {
  check_stream(stream)

  database <- stream$database
  has_callback <- !is.null(callback)
  callback <- make_match_callback(callback, database, context)
  matches <- .Call(
    vctrsn_hs_stream_scan,
    stream$ptr,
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

#' Close a stream
#'
#' Reports the matches that are only known at the end of the stream (a
#' pattern anchored with `$`, say) and frees the stream. A stream a callback
#' stopped (see [hs_stream_scan()]) has none to report: closing it only
#' frees it. A close that fails, as one called from a callback of a scan on
#' the same database does (`vectorscan_error_scratch_in_use`), leaves the
#' stream open, so a later close still works.
#'
#' @inheritParams hs_stream_scan
#' @param callback Optional function called as
#'   `callback(id, from, to, flags, context)` for each match found at the
#'   end of the stream. Return `TRUE` (a single `TRUE`) to report no more;
#'   any other value continues. The stream is freed either way.
#' @return As for [hs_stream_scan()], for the matches found while closing.
#' @inheritSection hs_scan Callbacks
#' @section Repeated matches:
#' Closing can report again a match that [hs_stream_scan()] already
#' returned, when it ends at the end of the stream, or one byte before a
#' final newline, and the pattern can also end there through `$`, `\z`,
#' `\Z` or `\b` (#60, upstream VectorCamp/vectorscan#452): `c|c$` on `"c"`,
#' or `^ERROR.*$` with [HS_FLAG_MULTILINE] on a log that ends in a newline.
#' The repeat has the same `id` and `to`, and is passed on as Vectorscan
#' reports it, to a callback too. To get block mode's matches, drop the rows
#' here whose `id` and `to` appear among the scans' matches. Under
#' [HS_FLAG_SOM_LEFTMOST] the copies can have different starts, and the
#' smaller is block mode's: `c|bc$` on `"bc"` gives `from = 1` in the scan
#' and `from = 0` here.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database(HS_MODE_STREAM)
#'   # A match anchored to the end is only known when the stream closes.
#'   hs_compile(db, "bar$")
#'   stream <- hs_stream_open(db)
#'   hs_stream_scan(stream, "foobar")
#'   hs_stream_close(stream)
#' }
hs_stream_close <- function(stream, callback = NULL, context = NULL) {
  check_stream(stream)

  database <- stream$database
  has_callback <- !is.null(callback)
  callback <- make_match_callback(callback, database, context)
  matches <- .Call(
    vctrsn_hs_stream_close,
    stream$ptr,
    database$scratch,
    callback
  )
  finish_callback(callback)

  if (has_callback) {
    return(invisible(matches))
  }

  as_match_data_frame(matches, database)
}

#' Size of a stream's state
#'
#' The number of bytes of state each open stream of a stream-mode database
#' needs, a measure of the memory cost of keeping many streams open.
#'
#' @param database A compiled stream-mode `hs_database`.
#' @return A single number of bytes.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database(HS_MODE_STREAM)
#'   hs_compile(db, c("foo.*bar", "baz"))
#'   hs_stream_size(db)
#' }
hs_stream_size <- function(database) {
  check_database(database, compiled = TRUE)
  .Call(vctrsn_hs_stream_size, database$ptr)
}
