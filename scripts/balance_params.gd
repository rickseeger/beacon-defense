class_name BalanceParams
extends RefCounted

## BalanceParams — the SINGLE source of truth for every tunable game stat.
##
## Every number that affects game balance lives here, in one file, so both the
## game logic (scripts/*.gd) and the bot strategies (tools/strategies/*.gd, via
## TowerDB/EnemyDB/WaveDB) read the SAME values. There is no other home for a
## tunable: nothing in main.gd, tower.gd, enemy.gd, or any strategy hard-codes a
## damage number, cost, HP, speed, or reward.
##
## Sections:
##   ECONOMY       start gold, core HP, spawn pacing
##   TOWERS        per-tower build/upgrade cost + three tiers of combat stats
##   ENEMIES       per-enemy HP / speed / armor / core-damage / kill-reward
##   WAVES         composition, escalation, role-unlock cadence, clear reward
##
## To re-tune the game, edit this file only, then re-run
##   godot --headless --path . --script res://tools/balance_sweep.gd -- --games 20


# =============================================================================
# ECONOMY / CORE
# =============================================================================

## Gold the player starts each run with (before any economy multiplier).
const START_GOLD := 100

## The crystal core's maximum HP. A leaked enemy deals its `core_damage` here.
const CORE_MAX_HP := 25

## Seconds between consecutive enemy spawns within a wave (wave pacing).
const SPAWN_INTERVAL := 0.8

## Fractional jitter applied to each spawn interval (wave pacing). A value of
## 0.3 means the actual interval between two spawns is SPAWN_INTERVAL * (1 + u)
## for u uniformly sampled in [-0.3, 0.3]. This makes every seeded run a
## genuinely different game (enemies bunch up or trickle in), which is what
## turns the balance harness win/tension metrics from all-or-nothing 0.0/1.0
## cells into a smooth fractional band. 0.0 = fully deterministic spawns.
const SPAWN_JITTER := 0.3


# =============================================================================
# TOWERS
# =============================================================================
#
# Each tower has 1..3 tiers. `build_cost` is gold to build. `upgrade_costs[n]`
# is gold to move FROM tier n TO tier n+1 (index 0 unused). `refund_fraction`
# is the fraction of total invested gold returned on sell.
#
# Ranged towers (archer / mage / artillery) carry:
#   damage, range, fire_interval, splash_radius, slow_pct, slow_duration,
#   armor_pierce (0..1 fraction of armor ignored)
# Barracks carries blocker stats:
#   block_count, blocker_hp, blocker_damage, blocker_attack_interval,
#   block_radius, respawn_interval

const TOWERS := {
	"archer": {
		"name": "Archer Tower",
		"build_cost": 65,
		"refund_fraction": 0.7,
		"upgrade_costs": [0, 70, 100],
		"tiers": [
			{"damage": 12.0, "range": 120.0, "fire_interval": 0.7, "splash_radius": 0.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 0.0},
			{"damage": 20.0, "range": 145.0, "fire_interval": 0.6, "splash_radius": 0.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 0.0},
			{"damage": 32.0, "range": 170.0, "fire_interval": 0.5, "splash_radius": 0.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 0.0},
		],
	},
	"mage": {
		"name": "Mage Tower",
		"build_cost": 180,
		"refund_fraction": 0.7,
		"upgrade_costs": [0, 110, 160],
		"tiers": [
			{"damage": 30.0, "range": 120.0, "fire_interval": 1.0, "splash_radius": 55.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 1.0},
			{"damage": 48.0, "range": 140.0, "fire_interval": 0.75, "splash_radius": 65.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 1.0},
			{"damage": 70.0, "range": 165.0, "fire_interval": 0.65, "splash_radius": 80.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 1.0},
		],
	},
	"artillery": {
		"name": "Artillery",
		"build_cost": 130,
		"refund_fraction": 0.7,
		"upgrade_costs": [0, 130, 190],
		"tiers": [
			{"damage": 60.0, "range": 160.0, "fire_interval": 1.7, "splash_radius": 70.0, "slow_pct": 0.2, "slow_duration": 0.8, "armor_pierce": 0.0},
			{"damage": 100.0, "range": 185.0, "fire_interval": 1.55, "splash_radius": 85.0, "slow_pct": 0.25, "slow_duration": 1.0, "armor_pierce": 0.0},
			{"damage": 160.0, "range": 215.0, "fire_interval": 1.4, "splash_radius": 105.0, "slow_pct": 0.3, "slow_duration": 1.2, "armor_pierce": 0.0},
		],
	},
	"barracks": {
		"name": "Barracks",
		"build_cost": 140,
		"refund_fraction": 0.7,
		"upgrade_costs": [0, 100, 150],
		"tiers": [
			{"block_count": 2, "blocker_hp": 180.0, "blocker_damage": 26.0, "blocker_attack_interval": 0.55, "block_radius": 28.0, "respawn_interval": 2.2},
			{"block_count": 3, "blocker_hp": 280.0, "blocker_damage": 40.0, "blocker_attack_interval": 0.5, "block_radius": 30.0, "respawn_interval": 2.0},
			{"block_count": 4, "blocker_hp": 420.0, "blocker_damage": 60.0, "blocker_attack_interval": 0.45, "block_radius": 32.0, "respawn_interval": 1.8},
		],
	},
}


