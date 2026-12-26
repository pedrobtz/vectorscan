# a factor flags column is read as its labels (#86)

    Code
      hs_compile(rules)
    Condition
      Error:
      ! `flags` must be numeric or character.

