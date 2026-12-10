# Beacon Defense

A simple but deeply engaging tower-defense game for Android (and Linux desktop). You are the last commander of a frontier outpost defending a **crystal beacon** — the realm's final line of defense — from a relentless **void horde**.

## The game

- **One winding path** that enemies follow toward the beacon.
- **Four tower types** — archer, mage, artillery, and barracks — each with three upgrade tiers.
- **A small enemy roster** with distinct roles: fast, armored, flying, and boss.
- **Escalating waves** and a gold economy (build, upgrade, sell).
- A **crystal beacon** with limited life — when it falls, the run ends.

The measure of success is the **"one more wave" pull**.

## Play on Linux desktop (one command)

    git clone git@github.com:rickseeger/beacon-defense.git
    cd beacon-defense
    ./run.sh

Launches the pre-built Linux desktop build (x86_64) — no Godot install, no
checksum/wget ceremony. See `BUILD-LINUX.md` to rebuild the binary or run the
headless smoke test.

## How it's built

- **Engine:** Godot (2D) — a single codebase that runs on the Linux desktop for development and exports to an installable Android APK for play.
- **Balance by simulation:** a balance harness plays the game headlessly thousands of times with bot players, measuring win-rate vs. wave, tension, decision density, and strategy diversity — then tunes tower, enemy, wave, and economy stats against those metrics so no single strategy dominates.
- **Art:** AI-generated sprites. **Sound:** curated samples.

## Status

Four tower types, a five-role enemy roster, and the full game loop (escalating
waves, a kill-and-wave-clear gold economy, and a crystal core that ends the run when
its life reaches zero) are implemented as pure, headless-tested game logic. Towers
each have three upgrade tiers and a sell action returning a documented refund fraction;
enemies have distinct health/armor/speed/core-damage stats and role-specific behavior
(fast, armored, flying, boss). Rendering is placeholder shapes only; real art comes
later. A headless balance harness now plays the game thousands of times with a
scripted archer bot, records a per-run log, and emits a win-rate-vs-wave table
(node10); bot strategies (node11) and metrics (node12) build on that run-log
schema. An in-game HUD (node6) layers Control nodes over the world on a
CanvasLayer: live gold/wave/core-life labels plus build/upgrade/sell
controls that drive the same place_tower/upgrade_tower/sell_tower entry
points the bots use, with unified mouse + touch input (no OS-specific code).
A signed Android APK (node9) and a runnable Linux desktop build (node17) are both exported from this one codebase.

## The four tower types (game logic)

| Tower     | Build | Role                                                                 | Refund fraction |
|-----------|-------|----------------------------------------------------------------------|-----------------|
| Archer    | 50    | Single-target ranged, fast fire, cheap.                               | 0.7             |
| Mage      | 80    | Armor-piercing splash — ignores enemy armor and hits an area.         | 0.7             |
| Artillery | 120   | Slow fire, high-damage AoE with a splash radius and a slow effect.    | 0.7             |
| Barracks  | 100   | Spawns blocking soldiers that stop and fight enemies on the path.     | 0.7             |

Each tower has three tiers; upgrading changes its stats (damage/range/fire rate/splash
for ranged towers, block count/blocker HP/damage for barracks). Selling returns
`floor(total_invested * refund_fraction)` gold. All stats, costs, upgrade costs, and
refund fractions live in `scripts/balance_params.gd` (the single source of truth)
and are read by `scripts/tower_db.gd` so the balance harness can tune them
without touching simulation code.

## The five enemy roles (game logic)

| Role    | HP  | Speed | Armor | Core dmg | Behavior                                                            |
|---------|-----|-------|-------|----------|---------------------------------------------------------------------|
| Grunt   | 30  | 60    | 0     | 1        | Baseline; walks the path.                                           |
| Fast    | 15  | 130   | 0     | 1        | Low HP, high speed.                                                 |
| Armored | 80  | 40    | 12    | 1        | High HP; flat armor reduces incoming damage (armor-pierce ignores). |
| Flying  | 20  | 90    | 0     | 1        | Ignores the path (flies straight), can't be blocked, air-target only. |
| Boss    | 600 | 35    | 8     | 5        | Very high HP; spawns last on milestone waves (every 5).             |

Air targeting: archer and mage towers hit flying enemies; artillery (AoE) and barracks
blockers do not. All stats live in `scripts/balance_params.gd` (the single source of truth) and
are read by `scripts/enemy_db.gd` so the balance harness can tune them without
touching simulation code. Bosses spawn on milestone waves (5, 10, 15, 20…)
as the last enemy in the wave.

## Waves, economy, and the core (game loop)

The game loop is implemented as pure, headless-tested logic:

