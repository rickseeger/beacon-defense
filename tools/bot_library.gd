class_name BotLibrary
extends RefCounted

## BotLibrary — registry of the node11 bot strategies.
##
## Every strategy shares the BotStrategy base (setup/step/strategy_id) and is
## created fresh per run by the balance harness. ids() / new_strategy(id) /
## all_strategies() let a driver or a test sweep the whole library.

const ArcherRush := preload("res://tools/strategies/archer_rush.gd")
const MageFocus := preload("res://tools/strategies/mage_focus.gd")
const ArtillerySiege := preload("res://tools/strategies/artillery_siege.gd")
const BarracksBlock := preload("res://tools/strategies/barracks_block.gd")
const BalancedMix := preload("res://tools/strategies/balanced_mix.gd")

const REGISTRY := {
	"archer-rush": ArcherRush,
	"mage-focus": MageFocus,
	"artillery-siege": ArtillerySiege,
	"barracks-block": BarracksBlock,
	"balanced-mix": BalancedMix,
}


## All strategy ids, in registration order.
static func ids() -> Array:
	return REGISTRY.keys()


## A fresh strategy instance for `id`, or null when the id is unknown.
static func new_strategy(id: String) -> BotStrategy:
	if not REGISTRY.has(id):
		return null
	return REGISTRY[id].new()


## One fresh instance of every strategy, in registration order.
static func all_strategies() -> Array:
	var out: Array = []
	for id in ids():
		out.append(new_strategy(id))
	return out
