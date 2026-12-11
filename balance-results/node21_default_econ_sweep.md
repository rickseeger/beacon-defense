# G29 Beacon Defense — node21: balance sweep at the default economy

generated: 2026-12-11T02:28:48

Sweep: 5 strategies x 6 difficulty x 1 economy = 30 cells, 40 games/cell, 20 waves/game, first seed 1000.
Economy is held at its default (gold multiplier 1.0) with NO lever multipliers applied (kill_gold, wave_clear, start_gold, build_cost, upgrade_cost all 1.0).
Difficulty is the enemy-HP multiplier swept 0.5..2.0. All figures below are parsed from the per-cell CSV rows, not read as prose.

## Win rate vs difficulty (default economy)

| strategy        | 0.5 | 0.7 | 1.0 | 1.3 | 1.6 | 2.0 |
|---|---|---|---|---|---|
| archer-rush     | 1.000 | 1.000 | 1.000 | 0.425 | 0.000 | 0.000 |
| mage-focus      | 1.000 | 1.000 | 1.000 | 1.000 | 0.625 | 0.000 |
| artillery-siege | 1.000 | 1.000 | 0.925 | 0.925 | 0.925 | 0.025 |
| barracks-block  | 1.000 | 1.000 | 0.925 | 0.800 | 0.200 | 0.050 |
| balanced-mix    | 1.000 | 1.000 | 1.000 | 0.950 | 0.275 | 0.000 |
| **aggregate**   | 1.000 | 1.000 | 0.970 | 0.820 | 0.405 | 0.015 |

## Acceptance criteria (parsed from the CSV)

1. Non-degenerate win-rate band: **PASS**
   - aggregate win rate spans 0.015 -> 1.000 (span 0.985); no strategy wins every cell (true), no strategy loses every cell (true).
2. Fractional non-zero tension in mid-difficulty cells: **PASS**
   - 8 mid-difficulty (1.0/1.3) cells have tension strictly in (0,1); required >= 3.
     - archer-rush @ difficulty 1.3: tension 0.375
     - mage-focus @ difficulty 1.0: tension 0.025
     - mage-focus @ difficulty 1.3: tension 0.300
     - artillery-siege @ difficulty 1.0: tension 0.925
     - artillery-siege @ difficulty 1.3: tension 0.925
     - barracks-block @ difficulty 1.0: tension 0.925
     - barracks-block @ difficulty 1.3: tension 0.800
     - balanced-mix @ difficulty 1.3: tension 0.575
3. Real monotonic difficulty decline: **PASS**
   - aggregate curve is monotonic non-increasing (true); decline 0.985 (>= 0.50); 3 of 5 steps drop >= 0.05.
4. No dominant tower: **PASS**
   - top tower type among winning runs: archer at 0.393 of winning towers (threshold < 0.50); 15 distinct winning compositions.

**Overall: all four criteria PASS.** Residual node15 defect: **none**.

## Caveats for the human playtest

- The sim is Monte-Carlo (40 paired seeds per cell); tension is genuinely fractional, but artillery/barracks still read near 0.9 because they leak the fixed flying quota every run and recover only because the core survives — tight, real recoveries.
- artillery-siege and barracks-block cannot hit flying enemies by design; their difficulty response is driven by ground/armored HP.
- Per-strategy difficulty curves remain staircase-shaped between the 6 discrete difficulty levels; the aggregate is what resolves to a smooth decline.
- The Linux desktop binary (build/linux/*) is a stale node17 export and does not reflect the node20 re-tune; it was not rebuilt in this node.