- **Escalating waves** — `scripts/balance_params.gd` is the single source of truth (read by `scripts/wave_db.gd`). Each wave
  is a *defined*, deterministic composition: density grows by 2 enemies per wave
  (wave 1 = 4 enemies), new roles unlock on a fixed schedule (fast at 3, armored at 5,
  flying at 7), and a boss is appended last every 5 waves. A later wave is measurably
  denser and stronger (more total HP, more core damage, more distinct roles).
- **Economy** — gold is earned per kill (each role has a `kill_reward`) and per wave
  clear (`wave_clear_reward`, escalating with the wave), and spent to build, upgrade,
  and sell towers (sell returns a documented refund fraction).
- **Core** — the crystal beacon has limited life; each leaked enemy deals its
  `core_damage` to it, and the run ends the moment core life reaches zero.

All stats live in `scripts/balance_params.gd` (the single source of truth) so the
balance harness can tune them without touching simulation code.

## Run the automated tests (headless, no display)

    # first checkout only — build the global-class cache:
    godot --headless --path . --import
    godot --headless --path . --script res://tests/test_runner.gd

Tests prove: enemy path leak, kill economy, wave completion, game over, and — for each
tower type — build, three-tier upgrade (stats change), sell refund math, plus each
tower's distinguishing mechanic: archer hits exactly one target, mage ignores armor and
splashes, artillery deals slow-fire AoE with a slow effect, and barracks blockers stop
an advancing enemy. Tests also prove the enemy roster: five distinct roles, armored
damage reduction, flying enemies ignoring blockers and being hit only by air towers,
and bosses spawning only on milestone waves. Node-4 tests additionally prove the
game loop: waves escalate in density and strength, wave-clear income credits exactly,
kill + wave-clear income both land in gold, and the run ends in the exact tick the core
hits zero.

## Run the headless wave simulation (no display)

    godot --headless --path . --script res://tools/headless_sim.gd -- --waves 20 --towers auto

    # game-over path (no towers, watch core HP drop to zero):
    godot --headless --path . --script res://tools/headless_sim.gd -- --waves 8 --towers none --verbose

## Render check (software GL, optional)

    xvfb-run -a -s "-screen 0 960x540x24" godot --path . --script res://tools/screenshot.gd

Writes /tmp/g29_shot.png.

## Balance harness (node10)

A headless simulation driver plays the *real* tower/enemy/wave/loop logic end to
end — no rendering, no shortcuts — with a scripted bot, and records a per-run log
plus a win-rate-vs-wave table.

    # run 100 full games (waves 1..20) with the greedy archer bot:
    godot --headless --path . --script res://tools/balance_harness.gd -- --games 100

    # a quick 8-wave batch, printing every run line:
    godot --headless --path . --script res://tools/balance_harness.gd -- --games 5 --waves 8 --verbose

    # cap the bot's build budget (probe the difficulty cliff as towers shrink):
    godot --headless --path . --script res://tools/balance_harness.gd -- --games 20 --cells 4

Flags (all optional): `--games N` (default 100), `--waves W` (default 20),
`--seed S` (first-game seed; game *i* uses S+i), `--cells C` (build only the
first C on-path cells), `--out DIR` (default `res://balance-results`),
`--verbose`.

Outputs `balance-results/balance_run.json` (full report) and
`balance-results/balance_run.csv` (one row per run), and prints the
win-rate-vs-wave table to stdout.

### The scripted bot

The node10 bot is a greedy archer strategy: build archers at a fixed set of
on-path grid cells (tried in a per-seed shuffled order), upgrade whenever
affordable, buy another archer whenever gold allows, never sell. It is
deterministic for a given seed. Node11 adds more bots against the same
`setup(seed)` / `step(game)` interface in `tools/balance_bot.gd`.

### The run-log schema (stable interface for node11 + node12)

The JSON report (`tools/balance_engine.gd` documents every field) has this shape:

    meta.schema_version, meta.strategy, meta.num_games, meta.total_waves, meta.first_seed
    runs[]:
      run, seed                          run index and its seed
      outcome                            "win" | "loss"
      final_wave                         highest wave reached (>=0)
      waves_completed                    waves fully cleared
      total_kills, total_leaks           cumulative
      final_gold, final_core_hp          terminal economy/core state
      towers_built, towers_upgraded      cumulative build/upgrade actions
      towers_final                       towers standing at run end
      towers_by_type                     {type_id -> count} standing at run end
      steps                              simulation ticks elapsed
      core_life_history[]                [{wave, core_hp}] core HP after each wave
      wave_history[]                     per-wave snapshot {wave, core_hp, gold,
                                         kills, leaks, towers, towers_built,
                                         towers_upgraded}
    summary.wins, summary.losses, summary.win_rate        (win_rate in [0,1])
    summary.win_rate_by_wave[]            [{wave, reached, reached_rate, cleared,
                                         cleared_rate}]  reached_rate is the
                                         headline survival curve

