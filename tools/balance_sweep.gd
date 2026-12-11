extends SceneTree

## G29 Beacon Defense — full balance sweep driver (node15).
##
## Runs every bot strategy across the FULL difficulty x economy parameter grid
## and emits a flat per-cell report (CSV + plaintext) with all five
## BalanceMetrics per cell, plus:
##   * a measured runs/second throughput figure;
##   * a DIFFICULTY-CURVE SHAPE summary (win rate vs difficulty and vs economy,
##     monotonicity, and where the curve breaks);
##   * a STRATEGY-DIVERSITY CHECK that aggregates every winning run's tower
##     composition and explicitly flags whether any single tower composition
##     dominates the meta.
##
##   godot --headless --path . --script res://tools/balance_sweep.gd \
##       -- --games 40 --waves 20 --seed 1000 \
##       --out res://tools --name balance_report
##
## Args (all optional):
##   --games N       games per grid cell (default 40)
##   --waves W       waves per game / total_waves (default 20)
##   --seed S        first seed (default 1000); each cell uses a fresh seed block
##   --out DIR       output directory (default res://tools)
##   --name PREFIX   output file prefix (default balance_report)
##   --verbose       print per-cell one-line results
##   --diffs LIST    comma-separated difficulty ids to sweep (default: all)
##   --econs LIST    comma-separated economy ids to sweep (default: all)
##
## The sweep is driven as a coroutine and `await`s one frame between cells. The
## balance engine runs a whole cell's batch inside a single SceneTree frame;
## yielding between cells lets Godot flush its deferred message queue (redraws,
## deferred frees) so a many-cell sweep does not overflow that fixed-size queue.

const EngineScript := preload("res://tools/balance_engine.gd")
const MetricsScript := preload("res://tools/balance_metrics.gd")
const BotLibrary := preload("res://tools/bot_library.gd")

## Difficulty axis: enemy-HP multiplier applied to every spawned enemy.
## The smoke test (node14) used a small 3-level grid; the full grid (node15)
## spans 0.5x..2.0x enemy HP so the difficulty curve is resolved end to end.
const DIFFICULTY_LEVELS := [
	{"id": "0.5", "label": "0.5", "hp_mult": 0.5},
	{"id": "0.7", "label": "0.7", "hp_mult": 0.7},
	{"id": "1.0", "label": "1.0", "hp_mult": 1.0},
	{"id": "1.3", "label": "1.3", "hp_mult": 1.3},
	{"id": "1.6", "label": "1.6", "hp_mult": 1.6},
	{"id": "2.0", "label": "2.0", "hp_mult": 2.0},
]

## Economy axis: gold-income multiplier (kill reward + wave-clear + start gold).
## The full grid spans 0.5x..2.0x income to resolve the economy sensitivity.
const ECONOMY_LEVELS := [
	{"id": "0.5", "label": "0.5", "gold_mult": 0.5},
	{"id": "0.75", "label": "0.75", "gold_mult": 0.75},
	{"id": "1.0", "label": "1.0", "gold_mult": 1.0},
	{"id": "1.5", "label": "1.5", "gold_mult": 1.5},
	{"id": "2.0", "label": "2.0", "gold_mult": 2.0},
]

## Flat CSV columns: one row per grid cell, every cell carrying all five metrics.
const COLUMNS := [
	"strategy", "difficulty", "economy",
	"num_games",
	"wr_win_rate", "wr_num_waves",
	"tension", "tension_near_loss_runs", "tension_near_loss_wins",
	"dd_decision_density", "dd_aggregate_density", "dd_total_decisions", "dd_total_minutes",
	"div_diversity", "div_dominant_fraction", "div_num_runs_with_towers", "div_total_towers", "div_distinct_compositions",
	"dcs_monotonic_non_increasing", "dcs_break_wave", "dcs_steepness", "dcs_first_reached_rate", "dcs_last_reached_rate",
]

