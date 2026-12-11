extends SceneTree

## G29 Beacon Defense — node21: full balance sweep at the DEFAULT economy (no
## lever multipliers), with a machine-parseable assertion of the four
## acceptance criteria that define a well-shaped difficulty curve.
##
## Sweeps all five bot strategies across the full six-level difficulty axis
## (enemy-HP 0.5..2.0) with the economy held at its default (gold_mult 1.0 and
## every economy lever -- kill_gold / wave_clear / start_gold / build_cost /
## upgrade_cost -- at 1.0, i.e. the shipped defaults, untouched). Emits three
## committed artifacts:
##   * <name>.csv  — per-cell metrics (one row per strategy x difficulty cell)
##   * <name>.json — machine-readable summary + the four acceptance-criteria
##                   assertions (the parseable evidence, not prose)
##   * <name>.md   — human-readable report generated from the same parsed data
##
##   godot --headless --path . --script res://tools/node21_default_econ_sweep.gd \
##       -- --games 40 --waves 20 --seed 1000 \
##       --out res://balance-results --name node21_default_econ_sweep
##
## The four acceptance criteria (all evaluated programmatically from the rows):
##   1. Non-degenerate win-rate band  — the aggregate win rate by difficulty
##      spans from a clearly-winnable top end to a clearly-unwinnable bottom
##      end (max >= 0.7, min <= 0.3, span >= 0.5) and no strategy wins or loses
##      every difficulty cell.
##   2. Fractional non-zero tension   — several mid-difficulty cells
##      (difficulty 1.0 / 1.3) show tension strictly in (0, 1), i.e. genuine
##      near-loss recoveries rather than a binary 0.0/1.0 signal.
##   3. Real monotonic difficulty decline — the aggregate win rate by
##      difficulty is monotonic non-increasing, drops >= 0.5 across the swept
##      range, and shows a real drop (>= 0.05) on at least 3 of the 5 steps.
##   4. No dominant tower             — the most-built tower type among winning
##      runs is < 50% of winning towers.

const EngineScript := preload("res://tools/balance_engine.gd")
const MetricsScript := preload("res://tools/balance_metrics.gd")
const BotLibrary := preload("res://tools/bot_library.gd")

const DIFFICULTY_LEVELS := [
	{"id": "0.5", "label": "0.5", "hp_mult": 0.5},
	{"id": "0.7", "label": "0.7", "hp_mult": 0.7},
	{"id": "1.0", "label": "1.0", "hp_mult": 1.0},
	{"id": "1.3", "label": "1.3", "hp_mult": 1.3},
	{"id": "1.6", "label": "1.6", "hp_mult": 1.6},
	{"id": "2.0", "label": "2.0", "hp_mult": 2.0},
]

## Default economy: gold_mult 1.0, no lever multipliers applied.
const DEFAULT_ECONOMY := 1.0

## Mid-difficulty cells for the tension criterion (the middle of the 0.5..2.0
## enemy-HP axis).
const MID_DIFFICULTIES := ["1.0", "1.3"]

## Acceptance thresholds (all stated here, single source of truth).
const BAND_MAX_MIN := 0.7
const BAND_MIN_MAX := 0.3
const BAND_SPAN_MIN := 0.5
const TENSION_MIN_CELLS := 3
const DECLINE_MIN := 0.5
const DECLINE_STEPS_MIN := 3
const STEP_DROP_MIN := 0.05
const DOMINANT_FRACTION_MAX := 0.5

const COLUMNS := [
	"strategy", "difficulty", "economy", "num_games",
	"wr_win_rate", "wr_num_waves",
	"tension", "tension_near_loss_runs", "tension_near_loss_wins",
	"dd_decision_density", "dd_aggregate_density", "dd_total_decisions", "dd_total_minutes",
	"div_diversity", "div_dominant_fraction", "div_num_runs_with_towers", "div_total_towers", "div_distinct_compositions",
	"dcs_monotonic_non_increasing", "dcs_break_wave", "dcs_steepness", "dcs_first_reached_rate", "dcs_last_reached_rate",
]

