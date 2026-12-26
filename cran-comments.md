## Submission

This is a first submission.

vectorscan binds Vectorscan, the portable fork of Intel Hyperscan, to match
many regular expressions against text in one pass, and uses PCRE2 to parse
capture groups into data frames. Both libraries are bundled, so no system
regex library is required.

## R CMD check results

0 errors | 0 warnings | 1 note

* checking CRAN incoming feasibility ... NOTE
  Maintainer: 'Pedro Baltazar <pedrobtz@gmail.com>'
  New submission

The installed size, mostly the compiled Vectorscan library, is between about
5 and 11 MB, depending on the platform and its debug information.

## Test environments

GitHub Actions, R CMD check --as-cran:

* macOS (R release)
* Windows (R release and R devel)
* Ubuntu x86-64 (R release and oldrel-1)
* Ubuntu arm64 (R release)
* R-hub containers, R devel: clang23, ubuntu-clang, ubuntu-gcc16,
  nosuggests, nold

The compiled code is also checked with AddressSanitizer (clang and GCC),
UndefinedBehaviorSanitizer, valgrind, rchk, LTO, GCC's -fanalyzer, the
rcnst, rlibro and vnu checks, and gctorture.

## Bundled sources

src/vendor/vectorscan/ is Vectorscan 5.4.14 (BSD-3-Clause), trimmed to what
is needed to build its library, with seven small local patches: two that
build without Ragel, two compiler-flag fixes, removal of
diagnostic-suppressing pragmas, a read past the end of the input (reported
upstream as VectorCamp/vectorscan#451) and an out-of-bounds array index
(undefined behaviour).

src/vendor/pcre2/ is the library subset of PCRE2 10.48 (BSD-3-Clause with the
PCRE2 exception), unpatched. It is built only when no system PCRE2 is found,
with its symbols hidden.

The copyright holders are credited in Authors@R. The upstream licences ship
with the sources, and provenance and patches are recorded in inst/COPYRIGHTS.

## Installation

The bundled libraries are built with CMake (SystemRequirements: cmake) using
R's own C and C++ compilers, two parallel jobs by default. The vendored
build's own use of ccache is turned off, so nothing is written outside the
package's build directory. Boost headers come from the BH package (LinkingTo). Nothing is
downloaded during installation.
Vectorscan supports x86-64, AArch64 and little-endian 64-bit POWER; on any
other architecture configure stops with a message that names it.

## Method references

Wang et al. (2019), cited in the Description field, describe the Hyperscan
matching algorithms that Vectorscan implements.