var _rows: Array = []
var _warnings: Array = []
var _diffs: Array = []
var _econs: Array = []
# Cross-cell accumulators for the strategy-diversity (dominant composition) check.
var _win_tower_counts: Dictionary = {}
var _all_tower_counts: Dictionary = {}
var _win_signatures: Dictionary = {}
var _total_waves: int = 20
var _started := false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	# Return false to keep the main loop alive across the per-cell `await`s;
	# _run() calls quit(0) once the sweep finishes.
	return false


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var num_games := 40
	var total_waves := 20
	var first_seed := 1000
	var out_dir := "res://tools"
	var name_prefix := "balance_report"
	var verbose := false
	var diff_filter := ""
	var econ_filter := ""

	var i := 0
	while i < args.size():
		var a: String = args[i]
		if a == "--games" and i + 1 < args.size():
			num_games = int(args[i + 1]); i += 2
		elif a == "--waves" and i + 1 < args.size():
			total_waves = int(args[i + 1]); i += 2
		elif a == "--seed" and i + 1 < args.size():
			first_seed = int(args[i + 1]); i += 2
		elif a == "--out" and i + 1 < args.size():
			out_dir = args[i + 1]; i += 2
		elif a == "--name" and i + 1 < args.size():
			name_prefix = args[i + 1]; i += 2
		elif a == "--diffs" and i + 1 < args.size():
			diff_filter = args[i + 1]; i += 2
		elif a == "--econs" and i + 1 < args.size():
			econ_filter = args[i + 1]; i += 2
		elif a == "--verbose":
			verbose = true; i += 1
		else:
			i += 1

	_total_waves = total_waves
	_diffs = _filter_levels(DIFFICULTY_LEVELS, diff_filter, "difficulty")
	_econs = _filter_levels(ECONOMY_LEVELS, econ_filter, "economy")

	var strategies: Array = BotLibrary.ids()
	var engine = EngineScript.new()
	var metrics = MetricsScript.new()

	var total_cells: int = strategies.size() * _diffs.size() * _econs.size()
	var total_games: int = total_cells * num_games

	print("BALANCE SWEEP: %d strategies x %d difficulty x %d economy = %d cells, %d games/cell, %d waves/game" % [
		strategies.size(), _diffs.size(), _econs.size(),
		total_cells, num_games, total_waves])

	var seed_cursor: int = first_seed  # kept fixed across cells => difficulty/economy axes are paired (same seed block), not confounded with seed drift
	var t0: int = Time.get_ticks_msec()
	var games_run: int = 0

	for sid in strategies:
		for d in _diffs:
			for e in _econs:
				var bot = BotLibrary.new_strategy(sid)
				var report: Dictionary = engine.run_batch(
					root, num_games, total_waves, seed_cursor, bot,
					float(d["hp_mult"]), float(e["gold_mult"]))
				# seed_cursor intentionally NOT advanced: every cell reuses the same seed
				# block so the difficulty/economy axes are a clean paired comparison.
				games_run += num_games

				_accumulate_composition(report)

				var m: Dictionary = metrics.compute_all(report)
				var row: Dictionary = _flatten(sid, d["id"], e["id"], report, m)
				_rows.append(row)
				_validate(row)

				if verbose:
					print("CELL %-16s d=%s e=%s win=%.3f tension=%.3f dd=%.3f div=%.3f break=%d steep=%.3f" % [
						sid, d["id"], e["id"],
						row["wr_win_rate"], row["tension"], row["dd_decision_density"],
						row["div_diversity"], row["dcs_break_wave"], row["dcs_steepness"]])

				# Yield one frame so Godot flushes the deferred message queue before
				# the next cell's batch (prevents queue overflow on long sweeps).
				await process_frame

	var t1: int = Time.get_ticks_msec()
	var wall_s: float = float(t1 - t0) / 1000.0
	var runs_per_sec: float = float(games_run) / wall_s if wall_s > 0.0 else 0.0

	var info := {
		"num_games_per_cell": num_games,
		"total_waves": total_waves,
		"first_seed": first_seed,
		"total_cells": total_cells,
		"total_games": games_run,
		"wall_seconds": wall_s,
		"runs_per_second": runs_per_sec,
	}

	_write_csv(out_dir, name_prefix, info)
	_write_txt(out_dir, name_prefix, info)

	print("SWEEP DONE: %d cells, %d games in %.2fs -> %.3f runs/sec" % [
		total_cells, games_run, wall_s, runs_per_sec])
	if _warnings.is_empty():
		print("VALIDATION: all %d cells produced finite metrics (no NaN/inf, no empty cells)" % total_cells)
	else:
		print("VALIDATION WARNINGS (%d):" % _warnings.size())
		for w in _warnings:
			print("  - " + w)

	quit(0)


