#!/usr/bin/env Rscript
#
# Exercise the C layer under a sanitizer, using nothing but base R.
#
# The sanitizer jobs care about the compiled code: memory errors, undefined
# behaviour, and leaks on the unwind path. They do not care about testthat's
# assertions, and depending on testthat would make the ASan containers build
# it and its dependencies from source under a sanitizer. So this script has
# no dependencies at all.
#
# It spends most of its effort on error paths. An R error is a longjmp out of
# the C layer: a failed compile raises after Vectorscan has allocated a
# compile error, and an error in a scan callback is caught under R_ToplevelExec() and
# re-raised once the scan has returned. Anything those paths fail to free is
# what a leak checker is best placed to catch.
#
# It also runs the heavy paths the ASan legs would otherwise miss (#97):
# PCRE2's interpreter over thousands of elements, the JIT-stack retry, rule
# sets, every verb and the stream stop and close sequences. Those compare
# their results with base R or with the input itself, so the script fails
# on a wrong result as well as on a sanitizer report.
#
# Usage:  Rscript tools/sanitizer-exercise.R

library(vectorscan)

if (!hs_available()) {
  stop("vectorscan was built without Vectorscan; nothing to exercise.")
}

failures <- 0L
checked <- 0L

check <- function(label, expr) {
  checked <<- checked + 1L
  ok <- tryCatch(isTRUE(expr), error = function(e) {
    message("  ERROR in ", label, ": ", conditionMessage(e))
    FALSE
  })
  if (!ok) {
    failures <<- failures + 1L
    message("  FAILED: ", label)
  }
  invisible(ok)
}

# An R error is expected on these paths; a crash is not, and the sanitizer
# reports memory problems independently of what this returns.
raises <- function(expr) {
  tryCatch(
    {
      force(expr)
      FALSE
    },
    error = function(e) TRUE
  )
}

# The same, for an error of the given class only.
raises_class <- function(expr, class) {
  tryCatch(
    {
      force(expr)
      FALSE
    },
    error = function(e) inherits(e, class)
  )
}

cat("-- compile, including every error path ---------------------------\n")

good <- list(
  "foo",
  c("foo", "bar", "baz"),
  "^foobar$",
  "a.*b",
  "[a-z]+[0-9]{2,4}",
  "(foo|bar)+baz",
  paste0("w", 1:200),
  "\\bword\\b",
  "café"
)
for (expr in good) {
  db <- hs_database()
  hs_compile(db, expr)
  check(paste("compile", expr[[1]]), hs_database_size(db) > 0)
}

bad <- c("(", "[a-", "a{2,1}", "(?<name", "\\", "a**")
for (expr in bad) {
  db <- hs_database()
  check(paste("compile error", expr), raises(hs_compile(db, expr)))
  # a database whose compile failed must still be collectable
}
db <- hs_database()
check("error in second of many", raises(hs_compile(db, c("ok", "(", "fine"))))

cat("-- block scans ---------------------------------------------------\n")

db <- hs_database()
hs_compile(
  db,
  c("foo", "bar", "o+", "^f"),
  flags = c(HS_FLAG_NONE, HS_FLAG_SOM_LEFTMOST, HS_FLAG_NONE, HS_FLAG_CASELESS)
)
inputs <- list(
  "",
  "foobar",
  "FOOBAR",
  strrep("foo", 10000),
  charToRaw("foobar"),
  as.raw(0:255),
  "日本語 foo"
)
for (x in inputs) {
  check("scan returns a data frame", is.data.frame(hs_scan(db, x)))
}

cat("-- callbacks, including errors and early termination -------------\n")

