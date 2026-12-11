class_name Enemy
extends Node2D

## Enemy — a member of the void horde marching on the crystal core.
##
## Ground enemies walk a baked path curve from spawn to the core; flying enemies
## ignore the path and fly in a straight line from spawn to the core. Logic is
## driven externally by main.gd (no _process) so simulation is fully
## deterministic.
##
## Roles live in EnemyDB (scripts/enemy_db.gd). `setup_role` configures an enemy
## from its roster entry; `setup` remains for callers that build an enemy from
## raw numbers (tests, screenshot tool). Armor reduces incoming physical damage
## (ignored by armor-pierce hits); a slow effect multiplies movement speed; a
## `blocked` flag set by barracks blockers pauses movement; contact attack stats
## are used while fighting a blocker.

var enemy_type: String = "grunt"
var hp: float = 0.0
var max_hp: float = 0.0
var speed: float = 0.0
var travelled: float = 0.0
var path_length: float = 0.0
var alive: bool = true
var curve: Curve2D = null

var armor: float = 0.0
var air: bool = false
var core_damage: int = 1
var kill_reward: int = 10

var slow_factor: float = 1.0
var slow_remaining: float = 0.0

var blocked: bool = false

# Set by the game controller in headless sim mode; suppresses texture load/redraw.
var headless: bool = false

# AI-painted sprite (grimdark storybook, see art/CHARACTER_SHEET.md).
var _texture: Texture2D = null

var attack_damage: float = 6.0
var attack_interval: float = 1.0
var attack_cooldown: float = 0.0

# Flight (air only): straight line from the path's spawn to the path's end (core).
var flight_start: Vector2 = Vector2.ZERO
var flight_end: Vector2 = Vector2.ZERO
var flight_length: float = 0.0


func _reset_path() -> void:
	if curve == null:
		path_length = 0.0
		flight_length = 0.0
		return
	path_length = curve.get_baked_length()
	flight_start = curve.sample_baked(0.0)
	flight_end = curve.sample_baked(path_length)
	flight_length = flight_start.distance_to(flight_end)
	travelled = 0.0
	position = curve.sample_baked(0.0)
	blocked = false
	slow_factor = 1.0
	slow_remaining = 0.0


## Raw setup (legacy): explicit speed/hp/armor, ground enemy. Used by tests and
## the screenshot tool that build enemies from bare numbers.
func setup(c: Curve2D, spd: float, h: float, armor_value: float = 0.0) -> void:
	curve = c
	speed = spd
	hp = h
	max_hp = h
	armor = armor_value
	air = false
	core_damage = 1
	kill_reward = 10
	enemy_type = "grunt"
	_reset_path()


## Configure from the roster: stats and behavior flags come from EnemyDB.
func setup_role(type_id: String, c: Curve2D) -> void:
	enemy_type = type_id
	curve = c
	var s: Dictionary = EnemyDB.stats(type_id)
	speed = float(s["speed"])
	hp = float(s["hp"])
	max_hp = hp
	armor = float(s["armor"])
	air = bool(s["air"])
	core_damage = int(s["core_damage"])
	kill_reward = int(s["kill_reward"])
	_reset_path()


## Advance. Blocked enemies do not move. Flying enemies fly straight toward the
## core (ignoring the path); ground enemies follow the baked curve. Returns true
## when the enemy reached the core (leaks).
func advance(delta: float) -> bool:
	if blocked:
		return false
	if slow_remaining > 0.0:
		slow_remaining -= delta
		if slow_remaining <= 0.0:
			slow_remaining = 0.0
			slow_factor = 1.0
	travelled += speed * slow_factor * delta
	if air:
		if flight_length <= 0.0 or travelled >= flight_length:
			travelled = flight_length
			position = flight_end
			return true
		position = flight_start.lerp(flight_end, travelled / flight_length)
		return false
	if travelled >= path_length:
		travelled = path_length
		position = curve.sample_baked(path_length)
		return true
	position = curve.sample_baked(travelled)
	return false


## Apply damage. `pierce` (0..1) is the fraction of armor ignored, so 1.0 means
## the hit ignores armor entirely. Returns true if this hit was lethal.
func take_damage(d: float, pierce: float = 0.0) -> bool:
	if not alive:
		return false
	var effective: float = d
	if armor > 0.0 and d > 0.0:
		var reduced: float = d - armor * (1.0 - pierce)
		effective = maxf(reduced, 1.0)
	hp -= effective
	if not headless:
		queue_redraw()
	if hp <= 0.0:
		hp = 0.0
		alive = false
		return true
	return false


## Apply a slow effect: multiply movement speed by (1 - pct). The strongest
## (lowest factor) currently active slow wins; durations extend.
func apply_slow(pct: float, duration: float) -> void:
	var factor: float = clampf(1.0 - pct, 0.1, 1.0)
	slow_factor = minf(slow_factor, factor)
	slow_remaining = maxf(slow_remaining, duration)


func _ready() -> void:
	if not headless:
		_texture = load("res://art/enemies/" + enemy_type + ".png")


func _draw() -> void:
	# AI-painted grimdark storybook sprite (see art/CHARACTER_SHEET.md).
	var half: float = 24.0 if air else 20.0
	if _texture != null:
		draw_texture_rect(_texture, Rect2(Vector2(-half, -half), Vector2(half * 2.0, half * 2.0)), false)
	else:
		draw_circle(Vector2.ZERO, 8.0, Color(0.85, 0.25, 0.2))
		draw_circle(Vector2.ZERO, 5.0, Color(0.6, 0.15, 0.12))
	if max_hp > 0.0:
		var ratio: float = clampf(hp / max_hp, 0.0, 1.0)
		draw_rect(Rect2(-12.0, -half - 7.0, 24.0, 3.0), Color(0.12, 0.12, 0.14))
		draw_rect(Rect2(-12.0, -half - 7.0, 24.0 * ratio, 3.0), Color(0.85, 0.3, 0.25))