# =============================================================================
# ENEMIES
# =============================================================================
#
# hp          base max health
# speed       movement speed (px/s along the path; flying flies straight)
# armor       flat physical damage reduction (ignored by armor-pierce hits)
# core_damage damage dealt to the crystal core when this enemy leaks
# air         true => flying: ignores the path, cannot be blocked, air-target only
# kill_reward gold awarded on kill

const ENEMIES := {
	"grunt": {
		"name": "Grunt",
		"hp": 30.0,
		"speed": 60.0,
		"armor": 0.0,
		"core_damage": 1,
		"air": false,
		"kill_reward": 3,
	},
	"fast": {
		"name": "Fast",
		"hp": 18.0,
		"speed": 140.0,
		"armor": 0.0,
		"core_damage": 1,
		"air": false,
		"kill_reward": 4,
	},
	"armored": {
		"name": "Armored",
		"hp": 95.0,
		"speed": 40.0,
		"armor": 13.0,
		"core_damage": 1,
		"air": false,
		"kill_reward": 6,
	},
	"flying": {
		"name": "Flying",
		"hp": 24.0,
		"speed": 110.0,
		"armor": 0.0,
		"core_damage": 1,
		"air": true,
		"kill_reward": 5,
	},
	"boss": {
		"name": "Boss",
		"hp": 480.0,
		"speed": 35.0,
		"armor": 8.0,
		"core_damage": 4,
		"air": false,
		"kill_reward": 35,
	},
}


# =============================================================================
# WAVES
# =============================================================================
#
# Escalation is DEFINED, not random. Wave N contains
#   WAVE_BASE_DENSITY + WAVE_DENSITY_GROWTH * (N - 1)
# enemies (excluding any boss), and a boss is appended last on every
# WAVE_MILESTONE_EVERY-th wave. Each role unlocks on a fixed wave and then
# appears on a fixed cadence within the wave (see pick_role in wave_db.gd).

const WAVE_BASE_DENSITY := 4
const WAVE_DENSITY_GROWTH := 2
const WAVE_MILESTONE_EVERY := 5

## Role unlock schedule (inclusive wave numbers).
const WAVE_UNLOCK_FAST := 3
const WAVE_UNLOCK_ARMORED := 5
const WAVE_UNLOCK_FLYING := 7

## Role cadence: a role appears when (index % MOD) == REM, once unlocked.
const WAVE_FAST_MOD := 3
const WAVE_FAST_REM := 1
const WAVE_ARMORED_MOD := 3
const WAVE_ARMORED_REM := 2
## Flying enemies are decoupled from density: a fixed number appear at the head
## of every wave from WAVE_UNLOCK_FLYING onward, so raising density to pressure
## single-target towers does not flood the ground-only strategies with air.
const WAVE_FLYING_PER_WAVE := 1

## Wave-clear income: gold awarded when the last enemy of a wave is gone.
const WAVE_CLEAR_REWARD_BASE := 30
const WAVE_CLEAR_REWARD_GROWTH := 8
