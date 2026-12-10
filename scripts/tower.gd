class_name Tower
extends Node2D

## Tower — a data-driven tower of one of four types (archer, mage, artillery,
## barracks). Stats live in TowerDB; this node only holds a type_id, the current
## level, invested gold (for sell refunds), and a cached copy of the current
## tier's stat fields. Targeting, firing, blocker spawning and the economy are
## all driven by main.gd so the simulation stays deterministic.

var type_id: String = "archer"
var level: int = 1
var invested: int = 0

## Set by the game controller in headless sim mode; suppresses queue_redraw.
var headless: bool = false

# --- Ranged stat fields (archer / mage / artillery) ---
var damage: float = 0.0
var range: float = 0.0
var fire_interval: float = 1.0
var cooldown: float = 0.0
var splash_radius: float = 0.0
var slow_pct: float = 0.0
var slow_duration: float = 0.0
var armor_pierce: float = 0.0

# --- Barracks fields ---
var block_count: int = 0
var blocker_hp: float = 0.0
var blocker_damage: float = 0.0
var blocker_attack_interval: float = 1.0
var block_radius: float = 24.0
var respawn_interval: float = 3.0

# Live blocker nodes (barracks only), managed by main.gd.
var blockers: Array = []


func setup(tid: String) -> void:
	type_id = tid
	level = 1
	invested = TowerDB.build_cost(tid)
	_apply_tier(1)


func is_barracks() -> bool:
	return type_id == "barracks"


func _apply_tier(lvl: int) -> void:
	level = lvl
	var s: Dictionary = TowerDB.tier_stats(type_id, lvl)
	damage = float(s.get("damage", 0.0))
	range = float(s.get("range", 0.0))
	fire_interval = float(s.get("fire_interval", 1.0))
	splash_radius = float(s.get("splash_radius", 0.0))
	slow_pct = float(s.get("slow_pct", 0.0))
	slow_duration = float(s.get("slow_duration", 0.0))
	armor_pierce = float(s.get("armor_pierce", 0.0))
	block_count = int(s.get("block_count", 0))
	blocker_hp = float(s.get("blocker_hp", 0.0))
	blocker_damage = float(s.get("blocker_damage", 0.0))
	blocker_attack_interval = float(s.get("blocker_attack_interval", 1.0))
	block_radius = float(s.get("block_radius", 0.0))
	respawn_interval = float(s.get("respawn_interval", 0.0))
	if not headless:
		queue_redraw()


## Move to `new_level` and record the gold paid for that upgrade.
func apply_upgrade(new_level: int, cost_paid: int) -> void:
	invested += cost_paid
	_apply_tier(new_level)


## Refund returned when sold: refund_fraction of total invested gold.
func sell_refund() -> int:
	return floori(float(invested) * TowerDB.refund_fraction(type_id))


func _draw() -> void:
	# Placeholder art only — real sprites come later.
	if is_barracks():
		draw_circle(Vector2.ZERO, 14.0, Color(0.55, 0.4, 0.25))
		draw_circle(Vector2.ZERO, 9.0, Color(0.75, 0.55, 0.3))
		for i in range(mini(block_count, 4)):
			draw_circle(Vector2(-9.0 + i * 6.0, 18.0), 2.5, Color(0.95, 0.85, 0.5))
	else:
		if range > 0.0:
			draw_arc(Vector2.ZERO, range, 0.0, TAU, 48, Color(0.3, 0.7, 1.0, 0.15), 1.0)
		draw_circle(Vector2.ZERO, 14.0, Color(0.25, 0.45, 0.7))
		draw_circle(Vector2.ZERO, 9.0, Color(0.5, 0.7, 0.9))
	for i in range(level):
		draw_circle(Vector2(-6.0 + i * 8.0, -18.0), 2.5, Color(1.0, 0.9, 0.3))
