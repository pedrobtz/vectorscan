skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")

test_that("match_limit stops catastrophic backtracking, JIT or not", {
  evil <- paste0(strrep("a", 28), "!")
  for (jit in c(TRUE, FALSE)) {
    p <- hs_capture_compile("^(a+)+$", jit = jit)
    expect_warning(
      out <- hs_capture(p, c(evil, "aaa"), match_limit = 10000),
      "1 element could not be matched \\(match limit exceeded\\)",
      info = paste("jit", jit)
    )
    expect_identical(out$V1, c(NA, "aaa"), info = paste("jit", jit))
  }
})

test_that("depth_limit bounds deep recursion; the defaults do not", {
  deep <- paste0(strrep("a", 3000), strrep("b", 3000))
  for (jit in c(TRUE, FALSE)) {
    p <- hs_capture_compile("^(a(?1)?b)$", jit = jit)
    expect_warning(
      out <- hs_capture(p, c(deep, "ab"), depth_limit = 50),
      "depth limit exceeded",
      info = paste("jit", jit)
    )
    expect_identical(is.na(out$V1), c(TRUE, FALSE), info = paste("jit", jit))
    expect_false(
      anyNA(hs_capture(p, c(deep, "ab"))$V1),
      info = paste("jit", jit)
    )
  }
})

test_that("the interpreter and JIT give identical results", {
  # Without JIT both sides would be the interpreter (#95).
  skip_if_not(
    isTRUE(hs_capture_compile("(a)", jit = TRUE)$jit),
    "PCRE2 without JIT: the comparison would be the interpreter with itself"
  )
  withr::local_seed(11)
  alphabet <- c(strsplit("abcdxy12 ,=", "")[[1]], "é")
  x <- c(
    NA,
    "",
    vapply(
      1:500,
      function(i) {
        paste(sample(alphabet, sample(0:16, 1), TRUE), collapse = "")
      },
      character(1)
    )
  )
  for (p in c(
    "^(\\w+)=(\\d*)",
    "(a+)(b*)",
    "(?<k>[a-c]{2})(?<v>.)?",
    "(x)|(y)"
  )) {
    jit <- hs_capture_compile(p, jit = TRUE)
    expect_true(jit$jit, info = p)
    expect_identical(
      hs_capture(hs_capture_compile(p, jit = FALSE), x),
      hs_capture(jit, x),
      info = p
    )
  }
  expect_output(print(hs_capture_compile("(a)", jit = FALSE)), "interpreted")
})

test_that("limits are validated", {
  expect_error(
    hs_capture("(a)", "a", match_limit = 0),
    class = "vectorscan_error"
  )
  expect_error(
    hs_capture("(a)", "a", match_limit = "10"),
    class = "vectorscan_error"
  )
  expect_error(
    hs_capture("(a)", "a", depth_limit = c(1, 2)),
    class = "vectorscan_error"
  )
  expect_error(
    hs_capture("(a)", "a", depth_limit = 1.5),
    class = "vectorscan_error"
  )
})

test_that("a limit hit on a rule-set format gives an NA row and the warning (#85)", {
  evil <- paste0(strrep("a", 28), "!")
  # The branch reset keeps Vectorscan from prefiltering the first format, so
  # PCRE2 tries it on every element.
  rules <- c(bad = "(?|^(a+)+$)", ok = "^(\\w+)!$")
  x <- c(evil, "b!")
  # The evil line hits the limit on the first format, so whether that format
  # matches is unknown: it stops there, with an NA row, rather than going on
  # to the second format (which matches it).
  expect_warning(
    out <- hs_capture(rules, x, match_limit = 10000),
    "^1 element could not be matched \\(match limit exceeded\\)"
  )
  expect_identical(out$pattern, c(NA, "ok"))
  expect_identical(out$V1, c(NA, "b"))
  # The oracle: the formats one at a time, in order. The first alone gives
  # the evil line an NA row and the warning; "b!" falls through to the second.
  expect_warning(
    first <- hs_capture(rules[["bad"]], x, match_limit = 10000),
    "^1 element could not be matched"
  )
  expect_identical(first$V1, c(NA_character_, NA_character_))
  second <- hs_capture(rules[["ok"]], x[2], match_limit = 10000)
  expect_identical(second$V1, out$V1[2])

  # Where the prefilter routes the first format, PCRE2 does not run it on
  # the evil line, which Vectorscan shows it cannot match: no limit is hit,
  # and the line goes on to the second format. A stub build has no
  # prefilter, so every format runs there.
  skip_if_not(hs_available(), "the prefilter needs Vectorscan")
  routed <- c(bad = "^(a+)+$", ok = "^(\\w+)!$")
  expect_no_warning(out <- hs_capture(routed, x, match_limit = 10000))
  expect_identical(out$pattern, c("ok", "ok"))
})

test_that("match_limit and depth_limit reach PCRE2 exactly (#38)", {
  # The oracle is pcre2test's find_limits for this pattern and subject
  # ("Minimum match limit" and "Minimum depth limit"), which PCRE2 10.48 and
  # 10.49 agree on: 23 and 10 for the interpreter, 4 for JIT. JIT does not
  # use the depth limit.
  pattern <- "^(a|ab)*c$"
  subject <- "abababc"
  straddle <- function(p, limit, argument, reason, info) {
    args <- list(p, subject)
    args[[argument]] <- limit - 1
    expect_warning(
      out <- do.call(hs_capture, args),
      sprintf("1 element could not be matched \\(%s\\)", reason),
      info = info
    )
    expect_identical(out$V1, NA_character_, info = info)
    args[[argument]] <- limit
    expect_no_warning(out <- do.call(hs_capture, args))
    expect_identical(out$V1, "ab", info = info)
  }

  interpreted <- hs_capture_compile(pattern, jit = FALSE)
  straddle(
    interpreted,
    23,
    "match_limit",
    "match limit exceeded",
    "interpreter"
  )
  straddle(
    interpreted,
    10,
    "depth_limit",
    "matching depth limit exceeded",
    "interpreter"
  )

  # The largest limit R can give survives the conversion to uint32_t. Before
  # the JIT skip, so that it runs where PCRE2 has no JIT too (#95).
  expect_identical(
    hs_capture(interpreted, subject, match_limit = .Machine$integer.max)$V1,
    "ab"
  )
  expect_identical(
    hs_capture(interpreted, subject, depth_limit = .Machine$integer.max)$V1,
    "ab"
  )

  jit <- hs_capture_compile(pattern, jit = TRUE)
  skip_if_not(isTRUE(jit$jit), "PCRE2 without JIT")
  straddle(jit, 4, "match_limit", "match limit exceeded", "JIT")
  expect_identical(hs_capture(jit, subject, depth_limit = 1)$V1, "ab")
})

test_that("a rule set passes match_limit to each rule exactly (#38)", {
  rules <- c(alt = "^(a|ab)*c$", any = "^(.)")
  x <- "abababc"
  # JIT, the rule sets' default: 4 matches the first rule; 3 hits the limit
  # on it, which gives the element an NA row and the warning rather than the
  # second rule (#85).
  skip_if_not(isTRUE(hs_capture_compile("(a)")$jit), "PCRE2 without JIT")
  expect_identical(hs_capture(rules, x, match_limit = 4)$pattern, "alt")
  expect_warning(
    out <- hs_capture(rules, x, match_limit = 3),
    "^1 element could not be matched \\(match limit exceeded\\)"
  )
  expect_identical(out$pattern, NA_character_)
})
