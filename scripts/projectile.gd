class_name Projectile
extends Node2D

## Projectile — homes toward its target enemy. On arrival it invokes
## `on_impact(position)`; the game controller resolves damage (splash, armor
## pierce, slow) and kill accounting there. Fizzles if the target is gone.
## Splash/pierce/slow live on the tower; this node is a thin carrier.

var target: Enemy = null
var speed: float = 300.0
var on_impact: Callable = Callable()


## Returns true when the projectile should be removed (hit or fizzled).
func advance(delta: float) -> bool:
	if target == null or not is_instance_valid(target) or not target.alive:
		return true
	var dir: Vector2 = target.global_position - global_position
	var dist: float = dir.length()
	var step: float = speed * delta
	if dist <= step + 6.0:
		if on_impact.is_valid():
			on_impact.call(global_position)
		return true
	global_position += dir.normalized() * step
	return false


func _draw() -> void:
	draw_line(Vector2(-6.0, 0.0), Vector2(6.0, 0.0), Color(0.9, 0.85, 0.4), 2.0)
	draw_circle(Vector2(6.0, 0.0), 2.0, Color(0.9, 0.85, 0.4))
