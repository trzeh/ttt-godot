# Multiplayer bez własnego serwera: gracze łączą się bezpośrednio (WebRTC),
# a gra hosta pełni rolę serwera.
extends Node

signal connected_to_lobby(data)
signal connection_failed(reason)
signal disconnected(reason)
signal message_received(type, data)

const Protocol = preload("res://scripts/net/protocol.gd")
const Signaling = preload("res://scripts/net/signaling.gd")
const PeerLink = preload("res://scripts/net/peer_link.gd")
const LobbyHost = preload("res://scripts/net/lobby_host.gd")

const DEFAULT_SIGNALING_URL := "wss://0.peerjs.com/peerjs?key=peerjs"
const PEER_PREFIX := "ttt3c-"  # oddziela nasze lobby od innych na tym serwerze
const HOST_ID := "host"
const CONNECT_TIMEOUT := 15.0

var is_authenticated := false
var player_info := {}
var lobby_info := {}

var _is_host := false
var _signaling: Signaling = null
var _host: LobbyHost = null
var _links := {}  # u hosta: id gracza -> PeerLink
var _link: PeerLink = null  # u gracza: połączenie z hostem
var _closing: Array = []  # [PeerLink, sekundy]: czekają na wysłanie pożegnania
var _inbox: Array[String] = []  # wiadomości hosta do samego siebie
var _auth_payload := {}
var _code := ""
var _token := ""
var _elapsed := 0.0
var _retry_in := -1.0
var _session := 0  # zmienia się przy każdym leave()


func _ready() -> void:
	set_process(false)


# Kolejność: argument --signaling=..., potem ustawienie projektu ttt/network/signaling_url.
func get_signaling_url() -> String:
	var url: String = ProjectSettings.get_setting("ttt/network/signaling_url", DEFAULT_SIGNALING_URL)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--signaling="):
			url = arg.trim_prefix("--signaling=")
	return url


func connect_to_game(mode: String, nick: String, avatar: String, lobby_id: String = "") -> void:
	leave()
	# Zbyt duży rysunek nie zmieściłby się w wiadomościach, więc zostaje pusty.
	if avatar.length() > Protocol.MAX_AVATAR_LENGTH:
		avatar = ""
	_auth_payload = {"nick": nick, "avatar": avatar}
	_is_host = mode == "create"
	_code = lobby_id
	_token = str(randi())
	set_process(true)

	if not _is_host:
		_link = _new_link(HOST_ID)
		if _link == null:
			_fail.call_deferred("Ta wersja gry nie obsługuje WebRTC. Zagraj w przeglądarce.")
			return
	_start_signaling()


func send(data: Dictionary) -> void:
	if not is_authenticated:
		return
	if _is_host:
		# Ta sama droga co u innych graczy, żeby liczby i kopie wyglądały tak samo.
		_host.handle(HOST_ID, JSON.parse_string(JSON.stringify(data)))
	elif _link:
		_link.send(JSON.stringify(data))


func leave() -> void:
	_session += 1
	for link in _links.values() + ([_link] if _link else []):
		link.send(JSON.stringify({"type": "bye"}))
		_closing.append([link, 0.3])
	if _signaling:
		_signaling.close()
	_signaling = null
	_host = null
	_links = {}
	_link = null
	_inbox.clear()
	is_authenticated = false
	player_info = {}
	lobby_info = {}
	_elapsed = 0.0
	_retry_in = -1.0
	set_process(not _closing.is_empty())


func _fail(reason: String) -> void:
	var was_authenticated := is_authenticated
	leave()
	if was_authenticated:
		disconnected.emit(reason)
	else:
		connection_failed.emit(reason)


func _process(delta: float) -> void:
	for entry in _closing.duplicate():
		entry[0].poll(delta)
		entry[1] -= delta
		if entry[1] <= 0.0:
			entry[0].close()
			_closing.erase(entry)

	# Każda obsłużona wiadomość mogła zakończyć sesję.
	var session := _session
	if _signaling:
		_signaling.poll(delta)
	if session != _session:
		return
	if _link:
		_link.poll(delta)
	for link in _links.values():
		link.poll(delta)
	if session != _session:
		return

	if _host:
		_host.tick(delta)
		while not _inbox.is_empty():
			var was_authenticated := is_authenticated
			_on_data_received(_inbox.pop_front())
			# Po zalogowaniu zmienia się scena; resztę odbierze już nowa.
			if session != _session or (is_authenticated and not was_authenticated):
				return

	if _retry_in >= 0.0:
		_retry_in -= delta
		if _retry_in < 0.0:
			_start_signaling()

	if not is_authenticated:
		_elapsed += delta
		if _elapsed > CONNECT_TIMEOUT:
			_fail("Nie można połączyć z hostem. Sieć może blokować połączenia bezpośrednie."
				if _link else "Serwer kojarzący nie odpowiada")
	elif _closing.is_empty() and not _is_host and _link == null:
		set_process(false)