## Accumulate per-run tower composition for the cross-cell diversity check.
func _accumulate_composition(report: Dictionary) -> void:
	for r in report["runs"]:
		var by_type: Dictionary = r.get("towers_by_type", {})
		var sig_parts: Array = []
		var run_total := 0
		for tid in by_type.keys():
			var c: int = int(by_type[tid])
			_all_tower_counts[tid] = int(_all_tower_counts.get(tid, 0)) + c
			run_total += c
			sig_parts.append("%s:%d" % [str(tid), c])
		if str(r.get("outcome", "")) == "win":
			for tid in by_type.keys():
				var c: int = int(by_type[tid])
				_win_tower_counts[tid] = int(_win_tower_counts.get(tid, 0)) + c
			if run_total > 0:
				sig_parts.sort()
				_win_signatures[",".join(sig_parts)] = int(_win_signatures.get(",".join(sig_parts), 0)) + 1


## Flatten one cell's report + five metrics into a single CSV row Dictionary.
func _flatten(sid: String, diff_id: String, econ_id: String, report: Dictionary, m: Dictionary) -> Dictionary:
	var wr: Dictionary = m["win_rate_vs_wave"]
	var ten: Dictionary = m["tension"]
	var dd: Dictionary = m["decision_density"]
	var div: Dictionary = m["strategy_diversity"]
	var dcs: Dictionary = m["difficulty_curve_shape"]
	return {
		"strategy": sid,
		"difficulty": diff_id,
		"economy": econ_id,
		"num_games": int(report["summary"]["num_games"]),
		"wr_win_rate": float(wr["win_rate"]),
		"wr_num_waves": int(wr["num_waves"]),
		"tension": float(ten["tension"]),
		"tension_near_loss_runs": int(ten["near_loss_runs"]),
		"tension_near_loss_wins": int(ten["near_loss_wins"]),
		"dd_decision_density": float(dd["decision_density"]),
		"dd_aggregate_density": float(dd["aggregate_density"]),
		"dd_total_decisions": int(dd["total_decisions"]),
		"dd_total_minutes": float(dd["total_minutes"]),
		"div_diversity": float(div["diversity"]),
		"div_dominant_fraction": float(div["dominant_fraction"]),
		"div_num_runs_with_towers": int(div["num_runs_with_towers"]),
		"div_total_towers": int(div["total_towers"]),
		"div_distinct_compositions": int(div["distinct_compositions"]),
		"dcs_monotonic_non_increasing": bool(dcs["monotonic_non_increasing"]),
		"dcs_break_wave": int(dcs["break_wave"]),
		"dcs_steepness": float(dcs["steepness"]),
		"dcs_first_reached_rate": float(dcs["first_reached_rate"]),
		"dcs_last_reached_rate": float(dcs["last_reached_rate"]),
	}


