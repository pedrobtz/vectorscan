.libPaths(c(Sys.getenv("VSLIB"), .libPaths()))
suppressPackageStartupMessages(library(vectorscan))
say <- function(...) cat("\n==", ..., "\n")
tryc <- function(expr) {
  tryCatch(
    expr,
    error = function(e) {
      cat(
        "ERROR class:",
        paste(class(e), collapse = ","),
        "msg:",
        conditionMessage(e),
        "\n"
      )
    },
    warning = function(w) cat("WARNING:", conditionMessage(w), "\n")
  )
}

say("B2 stream silent after callback stop")
st <- hs_stream_open(hs_compile(hs_database(HS_MODE_STREAM), "a"))
invisible(hs_stream_scan(st, "aa", callback = function(...) TRUE))
print(st)
cat(
  "rows after stop:",
  nrow(hs_stream_scan(st, "aaaa")),
  " close rows:",
  nrow(hs_stream_close(st)),
  "\n"
)

say("B3 repeated ids")
db <- hs_compile(
  hs_database(),
  c(a = "foo", b = "bar"),
  ids = c(7, 7),
  flags = c(HS_FLAG_SOM_LEFTMOST, 0L)
)
print(hs_match(db, "xx foo bar"))
print(hs_count(
  hs_compile(hs_database(), c("foo", "bar"), ids = 3),
  c("foo", "bar"),
  per_pattern = TRUE
))

say("R1 close in callback")
db <- hs_database(HS_MODE_STREAM)
hs_compile(db, c("foo", "bar$"))
s1 <- hs_stream_open(db)
s2 <- hs_stream_open(db)
invisible(hs_stream_scan(s2, "xx bar"))
invisible(hs_stream_scan(s1, "foo", callback = function(...) {
  try(hs_stream_close(s2), silent = TRUE)
  FALSE
}))
print(s2)
tryc(hs_stream_close(s2))

say("R2 context evaluated")
b <- hs_compile("a")
x <- "a global named x"
invisible(hs_scan(
  b,
  "a",
  function(id, from, to, flags, context) {
    print(context)
    FALSE
  },
  context = quote(x)
))

say("R3 ids 2^31")
tryc({
  d <- hs_compile(hs_database(), c("a", "b"), ids = c(2^31, 2^31 + 1))
  print(d$pattern_ids)
})
tryc(hs_capture("(a)", "a", match_limit = Inf))

say("R4 dup group names in rule set")
p <- "(?J)^(?:(?<v>\\d+)|(?<v>[a-z]+))$"
print(hs_capture(c(one = p, two = "^(?<z>!)$"), c("12", "ab")))

say("R5 unclassed errors")
tryc(hs_capture("(a", "a"))
tryc(hs_load(tempfile()))

say("H1-F1 prefilter misses")
fm <- c(
  http = "^(?<method>[A-Z]+) (?<path>\\S+) (?<status>\\d{3})$",
  kv = "^id=(?<id>\\d{,4})$"
)
print(hs_capture(fm, c("id=7", "GET /a 200", "id=")))
print(hs_capture(
  c(k = "^(\\p{Katakana}+)$", z = "^(z)$"),
  c("\u30e9\u30fc\u30e1\u30f3", "z")
))

say("H1-F3 (*UTF8) bypass")
tryc(print(hs_count("(*UTF8).", "a\xe9b")))

say("F6 truthy callback")
db <- hs_compile(hs_database(), "a", ids = 5)
n <- 0
invisible(hs_scan(
  db,
  "aaaa",
  callback = function(id, from, to, flags, context) n <<- n + 1
))
cat("n =", n, "\n")

say("F8 invalid utf8 marked")
m <- hs_match(".", "\u00e9")
print(validUTF8(m$match))
tryc(nchar(m$match))

say("F9 no groups")
print(dim(hs_capture("^ERROR", c("ERROR x", "ok", NA))))
tryc(print(dim(utils::strcapture(
  "^ERROR",
  c("ERROR x", "ok", NA),
  proto = data.frame(),
  perl = TRUE
))))

say("F11 limit fallthrough")
fm2 <- c(first = "(?|^(?<a>\\w+) (?:\\w+ )*(?<n>\\d+)$)", rest = "^(?<all>.*)$")
tryc(print(hs_capture(fm2, "alpha beta gamma delta 42", match_limit = 5)))

say("F12 numeric names")
print(
  hs_match(
    data.frame(pattern = c("a", "b"), name = c(100000, 1234567.5)),
    "ab"
  )$pattern
)

say("F13 unknown ids per_pattern")
du <- hs_deserialize(as.vector(hs_serialize(hs_compile(c("a", "b", "c")))))
print(hs_count(du, c("a", "c"), per_pattern = TRUE))

say("F14 SOM forced")
tryc(print(hs_match(data.frame(pattern = "a+", flags = "H"), "aaa")))

say("F16 save/load mode")
dbm <- hs_database(bitwOr(HS_MODE_STREAM, HS_MODE_SOM_HORIZON_LARGE))
hs_compile(dbm, "foo", flags = HS_FLAG_SOM_LEFTMOST)
back <- hs_deserialize(hs_serialize(dbm))
cat("mode", dbm$mode, "->", back$mode, "\n")
tryc(hs_compile(back, "foo", flags = HS_FLAG_SOM_LEFTMOST))

say("F18 zero blocks")
v <- hs_database(HS_MODE_VECTORED)
hs_compile(v, "a")
tryc(print(hs_scan_vector(v, list())))

say("F19 writeBin")
tryc(writeBin(hs_serialize(hs_compile("a")), tempfile()))

say("F20 non-logical")
print(hs_match("a", "xa", som = 1)$from)
tryc(print(hs_capture_compile("(a)", jit = 1)$jit))

say("F21 factor flags")
tryc(print(hs_detect(
  data.frame(pattern = factor("A"), flags = factor("i")),
  "a"
)))

say("F22 print after readRDS")
f <- tempfile()
saveRDS(hs_stream_open(hs_compile(hs_database(HS_MODE_STREAM), "a")), f)
print(readRDS(f))
saveRDS(hs_capture_compile("(a)"), f)
print(readRDS(f))

say("H2-9 c|c$ repeat")
v <- hs_database(HS_MODE_VECTORED)
hs_compile(v, "c|c$")
print(hs_scan_vector(v, "c")$to)
s <- hs_database(HS_MODE_STREAM)
hs_compile(s, "c|c$")
st <- hs_stream_open(s)
print(hs_stream_scan(st, "c")$to)
print(hs_stream_close(st)$to)

say("S1 warnings in callbacks")
withCallingHandlers(
  invisible(hs_scan(hs_compile("a"), "a", callback = function(...) {
    warning("w-in-cb")
    FALSE
  })),
  warning = function(w) {
    cat("caught:", conditionMessage(w), "\n")
    invokeRestart("muffleWarning")
  }
)

say("D8 message suggests NA for hs_scan")
tryc(hs_scan(hs_compile("a", flags = HS_FLAG_UTF8), "\xff"))
