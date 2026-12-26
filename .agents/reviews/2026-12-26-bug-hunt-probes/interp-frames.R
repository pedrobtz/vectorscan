# H1, no memory tool: captured strings the size of the interpreter's frame
# vector (20480 bytes) so that, once the vector has been released and
# collected, malloc can hand its block to a CHARSXP the loop makes; PCRE2
# keeps writing frames there.
.libPaths(c(Sys.getenv("VSLIB"), .libPaths()))
library(vectorscan)
args <- commandArgs(TRUE)
n <- as.integer(args[[1]])
len <- as.integer(args[[2]])
jit <- as.logical(args[[3]])
p <- "^(\\w+)=(.*)$"
body <- strrep("v", len - 8L)
x <- sprintf("k=%08d%s", seq_len(n), body)
cp <- hs_capture_compile(p, jit = jit)
got <- hs_capture(cp, x)
exp2 <- substring(x, 3L)
ok <- identical(got$V2, exp2) && all(got$V1 == "k")
cat(sprintf("jit=%s n=%d len=%d identical: %s\n", jit, n, len, ok))
if (!ok) {
  bad <- which(is.na(got$V2) | got$V2 != exp2 | is.na(got$V1) | got$V1 != "k")
  cat("rows wrong:", length(bad), "\n")
  for (i in head(bad, 3)) {
    r <- charToRaw(got$V2[i])
    e <- charToRaw(exp2[i])
    d <- which(r != e)
    cat(sprintf(
      " row %d: nchar got %d exp %d; first differing byte at %d: got %s exp %s (%d bytes differ)\n",
      i,
      length(r),
      length(e),
      d[1],
      paste(r[d[1:8]], collapse = " "),
      paste(e[d[1:8]], collapse = " "),
      length(d)
    ))
  }
}
invisible(gc())
cat("gc ok\n")
