# Invalid UTF-8 in scan input (#35, design D8).
#
# Vectorscan's behaviour is undefined when a pattern compiled with
# HS_FLAG_UTF8 meets invalid UTF-8, so such input is refused before it gets
# there. The check is a C pre-pass (vctrsn_prepare_subjects() in src/utf8.c)
# that also gives each element the bytes a scan reads: "bytes" strings as
# they are, latin1 and other native strings translated to UTF-8. Native
# strings the locale cannot translate are marked "bytes" first, in R
# (untranslatable_as_bytes()).

# How a database's input is checked: "utf8" when a pattern has
# HS_FLAG_UTF8 (hs_compile() also records it for a pattern that turns UTF-8
# on with a leading (*UTF8) or (*UTF), #83), "unknown" when its flags are
# unknown (a database deserialized without them), else "none".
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
  .Call(vctrsn_prepare_subjects, untranslatable_as_bytes(x), check, arg)
}

# Native strings that the session's locale cannot translate to UTF-8 (any
# non-ASCII string in the C locale, say) marked "bytes", so they are scanned
# as their bytes, as "bytes" strings are, and meet the UTF-8 check as bytes.
# Translating them would replace each such byte with a "<xx>" escape and
# scan the escapes (#82). A translation that does not give the same bytes
# back counts as failed too: Windows' C locale strips the high bit instead
# of failing ("caf\xc3\xa9" became "cafC)"). In a UTF-8 locale native
# strings are UTF-8 and nothing is translated.
untranslatable_as_bytes <- function(x) {
  if (isTRUE(l10n_info()[["UTF-8"]])) {
    return(x)
  }
  native <- which(!is.na(x) & Encoding(x) == "unknown")
  if (length(native) == 0L) {
    return(x)
  }
  utf8 <- iconv(x[native], "", "UTF-8")
  back <- iconv(utf8, "UTF-8", "")
  bad <- native[is.na(utf8) | is.na(back) | back != x[native]]
  if (length(bad) > 0L) {
    as_bytes <- x[bad]
    Encoding(as_bytes) <- "bytes"
    x[bad] <- as_bytes
  }
  x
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
