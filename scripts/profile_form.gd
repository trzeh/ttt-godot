extends Node

signal profile_ready

const AvatarCodec = preload("res://scripts/avatar_codec.gd")
var _submitted := false

@onready var nick_input = %nickInput
@onready var canvas = %canvas

func _on_next_button_pressed():
	if _submitted:
		return
	_submitted = true
	var nick: String = nick_input.text.strip_edges()
	Global.player_name = nick if nick != "" else "Gracz"
	Global.player_hp = Global.max_hp
	LevelManager.current_level = 1
	Global.player_avatar_data = canvas.lines.duplicate(true)
	Global.player_avatar_base64 = AvatarCodec.encode(canvas.lines)
	profile_ready.emit()
