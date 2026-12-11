extends SceneTree

## G29 Beacon Defense — headless test suite.
## Run: godot --headless --path . --script res://tests/test_runner.gd
##
## Covers the four tower types as pure headless game logic:
##   - build, three-tier upgrade (stats change), and sell refund fraction
##   - archer: single-target ranged
##   - mage: armor-piercing splash
##   - artillery: slow-fire, high-damage AoE with a slow effect
##   - barracks: spawns blockers that stop an enemy
## plus the node1 regression tests (path leak, kill economy, waves, game over)
## and the node4 game-loop tests (escalating waves, wave-clear income, and the
## exact core-life end-run condition).

const MainScript := preload("res://scripts/main.gd")
const EnemyScript := preload("res://scripts/enemy.gd")
const TowerDBScript := preload("res://scripts/tower_db.gd")
const EnemyDBScript := preload("res://scripts/enemy_db.gd")
const WaveDBScript := preload("res://scripts/wave_db.gd")

var checks: int = 0
var failures: int = 0
var dt: float = 0.05

var _fires: int = 0


func _on_fire() -> void:
	_fires += 1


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
	test_path_leak()
	test_archer_kill_economy()
	test_wave_completion()
	test_game_over()
	test_archer_single_target()
	test_armor_pierce_math()
	test_slow_math()
	test_mage_armor_pierce_splash()
	test_artillery_aoe_slow_fire()
	test_fire_rate_comparison()
	test_barracks_block()
	test_build_upgrade_sell_refund()
	test_enemy_roster_stats()
	test_setup_role_wiring()
	test_armored_reduces_damage()
	test_flying_ignores_blockers()
	test_flying_targeting()
	test_flying_splash_filter()
	test_boss_spawns_only_at_milestones()
	test_boss_spawns_in_wave()
	test_wave_composition_defined()
	test_waves_escalate_density()
	test_waves_escalate_strength()
	test_wave_clear_income_defined()
	test_wave_clear_income_credited()
	test_kill_and_wave_clear_income_sum()
	test_core_ends_run_exactly_at_zero()
	test_hud_structure()
	test_hud_labels_track_state()
	test_hud_build_control_reaches_economy()
	test_hud_upgrade_sell_controls()
	test_hud_unified_input_translation()
	test_hud_update_wiring()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _new_game() -> Node:
	var g: Node = MainScript.new()
	g.manual_step = true
	root.add_child(g)
	return g


## Create an enemy at a fixed path distance (travelled), optionally stationary.
func _place_enemy(g: Node, travelled: float, hp: float, armor: float = 0.0, spd: float = 0.0):
	var e = EnemyScript.new()
	e.setup(g.curve, spd, hp, armor)
	e.travelled = travelled
	e.position = g.curve.sample_baked(travelled)
	g.add_child(e)
	g.enemies.append(e)
	return e


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS: " + label)
	else:
		failures += 1
		print("  FAIL: " + label)


# ---------------------------------------------------------------------------
# node1 regression tests
# ---------------------------------------------------------------------------

func test_path_leak() -> void:
	print("TEST: enemy reaches core when no tower is built")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	var hp_before: int = g.core_node.hp
	g.spawn_enemy()
	var steps := 0
	while g.total_leaks == 0 and steps < 20000:
		g.tick(dt)
		steps += 1
	_check(g.total_leaks == 1, "one enemy leaked (reached the core)")
	_check(g.core_node.hp == hp_before - EnemyDBScript.core_damage("grunt"), "core HP decreased by leak damage")
	_check(g.total_kills == 0, "no kills with no tower")
	g.queue_free()


func test_archer_kill_economy() -> void:
	print("TEST: a placed archer kills an enemy and earns gold")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var gold_before: int = g.gold
	var t = g.place_tower(Vector2i(3, 2), "archer")
	_check(t != null, "archer placed on the grid")
	g.spawn_enemy()
	var steps := 0
	while g.total_kills == 0 and g.total_leaks == 0 and steps < 40000:
		g.tick(dt)
		steps += 1
	_check(g.total_kills >= 1, "archer killed at least one enemy")
	_check(g.total_leaks == 0, "no leak when the archer kills the enemy")
	_check(g.gold == gold_before - TowerDBScript.build_cost("archer") + EnemyDBScript.kill_reward("grunt"), "gold: -build cost then +kill reward")
	g.queue_free()


