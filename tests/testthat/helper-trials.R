# File-level definitions the tests share live in helper files: under
# devtools::test(shuffle = TRUE) a definition left in a test file can run
# after the test that uses it.

# Under gctorture (r-actions sets R_ACTIONS_WORKFLOW to "gctorture") every
# expectation and every R call pays for a collection at each step of its
# allocations, and the pull-request run holds the whole suite to a
# 10-minute budget. Property and exhaustive tests take a tenth of their
# cases there: the C paths a case reaches are the same at any count, and
# every other leg runs all of them.
under_gctorture <- function() {
  identical(Sys.getenv("R_ACTIONS_WORKFLOW"), "gctorture")
}

# How many random cases a property test draws: `n`, or a tenth of it under
# gctorture.
property_trials <- function(n) {
  if (under_gctorture()) {
    return(max(n %/% 10L, 1L))
  }
  n
}

# The positions 1 to `n` an exhaustive test visits: all of them, or every
# tenth and the last under gctorture.
property_positions <- function(n) {
  if (!under_gctorture() || n < 1L) {
    return(seq_len(n))
  }
  unique(c(seq.int(1L, n, by = 10L), n))
}
