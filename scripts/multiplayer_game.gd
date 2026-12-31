# Poczekalnia, rundy i wyniki gry wieloosobowej. Stan przychodzi z serwera.
extends Control

const Protocol = preload("res://scripts/net/protocol.gd")
const AvatarCodec = preload("res://scripts/avatar_codec.gd")
const EventPanel = preload("res://scripts/event_panel.gd")
const BUNGEE = preload("res://assets/global/Bungee-Regular.ttf")
const MENU_BACKGROUND = preload("res://assets/mainMenu/mainMenu.svg")
const PANEL = preload("res://assets/serverGui/background.svg")
const PRIMARY_BUTTON = preload("res://assets/global/buttons/primaryButton.tscn")
const SECONDARY_BUTTON = preload("res://assets/global/buttons/secondaryButton.tscn")

var _my_id := ""
var _view: Control = null
var _event: Control = null
var _status_label: Label = null
var _phase := "lobby"  # lobby, intro, event, waiting, summary, over
var _round := 0
var _intro_generation := 0
var _hp_before := 0
var _last_damage := {}
var _winners: Array = []
var _final_players: Array = []
var _avatars := {}


func _ready() -> void:
	var background := TextureRect.new()
	background.texture = MENU_BACKGROUND
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	Network.message_received.connect(_on_message)
	Network.disconnected.connect(_on_disconnected)

	if not Network.is_authenticated:
		_leave.call_deferred()
		return
	_my_id = str(Network.player_info.get("id", ""))
	PlayerBanner.hide_banner()
	_show_lobby()


func _on_message(type: String, data: Dictionary) -> void:
	match type:
		"lobby":
			if _phase == "lobby":
				_show_lobby()
			elif _phase == "waiting":
				_update_waiting()
			elif _phase == "over":
				_show_game_over()
		"round":
			_last_damage = {}
			_start_round(data)
		"round_result":
			_last_damage = _as_dictionary(data.get("damage"))
			_apply_own_hp()
			_show_summary()
		"game_over":
			_winners = _as_array(data.get("winners"))
			# Kto dołączy po grze, nie trafia do jej rankingu.
			_final_players = _players()
			_show_game_over()


# ---------- przebieg rundy ----------

func _start_round(data: Dictionary) -> void:
	var event_name := str(data.get("event", ""))
	if not Protocol.EVENTS.has(event_name):
		return
	_round = int(Network.lobby_info.get("level", 1))
	_apply_own_hp()
	PlayerBanner.show_banner()

	_phase = "intro"
	var view := _new_view()
	_label(view, "PIĘTRO -%d" % _round, 140, 420)

	# Numer rundy wraca do 1 po rewanżu, więc stare odliczanie poznajemy po liczniku.
	_intro_generation += 1
	var generation := _intro_generation
	await get_tree().create_timer(Protocol.INTRO_TIME).timeout
	if _phase != "intro" or generation != _intro_generation:
		return

	if not _is_alive(_me()):
		_show_waiting("Twój turysta odpadł. Kibicuj reszcie!")
		return
	_launch_event(event_name, int(data.get("seed", 0)))


func _launch_event(event_name: String, rng_seed: int) -> void:
	_phase = "event"
	_hp_before = Global.player_hp
	var panel := EventPanel.create(load(Protocol.event_path(event_name)), rng_seed)
	_event = panel["event"]
	_event.event_completed.connect(_on_event_completed)
	_replace_view(panel["wrapper"])


func _on_event_completed(result: Dictionary) -> void:
	if _phase != "event":
		return
	Network.send({
		"type": "result",
		"level": _round,
		"accepted": result.get("accepted", false),
		"damage": _hp_before - Global.player_hp,
	})
	PlayerBanner.update_banner()
	_show_waiting("Udało się!" if result.get("accepted", false) else "Nie tym razem...")


func _apply_own_hp() -> void:
	var me := _me()
	if me.is_empty():
		return
	Global.player_hp = int(me.get("health", 0))
	PlayerBanner.update_banner()


# ---------- ekrany ----------

func _show_lobby() -> void:
	_phase = "lobby"
	PlayerBanner.hide_banner()
	var view := _new_view(true)
	var players := _players()
	var code := str(Network.lobby_info.get("id", ""))

	_label(view, "KOD LOBBY: %s" % code, 80, 90)
	_button(view, SECONDARY_BUTTON, "KOPIUJ KOD", Vector2(760, 215), Vector2(400, 90), 36, func():
		DisplayServer.clipboard_set(code))
	_label(view, "Gracze %d/%d" % [players.size(), Protocol.MAX_PLAYERS], 40, 325)

	for i in players.size():
		@warning_ignore("integer_division")
		var pos := Vector2(230 + (i % 4) * 375, 400 + (i / 4) * 200)
		var player: Dictionary = players[i]
		_avatar(view, player, pos + Vector2(120, 0), 120)
		var suffix := " (host)" if player["id"] == Network.lobby_info.get("hostId") else ""
		_label_at(view, str(player["nick"]) + suffix, 30, Rect2(pos + Vector2(0, 125), Vector2(360, 50)))

	_button(view, SECONDARY_BUTTON, "WYJDŹ", Vector2(300, 850), Vector2(450, 120), 56, _leave)
	if _is_host():
		var start := _button(view, PRIMARY_BUTTON, "START", Vector2(1170, 850), Vector2(450, 120), 56, func():
			Network.send({"type": "start"}))
		start.disabled = players.size() < Protocol.MIN_PLAYERS
		if start.disabled:
			_label(view, "Potrzeba co najmniej %d graczy" % Protocol.MIN_PLAYERS, 30, 790)
	else:
		_label(view, "Czekamy, aż host rozpocznie grę", 30, 790)


