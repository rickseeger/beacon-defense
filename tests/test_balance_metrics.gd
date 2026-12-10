extends SceneTree

## Automated test for the five balance metrics (node12).
##
##   godot --headless --path . --script res://tests/test_balance_metrics.gd
##
## Part 1 builds synthetic report Dictionaries for every edge case (empty runs,
## all-win, all-loss, zero steps, monotonic vs non-monotonic difficulty curve,
## one dominant tower composition vs a spread composition) and asserts each
## metric returns the known-correct value.
##
## Part 2 runs a small real batch via BalanceEngine.run_batch (archer bot for a
## win batch, bot.cells=[] for a loss batch), feeds the real reports through
## BalanceMetrics.compute_all, and asserts every metric is a valid number in its
## expected range — plus that the new towers_by_type field is present and correct.

const MetricsScript := preload("res://tools/balance_metrics.gd")
const EngineScript := preload("res://tools/balance_engine.gd")
const BotScript := preload("res://tools/balance_bot.gd")

const EPS := 1e-6

var checks: int = 0
var failures: int = 0


func _process(_delta: float) -> bool:
	_run_tests()
	if failures == 0:
		print("BALANCE METRICS TESTS PASSED (%d checks)" % checks)
		quit(0)
	else:
		print("BALANCE METRICS TESTS FAILED: %d/%d checks failed" % [failures, checks])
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
	test_win_rate_vs_wave()
	test_tension()
	test_decision_density()
	test_strategy_diversity_dominant()
	test_strategy_diversity_spread()
	test_difficulty_monotonic()
	test_difficulty_non_monotonic()
	test_difficulty_no_break()
	test_empty_report()
	test_real_batch()


# ---------------------------------------------------------------------------
# Synthetic fixture helpers
# ---------------------------------------------------------------------------

func _run(d: Dictionary) -> Dictionary:
	var r := {
		"run": 0, "seed": 0, "outcome": "win", "final_wave": 1,
		"waves_completed": 1, "total_kills": 0, "total_leaks": 0,
		"final_gold": 0, "final_core_hp": 20,
		"towers_built": 0, "towers_upgraded": 0, "towers_final": 0,
		"steps": 0, "core_life_history": [], "wave_history": [],
		"towers_by_type": {},
	}
	for k in d:
		r[k] = d[k]
	return r


func _summary_from_runs(runs: Array, total_waves: int) -> Dictionary:
	var wins := 0
	for r in runs:
		if r["outcome"] == "win":
			wins += 1
	var n := runs.size()
	var win_rate: float = float(wins) / float(n) if n > 0 else 0.0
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
			"wave": w, "reached": reached,
			"reached_rate": float(reached) / float(n) if n > 0 else 0.0,
			"cleared": cleared,
			"cleared_rate": float(cleared) / float(n) if n > 0 else 0.0,
		})
	return {
		"num_games": n, "total_waves": total_waves, "wins": wins,
		"losses": n - wins, "win_rate": win_rate, "win_rate_by_wave": by_wave,
	}


func _report(runs: Array, total_waves: int, strategy: String = "archer") -> Dictionary:
	return {
		"meta": {
			"schema_version": 1, "strategy": strategy,
			"num_games": runs.size(), "total_waves": total_waves, "first_seed": 0,
		},
		"runs": runs,
		"summary": _summary_from_runs(runs, total_waves),
	}


func _report_with_rates(rates: Array) -> Dictionary:
	var by_wave: Array = []
	for i in range(rates.size()):
		by_wave.append({
			"wave": i + 1, "reached": 0, "reached_rate": rates[i],
			"cleared": 0, "cleared_rate": 0.0,
		})
	return {
		"meta": {"strategy": "archer"},
		"runs": [],
		"summary": {"win_rate": 0.0, "win_rate_by_wave": by_wave},
	}


func _life(core_hps: Array) -> Array:
	var out: Array = []
	for i in range(core_hps.size()):
		out.append({"wave": i + 1, "core_hp": core_hps[i]})
	return out


# ---------------------------------------------------------------------------
# 1. win_rate_vs_wave
# ---------------------------------------------------------------------------

