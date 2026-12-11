extends Node2D

## G29 Beacon Defense — game controller.
##
## One fixed winding path (explicit polyline -> baked curve), a five-role enemy
## roster, and four tower types (archer, mage, artillery, barracks) that the
## player places on a grid, upgrades through three tiers, and can sell for a
## fixed refund fraction. Gold is earned per kill and per wave clear, and spent
## on build/upgrade; a crystal core loses HP when an enemy reaches the end, and
## the run ends when the core hits zero.
##
## Tower stats, costs, and refunds live in TowerDB (scripts/tower_db.gd) so the
## balance harness can tune them without touching simulation code.
##
## Simulation is driven by tick(delta); the interactive desktop run (_process ->
## tick) and the deterministic headless tests/sim (manual tick) share one path.

const EnemyScript := preload("res://scripts/enemy.gd")
const TowerScript := preload("res://scripts/tower.gd")
const ProjectileScript := preload("res://scripts/projectile.gd")
const BlockerScript := preload("res://scripts/blocker.gd")
const CoreScript := preload("res://scripts/core.gd")
const HudScript := preload("res://scripts/hud.gd")
const AudioManagerScript := preload("res://scripts/audio_manager.gd")

# --- Fixed winding path (polyline). Spawn is off-screen left; core is bottom-right.
const PATH_POINTS: Array = [
	Vector2(-20.0, 60.0),
	Vector2(140.0, 60.0),
	Vector2(140.0, 140.0),
	Vector2(60.0, 140.0),
	Vector2(60.0, 340.0),
	Vector2(240.0, 340.0),
	Vector2(240.0, 140.0),
	Vector2(420.0, 140.0),
	Vector2(420.0, 340.0),
	Vector2(600.0, 340.0),
	Vector2(600.0, 140.0),
	Vector2(780.0, 140.0),
	Vector2(780.0, 440.0),
	Vector2(860.0, 440.0),
]

const CORE_POS := Vector2(860.0, 440.0)
const GRID_CELL := 40.0
const GRID_COLS := 24
const GRID_ROWS := 14
const FIELD_SIZE := Vector2(960.0, 540.0)

# Offsets (local, from the barracks tower) where blockers rally. They stack
# near the tower so they sit on the path when the barracks is placed beside it.
const BLOCKER_OFFSETS: Array = [
	Vector2(0.0, 0.0),
	Vector2(-18.0, 0.0),
	Vector2(18.0, 0.0),
	Vector2(0.0, -18.0),
]

# --- Economy / core
var gold: int = BalanceParams.START_GOLD
var core_max_hp: int = BalanceParams.CORE_MAX_HP

# --- Balance tuning knobs (set by the balance harness; 1.0 = baseline).
var difficulty: float = 1.0   # enemy HP multiplier
var economy: float = 1.0      # gold income multiplier (kill + wave-clear reward)

# --- Single-lever economy knobs (also set by the balance harness; 1.0 = baseline).
# `economy` above scales all income together. These per-lever knobs multiply ON
# TOP of `economy` so a single-variable sensitivity sweep can hold economy at 1.0
# and vary exactly one income/expense stream at a time.
var kill_gold_mult: float = 1.0      # per-kill gold reward multiplier
var wave_clear_mult: float = 1.0     # wave-clear bonus multiplier
var start_gold_mult: float = 1.0     # starting-gold multiplier (read once at init)
var build_cost_mult: float = 1.0     # tower build-cost multiplier
var upgrade_cost_mult: float = 1.0   # tower upgrade-cost multiplier

# --- Wave composition / escalation
# Wave composition, escalation, and wave-clear income live in WaveDB
# (scripts/wave_db.gd) — the single source of truth. The boss cadence, density
# growth, role unlocks, and clear reward are all tunable there.

# --- Wave tuning
const SPAWN_INTERVAL := BalanceParams.SPAWN_INTERVAL
const SPAWN_JITTER := BalanceParams.SPAWN_JITTER

# --- State
const STATE_READY := 0
const STATE_PLAYING := 1
const STATE_GAME_OVER := 2
const STATE_VICTORY := 3

