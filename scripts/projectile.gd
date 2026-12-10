class_name Arrow
extends Node2D

## Projectile — homes toward its target enemy. On impact it applies damage and
## sets did_kill when the hit was lethal. Fizzles if the target is gone.

var target: Enemy = null
var speed: float = 300.0
var damage: float = 20.0
var did_kill: bool = false


## Returns true when the arrow should be removed (hit or fizzled).
func advance(delta: float) -> bool:
	if target == null or not is_instance_valid(target) or not target.alive:
		return true
	var dir: Vector2 = target.global_position - global_position
	var dist: float = dir.length()
	var step: float = speed * delta
	if dist <= step + 6.0:
		did_kill = target.take_damage(damage)
		return true
	global_position += dir.normalized() * step
	return false


func _draw() -> void:
	draw_line(Vector2(-6.0, 0.0), Vector2(6.0, 0.0), Color(0.9, 0.85, 0.4), 2.0)
	draw_circle(Vector2(6.0, 0.0), 2.0, Color(0.9, 0.85, 0.4))
