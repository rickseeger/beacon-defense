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

# AI-painted crystal beacon (grimdark storybook, see art/CHARACTER_SHEET.md).
var _texture: Texture2D = null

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


func _ready() -> void:
	if not headless:
		_texture = load("res://art/core.png")


func _draw() -> void:
	# AI-painted crystal beacon (see art/CHARACTER_SHEET.md).
	var ratio: float = 1.0
	if max_hp > 0:
		ratio = clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var glow: Color = Color(0.55, 0.85, 1.0).lerp(Color(0.35, 0.2, 0.5), 1.0 - ratio)
	draw_circle(Vector2.ZERO, 26.0, Color(glow.r, glow.g, glow.b, 0.28))
	if _texture != null:
		draw_texture_rect(_texture, Rect2(Vector2(-34.0, -34.0), Vector2(68.0, 68.0)), false)
	else:
		draw_colored_polygon(PackedVector2Array([
			Vector2(0, -18), Vector2(13, 0), Vector2(0, 18), Vector2(-13, 0)
		]), glow)