func test_win_rate_vs_wave() -> void:
	print("TEST: win_rate_vs_wave lifts the curve and the final win rate")
	var runs: Array = [
		_run({"outcome": "win", "final_wave": 3, "waves_completed": 3}),
		_run({"outcome": "win", "final_wave": 3, "waves_completed": 2}),
		_run({"outcome": "loss", "final_wave": 1, "waves_completed": 1}),
	]
	var report := _report(runs, 3)
	var m: Dictionary = MetricsScript.win_rate_vs_wave(report)
	_check(absf(float(m["win_rate"]) - 2.0 / 3.0) < EPS, "win_rate == 2/3 (got %.4f)" % float(m["win_rate"]))
	_check(int(m["num_waves"]) == 3, "num_waves == 3")
	_check((m["by_wave"] as Array).size() == 3, "by_wave has 3 entries")
	_check(absf(float(m["by_wave"][0]["reached_rate"]) - 1.0) < EPS, "wave 1 reached_rate == 1.0")
	_check(absf(float(m["by_wave"][2]["reached_rate"]) - 2.0 / 3.0) < EPS, "wave 3 reached_rate == 2/3")


# ---------------------------------------------------------------------------
# 2. tension
# ---------------------------------------------------------------------------

func test_tension() -> void:
	print("TEST: tension counts low-core runs that still win")
	var runs: Array = [
		_run({"outcome": "win", "core_life_history": _life([20, 3, 8])}),   # near-loss + win
		_run({"outcome": "win", "core_life_history": _life([20, 18])}),     # safe + win
		_run({"outcome": "loss", "core_life_history": _life([20, 4])}),     # near-loss + loss
		_run({"outcome": "loss", "core_life_history": _life([20])}),        # safe + loss
	]
	var report := _report(runs, 3)
	var m: Dictionary = MetricsScript.tension(report)
	_check(int(m["near_loss_runs"]) == 2, "near_loss_runs == 2")
	_check(int(m["near_loss_wins"]) == 1, "near_loss_wins == 1")
	_check(absf(float(m["tension"]) - 0.25) < EPS, "tension == 1/4 (got %.4f)" % float(m["tension"]))
	_check(int(m["near_loss_core_hp_threshold"]) == 5, "near-loss threshold is the named constant 5")


# ---------------------------------------------------------------------------
# 3. decision_density
# ---------------------------------------------------------------------------

func test_decision_density() -> void:
	print("TEST: decision density = decisions per game-minute, zero-steps guarded")
	var runs: Array = [
		_run({"towers_built": 10, "towers_upgraded": 5, "steps": 600}),  # 15 decisions / 0.5 min = 30
		_run({"towers_built": 0, "towers_upgraded": 0, "steps": 0}),     # zero steps -> 0
	]
	var report := _report(runs, 3)
	var m: Dictionary = MetricsScript.decision_density(report)
	_check(absf(float(m["decision_density"]) - 15.0) < EPS, "average density == 15.0 (got %.4f)" % float(m["decision_density"]))
	_check((m["per_run"] as Array).size() == 2, "per_run has 2 entries")
	_check(absf(float(m["per_run"][0]["decision_density"]) - 30.0) < EPS, "run A density == 30.0")
	_check(absf(float(m["per_run"][1]["decision_density"]) - 0.0) < EPS, "zero-step run density == 0.0")
	_check(absf(float(m["aggregate_density"]) - 30.0) < EPS, "aggregate density == 15/0.5 == 30.0")


# ---------------------------------------------------------------------------
# 4. strategy_diversity
# ---------------------------------------------------------------------------

func test_strategy_diversity_dominant() -> void:
	print("TEST: one dominant tower composition reports low diversity")
	var runs: Array = []
	for i in range(3):
		runs.append(_run({"towers_by_type": {"archer": 14}}))
	var report := _report(runs, 3)
	var m: Dictionary = MetricsScript.strategy_diversity(report)
	_check(absf(float(m["dominant_fraction"]) - 1.0) < EPS, "dominant_fraction == 1.0 (single type)")
	_check(absf(float(m["diversity"]) - 0.0) < EPS, "diversity == 0.0 (fully dominated)")
	_check(int(m["num_runs_with_towers"]) == 3, "3 runs with towers")
	_check(int(m["total_towers"]) == 42, "42 towers total")
	_check(int(m["distinct_compositions"]) == 1, "exactly one distinct composition")
	_check(absf(float(m["dominant_composition_fraction"]) - 1.0) < EPS, "one composition used by all runs")
	_check(int(m["composition"]["archer"]) == 42, "aggregate composition is all-archer")