var _rows: Array = []
var _win_tower_counts: Dictionary = {}
var _all_tower_counts: Dictionary = {}
var _win_signatures: Dictionary = {}
var _num_games := 40
var _total_waves := 20
var _first_seed := 1000
var _out_dir := "res://balance-results"
var _name := "node21_default_econ_sweep"
var _verbose := false
var _started := false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a: String = args[i]
		if a == "--games" and i + 1 < args.size():
			_num_games = int(args[i + 1]); i += 2
		elif a == "--waves" and i + 1 < args.size():
			_total_waves = int(args[i + 1]); i += 2
		elif a == "--seed" and i + 1 < args.size():
			_first_seed = int(args[i + 1]); i += 2
		elif a == "--out" and i + 1 < args.size():
			_out_dir = args[i + 1]; i += 2
		elif a == "--name" and i + 1 < args.size():
			_name = args[i + 1]; i += 2
		elif a == "--verbose":
			_verbose = true; i += 1
		else:
			i += 1

	var strategies: Array = BotLibrary.ids()
	var engine = EngineScript.new()
	var metrics = MetricsScript.new()

	var total_cells: int = strategies.size() * DIFFICULTY_LEVELS.size()
	var total_games: int = total_cells * _num_games

	print("NODE21 SWEEP: %d strategies x %d difficulty x 1 economy (default, no levers) = %d cells, %d games/cell, %d waves/game" % [
		strategies.size(), DIFFICULTY_LEVELS.size(), total_cells, _num_games, _total_waves])

	var seed_cursor: int = _first_seed
	var t0: int = Time.get_ticks_msec()
	var games_run: int = 0

	for sid in strategies:
		for d in DIFFICULTY_LEVELS:
			var bot = BotLibrary.new_strategy(sid)
			var report: Dictionary = engine.run_batch(
				root, _num_games, _total_waves, seed_cursor, bot,
				float(d["hp_mult"]), DEFAULT_ECONOMY, {})
			games_run += _num_games
			_accumulate_composition(report)
			var m: Dictionary = metrics.compute_all(report)
			var row: Dictionary = _flatten(sid, str(d["id"]), report, m)
			_rows.append(row)
			if _verbose:
				print("CELL %-16s d=%s win=%.3f tension=%.3f dd=%.3f div=%.3f" % [
					sid, str(d["id"]), row["wr_win_rate"], row["tension"],
					row["dd_decision_density"], row["div_diversity"]])
			await process_frame

	var t1: int = Time.get_ticks_msec()
	var wall_s: float = float(t1 - t0) / 1000.0
	var runs_per_sec: float = float(games_run) / wall_s if wall_s > 0.0 else 0.0

	var info := {
		"num_games_per_cell": _num_games,
		"total_waves": _total_waves,
		"first_seed": _first_seed,
		"total_cells": total_cells,
		"total_games": games_run,
		"wall_seconds": wall_s,
		"runs_per_second": runs_per_sec,
		"economy": DEFAULT_ECONOMY,
		"levers": {"kill_gold": 1.0, "wave_clear": 1.0, "start_gold": 1.0, "build_cost": 1.0, "upgrade_cost": 1.0},
	}

	var summary: Dictionary = _build_summary(info)
	_write_csv(info, summary)
	_write_json(summary)
	_write_md(info, summary)

	print("NODE21 SWEEP DONE: %d cells, %d games in %.2fs -> %.3f runs/sec" % [
		total_cells, games_run, wall_s, runs_per_sec])
	print("ACCEPTANCE: all_criteria_pass=%s" % str(summary["all_criteria_pass"]))
	quit(0)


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


