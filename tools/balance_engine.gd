class_name BalanceEngine
extends RefCounted

## BalanceEngine — the balance-harness simulation driver core (node10).
##
## Instantiates the real game controller (scripts/main.gd), drives it tick by
## tick with a scripted bot, and records a per-run log plus a win-rate-vs-wave
## summary. It plays the ACTUAL tower/enemy/wave/loop logic to a real terminal
## state (victory or game-over) — never a shortcut, never rendering.
##
## The run-log schema below is the STABLE INTERFACE that node11 (bot strategies)
## and node12 (metrics as pure functions) build on. Do not rename fields without
## updating those nodes.
##
## Schema (JSON report):
##   meta.schema_version            int     = 1
##   meta.strategy                  str     bot strategy id ("archer")
##   meta.num_games                 int
##   meta.total_waves               int
##   meta.first_seed                int     seed of run 0; run i uses first_seed+i
##   runs[]                         per-run records:
##     run                          int     run index (0-based)
##     seed                         int     seed used
##     outcome                      str     "win" | "loss"
##     final_wave                   int     highest wave reached (>=0)
##     waves_completed              int     waves fully cleared
##     total_kills                  int
##     total_leaks                  int
##     final_gold                   int
##     final_core_hp                int
##     towers_built                 int     cumulative towers built (never sold)
##     towers_upgraded              int     cumulative upgrade actions applied
##     towers_final                 int     towers standing at run end
##     towers_by_type               Dictionary  type_id -> count of that type
##                                   standing at run end (sampled from game.towers)
##     steps                        int     simulation ticks elapsed
##     core_life_history[]          [{wave, core_hp}]  core HP after each wave
##     wave_history[]               per-wave snapshot:
##       wave                       int
##       core_hp                    int     core HP after this wave
##       gold                       int     gold after this wave
##       kills                      int     cumulative kills
##       leaks                      int     cumulative leaks
##       towers                     int     towers standing
##       towers_built               int     cumulative
##       towers_upgraded            int     cumulative
##   summary.num_games              int
##   summary.wins                   int
##   summary.losses                 int
##   summary.win_rate               float   wins / num_games  (in [0,1])
##   summary.win_rate_by_wave[]     [{wave, reached, reached_rate, cleared, cleared_rate}]
##       reached_rate = fraction of runs that reached wave `wave` (survival);
##                      this is the headline "win-rate vs wave" curve.

const MainScript := preload("res://scripts/main.gd")

const DT := 0.05
const MAX_STEPS := 20_000_000
const START_GOLD := BalanceParams.START_GOLD


## Run `num_games` full games (waves 1..total_waves) with `bot` (a BalanceBot),
## each game seeded first_seed + i. Returns the full JSON-able report Dictionary.
## Pure: performs no file I/O, so tests can call it directly.
func run_batch(scene_root: Node, num_games: int, total_waves: int, first_seed: int, bot, difficulty: float = 1.0, economy: float = 1.0, levers: Dictionary = {}) -> Dictionary:
	var runs: Array = []
	for i in range(num_games):
		runs.append(_run_one(scene_root, i, total_waves, first_seed + i, bot, difficulty, economy, levers))
	var summary: Dictionary = _summarize(runs, total_waves, num_games, first_seed, bot)
	return {
		"meta": {
			"schema_version": 1,
			"tree_id": "G29",
			"driver": "balance_harness",
			"strategy": bot.strategy_id() if bot.has_method("strategy_id") else "archer",
			"num_games": num_games,
			"total_waves": total_waves,
			"first_seed": first_seed,
			"difficulty": difficulty,
			"economy": economy,
			"levers": levers,
		},
		"runs": runs,
		"summary": summary,
	}