## Every metric must be a finite number; empty cells are a pipeline failure.
func _validate(row: Dictionary) -> void:
	var numeric_keys := [
		"wr_win_rate", "tension", "dd_decision_density", "dd_aggregate_density",
		"div_diversity", "div_dominant_fraction", "dcs_steepness",
		"dcs_first_reached_rate", "dcs_last_reached_rate",
	]
	for k in numeric_keys:
		if not is_finite(float(row[k])):
			_warnings.append("cell %s/d=%s/e=%s: %s is non-finite (%s)" % [
				row["strategy"], row["difficulty"], row["economy"], k, str(row[k])])
	if int(row["num_games"]) <= 0:
		_warnings.append("cell %s/d=%s/e=%s: zero games" % [
			row["strategy"], row["difficulty"], row["economy"]])


func _csv_escape(v) -> String:
	var s := str(v)
	if s.find(",") != -1 or s.find("\"") != -1 or s.find("\n") != -1:
		return "\"" + s.replace("\"", "\"\"") + "\""
	return s


# ---------------------------------------------------------------------------
# Analysis helpers (difficulty-curve shape + strategy-diversity check)
# ---------------------------------------------------------------------------

## Filter a levels array to the comma-separated `csv` ids (empty => keep all),
## preserving the canonical order. Unknown ids are ignored with a warning.
func _filter_levels(levels: Array, csv: String, axis: String) -> Array:
	if csv.strip_edges().is_empty():
		return levels
	var wanted: Dictionary = {}
	for tok in csv.split(","):
		var k: String = tok.strip_edges()
		if not k.is_empty():
			wanted[k] = true
	var out: Array = []
	for lv in levels:
		var lid: String = str(lv["id"])
		if wanted.has(lid):
			out.append(lv)
			wanted.erase(lid)
	for missing in wanted.keys():
		print("balance_sweep: WARNING unknown %s id '%s' ignored" % [axis, str(missing)])
	return out


func _ordered_strategy_ids() -> Array:
	var seen := {}
	var out: Array = []
	for row in _rows:
		var sid: String = row["strategy"]
		if not seen.has(sid):
			seen[sid] = true
			out.append(sid)
	return out


func _diff_ids() -> Array:
	var out: Array = []
	for d in _diffs:
		out.append(str(d["id"]))
	return out


func _econ_ids() -> Array:
	var out: Array = []
	for e in _econs:
		out.append(str(e["id"]))
	return out


## Mean of a metric over all cells matching (strategy, axis==key).
func _cell_avg(sid: String, axis: String, key: String, metric: String) -> float:
	var s := 0.0
	var n := 0
	for row in _rows:
		if str(row["strategy"]) == sid and str(row[axis]) == key:
			s += float(row[metric])
			n += 1
	return s / float(n) if n > 0 else 0.0


func _non_increasing(vals: Array) -> bool:
	for i in range(vals.size() - 1):
		if vals[i + 1] > vals[i] + 1e-9:
			return false
	return true


func _non_decreasing(vals: Array) -> bool:
	for i in range(vals.size() - 1):
		if vals[i + 1] < vals[i] - 1e-9:
			return false
	return true


## Aggregated (all strategies) win rate per difficulty / economy level.
func _aggregate_curve(axis: String) -> Dictionary:
	var ids: Array = _diff_ids() if axis == "difficulty" else _econ_ids()
	var out := {}
	for k in ids:
		var s := 0.0
		var n := 0
		for row in _rows:
			if str(row[axis]) == k:
				s += float(row["wr_win_rate"])
				n += 1
		out[k] = s / float(n) if n > 0 else 0.0
	return out