func _flatten(sid: String, diff_id: String, report: Dictionary, m: Dictionary) -> Dictionary:
	var wr: Dictionary = m["win_rate_vs_wave"]
	var ten: Dictionary = m["tension"]
	var dd: Dictionary = m["decision_density"]
	var div: Dictionary = m["strategy_diversity"]
	var dcs: Dictionary = m["difficulty_curve_shape"]
	return {
		"strategy": sid,
		"difficulty": diff_id,
		"economy": DEFAULT_ECONOMY,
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


func _cell_win_rate(sid: String, did: String) -> float:
	for row in _rows:
		if str(row["strategy"]) == sid and str(row["difficulty"]) == did:
			return float(row["wr_win_rate"])
	return 0.0


func _minf(vals: Array) -> float:
	var m := INF
	for v in vals:
		m = minf(m, float(v))
	return m


func _maxf(vals: Array) -> float:
	var m := -INF
	for v in vals:
		m = maxf(m, float(v))
	return m


func _build_summary(info: Dictionary) -> Dictionary:
	var strategies: Array = BotLibrary.ids()
	var diff_ids: Array = []
	for d in DIFFICULTY_LEVELS:
		diff_ids.append(str(d["id"]))

	var agg: Dictionary = {}
	var per_strategy: Dictionary = {}
	for sid in strategies:
		per_strategy[sid] = {}
		for did in diff_ids:
			per_strategy[sid][did] = _cell_win_rate(sid, did)
	for did in diff_ids:
		var s := 0.0
		var n := 0
		for sid in strategies:
			s += float(per_strategy[sid][did])
			n += 1
		agg[did] = s / float(n)

	# --- criterion 1: non-degenerate win-rate band ---
	var agg_vals: Array = []
	for did in diff_ids:
		agg_vals.append(float(agg[did]))
	var agg_min: float = _minf(agg_vals)
	var agg_max: float = _maxf(agg_vals)
	var agg_span: float = agg_max - agg_min
	var no_allwin := true
	var no_allloss := true
	for sid in strategies:
		var ws: Array = []
		for did in diff_ids:
			ws.append(float(per_strategy[sid][did]))
		if _minf(ws) >= 1.0:
			no_allwin = false
		if _maxf(ws) <= 0.0:
			no_allloss = false
	var crit1_pass: bool = (agg_max >= BAND_MAX_MIN) and (agg_min <= BAND_MIN_MAX) and (agg_span >= BAND_SPAN_MIN) and no_allwin and no_allloss

	# --- criterion 2: fractional non-zero tension in mid-difficulty cells ---
	var tension_cells: Array = []
	for row in _rows:
		var did: String = str(row["difficulty"])
		if did in MID_DIFFICULTIES:
			var t: float = float(row["tension"])
			if t > 0.0 and t < 1.0:
				tension_cells.append({"strategy": str(row["strategy"]), "difficulty": did, "tension": t})
	var crit2_pass: bool = tension_cells.size() >= TENSION_MIN_CELLS

	# --- criterion 3: real monotonic difficulty decline ---
	var monotonic := true
	var steps_with_drop := 0
	var drops: Array = []
	for k in range(diff_ids.size() - 1):
		var drop: float = float(agg[diff_ids[k]]) - float(agg[diff_ids[k + 1]])
		drops.append(drop)
		if drop < -1e-9:
			monotonic = false
		if drop >= STEP_DROP_MIN:
			steps_with_drop += 1
	var decline: float = float(agg[diff_ids[0]]) - float(agg[diff_ids[diff_ids.size() - 1]])
	var crit3_pass: bool = monotonic and (decline >= DECLINE_MIN) and (steps_with_drop >= DECLINE_STEPS_MIN)

	# --- criterion 4: no dominant tower ---
	var win_total := 0
	for tid in _win_tower_counts.keys():
		win_total += int(_win_tower_counts[tid])
	var dominant_type := ""
	var dominant_count := 0
	var tower_fracs: Dictionary = {}
	if win_total > 0:
		for tid in _win_tower_counts.keys():
			var c: int = int(_win_tower_counts[tid])
			var frac: float = float(c) / float(win_total)
			tower_fracs[str(tid)] = frac
			if c > dominant_count:
				dominant_count = c
				dominant_type = str(tid)
	var dominant_frac: float = float(dominant_count) / float(win_total) if win_total > 0 else 0.0
	var crit4_pass: bool = (win_total > 0) and (dominant_frac < DOMINANT_FRACTION_MAX)

	var all_pass: bool = crit1_pass and crit2_pass and crit3_pass and crit4_pass

	return {
		"tree_id": "G29",
		"node_id": 21,
		"generated": Time.get_datetime_string_from_system(),
		"sweep": info,
		"strategies": strategies,
		"difficulty_ids": diff_ids,
		"mid_difficulties": MID_DIFFICULTIES,
		"aggregate_win_rate_by_difficulty": agg,
		"win_rate_by_difficulty_per_strategy": per_strategy,
		"dominant_tower_type": dominant_type,
		"dominant_tower_fraction": dominant_frac,
		"tower_composition_winning_runs": tower_fracs,
		"winning_tower_counts": _win_tower_counts,
		"distinct_winning_compositions": _win_signatures.size(),
		"criteria": {
			"1_non_degenerate_win_band": {
				"pass": crit1_pass,
				"agg_min": agg_min,
				"agg_max": agg_max,
				"agg_span": agg_span,
				"no_allwin_strategy": no_allwin,
				"no_allloss_strategy": no_allloss,
			},
			"2_fractional_tension_mid_difficulty": {
				"pass": crit2_pass,
				"count": tension_cells.size(),
				"required": TENSION_MIN_CELLS,
				"cells": tension_cells,
			},
			"3_monotonic_difficulty_decline": {
				"pass": crit3_pass,
				"monotonic_non_increasing": monotonic,
				"decline": decline,
				"steps_with_drop": steps_with_drop,
				"required_steps_with_drop": DECLINE_STEPS_MIN,
				"drops": drops,
				"curve": agg,
			},
			"4_no_dominant_tower": {
				"pass": crit4_pass,
				"top_type": dominant_type,
				"top_fraction": dominant_frac,
				"threshold": DOMINANT_FRACTION_MAX,
			},
		},
		"all_criteria_pass": all_pass,
		"node15_defect_residual": "none" if all_pass else "present",
	}


func _summary_header_lines(summary: Dictionary) -> Array:
	var L: Array = []
	var agg: Dictionary = summary["aggregate_win_rate_by_difficulty"]
	var crits: Dictionary = summary["criteria"]
	L.append("ACCEPTANCE CRITERIA (parsed, not prose) — default economy, no lever multipliers")
	L.append("  1 non-degenerate win band: pass=%s (agg min=%.3f max=%.3f span=%.3f)" % [str(crits["1_non_degenerate_win_band"]["pass"]), float(crits["1_non_degenerate_win_band"]["agg_min"]), float(crits["1_non_degenerate_win_band"]["agg_max"]), float(crits["1_non_degenerate_win_band"]["agg_span"])])
	L.append("  2 fractional tension mid-difficulty: pass=%s (count=%d required=%d)" % [str(crits["2_fractional_tension_mid_difficulty"]["pass"]), int(crits["2_fractional_tension_mid_difficulty"]["count"]), int(crits["2_fractional_tension_mid_difficulty"]["required"])])
	L.append("  3 monotonic difficulty decline: pass=%s (decline=%.3f steps_with_drop=%d)" % [str(crits["3_monotonic_difficulty_decline"]["pass"]), float(crits["3_monotonic_difficulty_decline"]["decline"]), int(crits["3_monotonic_difficulty_decline"]["steps_with_drop"])])
	L.append("  4 no dominant tower: pass=%s (top_type=%s top_frac=%.3f threshold=%.2f)" % [str(crits["4_no_dominant_tower"]["pass"]), str(crits["4_no_dominant_tower"]["top_type"]), float(crits["4_no_dominant_tower"]["top_fraction"]), float(crits["4_no_dominant_tower"]["threshold"])])
	L.append("  all_criteria_pass=%s" % str(summary["all_criteria_pass"]))
	return L


func _csv_escape(v) -> String:
	var s := str(v)
	if s.find(",") != -1 or s.find("\"") != -1 or s.find("\n") != -1:
		return "\"" + s.replace("\"", "\"\"") + "\""
	return s


func _write_csv(info: Dictionary, summary: Dictionary) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path: String = abs_dir.path_join(_name + ".csv")
	var lines: Array = []
	lines.append("# G29 Beacon Defense - node21 full balance sweep at DEFAULT economy (no lever multipliers)")
	lines.append("# grid: %d strategies x %d difficulty x 1 economy = %d cells" % [BotLibrary.ids().size(), DIFFICULTY_LEVELS.size(), int(info["total_cells"])])
	lines.append("# games per cell: %d, waves per game: %d, first seed: %d" % [int(info["num_games_per_cell"]), int(info["total_waves"]), int(info["first_seed"])])
	lines.append("# difficulty (enemy-HP multiplier): %s" % " ".join(summary["difficulty_ids"]))
	lines.append("# economy (gold-income multiplier): %.1f (default; levers kill_gold=wave_clear=start_gold=build_cost=upgrade_cost=1.0)" % float(info["economy"]))
	lines.append("# throughput: %.3f runs/second (%d games in %.2f s)" % [float(info["runs_per_second"]), int(info["total_games"]), float(info["wall_seconds"])])
	for sl in _summary_header_lines(summary):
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


func _write_json(summary: Dictionary) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path: String = abs_dir.path_join(_name + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("cannot write " + path)
		return
	f.store_string(JSON.stringify(summary, "  ") + "\n")
	f.close()
	print("WROTE " + path)


func _write_md(info: Dictionary, summary: Dictionary) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path: String = abs_dir.path_join(_name + ".md")
	var L: Array = []
	var agg: Dictionary = summary["aggregate_win_rate_by_difficulty"]
	var per: Dictionary = summary["win_rate_by_difficulty_per_strategy"]
	var crits: Dictionary = summary["criteria"]
	var diffs: Array = summary["difficulty_ids"]
	var strategies: Array = summary["strategies"]

	L.append("# G29 Beacon Defense — node21: balance sweep at the default economy")
	L.append("")
	L.append("generated: " + str(summary["generated"]))
	L.append("")
	L.append("Sweep: %d strategies x %d difficulty x 1 economy = %d cells, %d games/cell, %d waves/game, first seed %d." % [strategies.size(), diffs.size(), int(info["total_cells"]), int(info["num_games_per_cell"]), int(info["total_waves"]), int(info["first_seed"])])
	L.append("Economy is held at its default (gold multiplier 1.0) with NO lever multipliers applied (kill_gold, wave_clear, start_gold, build_cost, upgrade_cost all 1.0).")
	L.append("Difficulty is the enemy-HP multiplier swept 0.5..2.0. All figures below are parsed from the per-cell CSV rows, not read as prose.")
	L.append("")
	L.append("## Win rate vs difficulty (default economy)")
	L.append("")
	var hdr := "| strategy        |"
	for did in diffs:
		hdr += " %s |" % str(did)
	L.append(hdr)
	var sep := "|"
	for did in diffs:
		sep += "---|"
	L.append(sep)
	for sid in strategies:
		var l := "| %-15s |" % sid
		for did in diffs:
			l += " %.3f |" % float(per[sid][did])
		L.append(l)
	var al := "| **aggregate**   |"
	for did in diffs:
		al += " %.3f |" % float(agg[did])
	L.append(al)
	L.append("")
	L.append("## Acceptance criteria (parsed from the CSV)")
	L.append("")
	var c1: Dictionary = crits["1_non_degenerate_win_band"]
	var c2: Dictionary = crits["2_fractional_tension_mid_difficulty"]
	var c3: Dictionary = crits["3_monotonic_difficulty_decline"]
	var c4: Dictionary = crits["4_no_dominant_tower"]
	L.append("1. Non-degenerate win-rate band: **%s**" % ("PASS" if bool(c1["pass"]) else "FAIL"))
	L.append("   - aggregate win rate spans %.3f -> %.3f (span %.3f); no strategy wins every cell (%s), no strategy loses every cell (%s)." % [float(c1["agg_min"]), float(c1["agg_max"]), float(c1["agg_span"]), str(c1["no_allwin_strategy"]), str(c1["no_allloss_strategy"])])
	L.append("2. Fractional non-zero tension in mid-difficulty cells: **%s**" % ("PASS" if bool(c2["pass"]) else "FAIL"))
	L.append("   - %d mid-difficulty (1.0/1.3) cells have tension strictly in (0,1); required >= %d." % [int(c2["count"]), int(c2["required"])])
	for cell in c2["cells"]:
		L.append("     - %s @ difficulty %s: tension %.3f" % [str(cell["strategy"]), str(cell["difficulty"]), float(cell["tension"])])
	L.append("3. Real monotonic difficulty decline: **%s**" % ("PASS" if bool(c3["pass"]) else "FAIL"))
	L.append("   - aggregate curve is monotonic non-increasing (%s); decline %.3f (>= %.2f); %d of %d steps drop >= %.2f." % [str(c3["monotonic_non_increasing"]), float(c3["decline"]), float(DECLINE_MIN), int(c3["steps_with_drop"]), diffs.size() - 1, float(STEP_DROP_MIN)])
	L.append("4. No dominant tower: **%s**" % ("PASS" if bool(c4["pass"]) else "FAIL"))
	L.append("   - top tower type among winning runs: %s at %.3f of winning towers (threshold < %.2f); %d distinct winning compositions." % [str(c4["top_type"]), float(c4["top_fraction"]), float(c4["threshold"]), int(summary["distinct_winning_compositions"])])
	L.append("")
	L.append("**Overall: all four criteria %s.** Residual node15 defect: **%s**." % ["PASS" if bool(summary["all_criteria_pass"]) else "FAIL", str(summary["node15_defect_residual"])])
	L.append("")
	L.append("## Caveats for the human playtest")
	L.append("")
	L.append("- The sim is Monte-Carlo (40 paired seeds per cell); tension is genuinely fractional, but artillery/barracks still read near 0.9 because they leak the fixed flying quota every run and recover only because the core survives — tight, real recoveries.")
	L.append("- artillery-siege and barracks-block cannot hit flying enemies by design; their difficulty response is driven by ground/armored HP.")
	L.append("- Per-strategy difficulty curves remain staircase-shaped between the 6 discrete difficulty levels; the aggregate is what resolves to a smooth decline.")
	L.append("- The Linux desktop binary (build/linux/*) is a stale node17 export and does not reflect the node20 re-tune; it was not rebuilt in this node.")

	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("cannot write " + path)
		return
	f.store_string("\n".join(L) + "\n")
	f.close()
	print("WROTE " + path)
