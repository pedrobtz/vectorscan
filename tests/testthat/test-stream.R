test_that("matches can span any chunk boundary", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "needle")
  text <- "haystack needle haystack"

  for (cut in seq_len(nchar(text) - 1L)) {
    stream <- hs_stream_open(db)
    first <- hs_stream_scan(stream, substr(text, 1L, cut))
    second <- hs_stream_scan(stream, substr(text, cut + 1L, nchar(text)))
    hs_stream_close(stream)

    matches <- rbind(first, second)
    expect_equal(nrow(matches), 1L, info = cut)
    expect_equal(matches$to, 15, info = cut)
  }
})

test_that("end-anchored matches are reported when the stream closes", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "foo$")
  stream <- hs_stream_open(db)

  expect_equal(nrow(hs_stream_scan(stream, "xfoo")), 0L)
  at_close <- hs_stream_close(stream)

  expect_equal(nrow(at_close), 1L)
  expect_equal(at_close$to, 4)
})

test_that("closed streams cannot be scanned or closed again", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "foo")
  stream <- hs_stream_open(db)
  hs_stream_close(stream)

  expect_output(print(stream), "closed")
  expect_error(
    hs_stream_scan(stream, "foo"),
    "already closed",
    class = "vectorscan_error"
  )
  expect_error(
    hs_stream_close(stream),
    "already closed",
    class = "vectorscan_error"
  )
})

test_that("a stream keeps its database alive", {
  skip_if_not(hs_available())

  make_stream <- function() {
    db <- hs_database(HS_MODE_STREAM)
    hs_compile(db, "foo.*bar")
    hs_stream_open(db)
  }
  stream <- make_stream()
  invisible(gc())

  hs_stream_scan(stream, "foo")
  invisible(gc())
  expect_equal(nrow(hs_stream_scan(stream, "bar")), 1L)
  hs_stream_close(stream)
})

test_that("unclosed streams are released by their finalizer", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "foo")
  for (i in 1:50) {
    stream <- hs_stream_open(db)
    hs_stream_scan(stream, "foo")
  }
  rm(stream)
  expect_no_error(invisible(gc()))
})

test_that("stream scans accept callbacks and stop early", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "o")
  stream <- hs_stream_open(db)
  on.exit(hs_stream_close(stream), add = TRUE)

  seen <- 0L
  count <- hs_stream_scan(stream, "ooooo", callback = function(...) {
    seen <<- seen + 1L
    seen >= 2L
  })

  expect_equal(seen, 2L)
  expect_equal(count, 2L)
})

test_that("streams need a stream-mode database", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo")

  expect_error(hs_stream_open(db))
})

test_that("a stream stays on its database after a recompile (#26)", {
  skip_if_not(hs_available())

  db <- hs_database(bitwOr(HS_MODE_STREAM, HS_MODE_SOM_HORIZON_LARGE))
  hs_compile(db, "foo.*bar", ids = 7L, flags = HS_FLAG_SOM_LEFTMOST)
  stream <- hs_stream_open(db)
  expect_equal(nrow(hs_stream_scan(stream, "foo")), 0L)

  hs_compile(db, "zzz", ids = 1L)
  invisible(gc())
  invisible(gc())

  # The stream reports the original database's match, with its id and its
  # start offset (from the original's HS_FLAG_SOM_LEFTMOST), and closes.
  matches <- hs_stream_scan(stream, "bar")
  expect_identical(matches$id, 7L)
  expect_identical(matches$from, 0)
  expect_identical(matches$to, 6)
  expect_identical(nrow(hs_stream_close(stream)), 0L)

  # The recompiled database is unaffected.
  fresh <- hs_stream_open(db)
  expect_identical(hs_stream_scan(fresh, "foo bar zzz")$id, 1L)
  hs_stream_close(fresh)
})

test_that("an unclosed stream on a replaced database is finalized (#26)", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "foo")
  stream <- hs_stream_open(db)
  hs_stream_scan(stream, "foo")
  hs_compile(db, "bar")
  rm(stream)
  expect_no_error(invisible(gc()))
  fresh <- hs_stream_open(db)
  expect_identical(nrow(hs_stream_scan(fresh, "bar")), 1L)
  hs_stream_close(fresh)
})

test_that("HS_MODE_SOM_HORIZON_SMALL straddles its 2^16-byte horizon (#40)", {
  skip_if_not(hs_available())

  db <- hs_database(bitwOr(HS_MODE_STREAM, HS_MODE_SOM_HORIZON_SMALL))
  hs_compile(db, "foo.*bar", flags = HS_FLAG_SOM_LEFTMOST)
  # A foo...bar match `len` bytes long, starting at offset 2, fed to a
  # stream in chunks of `chunk` bytes.
  scan_match <- function(len, chunk) {
    bytes <- charToRaw(paste0("xx", "foo", strrep("x", len - 6), "bar"))
    stream <- hs_stream_open(db)
    starts <- seq(1, length(bytes), by = chunk)
    matches <- do.call(
      rbind,
      lapply(starts, function(st) {
        hs_stream_scan(stream, bytes[st:min(length(bytes), st + chunk - 1)])
      })
    )
    rbind(matches, hs_stream_close(stream))
  }

  for (chunk in c(1000, 4096, 2^20)) {
    info <- function(len) sprintf("len %.0f, chunk %.0f", len, chunk)
    # Within the horizon Vectorscan guarantees, the start is exact. (Where
    # it stops being exact past 2^16 depends on the chunking: 65,999 bytes
    # in 1,000-byte chunks, 69,631 in 4,096-byte ones.)
    for (len in c(2^16 - 1, 2^16, 2^16 + 1)) {
      m <- scan_match(len, chunk)
      expect_identical(m$from, 2, info = info(len))
      expect_identical(m$to, 2 + len, info = info(len))
    }
    # Well past it, a start in an earlier chunk is unknown: NA rather than
    # Vectorscan's HS_OFFSET_PAST_HORIZON. Within one chunk Vectorscan may
    # still know it. The end is exact either way.
    m <- scan_match(2^18, chunk)
    if (chunk < 2^18) {
      expect_identical(m$from, NA_real_, info = info(2^18))
    } else {
      expect_true(m$from %in% c(2, NA), info = info(2^18))
    }
    expect_identical(m$to, 2 + 2^18, info = info(2^18))
  }
})
