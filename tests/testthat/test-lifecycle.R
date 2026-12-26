# Out-of-order use of the long-lived handles (#41): each sequence asserts the
# documented condition class, and that the handle (or the original it was
# copied from) still scans correctly afterwards. The stream's own sequences
# are in test-stream.R.

restored <- function(x) {
  path <- withr::local_tempfile(.local_envir = parent.frame())
  saveRDS(x, path)
  readRDS(path)
}

test_that("hs_database: use before compile is refused", {
  db <- hs_database()
  expect_error(
    hs_scan(db, "foo"),
    "not been compiled",
    class = "vectorscan_error"
  )
  expect_error(
    hs_serialize(db),
    "not been compiled",
    class = "vectorscan_error"
  )
  expect_error(
    hs_match(db, "foo"),
    "not been compiled",
    class = "vectorscan_error"
  )
})

test_that("hs_database: a recompile replaces the patterns", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, c(a = "foo"), ids = 3L)
  hs_compile(db, c(b = "bar"), ids = 5L)
  invisible(gc())

  out <- hs_scan(db, "foo bar")
  expect_identical(out$id, 5L)
  expect_identical(out$to, 7)
  expect_identical(hs_match(db, "foo bar")$pattern, "b")
})

test_that("hs_database: a re-entrant scan from a callback is refused, then the database scans", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo")
  expect_error(
    hs_scan(db, "foo", callback = function(...) {
      hs_scan(db, "foo")
      FALSE
    }),
    class = "vectorscan_error_scratch_in_use"
  )
  out <- hs_scan(db, "foo foo")
  expect_identical(out$to, c(3, 7))
})

test_that("hs_database: a recompile from inside a callback does not change the running scan", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo", ids = 5L, flags = HS_FLAG_SOM_LEFTMOST)
  froms <- numeric()
  hs_scan(db, "foo foo", callback = function(id, from, to, flags, context) {
    froms <<- c(froms, from)
    if (length(froms) == 1L) {
      hs_compile(db, "zzz", ids = 0L)
    }
    FALSE
  })
  # Both matches are the original database's, with its SOM offsets.
  expect_identical(froms, c(0, 4))
  expect_identical(hs_scan(db, "foo zzz")$id, 0L)

  vdb <- hs_database(HS_MODE_VECTORED)
  hs_compile(vdb, "foo", ids = 5L, flags = HS_FLAG_SOM_LEFTMOST)
  froms <- numeric()
  hs_scan_vector(vdb, c("foo", " foo"), callback = function(id, from, ...) {
    froms <<- c(froms, from)
    if (length(froms) == 1L) {
      hs_compile(vdb, "zzz", ids = 0L)
    }
    FALSE
  })
  expect_identical(froms, c(0, 4))
})

test_that("hs_database: serializing from inside a callback gives the same database", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, c("foo", "ba+r"))
  bytes <- NULL
  hs_scan(db, "foo", callback = function(...) {
    bytes <<- hs_serialize(db)
    FALSE
  })
  text <- "foo baar bar foo"
  expect_identical(hs_scan(hs_deserialize(bytes), text), hs_scan(db, text))
})

test_that("hs_database: a handle restored by readRDS() is refused with a class", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo")
  copy <- restored(db)

  expect_error(
    hs_scan(copy, "foo"),
    "no longer valid",
    class = "vectorscan_error_invalid_handle"
  )
  expect_error(hs_serialize(copy), class = "vectorscan_error_invalid_handle")
  expect_error(
    hs_database_size(copy),
    class = "vectorscan_error_invalid_handle"
  )
  expect_error(
    hs_detect(copy, "foo"),
    class = "vectorscan_error_invalid_handle"
  )

  sdb <- hs_database(HS_MODE_STREAM)
  hs_compile(sdb, "foo")
  expect_error(
    hs_stream_open(restored(sdb)),
    class = "vectorscan_error_invalid_handle"
  )
  stream <- restored(hs_stream_open(sdb))
  expect_error(
    hs_stream_scan(stream, "foo"),
    class = "vectorscan_error_invalid_handle"
  )

  # The original is untouched, and so is a recompiled copy.
  expect_identical(hs_scan(db, "foo")$to, 3)
  hs_compile(copy, "bar")
  expect_identical(hs_scan(copy, "bar")$to, 3)
})

test_that("hs_capture_pattern: a pattern restored by readRDS() is refused with a class", {
  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")

  p <- hs_capture_compile("(\\w+)=(\\d+)")
  copy <- restored(p)
  expect_error(
    hs_capture(copy, "a=1"),
    "no longer valid",
    class = "vectorscan_error_invalid_handle"
  )
  expect_identical(hs_capture(p, "a=1"), data.frame(V1 = "a", V2 = "1"))
})

test_that("hs_capture_rules: rules restored by readRDS() are refused with a class", {
  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")

  rules <- hs_capture_compile(c(
    kv = "(?<k>\\w+)=(?<v>\\d+)",
    kv = "(?<k>\\w+):(?<v>\\d+)"
  ))
  copy <- restored(rules)
  x <- c("a=1", "b:2", "none")
  expect_error(
    hs_capture(copy, x),
    "no longer valid",
    class = "vectorscan_error_invalid_handle"
  )
  out <- hs_capture(rules, x)
  expect_identical(out$k, c("a", "b", NA))
  expect_identical(out$v, c("1", "2", NA))
})
