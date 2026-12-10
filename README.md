# Beacon Defense

A simple but deeply engaging tower-defense game for Android (and Linux desktop). You are the last commander of a frontier outpost defending a **crystal beacon** — the realm's final line of defense — from a relentless **void horde**.

## The game

- **One winding path** that enemies follow toward the beacon.
- **Four tower types** — archer, mage, artillery, and barracks — each with upgrade tiers.
- **A small enemy roster** with distinct roles: fast, armored, flying, and boss.
- **Escalating waves** and a gold economy (build, upgrade, sell).
- A **crystal beacon** with limited life — when it falls, the run ends.

The measure of success is the **"one more wave" pull**.

## How it's built

- **Engine:** Godot (2D) — a single codebase that runs on the Linux desktop for development and exports to an installable Android APK for play.
- **Balance by simulation:** a balance harness plays the game headlessly thousands of times with bot players, measuring win-rate vs. wave, tension, decision density, and strategy diversity — then tunes tower, enemy, wave, and economy stats against those metrics so no single strategy dominates.
- **Art:** AI-generated sprites. **Sound:** curated samples.

## Status

Early development — this is the initial commit. Game logic, the balance harness, and the Android build are under active development.

## Build / run

The target is a Godot project that runs on desktop and exports a signed Android APK. Build and run instructions will be added as the build stabilizes.