check("callback counts", {
  n <- hs_scan(db, "foobar", callback = function(id, from, to, flags, ctx) {
    FALSE
  })
  n > 0
})
check("callback terminates", {
  hs_scan(db, "foobar", callback = function(...) TRUE) == 1L
})
for (i in 1:50) {
  check(
    "callback error",
    raises(hs_scan(
      db,
      strrep("foobar", 100),
      callback = function(...) stop("boom")
    ))
  )
  check("scan after callback error", is.data.frame(hs_scan(db, "foobar")))
}
# Only a single TRUE stops the scan (#84): any other value continues.
for (value in list(list(1, 2), 1, "TRUE", c(TRUE, FALSE), NA, NULL)) {
  check(
    "a callback value other than TRUE continues",
    identical(
      hs_scan(db, "foobar", callback = function(...) value),
      nrow(hs_scan(db, "foobar"))
    )
  )
}
# The context is passed as a value, never evaluated (#77).
for (context in list(quote(no_such_object), quote(stop("evaluated")), y ~ x)) {
  check("callback context as a value", {
    seen <- NULL
    hs_scan(
      db,
      "foo",
      function(id, from, to, flags, ctx) {
        seen <<- ctx
        FALSE
      },
      context
    )
    identical(seen, context)
  })
}
# Warnings are re-signalled after the scan (#103); an interrupt or a
# restart that leaves the callback is re-signalled as an interrupt (#80).
check("callback warnings reach the caller", {
  n <- 0L
  withCallingHandlers(
    hs_scan(db, "foobar", callback = function(...) {
      warning("w")
      FALSE
    }),
    warning = function(w) {
      n <<- n + 1L
      invokeRestart("muffleWarning")
    }
  )
  identical(n, nrow(hs_scan(db, "foobar")))
})
for (i in 1:20) {
  check(
    "callback left by a restart",
    inherits(
      tryCatch(
        hs_scan(db, strrep("foobar", 50), callback = function(...) {
          invokeRestart("abort")
        }),
        interrupt = function(c) c
      ),
      "vectorscan_interrupt"
    )
  )
  check("scan after a restart", is.data.frame(hs_scan(db, "foobar")))
}
check(
  "verb from a callback on the same database",
  raises_class(
    hs_scan(db, "foo", callback = function(...) {
      hs_detect(db, "foo")
      FALSE
    }),
    "vectorscan_error_scratch_in_use"
  )
)
check("callback context", {
  seen <- NULL
  hs_scan(
    db,
    "foo",
    callback = function(id, from, to, flags, ctx) {
      seen <<- ctx$tag
      FALSE
    },
    context = list(tag = "x")
  )
  identical(seen, "x")
})

cat("-- vectored and streaming ----------------------------------------\n")

vdb <- hs_database(HS_MODE_VECTORED)
hs_compile(vdb, c("foobar", "o+b"))
check("vectored", is.data.frame(hs_scan_vector(vdb, c("foo", "bar"))))
check(
  "vectored empty blocks",
  is.data.frame(hs_scan_vector(vdb, c("", "", "x")))
)
check(
  "vectored callback error",
  raises(hs_scan_vector(
    vdb,
    c("foo", "bar"),
    callback = function(...) stop("boom")
  ))
)
# Zero blocks are empty input (#91), as a block scan of raw() is.
local({
  pats <- c("x*", "o+b")
  flags <- c(HS_FLAG_ALLOWEMPTY, HS_FLAG_NONE)
  bdb <- hs_compile(hs_database(), pats, flags = flags)
  zdb <- hs_compile(hs_database(HS_MODE_VECTORED), pats, flags = flags)
  want <- hs_scan(bdb, raw())
  check("vectored zero blocks", identical(hs_scan_vector(zdb, list()), want))
  check(
    "vectored zero blocks, callback",
    identical(
      hs_scan_vector(zdb, character(), callback = function(...) FALSE),
      nrow(want)
    )
  )
  # Empty raw inputs reach Vectorscan from a static buffer, not R's pointer
  # for empty vectors, which its prefetch arithmetic wraps around (#124):
  # UBSan reports that here, on the block scan above and on these.
  check(
    "block scan of an empty string",
    identical(hs_scan(bdb, ""), want)
  )
  check(
    "vectored empty raw blocks",
    identical(hs_scan_vector(zdb, list(raw(), raw())), want)
  )
  sdb <- hs_compile(hs_database(HS_MODE_STREAM), pats, flags = flags)
  st <- hs_stream_open(sdb)
  check("stream empty chunk", is.data.frame(hs_stream_scan(st, raw())))
  check("stream close after an empty chunk", is.data.frame(hs_stream_close(st)))
})

# SOM in stream mode needs a SOM horizon mode, which the package does not
# expose, so this is a compile error -- the path that once read Vectorscan's
# message after freeing it.
check(
  "stream SOM compile error",
  raises(hs_compile(
    hs_database(HS_MODE_STREAM),
    "foo.*bar",
    flags = HS_FLAG_SOM_LEFTMOST
  ))
)