func test_strategy_diversity_spread() -> void:
	print("TEST: a spread composition reports healthy diversity")
	var runs: Array = []
	for i in range(3):
		runs.append(_run({"towers_by_type": {"archer": 5, "mage": 5, "artillery": 4}}))
	var report := _report(runs, 3)
	var m: Dictionary = MetricsScript.strategy_diversity(report)
	var expected_frac: float = 5.0 / 14.0
	_check(absf(float(m["dominant_fraction"]) - expected_frac) < EPS, "dominant_fraction == 5/14 (got %.6f)" % float(m["dominant_fraction"]))
	_check(absf(float(m["diversity"]) - (1.0 - expected_frac)) < EPS, "diversity == 9/14 (got %.6f)" % float(m["diversity"]))
	_check(int(m["distinct_compositions"]) == 1, "same spread composition across runs")
	_check(int(m["composition"]["archer"]) == 15 and int(m["composition"]["mage"]) == 15 and int(m["composition"]["artillery"]) == 12, "aggregate composition sums correctly")
	_check((m["per_strategy"] as Dictionary).has("archer"), "per_strategy reports the archer strategy")
	_check(absf(float(m["per_strategy"]["archer"]["composition_fraction"]["archer"]) - 15.0 / 42.0) < EPS, "per-strategy archer fraction == 15/42")


# ---------------------------------------------------------------------------
# 5. difficulty_curve_shape
# ---------------------------------------------------------------------------

func test_difficulty_monotonic() -> void:
	print("TEST: monotonic reached_rate curve reports monotonic difficulty")
	var report := _report_with_rates([1.0, 0.8, 0.6, 0.4, 0.2])
	var m: Dictionary = MetricsScript.difficulty_curve_shape(report)
	_check(bool(m["monotonic_non_increasing"]), "monotonic_non_increasing == true")
	_check(int(m["break_wave"]) == 4, "break wave == 4 (first below 0.5)")
	_check(absf(float(m["steepness"]) - 0.2) < EPS, "steepness == 0.2 (average per-wave drop)")
	_check(int(m["num_waves"]) == 5, "num_waves == 5")


func test_difficulty_non_monotonic() -> void:
	print("TEST: a recovery dip is flagged non-monotonic")
	var report := _report_with_rates([1.0, 0.9, 0.5, 0.7, 0.3])
	var m: Dictionary = MetricsScript.difficulty_curve_shape(report)
	_check(not bool(m["monotonic_non_increasing"]), "monotonic_non_increasing == false")
	_check(int(m["break_wave"]) == 5, "break wave == 5 (0.5 is not below 0.5)")
	_check(absf(float(m["steepness"]) - 0.175) < EPS, "steepness == 0.175")


func test_difficulty_no_break() -> void:
	print("TEST: a curve that never falls below 0.5 has no break wave")
	var report := _report_with_rates([1.0, 0.9, 0.8, 0.7])
	var m: Dictionary = MetricsScript.difficulty_curve_shape(report)
	_check(bool(m["monotonic_non_increasing"]), "still monotonic")
	_check(int(m["break_wave"]) == -1, "break_wave == -1 (never below 0.5)")
	_check(absf(float(m["steepness"]) - 0.1) < EPS, "steepness == 0.1")


# ---------------------------------------------------------------------------
# Edge case: empty report
# ---------------------------------------------------------------------------

func test_empty_report() -> void:
	print("TEST: empty report returns well-defined values for every metric")
	var report := _report([], 0)
	var all: Dictionary = MetricsScript.compute_all(report)
	_check(absf(float(all["win_rate_vs_wave"]["win_rate"]) - 0.0) < EPS, "empty: win_rate == 0.0")
	_check(absf(float(all["tension"]["tension"]) - 0.0) < EPS, "empty: tension == 0.0")
	_check(int(all["tension"]["num_runs"]) == 0, "empty: num_runs == 0")
	_check(absf(float(all["decision_density"]["decision_density"]) - 0.0) < EPS, "empty: decision_density == 0.0")
	_check(absf(float(all["strategy_diversity"]["diversity"]) - 0.0) < EPS, "empty: diversity == 0.0")
	_check(int(all["strategy_diversity"]["num_runs_with_towers"]) == 0, "empty: no tower runs")
	_check(bool(all["difficulty_curve_shape"]["monotonic_non_increasing"]), "empty: vacuously monotonic")
	_check(int(all["difficulty_curve_shape"]["break_wave"]) == -1, "empty: break_wave == -1")


