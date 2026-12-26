# File-level definitions the tests share live in helper files: under
# devtools::test(shuffle = TRUE) a definition left in a test file can run
# after the test that uses it.

# The repeated matches of stream and vectored mode (#60, upstream
# VectorCamp/vectorscan#452), and the recipes ?hs_scan_vector,
# ?hs_stream_scan and ?hs_stream_close give for block mode's rows.

# The same patterns in block, vectored and stream mode; a stream database
# with SOM patterns gets the large horizon.
repeat_databases <- function(
  patterns,
  ids = seq_along(patterns) - 1L,
  flags = 0L
) {
  flags <- rep_len(as.integer(flags), length(patterns))
  stream_mode <- HS_MODE_STREAM
  if (any(bitwAnd(flags, HS_FLAG_SOM_LEFTMOST) != 0L)) {
    stream_mode <- bitwOr(stream_mode, HS_MODE_SOM_HORIZON_LARGE)
  }
  compile <- function(mode) {
    hs_compile(hs_database(mode), patterns, ids = ids, flags = flags)
  }
  list(
    block = compile(HS_MODE_BLOCK),
    vectored = compile(HS_MODE_VECTORED),
    stream = compile(stream_mode)
  )
}

# A stream scan of `chunks`, one data frame per call: the scans, then the
# close.
stream_calls <- function(database, chunks) {
  stream <- hs_stream_open(database)
  calls <- lapply(chunks, function(chunk) hs_stream_scan(stream, chunk))
  c(calls, list(hs_stream_close(stream)))
}

match_key <- function(m) paste(m$id, m$to)

# ?hs_scan_vector's recipe, which ?hs_stream_close's comes to for the rows
# of a whole stream: the copy with the smallest start of each (id, to).
drop_repeats <- function(m) {
  m <- m[order(m$from), , drop = FALSE]
  m[!duplicated(m[c("id", "to")]), , drop = FALSE]
}

# ?hs_stream_scan's and ?hs_stream_close's recipes, call by call: a scan
# drops a match whose (id, to) an earlier call reported with `to` at the
# offset where this chunk starts; the close drops one whose (id, to) a scan
# reported, keeping the smaller start under SOM.
drop_stream_repeats <- function(calls, chunks) {
  starts <- cumsum(c(0, nchar(chunks, type = "bytes")))
  kept <- calls[[1]]
  for (k in seq_along(calls)[-1]) {
    m <- calls[[k]]
    if (k <= length(chunks)) {
      earlier <- kept[kept$to == starts[[k]], , drop = FALSE]
      m <- m[!match_key(m) %in% match_key(earlier), , drop = FALSE]
    } else {
      again <- match(match_key(m), match_key(kept))
      for (i in which(!is.na(again))) {
        kept$from[again[[i]]] <- min(kept$from[again[[i]]], m$from[[i]])
      }
      m <- m[is.na(again), , drop = FALSE]
    }
    kept <- rbind(kept, m)
  }
  kept
}

# What the rows `m` of one mode have that block mode's `block` does not,
# as failure messages (character() when every difference is a repeat):
# nothing of block mode's may be missing, and each extra row must repeat an
# (id, to) reported before it, end within one byte of a cut or of the end
# (`bounds`), and, given `call` (the call that reported each row), come
# from a later call than every earlier copy.
repeat_violations <- function(m, block, bounds, call = NULL) {
  out <- character()
  key <- match_key(m)
  block_key <- match_key(block)
  for (k in unique(block_key)) {
    if (sum(key == k) < sum(block_key == k)) {
      out <- c(out, paste("missing", k))
    }
  }
  for (i in seq_len(nrow(m))) {
    earlier <- which(key[seq_len(i - 1L)] == key[[i]])
    if (length(earlier) < sum(block_key == key[[i]])) {
      next
    }
    near <- any((m$to[[i]] - bounds) %in% c(-1, 0))
    later <- is.null(call) || all(call[earlier] < call[[i]])
    if (!length(earlier) || !near || !later) {
      out <- c(out, paste("not a repeat", key[[i]]))
    }
  }
  out
}
