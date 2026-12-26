#!/bin/sh
# Tests of ragelmaker() in the vendored cmake/ragel.cmake, which
# tools/patches/vectorscan/0001-ragel-optional.patch changes.
#
# Two targets use each parser source (ragel_<name> and hs_compile), and
# nothing orders them. CMake's Makefile generator writes a custom command's
# rule into every target that uses its output, so a parallel make runs that
# rule twice at once, and two concurrent copies of one file can fail (#70).
# Without Ragel there must therefore be no build rule for these files at all.
# The oracle is the build system CMake generates.
#
# A small project includes the vendored ragel.cmake and uses its output from a
# second target, as hs_compile does. A second .rl has no pre-generated source,
# as one of upstream's tools has none, and must not stop the configure.
# Nothing is compiled.
#
# Run from the package root: sh tools/ci/ragel-test.sh. Needs cmake and make.
# Exits non-zero if a case fails.

set -u

root="$(pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/vectorscan-ragel-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
failures=0
cases=0

# check <label> <command ...>: one case; it passes if the command succeeds.
check() {
  label="$1"
  shift
  cases=$((cases + 1))
  if "$@"; then
    echo "ok   $label"
  else
    failures=$((failures + 1))
    echo "FAIL $label"
  fi
}

# configure <dir> <ragel>: a fresh project configured with RAGEL set to
# <ragel>, as Vectorscan's find_program() leaves it.
configure() {
  mkdir -p "$1/src/parser"
  echo "the .rl file" > "$1/src/parser/Parser.rl"
  echo "pre-generated" > "$1/src/parser/Parser.rl.cpp"
  # As util/ExpressionParser.rl: configured by every build, compiled only for
  # the upstream tools, and not pre-generated.
  echo "the .rl file" > "$1/src/parser/Unused.rl"
  cat > "$1/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.18.4)
project(ragel_test NONE)
include("$root/src/vendor/vectorscan/cmake/ragel.cmake")
ragelmaker(src/parser/Parser.rl)
ragelmaker(src/parser/Unused.rl)
add_custom_target(consumer ALL
    DEPENDS \${CMAKE_CURRENT_BINARY_DIR}/src/parser/Parser.cpp)
add_custom_target(parsers ALL)
add_dependencies(parsers ragel_Parser)
EOF
  cmake -G "Unix Makefiles" -S "$1" -B "$1/build" "-DRAGEL=$2" \
    > "$1/configure.log" 2>&1 || {
    cat "$1/configure.log"
    return 1
  }
}

build() {
  cmake --build "$1/build" -j 2 > "$1/build.log" 2>&1 || {
    cat "$1/build.log"
    return 1
  }
}

# generated <dir> <content>: the parser source the targets use has <content>.
generated() {
  [ "$(cat "$1/build/src/parser/Parser.cpp" 2>/dev/null)" = "$2" ]
}

# no_build_rule <dir>: no target's build.make reads the pre-generated source.
no_build_rule() {
  [ -f "$1/build/CMakeFiles/consumer.dir/build.make" ] || return 1
  rules="$(grep -l "^$(printf '\t').*Parser\.rl\.cpp" \
    "$1"/build/CMakeFiles/*.dir/build.make)"
  [ -z "$rules" ] || {
    echo "    rules that write Parser.cpp:"
    echo "$rules" | sed "s|$1/build/|    |"
    return 1
  }
}

d="$work/without"
check "without Ragel: configure" configure "$d" RAGEL-NOTFOUND
check "without Ragel: the pre-generated source is there after configure" \
  generated "$d" "pre-generated"
check "without Ragel: no build rule writes it" no_build_rule "$d"
check "without Ragel: build" build "$d"
check "without Ragel: the build leaves it as generated" \
  generated "$d" "pre-generated"
sleep 1 # make compares timestamps
echo "regenerated" > "$d/src/parser/Parser.rl.cpp"
check "without Ragel: rebuild" build "$d"
check "without Ragel: a changed source reaches the next build" \
  generated "$d" "regenerated"

# With Ragel on PATH the build behaves as upstream. The fake writes to the
# file after -o.
cat > "$work/ragel" <<'EOF'
#!/bin/sh
while [ "$1" != "-o" ]; do shift; done
echo "from ragel" > "$2"
EOF
chmod +x "$work/ragel"
d="$work/with"
check "with Ragel: configure" configure "$d" "$work/ragel"
check "with Ragel: build" build "$d"
check "with Ragel: Ragel generates the source" generated "$d" "from ragel"

echo "$cases cases, $failures failure(s)"
[ "$failures" -eq 0 ]