signal wave_started(wave_number: int)
signal wave_completed(wave_number: int)
signal enemy_spawned
signal enemy_killed(gold_reward: int, travelled: float)
signal tower_fired
signal enemy_leaked
signal core_destroyed
signal victory

var state: int = STATE_READY
var wave: int = 0
var total_waves: int = 20
var manual_step: bool = false

# --- Run RNG: seeded once per run by the balance harness (run_seed), used only
#     for spawn-interval jitter. Deterministic per seed, varied across seeds.
var run_seed: int = 0
var rng := RandomNumberGenerator.new()
var _rng_seeded := false

var curve: Curve2D
var path_node: Path2D
var core_node: CrystalCore

# AI-painted terrain backdrop (grimdark storybook, see art/CHARACTER_SHEET.md).
var _terrain_tex: Texture2D = null

var enemies: Array = []
var towers: Array = []
var projectiles: Array = []

var total_kills: int = 0
var total_leaks: int = 0
var waves_completed: int = 0

var _spawn_queue: Array = []
var _spawn_timer: float = 0.0
var _wave_active: bool = false

var grid_occupied: Dictionary = {}

var hud: Hud
var hud_layer: CanvasLayer
var audio = null  # AudioManager (null in headless sim; see audio_manager.gd)


func _ready() -> void:
	# --- Headless smoke test: run with `--smoke` (default 20 waves) or `--smoke-waves N`.
	# Detected first so the rest of _ready skips the interactive startup path.
	var user_args := OS.get_cmdline_user_args()
	var smoke_waves := -1
	for i in range(user_args.size()):
		if user_args[i] == "--smoke":
			smoke_waves = 20
		elif user_args[i] == "--smoke-waves" and i + 1 < user_args.size():
			smoke_waves = int(user_args[i + 1])
	if smoke_waves > 0:
		manual_step = true

	curve = Curve2D.new()
	curve.bake_interval = 8.0
	for p in PATH_POINTS:
		curve.add_point(p)
	curve.get_baked_length()

	if not manual_step:
		_terrain_tex = load("res://art/terrain.png")

	path_node = Path2D.new()
	path_node.name = "Path"
	path_node.curve = curve
	add_child(path_node)

	core_node = CoreScript.new()
	core_node.name = "Core"
	core_node.position = CORE_POS
	core_node.max_hp = core_max_hp
	core_node.hp = core_max_hp
	core_node.headless = manual_step
	core_node.destroyed.connect(_on_core_destroyed)
	add_child(core_node)

	hud_layer = CanvasLayer.new()
	hud_layer.name = "HUDLayer"
	hud_layer.layer = 10
	add_child(hud_layer)

	hud = HudScript.new()
	hud.name = "HUD"
	hud.game = self
	hud.headless = manual_step
	hud_layer.add_child(hud)
	hud.refresh_from_game(self)

	if not manual_step:
		audio = AudioManagerScript.new()
		audio.name = "Audio"
		add_child(audio)
		audio.start_music()

	if not manual_step:
		start_wave(1)

	if not manual_step:
		queue_redraw()

	if smoke_waves > 0:
		_run_smoke_test(smoke_waves)
		get_tree().quit(0)
		return


func _draw() -> void:
	if curve == null:
		return
	# Grimdark terrain backdrop (AI-painted, see art/CHARACTER_SHEET.md).
	if _terrain_tex != null:
		draw_texture_rect(_terrain_tex, Rect2(Vector2.ZERO, FIELD_SIZE), false)
	else:
		draw_rect(Rect2(Vector2.ZERO, FIELD_SIZE), Color(0.10, 0.10, 0.12))
	var pts := curve.get_baked_points()
	if pts.size() < 2:
		return
	# Worn torchlit dirt path winding through the void.
	draw_polyline(pts, Color(0.14, 0.11, 0.09), 10.0, true)
	draw_polyline(pts, Color(0.34, 0.27, 0.20), 6.0, true)
	draw_circle(curve.sample_baked(0.0), 10.0, Color(1.0, 0.72, 0.3))


func _process(delta: float) -> void:
	if manual_step:
		return
	if state == STATE_PLAYING:
		tick(delta)
	else:
		_update_hud()


