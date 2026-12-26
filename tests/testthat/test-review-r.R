# Fixes from the Stage 7 review of the R layer (#49). Each test names its
# issue.

# -- patterns that share an id ------------------------------------------------

test_that("verbs that label matches refuse patterns that share an id (#74)", {
  skip_if_not(hs_available())

  db <- hs_compile(
    hs_database(),
    c(a = "foo", b = "bar"),
    ids = c(7, 7),
    flags = c(HS_FLAG_SOM_LEFTMOST, 0L)
  )
  err <- expect_error(
    hs_match(db, "xx foo bar"),
    class = "vectorscan_error_duplicate_ids"
  )
  expect_identical(err$ids, 7L)
  expect_s3_class(err, "vectorscan_error_argument")
  expect_error(hs_extract(db, "foo"), class = "vectorscan_error_duplicate_ids")
  expect_error(
    hs_count(db, "foo", per_pattern = TRUE),
    class = "vectorscan_error_duplicate_ids"
  )
  expect_error(
    hs_detect(db, "foo", per_pattern = TRUE),
    class = "vectorscan_error_duplicate_ids"
  )

  # One id recycled to every pattern, given as patterns or a database, and
  # after a round trip.
  recycled <- hs_compile(hs_database(), c("foo", "bar"), ids = 3)
  expect_identical(recycled$pattern_ids, c(3L, 3L))
  expect_error(
    hs_count(recycled, c("foo", "bar"), per_pattern = TRUE),
    class = "vectorscan_error_duplicate_ids"
  )
  expect_error(
    hs_match(data.frame(pattern = c("foo", "bar"), id = 3), "foo"),
    class = "vectorscan_error_duplicate_ids"
  )
  expect_error(
    hs_match(hs_deserialize(hs_serialize(db)), "foo"),
    class = "vectorscan_error_duplicate_ids"
  )

  # Without labels the verbs still answer, as with distinct ids, and the
  # oracle is grepl().
  x <- c("xx foo bar", "bar", "none", NA)
  expect_identical(hs_detect(db, x), hs_detect(c("foo", "bar"), x))
  expect_identical(
    hs_detect(db, x),
    ifelse(is.na(x), NA, grepl("foo|bar", x))
  )
  expect_identical(hs_count(db, x), hs_count(c("foo", "bar"), x))
})

test_that("a start offset is known only if every pattern with its id has SOM (#74)", {
  skip_if_not(hs_available())

  db <- hs_compile(
    hs_database(),
    c("foo", "bar", "baz"),
    ids = c(7, 7, 8),
    flags = c(HS_FLAG_SOM_LEFTMOST, 0L, HS_FLAG_SOM_LEFTMOST)
  )
  expect_identical(
    vectorscan:::som_known(db, c(7L, 8L, 9L, 8L)),
    c(FALSE, TRUE, FALSE, TRUE)
  )
  other_way <- hs_compile(
    hs_database(),
    c("foo", "bar"),
    ids = c(7, 7),
    flags = c(0L, HS_FLAG_SOM_LEFTMOST)
  )
  expect_identical(vectorscan:::som_known(other_way, 7L), FALSE)
})

# -- rule-set prefilter ---------------------------------------------------------

