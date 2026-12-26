# mode validation rejects ambiguous modes

    Code
      hs_database(bitwOr(HS_MODE_BLOCK, HS_MODE_STREAM))
    Condition
      Error:
      ! `mode` must contain exactly one of HS_MODE_BLOCK, HS_MODE_STREAM, or HS_MODE_VECTORED.

# compile validates expressions before native calls

    Code
      hs_compile(db, character())
    Condition
      Error:
      ! `expressions` must contain at least one pattern.

# native stubs fail clearly when unavailable

    Code
      hs_compile(db, "foo")
    Condition
      Error:
      ! Vectorscan/Hyperscan is not available in this build: vectorscan was installed with runtime stubs (VECTORSCAN_ALLOW_STUBS). Reinstall it without VECTORSCAN_ALLOW_STUBS on a supported platform.

# print() describes an empty database

    Code
      print(hs_database())
    Output
      <hs_database: empty, block mode>
        patterns: 0

---

    Code
      print(hs_database(HS_MODE_STREAM))
    Output
      <hs_database: empty, stream mode>
        patterns: 0

# print() describes a compiled database

    Code
      print(db)
    Output
      <hs_database: compiled, block mode>
        patterns: 3
        size: <n> bytes

---

    Code
      print(stream)
    Output
      <hs_database: compiled, stream mode>
        patterns: 1
        size: <n> bytes

# print() describes a deserialised database

    Code
      print(restored)
    Output
      <hs_database: compiled, block mode>
        patterns: 2
        size: <n> bytes

---

    Code
      print(bare)
    Output
      <hs_database: compiled, block mode>
        patterns: unknown
        size: <n> bytes

# print() does not fail on a handle that is no longer valid

    Code
      print(readRDS(path))
    Output
      <hs_database: invalid, block mode>
        the handle is no longer valid; compile or load it again

