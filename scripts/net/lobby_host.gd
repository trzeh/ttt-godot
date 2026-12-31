# Przebieg gry po stronie hosta: gracze, rundy, HP, koniec gry. Działa w grze
# tego, kto stworzył lobby. Minigry liczą się u graczy, host przyjmuje ich wynik
# i ogranicza go do dozwolonego zakresu.
extends RefCounted

const Protocol = preload("res://scripts/net/protocol.gd")

# Wiadomość (JSON) do gracza o danym id.
signal outgoing(player_id, text)

var code := ""
var host_id := ""
var state := "lobby"  # lobby, round, summary, over
var level := 0
var started := false

var _players := {}  # id -> Dictionary, w kolejności dołączania
var _time_left := 0.0  # do końca rundy albo podsumowania
var _last_event := ""


# Zwraca "" albo powód odmowy.
func join(player_id: String, nick: Variant, avatar: Variant) -> String:
	if not nick is String or nick.strip_edges().is_empty():
		return "Podaj nick"
	if nick.strip_edges().length() > Protocol.MAX_NICK_LENGTH:
		return "Nick jest za długi"
	if not avatar is String or avatar.length() > Protocol.MAX_AVATAR_LENGTH:
		return "Awatar jest za duży"
	if started:
		return "Gra już trwa"
	if _players.size() >= Protocol.MAX_PLAYERS:
		return "Lobby jest pełne"

	var player := {"id": player_id, "nick": nick.strip_edges(), "avatar": avatar,
		"health": Protocol.MAX_HEALTH, "done": false, "accepted": false, "damage": 0}
	_players[player_id] = player
	if host_id == "":
		host_id = player_id
	_send(player_id, {"type": "auth", "success": true, "player": _public(player), "lobby": describe()})
	_broadcast("lobby", {}, player_id)
	return ""


func handle(player_id: String, data: Dictionary) -> void:
	if not _players.has(player_id):
		return
	match str(data.get("type", "")):
		"start":
			_start_game(player_id)
		"result":
			_record_result(_players[player_id], data)


func remove(player_id: String) -> void:
	if not _players.erase(player_id) or _players.is_empty():
		return
	_broadcast("lobby")
	# Wyjście z gry może zostawić jednego żywego gracza.
	if started:
		_check_game_over([])
		_finish_if_all_done()


func tick(delta: float) -> void:
	if state != "round" and state != "summary":
		return
	_time_left -= delta
	if _time_left > 0.0:
		return
	if state == "round":
		_finish_round()
	else:
		_start_round()


func describe() -> Dictionary:
	return {"id": code, "hostId": host_id, "state": state, "level": level, "started": started,
		"players": _players.values().map(_public)}


func _public(player: Dictionary) -> Dictionary:
	return {"id": player["id"], "nick": player["nick"], "avatar": player["avatar"],
		"health": player["health"], "done": player["done"]}


func _send(player_id: String, data: Dictionary) -> void:
	outgoing.emit(player_id, JSON.stringify(data))


func _broadcast(type: String, extra: Dictionary = {}, skip_id := "") -> void:
	var data := {"type": type, "lobby": describe()}
	data.merge(extra)
	var text := JSON.stringify(data)
	for player_id in _players:
		if player_id != skip_id:
			outgoing.emit(player_id, text)


func _alive() -> Array:
	return _players.values().filter(func(p): return p["health"] > 0)


func _start_game(player_id: String) -> void:
	if player_id != host_id or started or _players.size() < Protocol.MIN_PLAYERS:
		return
	started = true
	level = 0
	for player in _players.values():
		player["health"] = Protocol.MAX_HEALTH
	_start_round()


func _start_round() -> void:
	var names := Protocol.EVENTS.keys().filter(func(n): return n != _last_event)
	_last_event = names.pick_random()
	level += 1
	state = "round"
	for player in _players.values():
		player["done"] = player["health"] == 0
		player["accepted"] = false
		player["damage"] = 0
	_time_left = Protocol.INTRO_TIME + Protocol.EVENTS[_last_event] + Protocol.GRACE_TIME
	_broadcast("round", {"event": _last_event, "seed": randi() >> 1})


func _record_result(player: Dictionary, data: Dictionary) -> void:
	var sent_level: Variant = data.get("level")
	if state != "round" or player["done"] or not (sent_level is float or sent_level is int) or int(sent_level) != level:
		return
	var sent: Variant = data.get("damage")
	var damage := 0
	if (sent is float or sent is int) and is_finite(float(sent)):
		damage = int(clampf(float(sent), 0.0, Protocol.MAX_HEALTH))
	player["done"] = true
	player["accepted"] = data.get("accepted") is bool and data["accepted"]
	player["damage"] = damage
	_broadcast("lobby")
	_finish_if_all_done()


func _finish_if_all_done() -> void:
	if state == "round" and _players.values().all(func(p): return p["done"]):
		_finish_round()


func _finish_round() -> void:
	var damage_taken := {}
	var fallen: Array = []
	for player in _alive():
		var damage: int = player["damage"] if player["done"] else Protocol.NO_RESULT_DAMAGE
		if not player["accepted"]:
			damage += 3 * level
		# Nagła śmierć: po 10 rundach winda zabiera HP wszystkim, więc gra się kończy.
		damage += maxi(0, level - Protocol.SUDDEN_DEATH_LEVEL) * 5

		var before: int = player["health"]
		player["health"] = maxi(before - damage, 0)
		damage_taken[player["id"]] = before - player["health"]
		if player["health"] == 0:
			fallen.append({"id": player["id"], "before": before})

	state = "summary"
	_time_left = Protocol.SUMMARY_TIME
	_broadcast("round_result", {"damage": damage_taken})
	_check_game_over(fallen)


func _check_game_over(fallen: Array) -> void:
	var alive := _alive()
	if alive.size() > 1:
		return
	# Gdy wszyscy padli naraz, wygrywa ten, kto miał najwięcej HP.
	var winners: Array = []
	if alive.size() == 1:
		winners = [alive[0]["id"]]
	else:
		var best := 0
		for entry in fallen:
			best = maxi(best, entry["before"])
		for entry in fallen:
			if entry["before"] == best:
				winners.append(entry["id"])
	state = "over"
	started = false
	_broadcast("game_over", {"winners": winners})
