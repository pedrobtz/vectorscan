#!/bin/sh
# Tests of configure's and configure.win's platform handling, without building
# anything: the architecture check (design D4) and the build parallelism
# (design D6).
#
# Each case copies the two scripts into an empty directory, with stand-ins
# for the vendored sources, and puts fakes first on PATH:
#
# - `cmake` records its arguments. The configure step succeeds; a `--build`
#   fails, so configure stops before compiling. The `-j` cmake received is the
#   oracle for the parallelism, and "cmake never ran" for the refusals. With
#   FAKE_INSTALL set, `--build` and `--install` succeed and leave libraries
#   and CRLF headers, as CMake writes generated headers on Windows.
# - a fake R_HOME whose `R CMD config CC` names a fake compiler, which prints
#   the predefined macros in $FAKE_MACROS for `-dM -E`. That is how the
#   scripts see the target architecture.
# - `uname`, printing $FAKE_UNAME for `-m`, for the fallback when R's
#   compiler is not known.
#
# Run from the package root: sh tools/ci/configure-test.sh. Exits non-zero
# on the first failing case.

set -u

root="$(pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/vectorscan-configure-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
failures=0
cases=0

fakes="$work/fakes"
mkdir -p "$fakes/bin" "$fakes/R/bin"

cat > "$fakes/bin/cmake" <<'EOF'
#!/bin/sh
echo "cmake $*" >> "$CMAKE_LOG"
case "$1" in
  --build)
    [ -n "${FAKE_INSTALL:-}" ] || exit 1
    # cmake --build <dir>: PCRE2's build leaves its library and its
    # generated header there.
    mkdir -p "$2/interface"
    : > "$2/libpcre2-8.a"
    printf '#define PCRE2_MAJOR 10\r\n' > "$2/interface/pcre2.h"
    ;;
  --install)
    [ -n "${FAKE_INSTALL:-}" ] || exit 0
    # cmake --install <dir> --prefix <prefix>
    mkdir -p "$4/lib" "$4/include/hs"
    : > "$4/lib/libhs.a"
    : > "$4/lib/libhs_runtime.a"
    printf '#define HS_MAJOR 5\r\n' > "$4/include/hs/hs_version.h"
    ;;
esac
exit 0
EOF

cat > "$fakes/bin/fakecc" <<'EOF'
#!/bin/sh
# Only the macro query is answered.
printf '%b\n' "$FAKE_MACROS"
EOF

cat > "$fakes/bin/uname" <<'EOF'
#!/bin/sh
case "${1:-}" in
  -m) echo "$FAKE_UNAME" ;;
  -s) echo Linux ;;
  *) echo Linux ;;
esac
EOF

# R and Rscript for configure; R.exe and Rscript.exe for configure.win.
cat > "$fakes/R/bin/R" <<'EOF'
#!/bin/sh
if [ "$1 $2" = "CMD config" ]; then
  case "$3" in
    CC) echo "fakecc -O2" ;;
    CXX17 | CXX) echo "fakecc -O2" ;;
  esac
fi
EOF
printf '#!/bin/sh\nexit 0\n' > "$fakes/R/bin/Rscript"
cp "$fakes/R/bin/R" "$fakes/R/bin/R.exe"
cp "$fakes/R/bin/Rscript" "$fakes/R/bin/Rscript.exe"
chmod +x "$fakes/bin/"* "$fakes/R/bin/"*

X86_64='#define __x86_64__ 1\n#define __BYTE_ORDER__ __ORDER_LITTLE_ENDIAN__'
AARCH64='#define __aarch64__ 1\n#define __BYTE_ORDER__ __ORDER_LITTLE_ENDIAN__'
PPC64LE='#define __powerpc64__ 1\n#define __BYTE_ORDER__ __ORDER_LITTLE_ENDIAN__'
PPC64='#define __powerpc64__ 1\n#define __BYTE_ORDER__ __ORDER_BIG_ENDIAN__'
I386='#define __i386__ 1\n#define __BYTE_ORDER__ __ORDER_LITTLE_ENDIAN__'
ARM='#define __arm__ 1\n#define __BYTE_ORDER__ __ORDER_LITTLE_ENDIAN__'
WASM32='#define __wasm32__ 1\n#define __wasm__ 1\n#define __EMSCRIPTEN__ 1'
NONE='#define __STDC__ 1'

