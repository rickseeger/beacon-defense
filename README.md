# Beacon Defense

A simple but deeply engaging tower-defense game for Android (and Linux desktop). You are the last commander of a frontier outpost defending a **crystal beacon** — the realm's final line of defense — from a relentless **void horde**.

## The game

- **One winding path** that enemies follow toward the beacon.
- **Four tower types** — archer, mage, artillery, and barracks — each with three upgrade tiers.
- **A small enemy roster** with distinct roles: fast, armored, flying, and boss.
- **Escalating waves** and a gold economy (build, upgrade, sell).
- A **crystal beacon** with limited life — when it falls, the run ends.

The measure of success is the **"one more wave" pull**.

## How it's built

- **Engine:** Godot (2D) — a single codebase that runs on the Linux desktop for development and exports to an installable Android APK for play.
- **Balance by simulation:** a balance harness plays the game headlessly thousands of times with bot players, measuring win-rate vs. wave, tension, decision density, and strategy diversity — then tunes tower, enemy, wave, and economy stats against those metrics so no single strategy dominates.
- **Art:** AI-generated sprites. **Sound:** curated samples.

## Status

Four tower types are implemented as pure, headless-tested game logic, each with three
upgrade tiers and a sell action returning a documented refund fraction. Rendering is
placeholder shapes only; real art comes later. Enemy roster, balance harness, and the
Android build are still ahead.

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
refund fractions live in `scripts/tower_db.gd` so the balance harness can tune them
without touching simulation code.

## Run the automated tests (headless, no display)

    godot --headless --path . --script res://tests/test_runner.gd

Tests prove: enemy path leak, kill economy, wave completion, game over, and — for each
tower type — build, three-tier upgrade (stats change), sell refund math, plus each
tower's distinguishing mechanic: archer hits exactly one target, mage ignores armor and
splashes, artillery deals slow-fire AoE with a slow effect, and barracks blockers stop
an advancing enemy.

## Run the headless wave simulation (no display)

    godot --headless --path . --script res://tools/headless_sim.gd -- --waves 20 --towers auto

    # game-over path (no towers, watch core HP drop to zero):
    godot --headless --path . --script res://tools/headless_sim.gd -- --waves 8 --towers none --verbose

## Render check (software GL, optional)

    xvfb-run -a -s "-screen 0 960x540x24" godot --path . --script res://tools/screenshot.gd

Writes /tmp/g29_shot.png.

## Project layout

    project.godot            engine config
    scenes/main.tscn         main scene (root Node2D -> scripts/main.gd)
    scripts/main.gd          game controller (path, waves, economy, core, placement, combat)
    scripts/tower_db.gd      tower stats/costs/refunds (single source of truth)
    scripts/tower.gd         tower node (data-driven, 4 types, 3 tiers)
    scripts/enemy.gd         enemy (walks path; armor, slow, blocked, contact attack)
    scripts/projectile.gd    projectile (homes, resolves impact via controller)
    scripts/blocker.gd       barracks soldier (blocks and fights enemies)
    scripts/core.gd          crystal core (HP + destroy signal)
    tests/test_runner.gd     headless test suite
    tools/headless_sim.gd    headless wave simulator + logger
    tools/screenshot.gd      software-GL screenshot capture
