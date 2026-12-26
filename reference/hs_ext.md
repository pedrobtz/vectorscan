# Create extended expression parameters

`hs_ext()` creates extended compile parameters for one expression. Each
is a non-negative whole number, at most 2^53, or `NULL` to leave it
unset.

## Usage

``` r
hs_ext(
  min_offset = NULL,
  max_offset = NULL,
  min_length = NULL,
  edit_distance = NULL,
  hamming_distance = NULL
)
```

## Arguments

- min_offset, max_offset:

  Optional bounds on the end offset of a match: it must end at least
  `min_offset` and at most `max_offset` bytes into the data.

- min_length:

  Optional minimum length of a match in bytes, from its start to its
  end.

- edit_distance, hamming_distance:

  Optional distances: a match may be within this many edits (insertions,
  deletions, substitutions) or substitutions of the expression.

## Value

An object of class `hs_ext`, for
[`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md)'s
`ext` argument or a rules data frame's `ext` column.

## Examples

``` r
hs_ext(min_length = 3)
#> $flags
#> [1] 4
#> 
#> $min_offset
#> [1] 0
#> 
#> $max_offset
#> [1] 0
#> 
#> $min_length
#> [1] 3
#> 
#> $edit_distance
#> [1] 0
#> 
#> $hamming_distance
#> [1] 0
#> 
#> attr(,"class")
#> [1] "hs_ext"
```
