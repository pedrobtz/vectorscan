# vectorscan

`vectorscan` brings fast regular expressions to large text in R:

- **Parse text into a data frame, about 20 times faster than base R.**
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  turns every line of a log (or any text with a format) into a row, one
  column per capture group, and returns the same data frame as
  [`utils::strcapture()`](https://rdrr.io/r/utils/strcapture.html).
- **Match thousands of patterns in one pass** with
  [Vectorscan](https://github.com/VectorCamp/vectorscan), the portable
  fork of Intel Hyperscan: which lines match any rule, which rule, and
  what text.

## Parse a log into a data frame

One regular expression with named groups is the whole parser. Lines that
do not fit the format come back as `NA` rows, so they are easy to find:

``` r

library(vectorscan)

log <- c(
  "2026-09-26 10:15:02.117 [INFO]  api.server:42 - listening on :8080",
  "2026-09-26 10:15:07.901 [WARN]  db.pool:118 - slow query took 1.8s",
  "--- log rotated ---",
  "2026-09-26 10:16:00.004 [ERROR] auth.jwt:77 - token expired for user 12"
)
fmt <- "^(?<time>\\S+ \\S+) \\[(?<level>\\w+)\\]\\s+(?<location>[^ :]+):(?<line>\\d+) - (?<text>.*)$"

hs_capture(fmt, log)
#>                      time level   location line                      text
#> 1 2026-09-26 10:15:02.117  INFO api.server   42        listening on :8080
#> 2 2026-09-26 10:15:07.901  WARN    db.pool  118      slow query took 1.8s
#> 3                    <NA>  <NA>       <NA> <NA>                      <NA>
#> 4 2026-09-26 10:16:00.004 ERROR   auth.jwt   77 token expired for user 12
```

For a real file, `hs_capture(fmt, readLines("app.log"))`. Pass a
`proto`, as for
[`utils::strcapture()`](https://rdrr.io/r/utils/strcapture.html), to get
typed columns:

``` r

proto <- data.frame(time = character(), level = character(), location = character(),
                    line = integer(), text = character())
str(hs_capture(fmt, log, proto)$line)
#>  int [1:4] 42 118 NA 77
```

Log files that mix formats take a named vector of formats. Each line is
parsed by the first format that fits, and a `pattern` column says which:

``` r

mixed <- c(
  "2026-09-26 10:15:02.117 [INFO]  api.server:42 - listening on :8080",
  "GET /index.html 200",
  "2026-09-26 10:16:00.004 [ERROR] auth.jwt:77 - token expired for user 12",
  "POST /login 401"
)
formats <- c(app = fmt, http = "^(?<method>[A-Z]+) (?<path>\\S+) (?<status>\\d{3})$")
hs_capture(formats, mixed)[, c("pattern", "level", "location", "method", "path", "status")]
#>   pattern level   location method        path status
#> 1     app  INFO api.server   <NA>        <NA>   <NA>
#> 2    http  <NA>       <NA>    GET /index.html    200
#> 3     app ERROR   auth.jwt   <NA>        <NA>   <NA>
#> 4    http  <NA>       <NA>   POST      /login    401
```

### How fast

A 1,000,000-line log (72 MB) in the format above, each method timed in a
fresh R session on an Apple M-series laptop (the script is in
[`tools/bench-capture/`](https://github.com/pedrobtz/vectorscan/tree/main/tools/bench-capture)):

|  | [`utils::strcapture()`](https://rdrr.io/r/utils/strcapture.html) | [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md) |  |
|----|----|----|----|
| every line matches | 12.8 s | 0.60 s | **21× faster** |
| 1% of lines match | 6.5 s | 0.24 s | **27× faster** |
| 20 formats, lines in the last one | 4.1 s ¹ | 1.5 s | **2.7× faster** |

¹
[`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
trying the formats one by one, without Vectorscan’s routing.

Both return identical data frames. The regex engine is the same, PCRE2,
with its just-in-time compiler. The speed comes from matching and
filling the columns in C instead of building R objects for every line,
and, with several formats, from Vectorscan deciding in one pass which
formats can match each line. See the [Parsing
logs](https://github.com/pedrobtz/vectorscan/blob/main/vignettes/articles/parsing-logs.Rmd)
article for more, including limits for untrusted input.

The package is self-contained: the Vectorscan source code is vendored
under `src/vendor/vectorscan` and built during package installation. A
system `libhs` can still be used explicitly for development, but the
default install path builds the bundled source.

## Features

- Parse text into typed data frame columns with
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md):
  named groups,
  [`strcapture()`](https://rdrr.io/r/utils/strcapture.html)-style
  prototypes, several formats per call, and match limits for untrusted
  input.
- Scan a whole character vector against many patterns at once with
  [`hs_detect()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_count()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  and
  [`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  with named patterns or rule tables carried through to the results.
- Compile Vectorscan/Hyperscan databases from R with
  [`hs_database()`](https://pedrobtz.github.io/vectorscan/reference/hs_database.md)
  and
  [`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md),
  from regular expressions or plain strings (`literal = TRUE`), or load
  Hyperscan’s `id:/regex/flags` pattern files with
  [`hs_read_patterns()`](https://pedrobtz.github.io/vectorscan/reference/hs_read_patterns.md).
- Scan block, vectored, and streaming data with
  [`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md),
  [`hs_scan_vector()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan_vector.md),
  [`hs_stream_open()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_open.md),
  [`hs_stream_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_scan.md),
  and
  [`hs_stream_close()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_close.md).
- Return R data frames of match events by default.
- Support Python-style callbacks for low-allocation scanning and early
  termination.
- Expose Hyperscan flags and modes as R constants; flags can also be
  written as letters or names, `flags = "i"` or `"caseless|dotall"`
  ([`hs_flags()`](https://pedrobtz.github.io/vectorscan/reference/hs_flags.md)).
- Support extended expression parameters with
  [`hs_ext()`](https://pedrobtz.github.io/vectorscan/reference/hs_ext.md).
- Serialize and deserialize compiled databases with
  [`hs_serialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_serialize.md),
  [`hs_deserialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_deserialize.md),
  [`hs_save()`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md),
  and
  [`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md).

## Installation

`vectorscan` is not on CRAN. Install it from GitHub:

``` r

# install.packages("pak")
pak::pak("pedrobtz/vectorscan")
```

Installing from source builds Vectorscan, which takes several minutes.

### Supported platforms

- x86-64 with SSE4.2 (Linux, macOS, Windows).
- AArch64 (arm64), on Linux and macOS.
- Little-endian 64-bit POWER (`ppc64le`), on Linux.

CI builds and tests x86-64 Linux, x86-64 Windows and arm64 macOS.
AArch64 Linux, `ppc64le` and Intel macOS are not exercised.

On any other architecture, Windows on ARM, 32-bit platforms and
WebAssembly (webR) among them, the install stops at configure with a
message that names the architecture.

### Build requirements

The bundled Vectorscan build needs CMake (3.18.4 or later) and a C and
C++17 compiler supported by R. Boost headers come from the
[BH](https://cran.r-project.org/package=BH) package, which R installs as
a build dependency. A system PCRE2 (10.34 or later) is used when there
is one; otherwise the bundled copy is built.

CMake is only needed at install time — once the package is built, the
runtime machine does not need it.

- Debian / Ubuntu: `sudo apt-get install cmake`
- Fedora / RHEL / Rocky: `sudo dnf install cmake`
- macOS (Homebrew): `brew install cmake`
- Windows: Rtools ships CMake.

### Notes

- Vectorscan’s regex parser is generated by the Ragel state-machine
  compiler. The generated sources are vendored
  (`src/vendor/vectorscan/src/parser/*.rl.cpp`), so Ragel is not needed;
  when it is on `PATH`, the build regenerates them.
- On x86-64 Linux the library is built for several CPU generations and
  picks the best one at run time. On Windows and Intel macOS, where that
  mechanism is not available, it is built once for x86-64-v2, so it
  needs a CPU with SSE4.2 (Intel Nehalem / AMD Bulldozer, 2009, or
  newer).
- The package builds the bundled Vectorscan source into a private static
  `libhs` during installation, using R’s C and C++ compilers. Generated
  build outputs live under `src/vendor/vectorscan-install` while
  compiling and are removed by `cleanup`.

## Matching many patterns

Scan a whole character vector against a set of patterns in one call.
Names label the patterns in the results:

``` r

library(vectorscan)

x <- c("apple pie", "banana split", NA, "cherry tart")
rules <- c(fruit = "apple|banana|cherry", dessert = "pie|split|tart")

hs_detect(rules, x)
#> [1] TRUE TRUE   NA TRUE

hs_count(rules, x, per_pattern = TRUE)
#>      fruit dessert
#> [1,]     1       1
#> [2,]     1       1
#> [3,]    NA      NA
#> [4,]     1       1

hs_match(rules, x)
#>   input id pattern from to  match
#> 1     1  0   fruit    0  5  apple
#> 2     1  1 dessert    6  9    pie
#> 3     2  0   fruit    0  6 banana
#> 4     2  1 dessert    7 12  split
#> 5     4  0   fruit    0  6 cherry
#> 6     4  1 dessert    7 11   tart

hs_extract(rules, x)[[2]]
#> [1] "banana" "split"
```

[`hs_detect()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
[`hs_count()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
[`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
and
[`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
take the patterns (a character vector, possibly named, or a data frame
of rules) or a database compiled once with
[`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md)
and reused:

``` r

db <- hs_compile(rules)
hs_detect(db, c("banana", "kiwi"))
#> [1]  TRUE FALSE
```

Offsets are zero-based byte offsets into the UTF-8 encoding of each
string.

### Low-level interface

The `hs_*` scanning functions map one to one onto the Vectorscan API:
compile a database in a chosen mode, then scan single blocks, vectored
blocks or streams, with the flags and extended parameters Vectorscan
offers.

``` r

db <- hs_database(mode = HS_MODE_BLOCK)
hs_compile(
  db,
  expressions = c("foo", "^foobar$", "BAR"),
  ids = c(0L, 1L, 2L),
  flags = c(
    HS_FLAG_NONE,
    HS_FLAG_NONE,
    bitwOr(HS_FLAG_CASELESS, HS_FLAG_SOM_LEFTMOST)
  )
)

hs_scan(db, "foobar")
#>   id from to flags
#> 1  0   NA  3     0
#> 2  2    3  6     0
#> 3  1   NA  6     0
```

Use a callback to handle matches as they are reported by Vectorscan.
Return `TRUE` from the callback to terminate scanning early.

``` r

hs_scan(
  db,
  "foobar",
  callback = function(id, from, to, flags, context) {
    print(list(id = id, from = from, to = to, source = context$source))
    FALSE
  },
  context = list(source = "example")
)
```

Vectored mode scans adjacent buffers as one logical input:

``` r

db <- hs_database(HS_MODE_VECTORED)
hs_compile(db, "foobar")
hs_scan_vector(db, c("foo", "bar"))
```

Streaming mode keeps scan state across chunks:

``` r

db <- hs_database(HS_MODE_STREAM)
hs_compile(db, "foo.*bar")

stream <- hs_stream_open(db)
hs_stream_scan(stream, "foo")
hs_stream_scan(stream, " and then bar")
hs_stream_close(stream)
```

Compiled databases can be serialized:

``` r

db <- hs_database()
hs_compile(db, "foo")

bytes <- hs_serialize(db)
restored <- hs_deserialize(bytes)
hs_scan(restored, "foo")
```

## Build Configuration

By default, `configure` builds the bundled source in
`src/vendor/vectorscan`. The following environment variables are
available for development and CI:

- `VECTORSCAN_USE_SYSTEM=true`: link against an installed compatible
  `libhs` instead of the bundled source. Configure fails if none is
  found, unless `VECTORSCAN_ALLOW_STUBS=true` is also set.
- `VECTORSCAN_INCLUDE_DIR` and `VECTORSCAN_LIB_DIR`: point to a custom
  system install.
- `VECTORSCAN_BOOST_ROOT`: point CMake at Boost headers instead of the
  BH package.
- `VECTORSCAN_BUILD_JOBS`: set the bundled build parallelism, defaulting
  to `2`.
- `VECTORSCAN_CMAKE_ARGS`: append extra CMake arguments for the bundled
  build.
- `VECTORSCAN_ALLOW_STUBS=true`: build runtime stubs when native
  Vectorscan is unavailable. This is only intended for wrapper
  development.
- `VECTORSCAN_PCRE2`: where the PCRE2 used for capture groups comes
  from. `auto` (the default) uses a system PCRE2
  (`pkg-config libpcre2-8`, `pcre2-config`, or Rtools on Windows) and
  otherwise builds the bundled copy in `src/vendor/pcre2`; `system` and
  `vendored` force one of them; `none` builds without it.

## Vendored Source

The vendored tree is Vectorscan 5.4.14 from:

<https://github.com/VectorCamp/vectorscan/tree/vectorscan/5.4.14>

Only the source and CMake files needed to build `libhs` are included.
Upstream unit tests, command-line tools, examples, benchmarks,
documentation, and Chimera sources are intentionally omitted from the
vendored tree. The pre-generated Ragel parser sources and the CMake
fallback that uses them are local additions; see `src/vendor/README.md`.

Vectorscan is licensed under the BSD 3-Clause license. See
`src/vendor/vectorscan/LICENSE` and `src/vendor/vectorscan/COPYING` for
the upstream license text.

## Development

Useful package checks:

``` sh
air format .
Rscript -e "devtools::document()"
Rscript -e "devtools::test()"
Rscript -e "pkgdown::check_pkgdown()"
Rscript -e "devtools::check()"
```

The native extension uses `.Call` and external pointers to manage
`hs_database_t`, `hs_scratch_t`, and `hs_stream_t` objects. Native calls
check `hs_error_t` values and convert failures to typed R conditions.
