class_name EnemyDB
extends RefCounted

## EnemyDB — single source of truth for the enemy roster. Pure data + lookups,
## no simulation (mirrors TowerDB). Five roles with distinct stats and behavior
## flags. The balance harness will tune these numbers without touching logic.
##
## Fields:
##   hp           base max health
##   speed        movement speed (px/s along the path; flying flies straight)
##   armor        flat physical damage reduction (ignored by armor-pierce hits)
##   core_damage  damage dealt to the crystal core when this enemy leaks
##   air          true => flying: ignores the path (flies straight to the core),
##                cannot be blocked, and is targetable only by air towers
##   kill_reward  gold awarded on kill

const DATA := {
	"grunt": {
		"name": "Grunt",
		"hp": 30.0,
		"speed": 60.0,
		"armor": 0.0,
		"core_damage": 1,
		"air": false,
		"kill_reward": 10,
	},
	"fast": {
		"name": "Fast",
		"hp": 15.0,
		"speed": 130.0,
		"armor": 0.0,
		"core_damage": 1,
		"air": false,
		"kill_reward": 12,
	},
	"armored": {
		"name": "Armored",
		"hp": 80.0,
		"speed": 40.0,
		"armor": 12.0,
		"core_damage": 1,
		"air": false,
		"kill_reward": 18,
	},
	"flying": {
		"name": "Flying",
		"hp": 20.0,
		"speed": 90.0,
		"armor": 0.0,
		"core_damage": 1,
		"air": true,
		"kill_reward": 15,
	},
	"boss": {
		"name": "Boss",
		"hp": 600.0,
		"speed": 35.0,
		"armor": 8.0,
		"core_damage": 5,
		"air": false,
		"kill_reward": 100,
	},
}


static func types() -> Array:
	return DATA.keys()


static func has_type(type_id: String) -> bool:
	return DATA.has(type_id)


static func stats(type_id: String) -> Dictionary:
	return DATA[type_id]


static func hp(type_id: String) -> float:
	return float(DATA[type_id]["hp"])


static func speed(type_id: String) -> float:
	return float(DATA[type_id]["speed"])


static func armor(type_id: String) -> float:
	return float(DATA[type_id]["armor"])


static func core_damage(type_id: String) -> int:
	return int(DATA[type_id]["core_damage"])


static func is_air(type_id: String) -> bool:
	return bool(DATA[type_id]["air"])


static func kill_reward(type_id: String) -> int:
	return int(DATA[type_id]["kill_reward"])
