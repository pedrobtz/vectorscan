skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")

# PCRE2's interpreter allocates its frame vector (20,480 bytes and up) on
# the first interpreted match and keeps it in the match data. Elements whose
# captured text is about that size let a freed frame vector be handed to a
# captured string, so a loop that released it mid-way returns PCRE2's frames
# in place of the text (#72). The expected text is the input's own suffix
# (frame_sized() and wrong_rows() are in helper-native.R), taken with an
# explicit end: before R 4.6.0, substring()'s default `last` was 1,000,000,
# short of the retry test's 1,316,720-character elements.

test_that("the interpreter keeps its frames for the whole loop (#72)", {
  x <- frame_sized(6000L, 20432L)
  got <- hs_capture(hs_capture_compile("^(\\w+)=(.*)$", jit = FALSE), x)

  expect_identical(wrong_rows(got$V1, rep("k", length(x))), integer())
  expect_identical(wrong_rows(got$V2, substring(x, 3L, nchar(x))), integer())
})

test_that("(*NO_JIT) runs the interpreter over the whole loop (#72)", {
  x <- frame_sized(6000L, 20432L)
  got <- hs_capture(hs_capture_compile("(*NO_JIT)^(\\w+)=(.*)$"), x)

  expect_identical(wrong_rows(got$V1, rep("k", length(x))), integer())
  expect_identical(wrong_rows(got$V2, substring(x, 3L, nchar(x))), integer())
})

test_that("the interpreter keeps its frames with a collection at every allocation (#72)", {
  # Deterministic where the tests above depend on when R collects garbage:
  # with gctorture on, a frame vector released after one element is freed
  # at the next allocation, and malloc() hands its block to the next
  # captured string. The previous step is restored, for the gctorture
  # workflow that runs the whole suite under its own.
  x <- frame_sized(40L, 20432L)
  patterns <- list(
    hs_capture_compile("^(\\w+)=(.*)$", jit = FALSE),
    hs_capture_compile("(*NO_JIT)^(\\w+)=(.*)$")
  )
  for (cp in patterns) {
    old <- gctorture2(1L)
    got <- tryCatch(hs_capture(cp, x), finally = gctorture2(old))
    expect_identical(wrong_rows(got$V2, substring(x, 3L, nchar(x))), integer())
  }
})

test_that("elements retried after the JIT stack limit keep their frames (#72)", {
  skip_if_not(isTRUE(vectorscan:::pcre2_info()$jit), "PCRE2 without JIT")

  # 3000 nested groups overflow the JIT stack, so each element is retried in
  # the interpreter, whose frame vector grows to 1,310,720 bytes: the size
  # of each captured tail.
  head <- paste0(strrep("a", 3000L), strrep("b", 3000L))
  x <- sprintf("%s%08d%s", head, 1:20, strrep("7", 1310720L - 8L))
  got <- hs_capture("^(a(?1)?b)(\\d*)$", x)

  expect_identical(wrong_rows(got$V1, rep(head, length(x))), integer())
  expect_identical(wrong_rows(got$V2, substring(x, 6001L, nchar(x))), integer())
})

test_that("the interpreter agrees with regexec(perl = TRUE) on mixed input (#72)", {
  x <- c(frame_sized(50L, 20432L), "k=", NA, "no match", "k=v")
  p <- "^(\\w+)=(.*)$"
  expected <- regexec_groups(p, x, 2L)

  for (cp in list(hs_capture_compile(p, jit = FALSE), hs_capture_compile(p))) {
    got <- hs_capture(cp, x)
    expect_identical(wrong_rows(got$V1, expected[[1]]), integer())
    expect_identical(wrong_rows(got$V2, expected[[2]]), integer())
  }
})
