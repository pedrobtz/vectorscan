# Deserialize a database

The mode is read from the database itself, with the start-of-match
horizon (`HS_MODE_SOM_HORIZON_*`) from the `hs_mode` attribute
[`hs_serialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_serialize.md)
attaches, when it agrees with the database. Pattern ids and flags come
from the attributes too; without them (bytes from another tool, or with
the attributes dropped) `from` is reported as Vectorscan gives it, which
is `0` for patterns compiled without
[HS_FLAG_SOM_LEFTMOST](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md),
and a stream-mode database's mode has no horizon, so it cannot take more
patterns with that flag.

## Usage

``` r
hs_deserialize(bytes)
```

## Arguments

- bytes:

  A raw vector produced by
  [`hs_serialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_serialize.md).

## Value

A compiled `hs_database` object.

## Trusted input only

Load only databases you or a trusted party serialized. Vectorscan checks
a serialized database's header, version, platform and a CRC32C checksum
of its bytes, but not the bytecode itself, so bytes crafted to pass
those checks can make a later scan read or write out of bounds. Damaged
bytes (a truncated file, a flipped byte) are rejected with an error;
deliberately crafted ones are not. Intel Hyperscan documents the same
rule. To take rules from an untrusted source, take the patterns and
compile them with
[`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md)
instead.

## Examples

``` r
if (hs_available()) {
  db <- hs_compile("foo")
  restored <- hs_deserialize(hs_serialize(db))
  hs_detect(restored, c("food", "bar"))
}
#> [1]  TRUE FALSE
```
