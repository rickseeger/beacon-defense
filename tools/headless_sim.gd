extends SceneTree

## G29 Beacon Defense — headless wave simulation.
## Run: godot --headless --path . --script res://tools/headless_sim.gd -- --waves 20 --towers auto
## Runs N waves with no display, auto-placing a mix of the four tower types and
## upgrading them through three tiers, logging wave number, core HP, and gold.
## Set --towers none to watch the core get destroyed (game-over path).

const MainScript := preload("res://scripts/main.gd")
const TowerDBScript := preload("res://scripts/tower_db.gd")

var game: Node
var dt: float = 0.05
var verbose: bool = false
var max_steps: int = 4000000


func _process(_delta: float) -> bool:
	_run()
	quit(0)
	return true


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var total_waves := 20
	var auto := true
	for i in range(args.size()):
		if args[i] == "--waves" and i + 1 < args.size():
			total_waves = int(args[i + 1])
		elif args[i] == "--towers" and i + 1 < args.size():
			auto = (args[i + 1] != "none")
		elif args[i] == "--verbose":
			verbose = true

	print("=== G29 headless simulation: waves=%d towers=%s ===" % [total_waves, "auto" if auto else "none"])

	game = MainScript.new()
	game.manual_step = true
	root.add_child(game)

	game.total_waves = total_waves
	game.state = game.STATE_PLAYING
	game.gold = 200 if auto else 0

	game.wave_started.connect(_on_wave_started)
	game.wave_completed.connect(_on_wave_completed)
	game.enemy_spawned.connect(_on_spawn)
	game.enemy_killed.connect(_on_kill)
	game.tower_fired.connect(_on_fire)
	game.enemy_leaked.connect(_on_leak)
	game.core_destroyed.connect(_on_core_destroyed)
	game.victory.connect(_on_victory)

	var auto_cells: Array = [
		Vector2i(3, 2), Vector2i(6, 2), Vector2i(9, 2), Vector2i(12, 2),
		Vector2i(15, 2), Vector2i(18, 2),
		Vector2i(3, 6), Vector2i(6, 6), Vector2i(9, 6), Vector2i(12, 6),
		Vector2i(15, 6), Vector2i(18, 6),
		Vector2i(15, 10), Vector2i(18, 10), Vector2i(20, 10),
	]
	var type_cycle: Array = ["archer", "mage", "artillery", "barracks"]
	var next_cell := 0

	game.start_wave(1)

	var steps := 0
	while steps < max_steps:
		game.tick(dt)

		if auto:
			while next_cell < auto_cells.size():
				var type_id: String = type_cycle[next_cell % type_cycle.size()]
				var t = game.place_tower(auto_cells[next_cell], type_id)
				if t == null:
					break
				next_cell += 1
			for t in game.towers:
				while t.level < TowerDBScript.max_level(t.type_id) and game.gold >= TowerDBScript.upgrade_cost(t.type_id, t.level):
					game.upgrade_tower(t)

		steps += 1
		if game.state == game.STATE_GAME_OVER or game.state == game.STATE_VICTORY:
			break
		if game.waves_completed >= total_waves:
			break

	print("SIM END state=%d waves_completed=%d wave=%d core_hp=%d gold=%d kills=%d leaks=%d towers=%d steps=%d" % [
		game.state, game.waves_completed, game.wave, game.core_node.hp, game.gold,
		game.total_kills, game.total_leaks, game.towers.size(), steps
	])


func _on_wave_started(w: int) -> void:
	print("WAVE %d START  core_hp=%d  gold=%d" % [w, game.core_node.hp, game.gold])


func _on_wave_completed(w: int) -> void:
	print("WAVE %d DONE   core_hp=%d  gold=%d  kills=%d  leaks=%d  towers=%d" % [
		w, game.core_node.hp, game.gold, game.total_kills, game.total_leaks, game.towers.size()
	])


func _on_spawn() -> void:
	if verbose:
		print("  SPAWN  enemies=%d" % game.enemies.size())


func _on_fire() -> void:
	if verbose:
		print("  SHOOT  projectiles=%d" % game.projectiles.size())


func _on_kill(_gold: int, travelled: float) -> void:
	if verbose:
		print("  KILL   gold=%d  kills=%d  walked=%.0fpx" % [game.gold, game.total_kills, travelled])


func _on_leak() -> void:
	print("  LEAK   core_hp=%d  leaks=%d" % [game.core_node.hp, game.total_leaks])


func _on_core_destroyed() -> void:
	print("GAME OVER: core destroyed at wave %d (core_hp=0, gold=%d, kills=%d, leaks=%d)" % [
		game.wave, game.gold, game.total_kills, game.total_leaks
	])


func _on_victory() -> void:
	print("VICTORY: all %d waves completed (core_hp=%d, gold=%d, kills=%d, leaks=%d)" % [
		game.total_waves, game.core_node.hp, game.gold, game.total_kills, game.total_leaks
	])
