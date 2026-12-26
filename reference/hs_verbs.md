# Vectorized matching over a character vector

These functions scan every element of a character vector against a set
of patterns in one call, in C, reusing one scratch space. They are the
R-shaped layer over
[`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md):

## Usage

``` r
hs_detect(patterns, x, per_pattern = FALSE)

hs_count(patterns, x, per_pattern = FALSE)

hs_match(patterns, x, som = TRUE)

hs_extract(patterns, x, som = TRUE)
```

## Arguments

- patterns:

  A compiled block-mode `hs_database`, or patterns to compile (see
  Details).

- x:

  A character vector to scan, of at most `.Machine$integer.max`
  elements.

- per_pattern:

  `TRUE` or `FALSE`. For `hs_detect()` and `hs_count()`: return a matrix
  with one column per pattern instead of one value per element.

- som:

  `TRUE` or `FALSE`. For `hs_match()` and `hs_extract()` when `patterns`
  are compiled on the fly: request start-of-match offsets.

## Value

- `hs_detect()`: a logical vector the length of `x`, or with
  `per_pattern = TRUE` a logical matrix with a column per pattern.

- `hs_count()`: an integer vector, or an integer matrix.

- `hs_match()`: a data frame with columns `input` (index into `x`),
  `id`, `pattern` (the pattern's name, or the expression if it has
  none), `from`, `to` and `match`. A `match` that is valid UTF-8 is
  marked `"UTF-8"`; one that is not (a match that ends inside a
  character, without
  [HS_FLAG_UTF8](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md))
  is marked `"bytes"`.

- `hs_extract()`: a list the length of `x` of character vectors, marked
  as `hs_match()`'s `match` is.

## Details

- `hs_detect()` – does any pattern match each element? Like
  [`grepl()`](https://rdrr.io/r/base/grep.html) for many patterns at
  once.

- `hs_count()` – how many matches in each element.

- `hs_match()` – every match, as a data frame with the element, the
  pattern, the byte offsets and the matched text.

- `hs_extract()` – the matched text for each element, as a list.

`patterns` is either a compiled block-mode
[`hs_database()`](https://pedrobtz.github.io/vectorscan/reference/hs_database.md)
or the patterns themselves, in any form
[`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md)
accepts (a character vector, possibly named, or a rules data frame).
Given patterns, `hs_match()` and `hs_extract()` compile them with
[HS_FLAG_SOM_LEFTMOST](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
so that start offsets, and hence the matched text, are known; pass
`som = FALSE` to skip that. Vectorscan cannot combine that flag with
[HS_FLAG_SINGLEMATCH](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md),
[HS_FLAG_PREFILTER](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md),
[HS_FLAG_QUIET](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
or
[HS_FLAG_COMBINATION](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md),
nor give it to the sub-expressions of a combination, so those patterns
are compiled without it. Given a database, start offsets exist only for
patterns compiled with that flag. `from` and `match` are `NA` for the
others.

Vectorscan reports only the id of the pattern that matched, so
`hs_match()`, `hs_extract()` and `per_pattern = TRUE` need each pattern
to have its own id: given patterns or a database in which two patterns
share an id, they fail with an error of class
`vectorscan_error_duplicate_ids`. `per_pattern = TRUE` also needs the
database's pattern ids, which a database deserialized without them lacks
(`vectorscan_error_unknown_ids`).

Offsets are zero-based byte offsets into the UTF-8 encoding of each
element: `from` is where the match starts and `to` where it ends, so the
match is bytes `from + 1` to `to`. Vectorscan reports every position at
which a pattern matches, so `a+` matches three times in `"aaa"` (ending
at 1, 2 and 3); use
[HS_FLAG_SINGLEMATCH](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
to report each pattern once per element.

`NA` elements give `NA` results.

## Encodings and invalid UTF-8

Each element is scanned as the bytes of its UTF-8 form: latin1 and other
native strings are translated first, and strings marked `"bytes"` are
scanned as their bytes, untranslated. A native string that the session's
locale cannot translate (any non-ASCII string in the C locale, for
example, such as a line
[`readLines()`](https://rdrr.io/r/base/readLines.html) read from a UTF-8
file there) is scanned as its bytes too, as if it were marked `"bytes"`.
When a pattern is compiled with
[HS_FLAG_UTF8](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
or starts with `(*UTF8)` or `(*UTF)` (or a database's flags are unknown,
as after
[`hs_deserialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_deserialize.md)
of bytes without their attributes), every element must be valid UTF-8,
as [`validUTF8()`](https://rdrr.io/r/base/validUTF8.html) has it:
Vectorscan's results on invalid UTF-8 are undefined. Otherwise the call
fails, before anything is scanned, with an error of class
`vectorscan_error_invalid_utf8` whose `index` field lists the invalid
elements (see
[vectorscan-errors](https://pedrobtz.github.io/vectorscan/reference/vectorscan-errors.md)).
To scan the rest, make them `NA` (`x[!validUTF8(x)] <- NA`), or repair
them (`iconv(x, "UTF-8", "UTF-8", sub = "byte")`), or compile without
[HS_FLAG_UTF8](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
to match bytes.

## Examples

``` r
if (hs_available()) {
  x <- c("apple pie", "banana split", NA, "cherry")
  rules <- c(fruit = "apple|banana", dessert = "pie|split")

  hs_detect(rules, x)
  hs_count(rules, x, per_pattern = TRUE)
  hs_match(rules, x)
  hs_extract(rules, x)

  # Compile once, scan many times
  db <- hs_compile(rules)
  hs_detect(db, x)
}
#> [1]  TRUE  TRUE    NA FALSE
```