func test_wave_completion() -> void:
	print("TEST: a full wave completes and increments the wave counter")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.total_waves = 2
	g.gold = 10000
	g.place_tower(Vector2i(3, 2), "archer")
	g.place_tower(Vector2i(9, 6), "archer")
	g.place_tower(Vector2i(15, 2), "archer")
	g.start_wave(1)
	var steps := 0
	while g.waves_completed < 1 and steps < 100000:
		g.tick(dt)
		steps += 1
	_check(g.waves_completed >= 1, "wave 1 completed")
	_check(g.wave == 2, "wave counter advanced to 2")
	g.queue_free()


func test_game_over() -> void:
	print("TEST: run ends when the core reaches zero")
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
	_check(g.state == g.STATE_GAME_OVER, "state is GAME_OVER after core reaches zero")
	g.queue_free()


# ---------------------------------------------------------------------------
# Archer: single-target
# ---------------------------------------------------------------------------

func test_archer_single_target() -> void:
	print("TEST: archer hits exactly one target (no splash)")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var t = g.place_tower(Vector2i(3, 2), "archer")
	_check(t != null, "archer placed")
	# Two stationary enemies, both in range; nearest is the one at the tower.
	var near = _place_enemy(g, 200.0, 30.0, 0.0, 0.0)  # (140,100) — distance 0
	var far = _place_enemy(g, 180.0, 30.0, 0.0, 0.0)   # (140,80) — distance 20
	for i in range(5):
		g.tick(dt)
	_check(near.hp < 30.0, "nearest enemy took damage")
	_check(far.hp == 30.0, "second enemy in range was NOT hit (single-target)")
	_check(g.total_kills == 0, "no kill from a single 20-damage hit on 30 hp")
	g.queue_free()


# ---------------------------------------------------------------------------
# Mage: armor-piercing splash
# ---------------------------------------------------------------------------

func test_armor_pierce_math() -> void:
	print("TEST: armor reduction is ignored by armor-pierce")
	var e = EnemyScript.new()
	e.hp = 100.0
	e.alive = true
	e.armor = 10.0
	e.take_damage(20.0, 0.0)
	_check(e.hp == 90.0, "pierce 0: 20 dmg vs 10 armor -> 10 dmg")
	e.hp = 100.0
	e.alive = true
	e.take_damage(30.0, 1.0)
	_check(e.hp == 70.0, "pierce 1: 30 dmg ignores armor -> 30 dmg")
	_check(float(TowerDBScript.tier_stats("mage", 1)["armor_pierce"]) == 1.0, "mage tier1 armor_pierce == 1.0")
	_check(float(TowerDBScript.tier_stats("archer", 1)["armor_pierce"]) == 0.0, "archer tier1 armor_pierce == 0.0")
	e.free()


func test_mage_armor_pierce_splash() -> void:
	print("TEST: mage ignores armor and splashes multiple targets")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var t = g.place_tower(Vector2i(3, 2), "mage")
	_check(t != null, "mage placed")
	# Three armored enemies clustered within splash radius; hp 60, armor 10.
	var a = _place_enemy(g, 170.0, 60.0, 10.0, 0.0)  # (140,70)
	var b = _place_enemy(g, 180.0, 60.0, 10.0, 0.0)  # (140,80)
	var c = _place_enemy(g, 200.0, 60.0, 10.0, 0.0)  # (140,100) nearest
	for i in range(5):
		g.tick(dt)
	# Mage tier1: 30 damage, pierce 1.0 -> full 30 through armor, splash all three.
	_check(a.hp == 30.0, "mage splash hit enemy A (30 dmg through armor)")
	_check(b.hp == 30.0, "mage splash hit enemy B (30 dmg through armor)")
	_check(c.hp == 30.0, "mage splash hit enemy C (30 dmg through armor)")
	g.queue_free()


# ---------------------------------------------------------------------------
# Artillery: slow-fire, high-damage AoE
# ---------------------------------------------------------------------------

func test_slow_math() -> void:
	print("TEST: slow effect multiplies movement speed")
	var e = EnemyScript.new()
	e.speed = 60.0
	e.slow_factor = 1.0
	e.apply_slow(0.2, 0.8)
	_check(absf(e.slow_factor - 0.8) < 0.0001, "slow pct 0.2 -> speed factor 0.8")
	e.free()


