class_name BotStrategy
extends RefCounted

## BotStrategy — base class for the G29 bot-strategy library (node11).
##
## A bot player observes the SAME game-state interface the balance-harness
## driver uses (the main controller Node, scripts/main.gd) and returns legal
## build / sell / upgrade actions. A strategy implements the node10 contract
## unchanged — setup(seed) / step(game) / strategy_id() — so any strategy drops
## straight into BalanceEngine.run_batch.
##
## The base class owns the shared machinery:
##   * the on-path build-cell set: a cell is "on-path" when its center sits
##     within ON_PATH_TOLERANCE of the winding path, so every strategy only
##     ever places towers beside the path (never off in the void);
##   * the action log: every build/upgrade/sell decision is recorded together
##     with the game controller's own accept/reject answer (the single source
##     of truth for legality), so a test can assert "every emitted action is
##     legal";
##   * the economy helpers _build/_upgrade/_sell, which read every cost and
##     tier limit from TowerDB (never a hard-coded stat).
##
## Subclasses override _policy(game) to express one distinct strategy and
## strategy_id() to name it.

const MainScript := preload("res://scripts/main.gd")

# Geometry and state constants taken from the game controller so the bot's
# placement model cannot drift from the real path.
const GRID_CELL: float = MainScript.GRID_CELL
const GRID_COLS: int = MainScript.GRID_COLS
const GRID_ROWS: int = MainScript.GRID_ROWS
const PATH_POINTS: Array = MainScript.PATH_POINTS
const STATE_PLAYING: int = MainScript.STATE_PLAYING
const STATE_GAME_OVER: int = MainScript.STATE_GAME_OVER
const STATE_VICTORY: int = MainScript.STATE_VICTORY

## A cell counts as "on-path" when its center is within this many pixels of the
## path. 22px comfortably covers cells whose center sits on a path line plus
## the half-cell-offset cells the node10 archer bot already builds on.
const ON_PATH_TOLERANCE := 22.0

var rng := RandomNumberGenerator.new()
var seed_value: int = 0

## Action log — every build/upgrade/sell the bot decided to emit this run, each
## annotated with the game controller's accept/reject answer. This is what the
## automated test reads to prove "every emitted action is legal".
var actions: Array = []

## Per-run economy counters (read by BalanceEngine for the run log).
var towers_built: int = 0
var towers_upgraded: int = 0
var towers_sold: int = 0

## Build cells (path-ordered) and the live towers this bot still owns.
var build_cells: Array = []
var _next_build: int = 0
var _my_towers: Array = []


## Reset the bot for a fresh run. `seed` makes placement deterministic.
func setup(seed: int) -> void:
	seed_value = seed
	rng.seed = seed
	actions = []
	towers_built = 0
	towers_upgraded = 0
	towers_sold = 0
	build_cells = on_path_cells()
	_next_build = 0
	_my_towers = []
	_setup_strategy()


## Strategy hook — reorder / slice build_cells, reset per-strategy state.
func _setup_strategy() -> void:
	pass


## Strategy identifier recorded in the run-log meta.
func strategy_id() -> String:
	return "base"


## Advance the policy one simulation tick. No action is ever emitted once the
## run has reached a terminal state (the game refuses placement there anyway).
func step(game: Node) -> void:
	if game.state != STATE_PLAYING:
		return
	_policy(game)


## The strategy's per-tick decision. Subclasses override this.
func _policy(_game: Node) -> void:
	pass


# ---------------------------------------------------------------------------
# On-path placement model
# ---------------------------------------------------------------------------

## Every grid cell whose center is within ON_PATH_TOLERANCE of the path,
## returned in path order (spawn -> core). This is the full legal build set.
static func on_path_cells() -> Array:
	var assigned: Dictionary = {}
	for cy in range(GRID_ROWS):
		for cx in range(GRID_COLS):
			var center := Vector2(cx * GRID_CELL + GRID_CELL * 0.5, cy * GRID_CELL + GRID_CELL * 0.5)
			var best_seg := -1
			var best_t := 0.0
			var best_d := INF
			for si in range(PATH_POINTS.size() - 1):
				var a: Vector2 = PATH_POINTS[si]
				var b: Vector2 = PATH_POINTS[si + 1]
				var p: Dictionary = _seg_params(center, a, b)
				if float(p["dist"]) < best_d:
					best_d = float(p["dist"])
					best_seg = si
					best_t = float(p["t"])
			if best_d <= ON_PATH_TOLERANCE:
				assigned[Vector2i(cx, cy)] = [best_seg, best_t]
	var keys: Array = assigned.keys()
	keys.sort_custom(func(x: Vector2i, y: Vector2i) -> bool:
		var ax: Array = assigned[x]
		var ay: Array = assigned[y]
		if int(ax[0]) != int(ay[0]):
			return int(ax[0]) < int(ay[0])
		return float(ax[1]) < float(ay[1]))
	return keys