# run <script> <label> [VAR=value ...]: runs the script in a fresh package
# directory; leaves its output in $out, its status in $status and cmake's
# calls in $cmake_calls.
run() {
  script="$1"
  label="$2"
  shift 2
  cases=$((cases + 1))
  dir="$work/case-$cases"
  mkdir -p "$dir/src/vendor/vectorscan/src" "$dir/src/vendor/pcre2"
  : > "$dir/src/vendor/vectorscan/src/hs.h"
  : > "$dir/src/vendor/pcre2/CMakeLists.txt"
  cp "$root/configure" "$root/configure.win" "$dir/"
  CMAKE_LOG="$dir/cmake.log"
  : > "$CMAKE_LOG"
  out="$(cd "$dir" && env -i \
    PATH="$fakes/bin:/usr/bin:/bin" \
    TMPDIR="$dir" \
    CMAKE_LOG="$CMAKE_LOG" \
    R_HOME="$fakes/R" \
    FAKE_MACROS="$X86_64" \
    FAKE_UNAME=x86_64 \
    VECTORSCAN_PCRE2=none \
    "$@" sh "./$script" 2>&1)"
  status=$?
  cmake_calls="$(cat "$CMAKE_LOG")"
  makevars="$(cat "$dir/src/Makevars" "$dir/src/Makevars.win" 2>/dev/null)"
  current="$script: $label"
}

fail() {
  failures=$((failures + 1))
  echo "FAIL $current: $1"
  echo "$out" | sed 's/^/    | /'
}

pass() {
  echo "ok   $current"
}

# expect_jobs <n>: cmake --build was called with -j <n>.
expect_jobs() {
  if echo "$cmake_calls" | grep -q -- "--build .* -j $1\$"; then
    pass
  else
    fail "cmake --build did not get -j $1 (calls: $(echo "$cmake_calls" | grep -- --build | head -n 1))"
  fi
}

# expect_log <text>: the output contains the text.
expect_log() {
  if echo "$out" | grep -qF -- "$1"; then
    pass
  else
    fail "output lacks '$1'"
  fi
}

# expect_refused <arch>: non-zero exit, a message naming the architecture,
# and no cmake call at all.
expect_refused() {
  if [ "$status" -eq 0 ]; then
    fail "exit status 0, expected a refusal of $1"
  elif ! echo "$out" | grep -qF "does not support the target architecture '$1'"; then
    fail "no message naming '$1'"
  elif [ -n "$cmake_calls" ]; then
    fail "cmake ran: $cmake_calls"
  else
    pass
  fi
}

# expect_built: the architecture was accepted, so cmake was asked to build.
expect_built() {
  if echo "$cmake_calls" | grep -q -- "--build"; then
    pass
  else
    fail "cmake --build was never called"
  fi
}

# expect_pic: Vectorscan's cmake configure call passes -fPIC in both
# CMAKE_C_FLAGS and CMAKE_CXX_FLAGS. The fake cmake logs its arguments joined
# by spaces, so the call is split at each " -D" to read one value at a time.
expect_pic() {
  defs="$(echo "$cmake_calls" | grep -- "-S src/vendor/vectorscan " |
    head -n 1 | awk '{ n = split($0, a, " -D"); for (i = 2; i <= n; i++) print "-D" a[i] }')"
  for lang in C CXX; do
    value="$(echo "$defs" | grep -- "^-DCMAKE_${lang}_FLAGS=")"
    case " $value " in
      *" -fPIC "* | *"=-fPIC "*) ;;
      *)
        fail "CMAKE_${lang}_FLAGS lacks -fPIC (${value:-not passed})"
        return
        ;;
    esac
  done
  pass
}

