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
##   flying    — wave 7+   (a fixed WAVE_FLYING_PER_WAVE count at the head of each wave)
##   boss      — milestone waves (5, 10, 15, …), appended last

## All wave tunables live in BalanceParams (the single source of truth). These
## constant names are kept so existing callers/tests (WaveDBScript.DENSITY_GROWTH,
## WaveDBScript.MILESTONE_EVERY, ...) keep working unchanged.
const BASE_DENSITY: int = BalanceParams.WAVE_BASE_DENSITY
const DENSITY_GROWTH: int = BalanceParams.WAVE_DENSITY_GROWTH
const MILESTONE_EVERY: int = BalanceParams.WAVE_MILESTONE_EVERY

const UNLOCK_FAST: int = BalanceParams.WAVE_UNLOCK_FAST
const UNLOCK_ARMORED: int = BalanceParams.WAVE_UNLOCK_ARMORED
const UNLOCK_FLYING: int = BalanceParams.WAVE_UNLOCK_FLYING

const CLEAR_REWARD_BASE: int = BalanceParams.WAVE_CLEAR_REWARD_BASE
const CLEAR_REWARD_GROWTH: int = BalanceParams.WAVE_CLEAR_REWARD_GROWTH


## How many enemies wave `wave` contains (excluding any boss).
static func enemy_count(wave: int) -> int:
	return BASE_DENSITY + DENSITY_GROWTH * (wave - 1)


## True when `wave` is a boss milestone.
static func is_milestone(wave: int) -> bool:
	return wave % MILESTONE_EVERY == 0


## The role spawned at position `index` within wave `wave` (deterministic).
static func pick_role(wave: int, index: int) -> String:
	if wave >= UNLOCK_FLYING and index < BalanceParams.WAVE_FLYING_PER_WAVE:
		return "flying"
	if wave >= UNLOCK_ARMORED and index % BalanceParams.WAVE_ARMORED_MOD == BalanceParams.WAVE_ARMORED_REM:
		return "armored"
	if wave >= UNLOCK_FAST and index % BalanceParams.WAVE_FAST_MOD == BalanceParams.WAVE_FAST_REM:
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
