# Save a serialized database

Writes the database together with what
[`hs_serialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_serialize.md)
attaches to it: its pattern ids, its pattern flags and its compile mode
(with a stream-mode database's start-of-match horizon), so that
[`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
gives a database that matches, reports start offsets and takes more
patterns as the original does. The expressions and pattern names are not
kept: the loaded database labels its matches by id.

## Usage

``` r
hs_save(database, path)
```

## Arguments

- database:

  A compiled `hs_database`.

- path:

  File path to write. If it cannot be written, the error has class
  `vectorscan_error_file`.

## Value

`path`, the file name given, invisibly. Called for its side effect of
writing the file.

## Details

The file starts with the 8-byte tag `VSCANRDB`, a format version (2),
the pattern count, the mode and the pattern ids and flags, followed by
the bytes
[`hs_serialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_serialize.md)
returns.
[`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
also reads version 1 files, which have no mode.

## Examples

``` r
if (hs_available()) {
  db <- hs_compile("foo")
  path <- tempfile()
  hs_save(db, path)
  hs_detect(hs_load(path), c("food", "bar"))
  unlink(path)
}
```
