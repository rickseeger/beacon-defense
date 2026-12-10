extends SceneTree

## G29 Beacon Defense — single-variable economy-lever sensitivity diagnostic (node22).
##
## Runs a REDUCED headless sweep: a handful of representative bot strategies at
## default difficulty (enemy HP 1.0) and a reduced wave count, varying ONE
## economy lever at a time across a small multiplier grid while holding every
## other parameter at its current (1.0) value.
##
## Levers (each maps to a multiplier knob now exposed on scripts/main.gd, all
## defaulting to 1.0 so the shipped game is unchanged):
##   kill_gold     per-kill gold reward
##   wave_clear    wave-clear bonus
##   start_gold    starting gold
##   build_cost    tower build cost
##   upgrade_cost  tower upgrade cost
##
## The tightening direction differs by lever: income levers (kill_gold,
## wave_clear, start_gold) get TIGHTENED by REDUCING the multiplier (a smaller
## number is a harder game); cost levers (build_cost, upgrade_cost) get
## TIGHTENED by RAISING the multiplier (a bigger number is a harder game).
##
##   godot --headless --path . --script res://tools/leverage_sweep.gd \
##       -- --strategies archer-rush,barracks-block,balanced-mix \
##       --games 20 --waves 12 --seed 1000 \
##       --out res://balance-results --name leverage_sensitivity
##
## Output: a flat CSV mapping (lever, multiplier, strategy) -> win-rate plus
## tension / strategy-diversity / avg waves-completed / avg final-core-HP, and a
## plaintext summary that flags the over-generous levers (100%-win plateau at
## 1.0x) and the tightening multiplier at which each breaks out of that plateau.

const EngineScript := preload("res://tools/balance_engine.gd")
const MetricsScript := preload("res://tools/balance_metrics.gd")
const BotLibrary := preload("res://tools/bot_library.gd")

## One lever at a time. `tighten_dir` is "down" (reduce income) or "up"
## (raise cost) — the direction that makes the game HARDER.
const LEVERS := [
	{"id": "kill_gold",     "key": "kill_gold",     "tighten_dir": "down"},
	{"id": "wave_clear",    "key": "wave_clear",    "tighten_dir": "down"},
	{"id": "start_gold",    "key": "start_gold",    "tighten_dir": "down"},
	{"id": "build_cost",    "key": "build_cost",    "tighten_dir": "up"},
	{"id": "upgrade_cost",  "key": "upgrade_cost",  "tighten_dir": "up"},
]

## Small multiplier grid around the baseline (1.0).
const MULTIPLIERS := [0.5, 0.75, 1.0, 1.25, 1.5]

## Difficulty is held at baseline (enemy HP multiplier 1.0) for the whole sweep.
const DIFFICULTY := 1.0
## Economy master knob held at baseline (all single-lever knobs multiply on top).
const ECONOMY := 1.0

const COLUMNS := [
	"lever", "multiplier", "strategy",
	"num_games",
	"win_rate", "tension", "diversity",
	"avg_waves_completed", "avg_final_core_hp",
]

var _rows: Array = []
var _strategies: Array = []
var _num_games: int = 20
var _total_waves: int = 12
var _first_seed: int = 1000
var _out_dir: String = "res://balance-results"
var _name: String = "leverage_sensitivity"
var _verbose: bool = false
var _started := false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var strat_filter := ""
	var i := 0
	while i < args.size():
		var a: String = args[i]
		if a == "--strategies" and i + 1 < args.size():
			strat_filter = args[i + 1]; i += 2
		elif a == "--games" and i + 1 < args.size():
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

	_strategies = _filter_strategies(strat_filter)

	var engine = EngineScript.new()
	var metrics = MetricsScript.new()

	var total_cells: int = _strategies.size() * LEVERS.size() * MULTIPLIERS.size()
	var total_games: int = total_cells * _num_games
	print("LEVERAGE SWEEP: %d strategies x %d levers x %d multipliers = %d cells, %d games/cell, %d waves/game" % [
		_strategies.size(), LEVERS.size(), MULTIPLIERS.size(), total_cells, _num_games, _total_waves])

	var seed_cursor: int = _first_seed
	var t0: int = Time.get_ticks_msec()
	var games_run: int = 0

	for sid in _strategies:
		for lever in LEVERS:
			for mult in MULTIPLIERS:
				var bot = BotLibrary.new_strategy(sid)
				var levers: Dictionary = {str(lever["key"]): float(mult)}
				var report: Dictionary = engine.run_batch(
					root, _num_games, _total_waves, seed_cursor, bot,
					DIFFICULTY, ECONOMY, levers)
				seed_cursor += _num_games
				games_run += _num_games

				var m: Dictionary = metrics.compute_all(report)
				var row: Dictionary = _flatten(str(lever["id"]), mult, sid, report, m)
				_rows.append(row)

				if _verbose:
					print("CELL lever=%-12s mult=%.2f %-16s win=%.3f tension=%.3f div=%.3f waves=%.2f core=%.2f" % [
						row["lever"], mult, sid, row["win_rate"], row["tension"],
						row["diversity"], row["avg_waves_completed"], row["avg_final_core_hp"]])

				await process_frame

	var t1: int = Time.get_ticks_msec()
	var wall_s: float = float(t1 - t0) / 1000.0
	var runs_per_sec: float = float(games_run) / wall_s if wall_s > 0.0 else 0.0

	_write_csv(wall_s, runs_per_sec, games_run)
	_write_txt(wall_s, runs_per_sec, games_run)

	print("LEVERAGE SWEEP DONE: %d cells, %d games in %.2fs -> %.3f runs/sec" % [
		total_cells, games_run, wall_s, runs_per_sec])
	quit(0)