func _difficulty_curve_lines() -> Array:
	var L: Array = []
	L.append("DIFFICULTY-CURVE SHAPE")
	L.append("======================")
	var order: Array = _ordered_strategy_ids()
	var diff_ids: Array = _diff_ids()
	var econ_ids: Array = _econ_ids()

	# Win rate vs difficulty (economy collapsed).
	var hdr := "win rate by difficulty (avg over %d economy levels)" % econ_ids.size()
	L.append(hdr)
	var line := "strategy          "
	for d in diff_ids:
		line += "%8s" % str(d)
	L.append(line)
	for sid in order:
		var l := "%-16s" % sid
		for d in diff_ids:
			l += "%8.3f" % _cell_avg(sid, "difficulty", str(d), "wr_win_rate")
		L.append(l)
	L.append("")

	# Monotonicity note per strategy.
	L.append("difficulty monotonicity (should decline as difficulty rises):")
	for sid in order:
		var vals: Array = []
		for d in diff_ids:
			vals.append(_cell_avg(sid, "difficulty", str(d), "wr_win_rate"))
		var ok: bool = _non_increasing(vals)
		L.append("  %-16s %s" % [sid, "monotonic non-increasing" if ok else "NON-MONOTONIC"])
	L.append("")

	# Win rate vs economy (difficulty collapsed).
	L.append("win rate by economy (avg over %d difficulty levels)" % diff_ids.size())
	line = "strategy          "
	for e in econ_ids:
		line += "%8s" % str(e)
	L.append(line)
	for sid in order:
		var l := "%-16s" % sid
		for e in econ_ids:
			l += "%8.3f" % _cell_avg(sid, "economy", str(e), "wr_win_rate")
		L.append(l)
	L.append("")

	# Aggregate curve + shape statement.
	var agg: Dictionary = _aggregate_curve("difficulty")
	var agg_e: Dictionary = _aggregate_curve("economy")
	var first: float = float(agg[diff_ids[0]])
	var last: float = float(agg[diff_ids[diff_ids.size() - 1]])
	var peak_e: float = float(agg_e[econ_ids[econ_ids.size() - 1]])
	var base_e: float = float(agg_e[econ_ids[0]])
	var max_step := 0.0
	var max_step_at := ""
	for i in range(diff_ids.size() - 1):
		var drop: float = float(agg[diff_ids[i]]) - float(agg[diff_ids[i + 1]])
		if drop > max_step:
			max_step = drop
			max_step_at = str(diff_ids[i]) + "->" + str(diff_ids[i + 1])
	L.append("aggregate curve (all strategies):")
	L.append("  win rate at difficulty 0.5 = %.3f, at difficulty 2.0 = %.3f (drop %.3f)" % [first, last, first - last])
	L.append("  steepest single difficulty step: %s (delta -%.3f)" % [max_step_at, max_step])
	L.append("  win rate at economy 0.5 = %.3f, at economy 2.0 = %.3f (gain +%.3f)" % [base_e, peak_e, peak_e - base_e])
	if _non_increasing(_vals(agg, diff_ids)):
		L.append("  SHAPE: smooth, monotonic difficulty curve (win rate falls steadily as enemy HP rises).")
	else:
		L.append("  SHAPE: non-monotonic difficulty curve (a difficulty step does not lower win rate) - see table above.")
	if first > 0.5 and last < 0.5:
		L.append("  SHAPE: full difficulty swing observed - the game goes from winnable to unwinnable within the swept range.")
	elif last >= 0.5:
		L.append("  SHAPE: shallow curve - even the hardest cell stays >= 50%% win rate (game may be too easy at the top end).")
	elif first <= 0.5:
		L.append("  SHAPE: steep curve - even the easiest cell is <= 50%% win rate (game may be too hard at the bottom end).")
	return L


func _vals(agg: Dictionary, ids: Array) -> Array:
	var out: Array = []
	for k in ids:
		out.append(float(agg[k]))
	return out


