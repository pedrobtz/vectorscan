# File-level definitions the tests share live in helper files: under
# devtools::test(shuffle = TRUE) a definition left in a test file can run
# after the test that uses it.

# The size depends on the Vectorscan version and the CPU, so the snapshots
# hide the number; the tests compare it with hs_database_size().
hide_size <- function(lines) sub("size: [0-9]+ bytes", "size: <n> bytes", lines)

size_line <- function(database) {
  sprintf("  size: %.0f bytes", hs_database_size(database))
}

sort_matches <- function(m) {
  m <- m[order(m$to, m$id, m$from), , drop = FALSE]
  rownames(m) <- NULL
  m
}

restored <- function(x) {
  path <- withr::local_tempfile(.local_envir = parent.frame())
  saveRDS(x, path)
  readRDS(path)
}
