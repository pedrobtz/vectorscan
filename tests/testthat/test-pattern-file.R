# A property test of hs_read_patterns() (#100): a writer, written from the
# format's description in ?hs_read_patterns, turns random rules into a
# file, and reading the file must give the rules back; random byte changes
# to such a file must either parse or raise the parser's own error classes.

# The flag letters, written out from ?hs_flags rather than taken from the
# package. `O` is Hyperscan's ordering flag, accepted and ignored.
pattern_file_letters <- c(
  i = HS_FLAG_CASELESS,
  s = HS_FLAG_DOTALL,
  m = HS_FLAG_MULTILINE,
  H = HS_FLAG_SINGLEMATCH,
  V = HS_FLAG_ALLOWEMPTY,
  "8" = HS_FLAG_UTF8,
  W = HS_FLAG_UCP,
  P = HS_FLAG_PREFILTER,
  L = HS_FLAG_SOM_LEFTMOST,
  C = HS_FLAG_COMBINATION,
  Q = HS_FLAG_QUIET,
  O = 0L
)
pattern_file_keys <- c(
  "min_offset",
  "max_offset",
  "min_length",
  "edit_distance",
  "hamming_distance"
)

# Random rules and the lines that say them, with comments and blank lines
# between; `expected` is what hs_read_patterns() must return.
random_pattern_file <- function() {
  n <- sample(0:6, 1)
  # Slashes, a colon, braces, `#`, spaces, a backslash and UTF-8 inside
  # the regex; never a line end.
  alphabet <- c(
    letters[1:4],
    "/",
    ":",
    "{",
    "}",
    "#",
    " ",
    "\\",
    "=",
    "\u00e9",
    "1"
  )
  ids <- integer(n)
  patterns <- character(n)
  flags <- integer(n)
  ext <- vector("list", n)
  rule_lines <- character(n)
  for (i in seq_len(n)) {
    ids[[i]] <- sample(c(0L, 7L, sample.int(1e6, 1), .Machine$integer.max), 1)
    id_text <- sprintf(
      "%s%s%d%s",
      sample(c("", " "), 1),
      strrep("0", sample(0:2, 1)),
      ids[[i]],
      sample(c("", " "), 1)
    )
    patterns[[i]] <- paste(
      sample(alphabet, sample(0:10, 1), TRUE),
      collapse = ""
    )
    chosen <- sample(names(pattern_file_letters), sample(0:4, 1), TRUE)
    flags[[i]] <- Reduce(bitwOr, pattern_file_letters[chosen], 0L)
    ext_text <- ""
    if (runif(1) < 0.4) {
      keys <- sample(pattern_file_keys, sample(1:3, 1))
      values <- sample(c(0, 1, 10, 5e9, 2^53), length(keys), TRUE)
      items <- sprintf(
        "%s%s=%s%s",
        sample(c("", " "), length(keys), TRUE),
        keys,
        format(values, scientific = FALSE, trim = TRUE),
        sample(c("", " "), length(keys), TRUE)
      )
      ext_text <- paste0("{", paste(items, collapse = ","), "}")
      ext[[i]] <- do.call(hs_ext, stats::setNames(as.list(values), keys))
    }
    rule_lines[[i]] <- sprintf(
      "%s:/%s/%s%s",
      id_text,
      patterns[[i]],
      paste(chosen, collapse = ""),
      ext_text
    )
  }
  filler <- c("", "   ", "\t", "# a comment", "#1:/not a rule/", "#")
  lines <- character()
  for (line in rule_lines) {
    lines <- c(lines, sample(filler, sample(0:2, 1), TRUE), line)
  }
  lines <- c(lines, sample(filler, sample(0:1, 1)))

  expected <- data.frame(
    id = ids,
    pattern = patterns,
    flags = flags,
    stringsAsFactors = FALSE
  )
  if (!all(vapply(ext, is.null, logical(1)))) {
    expected$ext <- ext
  }
  list(lines = lines, expected = expected)
}

# The file's bytes: UTF-8, LF or CRLF line ends (or a mix), a byte-order
# mark or none, a final line end or none.
pattern_file_bytes <- function(lines) {
  ends <- switch(
    sample(3, 1),
    rep("\n", length(lines)),
    rep("\r\n", length(lines)),
    sample(c("\n", "\r\n"), length(lines), TRUE)
  )
  if (length(lines) && runif(1) < 0.3) {
    ends[[length(ends)]] <- ""
  }
  text <- paste0(lines, ends, collapse = "")
  bytes <- charToRaw(enc2utf8(text))
  if (runif(1) < 0.5) {
    bytes <- c(as.raw(c(0xef, 0xbb, 0xbf)), bytes)
  }
  bytes
}

test_that("hs_read_patterns() reads back the rules a writer put in a file (#100)", {
  withr::local_seed(100)
  path <- withr::local_tempfile(fileext = ".txt")
  for (trial in 1:300) {
    file <- random_pattern_file()
    bytes <- pattern_file_bytes(file$lines)
    writeBin(bytes, path)
    expect_identical(
      hs_read_patterns(path),
      file$expected,
      info = paste(deparse(file$lines), collapse = "")
    )
  }
})

test_that("a damaged pattern file parses or raises the parser's errors only (#100)", {
  withr::local_seed(1001)
  path <- withr::local_tempfile(fileext = ".txt")
  outcomes <- c(parsed = 0L, refused = 0L)
  for (trial in 1:1000) {
    bytes <- pattern_file_bytes(random_pattern_file()$lines)
    # One to three random bytes changed, dropped or put in, or a run of
    # digits put in (which can push an id or a value out of range).
    for (k in seq_len(sample(1:3, 1))) {
      at <- sample.int(length(bytes) + 1L, 1)
      byte <- as.raw(sample(0:255, 1))
      digits <- charToRaw(paste(
        sample(0:9, sample(1:10, 1), TRUE),
        collapse = ""
      ))
      bytes <- switch(
        sample(4, 1),
        if (at <= length(bytes)) replace(bytes, at, byte) else c(bytes, byte),
        if (at <= length(bytes)) bytes[-at] else bytes,
        append(bytes, byte, after = at - 1L),
        append(bytes, digits, after = at - 1L)
      )
    }
    writeBin(bytes, path)
    warned <- NULL
    result <- withCallingHandlers(
      tryCatch(hs_read_patterns(path), error = identity),
      warning = function(w) {
        warned <<- conditionMessage(w)
        invokeRestart("muffleWarning")
      }
    )
    info <- paste(as.character(bytes), collapse = " ")
    expect_null(warned, info = info)
    if (inherits(result, "error")) {
      outcomes[["refused"]] <- outcomes[["refused"]] + 1L
      expect_true(
        inherits(
          result,
          c("vectorscan_error_pattern_file", "vectorscan_error_file")
        ),
        info = paste(conditionMessage(result), info)
      )
    } else {
      outcomes[["parsed"]] <- outcomes[["parsed"]] + 1L
      expect_s3_class(result, "data.frame")
      expect_identical(names(result)[1:3], c("id", "pattern", "flags"))
    }
  }
  # Both outcomes happen, so neither branch is vacuous.
  expect_true(all(outcomes > 50L))
})