# A 1,000-byte chunk of "x" under "foo.*bar" ends the LBR engine's
# vermicelliExec() inside a run of its character: without patch 0005
# (VectorCamp/vectorscan#451, still open as of 5.4.14) ASan reports a
# heap-buffer-overflow reading past the chunk's end.
sdb <- hs_database(HS_MODE_STREAM)
hs_compile(sdb, c("foo.*bar", "baz"))
for (i in 1:20) {
  s <- hs_stream_open(sdb)
  hs_stream_scan(s, "foo and ")
  hs_stream_scan(s, strrep("x", 1000))
  check("stream match across chunks", nrow(hs_stream_scan(s, " then bar")) >= 1)
  check(
    "stream callback error",
    raises(hs_stream_scan(
      s,
      "baz",
      callback = function(...) stop("boom")
    ))
  )
  hs_stream_close(s)
  check("closed stream rejects scans", raises(hs_stream_scan(s, "foo")))
}
# Streams that are never closed are reclaimed by their finalizers.
for (i in 1:20) {
  s <- hs_stream_open(sdb)
  hs_stream_scan(s, "foo")
}
rm(s)
invisible(gc())

# A stream a callback stopped (#73): stop, error or interrupt, then scan,
# then close; a close that fails leaves the stream open (#76).
edb <- hs_database(HS_MODE_STREAM)
hs_compile(edb, c("foo", "bar$"))
stoppers <- list(
  true = function(...) TRUE,
  error = function(...) stop("boom"),
  restart = function(...) invokeRestart("abort")
)
for (i in 1:10) {
  for (name in names(stoppers)) {
    s <- hs_stream_open(edb)
    tryCatch(
      hs_stream_scan(s, "foo bar", callback = stoppers[[name]]),
      error = function(e) NULL,
      interrupt = function(c) NULL
    )
    check(
      paste("stopped stream refuses a scan:", name),
      raises_class(hs_stream_scan(s, "foo"), "vectorscan_error_scan_terminated")
    )
    check(
      paste("stopped stream closes with no matches:", name),
      identical(nrow(hs_stream_close(s)), 0L)
    )
  }
  s1 <- hs_stream_open(edb)
  s2 <- hs_stream_open(edb)
  hs_stream_scan(s2, "xx bar")
  refused <- FALSE
  hs_stream_scan(s1, "foo", callback = function(...) {
    refused <<- raises_class(
      hs_stream_close(s2),
      "vectorscan_error_scratch_in_use"
    )
    FALSE
  })
  check("close from a callback refused (#76)", refused)
  check(
    "close after a refused close returns the pending match (#76)",
    identical(hs_stream_close(s2)$to, 6)
  )
  hs_stream_close(s1)
  # A stream restored by readRDS() prints as invalid (#106).
  path <- tempfile(fileext = ".rds")
  saveRDS(hs_stream_open(edb), path)
  check(
    "restored stream prints as invalid",
    any(grepl("invalid", utils::capture.output(print(readRDS(path)))))
  )
  unlink(path)
}
invisible(gc())

cat("-- vectorized verbs ----------------------------------------------\n")

# vctrsn_hs_scan_many(): one scan per element, NA elements skipped, match
# buffers grown with realloc() and freed on every exit path.
words <- c("foo", "bar", NA, "", strrep("foobar ", 2000), "caf\u00e9 foo")
rules <- c(a = "foo", b = "o+b", c = "\\w+")
check("detect", identical(length(hs_detect(rules, words)), length(words)))
check(
  "detect per pattern",
  is.matrix(hs_detect(rules, words, per_pattern = TRUE))
)
check("count", is.integer(hs_count(rules, words)))
check("match", is.data.frame(hs_match(rules, words)))
check("extract", is.list(hs_extract(rules, words)))
check("many elements", sum(hs_detect("foo", rep(words, 500)), na.rm = TRUE) > 0)
check("no elements", identical(hs_detect("foo", character()), logical()))
check("verbs on a stream db", raises(hs_detect(sdb, "foo")))

