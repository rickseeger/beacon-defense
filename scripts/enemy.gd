class_name Enemy
extends Node2D

## Enemy — walks a baked path curve from spawn to the core. Logic is driven
## externally by main.gd (no _process) so simulation is fully deterministic.

var hp: float = 0.0
var max_hp: float = 0.0
var speed: float = 0.0
var travelled: float = 0.0
var path_length: float = 0.0
var alive: bool = true
var curve: Curve2D = null


func setup(c: Curve2D, spd: float, h: float) -> void:
	curve = c
	speed = spd
	hp = h
	max_hp = h
	travelled = 0.0
	path_length = curve.get_baked_length()
	position = curve.sample_baked(0.0)


## Advance along the path. Returns true when the end of the path was reached.
func advance(delta: float) -> bool:
	travelled += speed * delta
	if travelled >= path_length:
		travelled = path_length
		position = curve.sample_baked(path_length)
		return true
	position = curve.sample_baked(travelled)
	return false


## Apply damage. Returns true if this hit was lethal.
func take_damage(d: float) -> bool:
	if not alive:
		return false
	hp -= d
	if hp <= 0.0:
		hp = 0.0
		alive = false
		return true
	return false


func _draw() -> void:
	draw_circle(Vector2.ZERO, 8.0, Color(0.85, 0.25, 0.2))
	draw_circle(Vector2.ZERO, 5.0, Color(0.6, 0.15, 0.12))
	if max_hp > 0.0:
		var ratio: float = clampf(hp / max_hp, 0.0, 1.0)
		draw_rect(Rect2(-10.0, -16.0, 20.0, 3.0), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(-10.0, -16.0, 20.0 * ratio, 3.0), Color(0.3, 0.9, 0.3))