func _filter_strategies(csv: String) -> Array:
	var all: Array = BotLibrary.ids()
	if csv.strip_edges().is_empty():
		return all
	var wanted: Dictionary = {}
	for tok in csv.split(","):
		var k: String = tok.strip_edges()
		if not k.is_empty():
			wanted[k] = true
	var out: Array = []
	for sid in all:
		if wanted.has(sid):
			out.append(sid)
			wanted.erase(sid)
	for missing in wanted.keys():
		print("leverage_sweep: WARNING unknown strategy id '%s' ignored" % str(missing))
	return out


func _flatten(lever_id: String, mult: float, sid: String, report: Dictionary, m: Dictionary) -> Dictionary:
	var wr: Dictionary = m["win_rate_vs_wave"]
	var ten: Dictionary = m["tension"]
	var div: Dictionary = m["strategy_diversity"]
	var runs: Array = report["runs"]
	var wsum := 0.0
	var csum := 0.0
	for r in runs:
		wsum += float(r.get("waves_completed", 0))
		csum += float(r.get("final_core_hp", 0))
	var n := runs.size()
	return {
		"lever": lever_id,
		"multiplier": mult,
		"strategy": sid,
		"num_games": int(report["summary"]["num_games"]),
		"win_rate": float(wr["win_rate"]),
		"tension": float(ten["tension"]),
		"diversity": float(div["diversity"]),
		"avg_waves_completed": wsum / float(n) if n > 0 else 0.0,
		"avg_final_core_hp": csum / float(n) if n > 0 else 0.0,
	}


func _csv_escape(v) -> String:
	var s := str(v)
	if s.find(",") != -1 or s.find("\"") != -1 or s.find("\n") != -1:
		return "\"" + s.replace("\"", "\"\"") + "\""
	return s


# ---------------------------------------------------------------------------
# Analysis: aggregate win rate per lever/multiplier and break-out detection
# ---------------------------------------------------------------------------

func _aggregate_win(lever_id: String, mult: float) -> float:
	var s := 0.0
	var n := 0
	for row in _rows:
		if str(row["lever"]) == lever_id and float(row["multiplier"]) == mult:
			s += float(row["win_rate"])
			n += 1
	return s / float(n) if n > 0 else 0.0


func _win_rate_at(lever_id: String, mult: float, sid: String) -> float:
	for row in _rows:
		if str(row["lever"]) == lever_id and float(row["multiplier"]) == mult and str(row["strategy"]) == sid:
			return float(row["win_rate"])
	return 0.0


## First tightening multiplier (walking away from 1.0 in the harder direction)
## at which the AGGREGATE win rate drops below 1.0. Returns 0.0 when the plateau
## never breaks within the swept grid.
func _break_multiplier(lever_id: String, tighten_dir: String) -> float:
	var order: Array = MULTIPLIERS.duplicate()
	if tighten_dir == "down":
		order.sort()  # ascending: [0.5, 0.75, 1.0, ...] then walk downward from 1.0
	else:
		order.sort()
	# Walk from 1.0 outward in the tightening direction.
	var below := []
	var above := []
	for x in MULTIPLIERS:
		if x < 1.0:
			below.append(x)
		else:
			above.append(x)
	if tighten_dir == "down":
		var scan := below.duplicate()
		scan.reverse()  # 0.75, 0.5
		for x in scan:
			if _aggregate_win(lever_id, x) < 1.0:
				return x
		# also check 1.0 itself just in case
		if _aggregate_win(lever_id, 1.0) < 1.0:
			return 1.0
		return 0.0
	else:
		var scan := above.duplicate()  # 1.0, 1.25, 1.5
		for x in scan:
			if _aggregate_win(lever_id, x) < 1.0:
				return x
		return 0.0


