# File-level definitions the tests share live in helper files: under
# devtools::test(shuffle = TRUE) a definition left in a test file can run
# after the test that uses it.

bad <- c(
  "a\xff",
  "\x80",
  "\xe2\x82",
  "\xc0\xaf",
  "\xed\xa0\x80",
  "\xf4\x90\x80\x80"
)

bad_byte <- c(2L, 1L, 1L, 1L, 1L, 1L)

utf8_rules <- data.frame(pattern = c("a", "b"), flags = "8")

# The first bad byte by another route: one past the longest valid prefix.
first_bad_byte <- function(s) {
  b <- charToRaw(s)
  for (k in rev(seq_len(length(b) + 1L) - 1L)) {
    if (validUTF8(rawToChar(b[seq_len(k)]))) {
      return(k + 1L)
    }
  }
}

expect_invalid_utf8 <- function(expr, index, byte) {
  err <- expect_error(expr, class = "vectorscan_error_invalid_utf8")
  expect_s3_class(err, "vectorscan_error")
  expect_identical(err$index, index)
  expect_identical(err$byte, byte)
  invisible(err)
}

as_bytes <- function(x) {
  Encoding(x) <- "bytes"
  x
}