## Interactive input (mouse/touch/keys) is handled by the HUD control layer
## (scripts/hud.gd), which routes actions back through place_tower /
## upgrade_tower / sell_tower below. The headless tick path is unaffected.


# ---------------------------------------------------------------------------
# Simulation
# ---------------------------------------------------------------------------

func tick(delta: float) -> void:
	if state != STATE_PLAYING:
		return
	_update_spawning(delta)
	_reset_blocked()
	_update_barracks(delta)
	_update_enemies(delta)
	_update_ranged_towers(delta)
	_update_projectiles(delta)
	_check_wave_completion()
	if not manual_step:
		_update_hud()


func _update_spawning(delta: float) -> void:
	if not _wave_active:
		return
	if _spawn_queue.is_empty():
		return
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		var type_id: String = _spawn_queue.pop_front()
		spawn_enemy(type_id)
		if not _rng_seeded:
			rng.seed = run_seed
			_rng_seeded = true
		_spawn_timer = SPAWN_INTERVAL * (1.0 + rng.randf_range(-SPAWN_JITTER, SPAWN_JITTER))


## Ordered list of roles to spawn in wave `w`, delegated to WaveDB (the single
## source of truth). On milestone waves a boss is appended last.
func _compose_wave(w: int) -> Array:
	return WaveDB.compose(w)


func spawn_enemy(type_id: String = "grunt") -> Enemy:
	var e: Enemy = EnemyScript.new()
	e.name = "Enemy"
	e.setup_role(type_id, curve)
	e.headless = manual_step
	if difficulty != 1.0:
		e.hp *= difficulty
		e.max_hp = e.hp
	add_child(e)
	enemies.append(e)
	enemy_spawned.emit()
	return e


func _reset_blocked() -> void:
	for e in enemies:
		if is_instance_valid(e):
			e.blocked = false


func _update_enemies(delta: float) -> void:
	var to_remove: Array = []
	for e in enemies:
		if not is_instance_valid(e) or not e.alive:
			to_remove.append(e)
			continue
		var reached: bool = e.advance(delta)
		if reached:
			_leak_enemy(e)
			to_remove.append(e)
	for e in to_remove:
		enemies.erase(e)
		if is_instance_valid(e):
			e.free()


func _leak_enemy(e: Enemy) -> void:
	total_leaks += 1
	core_node.take_damage(e.core_damage)
	enemy_leaked.emit()
	if audio != null:
		audio.play("core_damaged")


func _update_barracks(delta: float) -> void:
	for t in towers:
		if t.type_id != "barracks":
			continue
		_ensure_blockers(t)
		for b in t.blockers:
			if not is_instance_valid(b):
				continue
			var engaged: Enemy = b.update(delta, enemies)
			if engaged != null and not engaged.alive:
				_register_kill(engaged)


func _ensure_blockers(t: Tower) -> void:
	while t.blockers.size() < t.block_count:
		var b: Blocker = BlockerScript.new()
		b.name = "Blocker"
		b.setup(t.blocker_hp, t.blocker_damage, t.blocker_attack_interval, t.block_radius)
		b.headless = manual_step
		var off: Vector2 = BLOCKER_OFFSETS[t.blockers.size() % BLOCKER_OFFSETS.size()]
		b.position = t.position + off
		add_child(b)
		t.blockers.append(b)


func _update_ranged_towers(delta: float) -> void:
	for t in towers:
		if t.type_id == "barracks":
			continue
		t.cooldown -= delta
		if t.cooldown <= 0.0:
			var target: Enemy = _acquire_target(t)
			if target != null:
				_fire(t, target)
				t.cooldown = t.fire_interval
			else:
				t.cooldown = 0.05


func _acquire_target(t: Tower) -> Enemy:
	var can_air: bool = TowerDB.targets_air(t.type_id)
	var best: Enemy = null
	var best_d: float = INF
	for e in enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		if e.air and not can_air:
			continue
		var d: float = e.position.distance_to(t.position)
		if d <= t.range and d < best_d:
			best = e
			best_d = d
	return best


