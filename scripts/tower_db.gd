class_name TowerDB
extends RefCounted

## TowerDB — the single source of truth for tower stats, costs, and refunds.
## Pure data + lookups, no simulation. The balance harness will iterate these
## numbers; nothing in game logic should hard-code a tower stat.
##
## Every tower has 1..3 tiers. `upgrade_costs[level]` is the gold cost to move
## FROM `level` TO `level+1` (index 0 is unused). `refund_fraction` is the
## fraction of total invested gold (build + upgrades paid) returned on sell.

const DATA := BalanceParams.TOWERS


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
