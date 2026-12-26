# Invalid UTF-8 in scan input under HS_FLAG_UTF8 (#35), and the scan
# subjects' bytes ("bytes", latin1) and buffers (#56). The oracle for what
# is valid is base R's validUTF8().

bad <- c(
  "a\xff",
  "\x80",
  "\xe2\x82",
  "\xc0\xaf",
  "\xed\xa0\x80",
  "\xf4\x90\x80\x80"
)
bad_byte <- c(2L, 1L, 1L, 1L, 1L, 1L)
utf8_rules <- data.frame(pattern = c("a", "b"), flags = "8")

# The first bad byte by another route: one past the longest valid prefix.
first_bad_byte <- function(s) {
  b <- charToRaw(s)
  for (k in rev(seq_len(length(b) + 1L) - 1L)) {
    if (validUTF8(rawToChar(b[seq_len(k)]))) {
      return(k + 1L)
    }
  }
}

expect_invalid_utf8 <- function(expr, index, byte) {
  err <- expect_error(expr, class = "vectorscan_error_invalid_utf8")
  expect_s3_class(err, "vectorscan_error")
  expect_identical(err$index, index)
  expect_identical(err$byte, byte)
  invisible(err)
}

as_bytes <- function(x) {
  Encoding(x) <- "bytes"
  x
}

test_that("the test cases are invalid by validUTF8()", {
  expect_false(any(validUTF8(bad)))
  expect_identical(vapply(bad, first_bad_byte, 1L, USE.NAMES = FALSE), bad_byte)
})

test_that("the check agrees with validUTF8() and finds the first bad byte", {
  withr::local_seed(35)
  pool <- as.raw(c(
    0x41,
    0x7f,
    0x80,
    0x8f,
    0x90,
    0x9f,
    0xa0,
    0xbf,
    0xc0,
    0xc1,
    0xc2,
    0xdf,
    0xe0,
    0xe1,
    0xed,
    0xef,
    0xf0,
    0xf4,
    0xf5,
    0xff
  ))
  x <- vapply(
    seq_len(2000),
    function(i) {
      rawToChar(sample(pool, sample(1:6, 1), replace = TRUE))
    },
    ""
  )
  x <- c(
    x,
    bad,
    "",
    "\u00e9",
    "\u20ac",
    "\U0001F600",
    "\xef\xbf\xbf",
    "\xf4\x8f\xbf\xbf"
  )
  check <- function(s) {
    tryCatch(
      {
        vectorscan:::scan_subjects(s, "utf8")
        NA_integer_
      },
      vectorscan_error_invalid_utf8 = function(e) e$byte
    )
  }
  got <- vapply(x, check, 1L, USE.NAMES = FALSE)
  expect_identical(is.na(got), validUTF8(x))
  invalid <- !validUTF8(x)
  expect_identical(
    got[invalid],
    vapply(x[invalid], first_bad_byte, 1L, USE.NAMES = FALSE)
  )
})

test_that("every verb refuses invalid UTF-8 under HS_FLAG_UTF8 (#35)", {
  skip_if_not(hs_available())
  db <- hs_compile(utf8_rules)
  for (i in seq_along(bad)) {
    x <- c("ab", NA, bad[[i]], "b")
    for (patterns in list(utf8_rules, db)) {
      expect_invalid_utf8(hs_detect(patterns, x), 3L, bad_byte[[i]])
      expect_invalid_utf8(
        hs_detect(patterns, x, per_pattern = TRUE),
        3L,
        bad_byte[[i]]
      )
      expect_invalid_utf8(hs_count(patterns, x), 3L, bad_byte[[i]])
      expect_invalid_utf8(
        hs_count(patterns, x, per_pattern = TRUE),
        3L,
        bad_byte[[i]]
      )
      expect_invalid_utf8(hs_match(patterns, x), 3L, bad_byte[[i]])
      expect_invalid_utf8(hs_extract(patterns, x), 3L, bad_byte[[i]])
    }
  }
})

