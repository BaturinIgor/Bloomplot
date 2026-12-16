# Bloomplot: Garden Logic Puzzle

Cozy logic puzzle for iPhone. Garden beds on a grid: plant exactly one sprout in every row, column and bed, and sprouts never touch, not even diagonally. Solve the board and every sprout blooms into its bed's flower.

## BloomCore (this package)
Pure Swift, no UI, no Foundation in the library, tested on Linux in CI.

| File | What |
|---|---|
| `Puzzle.swift` | Board model, geometry, rules, well-formed check |
| `Solver.swift` | Exact solver, proves a board has exactly one answer |
| `Logic.swift` | Human-style deductions (last spot, confinement, group confinement, what-if), difficulty grade |
| `Generator.swift` | Seeded board generator: random answer → beds grown from it → made unique → graded to a band |
| `PlayState.swift` | Player marks (tap: pebble → sprout), drag pebbles, undo, mistakes, auto-mark booster |
| `Hints.swift` | Next hint: conflict, wrong sprout/pebble, or the next deduction with the lines that explain it |
| `Progression.swift` | Level curve (saw-tooth, boss every 20, stones, «two per row»), stars, coins, daily puzzle and share text |
| `RNG.swift` | SplitMix64 with own shuffle, so levels are identical on every device and Swift version |

Variants already in the core: stones (blocked cells), golden given sprouts, 2 sprouts per row/column/bed.

## Tools
```
swift test
swift run -c release bloomgen bench 1 120     # grades and timing of levels 1..120
swift run -c release bloomgen show 20         # print one board (lowercase = answer, * given, # stone)
swift run -c release bloomgen export 1 500 levels.json
```

Art prompts for Gemini live in the project files (`secret-garden/secret-garden-gemini-prompts.md`).
