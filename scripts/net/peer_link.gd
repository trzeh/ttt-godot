# Jedno połączenie WebRTC między hostem a graczem: kanał danych z tekstem JSON.
extends RefCounted

signal local_signal(type, payload)  # do wysłania drugiej stronie przez serwer kojarzący
signal opened
signal received(text)
signal closed

# STUN pozwala przejść przez większość routerów. Bez płatnego serwera TURN
# w niektórych sieciach (np. komórkowych) połączenie się nie uda.
const ICE := {"iceServers": [{"urls": ["stun:stun.l.google.com:19302"]}]}
# Po tylu sekundach przerwy uznajemy drugą stronę za rozłączoną.
const LOST_AFTER := 6.0

var _connection := WebRTCPeerConnection.new()
var _channel: WebRTCDataChannel = null
var _open := false
var _done := false
var _lost_for := 0.0


func start() -> bool:
	if _connection.initialize(ICE) != OK:
		return false
	_channel = _connection.create_data_channel("ttt", {"negotiated": true, "id": 1})
	if _channel == null:
		return false
	_channel.write_mode = WebRTCDataChannel.WRITE_MODE_TEXT
	_connection.session_description_created.connect(_on_description)
	_connection.ice_candidate_created.connect(func(media: String, index: int, candidate: String):
		local_signal.emit("CANDIDATE", {"media": media, "index": index, "candidate": candidate}))
	return true


func offer() -> void:
	_connection.create_offer()


# Odbiór OFFER, ANSWER i CANDIDATE od drugiej strony.
func apply_signal(type: String, payload: Dictionary) -> void:
	match type:
		"OFFER", "ANSWER":
			# Po przyjęciu oferty odpowiedź tworzy się sama.
			_connection.set_remote_description(type.to_lower(), str(payload.get("sdp", "")))
		"CANDIDATE":
			_connection.add_ice_candidate(str(payload.get("media", "")),
				int(payload.get("index", 0)), str(payload.get("candidate", "")))


func send(text: String) -> void:
	if _open and _channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
		_channel.put_packet(text.to_utf8_buffer())


func close() -> void:
	_done = true
	_connection.close()


func poll(delta: float) -> void:
	if _done:
		return
	_connection.poll()
	var channel_state := _channel.get_ready_state()
	if channel_state == WebRTCDataChannel.STATE_OPEN and not _open:
		_open = true
		opened.emit()
	# Po jednej wiadomości na klatkę: po zalogowaniu zmienia się scena i kolejne by przepadły.
	if _channel.get_available_packet_count() > 0:
		received.emit(_channel.get_packet().get_string_from_utf8())
	if _done:
		return

	var state := _connection.get_connection_state()
	_lost_for = _lost_for + delta if state == WebRTCPeerConnection.STATE_DISCONNECTED else 0.0
	if (_open and channel_state == WebRTCDataChannel.STATE_CLOSED) or _lost_for > LOST_AFTER \
			or state == WebRTCPeerConnection.STATE_FAILED or state == WebRTCPeerConnection.STATE_CLOSED:
		close()
		closed.emit()


func _on_description(type: String, sdp: String) -> void:
	_connection.set_local_description(type, sdp)
	local_signal.emit(type.to_upper(), {"sdp": sdp})
