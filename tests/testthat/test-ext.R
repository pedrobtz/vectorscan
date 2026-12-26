test_that("extended expression parameters record flags", {
  ext <- hs_ext(min_offset = 1, min_length = 3)

  expect_s3_class(ext, "hs_ext")
  expect_equal(ext$flags, 5L)
  expect_equal(ext$min_offset, 1L)
  expect_equal(ext$min_length, 3L)
})

test_that("extended expression parameters validate values", {
  expect_snapshot(error = TRUE, {
    hs_ext(min_length = -1)
  })
})

test_that("hs_ext() offsets straddle 2^53 (#39)", {
  for (name in c("min_offset", "max_offset", "min_length")) {
    for (value in c(2^53 - 1, 2^53)) {
      ext <- do.call(hs_ext, stats::setNames(list(value), name))
      expect_identical(ext[[name]], value, info = name)
    }
    # The next double after 2^53: the first value a double cannot hold
    # exactly next to its neighbours, refused with one class.
    expect_error(
      do.call(hs_ext, stats::setNames(list(2^53 + 2), name)),
      "at most 2\\^53",
      class = "vectorscan_error"
    )
  }
})

test_that("an offset of 2^53 reaches Vectorscan unchanged (#39)", {
  skip_if_not(hs_available())

  text <- "xx foo yy foo"
  compile <- function(ext, pattern = "foo") {
    db <- hs_database()
    hs_compile(db, pattern, ext = ext)
    hs_scan(db, text)$to
  }
  unlimited <- compile(NULL)
  expect_identical(unlimited, c(6, 13))
  # max_offset = 2^53 matches as no limit does; min_offset = 2^53 and
  # min_length = 2^53 match nothing, so neither was cut to a small number.
  expect_identical(compile(hs_ext(max_offset = 2^53)), unlimited)
  expect_identical(compile(hs_ext(min_offset = 2^53)), numeric())
  # min_length needs a pattern of variable width.
  expect_identical(compile(hs_ext(min_length = 2^53), "foo.*"), numeric())
  expect_identical(compile(hs_ext(min_length = 10), "foo.*"), 13)
  # And the boundary below matters: 12 lets only the first match through.
  expect_identical(compile(hs_ext(max_offset = 12)), 6)
})

test_that("offsets past 2^32 reach Vectorscan unchanged (#98)", {
  skip_if_not(hs_available())

  # A value cut to 32 bits would be 3 or 5: max_offset 3 keeps only the
  # first match, min_offset 5 only the second.
  ends <- function(ext) {
    db <- hs_database()
    hs_compile(db, "foo", ext = ext)
    hs_scan(db, "foo foo")$to
  }
  expect_identical(ends(hs_ext(max_offset = 3)), 3)
  expect_identical(ends(hs_ext(min_offset = 5)), 7)
  expect_identical(ends(hs_ext(max_offset = 2^32 + 3)), c(3, 7))
  expect_identical(ends(hs_ext(min_offset = 2^32 + 5)), numeric())
})

test_that("missing values in hs_ext() are refused with a class (#99)", {
  fields <- c(
    "min_offset",
    "max_offset",
    "min_length",
    "edit_distance",
    "hamming_distance"
  )
  for (name in fields) {
    for (value in list(NA_real_, NA_integer_, NaN)) {
      expect_error(
        do.call(hs_ext, stats::setNames(list(value), name)),
        "must not contain missing values",
        class = "vectorscan_error_argument",
        info = name
      )
    }
    # A logical NA is not a number at all.
    expect_error(
      do.call(hs_ext, stats::setNames(list(NA), name)),
      class = "vectorscan_error_argument",
      info = name
    )
  }
})
