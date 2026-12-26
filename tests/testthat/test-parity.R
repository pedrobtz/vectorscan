test_that("hs_version() names the linked Vectorscan", {
  v <- hs_version()
  expect_type(v, "character")
  expect_length(v, 1L)
  if (hs_available()) {
    expect_match(v, "^[0-9]+\\.[0-9]+")
  } else {
    expect_true(is.na(v))
  }
})

test_that("a callback's own error comes out unchanged", {
  skip_if_not(hs_available())

  db <- hs_compile("o")
  custom <- structure(
    class = c("my_condition", "error", "condition"),
    list(message = "my custom error", call = NULL)
  )
  calls <- 0L
  expect_error(
    hs_scan(db, "ooo", callback = function(...) {
      calls <<- calls + 1L
      stop(custom)
    }),
    "my custom error",
    class = "my_condition"
  )
  expect_identical(calls, 1L)

  vdb <- hs_database(HS_MODE_VECTORED)
  hs_compile(vdb, "o")
  expect_error(
    hs_scan_vector(vdb, "o", callback = function(...) stop("vec")),
    "vec",
    class = "simpleError"
  )

  sdb <- hs_database(HS_MODE_STREAM)
  hs_compile(sdb, c("o", "x$"))
  s1 <- hs_stream_open(sdb)
  expect_error(
    hs_stream_scan(s1, "o", callback = function(...) stop("streamed")),
    "streamed",
    class = "simpleError"
  )
  hs_stream_close(s1)
  s2 <- hs_stream_open(sdb)
  hs_stream_scan(s2, "x")
  expect_error(
    hs_stream_close(s2, callback = function(...) stop("closing")),
    "closing",
    class = "simpleError"
  )
  expect_output(print(s2), "closed")
})

test_that("SOM horizon modes give start offsets in stream mode", {
  skip_if_not(hs_available())

  expect_error(
    hs_compile(
      hs_database(HS_MODE_STREAM),
      "foo.*bar",
      flags = HS_FLAG_SOM_LEFTMOST
    ),
    class = "vectorscan_error_compile"
  )

  db <- hs_database(bitwOr(HS_MODE_STREAM, HS_MODE_SOM_HORIZON_LARGE))
  hs_compile(db, "foo.*bar", flags = HS_FLAG_SOM_LEFTMOST)
  stream <- hs_stream_open(db)
  hs_stream_scan(stream, "xx foo")
  m <- hs_stream_scan(stream, " and then bar")
  hs_stream_close(stream)

  expect_equal(m$from, 3)
  expect_equal(m$to, 19)
})

test_that("hs_stream_size() reports stream state bytes", {
  skip_if_not(hs_available())

  sdb <- hs_database(HS_MODE_STREAM)
  hs_compile(sdb, c("foo.*bar", "baz"))
  expect_gt(hs_stream_size(sdb), 0)
  expect_error(
    hs_stream_size(hs_compile("foo")),
    class = "vectorscan_error_db_mode"
  )
})

test_that("native errors carry a class per Vectorscan error", {
  skip_if_not(hs_available())

  err <- tryCatch(hs_compile(c("ok", "a(b")), error = function(e) e)
  expect_s3_class(err, "vectorscan_error_compile")
  expect_s3_class(err, "vectorscan_error")
  expect_identical(err$expression, 1L)
  expect_match(err$reason, "parenthesis")

  bad <- tryCatch(hs_stream_open(hs_compile("foo")), error = function(e) e)
  expect_s3_class(bad, "vectorscan_error_native")
  expect_true(is.integer(bad$code) && bad$code < 0L)

  junk <- tryCatch(hs_deserialize(as.raw(rep(0x5a, 256))), error = function(e) {
    e
  })
  expect_s3_class(junk, "vectorscan_error_native")
})

test_that("HS_FLAG_*, HS_MODE_* and HS_EXT_FLAG_* match the bundled headers", {
  # The oracle is the vendored hs_compile.h itself, which also catches a
  # constant upstream adds. It is in the source tree only, so this runs
  # under devtools::test(); the next test checks the compiled header on
  # every CI leg.
  header <- test_path("../../src/vendor/vectorscan/src/hs_compile.h")
  skip_if_not(file.exists(header), "the vendored hs_compile.h is not here")

  lines <- readLines(header)
  re <- "^#define (HS_(FLAG|MODE|EXT_FLAG)_[A-Z0-9_]+)\\s+(.*?)\\s*(/\\*.*)?$"
  defs <- regmatches(lines, regexec(re, lines, perl = TRUE))
  defs <- defs[lengths(defs) > 0L]
  name <- vapply(defs, `[[`, "", 2L)
  value <- vapply(defs, `[[`, "", 4L)

  # Values are decimal literals, optionally with a U/ULL suffix, or
  # (1U << n).
  parse_value <- function(v) {
    v <- gsub("[()]", "", v)
    if (grepl("<<", v, fixed = TRUE)) {
      parts <- strsplit(v, "<<", fixed = TRUE)[[1]]
      return(
        as.numeric(sub("U+L*$", "", trimws(parts[1]))) *
          2^as.numeric(trimws(parts[2]))
      )
    }
    as.numeric(sub("U*L*$", "", trimws(v)))
  }
  header_values <- vapply(value, parse_value, numeric(1))
  names(header_values) <- name

  # HS_MODE_NOSTREAM is upstream's alias of HS_MODE_BLOCK; the package does
  # not define it. HS_FLAG_NONE is the package's own name for 0.
  header_values <- header_values[names(header_values) != "HS_MODE_NOSTREAM"]
  ns <- asNamespace("vectorscan")
  ours <- ls(ns, pattern = "^HS_(FLAG|MODE|EXT_FLAG)_", all.names = TRUE)
  ours <- setdiff(ours, "HS_FLAG_NONE")

  expect_setequal(ours, names(header_values))
  for (nm in names(header_values)) {
    expect_identical(
      as.numeric(get(nm, envir = ns)),
      header_values[[nm]],
      label = nm
    )
  }
})

test_that("HS_* constants match the hs_compile.h the package was built with", {
  skip_if_not(hs_available())

  # The values the C compiler saw, so this holds on every build: bundled,
  # system libhs, any platform.
  compiled <- .Call(vctrsn_hs_header_constants)
  ns <- asNamespace("vectorscan")
  ours <- ls(ns, pattern = "^HS_(FLAG|MODE|EXT_FLAG)_", all.names = TRUE)

  expect_setequal(names(compiled), setdiff(ours, "HS_FLAG_NONE"))
  for (nm in names(compiled)) {
    expect_identical(
      as.numeric(get(nm, envir = ns)),
      compiled[[nm]],
      label = nm
    )
  }
})
