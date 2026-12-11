class_name Blocker
extends Node2D

## Blocker — a barracks soldier. Spawned by main.gd near its barracks tower.
## Each tick it engages (blocks) the nearest unblocked enemy within
## `block_radius`, setting that enemy's `blocked` flag so it stops advancing,
## and deals `damage` on its own attack cadence. The engaged enemy fights back,
## dealing `attack_damage` on its own cadence; when the blocker's HP hits zero it
## dies and respawns after `respawn_interval` (so blockers never stall forever).

var hp: float = 0.0
var max_hp: float = 0.0
var damage: float = 0.0
var attack_interval: float = 1.0
var block_radius: float = 24.0
var respawn_interval: float = 3.0
var respawn_timer: float = 0.0
var alive: bool = true
var attack_cooldown: float = 0.0
var engaged: Enemy = null

# Set by the game controller in headless sim mode; suppresses texture load/redraw.
var headless: bool = false

# AI-painted soldier (grimdark storybook, see art/CHARACTER_SHEET.md).
var _texture: Texture2D = null


func setup(h: float, dmg: float, atk_interval: float, radius: float) -> void:
	max_hp = h
	hp = h
	damage = dmg
	attack_interval = atk_interval
	block_radius = radius


## Returns the enemy this blocker is currently blocking (or null).
func update(delta: float, enemies: Array) -> Enemy:
	if not alive:
		respawn_timer -= delta
		if respawn_timer <= 0.0:
			hp = max_hp
			alive = true
		engaged = null
		return null
	engaged = _find_target(enemies)
	if engaged == null:
		return null
	engaged.blocked = true
	# Blocker attacks the enemy.
	attack_cooldown -= delta
	if attack_cooldown <= 0.0:
		engaged.take_damage(damage, 0.0)
		attack_cooldown = attack_interval
	# The engaged enemy fights back. Capture the enemy's counterattack stats
	# BEFORE dealing the return hit: a lethal counterattack kills this blocker
	# and clears `engaged` (see take_damage), so re-reading `engaged` afterwards
	# would dereference null.
	engaged.attack_cooldown -= delta
	if engaged.attack_cooldown <= 0.0:
		var counter_damage: float = engaged.attack_damage
		var counter_interval: float = engaged.attack_interval
		take_damage(counter_damage)
		if not alive:
			return null
		engaged.attack_cooldown = counter_interval
	return engaged


func take_damage(d: float) -> void:
	if not alive:
		return
	hp -= d
	if not headless:
		queue_redraw()
	if hp <= 0.0:
		hp = 0.0
		alive = false
		respawn_timer = respawn_interval
		engaged = null


func _find_target(enemies: Array) -> Enemy:
	var best: Enemy = null
	var best_d: float = INF
	for e in enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		if e.air:
			continue
		if e.blocked:
			continue
		var d: float = e.position.distance_to(global_position)
		if d <= block_radius and d < best_d:
			best = e
			best_d = d
	return best


func _ready() -> void:
	if not headless:
		_texture = load("res://art/blocker/soldier.png")


func _draw() -> void:
	# AI-painted grimdark soldier (see art/CHARACTER_SHEET.md).
	if _texture != null:
		draw_texture_rect(_texture, Rect2(Vector2(-16.0, -16.0), Vector2(32.0, 32.0)), false)
	else:
		var col: Color = Color(0.55, 0.45, 0.3) if alive else Color(0.35, 0.3, 0.25)
		draw_circle(Vector2.ZERO, 7.0, col)
	draw_rect(Rect2(-8.0, -22.0, 16.0, 2.0), Color(0.12, 0.12, 0.14))
	if max_hp > 0.0:
		var ratio: float = clampf(hp / max_hp, 0.0, 1.0)
		draw_rect(Rect2(-8.0, -22.0, 16.0 * ratio, 2.0), Color(0.85, 0.3, 0.25))
