extends SceneTree

## G29 Beacon Defense — balance smoke-test sweep driver (node14).
##
## Runs every bot strategy across a small difficulty x economy grid and emits a
## flat sample report (CSV + plaintext) with all five BalanceMetrics per cell,
## plus a measured runs/second throughput figure. This proves the pipeline
## terminates and yields real, sensible metrics before the full sweep (node15).
##
##   godot --headless --path . --script res://tools/balance_sweep.gd \
##       -- --games 12 --waves 20 --seed 1000 \
##       --out res://tools --name balance_report_smoke
##
## Args (all optional):
##   --games N       games per grid cell (default 12)
##   --waves W       waves per game / total_waves (default 20)
##   --seed S        first seed (default 1000); each cell uses a fresh seed block
##   --out DIR       output directory (default res://tools)
##   --name PREFIX   output file prefix (default balance_report_smoke)
##   --verbose       print per-cell one-line results
##
## The sweep is driven as a coroutine and `await`s one frame between cells. The
## balance engine runs a whole cell's batch inside a single SceneTree frame;
## yielding between cells lets Godot flush its deferred message queue (redraws,
## deferred frees) so a many-cell sweep does not overflow that fixed-size queue.

const EngineScript := preload("res://tools/balance_engine.gd")
const MetricsScript := preload("res://tools/balance_metrics.gd")
const BotLibrary := preload("res://tools/bot_library.gd")

## Difficulty axis: enemy-HP multiplier applied to every spawned enemy.
const DIFFICULTY_LEVELS := [
	{"id": "easy", "label": "Easy", "hp_mult": 0.8},
	{"id": "normal", "label": "Normal", "hp_mult": 1.0},
	{"id": "hard", "label": "Hard", "hp_mult": 1.3},
]