func _strategy_dominance_lines() -> Array:
	var L: Array = []
	L.append("STRATEGY DOMINANCE (does one bot strategy dominate the grid?)")
	L.append("------------------------------------------------------------")
	L.append("strategy          cells  min_win  max_win  avg_win  note")
	var by_strategy := {}
	var order: Array = []
	for row in _rows:
		var sid: String = row["strategy"]
		if not by_strategy.has(sid):
			by_strategy[sid] = []
			order.append(sid)
		by_strategy[sid].append(float(row["wr_win_rate"]))
	var any_allwin := false
	var any_allloss := false
	for sid in order:
		var ws: Array = by_strategy[sid]
		var mn := 1.0
		var mx := 0.0
		var s := 0.0
		for w in ws:
			mn = minf(mn, w)
			mx = maxf(mx, w)
			s += w
		var avg: float = s / float(ws.size())
		var note := ""
		if mn >= 1.0:
			note = "wins EVERY cell"
			any_allwin = true
		elif mx <= 0.0:
			note = "loses EVERY cell"
			any_allloss = true
		L.append("%-16s  %5d  %8.3f  %8.3f  %7.3f  %s" % [sid, ws.size(), mn, mx, avg, note])
	if not any_allwin and not any_allloss:
		L.append("  RESULT: no single strategy wins or loses every cell -> no dominant strategy.")
	if any_allwin:
		L.append("  RESULT: at least one strategy wins EVERY cell -> that strategy dominates the grid.")
	if any_allloss:
		L.append("  RESULT: at least one strategy loses EVERY cell -> that strategy is unviable.")
	return L


func _diversity_check_lines() -> Array:
	var L: Array = []
	L.append("STRATEGY-DIVERSITY CHECK (single dominant tower composition?)")
	L.append("===========================================================")
	var win_total := 0
	for tid in _win_tower_counts.keys():
		win_total += int(_win_tower_counts[tid])
	if win_total == 0:
		L.append("  no winning run built any towers -> no composition data.")
		L.append("  FLAG: n/a (no towers in winning runs)")
		return L
	var order: Array = []
	for tid in _win_tower_counts.keys():
		order.append(str(tid))
	order.sort()
	var dominant_type := ""
	var dominant_count := 0
	L.append("  tower composition of winning runs (towers standing at end of each win):")
	for tid in order:
		var c: int = int(_win_tower_counts[tid])
		var frac: float = float(c) / float(win_total)
		if c > dominant_count:
			dominant_count = c
			dominant_type = tid
		L.append("    %-12s %6d towers  %6.1f%%" % [tid, c, frac * 100.0])
	var dom_frac: float = float(dominant_count) / float(win_total)
	L.append("  dominant tower type: %s (%.1f%% of winning towers)" % [dominant_type, dom_frac * 100.0])
	var total_sigs := 0
	var dom_sig := ""
	var dom_sig_n := 0
	for sig in _win_signatures.keys():
		total_sigs += int(_win_signatures[sig])
		if int(_win_signatures[sig]) > dom_sig_n:
			dom_sig_n = int(_win_signatures[sig])
			dom_sig = str(sig)
	var dom_sig_frac: float = float(dom_sig_n) / float(total_sigs) if total_sigs > 0 else 0.0
	L.append("  distinct winning compositions: %d   most common: \"%s\" (%.1f%% of wins)" % [_win_signatures.size(), dom_sig, dom_sig_frac * 100.0])
	if dom_frac >= 0.5:
		L.append("  FLAG: YES - a single tower type (%s) dominates winning compositions (%.1f%% >= 50%%)." % [dominant_type, dom_frac * 100.0])
	else:
		L.append("  FLAG: NO - no single tower type dominates (top type %s is %.1f%% < 50%%)." % [dominant_type, dom_frac * 100.0])
	return L


## Combine all summary sections into one ordered list of lines.
func _summary_lines() -> Array:
	var L: Array = []
	L.append_array(_difficulty_curve_lines())
	L.append("")
	L.append_array(_strategy_dominance_lines())
	L.append("")
	L.append_array(_diversity_check_lines())
	return L


