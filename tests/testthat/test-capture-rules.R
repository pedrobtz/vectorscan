skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")

test_that("each element is captured by the first matching format", {
  x <- c(
    "GET /index.html 200",
    "user=ada action=login",
    "colour=blue",
    "user=bob",
    NA,
    "POST /api 500"
  )
  out <- hs_capture(rules, x)

  expect_named(
    out,
    c("pattern", "method", "path", "status", "user", "action", "key", "value")
  )
  expect_identical(out$pattern, c("http", "audit", "kv", "kv", NA, "http"))
  expect_identical(out$status, c("200", NA, NA, NA, NA, "500"))
  expect_identical(out$user, c(NA, "ada", NA, NA, NA, NA))
  expect_identical(out$key, c(NA, NA, "colour", "user", NA, NA))
})

test_that("rule sets agree with trying every rule in order", {
  withr::local_seed(7)
  make <- function() {
    switch(
      sample(4, 1),
      sprintf(
        "%s /%s %d",
        sample(c("GET", "PUT"), 1),
        paste(sample(letters, 3), collapse = ""),
        sample(100:599, 1)
      ),
      sprintf(
        "user=%s action=%s",
        sample(c("ada", "bob"), 1),
        sample(c("login", "logout"), 1)
      ),
      sprintf("%s=%s", sample(letters, 1), sample(c("", "1", "x y"), 1)),
      paste(sample(c(letters, " ", "="), 12, TRUE), collapse = "")
    )
  }
  x <- c(NA, replicate(2000, make()))
  # Also a rule Vectorscan cannot prefilter (branch reset), and unnamed groups.
  rules2 <- c(rules, reset = "^(?|(\\d+)|([a-z]+))$", "^(\\w) (\\w)")

  expect_identical(hs_capture(rules2, x), naive(rules2, x))
  compiled <- hs_capture_compile(rules2)
  # A build without Vectorscan (stubs) captures every rule unrouted.
  expected <- if (hs_available()) {
    c(TRUE, TRUE, TRUE, FALSE, TRUE)
  } else {
    rep(FALSE, 5)
  }
  expect_identical(compiled$prefiltered, expected)
  expect_output(print(compiled), "5 rules")
})

test_that("naive() fills repeated and colliding names as rule sets do (#98, #79)", {
  # The cases the old oracle, built on the package's own helpers, shared a
  # bug with: names repeated in one format (?J), and an unnamed group whose
  # V<k> the format gives to a named group.
  rules3 <- c(
    dup = "(?J)^(?:(?<k>a)|(?<k>b))=(?<v>\\d)$",
    clash = "^(\\w)-(?<V1>\\w)$",
    plain = "^(\\w+)$"
  )
  x <- c("a=1", "b=2", "x-y", "word", "none here", NA)
  want <- naive(rules3, x)
  # By hand: the k column takes whichever k took part; clash's unnamed
  # group is V1.1, and plain's V1 shares the column clash names V1.
  expect_named(want, c("pattern", "k", "v", "V1.1", "V1"))
  expect_identical(want$pattern, c("dup", "dup", "clash", "plain", NA, NA))
  expect_identical(want$k, c("a", "b", NA, NA, NA, NA))
  expect_identical(want$V1.1, c(NA, NA, "x", NA, NA, NA))
  expect_identical(want$V1, c(NA, NA, "y", "word", NA, NA))
  expect_identical(hs_capture(rules3, x), want)
})

test_that("shared group names share a column; proto types by name", {
  x <- c("a=1", "b:2")
  two <- c(eq = "^(?<k>\\w)=(?<v>\\d)$", colon = "^(?<k>\\w):(?<v>\\d)$")
  out <- hs_capture(two, x, proto = data.frame(v = integer(), k = character()))

  expect_named(out, c("pattern", "v", "k"))
  expect_identical(out$v, c(1L, 2L))
  expect_identical(out$k, c("a", "b"))
  expect_error(
    hs_capture(two, x, proto = data.frame(k = character())),
    class = "vectorscan_error"
  )
})

test_that("rules without groups, and zero-length input", {
  out <- hs_capture(c(a = "foo", b = "bar"), c("xbar", "foo", "none"))
  expect_named(out, "pattern")
  expect_identical(out$pattern, c("b", "a", NA))

  empty <- hs_capture(rules, character())
  expect_identical(nrow(empty), 0L)
  expect_identical(names(empty)[[1]], "pattern")
})

test_that("rule sets are validated", {
  expect_error(
    hs_capture(c("(?<pattern>a)", "b"), "a"),
    "cannot be called `pattern`",
    class = "vectorscan_error_argument"
  )
  expect_error(hs_capture(c("a", NA), "a"), class = "vectorscan_error")
})
