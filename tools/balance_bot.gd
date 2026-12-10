class_name BalanceBot
extends RefCounted

## BalanceBot — a scripted tower-defense bot for the balance harness.
##
## Node10 ships one strategy: the greedy ArcherBot. It is deterministic for a
## given seed and human-like in its simplicity:
##   1. build archer towers at a fixed set of on-path grid cells, tried in a
##      per-seed shuffled order;
##   2. upgrade existing archers whenever affordable (cheapest next tier first);
##   3. buy another archer whenever gold allows and a build cell remains;
##   4. never sell.
##
## The policy is intentionally simple. Node11 will add more bots against this
## same `setup(seed)` / `step(game)` interface; node12 will read the run-log the
## engine records around this bot. Do NOT hard-code game stats here — build and
## upgrade costs come from TowerDB (the single source of truth).

# Fixed on-path build cells (grid col, row). Each cell sits directly on the
# winding path so an archer there has enemies in range for much of their walk.
# Spaced evenly along the whole route, spawn (top-left) to core (bottom-right).
const ARCHER_CELLS: Array = [
	Vector2i(1, 1), Vector2i(3, 2), Vector2i(2, 3), Vector2i(1, 4), Vector2i(1, 7),
	Vector2i(4, 8), Vector2i(6, 5), Vector2i(8, 3), Vector2i(10, 6), Vector2i(13, 8),
	Vector2i(15, 5), Vector2i(18, 3), Vector2i(19, 7), Vector2i(20, 10),
]

const TYPE_ID := "archer"

# Build cells for the next run. Tests may set this to [] to exercise the loss
# (game-over) path with a bot that builds nothing.
var cells: Array = ARCHER_CELLS

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var build_cells: Array = []
var next_build: int = 0

# Per-run counters (read by the engine for the run log).
var towers_built: int = 0
var towers_upgraded: int = 0


## Reset the bot for a fresh run. `seed` makes the build order deterministic.
func setup(seed: int) -> void:
	rng.seed = seed
	build_cells = _shuffled(cells)
	next_build = 0
	towers_built = 0
	towers_upgraded = 0


func _shuffled(a: Array) -> Array:
	var out: Array = a.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


## Advance the greedy policy one simulation tick.
func step(game: Node) -> void:
	_upgrade(game)
	_build(game)


func _upgrade(game: Node) -> void:
	for t in game.towers:
		if t == null or not is_instance_valid(t):
			continue
		if t.type_id != TYPE_ID:
			continue
		while t.level < TowerDB.max_level(t.type_id) and game.gold >= TowerDB.upgrade_cost(t.type_id, t.level):
			if game.upgrade_tower(t):
				towers_upgraded += 1
			else:
				break


func _build(game: Node) -> void:
	while next_build < build_cells.size():
		if game.gold < TowerDB.build_cost(TYPE_ID):
			return
		var cell: Vector2i = build_cells[next_build]
		var t = game.place_tower(cell, TYPE_ID)
		if t == null:
			return
		towers_built += 1
		next_build += 1


## Strategy identifier recorded in the run-log meta (node11 adds new ids here).
func strategy_id() -> String:
	return "archer"
