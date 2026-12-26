# Classed errors from the C layer (#80) and the branches of it R can reach
# that no other test does (#99). The branches R cannot reach are listed, with
# the reason for each, in .agents/assurance.md.

test_that("a PCRE2 compile error is a vectorscan_error_compile (#80)", {
  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")

  err <- expect_error(hs_capture("(a", "a"), class = "vectorscan_error_compile")
  expect_s3_class(err, "vectorscan_error")
  expect_identical(err$expression, 0L)
  expect_identical(err$offset, 2L)
  expect_type(err$reason, "character")
  # PCRE2 reports the unmatched parenthesis at it (3) in 10.46 and after it
  # (4) in 10.48 and 10.49, so either is PCRE2's answer.
  err <- expect_error(
    hs_capture_compile("abc)", jit = FALSE),
    class = "vectorscan_error_compile"
  )
  expect_true(err$offset %in% c(3L, 4L))
  # A compiled pattern still works afterwards.
  expect_identical(hs_capture("(a)", "a")$V1, "a")
})

test_that("a build without PCRE2 raises vectorscan_error_unavailable (#80)", {
  err <- expect_error(
    vectorscan:::stop_no_pcre2(),
    class = "vectorscan_error_unavailable"
  )
  expect_s3_class(err, "vectorscan_error")
  skip_if_not(is.null(vectorscan:::pcre2_info()), "built with PCRE2")
  expect_error(hs_capture("(a)", "a"), class = "vectorscan_error_unavailable")
})

test_that("match buffers that cannot grow raise vectorscan_error_nomem (#80)", {
  skip_if_not(hs_available())

  # The next match buffer holds one match, so the second cannot be kept:
  # what a failed realloc() in the match handler does.
  capacity <- function() {
    .Call(vectorscan:::vctrsn_test_match_capacity, 1)
  }
  live <- function() {
    gc()
    .Call(vectorscan:::vctrsn_test_matches, FALSE)
  }
  db <- hs_compile("a")
  vdb <- hs_compile(hs_database(HS_MODE_VECTORED), "a")
  sdb <- hs_compile(hs_database(HS_MODE_STREAM), "a")
  calls <- list(
    hs_scan = function() hs_scan(db, "aaa"),
    hs_scan_vector = function() hs_scan_vector(vdb, c("aa", "a")),
    hs_match = function() hs_match(db, c("a", "aa")),
    hs_stream_scan = function() {
      stream <- hs_stream_open(sdb)
      on.exit(hs_stream_close(stream))
      hs_stream_scan(stream, "aaa")
    }
  )
  for (name in names(calls)) {
    capacity()
    err <- expect_error(calls[[name]](), class = "vectorscan_error_nomem")
    expect_s3_class(err, "vectorscan_error_native")
    expect_identical(live(), 0L, info = name)
    # The one-shot limit is gone, and the scratch is free.
    expect_identical(nrow(calls[[name]]()), 3L, info = name)
  }

  # A stream whose matches could not be kept is stopped (#73).
  stream <- hs_stream_open(sdb)
  capacity()
  expect_error(hs_stream_scan(stream, "aa"), class = "vectorscan_error_nomem")
  expect_output(print(stream), "stopped")
  expect_error(
    hs_stream_scan(stream, "a"),
    class = "vectorscan_error_scan_terminated"
  )
  expect_identical(nrow(hs_stream_close(stream)), 0L)
})

test_that("the verbs skip NA elements (#99)", {
  skip_if_not(hs_available())

  # CHAR(NA_STRING) is "NA", which "N" would match.
  expect_identical(hs_match("N", c("NA", NA))$input, 1L)
  expect_identical(hs_count("N", c("NA", NA)), c(1L, NA))
  expect_identical(hs_detect("N", c(NA, "NA")), c(NA, TRUE))
})

test_that("an unknown PCRE2 error code has a message (#99)", {
  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")

  expect_identical(
    .Call(vectorscan:::vctrsn_pcre2_error_message, 1000000L),
    "unknown PCRE2 error"
  )
  expect_match(
    .Call(vectorscan:::vctrsn_pcre2_error_message, -47L),
    "match limit"
  )
})