test_that("the error names every bad element and the byte of the first", {
  skip_if_not(hs_available())
  x <- c("ok", "ab\xe2\x82", "fine", "\xff", "\u00e9")
  err <- expect_invalid_utf8(hs_detect(utf8_rules, x), c(2L, 4L), 3L)
  message <- conditionMessage(err)
  expect_match(message, "2 elements of `x` are not valid UTF-8", fixed = TRUE)
  expect_match(message, "x[!validUTF8(x)] <- NA", fixed = TRUE)
  expect_match(
    message,
    'iconv(x, "UTF-8", "UTF-8", sub = "byte")',
    fixed = TRUE
  )
  expect_match(message, "without HS_FLAG_UTF8", fixed = TRUE)
})

test_that("the message writes element numbers in full", {
  err <- tryCatch(
    vectorscan:::stop_invalid_utf8(1e7, 3, "x", "utf8"),
    error = identity
  )
  expect_match(conditionMessage(err), "Element 10000000 of `x`", fixed = TRUE)
  expect_identical(err$index, 10000000L)
  err <- tryCatch(
    vectorscan:::stop_invalid_utf8(c(2, 1e7), 1, "data[[2]]", "unknown"),
    error = identity
  )
  expect_match(conditionMessage(err), "the first, element 2, at byte 1", fixed = TRUE)
  expect_match(conditionMessage(err), "data[!validUTF8(data)] <- NA", fixed = TRUE)
})

test_that("a database with unknown flags is scanned as UTF-8", {
  skip_if_not(hs_available())
  bytes <- hs_serialize(hs_compile("a"))
  attributes(bytes) <- NULL
  db <- hs_deserialize(bytes)
  expect_invalid_utf8(hs_detect(db, c("a", "a\xff")), 2L, 2L)
  expect_invalid_utf8(hs_scan(db, "a\xff"), 1L, 2L)
})

test_that("the low-level scans refuse invalid UTF-8 strings, not raw vectors", {
  skip_if_not(hs_available())
  block <- hs_compile("a", flags = HS_FLAG_UTF8)
  vectored <- hs_compile(
    hs_database(HS_MODE_VECTORED),
    "a",
    flags = HS_FLAG_UTF8
  )
  streaming <- hs_compile(
    hs_database(HS_MODE_STREAM),
    "a",
    flags = HS_FLAG_UTF8
  )
  for (i in seq_along(bad)) {
    s <- paste0("a", bad[[i]])
    byte <- bad_byte[[i]] + 1L
    expect_invalid_utf8(hs_scan(block, s), 1L, byte)
    expect_invalid_utf8(hs_scan_vector(vectored, c("a", s)), 2L, byte)
    expect_invalid_utf8(
      hs_scan_vector(vectored, list(charToRaw(s), s)),
      1L,
      byte
    )
    stream <- hs_stream_open(streaming)
    expect_invalid_utf8(hs_stream_scan(stream, s), 1L, byte)
    hs_stream_close(stream)

    # A raw vector is not checked: it reaches Vectorscan as it is.
    expect_no_error(hs_scan(block, charToRaw(s)))
    expect_no_error(hs_scan_vector(vectored, list(charToRaw(s))))
  }
  # A callback is not called for refused input.
  calls <- 0L
  expect_invalid_utf8(
    hs_scan(block, "a\xff", callback = function(...) calls <<- calls + 1L),
    1L,
    2L
  )
  expect_identical(calls, 0L)
})

