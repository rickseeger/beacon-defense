class_name MageFocusStrategy
extends BotStrategy

## Mage-focused: build and upgrade mage towers. Mages are armor-piercing
## splash, so the bot leans on area damage against armored packs; archer and
## artillery are never built.

func strategy_id() -> String:
	return "mage-focus"


func _policy(game: Node) -> void:
	_upgrade(game, ["mage"])
	_build(game, "mage")
