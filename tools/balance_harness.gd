extends SceneTree

## G29 Beacon Defense — balance-harness simulation driver (node10).
##
## Run N full games headlessly with the scripted archer bot and emit a
## win-rate-vs-wave table plus a JSON/CSV run log.
##
##   godot --headless --path . --script res://tools/balance_harness.gd \
##       -- --games 100 --waves 20 --seed 1 --out res://balance-results
##
## Args (all optional):
##   --games N     number of games (default 100)
##   --waves W     waves per game / total_waves (default 20)
##   --seed S      seed of the first game (default 1); game i uses S+i
##   --cells C     cap the bot's build list to the first C on-path cells
##                 (default: all). A smaller budget yields earlier losses and a
##                 decreasing win-rate-vs-wave curve — useful for tuning probes.
##   --out DIR     output directory for balance_run.json / balance_run.csv
##                 (default res://balance-results)
##   --verbose     print each run's one-line result
##
## The JSON run-log schema is documented in tools/balance_engine.gd; it is the
## stable interface for node11 (bot strategies) and node12 (metrics).

const EngineScript := preload("res://tools/balance_engine.gd")
const BotScript := preload("res://tools/balance_bot.gd")


func _process(_delta: float) -> bool:
	var args := OS.get_cmdline_user_args()
	var num_games := 100
	var total_waves := 20
	var first_seed := 1
	var cells := -1
	var out_dir := "res://balance-results"
	var verbose := false

	var i := 0
	while i < args.size():
		var a: String = args[i]
		if a == "--games" and i + 1 < args.size():
			num_games = int(args[i + 1]); i += 2
		elif a == "--waves" and i + 1 < args.size():
			total_waves = int(args[i + 1]); i += 2
		elif a == "--seed" and i + 1 < args.size():
			first_seed = int(args[i + 1]); i += 2
		elif a == "--cells" and i + 1 < args.size():
			cells = int(args[i + 1]); i += 2
		elif a == "--out" and i + 1 < args.size():
			out_dir = args[i + 1]; i += 2
		elif a == "--verbose":
			verbose = true; i += 1
		else:
			i += 1

	var bot = BotScript.new()
	if cells > 0 and cells < bot.cells.size():
		bot.cells = bot.cells.slice(0, cells)

	var engine = EngineScript.new()
	var report: Dictionary = engine.run_batch(root, num_games, total_waves, first_seed, bot)

	if verbose:
		for r in report["runs"]:
			print("RUN %3d seed=%d outcome=%-4s final_wave=%d waves_completed=%d kills=%d leaks=%d core_hp=%d gold=%d towers=%d/%d steps=%d" % [
				r["run"], r["seed"], r["outcome"], r["final_wave"], r["waves_completed"],
				r["total_kills"], r["total_leaks"], r["final_core_hp"], r["final_gold"],
				r["towers_final"], r["towers_built"], r["steps"]])

	print(engine.render_table(report))

	_write_outputs(engine, report, out_dir)
	quit(0)
	return true


func _write_outputs(engine, report: Dictionary, out_dir: String) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var json_path: String = abs_dir.path_join("balance_run.json")
	var csv_path: String = abs_dir.path_join("balance_run.csv")

	var jf := FileAccess.open(json_path, FileAccess.WRITE)
	if jf == null:
		push_error("cannot write " + json_path)
		return
	jf.store_string(engine.serialize_json(report))
	jf.close()

	var cf := FileAccess.open(csv_path, FileAccess.WRITE)
	if cf == null:
		push_error("cannot write " + csv_path)
		return
	cf.store_string(engine.serialize_csv(report))
	cf.close()

	print("WROTE " + json_path)
	print("WROTE " + csv_path)
