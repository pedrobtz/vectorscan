test_that("database handles keep mode and state", {
  db <- hs_database()

  expect_s3_class(db, "hs_database")
  expect_equal(db$mode, HS_MODE_BLOCK)
  expect_equal(db$pattern_ids, integer())
  expect_equal(db$pattern_flags, integer())
})

test_that("mode validation rejects ambiguous modes", {
  expect_snapshot(error = TRUE, {
    hs_database(bitwOr(HS_MODE_BLOCK, HS_MODE_STREAM))
  })
})

test_that("compile validates expressions before native calls", {
  db <- hs_database()

  expect_snapshot(error = TRUE, {
    hs_compile(db, character())
  })
})

test_that("native availability is reported as a scalar logical", {
  expect_type(hs_available(), "logical")
  expect_length(hs_available(), 1)
})

test_that("native stubs fail clearly when unavailable", {
  skip_if(hs_available())

  # Runs in build-modes.yaml's stubs job only. The class is the oracle: a
  # bare Rf_error() from the stub has none.
  db <- hs_database()
  expect_error(hs_compile(db, "foo"), class = "vectorscan_error_unavailable")
  expect_error(hs_detect("foo", "foo"), class = "vectorscan_error_unavailable")
  expect_snapshot(error = TRUE, {
    hs_compile(db, "foo")
  })
})

# The size depends on the Vectorscan version and the CPU, so the snapshots
# hide the number; the tests compare it with hs_database_size().
hide_size <- function(lines) sub("size: [0-9]+ bytes", "size: <n> bytes", lines)

size_line <- function(database) {
  sprintf("  size: %.0f bytes", hs_database_size(database))
}

test_that("print() describes an empty database", {
  expect_snapshot(print(hs_database()))
  expect_snapshot(print(hs_database(HS_MODE_STREAM)))
})

test_that("print() describes a compiled database", {
  skip_if_not(hs_available())

  db <- hs_compile(c("foo", "bar", "ba+z"))
  expect_snapshot(print(db), transform = hide_size)
  expect_in(size_line(db), capture.output(print(db)))

  stream <- hs_database(HS_MODE_STREAM)
  hs_compile(stream, "foo")
  expect_snapshot(print(stream), transform = hide_size)
  expect_in(size_line(stream), capture.output(print(stream)))
})

test_that("print() describes a deserialised database", {
  skip_if_not(hs_available())

  bytes <- hs_serialize(hs_compile(c("foo", "bar")))
  restored <- hs_deserialize(bytes)
  expect_snapshot(print(restored), transform = hide_size)
  expect_in(size_line(restored), capture.output(print(restored)))

  # Without the attributes hs_serialize() adds, the count is not known.
  bare <- hs_deserialize(as.vector(bytes))
  expect_snapshot(print(bare), transform = hide_size)
  expect_in(size_line(bare), capture.output(print(bare)))
})

test_that("print() does not fail on a handle that is no longer valid", {
  skip_if_not(hs_available())

  path <- withr::local_tempfile()
  saveRDS(hs_compile("foo"), path)
  expect_snapshot(print(readRDS(path)))
})

test_that("print() gives the same size whatever the number options", {
  skip_if_not(hs_available())

  db <- hs_compile("foo")
  plain <- capture.output(print(db))
  withr::local_options(OutDec = ",", scipen = -5, digits = 3)
  expect_identical(capture.output(print(db)), plain)
})