# expect_lf <header>: the run succeeded and left the header, its define
# intact, with no CR. $dir is the case's package directory.
expect_lf() {
  if [ "$status" -ne 0 ]; then
    fail "exit status $status"
  elif ! grep -q '^#define' "$dir/$1" 2>/dev/null; then
    fail "no header at $1"
  elif [ "$(tr -cd '\r' < "$dir/$1" | wc -c | tr -d ' ')" -ne 0 ]; then
    fail "$1 has CRLF line endings"
  else
    pass
  fi
}

# expect_stubs <arch>: exit 0, no cmake call, a stub Makevars.
expect_stubs() {
  if [ "$status" -ne 0 ]; then
    fail "exit status $status, expected stubs"
  elif [ -n "$cmake_calls" ]; then
    fail "cmake ran: $cmake_calls"
  elif echo "$makevars" | grep -q -- "-DHAVE_HS"; then
    fail "Makevars has -DHAVE_HS"
  elif ! echo "$out" | grep -qF "runtime stubs because VECTORSCAN_ALLOW_STUBS is set"; then
    fail "no stub message"
  elif ! echo "$out" | grep -qF "'$1'"; then
    fail "the stub message does not name '$1'"
  else
    pass
  fi
}

for script in configure configure.win; do
  # -- Build parallelism (D6) ----------------------------------------------
  run "$script" "MAKEFLAGS unset: default 2"
  expect_jobs 2
  expect_log "build jobs: 2 (default)"

  run "$script" "MAKEFLAGS=-j3" MAKEFLAGS=-j3
  expect_jobs 3
  expect_log "build jobs: 3 (MAKEFLAGS)"

  run "$script" "MAKEFLAGS as GNU make passes it to a child" \
    "MAKEFLAGS= -j5 --jobserver-auth=fifo:/tmp/x"
  expect_jobs 5

  run "$script" "MAKEFLAGS=-j 4" "MAKEFLAGS=-j 4"
  expect_jobs 4

  run "$script" "MAKEFLAGS=--jobs=6" MAKEFLAGS=--jobs=6
  expect_jobs 6

  run "$script" "MAKEFLAGS=-j (no limit): default" MAKEFLAGS=-j
  expect_jobs 2

  run "$script" "MAKEFLAGS=-jx: default" MAKEFLAGS=-jx
  expect_jobs 2

  run "$script" "MAKEFLAGS=-k: default" MAKEFLAGS=-k
  expect_jobs 2

  run "$script" "VECTORSCAN_BUILD_JOBS wins over MAKEFLAGS" \
    MAKEFLAGS=-j3 VECTORSCAN_BUILD_JOBS=7
  expect_jobs 7
  expect_log "build jobs: 7 (VECTORSCAN_BUILD_JOBS)"

  run "$script" "VECTORSCAN_BUILD_JOBS=0 refused" VECTORSCAN_BUILD_JOBS=0
  if [ "$status" -ne 0 ] && [ -z "$cmake_calls" ] &&
    echo "$out" | grep -qF "VECTORSCAN_BUILD_JOBS must be a positive integer"; then
    pass
  else
    fail "VECTORSCAN_BUILD_JOBS=0 was not refused before cmake"
  fi

  run "$script" "VECTORSCAN_BUILD_JOBS=two refused" VECTORSCAN_BUILD_JOBS=two
  if [ "$status" -ne 0 ] && [ -z "$cmake_calls" ]; then
    pass
  else
    fail "VECTORSCAN_BUILD_JOBS=two was not refused before cmake"
  fi

  # -- Architecture (D4) -----------------------------------------------------
  run "$script" "x86_64 builds" "FAKE_MACROS=$X86_64"
  expect_built
  expect_log "target architecture: x86_64"

  run "$script" "wasm32 refused" "FAKE_MACROS=$WASM32"
  expect_refused wasm32

  run "$script" "wasm32 with stubs allowed" "FAKE_MACROS=$WASM32" \
    VECTORSCAN_ALLOW_STUBS=true
  expect_stubs wasm32

  run "$script" "i386 refused" "FAKE_MACROS=$I386"
  expect_refused i386

  run "$script" "arm (32-bit) refused" "FAKE_MACROS=$ARM"
  expect_refused arm

  run "$script" "no known macro: uname -m (s390x) refused" \
    "FAKE_MACROS=$NONE" FAKE_UNAME=s390x
  expect_refused s390x
