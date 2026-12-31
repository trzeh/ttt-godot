extends Node

signal connected_to_lobby(data)
signal connection_failed(reason)
signal disconnected(reason)
signal message_received(type, data)

const DEFAULT_URL := "ws://127.0.0.1:8080/game/"
const CONNECT_TIMEOUT := 8.0
# Powody zamknięcia połączenia wysyłane przez backend (ttt-backend).
const CLOSE_REASONS := {
	"Lobby not found": "Nie ma takiego lobby",
	"Lobby is full": "Lobby jest pełne",
	"Game already started": "Gra już trwa",
	"Nickname is required": "Podaj nick",
	"Nickname is too long": "Nick jest za długi",
	"Avatar is too large": "Awatar jest za duży",
	"Too many messages": "Za dużo wiadomości",
}

var socket: WebSocketPeer = null
var is_authenticated := false
var player_info := {}
var lobby_info := {}

var _auth_payload := {}
var _auth_sent := false
var _elapsed := 0.0


func _ready() -> void:
	set_process(false)


# Kolejność: argument --server=..., potem ustawienie projektu ttt/network/server_url.
func get_server_url() -> String:
	var url: String = ProjectSettings.get_setting("ttt/network/server_url", DEFAULT_URL)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server="):
			url = arg.trim_prefix("--server=")
	return url if url.ends_with("/") else url + "/"


func connect_to_game(mode: String, nick: String, avatar: String, lobby_id: String = "") -> void:
	leave()
	_auth_payload = {"nick": nick, "avatar": avatar}
	if mode == "join":
		_auth_payload["lobbyId"] = lobby_id

	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = 1 << 20
	socket.outbound_buffer_size = 1 << 18
	var err := socket.connect_to_url(get_server_url() + mode)
	if err != OK:
		socket = null
		connection_failed.emit("Nie można zainicjować połączenia")
		return
	set_process(true)


func send(data: Dictionary) -> void:
	if socket and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.send_text(JSON.stringify(data))


func leave() -> void:
	if socket:
		socket.close()
	_reset()


func _reset() -> void:
	socket = null
	is_authenticated = false
	_auth_sent = false
	_elapsed = 0.0
	player_info = {}
	lobby_info = {}
	set_process(false)


func _process(delta: float) -> void:
	var current := socket
	current.poll()
	var state := current.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN and not _auth_sent:
		_auth_sent = true
		send(_auth_payload)

	while current == socket and current.get_available_packet_count() > 0:
		var was_authenticated := is_authenticated
		_on_data_received(current.get_packet().get_string_from_utf8())
		# Po zalogowaniu zmienia się scena; resztę pakietów odbierze już nowa.
		if is_authenticated and not was_authenticated:
			return

	# Obsługa wiadomości mogła zamknąć lub podmienić połączenie.
	if current != socket:
		return

	if not is_authenticated:
		_elapsed += delta
		if _elapsed > CONNECT_TIMEOUT:
			_fail("Serwer nie odpowiada")
			return

	if state == WebSocketPeer.STATE_CLOSED:
		var fallback := "Utracono połączenie z serwerem" if is_authenticated else "Nie można połączyć z serwerem"
		_fail(CLOSE_REASONS.get(current.get_close_reason(), fallback))


func _fail(reason: String) -> void:
	var was_authenticated := is_authenticated
	leave()
	if was_authenticated:
		disconnected.emit(reason)
	else:
		connection_failed.emit(reason)


func _on_data_received(text: String) -> void:
	var parser := JSON.new()
	if parser.parse(text) != OK or not parser.data is Dictionary:
		return
	var json: Dictionary = parser.data
	var type: String = str(json.get("type", ""))

	if json.get("lobby") is Dictionary:
		lobby_info = json["lobby"]

	if type == "auth" and json.get("success") == true:
		is_authenticated = true
		var player: Variant = json.get("player")
		player_info = player if player is Dictionary else {}
		connected_to_lobby.emit(json)

	message_received.emit(type, json)