func test_artillery_aoe_slow_fire() -> void:
	print("TEST: artillery deals AoE to multiple targets with slow fire rate")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var t = g.place_tower(Vector2i(3, 2), "artillery")
	_check(t != null, "artillery placed")
	_check(float(TowerDBScript.tier_stats("artillery", 1)["fire_interval"]) > float(TowerDBScript.tier_stats("archer", 1)["fire_interval"]), "artillery fire_interval is slower than archer")
	# Three clustered stationary enemies, hp 200 so one 60-dmg hit does not kill.
	var a = _place_enemy(g, 170.0, 200.0, 0.0, 0.0)
	var b = _place_enemy(g, 180.0, 200.0, 0.0, 0.0)
	var c = _place_enemy(g, 200.0, 200.0, 0.0, 0.0)
	for i in range(5):
		g.tick(dt)
	# Artillery tier1: 60 damage, splash 70 -> all three hit (200 -> 140).
	_check(a.hp == 140.0, "artillery AoE hit enemy A (60 dmg)")
	_check(b.hp == 140.0, "artillery AoE hit enemy B (60 dmg)")
	_check(c.hp == 140.0, "artillery AoE hit enemy C (60 dmg)")
	_check(a.slow_factor < 1.0 and b.slow_factor < 1.0 and c.slow_factor < 1.0, "artillery splash applied slow to all targets")
	g.queue_free()


func test_fire_rate_comparison() -> void:
	print("TEST: artillery fires slower than archer (behavioral)")
	var artillery_fires: int = _count_fires("artillery", 3.0)
	var archer_fires: int = _count_fires("archer", 3.0)
	_check(artillery_fires < archer_fires, "artillery fired fewer times than archer over 3.0s (%d vs %d)" % [artillery_fires, archer_fires])
	_check(artillery_fires <= 3, "artillery fired at most 3 times over 3.0s (1.6s interval)")


func _count_fires(type_id: String, seconds: float) -> int:
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	g.place_tower(Vector2i(3, 2), type_id)
	_place_enemy(g, 200.0, 100000.0, 0.0, 0.0)  # stationary, huge hp, in range
	_fires = 0
	g.tower_fired.connect(_on_fire)
	var steps := int(seconds / dt)
	for i in range(steps):
		g.tick(dt)
	var n: int = _fires
	g.tower_fired.disconnect(_on_fire)
	g.queue_free()
	return n


# ---------------------------------------------------------------------------
# Barracks: blockers stop an enemy
# ---------------------------------------------------------------------------

func test_barracks_block() -> void:
	print("TEST: barracks spawns blockers that stop an enemy")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var b = g.place_tower(Vector2i(1, 4), "barracks")
	_check(b != null, "barracks placed")
	_check(b.blockers.size() == 2, "barracks spawned 2 blockers at tier 1")
	# A moving enemy approaching the blockers on the path (segment x=60).
	var e = _place_enemy(g, 330.0, 100.0, 0.0, 60.0)
	var blocked_seen := false
	var travelled_when_blocked := -1.0
	for i in range(2000):
		g.tick(dt)
		if e.blocked:
			blocked_seen = true
			travelled_when_blocked = e.travelled
			break
	_check(blocked_seen, "moving enemy was blocked by a blocker")
	var stayed := true
	for i in range(20):
		g.tick(dt)
		if not e.blocked:
			stayed = false
			break
	_check(stayed, "enemy stayed stopped while the blocker was alive")
	_check(absf(e.travelled - travelled_when_blocked) < 0.001, "enemy did not advance while blocked")
	_check(e.hp < 100.0, "blocker dealt damage to the blocked enemy")
	g.queue_free()


# ---------------------------------------------------------------------------
# Build / upgrade / sell / refund for every tower type
# ---------------------------------------------------------------------------

func _power(t) -> float:
	if t.is_barracks():
		return float(t.block_count)
	return t.damage


