class_name BalanceMetrics
extends RefCounted

## BalanceMetrics — the five balance metrics as PURE functions over a run-log
## report Dictionary (node12).
##
## Every function takes a report Dictionary of the shape produced by
## BalanceEngine.run_batch (schema_version 1, documented in
## tools/balance_engine.gd) and returns a plain Dictionary. None of them touch
## game state, read or write files, or render anything — they are pure
## transformations of the report, deterministic and safe to run headlessly.
##
## The five metrics:
##   1. win_rate_vs_wave       — the reached_rate/cleared_rate survival curve
##                               plus the final win rate.
##   2. tension                — fraction of runs that dip to a near-loss
##                               low-core state and still win.
##   3. decision_density       — meaningful build/upgrade actions per
##                               game-minute.
##   4. strategy_diversity     — tower-composition dominance (within-run spread
##                               plus cross-run composition breakdown).
##   5. difficulty_curve_shape — monotonicity, break wave, and steepness of the
##                               reached_rate curve.
##
## Edge cases (empty runs[], all-win, all-loss, zero steps, no towers) return
## well-defined values; every division is guarded. When a run has no towers its
## composition is undefined and strategy_diversity reports diversity = 0.0 (no
## data, not "healthy").

# --- Shared constants --------------------------------------------------------

## Simulation tick length (seconds) used by BalanceEngine.run_batch.
const DT := 0.05

## Seconds per minute (decision-density normalization).
const SECONDS_PER_MINUTE := 60.0

## Near-loss is defined as the core dropping to at most this fraction of its
## max HP at any point in a run's core_life_history.
const NEAR_LOSS_CORE_FRACTION := 0.25

## scripts/main.gd sets core_max_hp = 20, so 25% of that is 5. The threshold
## is a single named constant rather than a magic number.
const CORE_MAX_HP := 20
const NEAR_LOSS_CORE_HP := 5

## Floating-point tolerance for monotonicity comparison.
const EPSILON := 1e-9


# --- 1. win_rate_vs_wave -----------------------------------------------------

## Lift the per-wave reached_rate/cleared_rate survival curve straight from
## summary.win_rate_by_wave and expose the final win rate beside it.
static func win_rate_vs_wave(report: Dictionary) -> Dictionary:
	var summary: Dictionary = report.get("summary", {})
	var by_wave: Array = summary.get("win_rate_by_wave", [])
	var win_rate: float = float(summary.get("win_rate", 0.0))
	return {
		"win_rate": win_rate,
		"by_wave": by_wave,
		"num_waves": by_wave.size(),
	}


# --- 2. tension --------------------------------------------------------------

## Fraction of runs that reach a near-loss low-core state (core_hp <=
## NEAR_LOSS_CORE_HP at any wave-boundary sample in core_life_history) and still
## win. The denominator is ALL runs, so tension is the share of the population
## that flirts with defeat and comes back.
static func tension(report: Dictionary) -> Dictionary:
	var runs: Array = report.get("runs", [])
	var near_loss_runs := 0
	var near_loss_wins := 0
	for r in runs:
		if _run_reached_near_loss(r):
			near_loss_runs += 1
			if str(r.get("outcome", "")) == "win":
				near_loss_wins += 1
	var n := runs.size()
	var t: float = float(near_loss_wins) / float(n) if n > 0 else 0.0
	return {
		"tension": t,
		"near_loss_runs": near_loss_runs,
		"near_loss_wins": near_loss_wins,
		"num_runs": n,
		"near_loss_core_hp_threshold": NEAR_LOSS_CORE_HP,
		"near_loss_core_fraction": NEAR_LOSS_CORE_FRACTION,
	}


## True when any core-life sample sits at or below the near-loss threshold.
static func _run_reached_near_loss(r: Dictionary) -> bool:
	for sample in r.get("core_life_history", []):
		if float(sample.get("core_hp", CORE_MAX_HP)) <= float(NEAR_LOSS_CORE_HP):
			return true
	return false


# --- 3. decision_density -----------------------------------------------------

## Meaningful decisions per game-minute = (towers_built + towers_upgraded) /
## (steps * DT / 60). Averaged across runs and also reported per run. A run with
## zero elapsed time has no density and contributes 0.0.
static func decision_density(report: Dictionary) -> Dictionary:
	var runs: Array = report.get("runs", [])
	var per_run: Array = []
	var density_sum := 0.0
	var total_decisions := 0
	var total_minutes := 0.0
	for r in runs:
		var decisions: int = int(r.get("towers_built", 0)) + int(r.get("towers_upgraded", 0))
		var steps: int = int(r.get("steps", 0))
		var minutes: float = float(steps) * DT / SECONDS_PER_MINUTE
		var density: float = float(decisions) / minutes if minutes > 0.0 else 0.0
		per_run.append({
			"run": int(r.get("run", 0)),
			"decisions": decisions,
			"minutes": minutes,
			"decision_density": density,
		})
		density_sum += density
		total_decisions += decisions
		total_minutes += minutes
	var n := runs.size()
	var avg: float = density_sum / float(n) if n > 0 else 0.0
	return {
		"decision_density": avg,
		"per_run": per_run,
		"total_decisions": total_decisions,
		"total_minutes": total_minutes,
		"aggregate_density": float(total_decisions) / total_minutes if total_minutes > 0.0 else 0.0,
		"dt": DT,
	}


