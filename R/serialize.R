#' Serialize a database
#'
#' The bytes are exactly what Vectorscan's `hs_serialize_database()`
#' produces, so they can be deserialized by any compatible Vectorscan or
#' Hyperscan build. What Vectorscan does not store is attached as
#' attributes: the pattern ids and flags as `hs_pattern_ids` and
#' `hs_pattern_flags`, which [hs_deserialize()] uses to report `from = NA`
#' for patterns compiled without [HS_FLAG_SOM_LEFTMOST], as the original
#' database does, and the compile mode as `hs_mode`, which keeps a
#' stream-mode database's start-of-match horizon. The expressions and
#' pattern names are not kept.
#'
#' Because of the attributes, [writeBin()] refuses the result: write
#' `as.vector(bytes)`, which drops them, or use [hs_save()], which keeps
#' them.
#'
#' @param database A compiled `hs_database`.
#' @return A raw vector containing the serialized database, with the
#'   attributes `hs_pattern_ids`, `hs_pattern_flags` and `hs_mode`.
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
  attr(bytes, "hs_mode") <- database$mode
  bytes
}

#' Deserialize a database
#'
#' The mode is read from the database itself, with the start-of-match
#' horizon (`HS_MODE_SOM_HORIZON_*`) from the `hs_mode` attribute
#' [hs_serialize()] attaches, when it agrees with the database. Pattern ids
#' and flags come from the attributes too; without them (bytes from another
#' tool, or with the attributes dropped) `from` is reported as Vectorscan
#' gives it, which is `0` for patterns compiled without
#' [HS_FLAG_SOM_LEFTMOST], and a stream-mode database's mode has no
#' horizon, so it cannot take more patterns with that flag.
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
    stop_argument("`bytes` must be a raw vector.")
  }

  compiled <- .Call(
    vctrsn_hs_deserialize,
    bytes
  )

  database <- new_hs_database()
  database$ptr <- compiled$database
  database$scratch <- compiled$scratch
  database$mode <- restored_mode(
    mode_from_info(.Call(vctrsn_hs_info, database$ptr)),
    attr(bytes, "hs_mode", exact = TRUE)
  )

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

# The mode of a deserialized database: `saved` (hs_serialize()'s hs_mode
# attribute, or the mode in an hs_save() file) when it is a mode the
# database can have, which keeps a stream database's SOM horizon (#89);
# else what its information says. Vectorscan takes a horizon only in stream
# mode, and only one.
restored_mode <- function(info_mode, saved) {
  if (is_mode_of(saved, info_mode)) saved else info_mode
}

is_mode_of <- function(saved, info_mode) {
  if (!is.integer(saved) || length(saved) != 1L || is.na(saved)) {
    return(FALSE)
  }
  if (identical(saved, info_mode)) {
    return(TRUE)
  }
  horizons <- c(
    HS_MODE_SOM_HORIZON_LARGE,
    HS_MODE_SOM_HORIZON_MEDIUM,
    HS_MODE_SOM_HORIZON_SMALL
  )
  identical(info_mode, HS_MODE_STREAM) &&
    saved %in% bitwOr(HS_MODE_STREAM, horizons)
}

#' Save a serialized database
#'
#' Writes the database together with what [hs_serialize()] attaches to it:
#' its pattern ids, its pattern flags and its compile mode (with a
#' stream-mode database's start-of-match horizon), so that [hs_load()]
#' gives a database that matches, reports start offsets and takes more
#' patterns as the original does. The expressions and pattern names are not
#' kept: the loaded database labels its matches by id.
#'
#' The file starts with the 8-byte tag `VSCANRDB`, a format version (2),
#' the pattern count, the mode and the pattern ids and flags, followed by
#' the bytes [hs_serialize()] returns. [hs_load()] also reads version 1
#' files, which have no mode.
#'
#' @inheritParams hs_serialize
#' @param path File path to write. If it cannot be written, the error has
#'   class `vectorscan_error_file`.
#' @return `path`, the file name given, invisibly. Called for its side
#'   effect of writing the file.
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
  check_path(path)
  bytes <- hs_serialize(database)
  ids <- attr(bytes, "hs_pattern_ids", exact = TRUE)
  flags <- attr(bytes, "hs_pattern_flags", exact = TRUE)
  mode <- attr(bytes, "hs_mode", exact = TRUE)

  con <- with_file_errors(file(path, "wb"), path, "write")
  on.exit(close(con), add = TRUE)
  writeBin(save_magic, con)
  writeBin(
    c(save_version, length(ids), mode),
    con,
    size = 4L,
    endian = "little"
  )
  writeBin(c(ids, flags), con, size = 4L, endian = "little")
  writeBin(as.vector(bytes), con)
  invisible(path)
}