func _run_one(scene_root: Node, run_index: int, total_waves: int, seed: int, bot, difficulty: float = 1.0, economy: float = 1.0, levers: Dictionary = {}) -> Dictionary:
	bot.setup(seed)

	var g: Node = MainScript.new()
	g.manual_step = true
	scene_root.add_child(g)
	g.state = g.STATE_PLAYING
	g.run_seed = seed
	g.difficulty = difficulty
	g.economy = economy
	g.kill_gold_mult = float(levers.get("kill_gold", 1.0))
	g.wave_clear_mult = float(levers.get("wave_clear", 1.0))
	g.start_gold_mult = float(levers.get("start_gold", 1.0))
	g.build_cost_mult = float(levers.get("build_cost", 1.0))
	g.upgrade_cost_mult = float(levers.get("upgrade_cost", 1.0))
	g.gold = int(round(float(START_GOLD) * economy * g.start_gold_mult))
	g.total_waves = total_waves
	g.start_wave(1)

	var wave_history: Array = []
	var core_life_history: Array = []
	var last_completed: int = 0
	var steps: int = 0

	while steps < MAX_STEPS:
		g.tick(DT)
		bot.step(g)
		steps += 1

		if g.waves_completed > last_completed:
			last_completed = g.waves_completed
			var snap: Dictionary = {
				"wave": last_completed,
				"core_hp": g.core_node.hp,
				"gold": g.gold,
				"kills": g.total_kills,
				"leaks": g.total_leaks,
				"towers": g.towers.size(),
				"towers_built": bot.towers_built,
				"towers_upgraded": bot.towers_upgraded,
			}
			wave_history.append(snap)
			core_life_history.append({"wave": last_completed, "core_hp": g.core_node.hp})

		if g.state == g.STATE_GAME_OVER or g.state == g.STATE_VICTORY:
			break
		if g.core_node.hp <= 0:
			break  # safety: a zero core ends the run even if a wave-completion race reset state

	var outcome: String
	var final_wave: int
	if g.state == g.STATE_VICTORY:
		outcome = "win"
		final_wave = total_waves
	else:
		outcome = "loss"
		final_wave = g.wave

	# Final tower composition by type (ADDITIVE field for node12 strategy_diversity).
	var towers_by_type: Dictionary = {}
	for t in g.towers:
		if t == null or not is_instance_valid(t):
			continue
		var tid: String = t.type_id
		towers_by_type[tid] = int(towers_by_type.get(tid, 0)) + 1

	var record: Dictionary = {
		"run": run_index,
		"seed": seed,
		"outcome": outcome,
		"final_wave": final_wave,
		"waves_completed": g.waves_completed,
		"total_kills": g.total_kills,
		"total_leaks": g.total_leaks,
		"final_gold": g.gold,
		"final_core_hp": g.core_node.hp,
		"towers_built": bot.towers_built,
		"towers_upgraded": bot.towers_upgraded,
		"towers_final": g.towers.size(),
		"towers_by_type": towers_by_type,
		"steps": steps,
		"core_life_history": core_life_history,
		"wave_history": wave_history,
	}

	scene_root.remove_child(g)
	g.free()
	return record


func _summarize(runs: Array, total_waves: int, num_games: int, _first_seed: int, _bot) -> Dictionary:
	var wins := 0
	for r in runs:
		if r["outcome"] == "win":
			wins += 1
	var win_rate: float = float(wins) / float(num_games) if num_games > 0 else 0.0

	var by_wave: Array = []
	for w in range(1, total_waves + 1):
		var reached := 0
		var cleared := 0
		for r in runs:
			if int(r["final_wave"]) >= w:
				reached += 1
			if int(r["waves_completed"]) >= w:
				cleared += 1
		by_wave.append({
			"wave": w,
			"reached": reached,
			"reached_rate": float(reached) / float(num_games) if num_games > 0 else 0.0,
			"cleared": cleared,
			"cleared_rate": float(cleared) / float(num_games) if num_games > 0 else 0.0,
		})

	return {
		"num_games": num_games,
		"total_waves": total_waves,
		"wins": wins,
		"losses": num_games - wins,
		"win_rate": win_rate,
		"win_rate_by_wave": by_wave,
	}


## Serialize the report to pretty-printed JSON text.
func serialize_json(report: Dictionary) -> String:
	return JSON.stringify(report, "\t")


## Serialize the per-run records to CSV text (header + one row per run).
func serialize_csv(report: Dictionary) -> String:
	var header := "run,seed,outcome,final_wave,waves_completed,total_kills,total_leaks,final_gold,final_core_hp,towers_built,towers_upgraded,towers_final,steps"
	var lines: Array = [header]
	for r in report["runs"]:
		lines.append(",".join([
			str(r["run"]), str(r["seed"]), str(r["outcome"]),
			str(r["final_wave"]), str(r["waves_completed"]),
			str(r["total_kills"]), str(r["total_leaks"]),
			str(r["final_gold"]), str(r["final_core_hp"]),
			str(r["towers_built"]), str(r["towers_upgraded"]),
			str(r["towers_final"]), str(r["steps"]),
		]))
	return "\n".join(lines) + "\n"


## Render the win-rate-vs-wave table as plain text for the console.
func render_table(report: Dictionary) -> String:
	var summary: Dictionary = report["summary"]
	var lines: Array = []
	lines.append("WIN-RATE-VS-WAVE  (strategy=%s, games=%d, waves=%d)" % [
		report["meta"]["strategy"], summary["num_games"], summary["total_waves"]])
	lines.append("wave  reached  reached_rate  cleared  cleared_rate")
	for row in summary["win_rate_by_wave"]:
		lines.append("%4d  %7d  %12.3f  %7d  %12.3f" % [
			row["wave"], row["reached"], row["reached_rate"],
			row["cleared"], row["cleared_rate"]])
	lines.append("SUMMARY  wins=%d losses=%d win_rate=%.3f" % [
		summary["wins"], summary["losses"], summary["win_rate"]])
	return "\n".join(lines)
