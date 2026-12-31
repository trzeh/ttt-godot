# Kojarzenie graczy przez serwer PeerJS (domyślnie darmowy, publiczny). Przechodzą
# przez niego tylko dane do zestawienia połączenia WebRTC, nie sama gra.
extends RefCounted

signal opened
signal received(type, from, payload)
signal failed(reason)

const HEARTBEAT := 5.0

var _socket := WebSocketPeer.new()
var _since_heartbeat := 0.0
var _closed := false


# Ten sam token pozwala po zerwaniu odzyskać ten sam identyfikator.
func start(url: String, peer_id: String, token: String) -> void:
	var query := "%sid=%s&token=%s&version=1.5.4" % ["&" if "?" in url else "?", peer_id, token]
	if _socket.connect_to_url(url + query) != OK:
		_close("Nie można połączyć z serwerem kojarzącym")


# Publiczny serwer zrywa połączenie, gdy wiadomość ma inny kształt niż
# u oryginalnego klienta PeerJS, więc go naśladujemy.
func send(type: String, to: String, payload: Dictionary) -> void:
	if _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var body := {"type": "data", "connectionId": "dc_ttt3c"}
	if type == "CANDIDATE":
		body["candidate"] = {"candidate": payload["candidate"], "sdpMid": payload["media"],
			"sdpMLineIndex": payload["index"]}
	else:
		body["sdp"] = {"type": type.to_lower(), "sdp": payload["sdp"]}
	if type == "OFFER":
		body.merge({"label": "dc_ttt3c", "reliable": true, "serialization": "json", "metadata": null})
	_socket.send_text(JSON.stringify({"type": type, "payload": body, "dst": to}))


func close() -> void:
	_closed = true
	_socket.close()


func poll(delta: float) -> void:
	if _closed:
		return
	_socket.poll()
	while not _closed and _socket.get_available_packet_count() > 0:
		var data: Variant = JSON.parse_string(_socket.get_packet().get_string_from_utf8())
		if data is Dictionary:
			_on_message(data)
	if _closed:
		return
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_CLOSED:
		_close("Nie można połączyć z serwerem kojarzącym")
	elif state == WebSocketPeer.STATE_OPEN:
		_since_heartbeat += delta
		if _since_heartbeat >= HEARTBEAT:
			_since_heartbeat = 0.0
			_socket.send_text(JSON.stringify({"type": "HEARTBEAT"}))


func _on_message(data: Dictionary) -> void:
	var type := str(data.get("type", ""))
	var payload: Variant = data.get("payload", {})
	match type:
		"OPEN":
			opened.emit()
		"ID-TAKEN":
			_close("ID-TAKEN")
		"ERROR", "INVALID-KEY":
			_close("Serwer kojarzący odrzucił połączenie")
		_:
			received.emit(type, str(data.get("src", "")), _unpack(payload))


# Z kształtu PeerJS do {sdp} albo {media, index, candidate}.
func _unpack(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return {}
	if payload.get("sdp") is Dictionary:
		return {"sdp": str(payload["sdp"].get("sdp", ""))}
	var ice: Variant = payload.get("candidate")
	if ice is Dictionary:
		return {"media": str(ice.get("sdpMid", "")), "index": int(ice.get("sdpMLineIndex", 0)),
			"candidate": str(ice.get("candidate", ""))}
	return {}


func _close(reason: String) -> void:
	close()
	failed.emit(reason)
