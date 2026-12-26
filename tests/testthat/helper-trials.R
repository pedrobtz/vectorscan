# File-level definitions the tests share live in helper files: under
# devtools::test(shuffle = TRUE) a definition left in a test file can run
# after the test that uses it.

# How many random cases a property test draws: `n`, or a tenth of it under
# gctorture (r-actions sets R_ACTIONS_WORKFLOW to "gctorture"). There every
# expectation pays for a collection at each step of its allocations, and the
# pull-request run holds the whole suite to a 10-minute budget. The C paths
# a case reaches are the same at any count, and every other leg draws all
# `n`.
property_trials <- function(n) {
  if (identical(Sys.getenv("R_ACTIONS_WORKFLOW"), "gctorture")) {
    return(max(n %/% 10L, 1L))
  }
  n
}
