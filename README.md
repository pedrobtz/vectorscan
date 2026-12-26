
<!-- README.md is generated from README.Rmd. Please edit that file -->

# vectorscan

<!-- badges: start -->

[![Lifecycle:
experimental](https://img.shields.io/badge/lifecycle-experimental-orange.svg)](https://lifecycle.r-lib.org/articles/stages.html#experimental)
[![R-CMD-check](https://github.com/pedrobtz/vectorscan/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/pedrobtz/vectorscan/actions/workflows/R-CMD-check.yaml)
[![native-checks](https://github.com/pedrobtz/vectorscan/actions/workflows/native-checks.yaml/badge.svg)](https://github.com/pedrobtz/vectorscan/actions/workflows/native-checks.yaml)
[![coverage](https://raw.githubusercontent.com/pedrobtz/vectorscan/gh-pages/badges/coverage.svg)](https://github.com/pedrobtz/vectorscan/actions/workflows/coverage.yaml)
<!-- badges: end -->

vectorscan matches many regular expressions against a character vector
in one pass, and turns lines of text into data frame columns.

- Patterns are compiled together by
  [Vectorscan](https://github.com/VectorCamp/vectorscan), the portable
  fork of Intel’s Hyperscan, so each string is read once however many
  patterns there are. Vectorscan has no backreferences and no
  lookaround.
- `hs_capture()` returns the same data frame as
  `utils::strcapture(perl = TRUE)`, `proto` included, 20 to 27 times
  faster on a million log lines, by matching with
  [PCRE2](https://github.com/PCRE2Project/pcre2) and filling the columns
  in C.
- Both libraries are bundled. Vectorscan is built when the package is
  installed, and PCRE2 too when the system has none.

## Installation

vectorscan is not on CRAN yet. Install it from r-universe:

``` r
install.packages("vectorscan", repos = c("https://pedrobtz.r-universe.dev", "https://cloud.r-project.org"))
```

or the development version from GitHub with
`pak::pak("pedrobtz/vectorscan")`. A build from source needs CMake and a
64-bit x86, ARM or little-endian POWER machine.

## Usage

`hs_detect()` is `grepl()` for a whole set of patterns, and `hs_match()`
says which pattern matched, where, and what text:

``` r
library(vectorscan)

log <- c(
  "2026-09-26 10:15:09 [WARN] login failed user=bob ip=203.0.113.9",
  "2026-09-26 10:16:00 [ERROR] payment declined for order 7731",
  "--- log rotated ---"
)
rules <- c(
  failure = "failed|declined",
  ip = "\\b(?:[0-9]{1,3}\\.){3}[0-9]{1,3}\\b"
)

hs_detect(rules, log)
#> [1]  TRUE  TRUE FALSE
hs_match(rules, log)
#>   input id pattern from to       match
#> 1     1  0 failure   33 39      failed
#> 2     1  1      ip   52 63 203.0.113.9
#> 3     2  0 failure   36 44    declined
```

`id` numbers the patterns from zero, and `from` and `to` are byte
offsets counted from zero, so a match is bytes `from + 1` to `to`.

`hs_capture()` parses each line with one regular expression, one column
per named group; a line that does not fit is a row of `NA`:

``` r
fmt <- "^(?<date>\\S+) (?<time>\\S+) \\[(?<level>\\w+)\\] (?<message>.*)$"
hs_capture(fmt, log)
#>         date     time level                              message
#> 1 2026-09-26 10:15:09  WARN login failed user=bob ip=203.0.113.9
#> 2 2026-09-26 10:16:00 ERROR      payment declined for order 7731
#> 3       <NA>     <NA>  <NA>                                 <NA>
```

The package also compiles a set of patterns once for reuse, scans text
that arrives in chunks, and reads Hyperscan’s pattern files; [Get
started](https://pedrobtz.github.io/vectorscan/articles/vectorscan.html)
shows how.

## Learn more

- [Get
  started](https://pedrobtz.github.io/vectorscan/articles/vectorscan.html):
  the matching functions, compiled databases, capture groups and the
  low-level interface, on one running example.
- [Parsing
  logs](https://pedrobtz.github.io/vectorscan/articles/parsing-logs.html):
  typed columns, files that mix formats, timings, and limits for
  untrusted input.
- [Install and build from
  source](https://pedrobtz.github.io/vectorscan/articles/installation.html):
  build requirements, supported platforms and build options.
- [Benchmarks](https://pedrobtz.github.io/vectorscan/articles/benchmarks.html):
  timings against R’s other regular expression engines, and when not to
  use this package.
- [Reference](https://pedrobtz.github.io/vectorscan/reference/index.html):
  every function.
