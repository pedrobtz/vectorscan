test_that("callbacks receive each match and the context", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, c("foo", "bar"), ids = c(10L, 20L))
  seen <- list()

  count <- hs_scan(
    db,
    "foobar",
    callback = function(id, from, to, flags, context) {
      seen[[length(seen) + 1L]] <<- list(id = id, to = to, tag = context$tag)
      FALSE
    },
    context = list(tag = "ctx")
  )

  expect_equal(count, 2L)
  expect_equal(vapply(seen, `[[`, integer(1), "id"), c(10L, 20L))
  expect_equal(vapply(seen, `[[`, numeric(1), "to"), c(3, 6))
  expect_equal(unique(vapply(seen, `[[`, character(1), "tag")), "ctx")
})

test_that("an error in a callback stops the scan and is reported", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "o")
  calls <- 0L

  expect_error(
    suppressMessages(hs_scan(db, strrep("o", 100), callback = function(...) {
      calls <<- calls + 1L
      stop("boom")
    })),
    "boom",
    class = "simpleError"
  )
  expect_equal(calls, 1L)
})

test_that("scans work normally after a callback error", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "o")

  for (i in 1:20) {
    try(
      suppressMessages(hs_scan(db, "ooo", callback = function(...) {
        stop("boom")
      })),
      silent = TRUE
    )
  }
  expect_equal(nrow(hs_scan(db, "ooo")), 3L)
})

test_that("callbacks see NA start offsets unless SOM is requested", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, c("foo", "bar"), flags = c(HS_FLAG_NONE, HS_FLAG_SOM_LEFTMOST))
  from <- c()

  hs_scan(db, "foobar", callback = function(id, from_i, to, flags, context) {
    from <<- c(from, from_i)
    FALSE
  })

  expect_equal(from, c(NA, 3))
})

test_that("vectored scans pass callbacks through", {
  skip_if_not(hs_available())

  db <- hs_database(HS_MODE_VECTORED)
  hs_compile(db, "foobar")
  seen <- 0L

  hs_scan_vector(db, c("foo", "bar"), callback = function(...) {
    seen <<- seen + 1L
    FALSE
  })

  expect_equal(seen, 1L)
})

test_that("non-function callbacks are rejected", {
  skip_if_not(hs_available())

  db <- hs_database()
  hs_compile(db, "foo")

  expect_error(hs_scan(db, "foo", callback = "f"), class = "vectorscan_error")
})

test_that("a callback stops the scan only by returning TRUE (#84)", {
  skip_if_not(hs_available())

  # Values asLogical() reads as TRUE, and others: none of them stops.
  values <- list(1, 5L, 0.5, "TRUE", "T", c(TRUE, FALSE), NA, NULL, list(TRUE))
  scans <- callback_scans()
  for (scan in names(scans)) {
    entry <- scans[[scan]]
    expect_gt(entry$want, 1L)
    for (value in values) {
      calls <- 0L
      count <- entry$run(function(...) {
        calls <<- calls + 1L
        value
      })
      info <- paste(scan, deparse(value))
      expect_identical(calls, entry$want, info = info)
      expect_identical(count, entry$want, info = info)
    }
    # A callback whose last expression is an assignment returns its value.
    n <- 0
    entry$run(function(...) n <<- n + 1)
    expect_identical(n, as.numeric(entry$want), info = scan)
    n <- 0
    entry$run(function(...) {
      n <<- n + 1
      invisible(n)
    })
    expect_identical(n, as.numeric(entry$want), info = scan)

    # TRUE, a single logical, still stops at the first match.
    calls <- 0L
    entry$run(function(...) {
      calls <<- calls + 1L
      TRUE
    })
    expect_identical(calls, 1L, info = scan)
  }
})

