# Przycisk "DALEJ" / "DOŁĄCZ" w popupach tworzenia i dołączania do lobby.
extends Button

const AvatarCodec = preload("res://scripts/avatar_codec.gd")
const BUNGEE = preload("res://assets/global/Bungee-Regular.ttf")

@onready var _nick_input: LineEdit = owner.get_node("background/nickInput")
@onready var _canvas: Control = owner.get_node("background/avatarArea/canvas")
@onready var _code_input: LineEdit = owner.get_node_or_null("background/codeInput")

var _status: Label = null


func _ready() -> void:
	_status = Label.new()
	_status.add_theme_font_override("font", BUNGEE)
	_status.add_theme_font_size_override("font_size", 30)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 8)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.position = Vector2(72, 885)
	_status.size = Vector2(653, 80)
	owner.get_node("background").add_child.call_deferred(_status)

	_nick_input.text = Global.player_name
	_nick_input.text_submitted.connect(func(_text): _pressed())
	if _code_input:
		_code_input.text_submitted.connect(func(_text): _pressed())

	Network.connected_to_lobby.connect(_on_connected)
	Network.connection_failed.connect(_on_failed)


# Zamknięcie popupu w trakcie łączenia anuluje połączenie.
func _exit_tree() -> void:
	if not Network.is_authenticated:
		Network.leave()


func _pressed() -> void:
	if disabled:
		return
	var nick := _nick_input.text.strip_edges()
	if nick.is_empty():
		_status.text = "Wpisz swój nick"
		return
	var code := ""
	if _code_input:
		# Kod ma postać 123-456; myślnik można pominąć.
		code = _code_input.text.strip_edges().replace("-", "").replace(" ", "")
		if code.length() != 6 or not code.is_valid_int() or code.begins_with("+"):
			_status.text = "Kod to 6 cyfr, np. 123-456"
			return

	Global.player_name = nick
	Global.player_avatar_data = _canvas.lines.duplicate(true)
	Global.player_avatar_base64 = AvatarCodec.encode(_canvas.lines)

	if code != "":
		code = "%s-%s" % [code.left(3), code.right(3)]

	disabled = true
	_status.text = "Łączenie..."
	Network.connect_to_game("join" if _code_input else "create", nick, Global.player_avatar_base64, code)


func _on_connected(_data: Dictionary) -> void:
	get_tree().change_scene_to_file("res://scenes/Multiplayer.tscn")


func _on_failed(reason: String) -> void:
	disabled = false
	_status.text = reason
