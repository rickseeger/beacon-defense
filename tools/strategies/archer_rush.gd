class_name ArcherRushStrategy
extends BotStrategy

## Archer-rush: flood the path with cheap single-target archers and upgrade them
## greedily (cheapest next tier first). Never sells — it spends every coin on
## more arrows. Mirrors the node10 greedy archer bot as a library strategy.

func strategy_id() -> String:
	return "archer-rush"


func _policy(game: Node) -> void:
	_upgrade(game, ["archer"])
	_build(game, "archer")