func _write_csv(out_dir: String, name_prefix: String, info: Dictionary) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path: String = abs_dir.path_join(name_prefix + ".csv")

	var lines: Array = []
	lines.append("# G29 Beacon Defense - full balance sweep report (node15)")
	lines.append("# grid: %d strategies x %d difficulty x %d economy = %d cells" % [
		BotLibrary.ids().size(), _diffs.size(), _econs.size(), int(info["total_cells"])])
	lines.append("# games per cell: %d, waves per game: %d, first seed: %d" % [
		int(info["num_games_per_cell"]), int(info["total_waves"]), int(info["first_seed"])])
	lines.append("# difficulty (enemy-HP multiplier): %s" % " ".join(_diff_ids()))
	lines.append("# economy (gold-income multiplier): %s" % " ".join(_econ_ids()))
	lines.append("# throughput: %.3f runs/second (%d games in %.2f s)" % [
		float(info["runs_per_second"]), int(info["total_games"]), float(info["wall_seconds"])])
	for sl in _summary_lines():
		lines.append("# " + sl)
	lines.append(",".join(COLUMNS))
	for row in _rows:
		var cells: Array = []
		for c in COLUMNS:
			cells.append(_csv_escape(row[c]))
		lines.append(",".join(cells))

	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("cannot write " + path)
		return
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("WROTE " + path)


func _write_txt(out_dir: String, name_prefix: String, info: Dictionary) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path: String = abs_dir.path_join(name_prefix + ".txt")

	var L: Array = []
	L.append("G29 Beacon Defense - full balance sweep report (node15)")
	L.append("=======================================================")
	L.append("generated: " + Time.get_datetime_string_from_system())
	L.append("grid: %d strategies x %d difficulty x %d economy = %d cells" % [
		BotLibrary.ids().size(), _diffs.size(), _econs.size(), int(info["total_cells"])])
	L.append("games per cell: %d   waves per game: %d   first seed: %d" % [
		int(info["num_games_per_cell"]), int(info["total_waves"]), int(info["first_seed"])])
	L.append("")
	L.append("THROUGHPUT: %.3f runs/second  (%d games in %.2f s)" % [
		float(info["runs_per_second"]), int(info["total_games"]), float(info["wall_seconds"])])
	L.append("")
	L.append("Axes:")
	L.append("  difficulty (enemy-HP multiplier): %s" % " ".join(_diff_ids()))
	L.append("  economy (gold-income multiplier):  %s" % " ".join(_econ_ids()))
	L.append("")
	for sl in _summary_lines():
		L.append(sl)
	L.append("")
	L.append("Metrics per cell (headline values):")
	L.append("  win_rate  = win_rate_vs_wave.win_rate (fraction of games won)")
	L.append("  tension   = tension.tension (near-loss runs that still win)")
	L.append("  density   = decision_density.decision_density (decisions per game-minute)")
	L.append("  diversity = strategy_diversity.diversity (1 - dominant tower fraction)")
	L.append("  break     = difficulty_curve_shape.break_wave (first wave below 50% reach)")
	L.append("  steep     = difficulty_curve_shape.steepness (avg per-wave reach drop)")
	L.append("")
	L.append("strategy          diff   econ    games  win_rate  tension  density  diversity  break  steep")
	L.append("----------------  -----  ------  -----  --------  -------  -------  ---------  -----  -----")
	for row in _rows:
		L.append("%-16s  %-5s  %-6s  %5d  %8.3f  %7.3f  %7.2f  %9.3f  %5d  %.3f" % [
			row["strategy"], row["difficulty"], row["economy"], int(row["num_games"]),
			float(row["wr_win_rate"]), float(row["tension"]), float(row["dd_decision_density"]),
			float(row["div_diversity"]), int(row["dcs_break_wave"]), float(row["dcs_steepness"])])
	L.append("")
	if _warnings.is_empty():
		L.append("VALIDATION: all %d cells produced finite, populated values for all five metrics." % int(info["total_cells"]))
	else:
		L.append("VALIDATION WARNINGS (%d):" % _warnings.size())
		for w in _warnings:
			L.append("  - " + w)

	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("cannot write " + path)
		return
	f.store_string("\n".join(L) + "\n")
	f.close()
	print("WROTE " + path)
