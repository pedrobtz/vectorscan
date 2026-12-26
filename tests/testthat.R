# testthat is in Suggests, so the tests run only where it is installed.
# CRAN's NOSUGGESTS flavor (the full profile's `nosuggests` leg) checks the
# package without it, and a bare library(testthat) fails there.
if (requireNamespace("testthat", quietly = TRUE)) {
  library(testthat)
  library(vectorscan)

  test_check("vectorscan")
}