# Every verb against base R, on literal patterns that cannot overlap
# themselves, so that Vectorscan's every-end-offset matches are gregexpr()'s.
local({
  set.seed(97)
  lits <- c(a = "foo", b = "bar", c = "qux")
  x <- vapply(
    1:300,
    function(i) {
      paste(
        sample(c("foo", "bar", "qux", "x", " ", "fo"), 8, TRUE),
        collapse = ""
      )
    },
    ""
  )
  x[c(5, 50)] <- NA
  per <- vapply(lits, function(p) grepl(p, x, fixed = TRUE), logical(length(x)))
  per[is.na(x), ] <- NA
  counts <- vapply(
    lits,
    function(p) {
      vapply(
        gregexpr(p, x, fixed = TRUE),
        function(m) sum(m > 0L),
        integer(1)
      )
    },
    integer(length(x))
  )
  counts[is.na(x), ] <- NA
  det <- hs_detect(lits, x, per_pattern = TRUE)
  check("hs_detect against grepl()", identical(unname(det), unname(per)))
  check(
    "hs_detect, any pattern",
    identical(hs_detect(lits, x), ifelse(is.na(x), NA, rowSums(per) > 0))
  )
  cnt <- hs_count(lits, x, per_pattern = TRUE)
  check("hs_count against gregexpr()", identical(unname(cnt), unname(counts)))
  m <- hs_match(lits, x)
  check(
    "hs_match text against the input",
    identical(m$match, substring(x[m$input], m$from + 1, m$to))
  )
  check(
    "hs_match count",
    identical(nrow(m), as.integer(sum(counts, na.rm = TRUE)))
  )
  ex <- hs_extract(lits, x)
  check(
    "hs_extract against hs_match",
    identical(
      unlist(ex[!is.na(x)], use.names = FALSE),
      m$match[order(m$input, seq_along(m$input))]
    )
  )
})

# The scan subjects' pre-pass (#35, #56): invalid UTF-8 refused under
# HS_FLAG_UTF8 before any buffer exists, "bytes" strings scanned as bytes.
utf8_db <- hs_compile(c("foo", "\u00e9"), flags = HS_FLAG_UTF8)
marked <- c("foo caf\u00e9", "\u00e9t\u00e9 foo")
Encoding(marked) <- "bytes"
for (i in 1:20) {
  check(
    "invalid UTF-8 refused",
    raises(hs_match(utf8_db, c(words, "a\xff", "\x80")))
  )
}
check(
  "bytes scanned as bytes",
  identical(
    hs_count(utf8_db, marked),
    hs_count(utf8_db, c("foo caf\u00e9", "\u00e9t\u00e9 foo"))
  )
)
check(
  "bytes without HS_FLAG_UTF8",
  identical(hs_detect("\\xff", c("a\xff", "a")), c(TRUE, FALSE))
)

cat("-- PCRE2 capture loop --------------------------------------------\n")