func test_build_upgrade_sell_refund() -> void:
	print("TEST: build, three-tier upgrade, and sell refund for all four types")
	for type_id in TowerDBScript.types():
		var g = _new_game()
		g.state = g.STATE_PLAYING
		g.gold = 10000
		var cell := Vector2i(5, 5)
		var t = g.place_tower(cell, type_id)
		_check(t != null, "%s: built" % type_id)
		_check(t.level == 1, "%s: starts at tier 1" % type_id)
		_check(g.gold == 10000 - TowerDBScript.build_cost(type_id), "%s: build cost deducted" % type_id)

		var p1: float = _power(t)
		var interval1: float = t.fire_interval

		var ok2: bool = g.upgrade_tower(t)
		_check(ok2, "%s: tier1->2 upgrade ok" % type_id)
		_check(t.level == 2, "%s: level is 2" % type_id)
		var p2: float = _power(t)
		_check(p2 > p1, "%s: tier2 stats differ from tier1 (power up)" % type_id)

		var ok3: bool = g.upgrade_tower(t)
		_check(ok3, "%s: tier2->3 upgrade ok" % type_id)
		_check(t.level == 3, "%s: level is 3" % type_id)
		var p3: float = _power(t)
		_check(p3 > p2, "%s: tier3 stats differ from tier2 (power up)" % type_id)
		if not t.is_barracks():
			_check(t.fire_interval < interval1, "%s: fire rate improves (interval down) at tier 3" % type_id)

		var ok4: bool = g.upgrade_tower(t)
		_check(not ok4 and t.level == 3, "%s: 4th upgrade refused (3 tiers max)" % type_id)

		var invested: int = TowerDBScript.build_cost(type_id) + TowerDBScript.upgrade_cost(type_id, 1) + TowerDBScript.upgrade_cost(type_id, 2)
		var expected_refund: int = floori(float(invested) * TowerDBScript.refund_fraction(type_id))
		var gold_before_sell: int = g.gold
		var refund: int = g.sell_tower(t)
		_check(refund == expected_refund, "%s: refund == floor(invested * refund_fraction)" % type_id)
		_check(g.gold == gold_before_sell + refund, "%s: refund credited to gold" % type_id)
		_check(not g.towers.has(t), "%s: tower removed from towers list" % type_id)
		_check(not g.grid_occupied.values().has(t), "%s: tower freed from grid" % type_id)
		g.queue_free()

	# Base-case sell (no upgrades) to pin the documented fraction.
	var g2 = _new_game()
	g2.state = g2.STATE_PLAYING
	g2.gold = 1000
	var t2 = g2.place_tower(Vector2i(5, 5), "archer")
	var base_refund: int = g2.sell_tower(t2)
	_check(base_refund == floori(float(TowerDBScript.build_cost("archer")) * TowerDBScript.refund_fraction("archer")), "un-upgraded sell returns the documented fraction")
	g2.queue_free()


# ---------------------------------------------------------------------------
# Enemy roster (node 3)
# ---------------------------------------------------------------------------

func test_enemy_roster_stats() -> void:
	print("TEST: five enemy roles exist with distinct stats")
	var types: Array = EnemyDBScript.types()
	_check(types.size() == 5, "roster has 5 roles")
	for t in ["grunt", "fast", "armored", "flying", "boss"]:
		_check(EnemyDBScript.has_type(t), "roster includes '%s'" % t)
	# Distinct (hp, speed, armor) triples across all five roles.
	var seen: Dictionary = {}
	var distinct := true
	for t in types:
		var key: String = "%s/%s/%s" % [EnemyDBScript.hp(t), EnemyDBScript.speed(t), EnemyDBScript.armor(t)]
		if seen.has(key):
			distinct = false
		seen[key] = true
	_check(distinct, "all five roles have distinct (hp, speed, armor) stats")
	# Role-distinct relationships.
	_check(EnemyDBScript.hp("fast") < EnemyDBScript.hp("grunt"), "fast has lower HP than grunt")
	_check(EnemyDBScript.speed("fast") > EnemyDBScript.speed("grunt"), "fast has higher speed than grunt")
	_check(EnemyDBScript.hp("armored") > EnemyDBScript.hp("grunt"), "armored has higher HP than grunt")
	_check(EnemyDBScript.armor("armored") > 0.0, "armored has positive armor")
	_check(EnemyDBScript.is_air("flying"), "flying is air")
	_check(not EnemyDBScript.is_air("grunt"), "grunt is ground")
	_check(EnemyDBScript.hp("boss") > 10.0 * EnemyDBScript.hp("grunt"), "boss has very high HP (>10x grunt)")
	_check(EnemyDBScript.core_damage("boss") > EnemyDBScript.core_damage("grunt"), "boss deals more core damage on leak")


func test_setup_role_wiring() -> void:
	print("TEST: setup_role wires each enemy's stats and flags from EnemyDB")
	var g = _new_game()
	for type_id in EnemyDBScript.types():
		g.spawn_enemy(type_id)
		var e = g.enemies.back()
		_check(e.enemy_type == type_id, "%s: enemy_type set" % type_id)
		_check(e.hp == EnemyDBScript.hp(type_id), "%s: hp matches DB" % type_id)
		_check(e.speed == EnemyDBScript.speed(type_id), "%s: speed matches DB" % type_id)
		_check(e.armor == EnemyDBScript.armor(type_id), "%s: armor matches DB" % type_id)
		_check(e.core_damage == EnemyDBScript.core_damage(type_id), "%s: core_damage matches DB" % type_id)
		_check(e.kill_reward == EnemyDBScript.kill_reward(type_id), "%s: kill_reward matches DB" % type_id)
		_check(e.air == EnemyDBScript.is_air(type_id), "%s: air flag matches DB" % type_id)
	g.queue_free()


