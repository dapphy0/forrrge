class_name WorkshopTest
extends Node3D

## Phase 1 multiplayer verification room. Spawns all connected players via MultiplayerSpawner.

const PLAYER_STUB_SCENE: PackedScene = preload("res://src/player/player_stub.tscn")

@export var player_spawner: MultiplayerSpawner
@export var players_container: Node3D
@export var spawn_points_container: Node3D
@export var info_label: Label
@export var disconnect_button: Button

var _spawn_points: Array[Marker3D] = []
var _ready_peers: Dictionary = {}
var _has_spawned_initial_players: bool = false


func _ready() -> void:
	_collect_spawn_points()

	if player_spawner != null:
		player_spawner.spawn_function = _spawn_player_node

	if disconnect_button != null:
		disconnect_button.pressed.connect(_on_disconnect_pressed)

	EventBus.player_disconnected.connect(_on_player_disconnected)
	_update_info_label()

	if not NetworkManager.is_connected_to_network():
		_spawn_offline_stub()
		return

	_rpc_peer_scene_ready.rpc_id.call_deferred(1)

	if multiplayer.is_server():
		get_tree().create_timer(3.0).timeout.connect(_on_ready_timeout)


func _collect_spawn_points() -> void:
	_spawn_points.clear()
	if spawn_points_container == null:
		return
	for child: Node in spawn_points_container.get_children():
		if child is Marker3D:
			_spawn_points.append(child)


func _spawn_offline_stub() -> void:
	if players_container == null:
		return
	var spawn_pos: Vector3 = _get_spawn_position(0)
	var stub: Node = _spawn_player_node({
		"peer_id": 1,
		"name": NetworkManager.local_player_name,
		"color": GameState.PLAYER_COLORS[0],
		"spawn_pos": spawn_pos,
	})
	players_container.add_child(stub)


@rpc("any_peer", "call_local", "reliable")
func _rpc_peer_scene_ready() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_ready_peers[sender_id] = true
	_try_spawn_all_players()


func _on_ready_timeout() -> void:
	if not _has_spawned_initial_players and multiplayer.is_server():
		_try_spawn_all_players(true)


func _try_spawn_all_players(force: bool = false) -> void:
	if _has_spawned_initial_players or not multiplayer.is_server():
		return

	var peer_ids: Array[int] = GameState.get_sorted_peer_ids()
	if not force:
		for peer_id: int in peer_ids:
			if not _ready_peers.has(peer_id):
				return

	_has_spawned_initial_players = true
	for index: int in range(peer_ids.size()):
		var peer_id: int = peer_ids[index]
		var info: Dictionary = GameState.get_player_info(peer_id)
		var spawn_data: Dictionary = {
			"peer_id": peer_id,
			"name": str(info.get("name", "Smith %d" % peer_id)),
			"color": info.get("color", GameState.PLAYER_COLORS[index % GameState.PLAYER_COLORS.size()]),
			"spawn_pos": _get_spawn_position(index),
		}
		player_spawner.spawn(spawn_data)


func _spawn_player_node(data: Variant) -> Node:
	var payload: Dictionary = data as Dictionary
	var stub: PlayerStub = PLAYER_STUB_SCENE.instantiate() as PlayerStub
	var peer_id: int = int(payload.get("peer_id", 1))
	var display_name: String = str(payload.get("name", "Smith"))
	var color: Color = payload.get("color", GameState.PLAYER_COLORS[0])
	var spawn_pos: Vector3 = payload.get("spawn_pos", Vector3.ZERO)
	stub.configure(peer_id, display_name, color, spawn_pos)
	return stub


func _get_spawn_position(index: int) -> Vector3:
	if _spawn_points.is_empty():
		return Vector3(float(index) * 2.0, 0.2, 0.0)
	return _spawn_points[index % _spawn_points.size()].position


func _on_player_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server() or players_container == null:
		return
	var player_node: Node = players_container.get_node_or_null(str(peer_id))
	if player_node != null:
		player_node.queue_free()
	_update_info_label()


func _on_disconnect_pressed() -> void:
	NetworkManager.disconnect_from_game(true)


func _update_info_label() -> void:
	if info_label == null:
		return
	var role: String = "Host" if NetworkManager.is_host() else "Client"
	if not NetworkManager.is_connected_to_network():
		role = "Offline"
	info_label.text = "Workshop Test (%s) | Players: %d | WASD to move" % [role, GameState.players.size()]
