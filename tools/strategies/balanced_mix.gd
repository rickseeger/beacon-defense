class_name BalancedMixStrategy
extends BotStrategy

## Balanced-mix: build all four tower types in a fixed rotation (cheapest first
## so the opening economy can afford each in turn), upgrade the cheapest next
## tier across every type, and periodically sell the weakest tower to fund a
## pricier build. This is the only strategy that exercises the sell action, so
## the library as a whole covers build + upgrade + sell.

const ROTATION: Array = ["archer", "mage", "barracks", "artillery"]
const MAX_SELLS := 4

var _build_index: int = 0
var _sells_done: int = 0


func strategy_id() -> String:
	return "balanced-mix"


func _setup_strategy() -> void:
	_build_index = 0
	_sells_done = 0


func _policy(game: Node) -> void:
	_upgrade(game, ROTATION)
	_rebalance(game)
	if _build(game, ROTATION[_build_index]):
		_build_index = (_build_index + 1) % ROTATION.size()


## Sell the weakest tower to free gold for the next rotation type once the bot
## has at least one of each type built. Bounded by MAX_SELLS so it rebalances
## rather than churns endlessly.
func _rebalance(game: Node) -> void:
	if _sells_done >= MAX_SELLS:
		return
	if _my_towers.size() < ROTATION.size():
		return
	var next_type: String = ROTATION[_build_index]
	if game.gold >= TowerDB.build_cost(next_type):
		return
	var weakest = _lowest_invested()
	if weakest == null:
		return
	_sell(game, weakest)
	_sells_done += 1