func test_armored_reduces_damage() -> void:
	print("TEST: armored enemies take reduced incoming damage")
	var g = _new_game()
	var grunt = EnemyScript.new()
	grunt.setup_role("grunt", g.curve)
	g.add_child(grunt)
	var armored = EnemyScript.new()
	armored.setup_role("armored", g.curve)
	g.add_child(armored)
	grunt.take_damage(20.0, 0.0)
	armored.take_damage(20.0, 0.0)
	_check(grunt.hp == 10.0, "grunt: 20 dmg, 0 armor -> 10 hp left")
	var armored_armor: float = EnemyDBScript.armor("armored")
	var expected_hp: float = EnemyDBScript.hp("armored") - (20.0 - armored_armor)
	_check(armored.hp == expected_hp, "armored: 20 dmg reduced by %.1f armor -> %.1f hp left" % [armored_armor, expected_hp])
	_check(armored.hp > grunt.hp, "armored lost less health than grunt for the same hit")
	g.queue_free()


func test_flying_ignores_blockers() -> void:
	print("TEST: flying enemies ignore barracks blockers")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var b = g.place_tower(Vector2i(1, 4), "barracks")
	_check(b != null, "barracks placed")
	var fly = g.spawn_enemy("flying")
	fly.position = b.position
	var grunt = g.spawn_enemy("grunt")
	grunt.position = b.position
	var flying_was_blocked := false
	var ground_was_blocked := false
	for i in range(20):
		g.tick(dt)
		if is_instance_valid(fly) and fly.blocked:
			flying_was_blocked = true
		if is_instance_valid(grunt) and grunt.blocked:
			ground_was_blocked = true
	_check(not flying_was_blocked, "flying enemy was never blocked")
	_check(ground_was_blocked, "ground enemy at the same spot was blocked")
	g.queue_free()


func test_flying_targeting() -> void:
	print("TEST: only air-capable towers target flying enemies")
	_check(TowerDBScript.targets_air("archer"), "archer targets air")
	_check(TowerDBScript.targets_air("mage"), "mage targets air")
	_check(not TowerDBScript.targets_air("artillery"), "artillery does not target air")
	_check(not TowerDBScript.targets_air("barracks"), "barracks does not target air")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var archer = g.place_tower(Vector2i(3, 2), "archer")
	var art = g.place_tower(Vector2i(4, 2), "artillery")
	_check(archer != null and art != null, "archer and artillery placed")
	var fly = g.spawn_enemy("flying")
	fly.position = archer.position + Vector2(10, 0)  # in range of both towers
	_check(g._acquire_target(art) == null, "artillery cannot acquire a flying target")
	_check(g._acquire_target(archer) == fly, "archer acquires the flying target")
	g.queue_free()


func test_flying_splash_filter() -> void:
	print("TEST: splash damage skips flying enemies for non-air towers")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	var mage = g.place_tower(Vector2i(3, 2), "mage")
	_check(mage != null, "mage placed")
	var fly = g.spawn_enemy("flying")
	fly.max_hp = 1000.0
	fly.hp = 1000.0
	fly.position = mage.position
	var grunt = g.spawn_enemy("grunt")
	grunt.max_hp = 1000.0
	grunt.hp = 1000.0
	grunt.position = mage.position + Vector2(5, 0)
	# Air-capable splash (mage): hits both.
	var fly_before: float = fly.hp
	var grunt_before: float = grunt.hp
	g._apply_hit(fly, mage.position, 30.0, 1.0, 55.0, 0.0, 0.0, true)
	_check(fly.hp < fly_before, "mage splash hit the flying enemy")
	_check(grunt.hp < grunt_before, "mage splash hit the ground enemy")
	# Non-air splash (artillery): skips flying, still hits ground.
	var fly_before2: float = fly.hp
	var grunt_before2: float = grunt.hp
	g._apply_hit(fly, mage.position, 30.0, 0.0, 70.0, 0.0, 0.0, false)
	_check(fly.hp == fly_before2, "non-air splash skipped the flying enemy")
	_check(grunt.hp < grunt_before2, "non-air splash hit the ground enemy")
	g.queue_free()


