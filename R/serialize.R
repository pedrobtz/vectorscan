#' Serialize a database
#'
#' The bytes are exactly what Vectorscan's `hs_serialize_database()`
#' produces, so they can be deserialized by any compatible Vectorscan or
#' Hyperscan build. The pattern ids and flags, which Vectorscan does not
#' store, are attached as the attributes `hs_pattern_ids` and
#' `hs_pattern_flags`; [hs_deserialize()] uses them to report `from = NA` for
#' patterns compiled without [HS_FLAG_SOM_LEFTMOST], as the original database
#' does.
#'
#' @param database A compiled `hs_database`.
#' @return A raw vector containing the serialized database.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_database()
#'   hs_compile(db, "foo")
#'   bytes <- hs_serialize(db)
#'   restored <- hs_deserialize(bytes)
#'   hs_scan(restored, "foo")
#' }
hs_serialize <- function(database) {
  check_database(database, compiled = TRUE)
  bytes <- .Call(vctrsn_hs_serialize, database$ptr)
  attr(bytes, "hs_pattern_ids") <- database$pattern_ids
  attr(bytes, "hs_pattern_flags") <- database$pattern_flags
  bytes
}

#' Deserialize a database
#'
#' The mode is read from the database itself. Pattern ids and flags come from
#' the attributes [hs_serialize()] attaches; without them (bytes from another
#' tool, or with the attributes dropped) `from` is reported as Vectorscan
#' gives it, which is `0` for patterns compiled without
#' [HS_FLAG_SOM_LEFTMOST].
#'
#' @section Trusted input only:
#' Load only databases you or a trusted party serialized. Vectorscan checks
#' a serialized database's header, version, platform and a CRC32C checksum
#' of its bytes, but not the bytecode itself, so bytes crafted to pass those
#' checks can make a later scan read or write out of bounds. Damaged bytes
#' (a truncated file, a flipped byte) are rejected with an error; deliberately
#' crafted ones are not. Intel Hyperscan documents the same rule. To take
#' rules from an untrusted source, take the patterns and compile them with
#' [hs_compile()] instead.
#'
#' @param bytes A raw vector produced by `hs_serialize()`.
#' @return A compiled `hs_database` object.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_compile("foo")
#'   restored <- hs_deserialize(hs_serialize(db))
#'   hs_detect(restored, c("food", "bar"))
#' }
hs_deserialize <- function(bytes) {
  if (!is.raw(bytes)) {
    stop_vectorscan("`bytes` must be a raw vector.")
  }

  compiled <- .Call(
    vctrsn_hs_deserialize,
    bytes
  )

  database <- new_hs_database()
  database$ptr <- compiled$database
  database$scratch <- compiled$scratch
  database$mode <- mode_from_info(.Call(vctrsn_hs_info, database$ptr))

  ids <- attr(bytes, "hs_pattern_ids", exact = TRUE)
  flags <- attr(bytes, "hs_pattern_flags", exact = TRUE)
  if (is.integer(ids) && is.integer(flags) && length(ids) == length(flags)) {
    database$pattern_ids <- ids
    database$pattern_flags <- flags
  }

  database
}

# hs_database_info() reports e.g. "Version: 5.4.14 Features: AVX2 Mode: STREAM".
# Read without a regular expression: R's regex engine only warns when it
# runs out of memory, and a missed match must not become a mode of NA (#59).
mode_from_info <- function(info) {
  words <- if (length(info) == 1L) strsplit(info, " ", fixed = TRUE)[[1L]]
  at <- match("Mode:", words)
  mode <- if (is.na(at)) NA_character_ else words[at + 1L]
  out <- c(
    BLOCK = HS_MODE_BLOCK,
    STREAM = HS_MODE_STREAM,
    VECTORED = HS_MODE_VECTORED
  )[mode]
  if (length(out) != 1L || is.na(out)) {
    stop_vectorscan(sprintf(
      "Vectorscan's database information names no known mode: \"%s\".",
      paste(info, collapse = " ")
    ))
  }
  unname(out)
}

#' Save a serialized database
#'
#' Writes the database together with its pattern ids and flags, so that
#' [hs_load()] restores it exactly. The file starts with the 8-byte tag
#' `VSCANRDB`, a format version and the pattern metadata, followed by the
#' bytes [hs_serialize()] returns.
#'
#' @inheritParams hs_serialize
#' @param path File path to write.
#' @return `path`, invisibly.
#' @export
#' @examples
#' if (hs_available()) {
#'   db <- hs_compile("foo")
#'   path <- tempfile()
#'   hs_save(db, path)
#'   hs_detect(hs_load(path), c("food", "bar"))
#'   unlink(path)
#' }
hs_save <- function(database, path) {
  bytes <- hs_serialize(database)
  ids <- attr(bytes, "hs_pattern_ids", exact = TRUE)
  flags <- attr(bytes, "hs_pattern_flags", exact = TRUE)

  con <- file(path, "wb")
  on.exit(close(con), add = TRUE)
  writeBin(save_magic, con)
  writeBin(c(save_version, length(ids)), con, size = 4L, endian = "little")
  writeBin(c(ids, flags), con, size = 4L, endian = "little")
  writeBin(as.vector(bytes), con)
  invisible(path)
}

#' Load a serialized database
#'
#' Reads files written by [hs_save()], and also plain Vectorscan or Hyperscan
#' serialized databases (for which `from` behaves as described in
#' [hs_deserialize()]).
#'
#' The file is trusted input, as for [hs_deserialize()]: see its section
#' "Trusted input only". The `VSCANRDB` header is checked, and its pattern
#' ids and flags are read as written.
#'
#' @param path File path to read.
#' @return A compiled `hs_database` object.
#' @export
#' @examples
#' if (hs_available()) {
#'   path <- tempfile()
#'   hs_save(hs_compile(c(greeting = "hel+o")), path)
#'   db <- hs_load(path)
#'   hs_match(db, "hello")
#'   unlink(path)
#' }
hs_load <- function(path) {
  bytes <- readBin(path, what = "raw", n = file.info(path)$size)
  if (length(bytes) < 8L || !identical(bytes[1:8], save_magic)) {
    return(hs_deserialize(bytes))
  }

  con <- rawConnection(bytes[-(1:8)])
  on.exit(close(con), add = TRUE)
  header <- readBin(con, "integer", n = 2L, size = 4L, endian = "little")
  if (length(header) != 2L) {
    stop_vectorscan("`path` is a truncated vectorscan database file.")
  }
  if (!identical(header[[1]], save_version)) {
    stop_vectorscan(sprintf(
      "`path` is a vectorscan database file of an unsupported version (%d).",
      header[[1]]
    ))
  }
  # Check the pattern count against the file size before reading, so a
  # corrupt count cannot ask for a huge allocation.
  n <- header[[2]]
  header_size <- 8 + 4 * (2 + 2 * as.numeric(n))
  if (is.na(n) || n < 0L || header_size > length(bytes)) {
    stop_vectorscan("`path` is a truncated vectorscan database file.")
  }
  meta <- readBin(con, "integer", n = 2L * n, size = 4L, endian = "little")
  payload <- bytes[-seq_len(header_size)]

  attr(payload, "hs_pattern_ids") <- meta[seq_len(n)]
  attr(payload, "hs_pattern_flags") <- meta[n + seq_len(n)]
  hs_deserialize(payload)
}

save_magic <- charToRaw("VSCANRDB")
save_version <- 1L