# vctrsn_pcre2_capture_many(): columns filled in place, match data from
# R_alloc(), unset groups and errors per element.
if (!is.null(vectorscan:::pcre2_info())) {
  cap <- vectorscan:::capture_many
  lines <- c(
    "a=1",
    NA,
    "",
    "bad \xff utf",
    "caf\u00e9=\u00e9t\u00e9",
    strrep("k=v;", 3000)
  )
  check("capture", is.list(cap("^(\\w+)=(\\S*)(;)?", lines)))
  check("capture no groups", is.list(cap("=", lines)))
  check(
    "capture many elements",
    sum(cap("(k)=(v)", rep(lines, 400))$matched, na.rm = TRUE) > 0
  )
  check("capture bad pattern", raises(cap("(", "x")))
  # Invalid UTF-8 is refused before PCRE2 or Vectorscan sees it (#35);
  # the other paths run on the valid lines.
  check("hs_capture invalid UTF-8", raises(hs_capture("(a)", lines)))
  check(
    "hs_capture rules invalid UTF-8",
    raises(hs_capture(c(a = "(a)", b = "(b)"), rep(lines, 50)))
  )
  valid <- lines[validUTF8(lines)]
  check(
    "hs_capture typed",
    is.data.frame(suppressWarnings(hs_capture(
      "^(\\w+)=(\\d+)",
      valid,
      data.frame(k = character(), v = integer())
    )))
  )
  for (i in 1:50) {
    cap("(a)(b)?(c)", c("abc", "ac", NA))
  }
  check(
    "hs_capture match limit",
    is.data.frame(suppressWarnings(hs_capture(
      "^(a+)+$",
      c(paste0(strrep("a", 26), "!"), "aa"),
      match_limit = 5000
    )))
  )
  check(
    "hs_capture depth limit, interpreter",
    is.data.frame(suppressWarnings(hs_capture(
      hs_capture_compile("^(a(?1)?b)$", jit = FALSE),
      paste0(strrep("a", 2000), strrep("b", 2000)),
      depth_limit = 20
    )))
  )
  check(
    "hs_capture rules",
    is.data.frame(suppressWarnings(hs_capture(
      c(kv = "^(?<k>\\w+)=(?<v>\\S*)", reset = "^(?|(\\d+)|([a-z]+))$", "(x)"),
      rep(valid, 50)
    )))
  )

  # PCRE2's interpreter keeps its frame vector in the match data for the
  # whole loop (#72). Captured text the size of the frame vector (20,480
  # bytes) lets a released vector's block be reused by a captured string:
  # a heap-use-after-free under ASan, and wrong text without it. The
  # expected text is the input's own suffix.
  wide <- sprintf("k=%08d%s", 1:6000, strrep("v", 20424))
  for (cp in list(
    hs_capture_compile("^(\\w+)=(.*)$", jit = FALSE),
    hs_capture_compile("(*NO_JIT)^(\\w+)=(.*)$")
  )) {
    got <- hs_capture(cp, wide)
    check(
      paste("interpreter over many elements:", cp$pattern),
      identical(got$V2, substring(wide, 3L, nchar(wide))) && all(got$V1 == "k")
    )
  }
  rm(wide)
  if (isTRUE(vectorscan:::pcre2_info()$jit)) {
    # 3000 nested groups overflow the JIT stack: each element is retried
    # in the interpreter, whose frame vector grows to 1,310,720 bytes.
    head <- paste0(strrep("a", 3000), strrep("b", 3000))
    deep <- sprintf("%s%08d%s", head, 1:20, strrep("7", 1310712))
    got <- hs_capture("^(a(?1)?b)(\\d*)$", deep)
    check(
      "JIT-stack retry",
      identical(got$V2, substring(deep, 6001L, nchar(deep))) &&
        all(got$V1 == head)
    )
    rm(deep, got)
  }

  # Rule sets against every rule tried in order with regexec(perl = TRUE).
  local({
    set.seed(72)
    formats <- c(
      http = "^(?<method>[A-Z]+) (?<path>\\S+) (?<status>\\d{3})$",
      audit = "^user=(?<user>\\w+) action=(?<action>\\w+)$",
      kv = "^(?<key>\\w+)=(?<value>\\S*)$"
    )
    make <- function() {
      switch(
        sample(4, 1),
        sprintf(
          "GET /%s %d",
          paste(sample(letters, 5), collapse = ""),
          sample(100:599, 1)
        ),
        sprintf(
          "user=%s action=login",
          paste(sample(letters, 4), collapse = "")
        ),
        sprintf(
          "%s=%d",
          paste(sample(letters, 3), collapse = ""),
          sample(1e4, 1)
        ),
        paste(sample(c(letters, " ", "="), 12, TRUE), collapse = "")
      )
    }
    x <- c(vapply(1:2000, function(i) make(), ""), NA)
    got <- hs_capture(formats, x)
    want <- rep(NA_character_, length(x))
    for (r in rev(seq_along(formats))) {
      hit <- !is.na(x) & grepl(formats[[r]], x, perl = TRUE)
      want[hit] <- names(formats)[[r]]
    }
    check("rule set routes like regexec()", identical(got$pattern, want))
    m <- regexec(formats[["kv"]], x, perl = TRUE)
    kv <- which(want %in% "kv")
    check(
      "rule set groups like regexec()",
      identical(got$key[kv], vapply(regmatches(x, m)[kv], `[[`, "", 2L))
    )
  })
  invisible(gc())
}

cat("-- stream extras and native errors -------------------------------\n")