test_that("the context reaches the callback as the value given (#77)", {
  skip_if_not(hs_available())

  contexts <- list(
    symbol = quote(vectorscan_no_such_object),
    call = quote(1 + 2),
    side_effect = quote(stop("evaluated")),
    formula = y ~ x,
    environment = new.env(),
    list = list(quote(a + b), as.name("pi")),
    expression = expression(a + b),
    null = NULL
  )
  scans <- callback_scans()
  for (scan in names(scans)) {
    entry <- scans[[scan]]
    for (name in names(contexts)) {
      seen <- list()
      entry$run(
        function(id, from, to, flags, context) {
          seen <<- c(seen, list(context))
          FALSE
        },
        contexts[[name]]
      )
      info <- paste(scan, name)
      expect_length(seen, entry$want)
      for (value in seen) {
        expect_identical(value, contexts[[name]], info = info)
      }
    }
  }
})

test_that("warnings and messages from a callback reach the caller (#103)", {
  skip_if_not(hs_available())

  scans <- callback_scans()
  for (scan in names(scans)) {
    entry <- scans[[scan]]
    got <- character()
    count <- withCallingHandlers(
      entry$run(function(id, ...) {
        warning("w", call. = FALSE)
        message("m")
        FALSE
      }),
      warning = function(w) {
        got <<- c(got, conditionMessage(w))
        invokeRestart("muffleWarning")
      },
      message = function(m) {
        got <<- c(got, conditionMessage(m))
        invokeRestart("muffleMessage")
      }
    )
    # In the order the callback raised them, and every match was seen.
    expect_identical(got, rep(c("w", "m\n"), entry$want), info = scan)
    expect_identical(count, entry$want, info = scan)

    expect_no_warning(suppressWarnings(entry$run(function(...) {
      warning("w")
      FALSE
    })))
    expect_no_message(suppressMessages(entry$run(function(...) {
      message("m")
      FALSE
    })))
    # The condition itself, with its class (once: TRUE stops the scan).
    expect_warning(
      entry$run(function(...) {
        warning(warningCondition("classed", class = "my_warning"))
        TRUE
      }),
      class = "my_warning"
    )
    # Raised before the callback's error, which still comes last.
    expect_warning(
      expect_error(
        entry$run(function(...) {
          warning("before")
          stop("boom")
        }),
        "boom",
        class = "simpleError"
      ),
      "before"
    )
  }
})

test_that("a callback left by a restart is re-signalled as an interrupt (#80, #99)", {
  skip_if_not(hs_available())

  scans <- callback_scans()
  for (scan in names(scans)) {
    entry <- scans[[scan]]
    calls <- 0L
    got <- tryCatch(
      entry$run(function(...) {
        calls <<- calls + 1L
        invokeRestart("abort")
      }),
      interrupt = function(c) c
    )
    expect_s3_class(got, "vectorscan_interrupt")
    expect_s3_class(got, "interrupt")
    # The scan stopped at the first call.
    expect_identical(calls, 1L, info = scan)

    # A warning raised first is re-signalled first.
    expect_warning(
      tryCatch(
        entry$run(function(...) {
          warning("first")
          invokeRestart("abort")
        }),
        interrupt = function(c) NULL
      ),
      "first"
    )

    # Nothing is left in use: the same scan runs again.
    expect_identical(entry$run(function(...) FALSE), entry$want, info = scan)
  }
})

test_that("an unhandled interrupt from a callback returns to the top level (#80)", {
  skip_if_not(hs_available())

  # As an interrupt does: the "abort" restart, which withRestarts() can
  # stand in for. (testthat reports the interrupt it sees on the way.)
  db <- hs_compile("a")
  expect_identical(
    withRestarts(
      hs_scan(db, "aa", callback = function(...) invokeRestart("abort")),
      abort = function() "aborted"
    ),
    "aborted"
  )
  expect_identical(nrow(hs_scan(db, "aa")), 2L)
})

test_that("a verb called from a callback on the same database is refused (#99)", {
  skip_if_not(hs_available())

  db <- hs_compile("a")
  for (verb in list(hs_detect, hs_count, hs_match, hs_extract)) {
    expect_error(
      hs_scan(db, "aa", callback = function(...) {
        verb(db, "a")
        FALSE
      }),
      class = "vectorscan_error_scratch_in_use"
    )
    expect_identical(hs_count(db, "aaa"), 3L)
  }
})
