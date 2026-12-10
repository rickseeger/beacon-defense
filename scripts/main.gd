extends Node2D

## G29 Tower Defense — game controller.
##
## One fixed winding path (explicit polyline -> baked curve), one enemy type,
## one tower type (archer) that the player places on a grid and can upgrade
## once, gold earned per kill, and a crystal core that loses HP when an enemy
## reaches the end. The run ends when the core hits zero.
##
## Simulation is driven by tick(delta), so both the interactive desktop run
## (_process -> tick) and the deterministic headless tests/sim (manual tick)
## share one code path.

const EnemyScript := preload("res://scripts/enemy.gd")
const TowerScript := preload("res://scripts/tower.gd")
const ArrowScript := preload("res://scripts/projectile.gd")
const CoreScript := preload("res://scripts/core.gd")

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

# --- Economy / core
var gold: int = 100
var core_max_hp: int = 20

# --- Tower tuning
const TOWER_COST := 50
const UPGRADE_COST := 40
const TOWER_RANGE := 130.0
const TOWER_DAMAGE := 20.0
const TOWER_INTERVAL := 0.6
const TOWER_RANGE_L2 := 160.0
const TOWER_DAMAGE_L2 := 40.0
const TOWER_INTERVAL_L2 := 0.45

# --- Enemy tuning
const ENEMY_SPEED := 60.0
const ENEMY_HP_BASE := 30.0
const ENEMY_HP_PER_WAVE := 8.0
const KILL_REWARD := 10
const LEAK_DAMAGE := 1

# --- Wave tuning
const SPAWN_INTERVAL := 0.8
const ENEMIES_PER_WAVE_BASE := 4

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

var curve: Curve2D
var path_node: Path2D
var core_node: CrystalCore

var enemies: Array = []
var towers: Array = []
var projectiles: Array = []

var total_kills: int = 0
var total_leaks: int = 0
var waves_completed: int = 0

var _pending_spawns: int = 0
var _spawn_timer: float = 0.0
var _wave_active: bool = false

var grid_occupied: Dictionary = {}

var hud: Label


func _ready() -> void:
	curve = Curve2D.new()
	curve.bake_interval = 8.0
	for p in PATH_POINTS:
		curve.add_point(p)
	# force a bake so get_baked_length() is stable
	curve.get_baked_length()

	path_node = Path2D.new()
	path_node.name = "Path"
	path_node.curve = curve
	add_child(path_node)

	core_node = CoreScript.new()
	core_node.name = "Core"
	core_node.position = CORE_POS
	core_node.max_hp = core_max_hp
	core_node.hp = core_max_hp
	core_node.destroyed.connect(_on_core_destroyed)
	add_child(core_node)

	hud = Label.new()
	hud.name = "HUD"
	hud.position = Vector2(12.0, 8.0)
	hud.add_theme_font_size_override("font_size", 16)
	add_child(hud)

	set_process_unhandled_input(true)

	if not manual_step:
		start_wave(1)

	queue_redraw()


func _draw() -> void:
	# Draw the winding path as a visible line (placeholder art).
	if curve == null:
		return
	var pts := curve.get_baked_points()
	if pts.size() < 2:
		return
	draw_polyline(pts, Color(0.35, 0.33, 0.30), 9.0, true)
	draw_polyline(pts, Color(0.92, 0.92, 0.86), 5.0, true)
	# spawn marker
	draw_circle(curve.sample_baked(0.0), 10.0, Color(0.2, 0.9, 0.3))


func _process(delta: float) -> void:
	if manual_step:
		return
	if state == STATE_PLAYING:
		tick(delta)
	else:
		_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if state != STATE_PLAYING and state != STATE_READY:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := _screen_to_cell(event.position)
		if grid_occupied.has(cell):
			upgrade_tower(grid_occupied[cell])
		else:
			place_tower(cell)


# ---------------------------------------------------------------------------
# Simulation
# ---------------------------------------------------------------------------

func tick(delta: float) -> void:
	if state != STATE_PLAYING:
		return
	_update_spawning(delta)
	_update_enemies(delta)
	_update_towers(delta)
	_update_projectiles(delta)
	_check_wave_completion()
	_update_hud()


func _update_spawning(delta: float) -> void:
	if not _wave_active:
		return
	if _pending_spawns <= 0:
		return
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		spawn_enemy()
		_pending_spawns -= 1
		_spawn_timer = SPAWN_INTERVAL


func _enemy_hp_for_wave(w: int) -> float:
	return ENEMY_HP_BASE + ENEMY_HP_PER_WAVE * float(max(w - 1, 0))


