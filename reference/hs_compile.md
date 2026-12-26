# Compile expressions into a database

Patterns can be given as a character vector, optionally named, or as a
data frame of rules with a `pattern` column and optional `id`, `flags`,
`name` and `ext` columns, each read as the argument of the same name
(`ext` a list column of
[`hs_ext()`](https://pedrobtz.github.io/vectorscan/reference/hs_ext.md)
objects or `NULL`s, as
[`hs_read_patterns()`](https://pedrobtz.github.io/vectorscan/reference/hs_read_patterns.md)
writes it). Names label the patterns in the output of
[hs_match()](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
[hs_detect()](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
and friends; a `name` column is character, a factor, or whole numbers
(written out in full).

## Usage

``` r
hs_compile(
  database,
  expressions,
  ids = NULL,
  flags = NULL,
  ext = NULL,
  literal = FALSE
)
```

## Arguments

- database:

  An `hs_database` object, or the expressions themselves to compile into
  a new block-mode database.

- expressions:

  Character vector of regular expressions, or a data frame of rules (see
  Details).

- ids:

  Optional non-negative integer ids, recycled from length 1. Defaults to
  zero-based pattern positions.

- flags:

  Optional flags, recycled from length 1: integers built from the
  `HS_FLAG_*` constants, or strings of flag letters or names read by
  [`hs_flags()`](https://pedrobtz.github.io/vectorscan/reference/hs_flags.md),
  such as `"i"` or `"caseless|dotall"`.

- ext:

  Optional
  [`hs_ext()`](https://pedrobtz.github.io/vectorscan/reference/hs_ext.md)
  object, used for every pattern, or a list of
  [`hs_ext()`](https://pedrobtz.github.io/vectorscan/reference/hs_ext.md)
  objects (`NULL` for none), recycled from length 1.

- literal:

  `TRUE` or `FALSE`. If `TRUE`, the expressions are plain strings to
  find, not regular expressions: `"a.b"` matches only `"a.b"`. Literals
  compile faster and into smaller databases, and only the flags
  `HS_FLAG_CASELESS`, `HS_FLAG_SINGLEMATCH` and `HS_FLAG_SOM_LEFTMOST`
  apply; `ext` cannot be used.

## Value

The compiled `hs_database`, invisibly: `database` itself, or a new
block-mode database in the one-call form `hs_compile(patterns)`.

## Details

Vectorscan reports only a match's id, so patterns that share an id
cannot be told apart in the results. `hs_compile()` allows it, as
Vectorscan does (a single `ids` value is recycled to every pattern), but
the verbs that report which pattern matched refuse such a database (see
[hs_verbs](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)),
and a match's start offset is known only when every pattern with its id
has
[HS_FLAG_SOM_LEFTMOST](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md).

`hs_compile(expressions)`, without a database, compiles into a new
block-mode database and returns it.

## Examples

``` r
if (hs_available()) {
  db <- hs_database()
  hs_compile(db, "foo")
  hs_scan(db, "foo")

  # One call, named patterns
  db <- hs_compile(c(greeting = "hel+o", number = "[0-9]+"))
  hs_match(db, c("hello 42", "nothing"))

  # Flags as letters, and plain strings instead of regular expressions
  db <- hs_compile(c("Error", "a.b"), flags = "i", literal = TRUE)
  hs_detect(db, c("ERROR: x", "a.b", "axb"))
}
#> [1]  TRUE  TRUE FALSE
```