test_that("hs_capture() refuses invalid UTF-8 on both paths (#35)", {
  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")
  rules <- c(
    num = "^(?<n>\\d+)$",
    # Vectorscan cannot compile a branch reset, so this rule is not
    # prefiltered and runs on every remaining element.
    reset = "^(?|(?<w>[a-z]+)|(?<w>[A-Z]+))$"
  )
  for (i in seq_along(bad)) {
    x <- c("12", bad[[i]], NA)
    expect_invalid_utf8(hs_capture("(\\d+)", x), 2L, bad_byte[[i]])
    expect_invalid_utf8(
      hs_capture(hs_capture_compile("(\\d+)", jit = FALSE), x),
      2L,
      bad_byte[[i]]
    )
    expect_invalid_utf8(hs_capture(rules, x), 2L, bad_byte[[i]])
    expect_invalid_utf8(hs_capture(rules["reset"], x), 2L, bad_byte[[i]])
  }
  err <- expect_invalid_utf8(hs_capture("(a)", "\xff"), 1L, 1L)
  expect_no_match(conditionMessage(err), "HS_FLAG_UTF8")
})

test_that("after x[!validUTF8(x)] <- NA the rest equals a run without them", {
  skip_if_not(hs_available())
  withr::local_seed(56)
  good <- vapply(
    seq_len(200),
    function(i) {
      paste(
        sample(c("a", "b", "c", "\u00e9", " "), 8, replace = TRUE),
        collapse = ""
      )
    },
    ""
  )
  x <- good
  x[sample(length(x), 20)] <- sample(bad, 20, replace = TRUE)
  invalid <- !validUTF8(x)
  expect_error(hs_match(utf8_rules, x), class = "vectorscan_error_invalid_utf8")

  fixed <- x
  fixed[!validUTF8(fixed)] <- NA
  ok <- which(!invalid)

  expect_identical(
    hs_detect(utf8_rules, fixed)[ok],
    hs_detect(utf8_rules, x[ok])
  )
  expect_identical(hs_count(utf8_rules, fixed)[ok], hs_count(utf8_rules, x[ok]))
  expect_true(all(is.na(hs_detect(utf8_rules, fixed)[invalid])))
  got <- hs_match(utf8_rules, fixed)
  want <- hs_match(utf8_rules, x[ok])
  want$input <- ok[want$input]
  rownames(got) <- rownames(want) <- NULL
  expect_identical(got, want)
  expect_identical(
    hs_extract(utf8_rules, fixed)[ok],
    hs_extract(utf8_rules, x[ok])
  )

  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")
  got <- hs_capture("(a)(b|c)", fixed)
  expect_true(all(is.na(got$V1[invalid])))
  got <- got[ok, , drop = FALSE]
  rownames(got) <- NULL
  expect_identical(got, hs_capture("(a)(b|c)", x[ok]))
})

test_that("a database without HS_FLAG_UTF8 matches bytes, as grepl(useBytes = TRUE)", {
  skip_if_not(hs_available())
  withr::local_seed(8)
  pool <- c("a", "b", "\xff", "\x80", "\xe2", "\xc3", "\xa9")
  x <- vapply(
    seq_len(300),
    function(i) {
      paste(sample(pool, sample(0:6, 1), replace = TRUE), collapse = "")
    },
    ""
  )
  x <- c(x, bad, NA)
  patterns <- c("a\\xffb", "\\x80", "^\\xe2", "a.b", "[\\x80-\\xff]{2}")
  for (p in patterns) {
    want <- grepl(p, x, perl = TRUE, useBytes = TRUE)
    want[is.na(x)] <- NA
    expect_identical(hs_detect(p, x), want, info = p)
  }
  expect_identical(
    hs_detect(patterns, x, per_pattern = TRUE),
    `colnames<-`(
      vapply(
        patterns,
        function(p) {
          out <- grepl(p, x, perl = TRUE, useBytes = TRUE)
          out[is.na(x)] <- NA
          out
        },
        logical(length(x))
      ),
      patterns
    )
  )
})

