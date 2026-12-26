# Get started with vectorscan

``` r

library(vectorscan)
```

We take four lines of a log and ask which of them match a set of rules,
what matched and where, and how to turn a line into columns. The
patterns are compiled by
[Vectorscan](https://github.com/VectorCamp/vectorscan), the portable
fork of Intel’s Hyperscan, into one database, so each string is read
once however many rules there are.

## Which lines match?

Here are the lines, and three rules with names:

``` r

log <- c(
  "2026-09-26 10:15:02 [INFO] login ok user=ada ip=10.0.0.7",
  "2026-09-26 10:15:09 [WARN] login failed user=bob ip=203.0.113.9",
  "2026-09-26 10:16:00 [ERROR] payment failed card=4242 4242 4242 4242",
  "--- log rotated ---"
)

rules <- c(
  failure = "failed|ERROR",
  ip = "\\b(?:[0-9]{1,3}\\.){3}[0-9]{1,3}\\b",
  card = "\\b(?:[0-9]{4} ){3}[0-9]{4}\\b"
)
```

[`hs_detect()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
is [`grepl()`](https://rdrr.io/r/base/grep.html) for all the rules at
once: `TRUE` where any of them matches.

``` r

hs_detect(rules, log)
#> [1]  TRUE  TRUE  TRUE FALSE
```

[`hs_count()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
counts matches. With `per_pattern = TRUE` there is one column per rule,
named after it:

``` r

hs_count(rules, log, per_pattern = TRUE)
#>      failure ip card
#> [1,]       0  1    0
#> [2,]       1  1    0
#> [3,]       2  0    1
#> [4,]       0  0    0
```

## What matched, and where?

[`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
returns one row per match: the element of `log` it was found in
(`input`), the rule’s number counting from zero (`id`) and its name, the
offsets and the text.

``` r

hs_match(rules, log)
#>   input id pattern from to               match
#> 1     1  1      ip   48 56            10.0.0.7
#> 2     2  0 failure   33 39              failed
#> 3     2  1      ip   52 63         203.0.113.9
#> 4     3  0 failure   21 26               ERROR
#> 5     3  0 failure   36 42              failed
#> 6     3  2    card   48 67 4242 4242 4242 4242
```

`from` and `to` are byte offsets counted from zero, so the match is
bytes `from + 1` to `to`.
[`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
keeps the text only, one character vector per line:

``` r

hs_extract(rules, log)
#> [[1]]
#> [1] "10.0.0.7"
#> 
#> [[2]]
#> [1] "failed"      "203.0.113.9"
#> 
#> [[3]]
#> [1] "ERROR"               "failed"              "4242 4242 4242 4242"
#> 
#> [[4]]
#> character(0)
```

One difference from [`grepl()`](https://rdrr.io/r/base/grep.html) and
its relatives matters here: Vectorscan reports every position at which a
pattern can end. A repetition with nothing after it matches several
times over:

``` r

hs_extract("[0-9]+", "code 404")
#> [[1]]
#> [1] "4"   "40"  "404"
```

The word boundaries (`\\b`) in the `ip` and `card` rules leave each of
them one place to end.

## Compile once, scan many times

The calls above compiled `rules` every time.
[`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md)
makes a **database** that you can keep and pass in place of the
patterns. Ask for `"som_leftmost"` (start of match) if you want `from`
and the matched text back, because Vectorscan records only where a match
ends unless told otherwise. Given patterns, as above,
[`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
and
[`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
ask for it themselves.

``` r

db <- hs_compile(rules, flags = "som_leftmost")
db
#> <hs_database: compiled, block mode>
#>   patterns: 3
#>   size: 15152 bytes
hs_extract(db, "retry from 198.51.100.4 failed")
#> [[1]]
#> [1] "198.51.100.4" "failed"
```

Printing a database shows its mode, the number of patterns and its size.
[`hs_save()`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md)
writes it to a file and
[`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
reads it back.

Vectorscan has no backreferences and no lookaround. A pattern it cannot
compile is an error that names the pattern, counting from zero:

``` r

hs_compile(c("failed", "(\\w+) \\1"))
#> Error:
#> ! Vectorscan compile error at expression 1: Back-references are unsupported.
```

## Turn lines into columns

The matching functions report whole matches, not the groups inside them.
For those there is
[`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md),
which returns a data frame with one row per line and one column per
named group, using PCRE2 instead of Vectorscan:

``` r

fmt <- "^\\S+ (?<time>\\S+) \\[(?<level>\\w+)\\] (?<message>.*)$"
hs_capture(fmt, log)
#>       time level                                 message
#> 1 10:15:02  INFO           login ok user=ada ip=10.0.0.7
#> 2 10:15:09  WARN    login failed user=bob ip=203.0.113.9
#> 3 10:16:00 ERROR payment failed card=4242 4242 4242 4242
#> 4     <NA>  <NA>                                    <NA>
```

The line that does not fit the format is a row of `NA`, so nothing is
dropped without your seeing it. A `proto` argument gives the columns
types, as in
[`utils::strcapture()`](https://rdrr.io/r/utils/strcapture.html).

## The low-level interface

The functions above are built on a binding of Vectorscan’s C API, which
is Hyperscan’s, for when you need streams, callbacks or control over ids
and flags. You make a database for one mode, compile into it, and scan
one piece of input. The result has one row per match, with `from` `NA`
for a pattern compiled without `HS_FLAG_SOM_LEFTMOST`:

``` r

db <- hs_database(HS_MODE_BLOCK)
hs_compile(db, c("failed", "card"), ids = c(10L, 20L))
hs_scan(db, log[3])
#>   id from to flags
#> 1 10   NA 42     0
#> 2 20   NA 47     0
```

A callback receives each match instead, and returns `TRUE` to stop the
scan:

``` r

invisible(hs_scan(db, log[3], callback = function(id, from, to, flags, context) {
  cat("rule", id, "ends at byte", to, "\n")
  TRUE
}))
#> rule 10 ends at byte 42
```

A stream-mode database finds matches that are split across chunks, such
as reads from a connection. Close the stream when the input ends:

``` r

db <- hs_database(HS_MODE_STREAM)
hs_compile(db, "login failed")

stream <- hs_stream_open(db)
hs_stream_scan(stream, "2026-09-26 [WARN] login fa")
#> [1] id    from  to    flags
#> <0 rows> (or 0-length row.names)
hs_stream_scan(stream, "iled user=bob")
#>   id from to flags
#> 1  0   NA 30     0
hs_stream_close(stream)
#> [1] id    from  to    flags
#> <0 rows> (or 0-length row.names)
```

The third mode, `HS_MODE_VECTORED`, scans a list of buffers as one input
with
[`hs_scan_vector()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan_vector.md).

## Where next

- [Parsing
  logs](https://pedrobtz.github.io/vectorscan/articles/parsing-logs.html):
  column types, several formats in one call, and limits for untrusted
  input.
- [`vignette("benchmarks", package = "vectorscan")`](https://pedrobtz.github.io/vectorscan/articles/benchmarks.md):
  timings against R’s other regular expression engines, and when not to
  use this package.
- [`?hs_compile`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md)
  and
  [`?hs_flags`](https://pedrobtz.github.io/vectorscan/reference/hs_flags.md):
  literal patterns, rule tables and flags.
- [`?hs_ext`](https://pedrobtz.github.io/vectorscan/reference/hs_ext.md):
  minimum lengths, offsets and approximate matching.
- [`?hs_stream_open`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_open.md)
  and
  [`?hs_scan_vector`](https://pedrobtz.github.io/vectorscan/reference/hs_scan_vector.md):
  streams and vectored input, and the repeated matches they can report.
- [Install and build from
  source](https://pedrobtz.github.io/vectorscan/articles/installation.html):
  build requirements, supported platforms and build options.
- [Reference](https://pedrobtz.github.io/vectorscan/reference/index.html):
  every function, including serialization and Hyperscan pattern files.
