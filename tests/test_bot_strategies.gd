extends SceneTree

## G29 Beacon Defense — bot-strategy library contract test (node11).
##
##   godot --headless --path . --script res://tests/test_bot_strategies.gd
##
## Runs EVERY strategy in the library for one full headless game (waves 1..20)
## and asserts the completion contract:
##   1. every emitted build/sell/upgrade action is game-legal — builds land on
##      on-path cells with the cost affordable, upgrades stay within the tier
##      cap and pay the documented cost, sells return a positive refund, and
##      the game controller accepted every one of them (ok == true);
##   2. the tower-type distribution differs measurably across strategies — no
##      two strategies produce the same composition, and each focused strategy
##      is dominated by its signature type while the balanced mix spreads across
##      types and (uniquely) exercises the sell action.
##
## It also writes a durable JSON report to
## res://test-results/node11_bot_strategies.json for the human to inspect.

const EngineScript := preload("res://tools/balance_engine.gd")
const BotLibraryScript := preload("res://tools/bot_library.gd")
const BotStrategyScript := preload("res://tools/bot_strategy.gd")
const MainScript := preload("res://scripts/main.gd")

const TOTAL_WAVES := 20
const FIRST_SEED := 1100

## Independent on-path check: a build cell counts as on-path when its center is
## within one grid cell (40px) of the real baked game path.
const ON_PATH_CHECK_TOLERANCE := 40.0

var checks: int = 0
var failures: int = 0

## strategy_id -> {signature, outcome, final_wave, towers_by_type, actions,
##                 n_build, n_upgrade, n_sell}
var _results: Dictionary = {}

const EXPECTED_DOMINANT := {
	"archer-rush": "archer",
	"mage-focus": "mage",
	"artillery-siege": "artillery",
	"barracks-block": "barracks",
}


func _process(_delta: float) -> bool:
	_run_tests()
	if failures == 0:
		print("BOT STRATEGY TESTS PASSED (%d checks)" % checks)
		quit(0)
	else:
		print("BOT STRATEGY TESTS FAILED: %d/%d checks failed" % [failures, checks])
		quit(1)
	return true


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  PASS: " + label)
	else:
		failures += 1
		print("  FAIL: " + label)


func _run_tests() -> void:
	var engine = EngineScript.new()
	var curve: Curve2D = _bake_curve()

	var ids: Array = BotLibraryScript.ids()
	_check(ids.size() >= 5, "library exposes at least five strategies (got %d)" % ids.size())

	for id in ids:
		_run_one_strategy(engine, curve, id)

	_check_distributions_differ(ids)
	_check_focused_dominance(ids)
	_check_full_economy(ids)

	_write_report(ids)


func _bake_curve() -> Curve2D:
	var g = MainScript.new()
	g.manual_step = true
	root.add_child(g)
	var c: Curve2D = g.curve
	root.remove_child(g)
	g.free()
	return c


## Run one full game for strategy `id`, recording its result and checking every
## action it emitted for legality.
func _run_one_strategy(engine, curve: Curve2D, id: String) -> void:
	print("STRATEGY: %s" % id)
	var bot = BotLibraryScript.new_strategy(id)
	_check(bot != null, "strategy '%s' constructs" % id)
	if bot == null:
		_results[id] = {"signature": "", "outcome": "error", "actions": []}
		return

	var report: Dictionary = engine.run_batch(root, 1, TOTAL_WAVES, FIRST_SEED, bot)
	var run: Dictionary = report["runs"][0]

	var outcome: String = run["outcome"]
	_check(outcome == "win" or outcome == "loss", "%s: reaches a terminal state (got %s)" % [id, outcome])

	var towers_by_type: Dictionary = run["towers_by_type"]
	_check(int(bot.towers_built) >= 1, "%s: builds at least one tower (built %d)" % [id, bot.towers_built])

	_check_actions_legal(bot, curve, id)

	var signature: String = _signature(towers_by_type)
	print("       outcome=%s final_wave=%d towers=%s actions=%d (build=%d upgrade=%d sell=%d)" % [
		outcome, run["final_wave"], signature, bot.actions.size(),
		int(bot.towers_built), int(bot.towers_upgraded), int(bot.towers_sold)])

	_results[id] = {
		"signature": signature,
		"outcome": outcome,
		"final_wave": run["final_wave"],
		"towers_by_type": towers_by_type,
		"n_build": int(bot.towers_built),
		"n_upgrade": int(bot.towers_upgraded),
		"n_sell": int(bot.towers_sold),
		"n_actions": bot.actions.size(),
	}


## The on-path cell set from the library, for membership checks.
func _on_path_set() -> Dictionary:
	var s: Dictionary = {}
	for cell in BotStrategyScript.on_path_cells():
		s[cell] = true
	return s


