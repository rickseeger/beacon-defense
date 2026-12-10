class_name BarracksBlockStrategy
extends BotStrategy

## Barracks-block: place barracks on the path and upgrade them, relying on
## blocking soldiers to stop and grind down the horde in place. No ranged
## towers, so flying enemies walk straight past — a deliberate hole.

func strategy_id() -> String:
	return "barracks-block"


func _policy(game: Node) -> void:
	_upgrade(game, ["barracks"])
	_build(game, "barracks")
