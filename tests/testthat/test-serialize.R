test_that("serialized databases give the same matches", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, c("foo", "ba[rz]", "\\d{3}"), ids = c(1L, 2L, 3L))
  restored <- hs_deserialize(hs_serialize(db))

  for (x in c("foobar", "bazfoo 123", "", "nothing here", strrep("foo", 50))) {
    expect_equal(hs_scan(restored, x), hs_scan(db, x), info = x)
  }
  expect_equal(hs_database_size(restored), hs_database_size(db))
  expect_equal(hs_info(restored), hs_info(db))
})

test_that("serialized databases keep start-of-match offsets", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(
    db,
    c("foo", "bar"),
    flags = c(HS_FLAG_NONE, HS_FLAG_SOM_LEFTMOST)
  )
  restored <- hs_deserialize(hs_serialize(db))

  expect_equal(hs_scan(restored, "foobar"), hs_scan(db, "foobar"))
})

test_that("serialized databases keep their mode", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "foo.*bar")
  restored <- hs_deserialize(hs_serialize(db))

  expect_equal(restored$mode, db$mode)
  stream <- hs_stream_open(restored)
  hs_stream_scan(stream, "foo")
  expect_equal(nrow(hs_stream_scan(stream, "bar")), 1L)
  hs_stream_close(stream)
})

test_that("hs_save() and hs_load() round trip through a file", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, c("foo", "bar"))
  path <- withr::local_tempfile(fileext = ".hsdb")

  expect_identical(hs_save(db, path), path)
  expect_true(file.exists(path))
  expect_equal(hs_scan(hs_load(path), "foobar"), hs_scan(db, "foobar"))
})

test_that("corrupt serialized bytes are rejected", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo")
  bytes <- hs_serialize(db)

  expect_error(hs_deserialize(raw()), class = "vectorscan_error_native")
  expect_error(
    hs_deserialize(bytes[seq_len(length(bytes) %/% 2)]),
    class = "vectorscan_error_native"
  )
  expect_error(
    hs_deserialize(as.raw(rep(0x5a, 256))),
    class = "vectorscan_error_native"
  )
})

test_that("only compiled databases can be serialized", {
  expect_error(hs_serialize(hs_database()), class = "vectorscan_error")
  expect_error(hs_deserialize("not raw"), class = "vectorscan_error")
})

test_that("serialized bytes are plain Vectorscan bytes plus metadata", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(
    db,
    c("foo", "bar"),
    ids = c(5L, 6L),
    flags = c(0L, HS_FLAG_SOM_LEFTMOST)
  )
  bytes <- hs_serialize(db)

  expect_equal(attr(bytes, "hs_pattern_ids"), c(5L, 6L))
  expect_equal(attr(bytes, "hs_pattern_flags"), c(0L, HS_FLAG_SOM_LEFTMOST))
})

test_that("without metadata, from is reported as Vectorscan gives it", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo")
  plain <- as.vector(hs_serialize(db))
  restored <- hs_deserialize(plain)

  expect_equal(restored$mode, HS_MODE_BLOCK)
  expect_equal(hs_scan(restored, "foo")$from, 0)
})

test_that("hs_save() files are tagged and hs_load() reads plain files too", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "foo")
  tagged <- withr::local_tempfile()
  plain <- withr::local_tempfile()

  hs_save(db, tagged)
  expect_identical(readBin(tagged, "raw", 8L), charToRaw("VSCANRDB"))

  writeBin(as.vector(hs_serialize(db)), plain)
  loaded <- hs_load(plain)
  expect_equal(loaded$mode, HS_MODE_STREAM)
  expect_equal(loaded$pattern_ids, integer())
})

test_that("damaged hs_save() files are rejected", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo")
  path <- withr::local_tempfile()
  hs_save(db, path)
  good <- readBin(path, "raw", file.info(path)$size)

  write_and_load <- function(bytes) {
    writeBin(bytes, path)
    hs_load(path)
  }
  # The format is version 2 (#89): the tag, the version, the pattern
  # count, the mode, then the ids and flags.
  expect_identical(
    readBin(good[9:20], "integer", n = 3L, size = 4L, endian = "little"),
    c(2L, 1L, HS_MODE_BLOCK)
  )
  version_3 <- good
  version_3[9:12] <- as.raw(c(3, 0, 0, 0))
  huge_count <- good
  huge_count[13:16] <- as.raw(c(255, 255, 255, 127))
  bad_mode <- good
  bad_mode[17:20] <- as.raw(c(2, 0, 0, 0))

  expect_error(
    write_and_load(version_3),
    "unsupported version",
    class = "vectorscan_error_file"
  )
  expect_error(
    write_and_load(huge_count),
    "truncated",
    class = "vectorscan_error_file"
  )
  expect_error(write_and_load(bad_mode), class = "vectorscan_error_file")
  expect_error(write_and_load(good[1:14]), class = "vectorscan_error_file")
  expect_error(write_and_load(good[1:18]), class = "vectorscan_error_file")
  expect_error(write_and_load(good[1:34]), class = "vectorscan_error_native")
})

