# Buduje brązowy panel z minigrą - wspólne dla trybu solo i multiplayer.
extends RefCounted

const BACKGROUND = preload("res://assets/serverGui/background.svg")
const PANEL_SIZE := Vector2(1728, 972)
# Minigry są projektowane na kolumnę tej szerokości.
const CONTENT_WIDTH := 920.0


static func create(event_script: Script, rng_seed: int = -1) -> Dictionary:
	var wrapper := Control.new()
	wrapper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := TextureRect.new()
	bg.texture = BACKGROUND
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.position = Vector2(112, 49)
	bg.size = PANEL_SIZE
	wrapper.add_child(bg)

	var event_node := Control.new()
	event_node.set_script(event_script)
	event_node.set("rng_seed", rng_seed)
	event_node.position = Vector2((PANEL_SIZE.x - CONTENT_WIDTH) / 2.0, 0)
	event_node.size = Vector2(CONTENT_WIDTH, PANEL_SIZE.y)
	bg.add_child(event_node)

	return {"wrapper": wrapper, "event": event_node}
