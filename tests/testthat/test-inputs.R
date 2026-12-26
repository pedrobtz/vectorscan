test_that("empty input gives an empty match data frame", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo")
  matches <- hs_scan(db, "")

  expect_s3_class(matches, "data.frame")
  expect_equal(nrow(matches), 0L)
  expect_named(matches, c("id", "from", "to", "flags"))
})

test_that("raw vectors can carry embedded NUL bytes", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "a\\x00b", flags = HS_FLAG_SOM_LEFTMOST)
  matches <- hs_scan(db, as.raw(c(0x78, 0x61, 0x00, 0x62)))

  expect_equal(matches$from, 1)
  expect_equal(matches$to, 4)
})

test_that("offsets are byte offsets into UTF-8", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "été", flags = HS_FLAG_SOM_LEFTMOST)
  # "l'été": the match starts after 2 one-byte characters and spans
  # 5 bytes (two 2-byte characters and one 1-byte character).
  matches <- hs_scan(db, "l'été")

  expect_equal(matches$from, 2)
  expect_equal(matches$to, 7)
})

test_that("byte offsets agree with gregexpr(useBytes = TRUE) on random UTF-8 (#112)", {
  skip_if_not(hs_available())
  withr::local_seed(1120)

  # One- to four-byte characters.
  alphabet <- c(
    "a",
    "b",
    " ",
    "\u00e9",
    "\u00fc",
    "\u65e5",
    "\u672c",
    "\U0001F600"
  )
  x <- vapply(
    1:300,
    function(i) {
      paste(sample(alphabet, sample(0:15, 1), TRUE), collapse = "")
    },
    character(1)
  )
  # None of them can overlap itself, so gregexpr()'s matches, which do not
  # overlap, are every match Vectorscan reports.
  patterns <- c("\u00e9", "a\u00fc", "\u65e5\u672c", "\U0001F600b", " ")
  got <- hs_match(patterns, x, som = TRUE)
  for (j in seq_along(patterns)) {
    p <- patterns[[j]]
    want <- do.call(
      rbind,
      lapply(seq_along(x), function(i) {
        at <- as.vector(gregexpr(p, x[[i]], fixed = TRUE, useBytes = TRUE)[[1]])
        if (at[[1]] == -1L) {
          return(NULL)
        }
        data.frame(input = i, from = at - 1, to = at - 1 + nchar(p, "bytes"))
      })
    )
    mine <- got[got$id == j - 1L, c("input", "from", "to")]
    rownames(mine) <- NULL
    expect_identical(mine, want, info = p)
    expect_true(all(got$match[got$id == j - 1L] == p), info = p)
  }
})

test_that("UTF-8 and Unicode property flags work", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "^\\w+$", flags = bitwOr(HS_FLAG_UTF8, HS_FLAG_UCP))

  expect_equal(nrow(hs_scan(db, "été")), 1L)
})

test_that("a negated class under UTF-8 excludes what it negates (upstream #420)", {
  skip_if_not(hs_available())

  # libc++ 22 and later with Boost before 1.92 made `[^A-Za-z]` under
  # HS_FLAG_UTF8 match letters (VectorCamp/vectorscan#420); the bundled
  # build takes Boost from BH >= 1.93.0-1. PCRE is the oracle.
  db <- hs_database()
  hs_compile(db, "[^A-Za-z]", flags = HS_FLAG_UTF8)
  x <- c("a", "z", "A", "Z", "1", " ", "\u00e9", "ab1", "abcXYZ")
  got <- vapply(x, function(s) nrow(hs_scan(db, s)) > 0L, logical(1))

  expect_false(got[["a"]])
  expect_true(got[["1"]])
  expect_identical(unname(got), grepl("[^A-Za-z]", x, perl = TRUE))
})

test_that("large inputs are scanned in one call", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "needle")
  text <- paste(rep(c(strrep("x", 9994), "needle"), 100), collapse = "")

  matches <- hs_scan(db, text)

  expect_equal(nrow(matches), 100L)
  expect_equal(matches$to[1:2], c(10000, 20000))
})

test_that("strings are converted to UTF-8 before scanning", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "é")
  latin1 <- iconv("café", "UTF-8", "latin1")

  expect_equal(nrow(hs_scan(db, latin1)), 1L)
})

