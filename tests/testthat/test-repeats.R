# Stream and vectored mode can report a match again where block mode
# reports it once (#60, upstream VectorCamp/vectorscan#452). The package
# passes the repeats through and documents them. These tests pin the shapes
# of Vectorscan 5.4.14: if upstream fixes #452 they fail, and the
# "Repeated matches" sections of ?hs_scan_vector, ?hs_stream_scan and
# ?hs_stream_close need updating. Block mode is the oracle.

test_that("c|c$ on \"c\" is reported again in vectored mode and at close (#60)", {
  skip_if_not(hs_available())
  db <- repeat_databases("c|c$")
  block <- hs_scan(db$block, "c")
  expect_identical(block$to, 1)

  vectored <- hs_scan_vector(db$vectored, "c")
  expect_identical(sort_matches(vectored), sort_matches(rbind(block, block)))
  expect_identical(sort_matches(drop_repeats(vectored)), sort_matches(block))
  calls <- 0L
  hs_scan_vector(db$vectored, "c", callback = function(...) {
    calls <<- calls + 1L
    FALSE
  })
  expect_identical(calls, 2L)

  stream <- stream_calls(db$stream, "c")
  expect_identical(stream[[1]], block)
  expect_identical(stream[[2]], block)
  expect_identical(
    sort_matches(drop_stream_repeats(stream, "c")),
    sort_matches(block)
  )
})

test_that("e$ with HS_FLAG_MULTILINE on \"e\\n\" is reported twice (#60)", {
  skip_if_not(hs_available())
  db <- repeat_databases("e$", flags = HS_FLAG_MULTILINE)
  block <- hs_scan(db$block, "e\n")
  expect_identical(block$to, 1)

  vectored <- hs_scan_vector(db$vectored, "e\n")
  expect_identical(sort_matches(vectored), sort_matches(rbind(block, block)))
  expect_identical(sort_matches(drop_repeats(vectored)), sort_matches(block))

  # The close repeats it one byte before the final newline.
  stream <- stream_calls(db$stream, "e\n")
  expect_identical(stream[[1]], block)
  expect_identical(stream[[2]], block)
  expect_identical(
    sort_matches(drop_stream_repeats(stream, "e\n")),
    sort_matches(block)
  )
})

test_that("c|c\\b cut after \"c\" is reported by the next scan (#60)", {
  skip_if_not(hs_available())
  db <- repeat_databases("c|c\\b")
  block <- hs_scan(db$block, "c x")
  expect_identical(block$to, 1)

  chunks <- c("c", " x")
  stream <- stream_calls(db$stream, chunks)
  expect_identical(stream[[1]], block)
  # The repeat is at the offset where the second chunk starts.
  expect_identical(stream[[2]], block)
  expect_identical(nrow(stream[[3]]), 0L)
  expect_identical(
    sort_matches(drop_stream_repeats(stream, chunks)),
    sort_matches(block)
  )

  # An empty chunk in between moves the repeat to the next chunk with data.
  chunks <- c("c", "", " x")
  stream <- stream_calls(db$stream, chunks)
  expect_identical(nrow(stream[[2]]), 0L)
  expect_identical(stream[[3]], block)
  expect_identical(
    sort_matches(drop_stream_repeats(stream, chunks)),
    sort_matches(block)
  )

  vectored <- hs_scan_vector(db$vectored, c("c", " x"))
  expect_identical(sort_matches(vectored), sort_matches(rbind(block, block)))
  expect_identical(sort_matches(drop_repeats(vectored)), sort_matches(block))
})

test_that("c|bc$ with SOM repeats with another start, the smaller block mode's (#60)", {
  skip_if_not(hs_available())
  db <- repeat_databases("c|bc$", flags = HS_FLAG_SOM_LEFTMOST)
  block <- hs_scan(db$block, "bc")
  expect_identical(block$from, 0)
  expect_identical(block$to, 2)
  later <- block
  later$from <- 1

  vectored <- hs_scan_vector(db$vectored, "bc")
  expect_identical(sort_matches(vectored), sort_matches(rbind(later, block)))
  expect_identical(sort_matches(drop_repeats(vectored)), sort_matches(block))

  # The scan reports the start 1; the close reports block mode's 0.
  stream <- stream_calls(db$stream, "bc")
  expect_identical(stream[[1]], later)
  expect_identical(stream[[2]], block)
  expect_identical(
    sort_matches(drop_stream_repeats(stream, "bc")),
    sort_matches(block)
  )
})