func test_boss_spawns_only_at_milestones() -> void:
	print("TEST: boss spawns only on milestone waves")
	var g = _new_game()
	for w in [1, 2, 3, 4, 6, 7, 8, 9]:
		var q: Array = g._compose_wave(w)
		_check(not q.has("boss"), "wave %d has no boss" % w)
	for w in [5, 10, 15, 20]:
		var q: Array = g._compose_wave(w)
		_check(q.has("boss"), "wave %d has a boss" % w)
		_check(q[q.size() - 1] == "boss", "wave %d boss spawns last" % w)
	var q5: Array = g._compose_wave(5)
	var boss_count := 0
	for r in q5:
		if r == "boss":
			boss_count += 1
	_check(boss_count == 1, "exactly one boss per milestone wave")
	g.queue_free()


func test_boss_spawns_in_wave() -> void:
	print("TEST: a boss actually spawns during a milestone wave")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.total_waves = 10
	g.start_wave(5)
	var boss_seen = null
	var steps := 0
	while boss_seen == null and steps < 20000:
		g.tick(dt)
		for e in g.enemies:
			if is_instance_valid(e) and e.enemy_type == "boss":
				boss_seen = e
				break
		steps += 1
	_check(boss_seen != null, "a boss enemy spawned during wave 5")
	if boss_seen != null:
		_check(boss_seen.hp == EnemyDBScript.hp("boss"), "boss spawned with roster HP")
		_check(boss_seen.air == false, "boss is a ground enemy")
	g.queue_free()


# ---------------------------------------------------------------------------
# Node 4: escalating waves, wave economy, and the core end-run condition
# ---------------------------------------------------------------------------

func test_wave_composition_defined() -> void:
	print("TEST: wave composition is defined and deterministic")
	var g = _new_game()
	var w1: Array = WaveDBScript.compose(1)
	_check(w1.size() == WaveDBScript.enemy_count(1), "wave 1 size == enemy_count(1)")
	_check(not w1.has("boss"), "wave 1 has no boss")
	var all_grunt := true
	for r in w1:
		if r != "grunt":
			all_grunt = false
	_check(all_grunt, "wave 1 is all grunts (no advanced roles unlocked)")
	_check(WaveDBScript.compose(1) == w1, "composition is deterministic")
	_check(WaveDBScript.compose(7).has("flying"), "wave 7 introduces flying enemies")
	_check(WaveDBScript.compose(5).back() == "boss", "milestone wave boss spawns last")
	g.queue_free()


func test_waves_escalate_density() -> void:
	print("TEST: waves escalate in density (enemy count strictly grows)")
	var prev := WaveDBScript.enemy_count(1)
	for w in range(2, 21):
		var cur := WaveDBScript.enemy_count(w)
		_check(cur == prev + WaveDBScript.DENSITY_GROWTH, "wave %d has %d more enemies than wave %d" % [w, WaveDBScript.DENSITY_GROWTH, w - 1])
		prev = cur
	_check(WaveDBScript.enemy_count(20) > WaveDBScript.enemy_count(1), "wave 20 is denser than wave 1")


func test_waves_escalate_strength() -> void:
	print("TEST: waves escalate in strength (total HP / core damage / roles)")
	for w in range(1, 16):
		_check(WaveDBScript.wave_total_hp(w + WaveDBScript.MILESTONE_EVERY) > WaveDBScript.wave_total_hp(w),
			"wave %d total HP > wave %d (one boss cycle apart)" % [w + WaveDBScript.MILESTONE_EVERY, w])
	_check(WaveDBScript.wave_total_hp(20) > WaveDBScript.wave_total_hp(1), "wave 20 total HP > wave 1 total HP")
	_check(WaveDBScript.wave_total_core_damage(20) > WaveDBScript.wave_total_core_damage(1), "wave 20 core damage > wave 1 core damage")
	_check(WaveDBScript.distinct_roles(10).size() > WaveDBScript.distinct_roles(1).size(), "wave 10 has more distinct roles than wave 1")


func test_wave_clear_income_defined() -> void:
	print("TEST: wave-clear reward is defined and escalates")
	_check(WaveDBScript.wave_clear_reward(1) > 0, "wave 1 clear reward is positive")
	for w in range(1, 20):
		_check(WaveDBScript.wave_clear_reward(w + 1) >= WaveDBScript.wave_clear_reward(w), "clear reward non-decreasing from wave %d to %d" % [w, w + 1])
	_check(WaveDBScript.wave_clear_reward(20) > WaveDBScript.wave_clear_reward(1), "wave 20 clear reward > wave 1")


