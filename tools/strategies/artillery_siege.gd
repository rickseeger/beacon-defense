class_name ArtillerySiegeStrategy
extends BotStrategy

## Artillery-siege: save for the expensive, slow-firing AoE artillery and stack
## them with upgrades. It cannot shoot flying enemies, so it trades air coverage
## for raw ground damage — a real, measurable weakness in the late waves.

func strategy_id() -> String:
	return "artillery-siege"


func _policy(game: Node) -> void:
	_upgrade(game, ["artillery"])
	_build(game, "artillery")