done

# Supported on Unix only: Windows arm64 is deferred (design §11).
for arch in AARCH64 PPC64LE; do
  eval "macros=\$$arch"
  run configure "$arch builds" "FAKE_MACROS=$macros"
  expect_built
done

# -- Position-independent fat runtime ----------------------------------------
# The fat runtime's static per-microarchitecture objects are built with
# POSITION_INDEPENDENT_CODE FALSE (cmake/build_wrapper.cmake), which overrides
# CMAKE_POSITION_INDEPENDENT_CODE. On a compiler that does not default to PIE
# (Fedora's GCC, CRAN's fedora-gcc flavor) they cannot be linked into
# vectorscan.so, so configure passes -fPIC in CMAKE_<LANG>_FLAGS itself.
# A single (not fat) build is covered by CMAKE_POSITION_INDEPENDENT_CODE.
for arch in X86_64 AARCH64; do
  eval "macros=\$$arch"
  run configure "$arch: the fat runtime gets -fPIC" "FAKE_MACROS=$macros"
  expect_pic
done

run configure "no R_HOME: the fat runtime gets -fPIC" R_HOME= FAKE_UNAME=x86_64
expect_pic

run configure "ppc64 (big-endian) refused" "FAKE_MACROS=$PPC64"
expect_refused ppc64

run configure "no R_HOME: uname -m wasm32 refused" R_HOME= FAKE_UNAME=wasm32
expect_refused wasm32

run configure "no R_HOME: uname -m arm64 builds" R_HOME= FAKE_UNAME=arm64
expect_built

run configure.win "aarch64 refused" "FAKE_MACROS=$AARCH64"
expect_refused aarch64

run configure.win "aarch64 with stubs allowed" "FAKE_MACROS=$AARCH64" \
  VECTORSCAN_ALLOW_STUBS=true
expect_stubs aarch64

# -- ccache --------------------------------------------------------------------
# The vendored CMakeLists.txt wraps the build in any ccache it finds, and
# ccache writes its cache in the home directory, so both scripts turn it off.
for script in configure configure.win; do
  run "$script" "the vendored build does not look for ccache"
  if echo "$cmake_calls" | grep -- "-S src/vendor/vectorscan " |
    grep -q -- "-DCCACHE_FOUND=OFF"; then
    pass
  else
    fail "Vectorscan's cmake call lacks -DCCACHE_FOUND=OFF"
  fi
done

# -- Line endings of generated headers ----------------------------------------
# The headers the vendored builds generate stay under src/ after an install,
# where R CMD check notes CR or CRLF line endings. CMake writes them with CRLF
# on Windows, so configure.win converts them.
run configure.win "generated headers are left with LF" \
  FAKE_INSTALL=1 VECTORSCAN_PCRE2=vendored
expect_lf src/vendor/vectorscan-install/include/hs/hs_version.h
expect_lf src/vendor/pcre2-install/include/pcre2.h

# A system libhs is not checked: whoever built it has answered the question.
mkdir -p "$work/system/include/hs" "$work/system/lib"
: > "$work/system/include/hs/hs.h"
run configure "system libhs on wasm32 is not refused" "FAKE_MACROS=$WASM32" \
  VECTORSCAN_USE_SYSTEM=true \
  "VECTORSCAN_INCLUDE_DIR=$work/system/include" \
  "VECTORSCAN_LIB_DIR=$work/system/lib"
if [ "$status" -eq 0 ] && echo "$makevars" | grep -q -- "-DHAVE_HS"; then
  pass
else
  fail "a system libhs on wasm32 did not configure"
fi

echo "$cases cases, $failures failure(s)"
[ "$failures" -eq 0 ]