test_that("every truncation and byte change of a serialized database is caught (#34)", {
  skip_if_not(hs_available())

  db <- hs_database()
  # A literal and a class, so the bytes hold more than one engine; small,
  # because every byte is changed three ways (the gctorture runs pay for
  # each call).
  hs_compile(db, c("foo", "x[0-9]{2}"), flags = HS_FLAG_SOM_LEFTMOST)
  bytes <- hs_serialize(db)
  corpus <- c("foo", "baaar x12", "", "xx99 foo bar", strrep("ab", 50))
  # The undamaged bytes, deserialized: the oracle, which the original's
  # matches (with SOM offsets) agree with but for the pattern text, which the
  # bytes do not carry.
  expected <- hs_match(hs_deserialize(bytes), corpus)
  expect_identical(
    expected[c("input", "id", "from", "to", "match")],
    hs_match(db, corpus)[c("input", "id", "from", "to", "match")]
  )

  # "native": refused by Vectorscan; "same": accepted, and it scans as the
  # original does. Anything else is a damaged database accepted silently.
  outcome <- function(damaged) {
    restored <- tryCatch(
      hs_deserialize(damaged),
      vectorscan_error_native = function(e) NULL
    )
    if (is.null(restored)) {
      return("native")
    }
    if (identical(hs_match(restored, corpus), expected)) "same" else "different"
  }

  # Every length and byte, or a tenth of them under gctorture
  # (property_positions() is in helper-trials.R).
  truncated <- vapply(
    property_positions(length(bytes)) - 1L,
    function(n) outcome(bytes[seq_len(n)]),
    character(1)
  )
  expect_identical(unique(truncated), "native")

  for (change in as.raw(c(0x01, 0x80, 0xff))) {
    changed <- vapply(
      property_positions(length(bytes)),
      function(i) {
        damaged <- bytes # keeps the metadata attributes
        damaged[i] <- xor(damaged[i], change)
        outcome(damaged)
      },
      character(1)
    )
    expect_true(
      all(changed %in% c("native", "same")),
      info = as.character(change)
    )
    # Not vacuous: most changes are refused.
    expect_gt(mean(changed == "native"), 0.9)
  }
})

test_that("damaged hs_save() headers are refused, at every length (#34)", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, c("foo", "bar"))
  path <- withr::local_tempfile()
  hs_save(db, path)
  good <- readBin(path, "raw", file.info(path)$size)

  load_bytes <- function(bytes) {
    writeBin(bytes, path)
    tryCatch(
      {
        hs_load(path)
        "accepted"
      },
      vectorscan_error = function(e) "refused"
    )
  }
  truncated <- vapply(
    property_positions(length(good)) - 1L,
    function(n) load_bytes(good[seq_len(n)]),
    character(1)
  )
  expect_identical(unique(truncated), "refused")
  # A version that reads as NA is refused with the same class.
  na_version <- good
  na_version[9:12] <- as.raw(c(0, 0, 0, 0x80))
  expect_identical(load_bytes(na_version), "refused")
  # The tag, the version, the pattern count and the mode (bytes 1 to 20).
  header <- vapply(
    1:20,
    function(i) {
      damaged <- good
      damaged[i] <- xor(damaged[i], as.raw(0x01))
      load_bytes(damaged)
    },
    character(1)
  )
  expect_identical(header, rep("refused", 20))
})

test_that("hs_load() straddles the pattern count against the file size (#37)", {
  path <- withr::local_tempfile()
  # A VSCANRDB file whose header claims `n` patterns, with `extra` bytes
  # after the 8 * n bytes of metadata (negative: that many short). Version 1
  # has the count only; version 2 the count and the mode (#89).
  load_file <- function(n, extra, version) {
    fields <- if (version == 1L) c(1L, n) else c(2L, n, HS_MODE_BLOCK)
    header <- c(
      charToRaw("VSCANRDB"),
      writeBin(c(fields, rep(0L, 2L * n)), raw(), size = 4L, endian = "little")
    )
    bytes <- if (extra < 0) {
      header[seq_len(length(header) + extra)]
    } else {
      c(header, as.raw(rep(0x5a, extra)))
    }
    expect_identical(
      length(bytes),
      as.integer(8 + 4 * (length(fields) + 2 * n) + extra)
    )
    writeBin(bytes, path)
    hs_load(path)
  }

  for (version in 1:2) {
    for (n in c(0L, 1L, 3L)) {
      # One byte short of the header the count claims: truncated, before any
      # read of the metadata or the payload.
      expect_error(
        load_file(n, -1L, version),
        "truncated",
        class = "vectorscan_error_file"
      )
      # Exactly the header: the metadata is read, and the empty payload is
      # refused by Vectorscan.
      if (hs_available()) {
        expect_error(
          load_file(n, 0L, version),
          class = "vectorscan_error_native"
        )
        expect_error(
          load_file(n, 1L, version),
          class = "vectorscan_error_native"
        )
      }
    }
  }
})

test_that("the mode is read from the database info, or refused (#59)", {
  read <- vectorscan:::mode_from_info
  expect_identical(
    read("Version: 5.4.14 Features: AVX2 Mode: BLOCK"),
    HS_MODE_BLOCK
  )
  expect_identical(
    read("Version: 5.4.14 Features:  Mode: STREAM"),
    HS_MODE_STREAM
  )
  expect_identical(
    read("Version: 5.4.14 Features: AVX512 Mode: VECTORED"),
    HS_MODE_VECTORED
  )
  # A mode that cannot be read is an error, not NA: R's regexpr() used to
  # return no match on running out of memory, and the database became one
  # of mode NA.
  expect_error(
    read("Version: 5.4.14 Features: AVX2"),
    class = "vectorscan_error"
  )
  expect_error(
    read("Version: 5.4.14 Mode: SIDEWAYS"),
    class = "vectorscan_error"
  )
  expect_error(read(character()), class = "vectorscan_error")
})
