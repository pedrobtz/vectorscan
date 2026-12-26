# File-level definitions the tests share live in helper files: under
# devtools::test(shuffle = TRUE) a definition left in a test file can run
# after the test that uses it.

capture_many <- vectorscan:::capture_many

# What base R reports for the same pattern and input, in capture_many()'s
# shape: an unset group (start 0 in regexec()) is NA.
regexec_groups <- function(pattern, x, ncap) {
  m <- regexec(pattern, x, perl = TRUE)
  lapply(seq_len(ncap), function(g) {
    vapply(
      seq_along(x),
      function(i) {
        if (is.na(x[[i]]) || m[[i]][[1]] == -1L || m[[i]][[g + 1L]] == 0L) {
          return(NA_character_)
        }
        substr(
          x[[i]],
          m[[i]][[g + 1L]],
          m[[i]][[g + 1L]] + attr(m[[i]], "match.length")[[g + 1L]] - 1L
        )
      },
      character(1)
    )
  })
}

rules <- c(
  http = "^(?<method>[A-Z]+) (?<path>\\S+) (?<status>\\d{3})$",
  audit = "^user=(?<user>\\w+) action=(?<action>\\w+)$",
  kv = "^(?<key>\\w+)=(?<value>\\S*)$"
)

# Every rule on every element, in order, with base R alone: nothing of the
# package's (#98). regexpr(perl = TRUE) gives each format's group names and
# whether it matches, and regexec_groups() its groups. The columns follow
# the rules of ?hs_capture (design §3.3), written out again here: a named
# group's column is its name, an unnamed group's is V<k> (k its number),
# made V<k>.1 (.2, ...) when the format names another group V<k> (#79);
# formats share a column by name; groups of one format that share a name
# fill one column from the first that took part (#79). PCRE2's match and
# depth limits are not modelled: regexec() has none, so a limit hit (#85)
# is tested against the formats one at a time instead
# (test-capture-hardening.R).
naive_group_names <- function(pattern) {
  names <- attr(regexpr(pattern, "", perl = TRUE), "capture.names")
  if (is.null(names)) {
    return(character())
  }
  taken <- unique(names[nzchar(names)])
  for (k in which(!nzchar(names))) {
    name <- paste0("V", k)
    suffix <- 0L
    while (name %in% taken) {
      suffix <- suffix + 1L
      name <- paste0("V", k, ".", suffix)
    }
    names[[k]] <- name
    taken <- c(taken, name)
  }
  names
}

naive <- function(rules, x) {
  group_names <- lapply(rules, naive_group_names)
  out <- data.frame(pattern = rep(NA_character_, length(x)))
  for (col in unique(unlist(group_names))) {
    out[[col]] <- NA_character_
  }
  labels <- if (is.null(names(rules))) rules else names(rules)
  labels[labels == ""] <- rules[labels == ""]
  for (r in seq_along(rules)) {
    left <- which(is.na(out$pattern) & !is.na(x))
    hit <- left[regexpr(rules[[r]], x[left], perl = TRUE) != -1L]
    if (!length(hit)) {
      next
    }
    out$pattern[hit] <- labels[[r]]
    names <- group_names[[r]]
    groups <- regexec_groups(rules[[r]], x[hit], length(names))
    for (col in unique(names)) {
      value <- rep(NA_character_, length(hit))
      for (g in which(names == col)) {
        value[is.na(value)] <- groups[[g]][is.na(value)]
      }
      out[[col]][hit] <- value
    }
  }
  out
}

# The label of the first format, in order, that base R's PCRE matches
# (test-review-r.R, #75).
first_format <- function(rules, x) {
  label <- rep(NA_character_, length(x))
  for (r in rev(seq_along(rules))) {
    hit <- regexpr(rules[[r]], x, perl = TRUE) != -1L
    label[hit] <- names(rules)[[r]]
  }
  label
}

log_lines <- c(
  "2026-09-26 10:15:02.117 [INFO] api.server:42 - listening on :8080",
  "2026-09-26 10:15:07.901 [WARN] db.pool:118 - slow query took 1.8s",
  "garbage line without the format",
  NA,
  "2026-09-26 10:16:00.004 [ERROR] auth.jwt:77 - token expired for user 12"
)

fmt <- "^(\\S+ \\S+) \\[(\\w+)\\] ([^ :]+):(\\d+) - (.*)$"

proto <- data.frame(
  timestamp = character(),
  level = character(),
  location = character(),
  line = integer(),
  text = character()
)

skip_without_pcre2 <- function() {
  skip_if(is.null(vectorscan:::pcre2_info()), "built without PCRE2")
}
