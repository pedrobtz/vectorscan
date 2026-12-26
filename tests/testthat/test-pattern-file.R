# A property test of hs_read_patterns() (#100): a writer, written from the
# format's description in ?hs_read_patterns, turns random rules into a
# file, and reading the file must give the rules back; random byte changes
# to such a file must either parse or raise the parser's own error classes.
# property_trials() and property_positions() are in helper-trials.R.

test_that("property tests draw every case outside gctorture", {
  withr::local_envvar(R_ACTIONS_WORKFLOW = "r-cmd-check")
  expect_identical(property_trials(1000L), 1000L)
  withr::local_envvar(R_ACTIONS_WORKFLOW = "gctorture")
  expect_identical(property_trials(1000L), 100L)
  expect_identical(property_trials(5L), 1L)
  expect_identical(property_positions(25L), c(1L, 11L, 21L, 25L))
  expect_identical(property_positions(0L), integer())
  withr::local_envvar(R_ACTIONS_WORKFLOW = "r-cmd-check")
  expect_identical(property_positions(25L), 1:25)
})

test_that("hs_read_patterns() reads back the rules a writer put in a file (#100)", {
  withr::local_seed(100)
  path <- withr::local_tempfile(fileext = ".txt")
  for (trial in seq_len(property_trials(300L))) {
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
  n <- property_trials(1000L)
  for (trial in seq_len(n)) {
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
  # Both outcomes happen, so neither branch is vacuous: with seed 1001, 155
  # of 1000 files are refused, and 19 of the first 100 (gctorture's).
  expect_true(all(outcomes > n %/% 20L))
})
