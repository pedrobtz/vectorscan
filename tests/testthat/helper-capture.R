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

# Every rule on every element, in order, without Vectorscan.
naive <- function(rules, x) {
  columns <- unique(unlist(lapply(rules, function(p) {
    vectorscan:::capture_column_names(
      vectorscan:::pcre2_compile_pattern(p)$names
    )
  })))
  out <- data.frame(pattern = rep(NA_character_, length(x)))
  for (col in columns) {
    out[[col]] <- NA_character_
  }
  labels <- if (is.null(names(rules))) rules else names(rules)
  labels[labels == ""] <- rules[labels == ""]
  for (r in seq_along(rules)) {
    left <- which(is.na(out$pattern) & !is.na(x))
    if (!length(left)) {
      next
    }
    got <- vectorscan:::capture_many(rules[[r]], x[left])
    hit <- which(got$matched %in% TRUE)
    names <- vectorscan:::capture_column_names(names(got$groups))
    out$pattern[left[hit]] <- labels[[r]]
    for (g in seq_along(got$groups)) {
      out[[names[[g]]]][left[hit]] <- got$groups[[g]][hit]
    }
  }
  out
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