test_that("vectored input accepts raw vectors and lists", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_VECTORED)
  hs_compile(db, "foobar")

  expect_equal(nrow(hs_scan_vector(db, charToRaw("foobar"))), 1L)
  expect_equal(nrow(hs_scan_vector(db, list("foo", charToRaw("bar")))), 1L)
})

test_that("extended parameters change what matches", {
  skip_if_not(hs_available())

  scan_with <- function(pattern, ext, text) {
    db <- hs_database()
    hs_compile(db, pattern, ext = ext)
    hs_scan(db, text)$to
  }

  # min_offset / max_offset bound the end offset of a match.
  expect_equal(scan_with("foo", hs_ext(min_offset = 5), "foo foo"), 7)
  expect_equal(scan_with("foo", hs_ext(max_offset = 3), "foo foo"), 3)
  # min_length drops matches shorter than it.
  expect_equal(scan_with("a+", hs_ext(min_length = 3), "a aa aaa"), 8)
  # edit and Hamming distance allow approximate matches.
  expect_equal(scan_with("abcd", hs_ext(edit_distance = 1), "xx abd xx"), 6)
  expect_length(scan_with("abcd", NULL, "xx abd xx"), 0L)
  expect_equal(scan_with("abcd", hs_ext(hamming_distance = 1), "xx abxd xx"), 7)
  expect_length(scan_with("abcd", NULL, "xx abxd xx"), 0L)
})

test_that("edit and Hamming distance agree with adist() and a naive window (#112)", {
  skip_if_not(hs_available())
  withr::local_seed(1121)

  random <- function(chars, n) paste(sample(chars, n, TRUE), collapse = "")
  x <- vapply(
    seq_len(property_trials(200L)),
    function(i) random(letters[1:4], sample(0:10, 1)),
    character(1)
  )
  # A window of the pattern's width with at most `d` substitutions.
  hamming <- function(s, p, d) {
    n <- nchar(p)
    if (nchar(s) < n) {
      return(FALSE)
    }
    want <- strsplit(p, "")[[1]]
    any(vapply(
      seq_len(nchar(s) - n + 1L),
      function(i) sum(strsplit(substr(s, i, i + n - 1L), "")[[1]] != want) <= d,
      logical(1)
    ))
  }
  for (round in 1:20) {
    p <- random(letters[1:3], sample(3:5, 1))
    d <- sample(1:2, 1)
    edit <- hs_compile(hs_database(), p, ext = hs_ext(edit_distance = d))
    substitutions <- hs_compile(
      hs_database(),
      p,
      ext = hs_ext(hamming_distance = d)
    )
    info <- sprintf("%s within %d", p, d)
    expect_identical(
      hs_detect(edit, x),
      as.vector(utils::adist(p, x, partial = TRUE) <= d),
      info = info
    )
    expect_identical(
      hs_detect(substitutions, x),
      vapply(x, hamming, logical(1), p = p, d = d, USE.NAMES = FALSE),
      info = info
    )
  }
})

test_that("a vectored scan equals a block scan of the concatenation (#33)", {
  skip_if_not(hs_available())
  withr::local_seed(33)

  alphabet <- c("a", "b", "c")
  random_string <- function(n) {
    paste(sample(alphabet, n, replace = TRUE), collapse = "")
  }
  # property_trials() is in helper-trials.R.
  for (round in seq_len(property_trials(60L))) {
    patterns <- unique(c(
      vapply(1:3, function(i) random_string(sample(1:4, 1)), character(1)),
      paste0(random_string(1), ".*", random_string(2))
    ))
    flags <- sample(c(0L, HS_FLAG_SOM_LEFTMOST), length(patterns), TRUE)
    ids <- seq_along(patterns) - 1L
    vdb <- hs_database(HS_MODE_VECTORED)
    hs_compile(vdb, patterns, ids = ids, flags = flags)
    bdb <- hs_database()
    hs_compile(bdb, patterns, ids = ids, flags = flags)

    text <- random_string(sample(0:40, 1))
    cuts <- sort(sample(0:nchar(text), sample(0:6, 1), replace = TRUE))
    bounds <- c(0, cuts, nchar(text))
    blocks <- substring(text, head(bounds, -1) + 1, tail(bounds, -1))

    info <- sprintf(
      "patterns %s, blocks %s",
      paste(patterns, collapse = " "),
      paste(dQuote(blocks, FALSE), collapse = " ")
    )
    expect_identical(
      sort_matches(hs_scan_vector(vdb, blocks)),
      sort_matches(hs_scan(bdb, text)),
      info = info
    )
    # The same through raw blocks, which is what a list of raw vectors is.
    expect_identical(
      sort_matches(hs_scan_vector(vdb, lapply(blocks, charToRaw))),
      sort_matches(hs_scan(bdb, charToRaw(text))),
      info = info
    )
  }
})

