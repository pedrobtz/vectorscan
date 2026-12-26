# File-level definitions the tests share live in helper files: under
# devtools::test(shuffle = TRUE) a definition left in a test file can run
# after the test that uses it.

# `n` strings "k=<8 digits>vvv...", each `len` bytes after the "k=": text
# about the size of PCRE2's interpreter frame vector (test-capture-interp.R).
frame_sized <- function(n, len) {
  sprintf("k=%08d%s", seq_len(n), strrep("v", len - 8L))
}

# The rows whose text is not the expected text: integer() when all agree,
# and a short failure message when they do not.
wrong_rows <- function(got, expected) {
  which(is.na(got) != is.na(expected) | (!is.na(got) & got != expected))
}

# One scan per entry point that takes a callback, each with its own
# database: `run(callback, context)` scans, and `want` is the number of
# matches the same scan finds without a callback (the oracle for a callback
# that does not stop it). The stream scans open their own stream.
callback_scans <- function() {
  block <- hs_compile("a")
  vectored <- hs_compile(hs_database(HS_MODE_VECTORED), "a")
  streaming <- hs_compile(hs_database(HS_MODE_STREAM), "a")
  at_end <- hs_compile(hs_database(HS_MODE_STREAM), c("a$", "aa$"))
  close_with <- function(callback = NULL, context = NULL) {
    stream <- hs_stream_open(at_end)
    hs_stream_scan(stream, "aa")
    hs_stream_close(stream, callback, context)
  }
  scan_stream <- function(callback = NULL, context = NULL) {
    stream <- hs_stream_open(streaming)
    on.exit(hs_stream_close(stream))
    hs_stream_scan(stream, "aaaa", callback, context)
  }
  list(
    hs_scan = list(
      run = function(callback, context = NULL) {
        hs_scan(block, "aaaa", callback, context)
      },
      want = nrow(hs_scan(block, "aaaa"))
    ),
    hs_scan_vector = list(
      run = function(callback, context = NULL) {
        hs_scan_vector(vectored, c("aa", "aa"), callback, context)
      },
      want = nrow(hs_scan_vector(vectored, c("aa", "aa")))
    ),
    hs_stream_scan = list(run = scan_stream, want = nrow(scan_stream())),
    hs_stream_close = list(run = close_with, want = nrow(close_with()))
  )
}