hdb <- hs_database(bitwOr(HS_MODE_STREAM, HS_MODE_SOM_HORIZON_SMALL))
hs_compile(hdb, c("foo.*bar", "x"), flags = HS_FLAG_SOM_LEFTMOST)
check("stream size", hs_stream_size(hdb) > 0)
for (i in 1:20) {
  s <- hs_stream_open(hdb)
  hs_stream_scan(s, strrep("foo ", 100))
  hs_stream_scan(s, "bar")
  hs_stream_close(s)
}
check(
  "typed native error",
  inherits(
    tryCatch(hs_stream_open(hs_compile("a")), error = function(e) e),
    "vectorscan_error_native"
  )
)
# Match buffers that cannot grow (the test hook stands in for a failed
# realloc() in the match handler) raise vectorscan_error_nomem, free the
# buffers, and stop a stream (#80, #73).
for (i in 1:10) {
  .Call(vectorscan:::vctrsn_test_match_capacity, 1)
  check(
    "match buffer full, block scan",
    raises_class(hs_scan(db, "foobar foobar"), "vectorscan_error_nomem")
  )
  .Call(vectorscan:::vctrsn_test_match_capacity, 1)
  check(
    "match buffer full, verbs",
    raises_class(hs_match(c("o", "b"), "foobar"), "vectorscan_error_nomem")
  )
  s <- hs_stream_open(hdb)
  .Call(vectorscan:::vctrsn_test_match_capacity, 1)
  check(
    "match buffer full, stream",
    raises_class(hs_stream_scan(s, "x x x"), "vectorscan_error_nomem")
  )
  check(
    "stream stopped by a full buffer",
    raises_class(hs_stream_scan(s, "x"), "vectorscan_error_scan_terminated")
  )
  hs_stream_close(s)
}
invisible(gc())
check(
  "no match buffer left",
  identical(.Call(vectorscan:::vctrsn_test_matches, FALSE), 0L)
)
check(
  "callback condition kept",
  identical(
    tryCatch(
      hs_scan(hs_compile("a"), "aa", callback = function(...) stop("mine")),
      error = conditionMessage
    ),
    "mine"
  )
)

# A recompile with a stream open: the stream stays on the database it was
# opened on, which must outlive the gc() that frees the handle's old
# pointers everywhere else (#26). Under ASan a stream left on the freed
# database is a heap-use-after-free.
local({
  rdb <- hs_database(HS_MODE_STREAM)
  hs_compile(rdb, "foo.*bar", ids = 7L)
  s <- hs_stream_open(rdb)
  hs_stream_scan(s, "foo")
  hs_compile(rdb, "zzz")
  invisible(gc())
  m <- hs_stream_scan(s, "bar")
  check("stream after recompile keeps its match (#26)", identical(m$id, 7L))
  check(
    "stream after recompile closes (#26)",
    identical(nrow(hs_stream_close(s)), 0L)
  )
  s2 <- hs_stream_open(rdb)
  hs_stream_scan(s2, "foo")
  hs_compile(rdb, "bar")
  rm(s2)
  invisible(gc())
})

cat("-- literals, flag strings, pattern files --------------------------\n")

lit <- hs_compile(c("a.b", "(x", "caf\u00e9"), flags = "iL", literal = TRUE)
for (i in 1:20) {
  m <- hs_match(lit, rep(c("A.B (X", "un caf\u00e9", ""), 200))
}
check("literal matches", nrow(m) == 600)
rules <- hs_read_patterns(textConnection(c(
  "1:/foo(bar)?/i",
  "2:/abc/{edit_distance=1}",
  "3:/x+/L{min_offset=2,max_offset=5000000000}"
)))
check(
  "pattern file scan",
  sum(hs_detect(rules, c("FOO", "abd", "..xx", "q"))) == 3
)

cat("-- serialization -------------------------------------------------\n")

bytes <- hs_serialize(db)
check("round trip", is.data.frame(hs_scan(hs_deserialize(bytes), "foobar")))
check("empty bytes", raises(hs_deserialize(raw())))
check("junk bytes", raises(hs_deserialize(as.raw(sample(0:255, 64, TRUE)))))
check(
  "truncated bytes",
  raises(hs_deserialize(bytes[seq_len(length(bytes) %/% 2)]))
)
path <- tempfile(fileext = ".hsdb")
hs_save(db, path)
check("save and load", is.data.frame(hs_scan(hs_load(path), "foo")))
unlink(path)

cat("-- finalizers ----------------------------------------------------\n")

for (i in 1:100) {
  tmp <- hs_database()
  hs_compile(tmp, c("foo", "bar"))
  hs_scan(tmp, "foobar")
}
rm(tmp, db, vdb, sdb)
invisible(gc())
invisible(gc())

cat(sprintf("\n%d checks, %d failed\n", checked, failures))
if (failures > 0L) {
  quit(status = 1L)
}
