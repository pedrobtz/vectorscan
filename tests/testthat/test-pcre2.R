test_that("PCRE2 is linked, recent enough, and reports its route", {
  info <- vectorscan:::pcre2_info()
  skip_if(is.null(info), "built without PCRE2")

  expect_named(info, c("version", "jit", "source"))
  version <- as.numeric_version(sub(" .*", "", info$version))
  expect_true(version >= "10.34")
  expect_type(info$jit, "logical")
  expect_true(info$source %in% c("system", "vendored"))
})

# CI says which PCRE2 a leg must have, so a PCRE2 build that failed, and
# left a build without hs_capture() whose capture tests all skip, fails
# here instead.
test_that("the build has the PCRE2 CI expects (#94; VECTORSCAN_EXPECT_PCRE2)", {
  expected <- Sys.getenv("VECTORSCAN_EXPECT_PCRE2")
  skip_if(expected == "", "VECTORSCAN_EXPECT_PCRE2 is not set")
  expect_true(expected %in% c("system", "vendored", "none"))

  info <- vectorscan:::pcre2_info()
  if (identical(expected, "none")) {
    expect_null(info)
    expect_error(
      hs_capture("(a)", "a"),
      class = "vectorscan_error_unavailable"
    )
  } else {
    expect_false(is.null(info))
    expect_identical(info$source, expected)
    expect_identical(hs_capture("(a)", "a")$V1, "a")
  }
})

test_that("PCRE2 has JIT where CI expects it (#95; VECTORSCAN_EXPECT_JIT)", {
  skip_if_not(
    identical(Sys.getenv("VECTORSCAN_EXPECT_JIT"), "true"),
    "VECTORSCAN_EXPECT_JIT is not true"
  )
  info <- vectorscan:::pcre2_info()
  expect_false(is.null(info))
  skip_if(
    .Platform$OS.type == "windows" && identical(info$source, "system"),
    "Rtools' PCRE2, the system one on Windows, is built without JIT"
  )
  expect_true(info$jit)
  expect_true(hs_capture_compile("(a)")$jit)
  expect_true(hs_capture_compile("(a)", jit = TRUE)$jit)
})
