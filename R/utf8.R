# Invalid UTF-8 in scan input (#35, design D8).
#
# Vectorscan's behaviour is undefined when a pattern compiled with
# HS_FLAG_UTF8 meets invalid UTF-8, so such input is refused before it gets
# there. The check is a C pre-pass (vctrsn_prepare_subjects() in src/utf8.c)
# that also gives each element the bytes a scan reads: "bytes" strings as
# they are, latin1 and other native strings translated to UTF-8.

# How a database's input is checked: "utf8" when a pattern has
# HS_FLAG_UTF8, "unknown" when its flags are unknown (a database
# deserialized without them), else "none".
utf8_check <- function(database) {
  flags <- database$pattern_flags
  if (length(flags) == 0L) {
    return("unknown")
  }
  if (any(bitwAnd(flags, HS_FLAG_UTF8) != 0L)) "utf8" else "none"
}

# `x` as the strings a scan reads (see vctrsn_prepare_subjects()), refusing
# invalid UTF-8 unless `check` is "none".
scan_subjects <- function(x, check, arg = "x") {
  .Call(vctrsn_prepare_subjects, x, check, arg)
}

# Raised from C (vctrsn_prepare_subjects()), before anything is scanned.
stop_invalid_utf8 <- function(index, byte, arg, check) {
  if (all(index <= .Machine$integer.max)) {
    index <- as.integer(index)
  }
  byte <- as.integer(byte)
  why <- switch(
    check,
    utf8 = "a pattern is compiled with HS_FLAG_UTF8",
    unknown = paste(
      "the database's pattern flags are unknown (it was deserialized",
      "without them), so it is scanned as UTF-8"
    ),
    capture = "hs_capture() matches as UTF-8"
  )
  what <- if (length(index) == 1L) {
    sprintf(
      "Element %s of `%s` is not valid UTF-8 (byte %d)",
      sprintf("%.0f", index),
      arg,
      byte
    )
  } else {
    sprintf(
      "%d elements of `%s` are not valid UTF-8 (the first, element %s, at byte %d)",
      length(index),
      arg,
      sprintf("%.0f", index[[1L]]),
      byte
    )
  }
  x <- sub("\\[\\[.*$", "", arg)
  fixes <- c(
    sprintf("make them NA: %s[!validUTF8(%s)] <- NA", x, x),
    sprintf(
      "or repair them, each bad byte becoming \"<xx>\": %s <- iconv(%s, \"UTF-8\", \"UTF-8\", sub = \"byte\")",
      x,
      x
    ),
    if (!identical(check, "capture")) {
      "or match bytes: compile the patterns without HS_FLAG_UTF8"
    }
  )
  stop_vectorscan(
    paste0(
      what,
      ", and ",
      why,
      ". Nothing was scanned. To go on:\n",
      paste0("* ", fixes, collapse = "\n")
    ),
    class = "vectorscan_error_invalid_utf8",
    index = index,
    byte = byte
  )
}
