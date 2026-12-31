# Test end-to-end: jeden gracz, który klika przez całą grę. Uruchamiany w przeglądarce
# przez tests/run_e2e.sh; dwie karty wymieniają się kodem przez localStorage.
extends Node

var role := "host"


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
	_run()


func _run() -> void:
	await get_tree().process_frame
	get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")
	await _frames(20)
	var network := get_tree().root.get_node("Network")

	# Wstecz musi zamykać popup.
	var button: Button = get_tree().current_scene.get_node("createControl/createButton")
	button.pressed.emit()
	button._pressed()
	await _wait(0.8)
	var popup := get_tree().current_scene.get_child(get_tree().current_scene.get_child_count() - 1)
	popup.get_node("background/TextureButton")._pressed()
	await _wait(0.6)
	_check(not is_instance_valid(popup), "przycisk wstecz zamyka popup")

	if role == "host":
		button._pressed()
	else:
		var code := ""
		while code == "":
			await _wait(0.2)
			code = _read("code")
		get_tree().current_scene.get_node("joinControl/secondaryButton")._pressed()
		await _wait(0.8)
		popup = get_tree().current_scene.get_child(get_tree().current_scene.get_child_count() - 1)
		# Kod bez myślnika też ma działać.
		popup.get_node("background/codeInput").text = code.replace("-", "")
	await _wait(0.8)
	popup = get_tree().current_scene.get_child(get_tree().current_scene.get_child_count() - 1)
	popup.get_node("background/nickInput").text = role.to_upper()
	popup.get_node("background/avatarArea/canvas").lines.append(
		PackedVector2Array([Vector2(150, 150), Vector2(750, 150), Vector2(450, 600), Vector2(150, 150)]))
	await _shot("%s_popup" % role)
	if role == "guest":
		var input: LineEdit = popup.get_node("background/codeInput")
		var real_code := input.text
		var join: Button = popup.get_node("background/joinButton")
		input.text = "000000" if real_code != "000000" else "111111"
		join._pressed()
		while join.disabled:
			await _wait(0.1)
		_check(join._status.text == "Nie ma takiego lobby", "zły kod pokazuje powód: " + join._status.text)
		input.text = real_code
	popup.get_node("background/%s" % ("nextButton" if role == "host" else "joinButton"))._pressed()

	while get_tree().current_scene == null or get_tree().current_scene.name != "Multiplayer":
		await _wait(0.2)
	var game := get_tree().current_scene
	_check(network.is_authenticated, "połączono z lobby")
	if role == "host":
		_publish("code", network.lobby_info["id"])
		while network.lobby_info["players"].size() < 2:
			await _wait(0.2)
		await _wait(0.3)
		await _shot("host_lobby")
		network.send({"type": "start"})

	var seen := {}
	while game._phase != "over":
		await _wait(0.1)
		var key := "%s%d" % [game._phase, game._round]
		if seen.has(key):
			continue
		seen[key] = true
		if game._phase == "event":
			await _wait(0.5)
			await _shot("%s_event%d" % [role, game._round])
			var event = game._event
			if not is_instance_valid(event):
				continue
			# Host zawsze wygrywa minigrę, gość zawsze przegrywa.
			if role == "host":
				event._finish({"accepted": true})
			else:
				get_tree().root.get_node("Global").player_hp = maxi(get_tree().root.get_node("Global").player_hp - 40, 0)
				event._finish({"accepted": false})
		elif game._phase == "summary":
			await _wait(0.3)
			await _shot("%s_summary%d" % [role, game._round])
			print(role, " runda ", game._round, " hp: ",
				network.lobby_info["players"].map(func(p): return "%s=%d" % [p["nick"], p["health"]]))

	await _wait(0.5)
	await _shot("%s_over" % role)
	var host_entry: Dictionary = network.lobby_info["players"][0]
	_check(int(host_entry["health"]) == 100, "host nie stracił HP")
	_check(int(network.lobby_info["players"][1]["health"]) == 0, "gość odpadł")
	if role == "host":
		# Rewanż resetuje HP, więc czekamy, aż gość sprawdzi ekran końcowy.
		while _read("checked") == "":
			await _wait(0.1)
		network.send({"type": "start"})
		while game._phase != "intro":
			await _wait(0.1)
		_check(int(network.lobby_info["players"][1]["health"]) == 100, "rewanż resetuje HP")
		game._leave()
		await _wait(0.5)
		_check(get_tree().current_scene.name == "mainmenu", "wyjście wraca do menu")
	else:
		_publish("checked", "ok")
		# Po wyjściu hosta gra się kończy.
		while game._phase != "lobby_lost":
			await _wait(0.2)
		_check(not network.is_authenticated, "host wyszedł, gość został rozłączony")
		await _shot("guest_lost")
	print(role, " KONIEC OK")
	get_tree().quit(0)


func _publish(key: String, value: String) -> void:
	JavaScriptBridge.eval("localStorage.setItem('ttt-%s', '%s')" % [key, value])


func _read(key: String) -> String:
	var value: Variant = JavaScriptBridge.eval("localStorage.getItem('ttt-%s')" % key)
	return value if value is String else ""


func _check(ok: bool, what: String) -> void:
	print(role, (" ok: " if ok else " BŁĄD: "), what)
	if not ok:
		get_tree().quit(1)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


# Zrzut robi przeglądarka (tests/web_e2e.js), gdy zobaczy tę linię w konsoli.
func _shot(shot_name: String) -> void:
	print("SHOT ", shot_name)
	await _wait(0.4)
