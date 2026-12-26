# vectorscan: roadmap

Status: re-planned 2026-12-25, approved by the maintainer after an expert
review. Implements [design.md](design.md).
Target: v0.1.0, the first release, on r-universe first; CRAN is deferred,
not dropped ([D2](design.md#12-decisions)).
Tracking: [v0.1.0 (#18)](https://github.com/pedrobtz/vectorscan/issues/18),
with one sub-issue per stage.

## Re-plan of 2026-12-25

The first roadmap (2026-09-26, in this file's history as the top-level
`roadmap.md`) planned five stages towards CRAN. Most of its work is done:
the foundation CI and test suite, the vectorised verbs, capture groups,
the vendoring pipeline. Several of its open boxes were already done when it
was re-planned: `hs_match()` and `hs_detect()` (R/verbs.R), the literal API
(`hs_compile(literal = TRUE)`), flags as strings (`hs_flags()`), and
callback safety (errors caught with `R_tryEval()` and re-raised after the
scan). The design it carried moved to [design.md](design.md).

Decisions taken with the re-plan, recorded in the design:

- **r-universe first** ([D2](design.md#12-decisions)): 0.1.0 is ready when
  it can go on r-universe; CRAN build-time tuning, the libhs CI cache and
  the CRAN checklist move after 0.1.0.
- **Architecture policy** ([D4](design.md#12-decisions)): configure fails
  on unsupported targets (Wasm among them) with a clear message; stubs stay
  for development only.
- **Vectorscan 5.4.14 with `BH (>= 1.93.0-1)`**
  ([D5](design.md#12-decisions)), keeping patch 0005, now reported upstream
  as VectorCamp/vectorscan#451.
- **Build parallelism from `MAKEFLAGS`** ([D6](design.md#12-decisions)).
- **Raw inputs of 4 GiB or more are refused, not truncated**
  ([D7](design.md#12-decisions)).
- **Deferred to 0.2.0 or later** ([§11](design.md#11-after-010)):
  character-offset conversion; all of the old Stage 3 (performance) and
  Stage 5 (ecosystem); CRAN build-time tuning, the libhs CI cache and the
  CRAN checklist; Windows arm64 and Wasm support.

CI: quick by default. Stages 1 and 2 are `full` because they change the
build of the vendored library; Stages 5 to 7 are always `full`. The quick
profile's gctorture runs at r-actions' default `quick-step` (500) under a
10-minute budget; its last measured test step took 3.4 minutes. Nothing
else was tuned.

## Stages

<!-- markdownlint-disable MD013 -->
| Stage | Title | CI | Issue | Pull request | Done |
| --- | --- | --- | --- | --- | --- |
| 0 | [Identity](#stage-0--identity) | quick | [#42](https://github.com/pedrobtz/vectorscan/issues/42) | [#50](https://github.com/pedrobtz/vectorscan/pull/50) | 2026-12-25 |
| 1 | [Build health](#stage-1--build-health) | full | [#43](https://github.com/pedrobtz/vectorscan/issues/43) | [#51](https://github.com/pedrobtz/vectorscan/pull/51) | 2026-12-25 |
| 2 | [Vectorscan 5.4.14](#stage-2--vectorscan-5414) | full | [#44](https://github.com/pedrobtz/vectorscan/issues/44) | [#52](https://github.com/pedrobtz/vectorscan/pull/52) | 2026-12-26 |
| 3 | [API finish](#stage-3--api-finish) | quick | [#45](https://github.com/pedrobtz/vectorscan/issues/45) | [#53](https://github.com/pedrobtz/vectorscan/pull/53) | 2026-12-26 |
| 4a | [Lifecycle, limits and oracles](#stage-4a--lifecycle-limits-and-oracles) | quick | [#46](https://github.com/pedrobtz/vectorscan/issues/46) | [#57](https://github.com/pedrobtz/vectorscan/pull/57) | 2026-12-26 |
| 4b | [Native checks](#stage-4b--native-checks) | quick | [#54](https://github.com/pedrobtz/vectorscan/issues/54) | [#58](https://github.com/pedrobtz/vectorscan/pull/58) | 2026-12-26 |
| 4c | [C tests, mutation and fuzz](#stage-4c--c-tests-mutation-and-fuzz) | quick | [#55](https://github.com/pedrobtz/vectorscan/issues/55) | [#61](https://github.com/pedrobtz/vectorscan/pull/61) | 2026-12-26 |
| 5 | [Full CI](#stage-5--full-ci) | full | [#47](https://github.com/pedrobtz/vectorscan/issues/47) | [#65](https://github.com/pedrobtz/vectorscan/pull/65) | 2026-12-26 |
| 6 | [v0.1.0 readiness](#stage-6--v010-readiness) | full | [#48](https://github.com/pedrobtz/vectorscan/issues/48) | [#69](https://github.com/pedrobtz/vectorscan/pull/69), [#71](https://github.com/pedrobtz/vectorscan/pull/71) | 2026-12-26 |
| 7 | [Review](#stage-7--review) | full | [#49](https://github.com/pedrobtz/vectorscan/issues/49) | [#123](https://github.com/pedrobtz/vectorscan/pull/123) | 2026-12-26 |
<!-- markdownlint-enable MD013 -->

## Stage 0 — Identity

**Issue.** [#42](https://github.com/pedrobtz/vectorscan/issues/42),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `quick`: documentation and CI configuration only, labelled
`ci:minimal`.

**Goal.** The package follows the portfolio conventions: its design,
roadmap and assurance file are in `.agents/`, its CI is gated and
labelled, and the v0.1.0 issue tracks one sub-issue per stage.

**Work.**

- `.agents/design.md` recording the existing design and the 2026-12-25
  decisions; this roadmap replacing the top-level `roadmap.md` (moved with
  `git mv`, so its history stays).
- The eight stage issues as sub-issues of #18, labelled `stage`; #18 on the
  First releases board.
- `CLAUDE.md` with the `<!-- r-skills: shared-rules -->` marker, keeping
  only what is specific to this package.
- `.agents/assurance.md` (kinds `compiled`, `untrusted-input`,
  `lifecycle`), one `assurance` issue per gap, and the `assurance.yaml`
  caller with `ungated-jobs: fail`.
- CI to the shared `ci.md`: `gctorture.yaml` as its own caller (wide step
  under a 10-minute budget on pull requests, step 100 daily and on
  dispatch); `profile: auto` and label tests in `R-CMD-check.yaml` and
  `native-checks.yaml`, whose `paths-ignore` goes; `build-modes.yaml`
  gated through `changes.yml`; `coverage.yaml` off its v1.15.0 pin, at
  v1.56.0's commit; the Windows R-devel runner row in the full profile;
  the `ci:docs` label beside `full-ci` and `ci:minimal`.
- `.Rbuildignore` with the entries the shared `r-package.md` lists.

**Tests.**

- `.agents/assurance.md`: the r-actions assurance check (file and gating
  steps), run locally and in CI, in `assurance.yaml`.

**Exit criteria.**

- `assurance.yaml` is green on the pull request, with 0 problems and 0
  ungated jobs.
- Every stage below has exactly one sub-issue of #18 with the same title,
  in order, linked from this file.
- #18 is on the First releases board, `Stage` `Building`, `r-universe`
  `no`.
- The pull request's checks pass or are skipped as `ci:minimal` intends:
  one quick R CMD check, coverage, vendor and assurance run.

**Design.** [§1](design.md#1-purpose) to [§13](design.md#13-open-questions)
are recorded, not changed.

## Stage 1 — Build health

**Issue.** [#43](https://github.com/pedrobtz/vectorscan/issues/43),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `full — changes the build of the vendored library and configure's
platform handling; the sanitizers, valgrind and rchk must see it`.

**Goal.** Every check on main builds the package: rchk analyses the C
layer, the gcc16 container has no significant-warnings WARNING, and
configure refuses unsupported platforms instead of building stubs.

**Work.**

- rchk ([#27](https://github.com/pedrobtz/vectorscan/issues/27)): add
  `system-packages: cmake` to the `rchk` job in `native-checks.yaml`, and
  `exclude-objects: link.o` if the analysis is killed with exit 137. Triage
  its findings.
- The gcc16 "significant warnings" WARNING: find the source (most likely
  Vectorscan's own `-Wall -Wextra` against BH 1.93) and fix it with a
  `tools/patches/vectorscan/` entry, listed in the manifest and
  `inst/COPYRIGHTS`.
- Take `-jN` from `MAKEFLAGS`, default 2
  ([D6](design.md#12-decisions)), in `configure` and `configure.win`.
- An explicit architecture check in `configure`
  ([D4](design.md#12-decisions)): fail at install on targets Vectorscan
  does not support (Wasm, 32-bit), naming the architecture, unless
  `VECTORSCAN_ALLOW_STUBS` is set.
- Give the stub build's error a condition class (src/vectorscan.c:12,
  `unavailable()`), for example `vectorscan_error_unavailable`.

**Tests.**

- rchk: its report on `src/*.c`, run to the end, in `native-checks.yaml`.
- gcc16 warnings: the `ubuntu-gcc16` container's R CMD check, which fails
  on the WARNING, in `R-CMD-check.yaml` (full).
- `MAKEFLAGS`: configure's log names the `-j` it used, with
  `MAKEFLAGS=-j3` and unset; checked in the `build-modes.yaml` job.
- Architecture check: configure run with a faked unsupported target
  (`uname -m` or `R CMD config` overridden to `wasm32`) exits non-zero with
  the message, and with `VECTORSCAN_ALLOW_STUBS=true` builds the stubs; a
  `build-modes.yaml` job.
- Stub error class: the stubs job runs one scan and checks the class,
  `tests/testthat/test-database.R` ("native stubs fail clearly").

**Exit criteria.**

- A full-profile run is green on the pull request, rchk included, with
  its findings triaged and `fail-on-findings` decided.
- The gcc16 container's check has no WARNING.
- Each test above exists, compares against its oracle and was seen to
  fail before the change.
- `.agents/assurance.md`'s rchk row is `done`, and #27 is closed.

**Design.** [§8](design.md#8-build-and-native-code),
[§9](design.md#9-platforms).

## Stage 2 — Vectorscan 5.4.14

**Issue.** [#44](https://github.com/pedrobtz/vectorscan/issues/44),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `full — a vendored library update: sanitizers, valgrind, rchk and
every platform leg`.

**Goal.** The bundled Vectorscan is 5.4.14, built against Boost from
`BH (>= 1.93.0-1)`, with the smallest set of local patches.

**Work.**

- Update the manifest to 5.4.14 and re-run `tools/vendor/fetch`
  ([#19](https://github.com/pedrobtz/vectorscan/issues/19)); re-check each
  patch; update `inst/COPYRIGHTS`, `src/vendor/README.md`, `CLAUDE.md` and
  `NEWS.md`.
- `LinkingTo: BH (>= 1.93.0-1)` ([D5](design.md#12-decisions)).
- Drop patch 0003 if upstream #412 covers it; keep patch 0005, reported
  upstream as VectorCamp/vectorscan#451, and point #4 at it.
- Check that the `HS_*` constants in `R/constants.R` still match `hs.h`.

**Tests.**

- Upstream #420 (libc++ 22+ with Boost before 1.92): `[^A-Za-z]` compiled
  with `HS_FLAG_UTF8` does not match `"a"`, and matches `"1"`, in
  `tests/testthat/test-inputs.R`.
- The vendored tree: `tools/vendor/verify`, in `vendor.yaml`.
- Patch 0005 still needed: the ASan exerciser's stream scan of 1,000 `x`
  for `foo.*bar`, in `tools/sanitizer-exercise.R`.
- Constants: each `HS_FLAG_*` and `HS_MODE_*` equals the value parsed from
  the bundled `hs_common.h`/`hs_compile.h`, in
  `tests/testthat/test-parity.R`.

**Exit criteria.**

- `hs_version()` reports 5.4.14 and `vendor.yaml` is green.
- A full-profile run is green on the pull request.
- Each test above exists, compares against its oracle and was seen to
  fail (the #420 test against a build with an older Boost, or by
  inverting its expectation once).
- #19 is closed.

**Design.** [§8](design.md#8-build-and-native-code),
[D5](design.md#12-decisions).

## Stage 3 — API finish

**Issue.** [#45](https://github.com/pedrobtz/vectorscan/issues/45),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `quick`.

**Goal.** A new user starts from the verbs: the Get started vignette is
built around them, and printing a database says what it holds.

**Work.**

- Rewrite the Get started vignette (`vignettes/vectorscan.Rmd`) around
  `hs_detect()`, `hs_count()`, `hs_match()`, `hs_extract()` and
  `hs_capture()`, with the low-level `hs_*` interface in a closing
  section (the `pkg-docs` skill).
- A richer `print.hs_database()` (R/database.R:55): pattern count, mode,
  whether it is compiled, and the database size in bytes.

**Tests.**

- `print.hs_database()`: snapshots of an empty, a compiled and a
  deserialised database, in `tests/testthat/test-database.R`; the size in
  the output equals `hs_database_size()`.
- Vignette: R CMD check builds it with every chunk evaluated (quick
  profile).

**Exit criteria.**

- The quick profile is green on the pull request.
- The print snapshots exist and were seen to fail before the change.
- `pkgdown::check_pkgdown()` passes.

**Design.** [§3](design.md#3-api).

## Stage 4 split of 2026-12-26

Stage 4 (Assurance) had fourteen issues, four new workflows, a C test
binary and three fuzz harnesses: too much for one pull request. It was
split into 4a, 4b and 4c with the maintainer's approval. The later stages
keep their numbers. #35 (invalid UTF-8) and the fuzz scope waited for an
expert recommendation. Both were settled by the maintainer on 2026-12-26:
issue #35 joined 4b, with #56, which it fixes, and the fuzz scope of 4c
was rewritten (see the stages).

## Stage 4a — Lifecycle, limits and oracles

**Issue.** [#46](https://github.com/pedrobtz/vectorscan/issues/46),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `quick`. The stream fix (#26) changes a handle, so dispatch
gctorture at step 100 on the branch before merging it.

**Goal.** The `lifecycle` rows and the oracle and limit gaps of
`.agents/assurance.md` are filled, and the stream no longer outlives the
database it was opened on.

**Work.**

- Fix the stream left on a freed database after a recompile
  ([#26](https://github.com/pedrobtz/vectorscan/issues/26)), and check
  the sibling handles (database, scratch, stream) for the same bug.
- Refuse raw inputs of 4 GiB or more instead of truncating them
  (src/vectorscan.c:501, 521, 572;
  [#36](https://github.com/pedrobtz/vectorscan/issues/36)), and the
  Limits row that goes with it.
- The oracle gaps #33, #34, #37, #38, #39, #40 and #41.

**Tests.** One per gap issue, as each issue names it:

- vectored scans: block scan of the concatenation, `test-inputs.R` (#33);
- damaged serialized databases: exhaustive truncation and byte changes,
  `test-serialize.R` (#34);
- 4 GiB: `2^32 - 2`, `2^32 - 1`, `2^32` bytes behind an opt-in variable,
  `test-inputs.R` (#36);
- `hs_load()` count: the file-size boundary and either side,
  `test-serialize.R` (#37);
- PCRE2 limits: the smallest passing limit and one below, per engine,
  `test-capture-hardening.R` (#38);
- `hs_ext()`: `2^53` and the next double, `test-ext.R` (#39);
- SOM horizon: `2^16 - 1`, `2^16`, `2^16 + 1` with
  `HS_MODE_SOM_HORIZON_SMALL`, `test-stream.R` (#40);
- handles: state-transition tests, `test-lifecycle.R` (#41);
- stream after recompile: the original database's match, after `gc()`,
  `test-stream.R` and the ASan exerciser (#26).

**Exit criteria.**

- `assurance.yaml` is green, and the rows of #26, #33, #34 and #36 to
  #41 in `.agents/assurance.md` name their tests.
- Each test above exists, compares against its oracle and was seen to
  fail.
- A step-100 gctorture run dispatched on the branch is green before the
  #26 fix merges.

**Design.** [§4](design.md#4-objects-and-their-lifetimes),
[§5](design.md#5-matching-semantics), [§6](design.md#6-serialised-formats),
[§10](design.md#10-oracles).

## Stage 4b — Native checks

**Issue.** [#54](https://github.com/pedrobtz/vectorscan/issues/54),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `quick`. It changes how the C owns memory across R errors, so a
step-100 gctorture run is dispatched on the branch before it merges.

**Goal.** The static analyser and the allocation-failure sweep run on
the package's C, the match callback no longer longjmps through
Vectorscan when an allocation fails, and invalid UTF-8 never reaches a
UTF-8 database.

**Scope change (2026-12-26, maintainer decision).** #35 and #56 were
added to this stage. #35's behaviour was settled on an expert
recommendation (a classed error, [D8](design.md#12-decisions)), and its
C pre-pass, which validates and translates every element before any
buffer is allocated, is also the fix for #56, the leak of the same
scan's buffers when translation fails mid-scan; both change the same
function as #29.

**Work.**

- Wire `alloc-failure.yml`
  ([#29](https://github.com/pedrobtz/vectorscan/issues/29)), and fix the
  `R_Realloc()` in the match callback (src/vectorscan.c:280), which can
  longjmp through `hs_scan()`: collect into `malloc()`ed buffers with a
  failure flag, as `vctrsn_hs_scan_many()` does.
- Wire `analyzers.yml`
  ([#28](https://github.com/pedrobtz/vectorscan/issues/28)).
- Refuse invalid UTF-8 under `HS_FLAG_UTF8` with
  `vectorscan_error_invalid_utf8`, in a C pre-pass, in every verb,
  `hs_capture()` and the low-level scans of strings
  ([#35](https://github.com/pedrobtz/vectorscan/issues/35),
  [D8](design.md#12-decisions)).
- No `malloc()`ed buffer live across an R call that can longjmp, in any
  entry point ([#56](https://github.com/pedrobtz/vectorscan/issues/56)).
- Document `?hs_deserialize` and `?hs_load` as trusted input only
  ([D9](design.md#12-decisions), from #31's decision).

**Tests.**

- alloc-failure: a scan after a failed allocation returns the right
  matches, `alloc-failure.yml` (#29).
- analyzers: an injected leak reported once on a branch. The dropped
  `free_scan_context()` #28 named is no longer a leak: the buffers now
  belong to an external pointer whose finalizer frees them (2026-12-26).
- invalid UTF-8: the elements `validUTF8()` rejects, every verb and both
  capture paths raising the class with the right `index` and `byte`, the
  rest after `x[!validUTF8(x)] <- NA` equal to a run without them, a
  non-UTF-8 database against `grepl(useBytes = TRUE)`, a `"bytes"`
  element against its UTF-8 twin, `test-utf8.R` (#35).
- buffers: none outlives a failed call, `test-utf8.R` (#56).

**Exit criteria.**

- `alloc-failure` and `analyzers` run from `.github/workflows/`, and their
  rows are `done`.
- The `Scan input under HS_FLAG_UTF8` row of `.agents/assurance.md` names
  its test.
- Each test above exists, compares against its oracle and was seen to
  fail.
- A step-100 gctorture run dispatched on the branch is green.

**Design.** [§5.1](design.md#51-offsets),
[§5.3](design.md#53-callbacks-and-unwinding),
[§6](design.md#6-serialised-formats), [§10](design.md#10-oracles),
[§12 D8, D9](design.md#12-decisions).

## Stage 4c — C tests, mutation and fuzz

**Issue.** [#55](https://github.com/pedrobtz/vectorscan/issues/55),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `quick`.

**Goal.** The package's C is tested outside R, mutated, and fuzzed with
harnesses that carry an oracle.

**Work.**

- C tests outside R and `mutation.yml` over them
  ([#30](https://github.com/pedrobtz/vectorscan/issues/30)).
- `fuzz.yml` with a scan-engine harness that carries an oracle, and a
  `reach-floor` ([#31](https://github.com/pedrobtz/vectorscan/issues/31),
  [#32](https://github.com/pedrobtz/vectorscan/issues/32)), as the
  maintainer decided on 2026-12-26 on an expert recommendation:
  - `fuzz_scan` compiles fixed, trusted patterns in
    `LLVMFuzzerInitialize`; block, stream (cut where the input says) and
    vectored scans of the same input must give the same matches. UTF-8
    patterns get only inputs that pass the #35 validator.
  - It runs through r-actions' `fuzz.yml`, with the new opt-in
    `pre-build`, `link-flags` and `reach-sources` inputs (a separate
    r-actions pull request). `tools/fuzz/build-libhs.sh` builds a static
    libhs for it, and serves #30's C tests too.
  - Serialized databases are trusted input only
    ([D9](design.md#12-decisions)): the deserialize harness is out of
    scope, and #34's damaged-bytes test stays.
- Read the mutation survivors and the fuzz-reach and native-coverage gap
  lists, and file the ones that are missing oracles.

**Tests.**

- mutation: the doubling in `matches_grow()` (once
  `grow_many_context()`) changed to `+1` by hand fails a C test (#30).
- fuzz: a seeded difference between the block, stream and vectored
  matches (a dropped match in one mode) is reported by `fuzz_scan` on a
  branch (#31).

**Exit criteria.**

- `mutation` runs from `.github/workflows/` and its row is `done`.
- `fuzz` and `fuzz-reach` run from `.github/workflows/` and their rows
  are `done`; `reach-floor` is set a few points under a dispatched run's
  reach of the runtime sources (`reach-sources`).
- After 4a, 4b and 4c, `assurance.yaml` is green and every `gap #<issue>`
  in `.agents/assurance.md` is closed or moved under "After 0.1.0" here
  with a reason.

**As built (2026-12-26).** `reach-floor` is 45: the dispatched run
reached 50.2% of the runtime sources and the 30-second pull request runs
about the same, and the seed corpus alone 48%; the fixed patterns set
the figure
([#64](https://github.com/pedrobtz/vectorscan/issues/64)). The fuzzer
found two things in Vectorscan, filed here and not upstream:
[#60](https://github.com/pedrobtz/vectorscan/issues/60), a duplicate
`HS_FLAG_MULTILINE` match in stream and vectored mode, which the harness
tolerates as a recorded difference (design §10), and
[#62](https://github.com/pedrobtz/vectorscan/issues/62), a misaligned load
in FDR, for which UBSan's alignment check is off inside the fuzzed libhs.
The PCRE2 JIT harness that #31 also listed is not in the stage's work and
moved under "After 0.1.0"
([#63](https://github.com/pedrobtz/vectorscan/issues/63)).

**Design.** [§10](design.md#10-oracles).

## Stage 5 — Full CI

**Issue.** [#47](https://github.com/pedrobtz/vectorscan/issues/47),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `full`, always.

**Goal.** The full r-actions profile is green on main's code: valgrind,
ASan, every platform leg (Windows R-devel included), `nosuggests`,
`nold`, cran-special, and gctorture at step 100.

**Work.**

- Run the full profile (`full-ci` label) and fix everything it finds,
  with any open `gctorture` issue the scheduled run filed.
- Dispatch gctorture at step 100 on the branch and fix what it finds.

**Tests.**

- The full profile itself: R-CMD-check, native-checks, build-modes and
  gctorture at step 100, on the pull request and on the merge commit.

**Exit criteria.**

- A full-profile run is green on the pull request, a dispatched one is
  green on the merge commit, and a dispatched step-100 gctorture run is
  green on the pull request's last commit.

**As built (2026-12-26).** The full set dispatched on main at `474293a`
was green: R-CMD-check (five platform legs and the four containers),
native-checks, build-modes, gctorture at step 100, the half-hour fuzz run,
alloc-failure and mutation (62 of 65 mutants killed). It had not run
`nosuggests` or `nold`, which r-actions leaves off by default; the caller
now turns both on. `nold` passed at once. `nosuggests`, on Fedora's GCC,
found two defects: the bundled fat runtime was not position-independent,
so `vectorscan.so` failed to link
([#66](https://github.com/pedrobtz/vectorscan/issues/66), fixed in
configure with a `configure-test.sh` case), and `tests/testthat.R` loaded
testthat unguarded. No `gctorture` issue was open.

**Design.** None; this stage checks the whole package.

## Stage 6 — v0.1.0 readiness

**Issue.** [#48](https://github.com/pedrobtz/vectorscan/issues/48),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `full`, always.

**Goal.** The package is versioned and documented as 0.1.0, ready for
r-universe.

**Work.**

- `Version: 0.1.0` and the matching `NEWS.md` heading.
- `cran-comments.md` listing the r-actions CI legs as test environments,
  kept for the later CRAN submission.
- `urlchecker::url_check()` and `spelling::spell_check_package()` clean.
- `SystemRequirements` and the README's installation section say what
  [§9](design.md#9-platforms) decides.

**Tests.**

- URLs and spelling: the two checks above, run in the pull request.
- Release metadata: R CMD check `--as-cran` in the full profile.

**Exit criteria.**

- A full-profile r-actions run is green on the merge commit.
- `urlchecker` and `spelling` report nothing.

**As built (2026-12-26).** `spelling` reports nothing, with `Language:
en-US` and `inst/WORDLIST`. `urlchecker` reports one URL, the pkgdown site
(in `DESCRIPTION`, its help page and two links of the Get started
vignette), which answers 404 because GitHub Pages is switched off for the
repository: the site is built and pushed to `gh-pages`, and turning Pages
on is a repository setting left to the maintainer
([#67](https://github.com/pedrobtz/vectorscan/issues/67)). That half of the
second criterion holds once it is on. The CRAN review pass also rewrote
`Title` and `Description`, credited Jongsoo Park (a bundled Boost header),
added the missing examples, and found that the Windows legs of the full
runs carried a NOTE on the CRLF line endings of the generated
`hs_version.h`; `configure.win` now converts it. Finding `cmake` in the
macOS app bundle is CRAN work and moved under "After 0.1.0"
([#68](https://github.com/pedrobtz/vectorscan/issues/68)).

The full set on the first merge commit (`3ec809a`) was red in `fuzz`: a
parallel build could fail copying the pre-generated parser sources, a race
in patch 0001 that an install could hit too. The stage was reopened; patch
0008 now copies them at configure time, and `tools/ci/ragel-test.sh`
checks it
([#70](https://github.com/pedrobtz/vectorscan/issues/70)).

**Design.** [D2](design.md#12-decisions).

## Stage 7 — Review

**Issue.** [#49](https://github.com/pedrobtz/vectorscan/issues/49),
sub-issue of [v0.1.0](https://github.com/pedrobtz/vectorscan/issues/18).

**CI.** `full`, always.

**Goal.** The release candidate is reviewed twice, and what the reviews
find is fixed.

**Work.**

1. Critical review: the `pkg-critical-review` skill (code, tests and
   style). Its blocking and required findings become sub-issues of #49,
   fixed together in one pull request that closes each of them.
2. CRAN review: the `pkg-cran-review` skill, after those fixes, with every
   FAIL and WARN resolved.

**Tests.**

- Each finding's fix carries the test the finding names, with its oracle.

**Exit criteria.**

- Every blocking and required review issue is closed, the
  `pkg-cran-review` table is clean, and `NEWS.md` reflects any
  user-visible fix.
- A full-profile run is green on the default branch, whose head becomes
  the release commit.
- The review skills close #49; then `pkg-universe` puts 0.1.0 on
  r-universe.

**As built (2026-12-26).** The critical review of `b8a0e02` ran all four
passes; its behaviour pass was a three-hunter bug hunt
([report](reviews/2026-12-26-bug-hunt.md)). It filed #72 to #119: 3
blocking and 27 required findings (sub-issues of #49), 15 suggestions and
questions, and three roll-ups of noted items. All 30 blocking and required
findings are fixed in one pull request, each with the test its issue names,
and so are the suggestions #103 to #112 and #114. The decisions they
needed are in the design, dated. The CRAN review then found that the
vendored build used any ccache on `PATH`
([#121](https://github.com/pedrobtz/vectorscan/issues/121), fixed), a few
documentation points ([#122](https://github.com/pedrobtz/vectorscan/issues/122),
fixed), and #68 again, which stays deferred.

Upstream VectorCamp/vectorscan#452
([#60](https://github.com/pedrobtz/vectorscan/issues/60)) turned out wider
than filed: stream and vectored scans repeat a match at a write boundary or
at the end for any pattern that can also end there through `$`, `\z`,
`\Z`, `\b` or `\B`, about 5% of random trials. The package passes the
repeats through and documents them with a recipe, rather than removing
them, because block mode itself repeats an (id, to) for patterns that
share an id, a start-of-match copy can arrive second, and a callback
already called cannot be undone. `test-repeats.R` pins the shapes, and the fuzz
harness allows a repeat only at a cut or the end.

The pull request's first full run found five more things, all fixed in
it. Empty raw scans handed Vectorscan R's placeholder pointer, which its
prefetch arithmetic wrapped round under UBSan
([#124](https://github.com/pedrobtz/vectorscan/issues/124)).
`hs_compile()` read its leading verbs with R's TRE engine, which asserts
or crashes when an allocation fails
([#125](https://github.com/pedrobtz/vectorscan/issues/125)). Windows' C
locale strips high bits instead of failing to translate (#82, now a round
trip). A JIT-retry test's oracle was cut short by `substring()`'s
1,000,000-character default before R 4.6.0. And the new property tests
pushed gctorture's pull-request run past its 10-minute budget, so they
draw a tenth of their cases under gctorture (`property_trials()`), as do
the other random and exhaustive loops that cost it most: the #98 and #112
oracles, the #33 and `validUTF8()` comparisons, the serialization damage
loops and the #35 refusals (`property_positions()`). Every other leg runs
them in full. The quick-step was not changed.

The README is generated from `README.Rmd` and leads with the verbs and the
r-universe install line. The build material moved to a new article,
"Install and build from source".

**Design.** §3 to §10 and D8, for the findings' decisions.

## After 0.1.0

- [§11](design.md#11-after-010): character-offset conversion; performance
  and scale (the old Stage 3); ecosystem (the old Stage 5); CRAN build-time
  tuning, the libhs CI cache and the CRAN checklist; Windows arm64 and Wasm
  support. Deferred by the 2026-12-25 re-plan, because 0.1.0 goes to
  r-universe first and none of them changes what 0.1.0 does.
- CRAN, from Stage 6 (2026-12-26): `configure` looks for `cmake` in
  `/Applications/CMake.app` as well as on `PATH`
  ([#68](https://github.com/pedrobtz/vectorscan/issues/68)). The Stage 7
  CRAN review found it again (#120, closed as its duplicate); it stays
  here with the CRAN work (D2).
- From the Stage 7 review (2026-12-26). None of these changes what 0.1.0
  does; each strengthens a check or answers a question about one.
  - The fat runtime's variants: CI runs only the one the runner's CPU
    picks, and the others need an emulator leg
    ([#102](https://github.com/pedrobtz/vectorscan/issues/102); recorded as
    unverified in the assurance file).
  - The rest of the check floors: `FUZZ_SCAN_BREAK` as a CI self-test, a
    committed grown corpus, wider fuzz reach sources, ctest under ASan for
    mutation, and alloc-failure's `max-allocations` measured again on a
    dispatched run
    ([#113](https://github.com/pedrobtz/vectorscan/issues/113); Stage 7 set
    the coverage and alloc-failure floors).
  - Gating the slow package workflows on code pull requests
    ([#115](https://github.com/pedrobtz/vectorscan/issues/115)): runner
    cost, not correctness.
  - Test counts from the container legs
    ([#116](https://github.com/pedrobtz/vectorscan/issues/116)): a question
    for r-actions.
  - A PCRE2 heap limit for `hs_capture()`: #104 narrowed the claim
    instead, since the limit would be a new argument.
  - Taking the libhs build out of gctorture's 10-minute pull-request
    budget ([#126](https://github.com/pedrobtz/vectorscan/issues/126)):
    the build took 183 to 313 seconds of it on the Stage 7 pull request,
    which passed at 577 seconds. It is runner cost, not correctness, and
    the libhs CI cache of §11 is the fix.
  - The other TRE regular expressions in `R/`: string flags,
    `hs_read_patterns()`, combination expressions and an error message.
    None is on a path the alloc-failure workload takes, and their
    failure under a failed allocation is R's own (#125 lists them).
  - The noted items of the review roll-ups
    ([#117](https://github.com/pedrobtz/vectorscan/issues/117),
    [#118](https://github.com/pedrobtz/vectorscan/issues/118),
    [#119](https://github.com/pedrobtz/vectorscan/issues/119)), such as
    `(*NO_JIT)` patterns printing as JIT.
- Fuzzing, from Stage 4c (2026-12-26): a native PCRE2 JIT-against-interpreter
  harness ([#63](https://github.com/pedrobtz/vectorscan/issues/63)), whose
  oracle already runs in R; and patterns that build the engines
  `fuzz_scan` does not reach yet
  ([#64](https://github.com/pedrobtz/vectorscan/issues/64)).

## Blocking open questions

None. The open question of [§13](design.md#13-open-questions) (#35) was
settled in Stage 4b as [D8](design.md#12-decisions).