func _summary_lines() -> Array:
	var L: Array = []
	L.append("SINGLE-LEVER SENSITIVITY — aggregate win rate (mean over %d strategies)" % _strategies.size())
	L.append("===========================================================================")
	L.append("difficulty = 1.0 (baseline enemy HP), economy master knob = 1.0")
	L.append("games per cell = %d, waves per game = %d, first seed = %d" % [_num_games, _total_waves, _first_seed])
	L.append("")
	var hdr := "lever          tighten   "
	for x in MULTIPLIERS:
		hdr += "%8.2f" % x
	L.append(hdr)
	for lever in LEVERS:
		var lid: String = str(lever["id"])
		var line := "%-14s %-8s" % [lid, str(lever["tighten_dir"])]
		for x in MULTIPLIERS:
			line += "%8.3f" % _aggregate_win(lid, x)
		L.append(line)
	L.append("")
	L.append("per-strategy win rate (rows: lever x multiplier; columns: strategy)")
	var hdr2 := "lever/mult      "
	for sid in _strategies:
		hdr2 += "%16s" % sid
	L.append(hdr2)
	for lever in LEVERS:
		var lid: String = str(lever["id"])
		for x in MULTIPLIERS:
			var line := "%-14s x%-5.2f" % [lid, x]
			for sid in _strategies:
				line += "%16.3f" % _win_rate_at(lid, x, sid)
			L.append(line)
		L.append("")
	L.append("OVER-GENEROUS LEVER DIAGNOSIS (levers whose 1.0x value is a ~100%%-win plateau)")
	L.append("----------------------------------------------------------------------------")
	for lever in LEVERS:
		var lid: String = str(lever["id"])
		var base: float = _aggregate_win(lid, 1.0)
		var bk: float = _break_multiplier(lid, str(lever["tighten_dir"]))
		var status: String
		if base >= 1.0:
			status = "OVER-GENEROUS at 1.0x (100%% win plateau)"
		else:
			status = "not a 100%% plateau at 1.0x (base win %.3f)" % base
		if bk > 0.0:
			L.append("  %-14s %s -> breaks out of plateau at multiplier %.2f" % [lid, status, bk])
		else:
			if base >= 1.0:
				if str(lever["tighten_dir"]) == "down":
					L.append("  %-14s %s -> NO break even at 0.5x (needs < 0.5 to break)" % [lid, status])
				else:
					L.append("  %-14s %s -> NO break even at 1.5x (needs > 1.5 to break)" % [lid, status])
			else:
				L.append("  %-14s %s" % [lid, status])
	return L


func _write_csv(wall_s: float, runs_per_sec: float, games_run: int) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path: String = abs_dir.path_join(_name + ".csv")
	var lines: Array = []
	lines.append("# G29 Beacon Defense - single-lever economy sensitivity diagnostic (node22)")
	lines.append("# strategies: %s" % " ".join(_strategies))
	lines.append("# levers: %s" % " ".join(LEVERS.map(func(l): return str(l['id']))))
	lines.append("# multipliers: %s" % " ".join(MULTIPLIERS.map(func(x): return str(x))))
	lines.append("# difficulty (enemy-HP mult): %.2f, economy master knob: %.2f" % [DIFFICULTY, ECONOMY])
	lines.append("# games per cell: %d, waves per game: %d, first seed: %d" % [_num_games, _total_waves, _first_seed])
	lines.append("# throughput: %.3f runs/second (%d games in %.2f s)" % [runs_per_sec, games_run, wall_s])
	lines.append("# tightening direction: income levers tighten DOWN (reduce mult), cost levers tighten UP (raise mult)")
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


func _write_txt(wall_s: float, runs_per_sec: float, games_run: int) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var path: String = abs_dir.path_join(_name + ".txt")
	var L: Array = []
	L.append("G29 Beacon Defense - single-lever economy sensitivity diagnostic (node22)")
	L.append("=========================================================================")
	L.append("generated: " + Time.get_datetime_string_from_system())
	L.append("strategies: %s" % " ".join(_strategies))
	L.append("levers: %s" % " ".join(LEVERS.map(func(l): return str(l['id']))))
	L.append("multipliers: %s" % " ".join(MULTIPLIERS.map(func(x): return str(x))))
	L.append("difficulty (enemy-HP mult): %.2f, economy master knob: %.2f" % [DIFFICULTY, ECONOMY])
	L.append("games per cell: %d, waves per game: %d, first seed: %d" % [_num_games, _total_waves, _first_seed])
	L.append("throughput: %.3f runs/second (%d games in %.2f s)" % [runs_per_sec, games_run, wall_s])
	L.append("")
	L.append("Tightening direction: income levers (kill_gold, wave_clear, start_gold) tighten")
	L.append("by REDUCING the multiplier; cost levers (build_cost, upgrade_cost) tighten by")
	L.append("RAISING the multiplier. At 1.0x every lever reproduces the identical baseline.")
	L.append("")
	for sl in _summary_lines():
		L.append(sl)
	L.append("")
	L.append("Column notes:")
	L.append("  win_rate             = fraction of games won in the cell (0..1)")
	L.append("  tension              = near-loss runs that still win (share of all runs)")
	L.append("  diversity            = 1 - dominant-tower fraction across the cell's runs")
	L.append("  avg_waves_completed  = mean waves cleared across the cell's runs")
	L.append("  avg_final_core_hp    = mean core HP at run end (finer break signal than win_rate)")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("cannot write " + path)
		return
	f.store_string("\n".join(L) + "\n")
	f.close()
	print("WROTE " + path)
