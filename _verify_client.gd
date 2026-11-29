extends Node

## Temporary verification harness for testing a live 2nd Godot client instance.


func _ready() -> void:
	_run_verification.call_deferred()


func _run_verification() -> void:
	var tree: SceneTree = get_tree()
	tree.create_timer(30.0).timeout.connect(_on_global_timeout)
	tree.current_scene = null
	await tree.process_frame

	tree.change_scene_to_file("res://src/ui/main_menu.tscn")
	var menu: MainMenu = null
	for _i: int in range(60):
		await tree.process_frame
		if tree.current_scene is MainMenu:
			menu = tree.current_scene as MainMenu
			break

	if menu == null:
		printerr("VERIFY_FAIL: MainMenu did not load")
		tree.quit(1)
		return

	menu.player_name_input.text = "ClientSmith"
	print("CLIENT_JOINING ip=%s port=%d name=%s" % [menu.ip_input.text, int(menu.port_input.value), menu.player_name_input.text])
	menu.join_button.pressed.emit()

	for _i: int in range(200):
		await tree.create_timer(0.05).timeout
		if is_instance_valid(menu) and menu.lobby_panel.visible and GameState.players.size() >= 2:
			break

	if not is_instance_valid(menu) or not menu.lobby_panel.visible or GameState.players.size() < 2:
		printerr("VERIFY_FAIL: Did not reach lobby with 2 players (players=%s)" % [str(GameState.players)])
		tree.quit(1)
		return

	await tree.process_frame
	await tree.process_frame

	var lobby_names: Array[String] = []
	for row: Node in menu.player_list_container.get_children():
		for child: Node in row.get_children():
			if child is Label:
				lobby_names.append((child as Label).text)
	print("CLIENT_LOBBY_VISIBLE names=%s start_disabled=%s" % [str(lobby_names), str(menu.start_run_button.disabled)])

	var workshop: WorkshopTest = null
	for _i: int in range(300):
		await tree.create_timer(0.05).timeout
		if tree.current_scene is WorkshopTest:
			workshop = tree.current_scene as WorkshopTest
			break

	if workshop == null:
		printerr("VERIFY_FAIL: Did not transition to WorkshopTest")
		tree.quit(1)
		return

	for _i: int in range(200):
		await tree.create_timer(0.05).timeout
		if is_instance_valid(workshop) and workshop.players_container.get_child_count() >= 2:
			break

	await tree.create_timer(0.25).timeout
	print("CLIENT_SPAWNED count=%d" % workshop.players_container.get_child_count())
	for child: Node in workshop.players_container.get_children():
		var stub: PlayerStub = child as PlayerStub
		if stub != null:
			print("CLIENT_INIT_STUB node=%s label=%s pos=%s auth=%s" % [stub.name, stub.name_label.text, str(stub.position), str(stub.is_multiplayer_authority())])

	Input.action_press("move_right")
	await tree.create_timer(0.6).timeout
	Input.action_release("move_right")
	await tree.create_timer(8.0).timeout

	for child: Node in workshop.players_container.get_children():
		var stub: PlayerStub = child as PlayerStub
		if stub != null:
			print("CLIENT_FINAL_STUB node=%s label=%s pos=%s" % [stub.name, stub.name_label.text, str(stub.position)])

	print("VERIFY_CLIENT_SUCCESS")
	tree.quit(0)


func _on_global_timeout() -> void:
	printerr("VERIFY_CLIENT_TIMEOUT")
	get_tree().quit(1)
