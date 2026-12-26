# File-level definitions the tests share live in helper files: under
# devtools::test(shuffle = TRUE) a definition left in a test file can run
# after the test that uses it.

# `n` strings "k=<8 digits>vvv...", each `len` bytes after the "k=": text
# about the size of PCRE2's interpreter frame vector (test-capture-interp.R).
frame_sized <- function(n, len) {
  sprintf("k=%08d%s", seq_len(n), strrep("v", len - 8L))
}

# The rows whose text is not the expected text: integer() when all agree,
# and a short failure message when they do not.
wrong_rows <- function(got, expected) {
  which(is.na(got) != is.na(expected) | (!is.na(got) & got != expected))
}
