# Serialize a database

The bytes are exactly what Vectorscan's `hs_serialize_database()`
produces, so they can be deserialized by any compatible Vectorscan or
Hyperscan build. What Vectorscan does not store is attached as
attributes: the pattern ids and flags as `hs_pattern_ids` and
`hs_pattern_flags`, which
[`hs_deserialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_deserialize.md)
uses to report `from = NA` for patterns compiled without
[HS_FLAG_SOM_LEFTMOST](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md),
as the original database does, and the compile mode as `hs_mode`, which
keeps a stream-mode database's start-of-match horizon. The expressions
and pattern names are not kept.

## Usage

``` r
hs_serialize(database)
```

## Arguments

- database:

  A compiled `hs_database`.

## Value

A raw vector containing the serialized database, with the attributes
`hs_pattern_ids`, `hs_pattern_flags` and `hs_mode`.

## Details

Because of the attributes,
[`writeBin()`](https://rdrr.io/r/base/readBin.html) refuses the result:
write `as.vector(bytes)`, which drops them, or use
[`hs_save()`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md),
which keeps them.

## Examples

``` r
if (hs_available()) {
  db <- hs_database()
  hs_compile(db, "foo")
  bytes <- hs_serialize(db)
  restored <- hs_deserialize(bytes)
  hs_scan(restored, "foo")
}
#>   id from to flags
#> 1  0   NA  3     0
```