## Distance from `p` to the line segment `a`-`b`, plus the projection `t`.
static func _seg_params(p: Vector2, a: Vector2, b: Vector2) -> Dictionary:
	var ab := b - a
	var len2 := ab.length_squared()
	var t := 0.0
	if len2 > 0.0:
		t = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	var closest := a + ab * t
	return {"t": t, "dist": p.distance_to(closest)}


## Center of a grid cell in world pixels (mirrors main.gd's cell_center).
static func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * GRID_CELL + GRID_CELL * 0.5, cell.y * GRID_CELL + GRID_CELL * 0.5)


# ---------------------------------------------------------------------------
# Economy helpers — the only way a strategy mutates the game
# ---------------------------------------------------------------------------

## Build one tower of `type_id` at the next free on-path cell. Returns true if a
## tower was actually placed. Records the action with the game's answer.
func _build(game: Node, type_id: String) -> bool:
	if game.gold < TowerDB.build_cost(type_id):
		return false
	while _next_build < build_cells.size():
		var cell: Vector2i = build_cells[_next_build]
		_next_build += 1
		if game.grid_occupied.has(cell):
			continue
		var gold_before: int = game.gold
		var t = game.place_tower(cell, type_id)
		_record("build", t != null, {
			"type": type_id,
			"cell": [cell.x, cell.y],
			"gold_before": gold_before,
			"gold_after": game.gold,
		})
		if t != null:
			towers_built += 1
			_my_towers.append(t)
			return true
		return false
	return false


## Upgrade towers of the given types, cheapest next-tier first, while affordable
## and under the tier cap. Returns the number of upgrades applied this tick.
func _upgrade(game: Node, type_ids: Array) -> int:
	var count := 0
	while true:
		var best = null
		var best_cost := 0
		for t in _my_towers:
			if t == null or not is_instance_valid(t) or t.is_queued_for_deletion():
				continue
			if not type_ids.has(t.type_id):
				continue
			if t.level >= TowerDB.max_level(t.type_id):
				continue
			var cost: int = TowerDB.upgrade_cost(t.type_id, t.level)
			if game.gold < cost:
				continue
			if best == null or cost < best_cost:
				best = t
				best_cost = cost
		if best == null:
			break
		var from_level: int = best.level
		var gold_before: int = game.gold
		var ok: bool = game.upgrade_tower(best)
		_record("upgrade", ok, {
			"type": best.type_id,
			"from_level": from_level,
			"to_level": best.level,
			"cost": best_cost,
			"gold_before": gold_before,
			"gold_after": game.gold,
		})
		if not ok:
			break
		towers_upgraded += 1
		count += 1
	return count


## Sell one of the bot's own towers, returning the refund (0 on failure). The
## tower is removed from the bot's ownership immediately so it is never acted on
## again. Records the action with the game's answer.
func _sell(game: Node, tower) -> int:
	if tower == null:
		return 0
	# Capture identity BEFORE sell_tower: sell_tower frees the tower immediately
	# (headless-sim safe), so any field read after the call touches freed memory.
	var tid: String = tower.type_id
	var lvl: int = tower.level
	var refund: int = game.sell_tower(tower)
	_record("sell", refund > 0, {
		"type": tid,
		"level": lvl,
		"refund": refund,
		"gold_before": game.gold - refund,
		"gold_after": game.gold,
	})
	if refund > 0:
		towers_sold += 1
		_my_towers.erase(tower)
	return refund


## The bot's weakest (lowest invested-gold) tower still standing, or null.
func _lowest_invested():
	var best = null
	for t in _my_towers:
		if t == null or not is_instance_valid(t) or t.is_queued_for_deletion():
			continue
		if best == null or t.invested < best.invested:
			best = t
	return best


func _record(kind: String, ok: bool, data: Dictionary) -> void:
	data["kind"] = kind
	data["ok"] = ok
	actions.append(data)