func _check_actions_legal(bot, curve: Curve2D, id: String) -> void:
	var on_path := _on_path_set()
	_check(not bot.actions.is_empty(), "%s: emitted at least one action" % id)

	var n_build := 0
	var n_upgrade := 0
	var n_sell := 0

	for a in bot.actions:
		var kind: String = a["kind"]
		var ok: bool = a["ok"]
		_check(ok, "%s: %s action accepted by the game" % [id, kind])
		if not ok:
			continue

		if kind == "build":
			n_build += 1
			var type_id: String = a["type"]
			var cell := Vector2i(int(a["cell"][0]), int(a["cell"][1]))
			_check(TowerDB.has_type(type_id), "%s: build type '%s' is valid" % [id, type_id])
			_check(on_path.has(cell), "%s: build cell %s is on-path" % [id, cell])
			var center := BotStrategyScript.cell_center(cell)
			var d: float = center.distance_to(curve.get_closest_point(center))
			_check(d <= ON_PATH_CHECK_TOLERANCE, "%s: build cell %s center within %.0fpx of the real path (%.1fpx)" % [id, cell, ON_PATH_CHECK_TOLERANCE, d])
			_check(int(a["gold_after"]) == int(a["gold_before"]) - TowerDB.build_cost(type_id),
				"%s: build cost %d deducted exactly" % [id, TowerDB.build_cost(type_id)])

		elif kind == "upgrade":
			n_upgrade += 1
			var type_id: String = a["type"]
			var from_level: int = a["from_level"]
			var to_level: int = a["to_level"]
			var max_level: int = TowerDB.max_level(type_id)
			_check(TowerDB.has_type(type_id), "%s: upgrade type '%s' is valid" % [id, type_id])
			_check(from_level >= 1 and from_level < max_level, "%s: upgrade starts below the tier cap (from %d)" % [id, from_level])
			_check(to_level == from_level + 1, "%s: upgrade advances exactly one tier (%d -> %d)" % [id, from_level, to_level])
			_check(to_level <= max_level, "%s: upgrade stays within the tier cap (%d <= %d)" % [id, to_level, max_level])
			_check(int(a["cost"]) == TowerDB.upgrade_cost(type_id, from_level),
				"%s: upgrade cost matches TowerDB (%d)" % [id, TowerDB.upgrade_cost(type_id, from_level)])
			_check(int(a["gold_after"]) == int(a["gold_before"]) - int(a["cost"]),
				"%s: upgrade cost %d deducted exactly" % [id, int(a["cost"])])

		elif kind == "sell":
			n_sell += 1
			var refund: int = a["refund"]
			_check(refund > 0, "%s: sell returned a positive refund (%d)" % [id, refund])
			_check(int(a["gold_after"]) == int(a["gold_before"]) + refund,
				"%s: sell refund %d credited exactly" % [id, refund])
		else:
			_check(false, "%s: unknown action kind '%s'" % [id, kind])

	_check(n_build == int(bot.towers_built), "%s: action log build count matches counter (%d)" % [id, int(bot.towers_built)])
	_check(n_upgrade == int(bot.towers_upgraded), "%s: action log upgrade count matches counter (%d)" % [id, int(bot.towers_upgraded)])
	_check(n_sell == int(bot.towers_sold), "%s: action log sell count matches counter (%d)" % [id, int(bot.towers_sold)])


func _signature(by_type: Dictionary) -> String:
	var parts: Array = []
	for tid in by_type.keys():
		parts.append("%s:%d" % [str(tid), int(by_type[tid])])
	parts.sort()
	return ",".join(parts)


func _check_distributions_differ(ids: Array) -> void:
	print("TEST: tower-type distribution differs across strategies")
	var seen: Dictionary = {}
	for id in ids:
		var sig: String = _results[id]["signature"]
		seen[sig] = id
	_check(seen.size() == ids.size(),
		"all %d strategies produced distinct compositions (got %d distinct)" % [ids.size(), seen.size()])


func _check_focused_dominance(ids: Array) -> void:
	print("TEST: each focused strategy is dominated by its signature type; balanced spreads")
	for id in ids:
		var by_type: Dictionary = _results[id]["towers_by_type"]
		if EXPECTED_DOMINANT.has(id):
			var dom: String = EXPECTED_DOMINANT[id]
			_check(by_type.keys() == [dom] or (by_type.size() == 1 and by_type.has(dom)),
				"%s: composed only of '%s' (got %s)" % [id, dom, _signature(by_type)])
			_check(int(by_type.get(dom, 0)) >= 1, "%s: has at least one '%s' tower" % [id, dom])
		elif id == "balanced-mix":
			_check(by_type.size() >= 2, "balanced-mix spreads across at least two types (got %d: %s)" % [by_type.size(), _signature(by_type)])


func _check_full_economy(ids: Array) -> void:
	print("TEST: the library exercises the full economy (build + upgrade + sell)")
	var total_build := 0
	var total_upgrade := 0
	var total_sell := 0
	for id in ids:
		total_build += int(_results[id]["n_build"])
		total_upgrade += int(_results[id]["n_upgrade"])
		total_sell += int(_results[id]["n_sell"])
	_check(total_build > 0, "library builds towers (%d across all strategies)" % total_build)
	_check(total_upgrade > 0, "library upgrades towers (%d across all strategies)" % total_upgrade)
	_check(total_sell > 0, "library sells towers (%d across all strategies)" % total_sell)
	_check(int(_results["balanced-mix"]["n_sell"]) >= 1, "balanced-mix performs at least one legal sell")


func _write_report(ids: Array) -> void:
	var report := {
		"tree_id": "G29",
		"node_id": 11,
		"test": "bot_strategy_library",
		"total_waves": TOTAL_WAVES,
		"first_seed": FIRST_SEED,
		"strategies": {},
	}
	for id in ids:
		report["strategies"][id] = {
			"outcome": _results[id]["outcome"],
			"final_wave": _results[id]["final_wave"],
			"towers_by_type": _results[id]["towers_by_type"],
			"n_build": _results[id]["n_build"],
			"n_upgrade": _results[id]["n_upgrade"],
			"n_sell": _results[id]["n_sell"],
			"n_actions": _results[id]["n_actions"],
		}

	var out_path: String = ProjectSettings.globalize_path("res://test-results/node11_bot_strategies.json")
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		_check(false, "could not write report to %s" % out_path)
		return
	f.store_string(JSON.stringify(report, "\t"))
	f.close()
	_check(true, "wrote report to %s" % out_path)