Do not rename these fields without updating node11 and node12.

### Automated test

    godot --headless --path . --script res://tests/test_balance_harness.gd

Asserts the driver yields N valid rows, outcomes in {win, loss}, `final_wave >= 0`,
and a win rate that is a real number in [0,1] — over both a win batch (archer bot)
and a loss batch (no-build bot).

## Bot strategies (node11)

`tools/bot_strategy.gd` is the base class for a library of distinct bot-player
strategies, each observing the same game-state interface the balance-harness
driver uses and returning game-legal build/sell/upgrade actions. Five strategies
ship (one file each under `tools/strategies/`):

| Strategy        | Policy                                                              |
|-----------------|---------------------------------------------------------------------|
| archer-rush     | flood the path with cheap archers, upgrade greedily, never sell     |
| mage-focus      | armor-piercing splash mages only                                    |
| artillery-siege | save for slow-firing AoE artillery (cannot shoot flying enemies)    |
| barracks-block  | blocking soldiers on the path; no ranged towers (flying walks past) |
| balanced-mix    | all four types in rotation plus rebalancing sells                   |

Every strategy places towers only on on-path cells (center within ~22px of the
path), pays TowerDB's real costs, upgrades within the tier cap, and sells only
its own live towers. Each action is recorded with the game controller's own
accept/reject answer — the single source of truth for legality.

Run the contract test (one full headless game per strategy, asserting every
emitted action is legal and the tower-type distribution differs measurably
across strategies):

    godot --headless --path . --script res://tests/test_bot_strategies.gd

It writes `test-results/node11_bot_strategies.json` (per-strategy outcome, final
wave, tower composition, and build/upgrade/sell counts).

## Balance metrics (node12)

`tools/balance_metrics.gd` implements the five balance metrics as pure functions
over a run-log report — no game state, no I/O, no rendering. Each returns a plain
Dictionary; `compute_all(report)` aggregates all five:

    win_rate_vs_wave       the reached_rate/cleared_rate survival curve + final win rate
    tension                fraction of runs that reach a near-loss low-core state
                           (core <= 25% of max, i.e. <= 5) and still win
    decision_density       (towers_built + towers_upgraded) per game-minute, averaged
    strategy_diversity     tower-composition dominance (within-run spread + per-strategy
                           breakdown); reads the per-run towers_by_type field
    difficulty_curve_shape monotonicity, break wave (first reached_rate < 0.5), steepness

Run the metrics contract test (synthetic fixtures for every edge case plus a small
real batch through the engine):

    godot --headless --path . --script res://tests/test_balance_metrics.gd

## Project layout

    project.godot            engine config
    scenes/main.tscn         main scene (root Node2D -> scripts/main.gd)
    scripts/main.gd          game controller (path, waves, economy, core, placement, combat)
    scripts/balance_params.gd  ALL tunables (single source of truth)
    scripts/tower_db.gd      tower stats/costs/refunds (delegates to balance_params)
    scripts/enemy_db.gd      enemy roster stats (delegates to balance_params)
    scripts/wave_db.gd      wave composition/escalation + clear reward (delegates to balance_params)
    scripts/tower.gd         tower node (data-driven, 4 types, 3 tiers)
    scripts/enemy.gd         enemy (walks path; armor, slow, blocked, contact attack)
    scripts/projectile.gd    projectile (homes, resolves impact via controller)
    scripts/blocker.gd       barracks soldier (blocks and fights enemies)
    scripts/core.gd          crystal core (HP + destroy signal)
    scripts/hud.gd           in-game HUD (labels + build/upgrade/sell controls, input)
    tests/test_runner.gd     headless test suite
    tools/headless_sim.gd    headless wave simulator + logger
    tools/screenshot.gd      software-GL screenshot capture
    tools/balance_bot.gd     scripted archer bot (node10; node11 adds a library)
    tools/balance_engine.gd  harness core: batch runs, run-log schema, summary
    tools/balance_harness.gd CLI driver (godot --headless --script ...)
    tools/bot_strategy.gd    bot-strategy base class (on-path cells, action log)
    tools/bot_library.gd     strategy registry (five strategies)
    tools/strategies/        archer-rush, mage-focus, artillery-siege, barracks-block, balanced-mix
    tests/test_bot_strategies.gd  bot-strategy legality + diversity contract test
    tools/balance_metrics.gd five balance metrics as pure functions (node12)
    tests/test_balance_harness.gd  contract test for the harness
    tests/test_balance_metrics.gd  metrics contract test (synthetic + real batch)
    balance-results/         committed 100-game run (JSON + CSV)
