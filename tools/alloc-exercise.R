# The workload of the alloc-failure workflow (.github/workflows/
# alloc-failure.yaml, #29). r-actions fails one allocation per run, the
# Nth after the floor that `--baseline` measures, and checks that the run
# then fails with an out-of-memory error rather than dying or giving a
# wrong answer.
#
# Everything before the `--baseline` exit is setup, under the floor: the
# package, the inputs and the databases. The workload after it scans
# (collecting matches, with a callback, vectored, streaming, the verbs and
# hs_capture() with JIT and in the interpreter), then reads, serializes,
# deserializes and compiles. Each step may fail with the injected error;
# after each one, verify() checks that the same database still returns the
# right matches, so a failure that left the scratch in use or a buffer
# half-filled is caught here. Base R only.

suppressPackageStartupMessages(library(vectorscan))

haystack <- strrep("a", 5000L)
x <- c("needle", "no", "a needle and a needle", NA, "caf\u00e9 needle")
db <- hs_compile(c(a = "a", needle = "needle"), flags = HS_FLAG_UTF8)
vectored <- hs_compile(hs_database(HS_MODE_VECTORED), "a")
streaming <- hs_compile(hs_database(HS_MODE_STREAM), "a")
want_rows <- 5000L
want_count <- c(1L, 0L, 5L, NA, 2L)
blocks <- list(charToRaw(strrep("a", 100L)), charToRaw("ba"))
interpreted <- hs_capture_compile("(\\S+) (needle)", jit = FALSE)

if (identical(commandArgs(TRUE), "--baseline")) {
  quit(save = "no")
}

errors <- character()

verify <- function() {
  stopifnot(
    identical(nrow(hs_scan(db, haystack)), want_rows),
    identical(hs_count(db, x), want_count)
  )
}

step <- function(name, run) {
  tryCatch(run(), error = function(e) {
    errors <<- c(errors, sprintf("%s: %s", name, conditionMessage(e)))
  })
  verify()
}

step("hs_scan", function() {
  stopifnot(identical(nrow(hs_scan(db, haystack)), want_rows))
})
step("hs_scan with a callback", function() {
  n <- 0L
  hs_scan(db, strrep("a", 200L), function(id, from, to, flags, context) {
    n <<- n + 1L
    FALSE
  })
  stopifnot(identical(n, 200L))
})
step("hs_scan_vector", function() {
  stopifnot(identical(nrow(hs_scan_vector(vectored, blocks)), 101L))
})
step("hs_stream_scan", function() {
  stream <- hs_stream_open(streaming)
  got <- nrow(hs_stream_scan(stream, strrep("a", 300L)))
  hs_stream_close(stream)
  stopifnot(identical(got, 300L))
})
step("hs_match", function() {
  stopifnot(identical(nrow(hs_match(db, rep(haystack, 2L))), 2L * want_rows))
})
step("hs_detect", function() {
  stopifnot(identical(hs_detect(db, x), c(TRUE, FALSE, TRUE, NA, TRUE)))
})
step("hs_capture", function() {
  got <- hs_capture("(\\S+) (needle)", x)
  stopifnot(identical(got$V2, c(NA, NA, "needle", NA, "needle")))
})
# The interpreter's frame vector is malloc()ed by PCRE2 inside the loop
# (#72): a failed allocation there is an out-of-memory error, not a row.
step("hs_capture, interpreter", function() {
  got <- hs_capture(interpreted, x)
  stopifnot(identical(got$V2, c(NA, NA, "needle", NA, "needle")))
})
step("hs_info", function() {
  # fixed = TRUE: R's regex engine only warns when it runs out of memory.
  stopifnot(grepl("Mode: BLOCK", hs_info(db), fixed = TRUE))
})
step("hs_serialize and hs_deserialize", function() {
  copy <- hs_deserialize(hs_serialize(db))
  stopifnot(identical(hs_count(copy, x), want_count))
})
step("hs_compile", function() {
  fresh <- hs_compile(c("needle", "hay+"), flags = HS_FLAG_SOM_LEFTMOST)
  stopifnot(identical(hs_count(fresh, x), c(1L, 0L, 2L, NA, 1L)))
})

if (length(errors) > 0L) {
  writeLines(errors)
  quit(save = "no", status = 1L)
}