func _fire(t: Tower, target: Enemy) -> void:
	var proj: Projectile = ProjectileScript.new()
	proj.name = "Projectile"
	proj.target = target
	proj.position = t.position
	# Capture this shot's payload so the projectile's on-impact callback resolves
	# the correct damage/splash/pierce/slow even after the tower upgrades.
	var target_ref: Enemy = target
	var dmg: float = t.damage
	var pierce: float = t.armor_pierce
	var splash: float = t.splash_radius
	var slowp: float = t.slow_pct
	var slowd: float = t.slow_duration
	var can_air: bool = TowerDB.targets_air(t.type_id)
	proj.on_impact = func(pos: Vector2) -> void:
		_apply_hit(target_ref, pos, dmg, pierce, splash, slowp, slowd, can_air)
	add_child(proj)
	projectiles.append(proj)
	tower_fired.emit()
	if audio != null:
		audio.play("tower_shoot_artillery" if t.type_id == "artillery" else "tower_shoot")


func _update_projectiles(delta: float) -> void:
	var to_remove: Array = []
	for p in projectiles:
		if p.advance(delta):
			to_remove.append(p)
	for p in to_remove:
		projectiles.erase(p)
		if is_instance_valid(p):
			p.free()


## Resolve a hit at `center`. Single-target when splash_radius <= 0 (only the
## projectile's target); otherwise every alive enemy within the radius takes
## damage and is slowed. Registers kills (gold + counters) for lethal hits.
func _apply_hit(target: Enemy, center: Vector2, damage: float, pierce: float, splash_radius: float, slow_pct: float, slow_duration: float, can_hit_air: bool = true) -> void:
	var hit_targets: Array = []
	if splash_radius <= 0.0:
		if target != null and is_instance_valid(target) and target.alive:
			if not target.air or can_hit_air:
				hit_targets.append(target)
	else:
		for e in enemies:
			if not is_instance_valid(e) or not e.alive:
				continue
			if e.air and not can_hit_air:
				continue
			if e.position.distance_to(center) <= splash_radius:
				hit_targets.append(e)
	if audio != null and not hit_targets.is_empty():
		audio.play("hit", 0.15)
	for e in hit_targets:
		var lethal: bool = e.take_damage(damage, pierce)
		if slow_pct > 0.0:
			e.apply_slow(slow_pct, slow_duration)
		if lethal:
			_register_kill(e)


func _register_kill(e: Enemy) -> void:
	total_kills += 1
	var reward: int = int(round(float(e.kill_reward) * economy * kill_gold_mult))
	gold += reward
	enemy_killed.emit(reward, e.travelled)


# ---------------------------------------------------------------------------
# Waves / run control
# ---------------------------------------------------------------------------

func start_wave(w: int) -> void:
	wave = w
	_spawn_queue = _compose_wave(w)
	_spawn_timer = 0.5
	_wave_active = true
	state = STATE_PLAYING
	wave_started.emit(w)


func _check_wave_completion() -> void:
	if not _wave_active:
		return
	if not _spawn_queue.is_empty():
		return
	if not enemies.is_empty():
		return
	_wave_active = false
	waves_completed += 1
	gold += int(round(float(WaveDB.wave_clear_reward(wave)) * economy * wave_clear_mult))
	wave_completed.emit(wave)
	if audio != null:
		if wave >= total_waves:
			audio.play("victory")
		else:
			audio.play("wave_clear")
	if wave >= total_waves:
		state = STATE_VICTORY
		victory.emit()
	else:
		start_wave(wave + 1)


func _on_core_destroyed() -> void:
	state = STATE_GAME_OVER
	core_destroyed.emit()
	if audio != null:
		audio.play("game_over")


# ---------------------------------------------------------------------------
# Placement / economy
# ---------------------------------------------------------------------------

func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * GRID_CELL + GRID_CELL * 0.5, cell.y * GRID_CELL + GRID_CELL * 0.5)


func _pos_in_field(pos: Vector2) -> bool:
	return pos.x >= 0.0 and pos.x <= FIELD_SIZE.x and pos.y >= 0.0 and pos.y <= FIELD_SIZE.y


