class_name CrystalCore
extends Node2D

## Crystal beacon core — the thing enemies are trying to reach. Takes damage
## when an enemy leaks; emits destroyed when hp reaches zero.

signal destroyed

var hp: int = 20
var max_hp: int = 20

## Set by the game controller in headless sim mode; suppresses queue_redraw so
## long batches do not fill the deferred message queue.
var headless: bool = false

# Guards the destroyed signal so it fires exactly once — the moment the core
# reaches zero — even if further damage arrives in the same tick.
var _destroyed: bool = false


func take_damage(d: int) -> void:
	if _destroyed:
		return
	hp -= d
	if hp < 0:
		hp = 0
	if hp <= 0:
		_destroyed = true
		destroyed.emit()
	if not headless:
		queue_redraw()


func _draw() -> void:
	var ratio: float = 1.0
	if max_hp > 0:
		ratio = clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var col: Color = Color(0.55, 0.85, 1.0).lerp(Color(0.35, 0.2, 0.5), 1.0 - ratio)
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, -18), Vector2(13, 0), Vector2(0, 18), Vector2(-13, 0)
	]), col)
	draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 40, Color(0.55, 0.85, 1.0, 0.35), 1.0)
