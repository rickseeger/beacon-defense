class_name ArcherTower
extends Node2D

## Archer tower — shoots projectiles at enemies in range. Targeting and firing
## are driven by main.gd; this node only holds stats and draws placeholder art.

var range: float = 130.0
var damage: float = 20.0
var fire_interval: float = 0.6
var cooldown: float = 0.0
var level: int = 1


func setup(r: float, dmg: float, interval: float) -> void:
	range = r
	damage = dmg
	fire_interval = interval


func _draw() -> void:
	# range ring
	draw_arc(Vector2.ZERO, range, 0.0, TAU, 48, Color(0.3, 0.7, 1.0, 0.15), 1.0)
	# body
	draw_circle(Vector2.ZERO, 14.0, Color(0.25, 0.45, 0.7))
	draw_circle(Vector2.ZERO, 9.0, Color(0.5, 0.7, 0.9))
	# level pips
	for i in range(level):
		draw_circle(Vector2(-6.0 + i * 8.0, -18.0), 2.5, Color(1.0, 0.9, 0.3))
