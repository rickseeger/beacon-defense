extends SceneTree

## Automated test for the balance-harness simulation driver (node10).
##
##   godot --headless --path . --script res://tests/test_balance_harness.gd
##
## Asserts the completion contract: the driver yields N valid rows, outcomes are
## in {win, loss}, final_wave >= 0, and win rate is a real number in [0,1].
## Exercises BOTH terminal states by running the archer bot (win) and a
## no-build bot with empty cells (loss), over a small batch.

const EngineScript := preload("res://tools/balance_engine.gd")
const BotScript := preload("res://tools/balance_bot.gd")

var checks: int = 0
var failures: int = 0


func _process(_delta: float) -> bool:
	_run_tests()
	if failures == 0:
		print("BALANCE HARNESS TESTS PASSED (%d checks)" % checks)
		quit(0)
	else:
		print("BALANCE HARNESS TESTS FAILED: %d/%d checks failed" % [failures, checks])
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
	test_win_batch()
	test_loss_batch()
	test_schema_and_roundtrip()


func _assert_valid_rows(report: Dictionary, n: int, expect_outcome: String) -> void:
	var runs: Array = report["runs"]
	_check(runs.size() == n, "yields %d rows (got %d)" % [n, runs.size()])
	for r in runs:
		var outcome: String = r["outcome"]
		_check(outcome == "win" or outcome == "loss", "outcome in {win, loss} (got %s)" % outcome)
		_check(int(r["final_wave"]) >= 0, "final_wave >= 0 (got %d)" % int(r["final_wave"]))
		_check(int(r["waves_completed"]) >= 0, "waves_completed >= 0")
		_check(r.has("wave_history") and r.has("core_life_history"), "run has per-wave history")
		_check(int(r["towers_built"]) >= 0 and int(r["towers_upgraded"]) >= 0, "tower counters present")
	if expect_outcome != "":
		for r in runs:
			_check(r["outcome"] == expect_outcome, "run outcome == %s" % expect_outcome)


func _assert_summary(report: Dictionary, n: int, total_waves: int) -> void:
	var s: Dictionary = report["summary"]
	var win_rate: float = float(s["win_rate"])
	_check(win_rate >= 0.0 and win_rate <= 1.0, "win rate is a real number in [0,1] (got %.3f)" % win_rate)
	_check(int(s["num_games"]) == n, "summary.num_games == %d" % n)
	_check(int(s["wins"]) + int(s["losses"]) == n, "wins + losses == N")
	_check(absf(win_rate - float(s["wins"]) / float(n)) < 1e-9, "win_rate == wins / N")
	var by_wave: Array = s["win_rate_by_wave"]
	_check(by_wave.size() == total_waves, "win_rate_by_wave has %d entries" % total_waves)
	if by_wave.size() > 0:
		var first: Dictionary = by_wave[0]
		_check(absf(float(first["reached_rate"]) - 1.0) < 1e-9, "every run reaches wave 1 (reached_rate==1)")
		for row in by_wave:
			var rr: float = float(row["reached_rate"])
			var cr: float = float(row["cleared_rate"])
			_check(rr >= 0.0 and rr <= 1.0, "reached_rate in [0,1]")
			_check(cr >= 0.0 and cr <= 1.0, "cleared_rate in [0,1]")
			_check(cr <= rr + 1e-9, "cleared_rate <= reached_rate at wave %d" % int(row["wave"]))


func test_win_batch() -> void:
	print("TEST: archer bot batch reaches a win terminal state")
	var engine = EngineScript.new()
	var bot = BotScript.new()
	var report: Dictionary = engine.run_batch(root, 3, 8, 100, bot)
	_assert_valid_rows(report, 3, "win")
	_assert_summary(report, 3, 8)
	_check(int(report["summary"]["wins"]) == 3, "archer bot wins all 3 games at 8 waves")


func test_loss_batch() -> void:
	print("TEST: no-build bot batch reaches a loss terminal state")
	var engine = EngineScript.new()
	var bot = BotScript.new()
	bot.cells = []  # no build cells => no towers => every enemy leaks => core destroyed
	var report: Dictionary = engine.run_batch(root, 3, 8, 200, bot)
	_assert_valid_rows(report, 3, "loss")
	_assert_summary(report, 3, 8)
	_check(int(report["summary"]["losses"]) == 3, "no-build bot loses all 3 games")


func test_schema_and_roundtrip() -> void:
	print("TEST: JSON serialization round-trips and CSV has one row per run")
	var engine = EngineScript.new()
	var bot = BotScript.new()
	var report: Dictionary = engine.run_batch(root, 2, 6, 300, bot)
	var json_text: String = engine.serialize_json(report)
	var parsed = JSON.parse_string(json_text)
	_check(parsed != null, "JSON parses")
	_check(parsed["runs"].size() == 2, "JSON runs count == 2")
	_check(parsed["summary"]["win_rate"] >= 0.0 and parsed["summary"]["win_rate"] <= 1.0, "JSON win_rate in [0,1]")
	var csv_text: String = engine.serialize_csv(report)
	var csv_lines: Array = csv_text.split("\n", false)
	_check(csv_lines.size() == 1 + 2, "CSV has header + 2 data rows (got %d)" % csv_lines.size())
	_check(csv_lines[0].begins_with("run,seed,outcome,final_wave"), "CSV header present")