test_that("scan input over the length limit is refused on every path (#36)", {
  skip_if_not(hs_available())
  local_mocked_bindings(scan_input_limit = function() 10)

  db <- hs_database()
  hs_compile(db, "a")
  vdb <- hs_database(HS_MODE_VECTORED)
  hs_compile(vdb, "a")
  sdb <- hs_database(HS_MODE_STREAM)
  hs_compile(sdb, "a")
  stream <- hs_stream_open(sdb)
  on.exit(hs_stream_close(stream), add = TRUE)

  at <- function(n) as.raw(c(rep(0x00, n - 1), 0x61))
  for (n in 9:10) {
    expect_identical(hs_scan(db, at(n))$to, as.numeric(n), info = n)
    expect_identical(
      hs_scan_vector(vdb, list(at(n)))$to,
      as.numeric(n),
      info = n
    )
    expect_identical(
      hs_scan_vector(vdb, list(raw(), at(n)))$to,
      as.numeric(n),
      info = n
    )
    expect_identical(nrow(hs_stream_scan(stream, at(n))), 1L, info = n)
  }
  expect_error(
    hs_scan(db, at(11)),
    "at most 10 bytes",
    class = "vectorscan_error_input_length"
  )
  expect_error(
    hs_scan_vector(vdb, list(at(1), at(11))),
    "at most 10 bytes",
    class = "vectorscan_error_input_length"
  )
  expect_error(
    hs_scan_vector(vdb, at(11)),
    class = "vectorscan_error_input_length"
  )
  expect_error(
    hs_stream_scan(stream, at(11)),
    class = "vectorscan_error_input_length"
  )
  # The stream is still usable after a refused chunk.
  expect_identical(nrow(hs_stream_scan(stream, at(10))), 1L)
})

test_that("raw inputs straddle 4 GiB on every scan (#36, #96; VECTORSCAN_TEST_4GIB=true)", {
  skip_if_not(hs_available())
  skip_if_not(
    identical(Sys.getenv("VECTORSCAN_TEST_4GIB"), "true"),
    "needs 4 GiB of memory; set VECTORSCAN_TEST_4GIB=true"
  )

  db <- hs_compile("a")
  vdb <- hs_compile(hs_database(HS_MODE_VECTORED), "a")
  sdb <- hs_compile(hs_database(HS_MODE_STREAM), "a")
  # One input at a time, an "a" in its last byte, so a length cut modulo
  # 2^32 would lose the match. The scans take the raw vector as it is: a
  # list() of it and the scans' own checks copy nothing, so at most one
  # input of 4 GiB is alive.
  for (n in c(2^32 - 2, 2^32 - 1, 2^32)) {
    x <- raw(n)
    x[n] <- as.raw(0x61)
    stream <- hs_stream_open(sdb)
    if (n < 2^32) {
      expect_identical(hs_scan(db, x)$to, n, info = n)
      expect_identical(hs_scan_vector(vdb, list(x))$to, n, info = n)
      expect_identical(hs_stream_scan(stream, x)$to, n, info = n)
    } else {
      expect_error(hs_scan(db, x), class = "vectorscan_error_input_length")
      expect_error(
        hs_scan_vector(vdb, list(x)),
        class = "vectorscan_error_input_length"
      )
      expect_error(
        hs_stream_scan(stream, x),
        class = "vectorscan_error_input_length"
      )
    }
    hs_stream_close(stream)
    rm(x)
    invisible(gc())
  }
})