# --- 4. strategy_diversity ---------------------------------------------------

## Tower-composition dominance. For each run with at least one tower, the
## "dominant fraction" is the share of that run's towers that are the single
## most-common type. A low average fraction (composition is spread, no one
## tower dominates) = healthy diversity. Also reports the aggregate composition
## profile, the cross-run composition concentration, and a per-strategy
## breakdown.
static func strategy_diversity(report: Dictionary) -> Dictionary:
	var runs: Array = report.get("runs", [])
	var frac_sum := 0.0
	var n_tower_runs := 0
	var total_towers := 0
	var composition: Dictionary = {}
	var signatures: Dictionary = {}

	for r in runs:
		var by_type: Dictionary = r.get("towers_by_type", {})
		var run_total := 0
		var max_count := 0
		var sig_parts: Array = []
		for tid in by_type.keys():
			var c: int = int(by_type[tid])
			run_total += c
			if c > max_count:
				max_count = c
			composition[tid] = int(composition.get(tid, 0)) + c
			sig_parts.append("%s:%d" % [str(tid), c])
		if run_total > 0:
			frac_sum += float(max_count) / float(run_total)
			n_tower_runs += 1
			total_towers += run_total
			sig_parts.sort()
			signatures[",".join(sig_parts)] = int(signatures.get(",".join(sig_parts), 0)) + 1

	var dominant_fraction: float = frac_sum / float(n_tower_runs) if n_tower_runs > 0 else 0.0

	var composition_fraction: Dictionary = {}
	for tid in composition.keys():
		composition_fraction[tid] = float(composition[tid]) / float(total_towers) if total_towers > 0 else 0.0

	var distinct_compositions := 0
	var dominant_composition_fraction := 0.0
	var dominant_composition: String = ""
	for sig in signatures.keys():
		distinct_compositions += 1
		var frac: float = float(signatures[sig]) / float(n_tower_runs) if n_tower_runs > 0 else 0.0
		if frac > dominant_composition_fraction:
			dominant_composition_fraction = frac
			dominant_composition = sig

	var per_strategy: Dictionary = {}
	var sid: String = _meta_strategy(report)
	per_strategy[sid] = {
		"runs_with_towers": n_tower_runs,
		"composition": composition,
		"composition_fraction": composition_fraction,
	}

	# No tower-bearing runs => no composition data => diversity is undefined;
	# report 0.0 (neutral, not "healthy") and let num_runs_with_towers signal it.
	var diversity: float = 1.0 - dominant_fraction if n_tower_runs > 0 else 0.0

	return {
		"diversity": diversity,
		"dominant_fraction": dominant_fraction,
		"num_runs_with_towers": n_tower_runs,
		"total_towers": total_towers,
		"composition": composition,
		"composition_fraction": composition_fraction,
		"distinct_compositions": distinct_compositions,
		"dominant_composition_fraction": dominant_composition_fraction,
		"dominant_composition": dominant_composition,
		"per_strategy": per_strategy,
	}


static func _meta_strategy(report: Dictionary) -> String:
	var meta: Dictionary = report.get("meta", {})
	return str(meta.get("strategy", "unknown"))


# --- 5. difficulty_curve_shape ----------------------------------------------

## Compact shape summary of the reached_rate-by-wave curve: whether reached_rate
## is monotonic non-increasing, the first wave where it falls below 0.5 (the
## "break wave", -1 if never), and the overall steepness (average per-wave drop).
static func difficulty_curve_shape(report: Dictionary) -> Dictionary:
	var summary: Dictionary = report.get("summary", {})
	var by_wave: Array = summary.get("win_rate_by_wave", [])
	var rates: Array = []
	for row in by_wave:
		rates.append(float(row.get("reached_rate", 0.0)))

	var n := rates.size()
	var monotonic_non_increasing := true
	for i in range(n - 1):
		if rates[i + 1] > rates[i] + EPSILON:
			monotonic_non_increasing = false
			break

	var break_wave := -1
	for i in range(n):
		if rates[i] < 0.5:
			break_wave = int(by_wave[i].get("wave", i + 1))
			break

	var steepness := 0.0
	var first_rate := 0.0
	var last_rate := 0.0
	if n > 0:
		first_rate = rates[0]
		last_rate = rates[n - 1]
		if n > 1:
			steepness = (first_rate - last_rate) / float(n - 1)

	return {
		"monotonic_non_increasing": monotonic_non_increasing,
		"break_wave": break_wave,
		"steepness": steepness,
		"num_waves": n,
		"first_reached_rate": first_rate,
		"last_reached_rate": last_rate,
	}


# --- aggregate ---------------------------------------------------------------

## Compute all five metrics from one report and return them keyed by name.
static func compute_all(report: Dictionary) -> Dictionary:
	return {
		"win_rate_vs_wave": win_rate_vs_wave(report),
		"tension": tension(report),
		"decision_density": decision_density(report),
		"strategy_diversity": strategy_diversity(report),
		"difficulty_curve_shape": difficulty_curve_shape(report),
	}
