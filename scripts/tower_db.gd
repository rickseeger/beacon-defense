class_name TowerDB
extends RefCounted

## TowerDB — the single source of truth for tower stats, costs, and refunds.
## Pure data + lookups, no simulation. The balance harness will iterate these
## numbers; nothing in game logic should hard-code a tower stat.
##
## Every tower has 1..3 tiers. `upgrade_costs[level]` is the gold cost to move
## FROM `level` TO `level+1` (index 0 is unused). `refund_fraction` is the
## fraction of total invested gold (build + upgrades paid) returned on sell.

const DATA := {
	"archer": {
		"name": "Archer Tower",
		"build_cost": 50,
		"refund_fraction": 0.7,
		"upgrade_costs": [0, 40, 60],
		"tiers": [
			{"damage": 20.0, "range": 130.0, "fire_interval": 0.6, "splash_radius": 0.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 0.0},
			{"damage": 40.0, "range": 160.0, "fire_interval": 0.45, "splash_radius": 0.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 0.0},
			{"damage": 70.0, "range": 190.0, "fire_interval": 0.32, "splash_radius": 0.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 0.0},
		],
	},
	"mage": {
		"name": "Mage Tower",
		"build_cost": 80,
		"refund_fraction": 0.7,
		"upgrade_costs": [0, 60, 90],
		"tiers": [
			{"damage": 30.0, "range": 120.0, "fire_interval": 0.8, "splash_radius": 55.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 1.0},
			{"damage": 55.0, "range": 140.0, "fire_interval": 0.7, "splash_radius": 65.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 1.0},
			{"damage": 90.0, "range": 165.0, "fire_interval": 0.6, "splash_radius": 80.0, "slow_pct": 0.0, "slow_duration": 0.0, "armor_pierce": 1.0},
		],
	},
	"artillery": {
		"name": "Artillery",
		"build_cost": 120,
		"refund_fraction": 0.7,
		"upgrade_costs": [0, 90, 140],
		"tiers": [
			{"damage": 60.0, "range": 160.0, "fire_interval": 1.6, "splash_radius": 70.0, "slow_pct": 0.2, "slow_duration": 0.8, "armor_pierce": 0.0},
			{"damage": 110.0, "range": 180.0, "fire_interval": 1.5, "splash_radius": 85.0, "slow_pct": 0.25, "slow_duration": 1.0, "armor_pierce": 0.0},
			{"damage": 180.0, "range": 210.0, "fire_interval": 1.4, "splash_radius": 105.0, "slow_pct": 0.3, "slow_duration": 1.2, "armor_pierce": 0.0},
		],
	},
	"barracks": {
		"name": "Barracks",
		"build_cost": 100,
		"refund_fraction": 0.7,
		"upgrade_costs": [0, 80, 120],
		"tiers": [
			{"block_count": 2, "blocker_hp": 60.0, "blocker_damage": 8.0, "blocker_attack_interval": 0.5, "block_radius": 24.0, "respawn_interval": 3.0},
			{"block_count": 3, "blocker_hp": 90.0, "blocker_damage": 14.0, "blocker_attack_interval": 0.45, "block_radius": 24.0, "respawn_interval": 3.0},
			{"block_count": 4, "blocker_hp": 140.0, "blocker_damage": 22.0, "blocker_attack_interval": 0.4, "block_radius": 26.0, "respawn_interval": 2.5},
		],
	},
}


static func types() -> Array:
	return DATA.keys()


static func has_type(type_id: String) -> bool:
	return DATA.has(type_id)


static func build_cost(type_id: String) -> int:
	return int(DATA[type_id]["build_cost"])


static func refund_fraction(type_id: String) -> float:
	return float(DATA[type_id]["refund_fraction"])


static func max_level(type_id: String) -> int:
	return DATA[type_id]["tiers"].size()


## Gold cost to upgrade FROM `from_level` to the next tier. Returns 0 at max.
static func upgrade_cost(type_id: String, from_level: int) -> int:
	var costs: Array = DATA[type_id]["upgrade_costs"]
	if from_level < 1 or from_level >= max_level(type_id):
		return 0
	return int(costs[from_level])


static func tier_stats(type_id: String, level: int) -> Dictionary:
	return DATA[type_id]["tiers"][level - 1]


## Whether a tower type can target flying enemies. Archer (single-target) and
## mage (armor-piercing splash) shoot up; artillery and barracks cannot.
static func targets_air(type_id: String) -> bool:
	return type_id == "archer" or type_id == "mage"
