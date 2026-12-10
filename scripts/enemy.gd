class_name Enemy
extends Node2D

## Enemy — walks a baked path curve from spawn to the core. Logic is driven
## externally by main.gd (no _process) so simulation is fully deterministic.
##
## Added for the four-tower node: armor (physical damage reduction, ignored by
## armor-piercing mage hits), a slow effect (movement speed multiplier), a
## `blocked` flag set by barracks blockers to pause movement, and contact attack
## stats used while fighting a blocker.

var hp: float = 0.0
var max_hp: float = 0.0
var speed: float = 0.0
var travelled: float = 0.0
var path_length: float = 0.0
var alive: bool = true
var curve: Curve2D = null

var armor: float = 0.0

var slow_factor: float = 1.0
var slow_remaining: float = 0.0

var blocked: bool = false

var attack_damage: float = 6.0
var attack_interval: float = 1.0
var attack_cooldown: float = 0.0


func setup(c: Curve2D, spd: float, h: float, armor_value: float = 0.0) -> void:
	curve = c
	speed = spd
	hp = h
	max_hp = h
	armor = armor_value
	travelled = 0.0
	path_length = curve.get_baked_length()
	position = curve.sample_baked(0.0)
	blocked = false
	slow_factor = 1.0
	slow_remaining = 0.0


## Advance along the path. Blocked enemies do not move. Returns true when the
## end of the path was reached.
func advance(delta: float) -> bool:
	if blocked:
		return false
	if slow_remaining > 0.0:
		slow_remaining -= delta
		if slow_remaining <= 0.0:
			slow_remaining = 0.0
			slow_factor = 1.0
	travelled += speed * slow_factor * delta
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


func _draw() -> void:
	draw_circle(Vector2.ZERO, 8.0, Color(0.85, 0.25, 0.2))
	draw_circle(Vector2.ZERO, 5.0, Color(0.6, 0.15, 0.12))
	if max_hp > 0.0:
		var ratio: float = clampf(hp / max_hp, 0.0, 1.0)
		draw_rect(Rect2(-10.0, -16.0, 20.0, 3.0), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(-10.0, -16.0, 20.0 * ratio, 3.0), Color(0.3, 0.9, 0.3))