test_that("every difference from block mode is a repeat at a cut or the end (#60)", {
  skip_if_not(hs_available())
  withr::local_seed(60)

  # Patterns with every assertion that can delay a match, alternations,
  # MULTILINE, DOTALL, SOM and shared ids, on short subjects of a, b, space
  # and newline cut in 0 to 4 places. SOM and non-SOM patterns do not share
  # an id, where block mode itself repeats a match.
  atom <- function() {
    sample(c("a", "b", "\\s", "[ab]", ".", "\\w", "a", "b"), 1)
  }
  piece <- function(depth = 0) {
    r <- runif(1)
    if (r < 0.15) {
      return(sample(c("$", "^", "\\b", "\\B", "\\z", "\\Z"), 1))
    }
    if (r < 0.25 && depth < 2) {
      return(paste0("(?:", piece(depth + 1), "|", piece(depth + 1), ")"))
    }
    paste0(atom(), sample(c("", "", "", "*", "+", "?", "{1,2}"), 1))
  }
  pattern <- function() {
    p <- paste(replicate(sample(1:4, 1), piece()), collapse = "")
    if (runif(1) < 0.35) {
      p <- paste0(
        p,
        "|",
        paste(replicate(sample(1:3, 1), piece()), collapse = "")
      )
    }
    p
  }
  flag <- function() {
    f <- 0L
    if (runif(1) < 0.4) {
      f <- bitwOr(f, HS_FLAG_MULTILINE)
    }
    if (runif(1) < 0.3) {
      f <- bitwOr(f, HS_FLAG_DOTALL)
    }
    if (runif(1) < 0.3) {
      f <- bitwOr(f, HS_FLAG_SOM_LEFTMOST)
    }
    f
  }

  n_trials <- property_trials(1000L)
  trials <- 0L
  differing <- 0L
  failures <- character()
  while (trials < n_trials) {
    np <- sample(1:3, 1)
    patterns <- replicate(np, pattern())
    flags <- vapply(seq_len(np), function(i) flag(), integer(1))
    ids <- seq_len(np) - 1L
    if (np > 1 && runif(1) < 0.3) {
      ids <- rep(5L, np)
      if (any(bitwAnd(flags, HS_FLAG_SOM_LEFTMOST) != 0L)) {
        flags <- bitwOr(flags, HS_FLAG_SOM_LEFTMOST)
      }
    }
    x <- paste(
      sample(c("a", "b", " ", "\n"), sample(0:12, 1), TRUE),
      collapse = ""
    )
    n <- nchar(x)
    cuts <- sort(sample(0:n, sample(0:4, 1), replace = TRUE))
    bounds <- c(cuts, n)
    chunks <- substring(x, c(0, cuts) + 1, bounds)
    # Most random patterns can match empty, which Vectorscan refuses.
    db <- tryCatch(
      repeat_databases(patterns, ids, flags),
      vectorscan_error = function(e) NULL
    )
    if (is.null(db)) {
      next
    }
    trials <- trials + 1L

    block <- hs_scan(db$block, x)
    vectored <- hs_scan_vector(db$vectored, chunks)
    calls <- stream_calls(db$stream, chunks)
    stream <- do.call(rbind, calls)
    call <- rep(seq_along(calls), vapply(calls, nrow, integer(1)))
    info <- sprintf(
      "patterns %s, flags %s, ids %s, chunks %s",
      deparse(patterns),
      deparse(flags),
      deparse(ids),
      deparse(chunks)
    )
    if (nrow(vectored) != nrow(block) || nrow(stream) != nrow(block)) {
      differing <- differing + 1L
    }
    failures <- c(
      failures,
      sprintf(
        "vectored: %s, %s",
        repeat_violations(vectored, block, bounds),
        info
      ),
      sprintf(
        "stream: %s, %s",
        repeat_violations(stream, block, bounds, call),
        info
      )
    )
    if (!identical(sort_matches(drop_repeats(vectored)), sort_matches(block))) {
      failures <- c(failures, paste("vectored recipe:", info))
    }
    if (!identical(sort_matches(drop_repeats(stream)), sort_matches(block))) {
      failures <- c(failures, paste("stream recipe:", info))
    }
    if (
      !identical(
        sort_matches(drop_stream_repeats(calls, chunks)),
        sort_matches(block)
      )
    ) {
      failures <- c(failures, paste("stream recipe, call by call:", info))
    }
  }

  expect_identical(head(failures, 10), character())
  # Not vacuous: with seed 60, 59 of the 1000 trials have a repeat, and 6
  # of the first 100, which are all gctorture draws.
  expect_gt(differing, n_trials %/% 50L)
})
