.libPaths(c(Sys.getenv("VSLIB"), .libPaths()))
suppressPackageStartupMessages(library(vectorscan))
f <- tempfile()
writeBin(c(charToRaw("caf"), as.raw(c(0xc3, 0xa9)), charToRaw(" ok\n")), f)
x <- readLines(f)
cat("locale:", Sys.getlocale("LC_CTYPE"), " enc:", Encoding(x), "\n")
print(hs_match("ok", x)[, c("from", "to")])
print(hs_detect("<c3>", x))
print(hs_count("[^a-z ]", x))
print(tryCatch(
  hs_detect(hs_compile("x|<ff>", flags = "8"), "\xff"),
  error = function(e) class(e)[1]
))