func spawn_enemy() -> void:
	var e: Enemy = EnemyScript.new()
	e.name = "Enemy"
	e.setup(curve, ENEMY_SPEED, _enemy_hp_for_wave(wave))
	add_child(e)
	enemies.append(e)
	enemy_spawned.emit()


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
	core_node.take_damage(LEAK_DAMAGE)
	enemy_leaked.emit()


func _update_towers(delta: float) -> void:
	for t in towers:
		t.cooldown -= delta
		if t.cooldown <= 0.0:
			var target: Enemy = _acquire_target(t)
			if target != null:
				_fire(t, target)
				t.cooldown = t.fire_interval
			else:
				t.cooldown = 0.05


func _acquire_target(t: ArcherTower) -> Enemy:
	var best: Enemy = null
	var best_d: float = INF
	for e in enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		var d: float = e.position.distance_to(t.position)
		if d <= t.range and d < best_d:
			best = e
			best_d = d
	return best


func _fire(t: ArcherTower, target: Enemy) -> void:
	var arrow: Arrow = ArrowScript.new()
	arrow.name = "Arrow"
	arrow.target = target
	arrow.damage = t.damage
	arrow.position = t.position
	add_child(arrow)
	projectiles.append(arrow)
	tower_fired.emit()


func _update_projectiles(delta: float) -> void:
	var to_remove: Array = []
	for p in projectiles:
		var done: bool = p.advance(delta)
		if done:
			if p.did_kill:
				_on_enemy_killed(p)
			to_remove.append(p)
	for p in to_remove:
		projectiles.erase(p)
		if is_instance_valid(p):
			p.free()


func _on_enemy_killed(p: Arrow) -> void:
	total_kills += 1
	gold += KILL_REWARD
	var travelled: float = p.target.travelled if (p.target != null and is_instance_valid(p.target)) else -1.0
	enemy_killed.emit(KILL_REWARD, travelled)


# ---------------------------------------------------------------------------
# Waves / run control
# ---------------------------------------------------------------------------

func start_wave(w: int) -> void:
	wave = w
	_pending_spawns = ENEMIES_PER_WAVE_BASE + w
	_spawn_timer = 0.5
	_wave_active = true
	state = STATE_PLAYING
	wave_started.emit(w)


func _check_wave_completion() -> void:
	if not _wave_active:
		return
	if _pending_spawns > 0:
		return
	if not enemies.is_empty():
		return
	_wave_active = false
	waves_completed += 1
	wave_completed.emit(wave)
	if wave >= total_waves:
		state = STATE_VICTORY
		victory.emit()
	else:
		start_wave(wave + 1)


func _on_core_destroyed() -> void:
	state = STATE_GAME_OVER
	core_destroyed.emit()


# ---------------------------------------------------------------------------
# Placement / economy
# ---------------------------------------------------------------------------

func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * GRID_CELL + GRID_CELL * 0.5, cell.y * GRID_CELL + GRID_CELL * 0.5)


func _pos_in_field(pos: Vector2) -> bool:
	return pos.x >= 0.0 and pos.x <= FIELD_SIZE.x and pos.y >= 0.0 and pos.y <= FIELD_SIZE.y


func place_tower(cell: Vector2i) -> ArcherTower:
	if state == STATE_GAME_OVER or state == STATE_VICTORY:
		return null
	if gold < TOWER_COST:
		return null
	if grid_occupied.has(cell):
		return null
	var pos := cell_center(cell)
	if not _pos_in_field(pos):
		return null
	var t: ArcherTower = TowerScript.new()
	t.name = "Tower"
	t.setup(TOWER_RANGE, TOWER_DAMAGE, TOWER_INTERVAL)
	t.position = pos
	add_child(t)
	towers.append(t)
	grid_occupied[cell] = t
	gold -= TOWER_COST
	return t


func upgrade_tower(t: ArcherTower) -> bool:
	if t == null or t.level >= 2:
		return false
	if gold < UPGRADE_COST:
		return false
	gold -= UPGRADE_COST
	t.level = 2
	t.setup(TOWER_RANGE_L2, TOWER_DAMAGE_L2, TOWER_INTERVAL_L2)
	t.queue_redraw()
	return true


# ---------------------------------------------------------------------------
# HUD / helpers
# ---------------------------------------------------------------------------

func _screen_to_cell(pos: Vector2) -> Vector2i:
	var x := int(floor(pos.x / GRID_CELL))
	var y := int(floor(pos.y / GRID_CELL))
	return Vector2i(x, y)


func _update_hud() -> void:
	if hud == null:
		return
	hud.text = "Wave %d/%d   Gold %d   Core %d/%d   Kills %d   Leaks %d" % [
		wave, total_waves, gold, core_node.hp, core_node.max_hp, total_kills, total_leaks
	]