func test_wave_clear_income_credited() -> void:
	print("TEST: clearing a wave credits the wave-clear reward to gold")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.total_waves = 1
	g.gold = 500
	var gold_before: int = g.gold
	g.start_wave(1)
	var steps := 0
	while g.waves_completed < 1 and steps < 100000:
		g.tick(dt)
		steps += 1
	_check(g.waves_completed == 1, "wave 1 completed (all enemies leaked, no towers)")
	_check(g.total_kills == 0, "no kills with no towers")
	_check(g.gold == gold_before + WaveDBScript.wave_clear_reward(1), "wave-clear reward credited exactly (%d)" % WaveDBScript.wave_clear_reward(1))
	g.queue_free()


func test_kill_and_wave_clear_income_sum() -> void:
	print("TEST: kill income plus wave-clear income both land in gold")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.total_waves = 1
	g.gold = 1000
	var start: int = g.gold
	var build_cost := 0
	for cell in [Vector2i(3, 2), Vector2i(6, 2), Vector2i(9, 2), Vector2i(12, 2), Vector2i(15, 2), Vector2i(18, 2), Vector2i(9, 6), Vector2i(15, 6)]:
		var t = g.place_tower(cell, "archer")
		_check(t != null, "archer placed at %s" % cell)
		build_cost += TowerDBScript.build_cost("archer")
	g.start_wave(1)
	var steps := 0
	while g.waves_completed < 1 and steps < 100000:
		g.tick(dt)
		steps += 1
	_check(g.waves_completed == 1, "wave 1 completed")
	_check(g.total_leaks == 0, "no leaks")
	_check(g.total_kills == WaveDBScript.enemy_count(1), "all %d wave-1 enemies killed" % WaveDBScript.enemy_count(1))
	var expected: int = start - build_cost + g.total_kills * EnemyDBScript.kill_reward("grunt") + WaveDBScript.wave_clear_reward(1)
	_check(g.gold == expected, "gold == start - build + kills + wave-clear (%d)" % expected)
	g.queue_free()


func test_core_ends_run_exactly_at_zero() -> void:
	print("TEST: the run ends exactly when core life reaches zero")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.core_max_hp = 1
	g.core_node.max_hp = 1
	g.core_node.hp = 1
	g.spawn_enemy()  # one grunt: 1 core damage on leak
	var steps := 0
	var went_game_over := false
	var game_over_at_zero := false
	var ever_playing_with_zero_hp := false
	while steps < 40000 and not went_game_over:
		var hp_before: int = g.core_node.hp
		g.tick(dt)
		if g.state == g.STATE_GAME_OVER:
			went_game_over = true
			game_over_at_zero = (hp_before > 0 and g.core_node.hp == 0)
		elif g.core_node.hp <= 0:
			ever_playing_with_zero_hp = true
		steps += 1
	_check(went_game_over, "run ended")
	_check(game_over_at_zero, "game over fired in the exact tick the core hit zero")
	_check(not ever_playing_with_zero_hp, "never continued playing after the core hit zero")
	g.queue_free()


# ---------------------------------------------------------------------------
# Node 6: in-game HUD (build/upgrade/sell controls, live gold/wave/core, input)
# ---------------------------------------------------------------------------

func test_hud_structure() -> void:
	print("TEST: HUD is a Control layer with state labels and tower controls")
	var g = _new_game()
	_check(g.hud != null, "main creates a HUD node")
	_check(g.hud is Control, "HUD is a Control node")
	_check(g.hud_layer != null and g.hud_layer is CanvasLayer, "HUD sits on a CanvasLayer (drawn above the world)")
	_check(g.hud.gold_label != null, "HUD has a gold label")
	_check(g.hud.wave_label != null, "HUD has a wave label")
	_check(g.hud.core_label != null, "HUD has a core-life label")
	_check(g.hud.status_label != null, "HUD has a status label")
	_check(g.hud.build_buttons.size() == 4, "HUD has 4 tower build buttons")
	for tid in ["archer", "mage", "artillery", "barracks"]:
		_check(g.hud.build_buttons.has(tid), "HUD has a '%s' build button" % tid)
	_check(g.hud.upgrade_button != null, "HUD has an upgrade button")
	_check(g.hud.sell_button != null, "HUD has a sell button")
	_check(g.hud.selection_panel != null, "HUD has a tower selection panel")
	g.queue_free()