func place_tower(cell: Vector2i, type_id: String = "archer") -> Tower:
	if state == STATE_GAME_OVER or state == STATE_VICTORY:
		return null
	if not TowerDB.has_type(type_id):
		return null
	var cost: int = int(round(float(TowerDB.build_cost(type_id)) * build_cost_mult))
	if gold < cost:
		return null
	if grid_occupied.has(cell):
		return null
	var pos := cell_center(cell)
	if not _pos_in_field(pos):
		return null
	var t: Tower = TowerScript.new()
	t.name = "Tower"
	t.headless = manual_step
	t.setup(type_id)
	t.invested = cost   # reflect the actual (possibly multiplied) build cost for sell refunds
	t.position = pos
	add_child(t)
	towers.append(t)
	grid_occupied[cell] = t
	gold -= cost
	if type_id == "barracks":
		_ensure_blockers(t)
	if audio != null:
		audio.play("build")
	return t


func upgrade_tower(t: Tower) -> bool:
	if t == null:
		return false
	if t.level >= TowerDB.max_level(t.type_id):
		return false
	var cost: int = int(round(float(TowerDB.upgrade_cost(t.type_id, t.level)) * upgrade_cost_mult))
	if gold < cost:
		return false
	gold -= cost
	t.apply_upgrade(t.level + 1, cost)
	return true


## Sell a tower, returning the gold refunded (0 on failure).
func sell_tower(t: Tower) -> int:
	if t == null:
		return 0
	var refund: int = t.sell_refund()
	for cell in grid_occupied.keys():
		if grid_occupied[cell] == t:
			grid_occupied.erase(cell)
			break
	towers.erase(t)
	for b in t.blockers:
		if is_instance_valid(b):
			b.free()
	t.blockers.clear()
	gold += refund
	t.free()
	if audio != null:
		audio.play("sell")
	return refund


# ---------------------------------------------------------------------------
# HUD / helpers
# ---------------------------------------------------------------------------

## Grid cell containing a screen/world position (used by the HUD for placement).
func cell_at(pos: Vector2) -> Vector2i:
	var x := int(floor(pos.x / GRID_CELL))
	var y := int(floor(pos.y / GRID_CELL))
	return Vector2i(x, y)


func _update_hud() -> void:
	if hud == null:
		return
	hud.refresh_from_game(self)

## Headless smoke test: play `waves` waves with a fixed auto-place + upgrade
## strategy and no display, then print one SMOKE END summary line. Used to
## verify the exported desktop binary plays a wave loop to completion
## without crashing.
func _run_smoke_test(waves: int) -> void:
	const DT := 0.05
	const MAX_STEPS := 4000000
	state = STATE_PLAYING
	gold = 200
	total_waves = waves
	start_wave(1)

	var auto_cells: Array = [
		Vector2i(3, 2), Vector2i(6, 2), Vector2i(9, 2), Vector2i(12, 2),
		Vector2i(15, 2), Vector2i(18, 2),
		Vector2i(3, 6), Vector2i(6, 6), Vector2i(9, 6), Vector2i(12, 6),
		Vector2i(15, 6), Vector2i(18, 6),
		Vector2i(15, 10), Vector2i(18, 10), Vector2i(20, 10),
	]
	var type_cycle: Array = ["archer", "mage", "artillery", "barracks"]
	var next_cell := 0
	var steps := 0
	while steps < MAX_STEPS:
		tick(DT)
		while next_cell < auto_cells.size():
			var t: Tower = place_tower(auto_cells[next_cell], type_cycle[next_cell % type_cycle.size()])
			if t == null:
				break
			next_cell += 1
		for t in towers:
			while t.level < TowerDB.max_level(t.type_id) and gold >= TowerDB.upgrade_cost(t.type_id, t.level):
				upgrade_tower(t)
		steps += 1
		if state == STATE_GAME_OVER or state == STATE_VICTORY:
			break
		if waves_completed >= total_waves:
			break
	print("SMOKE END state=%d waves_completed=%d wave=%d core_hp=%d gold=%d kills=%d leaks=%d towers=%d steps=%d" % [
		state, waves_completed, wave, core_node.hp, gold, total_kills, total_leaks, towers.size(), steps
	])