func _show_waiting(headline: String) -> void:
	_phase = "waiting"
	_event = null
	var view := _new_view(true)
	_label(view, headline, 64, 340)
	_status_label = _label(view, "", 40, 500)
	_update_waiting()


func _update_waiting() -> void:
	var alive := _players().filter(_is_alive)
	var done := alive.filter(func(p): return p.get("done", false))
	if is_instance_valid(_status_label):
		_status_label.text = "Gotowi: %d/%d" % [done.size(), alive.size()]


func _show_summary() -> void:
	_phase = "summary"
	_event = null
	var view := _new_view(true)
	_label(view, "PIĘTRO -%d" % _round, 72, 90)
	_scoreboard(view, _players(), 220)


func _show_game_over() -> void:
	_phase = "over"
	_event = null
	PlayerBanner.hide_banner()
	var view := _new_view(true)

	var names: Array = _final_players.filter(func(p): return p["id"] in _winners).map(func(p): return str(p["nick"]))
	var headline := "KONIEC GRY"
	if not names.is_empty():
		headline = ("WYGRYWA: " if names.size() == 1 else "REMIS: ") + ", ".join(names)
	_label(view, headline, 56, 90)

	var ranking := _final_players.duplicate()
	ranking.sort_custom(func(a, b):
		var a_won: bool = a["id"] in _winners
		var b_won: bool = b["id"] in _winners
		if a_won != b_won:
			return a_won
		return a["health"] > b["health"])
	_scoreboard(view, ranking, 190)

	_button(view, SECONDARY_BUTTON, "WYJDŹ", Vector2(300, 850), Vector2(450, 120), 56, _leave)
	if _is_host():
		var again := _button(view, PRIMARY_BUTTON, "JESZCZE RAZ", Vector2(1170, 850), Vector2(450, 120), 48, func():
			Network.send({"type": "start"}))
		again.disabled = _players().size() < Protocol.MIN_PLAYERS


func _scoreboard(view: Control, players: Array, top: float) -> void:
	for i in players.size():
		var player: Dictionary = players[i]
		var y := top + i * 80
		var dead := not _is_alive(player)
		var color := Color(0.6, 0.6, 0.6) if dead else Color.WHITE
		_avatar(view, player, Vector2(420, y), 72)
		var nick := str(player["nick"]) + (" (ty)" if player["id"] == _my_id else "")
		_label_at(view, nick, 36, Rect2(520, y + 10, 520, 60), color, HORIZONTAL_ALIGNMENT_LEFT)
		var hp := "ODPADŁ" if dead else "%d HP" % int(player["health"])
		_label_at(view, hp, 36, Rect2(1060, y + 10, 260, 60), color, HORIZONTAL_ALIGNMENT_RIGHT)
		var damage := int(_last_damage.get(player["id"], 0))
		if damage > 0:
			_label_at(view, "-%d" % damage, 36, Rect2(1340, y + 10, 160, 60), Color(1.0, 0.45, 0.4))


# ---------- pomocnicze ----------

func _new_view(with_panel: bool = false) -> Control:
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if with_panel:
		var panel := TextureRect.new()
		panel.texture = PANEL
		panel.position = Vector2(96, 54)
		view.add_child(panel)
	_replace_view(view)
	return view


func _replace_view(view: Control) -> void:
	if is_instance_valid(_view):
		_view.queue_free()
	_view = view
	add_child(view)


func _label(view: Control, text: String, font_size: int, y: float) -> Label:
	return _label_at(view, text, font_size, Rect2(100, y, 1720, font_size * 1.4))


func _label_at(view: Control, text: String, font_size: int, rect: Rect2, color := Color.WHITE,
		align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", BUNGEE)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", maxi(4, font_size >> 3))
	label.horizontal_alignment = align
	label.clip_text = true
	label.text = text
	label.position = rect.position
	label.size = rect.size
	view.add_child(label)
	return label


func _button(view: Control, scene: PackedScene, text: String, pos: Vector2, button_size: Vector2,
		font_size: int, on_pressed: Callable) -> Button:
	var button: Button = scene.instantiate()
	button.text = text
	button.add_theme_font_size_override("font_size", font_size)
	button.position = pos
	button.size = button_size
	button.pressed.connect(on_pressed)
	view.add_child(button)
	return button


func _avatar(view: Control, player: Dictionary, pos: Vector2, side: float) -> void:
	var frame := ColorRect.new()
	frame.color = Color(0.85, 0.85, 0.85)
	frame.position = pos
	frame.size = Vector2(side, side)
	view.add_child(frame)

	var id := str(player["id"])
	if not _avatars.has(id):
		_avatars[id] = AvatarCodec.decode(str(player.get("avatar", "")))
	var picture := TextureRect.new()
	picture.texture = _avatars[id]
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size = frame.size
	frame.add_child(picture)


func _players() -> Array:
	return _as_array(Network.lobby_info.get("players")).duplicate()


func _as_array(value: Variant) -> Array:
	return value if value is Array else []


func _as_dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


func _is_alive(player: Dictionary) -> bool:
	return int(player.get("health", 0)) > 0


func _me() -> Dictionary:
	for player in _players():
		if player["id"] == _my_id:
			return player
	return {}


func _is_host() -> bool:
	return Network.lobby_info.get("hostId") == _my_id


func _leave() -> void:
	Network.leave()
	PlayerBanner.hide_banner()
	get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")


func _on_disconnected(reason: String) -> void:
	_phase = "lobby_lost"
	_event = null
	PlayerBanner.hide_banner()
	var view := _new_view(true)
	_label(view, reason, 56, 380)
	_button(view, SECONDARY_BUTTON, "MENU", Vector2(735, 620), Vector2(450, 120), 56, _leave)
