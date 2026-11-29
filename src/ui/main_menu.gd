class_name MainMenu
extends Control

## Main menu and 6-player lobby UI controller.

@export var connect_panel: Control
@export var lobby_panel: Control
@export var player_name_input: LineEdit
@export var ip_input: LineEdit
@export var port_input: SpinBox
@export var host_button: Button
@export var join_button: Button
@export var status_label: Label
@export var lobby_header_label: Label
@export var player_list_container: VBoxContainer
@export var start_run_button: Button
@export var disconnect_button: Button


func _ready() -> void:
	if host_button != null:
		host_button.pressed.connect(_on_host_pressed)
	if join_button != null:
		join_button.pressed.connect(_on_join_pressed)
	if start_run_button != null:
		start_run_button.pressed.connect(_on_start_run_pressed)
	if disconnect_button != null:
		disconnect_button.pressed.connect(_on_disconnect_pressed)

	EventBus.connection_succeeded.connect(_on_connection_succeeded)
	EventBus.connection_failed.connect(_on_connection_failed)
	EventBus.server_disconnected.connect(_on_server_disconnected)
	EventBus.lobby_updated.connect(_on_lobby_updated)
	EventBus.returned_to_menu.connect(_on_returned_to_menu)

	_show_connect_view()
	if NetworkManager.is_connected_to_network():
		_show_lobby_view()
		_refresh_player_list(GameState.players)


func _on_host_pressed() -> void:
	var player_name: String = _get_player_name("HostSmith")
	var port: int = _get_port()
	_set_status("Hosting on port %d..." % port)
	var err: Error = NetworkManager.host_game(port, player_name)
	if err != OK:
		_set_status("Failed to host (%s)." % error_string(err))


func _on_join_pressed() -> void:
	var player_name: String = _get_player_name("ClientSmith")
	var ip: String = ip_input.text.strip_edges() if ip_input != null else NetworkManager.DEFAULT_IP
	if ip.is_empty():
		ip = NetworkManager.DEFAULT_IP
	var port: int = _get_port()
	_set_status("Connecting to %s:%d..." % [ip, port])
	var err: Error = NetworkManager.join_game(ip, port, player_name)
	if err != OK:
		_set_status("Failed to join (%s)." % error_string(err))


func _on_start_run_pressed() -> void:
	if NetworkManager.is_host():
		NetworkManager.start_game_for_all()


func _on_disconnect_pressed() -> void:
	NetworkManager.disconnect_from_game(false)
	_show_connect_view()
	_set_status("Disconnected.")


func _on_connection_succeeded() -> void:
	_show_lobby_view()
	_refresh_player_list(GameState.players)


func _on_connection_failed(reason: String) -> void:
	_show_connect_view()
	_set_status(reason)


func _on_server_disconnected() -> void:
	_show_connect_view()
	_set_status("Server disconnected.")


func _on_returned_to_menu() -> void:
	_show_connect_view()
	_set_status("Ready to connect.")


func _on_lobby_updated(players: Dictionary) -> void:
	_refresh_player_list(players)


func _show_connect_view() -> void:
	if connect_panel != null:
		connect_panel.visible = true
	if lobby_panel != null:
		lobby_panel.visible = false


func _show_lobby_view() -> void:
	if connect_panel != null:
		connect_panel.visible = false
	if lobby_panel != null:
		lobby_panel.visible = true
	if start_run_button != null:
		start_run_button.disabled = not NetworkManager.is_host()


func _refresh_player_list(players: Dictionary) -> void:
	if player_list_container == null:
		return

	for child: Node in player_list_container.get_children():
		child.queue_free()

	var peer_ids: Array[int] = []
	for key: Variant in players.keys():
		peer_ids.append(int(key))
	peer_ids.sort()

	var local_id: int = multiplayer.get_unique_id() if NetworkManager.is_connected_to_network() else 0
	for peer_id: int in peer_ids:
		var info: Dictionary = players[peer_id]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(20.0, 20.0)
		swatch.color = info.get("color", Color.WHITE)
		row.add_child(swatch)

		var label := Label.new()
		var suffix: String = ""
		if peer_id == 1:
			suffix += " (Host)"
		if peer_id == local_id:
			suffix += " (You)"
		label.text = "%s%s" % [str(info.get("name", "Smith %d" % peer_id)), suffix]
		row.add_child(label)

		player_list_container.add_child(row)

	if lobby_header_label != null:
		var role_text: String = "Host" if NetworkManager.is_host() else "Client"
		lobby_header_label.text = "Lobby (%d / %d) - %s" % [peer_ids.size(), NetworkManager.MAX_PLAYERS, role_text]

	if start_run_button != null:
		start_run_button.disabled = not NetworkManager.is_host()


func _get_player_name(fallback: String) -> String:
	if player_name_input == null:
		return fallback
	var trimmed: String = player_name_input.text.strip_edges()
	return fallback if trimmed.is_empty() else trimmed


func _get_port() -> int:
	if port_input == null:
		return NetworkManager.DEFAULT_PORT
	return int(port_input.value)


func _set_status(message: String) -> void:
	if status_label != null:
		status_label.text = message