test_that("a bytes-marked element is scanned as its bytes (#56)", {
  skip_if_not(hs_available())
  twin <- c("caf\u00e9 au lait", "na\u00efve", "plain")
  marked <- as_bytes(twin)
  expect_identical(Encoding(marked[1:2]), c("bytes", "bytes"))

  # Under HS_FLAG_UTF8, the bytes of valid UTF-8 equal its UTF-8 twin.
  for (rules in list(utf8_rules, c(e = "\u00e9|\u00ef", a = "a"))) {
    expect_identical(hs_detect(rules, marked), hs_detect(rules, twin))
    expect_identical(
      hs_count(rules, marked, per_pattern = TRUE),
      hs_count(rules, twin, per_pattern = TRUE)
    )
    expect_identical(
      hs_match(rules, marked)[, 1:5],
      hs_match(rules, twin)[, 1:5]
    )
  }
  utf8 <- hs_compile(
    "\u00e9",
    flags = bitwOr(HS_FLAG_UTF8, HS_FLAG_SOM_LEFTMOST)
  )
  expect_identical(hs_scan(utf8, marked[[1]]), hs_scan(utf8, twin[[1]]))

  # Mixed in mid-vector, after elements that matched: the whole call used
  # to fail with an unclassed translation error (#56).
  x <- c("aaa", "bab", marked[[1]], "abc")
  expect_identical(
    hs_count(utf8_rules, x),
    hs_count(utf8_rules, c("aaa", "bab", twin[[1]], "abc"))
  )

  # Invalid bytes are refused under HS_FLAG_UTF8 and scanned as bytes
  # without it.
  expect_invalid_utf8(hs_detect(utf8_rules, c("a", as_bytes("a\xff"))), 2L, 2L)
  expect_identical(
    hs_detect("\\xff", as_bytes(c("a\xff", "a"))),
    c(TRUE, FALSE)
  )

  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")
  expect_identical(
    hs_capture("(\\w+) (\\S+)", marked),
    hs_capture("(\\w+) (\\S+)", twin)
  )
})

test_that("latin1 strings are translated before the check", {
  skip_if_not(hs_available())
  twin <- c("caf\u00e9", "\u00e9t\u00e9")
  latin1 <- iconv(twin, "UTF-8", "latin1")
  expect_identical(Encoding(latin1), c("latin1", "latin1"))
  rules <- data.frame(pattern = "\u00e9", flags = "8")
  expect_identical(hs_match(rules, latin1), hs_match(rules, twin))
  expect_identical(
    hs_scan(hs_compile(rules), latin1[[2]]),
    hs_scan(hs_compile(rules), twin[[2]])
  )
})

test_that("ASCII, NA and zero-length input pass the check unchanged", {
  x <- c("abc", NA, "")
  expect_identical(vectorscan:::scan_subjects(x, "utf8"), x)
  expect_identical(vectorscan:::scan_subjects(character(), "utf8"), character())
  expect_identical(vectorscan:::scan_subjects(bad, "none"), bad)
})

test_that("no match buffer outlives a failed call (#56)", {
  skip_if_not(hs_available())
  live <- function() .Call(vectorscan:::vctrsn_test_matches, FALSE)
  gc()
  expect_identical(live(), 0L)

  # Refused before any buffer exists, however often.
  for (i in 1:50) {
    expect_error(
      hs_match(utf8_rules, c("ab", as_bytes("\xff"))),
      class = "vectorscan_error_invalid_utf8"
    )
  }
  expect_identical(live(), 0L)

  # An error raised while the buffers exist (where the result is
  # allocated) leaves them to their owner's finalizer, which frees them.
  db <- hs_compile("a")
  calls <- list(
    function() hs_match(db, c("aa", "ba")),
    function() hs_scan(db, "aaa"),
    function() {
      hs_scan_vector(
        hs_compile(hs_database(HS_MODE_VECTORED), "a"),
        c("a", "a")
      )
    },
    function() {
      stream <- hs_stream_open(hs_compile(hs_database(HS_MODE_STREAM), "a"))
      on.exit(hs_stream_close(stream))
      hs_stream_scan(stream, "aa")
    }
  )
  for (call in calls) {
    .Call(vectorscan:::vctrsn_test_matches, TRUE)
    expect_error(call(), "Injected failure")
    gc()
    expect_identical(live(), 0L)
    # The scratch is free again: the next scan returns its matches.
    expect_identical(hs_count(db, "aaa"), 3L)
  }
  expect_identical(live(), 0L)
})