func _start_signaling() -> void:
	if _is_host and not is_authenticated:
		_code = "%03d-%03d" % [randi() % 1000, randi() % 1000]
	var peer_id := PEER_PREFIX + _code
	if not _is_host:
		peer_id += "-%d" % randi()
	_signaling = Signaling.new()
	_signaling.opened.connect(_on_signaling_opened)
	_signaling.received.connect(_on_signal)
	_signaling.failed.connect(_on_signaling_failed)
	_signaling.start(get_signaling_url(), peer_id, _token)


func _on_signaling_opened() -> void:
	if not _is_host:
		_link.offer()
		return
	if _host:
		return  # ponowne połączenie, lobby już istnieje
	_host = LobbyHost.new()
	_host.code = _code
	_host.outgoing.connect(_on_host_outgoing)
	var refused := _host.join(HOST_ID, _auth_payload["nick"], _auth_payload["avatar"])
	if refused != "":
		_fail(refused)


func _on_signaling_failed(reason: String) -> void:
	_signaling = null
	if _is_host and _host:
		_retry_in = 3.0  # bez serwera kojarzącego nikt nowy nie dołączy
	elif _is_host and reason == "ID-TAKEN":
		_retry_in = 0.0  # kod zajęty, losujemy następny
	elif not is_authenticated:
		_fail(reason)


func _on_signal(type: String, from: String, payload: Dictionary) -> void:
	if not _is_host:
		if type == "EXPIRE":
			_fail("Nie ma takiego lobby")
		elif _link and from == PEER_PREFIX + _code:
			_link.apply_signal(type, payload)
		return
	if type == "OFFER" and _host and not _links.has(from) and _links.size() < Protocol.MAX_PENDING_LINKS:
		var link := _new_link(from)
		if link == null:
			return
		_links[from] = link
	if _links.has(from):
		_links[from].apply_signal(type, payload)


# remote_id: u hosta id gracza na serwerze kojarzącym, u gracza HOST_ID.
func _new_link(remote_id: String) -> PeerLink:
	var link := PeerLink.new()
	if not link.start():
		return null
	link.local_signal.connect(func(type: String, payload: Dictionary):
		if _signaling:
			_signaling.send(type, remote_id if _is_host else PEER_PREFIX + _code, payload))
	if _is_host:
		link.received.connect(_on_guest_data.bind(remote_id))
		link.closed.connect(_drop_guest.bind(remote_id))
	else:
		link.opened.connect(func(): link.send(JSON.stringify(_auth_payload)))
		link.received.connect(_on_data_received)
		link.closed.connect(func(): _fail(_lost_reason()))
	return link


func _lost_reason() -> String:
	return "Host opuścił grę" if is_authenticated else "Nie można połączyć z hostem"


func _on_guest_data(text: String, player_id: String) -> void:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary or _host == null:
		return
	if data.get("type") == "bye":
		_drop_guest(player_id)
	elif data.has("nick"):
		var refused := _host.join(player_id, data.get("nick"), data.get("avatar"))
		if refused != "" and _links.has(player_id):
			_links[player_id].send(JSON.stringify({"type": "refused", "reason": refused}))
			_closing.append([_links[player_id], 0.5])
			_links.erase(player_id)
	else:
		_host.handle(player_id, data)


func _drop_guest(player_id: String) -> void:
	if _links.has(player_id):
		_links[player_id].close()
		_links.erase(player_id)
	if _host:
		_host.remove(player_id)


func _on_host_outgoing(player_id: String, text: String) -> void:
	if player_id == HOST_ID:
		_inbox.append(text)
	elif _links.has(player_id):
		_links[player_id].send(text)


func _on_data_received(text: String) -> void:
	var parser := JSON.new()
	if parser.parse(text) != OK or not parser.data is Dictionary:
		return
	var json: Dictionary = parser.data
	var type: String = str(json.get("type", ""))

	if type == "bye":
		_fail(_lost_reason())
		return
	if type == "refused":
		_fail(str(json.get("reason", "Host odmówił dołączenia")))
		return

	if json.get("lobby") is Dictionary:
		lobby_info = json["lobby"]

	if type == "auth" and json.get("success") == true:
		is_authenticated = true
		var player: Variant = json.get("player")
		player_info = player if player is Dictionary else {}
		# Gracz nie potrzebuje już serwera kojarzącego.
		if not _is_host and _signaling:
			_signaling.close()
			_signaling = null
		connected_to_lobby.emit(json)

	message_received.emit(type, json)