## Economy axis: gold-income multiplier (kill reward + wave-clear + start gold).
const ECONOMY_LEVELS := [
	{"id": "low", "label": "Low", "gold_mult": 0.7},
	{"id": "normal", "label": "Normal", "gold_mult": 1.0},
	{"id": "high", "label": "High", "gold_mult": 1.5},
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
var _before: Dictionary = {}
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
	var num_games := 12
	var total_waves := 20
	var first_seed := 1000
	var out_dir := "res://tools"
	var name_prefix := "balance_report_smoke"
	var verbose := false
	var before_path := ""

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
		elif a == "--verbose":
			verbose = true; i += 1
		elif a == "--before" and i + 1 < args.size():
			before_path = args[i + 1]; i += 2
		else:
			i += 1

	if before_path != "":
		_load_before_csv(before_path)

	var strategies: Array = BotLibrary.ids()
	var engine = EngineScript.new()
	var metrics = MetricsScript.new()

	var total_cells: int = strategies.size() * DIFFICULTY_LEVELS.size() * ECONOMY_LEVELS.size()
	var total_games: int = total_cells * num_games

	print("BALANCE SWEEP: %d strategies x %d difficulty x %d economy = %d cells, %d games/cell, %d waves/game" % [
		strategies.size(), DIFFICULTY_LEVELS.size(), ECONOMY_LEVELS.size(),
		total_cells, num_games, total_waves])

	var seed_cursor: int = first_seed
	var t0: int = Time.get_ticks_msec()
	var games_run: int = 0

	for sid in strategies:
		for d in DIFFICULTY_LEVELS:
			for e in ECONOMY_LEVELS:
				var bot = BotLibrary.new_strategy(sid)
				var report: Dictionary = engine.run_batch(
					root, num_games, total_waves, seed_cursor, bot,
					float(d["hp_mult"]), float(e["gold_mult"]))
				seed_cursor += num_games
				games_run += num_games

				var m: Dictionary = metrics.compute_all(report)
				var row: Dictionary = _flatten(sid, d["id"], e["id"], report, m)
				_rows.append(row)
				_validate(row)

				if verbose:
					print("CELL %-16s %-8s %-8s win=%.3f tension=%.3f dd=%.3f div=%.3f break=%d steep=%.3f" % [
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
			_warnings.append("cell %s/%s/%s: %s is non-finite (%s)" % [
				row["strategy"], row["difficulty"], row["economy"], k, str(row[k])])
	if int(row["num_games"]) <= 0:
		_warnings.append("cell %s/%s/%s: zero games" % [
			row["strategy"], row["difficulty"], row["economy"]])


func _csv_escape(v) -> String:
	var s := str(v)
	if s.find(",") != -1 or s.find("\"") != -1 or s.find("\n") != -1:
		return "\"" + s.replace("\"", "\"\"") + "\""
	return s


## Load the "before" (pre-tuning) sweep CSV so the report can show a
## degenerate -> tuned comparison. Expects the same flat CSV schema this driver
## emits (comments/header/rows).
func _load_before_csv(path: String) -> void:
	_before = {}
	var abs := ProjectSettings.globalize_path(path)
	var f := FileAccess.open(abs, FileAccess.READ)
	if f == null:
		push_warning("cannot read --before file: " + path)
		return
	var col := {}
	var header_seen := false
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var parts := line.split(",")
		if not header_seen:
			for idx in range(parts.size()):
				col[parts[idx]] = idx
			header_seen = true
			continue
		if not (col.has("strategy") and col.has("wr_win_rate") and col.has("tension") and col.has("dcs_break_wave")):
			break
		var sid := parts[int(col["strategy"])]
		if not _before.has(sid):
			_before[sid] = {"win_rates": [], "tensions": [], "breaks": []}
		_before[sid]["win_rates"].append(float(parts[int(col["wr_win_rate"])]))
		_before[sid]["tensions"].append(float(parts[int(col["tension"])]))
		_before[sid]["breaks"].append(int(parts[int(col["dcs_break_wave"])]))
	f.close()


func _win_range(ws: Array) -> String:
	if ws.is_empty():
		return "-"
	var mn := 1.0
	var mx := 0.0
	for w in ws:
		mn = minf(mn, float(w))
		mx = maxf(mx, float(w))
	return "%.2f..%.2f" % [mn, mx]


func _cells_at(ws: Array, want: float) -> int:
	var n := 0
	for w in ws:
		if absf(float(w) - want) < 1e-9:
			n += 1
	return n


func _avg_win_by_difficulty() -> Dictionary:
	var acc := {}
	for row in _rows:
		var sid: String = row["strategy"]
		var d: String = row["difficulty"]
		if not acc.has(sid):
			acc[sid] = {"easy": [0.0, 0], "normal": [0.0, 0], "hard": [0.0, 0]}
		acc[sid][d][0] += float(row["wr_win_rate"])
		acc[sid][d][1] += 1
	var res := {}
	for sid in acc.keys():
		res[sid] = {}
		for d in ["easy", "normal", "hard"]:
			var pair: Array = acc[sid][d]
			res[sid][d] = float(pair[0]) / float(pair[1]) if int(pair[1]) > 0 else 0.0
	return res


func _ordered_strategy_ids() -> Array:
	var seen := {}
	var out: Array = []
	for row in _rows:
		var sid: String = row["strategy"]
		if not seen.has(sid):
			seen[sid] = true
			out.append(sid)
	return out


func _after_win_rates(sid: String) -> Array:
	var out: Array = []
	for row in _rows:
		if row["strategy"] == sid:
			out.append(float(row["wr_win_rate"]))
	return out


func _before_after_lines() -> Array:
	var L: Array = []
	L.append("BEFORE/AFTER SUMMARY (degenerate node14 -> tuned)")
	L.append("===================================================")
	L.append("strategy          before(win range, 9 cells)   after(win range, 9 cells)   note")
	L.append("----------------  ----------------------------  --------------------------  ------------------------------------")
	for sid in _ordered_strategy_ids():
		var before_ws: Array = []
		if _before.has(sid):
			before_ws = _before[sid]["win_rates"]
		var after_ws: Array = _after_win_rates(sid)
		var note := ""
		var n_after_win: int = _cells_at(after_ws, 1.0)
		var n_after_loss: int = _cells_at(after_ws, 0.0)
		if not before_ws.is_empty():
			if _cells_at(before_ws, 1.0) == 9:
				note = "was all-win;"
			elif _cells_at(before_ws, 0.0) == 9:
				note = "was all-loss;"
		if n_after_win > 0 and n_after_loss > 0:
			note += " now wins %d / loses %d cells" % [n_after_win, n_after_loss]
		else:
			note += " wins %d / loses %d cells" % [n_after_win, n_after_loss]
		L.append("%-16s  %-28s  %-26s  %s" % [sid, _win_range(before_ws), _win_range(after_ws), note])
	L.append("")
	L.append("ACCEPTANCE CHECKS (tuned report):")
	var any_allwin := false
	var any_allloss := false
	var tension_ok := false
	for sid in _ordered_strategy_ids():
		var after_ws: Array = _after_win_rates(sid)
		if _cells_at(after_ws, 1.0) == 9:
			any_allwin = true
		if _cells_at(after_ws, 0.0) == 9:
			any_allloss = true
	for row in _rows:
		if float(row["tension"]) > 0.0:
			tension_ok = true
	var hard_vs_easy_ok := false
	var diff: Dictionary = _avg_win_by_difficulty()
	for sid in diff.keys():
		if float(diff[sid]["hard"]) < float(diff[sid]["easy"]):
			hard_vs_easy_ok = true
	L.append("  (a) no strategy all-100%% and none all-0%%:  %s" % ("PASS" if (not any_allwin and not any_allloss) else "FAIL"))
	L.append("  (b) tension > 0 in at least one cell:         %s" % ("PASS" if tension_ok else "FAIL"))
	L.append("  (c) hard < easy win rate for a strong strategy: %s" % ("PASS" if hard_vs_easy_ok else "FAIL"))
	if not any_allwin and not any_allloss and tension_ok and hard_vs_easy_ok:
		L.append("  RESULT: NON-DEGENERATE (all three conditions hold)")
	else:
		L.append("  RESULT: STILL DEGENERATE (see FAIL lines above)")
	return L

func _write_csv(out_dir: String, name_prefix: String, info: Dictionary) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path: String = abs_dir.path_join(name_prefix + ".csv")

	var lines: Array = []
	lines.append("# G29 Beacon Defense balance tuning report (node16, tuned)")
	lines.append("# grid: 5 strategies x 3 difficulty x 3 economy = %d cells" % int(info["total_cells"]))
	lines.append("# games per cell: %d, waves per game: %d" % [int(info["num_games_per_cell"]), int(info["total_waves"])])
	lines.append("# difficulty (enemy-HP multiplier): easy=0.8 normal=1.0 hard=1.3")
	lines.append("# economy (gold-income multiplier): low=0.7 normal=1.0 high=1.5")
	lines.append("# throughput: %.3f runs/second (%d games in %.2f s)" % [float(info["runs_per_second"]), int(info["total_games"]), float(info["wall_seconds"])])
	for bl in _before_after_lines():
		lines.append("# " + bl)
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
	L.append("G29 Beacon Defense - balance tuning report (node16, tuned)")
	L.append("==================================================")
	L.append("generated: " + Time.get_datetime_string_from_system())
	L.append("grid: 5 strategies x 3 difficulty x 3 economy = %d cells" % int(info["total_cells"]))
	L.append("games per cell: %d   waves per game: %d   first seed: %d" % [
		int(info["num_games_per_cell"]), int(info["total_waves"]), int(info["first_seed"])])
	L.append("")
	L.append("THROUGHPUT: %.3f runs/second  (%d games in %.2f s)" % [
		float(info["runs_per_second"]), int(info["total_games"]), float(info["wall_seconds"])])
	L.append("")
	L.append("Axes:")
	L.append("  difficulty (enemy-HP multiplier): easy=0.8  normal=1.0  hard=1.3")
	L.append("  economy (gold-income multiplier):  low=0.7  normal=1.0  high=1.5")
	L.append("")
	for bl in _before_after_lines():
		L.append(bl)
	L.append("")
	L.append("Metrics per cell (headline values):")
	L.append("  win_rate  = win_rate_vs_wave.win_rate (fraction of games won)")
	L.append("  tension   = tension.tension (near-loss runs that still win)")
	L.append("  density   = decision_density.decision_density (decisions per game-minute)")
	L.append("  diversity = strategy_diversity.diversity (1 - dominant tower fraction)")
	L.append("  break     = difficulty_curve_shape.break_wave (first wave below 50% reach)")
	L.append("  steep     = difficulty_curve_shape.steepness (avg per-wave reach drop)")
	L.append("")
	L.append("strategy          diff     econ    games  win_rate  tension  density  diversity  break  steep")
	L.append("----------------  -------  ------  -----  --------  -------  -------  ---------  -----  -----")
	for row in _rows:
		L.append("%-16s  %-7s  %-6s  %5d  %8.3f  %7.3f  %7.2f  %9.3f  %5d  %.3f" % [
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
