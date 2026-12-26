# Create a Vectorscan database handle

Creates an empty database handle. Compile patterns into the handle with
[`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md).

## Usage

``` r
hs_database(mode = HS_MODE_BLOCK, platform = NULL)
```

## Arguments

- mode:

  The compile mode: exactly one of `HS_MODE_BLOCK`, `HS_MODE_STREAM` or
  `HS_MODE_VECTORED`. A stream-mode database whose patterns use
  [HS_FLAG_SOM_LEFTMOST](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
  also needs a start-of-match horizon, one of the
  `HS_MODE_SOM_HORIZON_*` constants OR-ed in with
  [`bitwOr()`](https://rdrr.io/r/base/bitwise.html) (see
  [vectorscan-constants](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)).

- platform:

  Reserved for future platform-specific compile options.

## Value

An `hs_database` object.

## Examples

``` r
db <- hs_database()
db
#> <hs_database: empty, block mode>
#>   patterns: 0
```