test_that("the rule-set prefilter cannot hide a match PCRE2 finds (#75)", {
  skip_without_pcre2()
  u <- function(...) intToUtf8(c(...), multiple = TRUE)
  # Characters from Unicode 9 to 12, which every PCRE2 this package builds
  # with knows and Vectorscan's tables do not.
  cases <- list(
    list("^id=(?<a>\\d{,4})$", c("id=7", "id=", "id=12345")),
    list("^(?<a>a{1, 3})$", c("aa", "a{1, 3}")),
    list("^(?<a>a{ 2 })$", c("aa", "a{ 2 }")),
    list("^(?<a>\\p{L}+)$", u(0x1c90, 0x10d00, 0x1e2c0, 0x1e921, 0xe9)),
    list("^(?<a>\\p{Lu}+)$", u(0x1c90, 0x1e900, 0xc9)),
    list("^(?<a>\\P{Nd}+)$", u(0x1e950, 0x41)),
    list("^(?<a>\\p{Nd}+)$", u(0x1e950, 0x661)),
    list("(*UCP)^(?<a>\\w+)$", u(0x1e2c0, 0x1c90, 0xe9)),
    list("(?i)^(?<a>\\x{10d0})$", u(0x1c90, 0x10d0)),
    list("^(?<a>\u00e9+)$", c("\u00e9\u00e9", "e"))
  )
  for (case in cases) {
    format <- case[[1]]
    x <- c(case[[2]], "GET /a 200", "junk", NA)
    rules <- c(
      http = "^(?<method>[A-Z]+) (?<path>\\S+) (?<status>\\d{3})$",
      it = format,
      last = "^(?<rest>j.*)$"
    )
    compiled <- hs_capture_compile(rules)
    expect_false(compiled$prefiltered[[2]], info = format)
    out <- hs_capture(compiled, x)
    expect_identical(out$pattern, first_format(rules, x), info = format)
    # The format's own group, against regexec().
    mine <- out$pattern %in% "it"
    expect_identical(
      out$a[mine],
      regexec_groups(format, x[mine], 1L)[[1]],
      info = format
    )
  }
})

test_that("ASCII formats with plain quantifiers are still prefiltered (#75)", {
  skip_without_pcre2()
  skip_if_not(hs_available())

  rules <- c(
    http = "^(?<method>[A-Z]+) (?<path>\\S+) (?<status>\\d{3})$",
    kv = "^(?<key>\\w{1,8})=(?<value>\\S{2,})$",
    caseless = "(?i)^(?<word>error)$"
  )
  compiled <- hs_capture_compile(rules)
  expect_identical(compiled$prefiltered, c(TRUE, TRUE, TRUE))
  x <- c("GET /a 200", "k=vv", "ERROR", "k=v", "\u00e9rror", NA)
  expect_identical(hs_capture(compiled, x)$pattern, first_format(rules, x))
})

# -- integer arguments out of range -------------------------------------------

