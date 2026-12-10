extends SceneTree

## G29 headless test suite.
## Run: godot --headless --path . --script res://tests/test_runner.gd
## Proves: (a) enemies reach the core with no tower, (b) a placed archer kills
## enemies, (c) a full wave completes and increments the wave counter, and
## (d) the run ends when the core reaches zero.

const MainScript := preload("res://scripts/main.gd")

var checks: int = 0
var failures: int = 0
var dt: float = 0.05


func _process(_delta: float) -> bool:
	_run_all()
	if failures == 0:
		print("ALL TESTS PASSED (%d checks)" % checks)
		quit(0)
	else:
		print("TESTS FAILED: %d/%d checks failed" % [failures, checks])
		quit(1)
	return true


func _run_all() -> void:
	_test_a()
	_test_b()
	_test_c()
	_test_d()
	_test_e()


func _new_game() -> Node:
	var g: Node = MainScript.new()
	g.manual_step = true
	root.add_child(g)
	return g


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS: " + label)
	else:
		failures += 1
		print("  FAIL: " + label)


# (a) With no tower built, an enemy walks the full path and reaches the core,
#     costing the core HP.
func _test_a() -> void:
	print("TEST A: enemy reaches core when no tower is built")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	var hp_before: int = g.core_node.hp
	g.spawn_enemy()
	var steps := 0
	while g.total_leaks == 0 and steps < 20000:
		g.tick(dt)
		steps += 1
	_check(g.total_leaks == 1, "A: one enemy leaked (reached the core)")
	_check(g.core_node.hp == hp_before - g.LEAK_DAMAGE, "A: core HP decreased by leak damage")
	_check(g.total_kills == 0, "A: no kills with no tower")
	_check(g.state == g.STATE_PLAYING, "A: run still playing after a single leak")
	g.queue_free()


# (b) A placed archer shoots and kills an enemy, earning gold.
func _test_b() -> void:
	print("TEST B: a placed archer kills an enemy")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var gold_before: int = g.gold
	var t = g.place_tower(Vector2i(3, 2))
	_check(t != null, "B: tower placed on the grid")
	g.spawn_enemy()
	var steps := 0
	while g.total_kills == 0 and g.total_leaks == 0 and steps < 40000:
		g.tick(dt)
		steps += 1
	_check(g.total_kills >= 1, "B: tower killed at least one enemy")
	_check(g.total_leaks == 0, "B: no leak when the tower kills the enemy")
	_check(g.gold == gold_before - g.TOWER_COST + g.KILL_REWARD, "B: gold went down by tower cost then up by kill reward")
	g.queue_free()


# (c) A full wave completes and the wave counter increments.
func _test_c() -> void:
	print("TEST C: a full wave completes and increments the wave counter")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.total_waves = 2
	g.gold = 10000
	g.place_tower(Vector2i(3, 2))
	g.place_tower(Vector2i(9, 6))
	g.place_tower(Vector2i(15, 2))
	g.start_wave(1)
	var steps := 0
	while g.waves_completed < 1 and steps < 100000:
		g.tick(dt)
		steps += 1
	_check(g.waves_completed >= 1, "C: wave 1 completed")
	_check(g.wave == 2, "C: wave counter advanced to 2")
	g.queue_free()


# (e) A tower can be upgraded exactly once.
func _test_e() -> void:
	print("TEST E: a tower can be upgraded once")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var t = g.place_tower(Vector2i(5, 5))
	_check(t != null, "E: tower placed")
	var gold_after_place: int = g.gold
	var ok1: bool = g.upgrade_tower(t)
	_check(ok1, "E: first upgrade succeeds")
	_check(t.level == 2, "E: tower level is now 2")
	_check(g.gold == gold_after_place - g.UPGRADE_COST, "E: upgrade cost deducted")
	_check(t.damage > g.TOWER_DAMAGE, "E: upgraded tower deals more damage")
	var ok2: bool = g.upgrade_tower(t)
	_check(not ok2 and t.level == 2, "E: second upgrade is refused (level stays 2)")
	g.queue_free()


# (d) The run ends (game over) when the core reaches zero.
func _test_d() -> void:
	print("TEST D: run ends when core reaches zero")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.core_max_hp = 2
	g.core_node.max_hp = 2
	g.core_node.hp = 2
	for i in range(3):
		g.spawn_enemy()
	var steps := 0
	while g.state != g.STATE_GAME_OVER and steps < 40000:
		g.tick(dt)
		steps += 1
	_check(g.state == g.STATE_GAME_OVER, "D: state is GAME_OVER after core reaches zero")
	g.queue_free()
