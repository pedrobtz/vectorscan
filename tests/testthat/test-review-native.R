# Classed errors from the C layer (#80).

test_that("a PCRE2 compile error is a vectorscan_error_compile (#80)", {
  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")

  err <- expect_error(hs_capture("(a", "a"), class = "vectorscan_error_compile")
  expect_s3_class(err, "vectorscan_error")
  expect_identical(err$expression, 0L)
  expect_identical(err$offset, 2L)
  expect_type(err$reason, "character")
  # PCRE2 reports the offset after the unmatched parenthesis.
  err <- expect_error(
    hs_capture_compile("abc)", jit = FALSE),
    class = "vectorscan_error_compile"
  )
  expect_identical(err$offset, 4L)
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