#' Load a serialized database
#'
#' Reads files written by [hs_save()], and also plain Vectorscan or Hyperscan
#' serialized databases (for which `from` and the mode behave as described
#' in [hs_deserialize()]).
#'
#' The file is trusted input, as for [hs_deserialize()]: see its section
#' "Trusted input only". The `VSCANRDB` header is checked, and its pattern
#' ids and flags are read as written; its mode must be one the database can
#' have.
#'
#' @param path File path to read. A file that cannot be read, or a
#'   `VSCANRDB` file with a damaged header, gives an error of class
#'   `vectorscan_error_file`.
#' @return A compiled `hs_database` object, without expressions or pattern
#'   names: its matches are labeled by id.
#' @export
#' @examples
#' if (hs_available()) {
#'   path <- tempfile()
#'   hs_save(hs_compile(c(greeting = "hel+o", number = "[0-9]+")), path)
#'   db <- hs_load(path)
#'   # The names are not saved: matches are labeled by id.
#'   hs_match(db, "hello 42")
#'   unlink(path)
#' }
hs_load <- function(path) {
  check_path(path)
  if (!file.exists(path) || dir.exists(path)) {
    stop_file(sprintf("Cannot read \"%s\": there is no such file.", path), path)
  }
  bytes <- with_file_errors(
    readBin(path, what = "raw", n = file.size(path)),
    path,
    "read"
  )
  if (length(bytes) < 8L || !identical(bytes[1:8], save_magic)) {
    return(hs_deserialize(bytes))
  }

  truncated <- function() {
    stop_file(
      sprintf("\"%s\" is a truncated vectorscan database file.", path),
      path
    )
  }
  con <- rawConnection(bytes[-(1:8)])
  on.exit(close(con), add = TRUE)
  version <- readBin(con, "integer", n = 1L, size = 4L, endian = "little")
  if (length(version) != 1L) {
    truncated()
  }
  if (!version %in% c(1L, save_version)) {
    stop_file(
      sprintf(
        "\"%s\" is a vectorscan database file of an unsupported version (%d).",
        path,
        version
      ),
      path
    )
  }
  # Version 1: the pattern count. Version 2 (#89): the count and the mode.
  fields <- if (version == 1L) 1L else 2L
  header <- readBin(con, "integer", n = fields, size = 4L, endian = "little")
  if (length(header) != fields) {
    truncated()
  }
  # Check the pattern count against the file size before reading, so a
  # corrupt count cannot ask for a huge allocation.
  n <- header[[1]]
  header_size <- 8 + 4 * (1 + fields + 2 * as.numeric(n))
  if (is.na(n) || n < 0L || header_size > length(bytes)) {
    truncated()
  }
  meta <- readBin(con, "integer", n = 2L * n, size = 4L, endian = "little")
  payload <- bytes[-seq_len(header_size)]

  attr(payload, "hs_pattern_ids") <- meta[seq_len(n)]
  attr(payload, "hs_pattern_flags") <- meta[n + seq_len(n)]
  if (version == 1L) {
    return(hs_deserialize(payload))
  }

  mode <- header[[2]]
  attr(payload, "hs_mode") <- mode
  database <- hs_deserialize(payload)
  if (!identical(database$mode, mode)) {
    stop_file(
      sprintf(
        "\"%s\" is a damaged vectorscan database file: its header's mode (%d) is not one the database can have.",
        path,
        mode
      ),
      path
    )
  }
  database
}

save_magic <- charToRaw("VSCANRDB")
save_version <- 2L

check_path <- function(path) {
  if (!is.character(path) || length(path) != 1L || is.na(path)) {
    stop_argument("`path` must be a single string.")
  }
  invisible(path)
}

# `expr`, which opens `path` to read or write, with its failure as an error
# of class vectorscan_error_file naming the path (#80). The warning that
# says why comes first, and is kept for the message rather than signaled;
# letting the warning unwind would leave the connection R is opening behind.
with_file_errors <- function(expr, path, what) {
  reason <- NULL
  withCallingHandlers(
    tryCatch(
      expr,
      error = function(e) {
        stop_file(
          sprintf(
            "Cannot %s \"%s\": %s",
            what,
            path,
            reason %||% conditionMessage(e)
          ),
          path
        )
      }
    ),
    warning = function(w) {
      reason <<- conditionMessage(w)
      invokeRestart("muffleWarning")
    }
  )
}