test_that("integer arguments outside R's integer range are refused (#78)", {
  big <- .Machine$integer.max
  for (value in c(big + 1, -(big + 1), Inf, -Inf, 2^31, 1e10)) {
    info <- format(value)
    expect_error(
      hs_compile(hs_database(), c("a", "b"), ids = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_compile(hs_database(), "a", flags = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_compile(data.frame(pattern = "a", id = value)),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(hs_database(value), class = "vectorscan_error_argument")
  }

  # .Machine$integer.max itself passes the range check.
  # As a mode it holds every base mode, so it is refused as a mode.
  expect_error(hs_database(big), class = "vectorscan_error_mode")
  skip_if_not(hs_available())
  db <- hs_compile(hs_database(), "a", ids = big)
  expect_identical(hs_scan(db, "a")$id, big)
  # As flags it reaches Vectorscan, which refuses the unknown bits.
  expect_error(
    hs_compile(hs_database(), "a", flags = big),
    class = "vectorscan_error_compile"
  )
})

test_that("capture limits outside R's integer range are refused (#78)", {
  skip_without_pcre2()
  big <- .Machine$integer.max
  for (value in c(big + 1, -(big + 1), Inf, -Inf, 2^31, 1e10)) {
    info <- format(value)
    expect_error(
      hs_capture("(a)", "a", match_limit = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_capture("(a)", "a", depth_limit = value),
      class = "vectorscan_error_argument",
      info = info
    )
  }
  expect_identical(
    hs_capture("(a)", "a", match_limit = big, depth_limit = big)$V1,
    "a"
  )
})

# -- repeated group names in a rule set ---------------------------------------

test_that("groups that share a name in a rule-set format keep their capture (#79)", {
  skip_without_pcre2()
  format <- "(?J)^(?:(?<v>\\d+)|(?<v>[a-z]+))$"
  x <- c("12", "ab", "!", "?", NA)
  out <- hs_capture(c(one = format, two = "^(?<z>!)$"), x)
  # PCRE2 reads a shared name as the first of its groups that is set.
  groups <- regexec_groups(format, x, 2L)
  expect_identical(out$v, ifelse(is.na(groups[[1]]), groups[[2]], groups[[1]]))
  expect_identical(out$v, c("12", "ab", NA, NA, NA))
  expect_identical(out$z, c(NA, NA, "!", NA, NA))
})

test_that("an unnamed group's V<k> does not take a named group's column (#79)", {
  skip_without_pcre2()
  format <- "^(a)(?<V1>b)$"
  x <- c("ab", "c", NA)
  out <- hs_capture(c(one = format, two = "^(?<z>c)$"), x)
  groups <- regexec_groups(format, x, 2L)
  expect_identical(names(out), c("pattern", "V1.1", "V1", "z"))
  expect_identical(out$V1.1, groups[[1]])
  expect_identical(out$V1, groups[[2]])
  expect_identical(out$V1.1, c("a", NA, NA))
})

# -- classed errors -------------------------------------------------------------

test_that("hs_save() and hs_load() file errors are classed and name the path (#80)", {
  missing <- file.path(withr::local_tempdir(), "none.hsdb")
  err <- expect_error(hs_load(missing), class = "vectorscan_error_file")
  expect_identical(err$path, missing)
  expect_match(conditionMessage(err), missing, fixed = TRUE)
  dir <- withr::local_tempdir()
  expect_error(hs_load(dir), class = "vectorscan_error_file")
  expect_error(hs_load(NA_character_), class = "vectorscan_error_argument")

  skip_if_not(hs_available())
  nowhere <- file.path(missing, "sub", "db.hsdb")
  expect_no_warning(
    err <- expect_error(
      hs_save(hs_compile("foo"), nowhere),
      class = "vectorscan_error_file"
    )
  )
  expect_identical(err$path, nowhere)
})

test_that("a \"bytes\" capture pattern is refused with a class (#80)", {
  skip_without_pcre2()
  p <- "^(caf\xc3\xa9)$"
  Encoding(p) <- "bytes"
  expect_error(hs_capture(p, "caf\u00e9"), class = "vectorscan_error_argument")
  expect_error(
    hs_capture(c(a = p, b = "(x)"), "x"),
    class = "vectorscan_error_argument"
  )
})

test_that("pattern-file errors are vectorscan_error_pattern_file with the line (#80)", {
  read <- function(bytes) {
    path <- withr::local_tempfile()
    writeBin(bytes, path)
    hs_read_patterns(path)
  }
  err <- expect_error(
    read(charToRaw("1:/foo/\n# fine\n2:/caf\xe9/\n")),
    class = "vectorscan_error_pattern_file"
  )
  expect_identical(err$line, 3L)
  err <- expect_error(
    read(charToRaw("1:/foo/\n\n2:/abc/{min_offset=99999999999999999999}\n")),
    class = "vectorscan_error_pattern_file"
  )
  expect_identical(err$line, 3L)
  err <- expect_error(
    read(charToRaw("1:/foo/\n2:bar\n")),
    class = "vectorscan_error_pattern_file"
  )
  expect_identical(err$line, 2L)
  missing <- file.path(withr::local_tempdir(), "none.txt")
  err <- expect_error(
    hs_read_patterns(missing),
    class = "vectorscan_error_file"
  )
  expect_identical(err$path, missing)
})

# -- C locale -------------------------------------------------------------------

test_that("a C locale scans untranslatable native strings as their bytes (#82)", {
  skip_if_not(hs_available())
  skip_without_pcre2()
  skip_if_not(l10n_info()[["UTF-8"]], "needs a UTF-8 session to compare with")

  # As readLines() gives a UTF-8 file's lines: native, unmarked.
  x <- c("caf\xc3\xa9 ok", "plain", NA)
  expect_identical(Encoding(x), rep("unknown", 3))
  db <- hs_compile("ok")
  calls <- function() {
    list(
      match = hs_match("ok", x),
      escape = hs_detect("<c3>", x),
      count = hs_count("[^a-z ]", x),
      extract = hs_extract("caf.+ ", x),
      scan = hs_scan(db, x[[1]]),
      vector = hs_scan_vector(
        hs_compile(hs_database(HS_MODE_VECTORED), "ok"),
        x[1:2]
      ),
      capture = hs_capture("^(\\S+) (ok)$", x)
    )
  }
  utf8 <- calls()
  in_c <- withr::with_locale(c(LC_CTYPE = "C"), {
    expect_false(l10n_info()[["UTF-8"]])
    calls()
  })
  expect_identical(in_c, utf8)
  expect_identical(utf8$match$from, 6)
  expect_identical(utf8$count, c(2L, 0L, NA))

  # D8 meets the bytes: invalid UTF-8 is refused as it is in a UTF-8 locale.
  bad <- "a\xff"
  utf8_db <- hs_compile("x", flags = "8")
  expect_error(hs_detect(utf8_db, bad), class = "vectorscan_error_invalid_utf8")
  withr::with_locale(c(LC_CTYPE = "C"), {
    expect_error(
      hs_detect(utf8_db, bad),
      class = "vectorscan_error_invalid_utf8"
    )
    expect_error(
      hs_scan(utf8_db, bad),
      class = "vectorscan_error_invalid_utf8"
    )
    expect_error(
      hs_capture("(a)", bad),
      class = "vectorscan_error_invalid_utf8"
    )
  })
})

# -- inline UTF-8 verbs ---------------------------------------------------------

test_that("D8 applies to patterns that turn UTF-8 on with a leading verb (#83)", {
  skip_if_not(hs_available())

  bad <- "a\xe9b"
  oracle <- expect_error(
    hs_count(hs_compile(".", flags = HS_FLAG_UTF8), bad),
    class = "vectorscan_error_invalid_utf8"
  )
  for (p in c("(*UTF8).", "(*UTF).", "(*UCP)(*UTF8).", "(*UTF)(*UCP)\\w")) {
    err <- expect_error(
      hs_count(p, bad),
      class = "vectorscan_error_invalid_utf8"
    )
    expect_identical(err$index, oracle$index, info = p)
    expect_identical(err$byte, oracle$byte, info = p)
    db <- hs_compile(p)
    expect_error(hs_scan(db, bad), class = "vectorscan_error_invalid_utf8")
    expect_error(
      hs_detect(hs_deserialize(hs_serialize(db)), bad),
      class = "vectorscan_error_invalid_utf8"
    )
  }
  # A pattern file's line, too.
  rules <- hs_read_patterns(textConnection("1:/(*UTF8)./"))
  expect_error(hs_count(rules, bad), class = "vectorscan_error_invalid_utf8")
  # Valid input scans as under the flag.
  expect_identical(
    hs_count("(*UTF8).", "a\u00e9b"),
    hs_count(hs_compile(".", flags = HS_FLAG_UTF8), "a\u00e9b")
  )
  # A literal: matched as bytes, not checked.
  literal <- hs_compile("(*UTF8)", literal = TRUE)
  expect_identical(hs_count(literal, paste0(bad, "(*UTF8)")), 1L)
})

test_that("the leading verbs are read as the regular expression read them (#125)", {
  # The oracle is the TRE regular expression the byte reader replaced.
  by_regex <- function(x) {
    at <- regexpr("^(\\(\\*[A-Za-z0-9_=]+\\))+", x, useBytes = TRUE)
    lead <- substr(x, 1L, pmax(attr(at, "match.length"), 0L))
    grepl("(*UTF8)", lead, fixed = TRUE) | grepl("(*UTF)", lead, fixed = TRUE)
  }
  withr::local_seed(125)
  pieces <- c(
    "(*UTF8)",
    "(*UTF)",
    "(*UCP)",
    "(*LIMIT_MATCH=10)",
    "(*UTF9)",
    "(*utf8)",
    "(*U-TF)",
    "(*)",
    "(*",
    "UTF8)",
    ")",
    "(",
    "*",
    "a",
    "\u00e9"
  )
  n <- property_trials(3000L)
  x <- c(
    NA,
    "",
    replicate(n, paste(sample(pieces, sample(0:4, 1), TRUE), collapse = ""))
  )
  expected <- by_regex(x)
  expect_identical(vectorscan:::inline_utf8(x), expected)
  # Not vacuous: both answers occur (405 TRUE of 3000 with seed 125, and 38
  # of the 300 gctorture draws).
  expect_gt(sum(expected), n %/% 30L)
  expect_gt(sum(!expected), n %/% 30L)
})

# -- rules data frames ----------------------------------------------------------

test_that("a rules name column gives the same labels in every session (#86)", {
  skip_if_not(hs_available())

  rules <- data.frame(pattern = c("a", "b", "c"), name = c(100000, 1234567, NA))
  expected <- c("100000", "1234567", "c")
  expect_identical(hs_match(rules, "abc")$pattern, expected)
  withr::with_options(list(OutDec = ",", scipen = -5), {
    expect_identical(hs_match(rules, "abc")$pattern, expected)
  })
  rules$name <- c(1L, -2L, 3L)
  expect_identical(hs_match(rules, "abc")$pattern, c("1", "-2", "3"))
  rules$name <- factor(c("x", "y", "x"))
  expect_identical(hs_match(rules, "abc")$pattern, c("x", "y", "x"))

  rules$name <- c(1.5, 2, 3)
  expect_error(hs_match(rules, "a"), class = "vectorscan_error_argument")
  rules$name <- c(TRUE, FALSE, TRUE)
  expect_error(hs_compile(rules), class = "vectorscan_error_argument")
})

test_that("a factor flags column is read as its labels (#86)", {
  skip_if_not(hs_available())

  rules <- data.frame(pattern = factor(c("A", "b")), flags = factor(c("i", "")))
  x <- c("a", "B", "b")
  expect_identical(
    hs_detect(rules, x),
    grepl("A", x, ignore.case = TRUE) | grepl("b", x)
  )
  expect_identical(
    hs_compile(rules)$pattern_flags,
    c(HS_FLAG_CASELESS, HS_FLAG_NONE)
  )
  rules$flags <- list(1L, 2L)
  expect_error(hs_compile(rules), class = "vectorscan_error_argument")
  expect_snapshot(hs_compile(rules), error = TRUE)
})

# -- per_pattern on unknown ids ---------------------------------------------------

test_that("per_pattern = TRUE needs the database's pattern ids (#87)", {
  skip_if_not(hs_available())

  db <- hs_compile(c("a", "b", "c"))
  unknown <- hs_deserialize(as.vector(hs_serialize(db)))
  expect_identical(unknown$pattern_ids, integer())
  expect_error(
    hs_count(unknown, c("a", "c"), per_pattern = TRUE),
    class = "vectorscan_error_unknown_ids"
  )
  expect_error(
    hs_detect(unknown, "z", per_pattern = TRUE),
    class = "vectorscan_error_unknown_ids"
  )
  # One value per element needs no ids.
  x <- c("a", "c", "z")
  expect_identical(hs_count(unknown, x), hs_count(db, x))
  # With the ids kept, a column per pattern.
  kept <- hs_deserialize(hs_serialize(db))
  expect_identical(
    unname(hs_count(kept, x, per_pattern = TRUE)),
    sapply(
      c("a", "b", "c"),
      function(p) as.integer(grepl(p, x)),
      USE.NAMES = FALSE
    )
  )
})

# -- SOM only where Vectorscan takes it ------------------------------------------

test_that("given patterns, SOM is added only to rules that can take it (#88)", {
  skip_if_not(hs_available())

  for (flag in c("H", "P", "HL")) {
    rules <- data.frame(pattern = c("a+", "b"), flags = c(flag, ""))
    if (flag == "HL") {
      # Asked for by the rule itself: still refused by Vectorscan.
      expect_error(hs_match(rules, "aab"), class = "vectorscan_error_compile")
      next
    }
    m <- hs_match(rules, "aab")
    plain <- hs_match(rules, "aab", som = FALSE)
    expect_identical(m[m$id == 0L, ], plain[plain$id == 0L, ], info = flag)
    expect_true(all(is.na(m$from[m$id == 0L])), info = flag)
    expect_identical(m$match[m$id == 1L], "b", info = flag)
    expect_identical(m$from[m$id == 1L], 2, info = flag)
    expect_identical(
      hs_extract(rules, c("aab", "x")),
      list(c(rep(NA, sum(m$id == 0L)), "b"), character()),
      info = flag
    )
  }

  # A combination and its sub-expressions take no SOM; other rules do.
  rules <- data.frame(
    pattern = c("a", "b", "0&1", "c"),
    id = c(0L, 1L, 5L, 2L),
    flags = c(0L, 0L, HS_FLAG_COMBINATION, 0L)
  )
  m <- hs_match(rules, "abc")
  expect_identical(m$id, c(0L, 1L, 5L, 2L))
  expect_identical(m$from, c(NA, NA, NA, 2))
  expect_identical(m$match, c(NA, NA, NA, "c"))
  # The same from a pattern file.
  file <- hs_read_patterns(textConnection(c("0:/a/", "1:/b/Q", "5:/0&1/C")))
  expect_identical(sort(hs_match(file, "ab")$id), c(0L, 5L))
})

# -- serialization keeps the mode --------------------------------------------------

test_that("serialization keeps every mode, SOM horizons included (#89)", {
  skip_if_not(hs_available())

  path <- withr::local_tempfile()
  horizons <- c(
    HS_MODE_SOM_HORIZON_LARGE,
    HS_MODE_SOM_HORIZON_MEDIUM,
    HS_MODE_SOM_HORIZON_SMALL
  )
  modes <- c(
    HS_MODE_BLOCK,
    HS_MODE_VECTORED,
    HS_MODE_STREAM,
    bitwOr(HS_MODE_STREAM, horizons)
  )
  for (mode in modes) {
    som <- mode > HS_MODE_VECTORED
    db <- hs_compile(
      hs_database(mode),
      c("foo", "bar"),
      flags = c(if (som) HS_FLAG_SOM_LEFTMOST else 0L, 0L)
    )
    bytes <- hs_serialize(db)
    expect_identical(attr(bytes, "hs_mode"), mode)
    hs_save(db, path)
    for (back in list(hs_deserialize(bytes), hs_load(path))) {
      expect_identical(back$mode, db$mode, info = mode)
      expect_identical(back$pattern_ids, db$pattern_ids)
      expect_identical(back$pattern_flags, db$pattern_flags)
      if (som) {
        # The horizon lets the restored handle take SOM patterns, as the
        # original does.
        hs_compile(back, "foo", flags = HS_FLAG_SOM_LEFTMOST)
        expect_identical(back$mode, mode)
        stream <- hs_stream_open(back)
        expect_identical(hs_stream_scan(stream, "xfoo")$from, 1)
        hs_stream_close(stream)
      }
    }
  }

  # Without the attribute, the mode is what the database says.
  plain <- hs_deserialize(as.vector(hs_serialize(db)))
  expect_identical(plain$mode, HS_MODE_STREAM)
  # An attribute the database cannot have is not taken.
  block <- hs_serialize(hs_compile("foo"))
  attr(block, "hs_mode") <- bitwOr(HS_MODE_BLOCK, HS_MODE_SOM_HORIZON_LARGE)
  expect_identical(hs_deserialize(block)$mode, HS_MODE_BLOCK)
})

test_that("hs_load() still reads version 1 files (#89)", {
  skip_if_not(hs_available())

  db <- hs_compile(
    hs_database(bitwOr(HS_MODE_STREAM, HS_MODE_SOM_HORIZON_SMALL)),
    c("foo", "bar"),
    ids = c(4L, 9L),
    flags = c(HS_FLAG_SOM_LEFTMOST, 0L)
  )
  bytes <- hs_serialize(db)
  path <- withr::local_tempfile()
  writeBin(
    c(
      charToRaw("VSCANRDB"),
      writeBin(
        c(1L, 2L, 4L, 9L, HS_FLAG_SOM_LEFTMOST, 0L),
        raw(),
        size = 4L,
        endian = "little"
      ),
      as.vector(bytes)
    ),
    path
  )
  back <- hs_load(path)
  expect_identical(back$pattern_ids, c(4L, 9L))
  expect_identical(back$pattern_flags, c(HS_FLAG_SOM_LEFTMOST, 0L))
  # Version 1 has no mode: the horizon is lost, as it was.
  expect_identical(back$mode, HS_MODE_STREAM)
})

# -- matched text encoding -------------------------------------------------------------

test_that("a matched slice is marked UTF-8 only when it is valid UTF-8 (#90)", {
  skip_if_not(hs_available())

  m <- hs_match(".", "\u00e9")
  expect_identical(
    lapply(m$match, charToRaw),
    lapply(charToRaw("\u00e9"), function(b) b)
  )
  expect_identical(Encoding(m$match), c("bytes", "bytes"))

  extracted <- hs_extract("[^a-z]", "na\u00efve")[[1]]
  expect_identical(Encoding(extracted), c("bytes", "bytes"))
  expect_identical(
    do.call(c, lapply(extracted, charToRaw)),
    charToRaw("\u00ef")
  )

  utf8 <- hs_match(hs_compile(".", flags = "8L"), c("\u00e9a", "x"))
  expect_identical(utf8$match, c("\u00e9", "a", "x"))
  expect_true(all(validUTF8(utf8$match)))
  expect_identical(Encoding(utf8$match), c("UTF-8", "unknown", "unknown"))
})

# -- logical arguments ---------------------------------------------------------------

test_that("logical arguments must be TRUE or FALSE (#92)", {
  skip_without_pcre2()
  bad_values <- list(1, NA, "yes", c(TRUE, FALSE), NULL)
  for (value in bad_values) {
    info <- deparse(value)
    expect_error(
      hs_capture_compile("(a)", jit = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_capture_compile(c("(a)", "(b)"), jit = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_compile(hs_database(), "a", literal = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_detect("a", "a", per_pattern = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_count("a", "a", per_pattern = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_match("a", "xa", som = value),
      class = "vectorscan_error_argument",
      info = info
    )
    expect_error(
      hs_extract("a", "xa", som = value),
      class = "vectorscan_error_argument",
      info = info
    )
  }
})

# -- byte-order mark -----------------------------------------------------------------

test_that("hs_read_patterns() drops a byte-order mark in any locale (#93)", {
  path <- withr::local_tempfile()
  writeBin(
    c(as.raw(c(0xef, 0xbb, 0xbf)), charToRaw("1:/foo/i\n2:/caf\xc3\xa9/\n")),
    path
  )
  expected <- data.frame(
    id = c(1L, 2L),
    pattern = c("foo", "caf\u00e9"),
    flags = c(HS_FLAG_CASELESS, HS_FLAG_NONE)
  )
  expect_identical(hs_read_patterns(path), expected)
  withr::with_locale(c(LC_CTYPE = "C"), {
    expect_false(l10n_info()[["UTF-8"]])
    expect_identical(hs_read_patterns(path), expected)
  })
})

# -- long character vectors -----------------------------------------------------------

test_that("the verbs refuse more than .Machine$integer.max elements (#105)", {
  skip_if_not(hs_available())
  local_mocked_bindings(verb_input_limit = function() 2)
  for (verb in list(hs_detect, hs_count, hs_match, hs_extract)) {
    expect_error(
      verb("a", c("a", "b", "c")),
      class = "vectorscan_error_input_length"
    )
  }
  expect_identical(hs_detect("a", c("a", "b")), c(TRUE, FALSE))
})

# -- printing restored capture patterns ---------------------------------------------

test_that("restored capture patterns and rules print as invalid (#106)", {
  skip_without_pcre2()
  pattern <- hs_capture_compile("(?<a>x)")
  expect_output(
    print(pattern),
    "<hs_capture_pattern: 1 group (a), ",
    fixed = TRUE
  )
  expect_output(
    print(restored(pattern)),
    "<hs_capture_pattern: invalid>",
    fixed = TRUE
  )
  expect_error(
    hs_capture(restored(pattern), "x"),
    class = "vectorscan_error_invalid_handle"
  )

  rules <- hs_capture_compile(c(a = "^(?<a>x)$", b = "(?|(?<b>y))"))
  expect_output(print(rules), "<hs_capture_rules: 2 rules", fixed = TRUE)
  expect_output(
    print(restored(rules)),
    "<hs_capture_rules: invalid>",
    fixed = TRUE
  )
})

# -- argument errors -------------------------------------------------------------------

test_that("argument errors carry vectorscan_error_argument (#109)", {
  argument <- function(expr) {
    expect_error(expr, class = "vectorscan_error_argument")
  }
  argument(hs_compile(hs_database(), 1))
  argument(hs_compile(hs_database(), character()))
  argument(hs_compile(data.frame(x = "a")))
  argument(hs_compile(hs_database(), "a", ids = -1))
  argument(hs_compile(hs_database(), "a", ids = 1.5))
  argument(hs_compile(hs_database(), "a", ext = 1))
  argument(hs_ext(min_offset = -1))
  argument(hs_flags(1))
  argument(hs_detect(1, "a"))
  argument(hs_deserialize("x"))
  argument(hs_info(hs_database()))
  argument(hs_load(c("a", "b")))
  # The specific argument classes sit in front of it.
  expect_s3_class(
    tryCatch(hs_database(0L), error = identity),
    c("vectorscan_error_mode", "vectorscan_error_argument", "vectorscan_error")
  )
  expect_s3_class(
    tryCatch(hs_flags("z!"), error = identity),
    c("vectorscan_error_flags", "vectorscan_error_argument", "vectorscan_error")
  )
  expect_s3_class(
    tryCatch(hs_database(platform = 1), error = identity),
    c(
      "vectorscan_error_platform",
      "vectorscan_error_argument",
      "vectorscan_error"
    )
  )
  # One vectorscan_error, not two.
  err <- tryCatch(hs_flags(1), error = identity)
  expect_identical(sum(class(err) == "vectorscan_error"), 1L)

  skip_if_not(hs_available())
  argument(hs_detect("a", 1))
  skip_without_pcre2()
  argument(hs_capture("(a)", 1))
  argument(hs_capture("(a)", "a", proto = 1))
  argument(hs_capture(c("(a)", "(b)"), "a", proto = data.frame(z = 1)))
})

test_that("low-level scans give a start only when every pattern with the id has SOM (#74)", {
  skip_if_not(hs_available())
  som <- c(HS_FLAG_SOM_LEFTMOST, 0L)
  horizon <- bitwOr(HS_MODE_STREAM, HS_MODE_SOM_HORIZON_LARGE)
  for (flags in list(som, rev(som))) {
    db <- hs_compile(
      hs_database(),
      c("foo", "bar"),
      ids = c(7, 7),
      flags = flags
    )
    expect_identical(hs_scan(db, "xx foo bar")$from, c(NA_real_, NA_real_))
    seen <- numeric()
    hs_scan(
      db,
      "xx foo bar",
      callback = function(id, from, to, flags, context) {
        seen <<- c(seen, from)
        FALSE
      }
    )
    expect_identical(seen, c(NA_real_, NA_real_))
    expect_identical(
      hs_scan(hs_deserialize(hs_serialize(db)), "xx foo bar")$from,
      c(NA_real_, NA_real_)
    )
    vdb <- hs_compile(
      hs_database(HS_MODE_VECTORED),
      c("foo", "bar"),
      ids = c(7, 7),
      flags = flags
    )
    expect_identical(
      hs_scan_vector(vdb, c("xx foo", " bar"))$from,
      c(NA_real_, NA_real_)
    )
    sdb <- hs_compile(
      hs_database(horizon),
      c("foo", "bar"),
      ids = c(7, 7),
      flags = flags
    )
    stream <- hs_stream_open(sdb)
    expect_identical(
      hs_stream_scan(stream, "xx foo bar")$from,
      c(NA_real_, NA_real_)
    )
    hs_stream_close(stream)
  }
  # The oracle: with distinct ids the SOM pattern has its start.
  db <- hs_compile(hs_database(), c("foo", "bar"), ids = c(7, 8), flags = som)
  expect_identical(hs_scan(db, "xx foo bar")$from, c(3, NA))
})