func test_hud_labels_track_state() -> void:
	print("TEST: HUD labels reflect live game state (gold / wave / core-life)")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 432
	g.wave = 7
	g.total_waves = 20
	g.total_kills = 13
	g.total_leaks = 2
	g.core_node.hp = 19
	g.core_node.max_hp = 25
	g.hud.refresh_from_game(g)
	_check(g.hud.gold_label.text == "Gold 432", "gold label shows live gold")
	_check(g.hud.wave_label.text == "Wave 7/20", "wave label shows wave/total")
	_check(g.hud.core_label.text == "Core 19/25", "core label shows core hp/max")
	_check(g.hud.status_label.text == "Kills 13  Leaks 2  Towers 0", "status label shows kills/leaks/towers")
	g.queue_free()


func test_hud_build_control_reaches_economy() -> void:
	print("TEST: HUD build control places a tower and debits gold")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	g.hud.headless = false
	var gold_before: int = g.gold
	g.hud.select_build_type("archer")
	g.hud._handle_primary(Vector2(140.0, 100.0))  # cell (3, 2)
	_check(g.towers.size() == 1, "HUD build placed one tower")
	_check(g.grid_occupied.has(Vector2i(3, 2)), "tower recorded in the grid at (3,2)")
	_check(g.gold == gold_before - TowerDBScript.build_cost("archer"), "gold debited by archer build cost")
	g.queue_free()


func test_hud_upgrade_sell_controls() -> void:
	print("TEST: HUD upgrade and sell buttons reach the economy")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	g.hud.headless = false
	var t = g.place_tower(Vector2i(3, 2), "archer")
	_check(t != null, "tower built for the test")
	g.hud.selected_tower = t
	g.hud._update_selection_panel()
	_check(g.hud.selection_panel.visible, "selection panel shown for a selected tower")
	var gold_before_up: int = g.gold
	g.hud._on_upgrade_pressed()
	_check(t.level == 2, "upgrade button raised the tower to level 2")
	_check(g.gold == gold_before_up - TowerDBScript.upgrade_cost("archer", 1), "upgrade debited the tier1->2 cost")
	var refund: int = t.sell_refund()
	var gold_before_sell: int = g.gold
	g.hud._on_sell_pressed()
	_check(g.towers.is_empty(), "sell button removed the tower")
	_check(g.gold == gold_before_sell + refund, "sell credited the refund")
	_check(not is_instance_valid(t), "sold tower node was freed")
	g.queue_free()


func test_hud_unified_input_translation() -> void:
	print("TEST: mouse and touch input both translate to HUD grid actions")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 1000
	g.hud.headless = false
	g.hud.select_build_type("archer")

	# Left mouse click on an empty cell builds.
	var left := InputEventMouseButton.new()
	left.button_index = MOUSE_BUTTON_LEFT
	left.pressed = true
	left.position = Vector2(140.0, 100.0)
	g.hud._unhandled_input(left)
	_check(g.towers.size() == 1, "left mouse click built a tower")

	# Right mouse click on the occupied cell sells.
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	right.position = Vector2(140.0, 100.0)
	g.hud._unhandled_input(right)
	_check(g.towers.is_empty(), "right mouse click sold the tower")

	# Screen touch on an empty cell builds (same primary path).
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = Vector2(140.0, 100.0)
	g.hud._unhandled_input(touch)
	_check(g.towers.size() == 1, "screen touch built a tower")

	# Screen touch on the occupied cell selects the tower (upgrade/sell panel).
	var touch2 := InputEventScreenTouch.new()
	touch2.pressed = true
	touch2.position = Vector2(140.0, 100.0)
	g.hud._unhandled_input(touch2)
	_check(g.hud.selected_tower == g.towers[0], "touch on occupied cell selects the tower")
	g.queue_free()


func test_hud_update_wiring() -> void:
	print("TEST: main._update_hud refreshes the HUD from live game state")
	var g = _new_game()
	g.state = g.STATE_PLAYING
	g.gold = 777
	g.wave = 3
	g.core_node.hp = 12
	g._update_hud()
	_check(g.hud.gold_label.text == "Gold 777", "_update_hud refreshes the gold label")
	_check(g.hud.wave_label.text == "Wave 3/20", "_update_hud refreshes the wave label")
	_check(g.hud.core_label.text == "Core 12/25", "_update_hud refreshes the core-life label")
	g.queue_free()
