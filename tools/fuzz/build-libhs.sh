#!/usr/bin/env bash
# Builds the vendored Vectorscan (src/vendor/vectorscan) as a static libhs
# with a compiler and flags of the caller's choosing, without R, for the
# fuzz target (fuzz.yaml, r-actions' `pre-build`) and the C tests
# (tools/ctest, mutation.yaml).
#
#   tools/fuzz/build-libhs.sh [OUT]
#
# Writes OUT/lib/libhs.a, compile and runtime in one archive. OUT defaults
# to $FUZZ_OUT. The compilers and flags come from FUZZ_CC, FUZZ_CXX,
# FUZZ_CFLAGS and FUZZ_CXXFLAGS (as r-actions' fuzz.yml sets them), else
# CC, CXX, CFLAGS and CXXFLAGS. Link the archive with -lstdc++ -lm (-lc++
# on macOS). Headers: -Isrc/vendor/vectorscan/src, then #include
# "hs_compile.h" and "hs_runtime.h" (hs.h needs the generated hs_version.h).
#
# It builds as configure does (same source tree, same patches, Boost from
# BH), except:
#
# - no fat runtime: one build for the runner's baseline, so that the
#   sanitizers see every object (the per-microarchitecture copies do not
#   survive ASan; see configure) and reach counts each source once;
# - a Release build (NDEBUG, as shipped) at -O1 rather than -O3, and line
#   tables rather than full debug information, which roughly halves the
#   build: it runs twice per fuzz run, once for coverage;
# - Boost is BH's headers fetched from CRAN (BH_VERSION, checked against
#   BH_SHA256), since the runners have no R, unless VECTORSCAN_BOOST_ROOT
#   names a directory with include/boost. BH 1.93.0-1 or later is what the
#   package needs (upstream #420).
#
# - under UBSan, alignment checks are off inside libhs, because FDR's inner
#   loop (fdr/x86/fdr_impl.h and fdr/arm/fdr_impl.h, get_conf_stride())
#   dereferences a misaligned u64a pointer on every scan (#62, upstream
#   VectorCamp/vectorscan#453), which
#   would stop every fuzz run at its first input. The harness keeps them.
#   VECTORSCAN_FUZZ_ALIGNMENT=true keeps them in libhs too, to see #62.
#
# Ragel is not needed: patch 0001 makes the build use the pre-generated
# src/parser/*.rl.cpp when ragel is missing, and it should be, so that the
# parser that is fuzzed is the one the package ships.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
out=${1:-${FUZZ_OUT:-}}
if [ -z "$out" ]; then
  echo "build-libhs.sh: give OUT or set FUZZ_OUT" >&2
  exit 2
fi
mkdir -p "$out"
out=$(cd "$out" && pwd)

cc=${FUZZ_CC:-${CC:-cc}}
cxx=${FUZZ_CXX:-${CXX:-c++}}
cflags=${FUZZ_CFLAGS:-${CFLAGS:-}}
cxxflags=${FUZZ_CXXFLAGS:-${CXXFLAGS:-}}
jobs=${VECTORSCAN_BUILD_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}

case "$cflags $cxxflags" in
  *-fsanitize=*undefined*)
    if [ "${VECTORSCAN_FUZZ_ALIGNMENT:-false}" != true ]; then
      cflags="$cflags -fno-sanitize=alignment"
      cxxflags="$cxxflags -fno-sanitize=alignment"
    fi ;;
esac

bh_version=${BH_VERSION:-1.93.0-1}
bh_sha256=${BH_SHA256:-8aa09ee282e965a33ab7e79991c7e96cb5045ed11adff9acc26f6efc8980fb95}

boost_root=${VECTORSCAN_BOOST_ROOT:-}
if [ -z "$boost_root" ]; then
  bh_dir="$out/bh"
  if [ ! -d "$bh_dir/BH/inst/include/boost" ]; then
    mkdir -p "$bh_dir"
    tarball="$bh_dir/BH_${bh_version}.tar.gz"
    # The current release is under src/contrib, older ones in the archive.
    for url in "https://cloud.r-project.org/src/contrib/BH_${bh_version}.tar.gz" \
      "https://cloud.r-project.org/src/contrib/Archive/BH/BH_${bh_version}.tar.gz"; do
      if curl -fsSL --retry 3 -o "$tarball" "$url"; then
        break
      fi
      rm -f "$tarball"
    done
    [ -f "$tarball" ] || { echo "build-libhs.sh: could not download BH ${bh_version}" >&2; exit 1; }
    if command -v sha256sum >/dev/null 2>&1; then
      got=$(sha256sum "$tarball" | cut -d' ' -f1)
    else
      got=$(shasum -a 256 "$tarball" | cut -d' ' -f1)
    fi
    if [ "$got" != "$bh_sha256" ]; then
      echo "build-libhs.sh: BH_${bh_version}.tar.gz has sha256 $got, want $bh_sha256" >&2
      exit 1
    fi
    tar -xzf "$tarball" -C "$bh_dir" "BH/inst/include"
    rm -f "$tarball"
  fi
  boost_root="$bh_dir/BH/inst"
fi

build="$out/build"
rm -rf "$build"

echo "build-libhs.sh: $cc / $cxx"
echo "build-libhs.sh: CFLAGS=$cflags"
echo "build-libhs.sh: Boost root $boost_root"

# The flags go in HS_C_FLAGS and HS_CXX_FLAGS too, which the vendored
# CMakeLists.txt appends after its own (-O3 in a Release build), so that
# -O1 and -gline-tables-only are the ones that count.
cmake -S "$root/src/vendor/vectorscan" -B "$build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER="$cc" -DCMAKE_CXX_COMPILER="$cxx" \
  -DCMAKE_C_FLAGS="$cflags" -DCMAKE_CXX_FLAGS="$cxxflags" \
  -DHS_C_FLAGS="-Wno-error -O1 -gline-tables-only" \
  -DHS_CXX_FLAGS="-Wno-error -O1 -gline-tables-only" \
  -DBUILD_STATIC_LIBS=ON -DBUILD_SHARED_LIBS=OFF \
  -DFAT_RUNTIME=OFF -DNO_SIMDE_IN_FAT=ON \
  -DBUILD_UNIT=OFF -DBUILD_TOOLS=OFF -DBUILD_EXAMPLES=OFF \
  -DBUILD_BENCHMARKS=OFF -DBUILD_DOC=OFF \
  -DBOOST_ROOT="$boost_root" -DBoost_NO_SYSTEM_PATHS=ON \
  -DRAGEL=RAGEL-NOTFOUND
cmake --build "$build" --target hs -j "$jobs"

mkdir -p "$out/lib"
cp "$build/lib/libhs.a" "$out/lib/libhs.a"
# The objects are in the archive; the build tree is a gigabyte.
rm -rf "$build"
echo "build-libhs.sh: $out/lib/libhs.a"