# ---------------------------------------------------------------------------
# Real batch through BalanceEngine + compute_all
# ---------------------------------------------------------------------------

func test_real_batch() -> void:
	print("TEST: real batch (archer win + no-build loss) flows through compute_all")
	var engine = EngineScript.new()

	var win_bot = BotScript.new()
	var win_report: Dictionary = engine.run_batch(root, 3, 8, 100, win_bot)

	var loss_bot = BotScript.new()
	loss_bot.cells = []
	var loss_report: Dictionary = engine.run_batch(root, 3, 8, 200, loss_bot)

	# Schema regression: towers_by_type present and correct.
	for r in win_report["runs"]:
		_check(r.has("towers_by_type"), "win run has towers_by_type field")
		_check(int(r["towers_by_type"].get("archer", 0)) == int(r["towers_final"]), "win run towers_by_type.archer == towers_final")
	for r in loss_report["runs"]:
		_check(r.has("towers_by_type"), "loss run has towers_by_type field")
		_check((r["towers_by_type"] as Dictionary).size() == 0, "loss run has empty towers_by_type")

	# Combined mixed report (win + loss) for a blended-curve exercise.
	var combined_runs: Array = []
	for r in win_report["runs"]:
		combined_runs.append(r)
	for r in loss_report["runs"]:
		combined_runs.append(r)
	var mixed := _report(combined_runs, 8, "archer")

	for report in [win_report, loss_report, mixed]:
		var m: Dictionary = MetricsScript.compute_all(report)
		var wr: float = float(m["win_rate_vs_wave"]["win_rate"])
		var ten: float = float(m["tension"]["tension"])
		var dd: float = float(m["decision_density"]["decision_density"])
		var div: float = float(m["strategy_diversity"]["diversity"])
		var dom: float = float(m["strategy_diversity"]["dominant_fraction"])
		var steep: float = float(m["difficulty_curve_shape"]["steepness"])
		_check(is_finite(wr) and wr >= 0.0 and wr <= 1.0, "real: win_rate finite in [0,1] (%.3f)" % wr)
		_check(is_finite(ten) and ten >= 0.0 and ten <= 1.0, "real: tension finite in [0,1] (%.3f)" % ten)
		_check(is_finite(dd) and dd >= 0.0, "real: decision_density finite and >= 0 (%.3f)" % dd)
		_check(is_finite(div) and div >= 0.0 and div <= 1.0, "real: diversity finite in [0,1] (%.3f)" % div)
		_check(is_finite(dom) and dom >= 0.0 and dom <= 1.0, "real: dominant_fraction finite in [0,1] (%.3f)" % dom)
		_check(is_finite(steep) and steep >= 0.0, "real: steepness finite and >= 0 (%.3f)" % steep)

	_check(absf(float(win_report["summary"]["win_rate"]) - 1.0) < EPS, "real win batch: win_rate == 1.0")
	_check(absf(float(loss_report["summary"]["win_rate"]) - 0.0) < EPS, "real loss batch: win_rate == 0.0")
	_check(absf(float(mixed["summary"]["win_rate"]) - 0.5) < EPS, "real mixed batch: win_rate == 0.5")

	var win_metrics: Dictionary = MetricsScript.compute_all(win_report)
	_check(absf(float(win_metrics["tension"]["tension"]) - 0.0) < EPS, "real win batch: no near-loss, tension == 0.0")
	_check(float(win_metrics["decision_density"]["decision_density"]) > 0.0, "real win batch: positive decision density")
	var loss_metrics: Dictionary = MetricsScript.compute_all(loss_report)
	_check(absf(float(loss_metrics["strategy_diversity"]["diversity"]) - 0.0) < EPS, "real loss batch: no towers, diversity == 0.0")
	_check(bool(win_metrics["difficulty_curve_shape"]["monotonic_non_increasing"]), "real win batch: flat survival curve is monotonic")
	_check(int(win_metrics["difficulty_curve_shape"]["break_wave"]) == -1, "real win batch: never below 0.5")
