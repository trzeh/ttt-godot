# Test end-to-end: jeden klient, który klika przez całą grę. Uruchamiany przez tests/run_e2e.sh.
extends SceneTree

var role := "host"
var code_file := ""
var shots := ""


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--code-file="):
			code_file = arg.trim_prefix("--code-file=")
		elif arg.begins_with("--shots="):
			shots = arg.trim_prefix("--shots=")
	_run()


func _run() -> void:
	await process_frame
	change_scene_to_file("res://scenes/MainMenu.tscn")
	await _frames(20)
	var network := root.get_node("Network")

	# Wstecz musi zamykać popup.
	var button: Button = current_scene.get_node("createControl/createButton")
	button.pressed.emit()
	button._pressed()
	await _wait(0.8)
	var popup := current_scene.get_child(current_scene.get_child_count() - 1)
	popup.get_node("background/TextureButton")._pressed()
	await _wait(0.6)
	_check(not is_instance_valid(popup), "przycisk wstecz zamyka popup")

	if role == "host":
		button._pressed()
	else:
		var code := ""
		while code == "":
			await _wait(0.2)
			if FileAccess.file_exists(code_file):
				code = FileAccess.get_file_as_string(code_file)
		current_scene.get_node("joinControl/secondaryButton")._pressed()
		await _wait(0.8)
		popup = current_scene.get_child(current_scene.get_child_count() - 1)
		# Kod bez myślnika też ma działać.
		popup.get_node("background/codeInput").text = code.replace("-", "")
	await _wait(0.8)
	popup = current_scene.get_child(current_scene.get_child_count() - 1)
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

	while current_scene == null or current_scene.name != "Multiplayer":
		await _wait(0.2)
	var game := current_scene
	_check(network.is_authenticated, "połączono z lobby")
	if role == "host":
		_publish(code_file, network.lobby_info["id"])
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
				root.get_node("Global").player_hp = maxi(root.get_node("Global").player_hp - 40, 0)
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
		while not FileAccess.file_exists(code_file + ".checked"):
			await _wait(0.1)
		network.send({"type": "start"})
		while game._phase != "intro":
			await _wait(0.1)
		_check(int(network.lobby_info["players"][1]["health"]) == 100, "rewanż resetuje HP")
		game._leave()
		await _wait(0.5)
		_check(current_scene.name == "mainmenu", "wyjście wraca do menu")
	else:
		_publish(code_file + ".checked", "ok")
		# Po wyjściu hosta zostajemy sami, więc wygrywamy.
		while network.lobby_info["players"].size() > 1:
			await _wait(0.2)
		await _wait(0.5)
		_check(network.lobby_info["hostId"] == game._my_id, "host przeszedł na gościa")
		_check(game._phase == "over", "ostatni gracz kończy grę")
	print(role, " KONIEC OK")
	quit(0)


# Zapis przez plik tymczasowy, żeby drugi klient nie odczytał połowy.
func _publish(path: String, text: String) -> void:
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	file.store_string(text)
	file.close()
	DirAccess.rename_absolute(path + ".tmp", path)


func _check(ok: bool, what: String) -> void:
	print(role, (" ok: " if ok else " BŁĄD: "), what)
	if not ok:
		quit(1)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _shot(shot_name: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [shots, shot_name])
