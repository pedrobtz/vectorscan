# "Vectorscan's prefilter mode ... never misses a match" (?hs_capture):
# constructs where PCRE2 10.4x and Vectorscan's parser may read a pattern
# differently. For each: the format alone (PCRE2 only), the format first in
# a rule set (routed by the prefilter), and base R.
.libPaths(c(Sys.getenv("VSLIB"), .libPaths()))
library(vectorscan)
u <- function(...) intToUtf8(c(...))
cases <- list(
  list("^(a{,3})$", c("aaa", "a{,3}", "")),
  list("^(a{1, 3})$", c("aa", "a{1, 3}")),
  list("^(a{ 2 })$", c("aa", "a{ 2 }")),
  list("^(\\x{ 41 })$", c("A")),
  list("^(\\N{U+41})$", c("A")),
  list("^(\\o{101})$", c("A")),
  list("^(\\xe9)$", c(u(0xe9))),
  list("(?i)^(k)$", c(u(0x212a), "K")),
  list("(?i)^(s)$", c(u(0x17f), "S")),
  list("(?i)^(\\x{df})$", c(u(0x1e9e), u(0xdf))),
  list("(?i)^(\\x{3c3})$", c(u(0x3c2), u(0x3a3))),
  list("(?i)^(\\x{1c6})$", c(u(0x1c5), u(0x1c4))),
  list("(?i)^(\\x{10d0})$", c(u(0x1c90), u(0x10d0))), # Georgian Mtavruli, Unicode 11
  list("(?i)^(\\x{a7c8})$", c(u(0xa7c7))), # Unicode 13 case pair
  list("(?i)^(\\x{1e921})$", c(u(0x1e943), u(0x1e921))), # Adlam, Unicode 9
  list("(?i)^(\\x{10cd0})$", c(u(0x10d70))), # Garay? Unicode 16
  list("(?i)^(\\x{a7cb})$", c(u(0x264))), # Unicode 16 case pair
  list(
    "^(\\p{L}+)$",
    c(u(0x1e2c0), u(0x31350), u(0x10d00), u(0xa7c7), u(0x1c90), u(0x16d40))
  ),
  list("^(\\p{Lu}+)$", c(u(0x1c90), u(0xa7c7), u(0x1e921))),
  list("^(\\p{Nd}+)$", c(u(0x1e950), u(0x11d50), u(0x1fbf0), u(0x10d40))),
  list("^(\\p{So}+)$", c(u(0x1fae0), u(0x1f6dc))),
  list("^(\\p{Greek}+)$", c(u(0x3b1), u(0x1d7ca))),
  list("^(\\p{Han}+)$", c(u(0x31350), u(0x2ebf0), u(0x4e00))),
  list("(*UCP)^(\\w+)$", c(u(0x1e2c0), u(0xe9), u(0x16d40), u(0x1c90))),
  list("(*UCP)^(\\d+)$", c(u(0x1e950), u(0x661), u(0x1fbf0))),
  list("(*UCP)^(\\s+)$", c(u(0x2028), u(0xa0), u(0x180e), u(0x85))),
  list("(*UCP)(?i)^(\\x{e9})$", c(u(0xc9))),
  list("^(\\s+)$", c("\v", "\f", u(0x85), u(0xa0), "\r")),
  list("^(\\h+)$", c("\t", u(0xa0), u(0x180e), u(0x2003), u(0x3000))),
  list("^(\\v+)$", c("\v", u(0x85), u(0x2028), "\r")),
  list("^(\\R)$", c("\r\n", "\n", u(0x85), u(0x2028))),
  list("^(\\N+)$", c("ab", "a\rb")),
  list("^(.+)$", c("a\rb", u(0x2028), "a\n", "a\r\n", u(0x85))),
  list(
    "(a)$",
    c(
      "a\n",
      "a\r\n",
      "a\r",
      "a\n\n",
      paste0("a", u(0x85)),
      paste0("a", u(0x2028))
    )
  ),
  list("(?m)(a)$", c("a\nb", "a\r\nb", "a\rb", paste0("a", u(0x2028), "b"))),
  list("(?m)^(b)", c("a\nb", "a\r\nb", "a\rb", paste0("a", u(0x2028), "b"))),
  list("^([[:space:]]+)$", c("\v", u(0x85), u(0xa0))),
  list("^([[:punct:]]+)$", c("$", "+", "^", "`", u(0xa1), u(0x2014))),
  list("^([[:alpha:]]+)$", c(u(0xe9), "a")),
  list("^([[:word:]]+)$", c("a_1", u(0xe9))),
  list("^([\\w-]+)$", c("a-b")),
  list("^([a-\\d]+)$", c("a-1")),
  list("^([]a]+)$", c("]a")),
  list("^([^]a]+)$", c("bc")),
  list("^([\\Qa-c\\E]+)$", c("a-c", "b")),
  list("^(\\Qa.b\\E)$", c("a.b", "axb")),
  list("^(a)(?#c)(b)$", c("ab")),
  list("(?x)^ (a) # c\n (b) $", c("ab")),
  list("(?xx)^([a b]+)$", c("ab", "a b")),
  list("(?n)^(a)(?<k>b)$", c("ab")),
  list("^(a)\\g1$", c("aa")),
  list("^(a)\\g{-1}$", c("aa")),
  list("^(?<k>a)\\k<k>$", c("aa")),
  list("^(?<k>a)\\k{k}$", c("aa")),
  list("^(?P<k>a)(?P=k)$", c("aa")),
  list("^(a)\\10?$", c("a", "a\010")),
  list("^(\\101)$", c("A")),
  list("^(\\cA)$", c("\001")),
  list("^(\\e)$", c("\033")),
  list("^(\\a)$", c("\007")),
  list("^(?U)(a+)(a*)$", c("aaa")),
  list("^(?i:(a))(b)$", c("Ab", "AB")),
  list("^(a)(?^)(b)$", c("ab")),
  list("^(?s)(.+)$", c("a\nb")),
  list("^(?-s)(.+)$", c("a\nb")),
  list("^(\\X)$", c(paste0("e", u(0x301)))),
  list("^(a)(*ACCEPT)b", c("a", "ab")),
  list("^(a)(?:b|(*FAIL))", c("a", "ab")),
  list("^((?1)?a)$", c("aa")),
  list("^(a)(?(1)b|c)$", c("ab")),
  list("^(?=(a))a(b)$", c("ab")),
  list("^(?<=^)(a)", c("a")),
  list("(?<=\\Ka)(b)", c("ab")),
  list("^(\\S+)$", c(u(0xa0), u(0x85))),
  list("^([^\\n]+)$", c("a\rb")),
  list("^(\\D+)$", c(u(0x661))),
  list("^(\\W+)$", c(u(0xe9))),
  list("(?i)^([a-z]+)$", c(u(0x212a), u(0x17f))),
  list("(?i)^([^a-z]+)$", c(u(0x212a), u(0x17f), "1")),
  list("(?i)^(\\x{212a})$", c("k", "K")),
  list("^(.)$", c(u(0x10ffff), u(0xfffe), u(0xd7ff), u(0xe000))),
  list("^(\\x{10ffff})$", c(u(0x10ffff))),
  list(
    "^([\\x{80}-\\x{10ffff}]+)$",
    c(u(0x80, 0x7ff, 0x800, 0xffff, 0x10000, 0x10ffff))
  ),
  list("^([^\\x{80}-\\x{10ffff}]+)$", c("abc")),
  list("^(a|)$", c("", "a")),
  list("^()$", c("")),
  list("(^)", c("", "a")),
  list("($)", c("", "a")),
  list("(\\b)", c("", "a")),
  list("(\\B)", c("", "a"))
)
nbad <- 0L
for (cs in cases) {
  p <- cs[[1]]
  x <- cs[[2]]
  alone <- tryCatch(suppressWarnings(hs_capture(p, x)), error = function(e) e)
  if (inherits(alone, "error")) {
    cat(sprintf(
      "%-34s PCRE2 rejects: %s\n",
      encodeString(p),
      conditionMessage(alone)
    ))
    next
  }
  rules <- hs_capture_compile(c(
    first = p,
    zz = "^(?<zzz>never matches anything\\x01)$"
  ))
  routed <- suppressWarnings(hs_capture(rules, x))
  base <- tryCatch(regexpr(p, x, perl = TRUE) != -1L, error = function(e) NA)
  m_alone <- rowSums(!is.na(alone)) > 0 | (ncol(alone) == 0)
  m_routed <- !is.na(routed$pattern)
  # matched status of the format alone, straight from C
  cp <- hs_capture_compile(p)
  raw <- .Call(
    vectorscan:::vctrsn_pcre2_capture_many,
    cp$ptr,
    x,
    NA_integer_,
    NA_integer_
  )$matched
  bad <- which(raw != m_routed | raw != base)
  flag <- if (length(bad)) {
    nbad <- nbad + 1L
    "MISMATCH"
  } else {
    "ok"
  }
  cat(sprintf(
    "%-34s prefiltered=%-5s %s\n",
    encodeString(p),
    rules$prefiltered[[1]],
    flag
  ))
  for (i in bad) {
    cat(sprintf(
      "      x=%s: alone (PCRE2)=%s, in rule set=%s, base R=%s\n",
      encodeString(x[i], quote = '"'),
      raw[i],
      m_routed[i],
      base[i]
    ))
  }
}
cat("cases with a mismatch:", nbad, "\n")
