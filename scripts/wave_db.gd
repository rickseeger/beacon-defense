class_name WaveDB
extends RefCounted

## WaveDB — the single source of truth for wave composition, escalation, and
## wave-clear income. Pure data + lookups, no simulation (mirrors TowerDB and
## EnemyDB). The balance harness will tune these numbers without touching game
## logic.
##
## Escalation is DEFINED, not random: every wave is a deterministic function of
## its wave number via the constants below, so a later wave is measurably
## denser (more enemies) and stronger (more total HP / core damage) than an
## earlier one, and the role mix unlocks new threats on a fixed schedule. A
## boss is appended last on every milestone wave.
##
## Role unlock schedule (inclusive wave numbers):
##   grunt     — wave 1+   (baseline; always present)
##   fast      — wave 3+   (every 3rd spawn, index % 3 == 1)
##   armored   — wave 5+   (every 3rd spawn, index % 3 == 2)
##   flying    — wave 7+   (every 4th spawn, index % 4 == 3)
##   boss      — milestone waves (5, 10, 15, …), appended last

const BASE_DENSITY := 4        # enemies in wave 1
const DENSITY_GROWTH := 2      # extra enemies per wave (wave N has BASE + (N-1)*GROWTH)
const MILESTONE_EVERY := 5     # a boss appears every N waves, as the final enemy

const UNLOCK_FAST := 3
const UNLOCK_ARMORED := 5
const UNLOCK_FLYING := 7

# Wave-clear income: gold awarded when the last enemy of a wave is gone.
const CLEAR_REWARD_BASE := 40
const CLEAR_REWARD_GROWTH := 10


## How many enemies wave `wave` contains (excluding any boss).
static func enemy_count(wave: int) -> int:
	return BASE_DENSITY + DENSITY_GROWTH * (wave - 1)


## True when `wave` is a boss milestone.
static func is_milestone(wave: int) -> bool:
	return wave % MILESTONE_EVERY == 0


## The role spawned at position `index` within wave `wave` (deterministic).
static func pick_role(wave: int, index: int) -> String:
	if wave >= UNLOCK_FLYING and index % 4 == 3:
		return "flying"
	if wave >= UNLOCK_ARMORED and index % 3 == 2:
		return "armored"
	if wave >= UNLOCK_FAST and index % 3 == 1:
		return "fast"
	return "grunt"


## The exact, ordered composition of wave `wave` (boss last on milestones).
static func compose(wave: int) -> Array:
	var q: Array = []
	var count := enemy_count(wave)
	for i in range(count):
		q.append(pick_role(wave, i))
	if is_milestone(wave):
		q.append("boss")
	return q


## Distinct roles present in wave `wave`.
static func distinct_roles(wave: int) -> Array:
	var seen: Dictionary = {}
	for role in compose(wave):
		seen[role] = true
	return seen.keys()


## Total base HP of every enemy in wave `wave` (a strength measure).
static func wave_total_hp(wave: int) -> float:
	var total := 0.0
	for role in compose(wave):
		total += EnemyDB.hp(role)
	return total


## Total core damage a fully-leaked wave would deal.
static func wave_total_core_damage(wave: int) -> int:
	var total := 0
	for role in compose(wave):
		total += EnemyDB.core_damage(role)
	return total


## Gold awarded for clearing wave `wave` (in addition to per-kill income).
static func wave_clear_reward(wave: int) -> int:
	return CLEAR_REWARD_BASE + CLEAR_REWARD_GROWTH * (wave - 1)
