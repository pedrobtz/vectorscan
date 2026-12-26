# A group name repeated inside one format.
.libPaths(c(Sys.getenv("VSLIB"), .libPaths()))
library(vectorscan)
x <- c("a", "b", "ab", "c")
cat("== one pattern, (?J) duplicate names\n")
p <- "(?J)^(?:(?<n>a)|(?<n>b))$"
print(hs_capture_compile(p)$names)
print(hs_capture(p, x))
cat(
  "base R regexpr capture.names:",
  attr(regexpr(p, x, perl = TRUE), "capture.names"),
  "\n"
)
cat("== the same pattern as a format of a rule set\n")
print(hs_capture(c(r1 = p, r2 = "^(?<m>c)$"), x))
cat("== (?J) both groups set\n")
p2 <- "(?J)^(?<n>a)(?<n>b)$"
print(hs_capture(p2, x))
print(hs_capture(c(r1 = p2, r2 = "^(?<m>c)$"), x))
cat("== unnamed group 1 and a group named V1 in one format\n")
p3 <- "^(a)(?<V1>b)$"
print(hs_capture(p3, x))
print(hs_capture(c(r1 = p3, r2 = "^(?<m>c)$"), x))
cat("== unnamed second group and (?<V2>) first\n")
p4 <- "^(?<V2>a)(b)$"
print(hs_capture(p4, x))
print(hs_capture(c(r1 = p4, r2 = "^(?<m>c)$"), x))
cat("== proto with a rule set that has the duplicate\n")
print(tryCatch(
  hs_capture(
    c(r1 = p, r2 = "^(?<m>c)$"),
    x,
    data.frame(n = character(), m = character())
  ),
  error = function(e) conditionMessage(e)
))
cat("== branch reset with names (same number)\n")
p5 <- "^(?|(?<n>a)|(?<n>b))$"
print(hs_capture(p5, x))
print(hs_capture(c(r1 = p5, r2 = "^(?<m>c)$"), x))
