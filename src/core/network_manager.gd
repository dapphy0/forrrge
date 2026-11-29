extends Node

## Manages peer connections, transport abstraction, lobby registration, and scene transitions.
## Never uses change_scene_to_file; persistent Main swaps levels via EventBus signals.

enum TransportType {
	ENET,
	STEAM_P2P,
}

const MAX_PLAYERS: int = 6
const DEFAULT_PORT: int = 7777
const DEFAULT_IP: String = "127.0.0.1"
const GAME_SCENE_PATH: String = "res://src/workshop/workshop_test.tscn"

var transport_type: TransportType = TransportType.ENET
var local_player_name: String = "Blacksmith"
var is_game_in_progress: bool = false

var _pending_scene_path: String = ""
var _scene_ready_peers: Dictionary = {}


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func host_game(port: int = DEFAULT_PORT, player_name: String = "Host") -> Error:
	disconnect_from_game(false)
	local_player_name = _sanitize_name(player_name, "Host")

	var peer: MultiplayerPeer = _create_host_peer(port)
	if peer == null:
		return ERR_CANT_CREATE

	multiplayer.multiplayer_peer = peer
	is_game_in_progress = false
	GameState.reset_run()
	GameState.clear_players()
	GameState.register_player(1, local_player_name)
	EventBus.connection_succeeded.emit()
	return OK


func join_game(
	ip: String = DEFAULT_IP,
	port: int = DEFAULT_PORT,
	player_name: String = "Client"
) -> Error:
	disconnect_from_game(false)
	local_player_name = _sanitize_name(player_name, "Client")

	var target_ip: String = ip.strip_edges()
	if target_ip.is_empty():
		target_ip = DEFAULT_IP

	var peer: MultiplayerPeer = _create_client_peer(target_ip, port)
	if peer == null:
		return ERR_CANT_CONNECT

	multiplayer.multiplayer_peer = peer
	is_game_in_progress = false
	GameState.clear_players()
	return OK


func disconnect_from_game(return_to_menu: bool = true) -> void:
	var existing_peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if existing_peer != null and not (existing_peer is OfflineMultiplayerPeer):
		existing_peer.close()
	multiplayer.multiplayer_peer = null
	is_game_in_progress = false
	_pending_scene_path = ""
	_scene_ready_peers.clear()
	GameState.clear_players()

	if return_to_menu:
		EventBus.returned_to_menu.emit()


func is_connected_to_network() -> bool:
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return false
	return peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED


func is_host() -> bool:
	return is_connected_to_network() and multiplayer.is_server()


func start_game_for_all(scene_path: String = GAME_SCENE_PATH) -> void:
	if not is_host():
		push_warning("NetworkManager: Only the host can start the run.")
		return
	if is_game_in_progress:
		return

	is_game_in_progress = true
	_pending_scene_path = scene_path
	_scene_ready_peers.clear()
	GameState.set_phase(GameState.PHASE_WORKSHOP)
	GameState.broadcast_state()
	_rpc_load_game_scene.rpc(scene_path)


func notify_scene_ready(scene_path: String) -> void:
	if not is_connected_to_network():
		return
	_rpc_peer_scene_ready.rpc_id(1, scene_path)


func are_all_peers_scene_ready(scene_path: String) -> bool:
	if _pending_scene_path != scene_path or GameState.players.is_empty():
		return false
	for peer_id: int in GameState.players.keys():
		if not _scene_ready_peers.has(peer_id):
			return false
	return true


func _create_host_peer(port: int) -> MultiplayerPeer:
	match transport_type:
		TransportType.ENET:
			var enet_peer := ENetMultiplayerPeer.new()
			var err: Error = enet_peer.create_server(port, MAX_PLAYERS - 1)
			if err != OK:
				push_error("NetworkManager: Failed to create ENet server on port %d (%s)." % [port, error_string(err)])
				EventBus.connection_failed.emit("Failed to bind port %d (%s)" % [port, error_string(err)])
				return null
			return enet_peer
		TransportType.STEAM_P2P:
			push_error("NetworkManager: STEAM_P2P transport will be integrated in Phase 10.")
			EventBus.connection_failed.emit("Steam P2P transport is not enabled yet.")
			return null
	return null


func _create_client_peer(ip: String, port: int) -> MultiplayerPeer:
	match transport_type:
		TransportType.ENET:
			var enet_peer := ENetMultiplayerPeer.new()
			var err: Error = enet_peer.create_client(ip, port)
			if err != OK:
				push_error("NetworkManager: Failed to connect ENet client to %s:%d (%s)." % [ip, port, error_string(err)])
				EventBus.connection_failed.emit("Failed to connect to %s:%d" % [ip, port])
				return null
			return enet_peer
		TransportType.STEAM_P2P:
			push_error("NetworkManager: STEAM_P2P transport will be integrated in Phase 10.")
			EventBus.connection_failed.emit("Steam P2P transport is not enabled yet.")
			return null
	return null


func _on_connected_to_server() -> void:
	EventBus.connection_succeeded.emit()
	_rpc_register_player.rpc_id(1, local_player_name)


func _on_connection_failed() -> void:
	disconnect_from_game(false)
	EventBus.connection_failed.emit("Connection timed out or refused.")


func _on_server_disconnected() -> void:
	disconnect_from_game(true)
	EventBus.server_disconnected.emit()


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if GameState.players.size() >= MAX_PLAYERS or is_game_in_progress:
		var reason: String = "lobby full" if GameState.players.size() >= MAX_PLAYERS else "run already active"
		push_warning("NetworkManager: Rejecting peer %d (%s)." % [peer_id, reason])
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	_scene_ready_peers.erase(peer_id)
	GameState.unregister_player(peer_id)
	GameState.broadcast_state()
	if not _pending_scene_path.is_empty() and are_all_peers_scene_ready(_pending_scene_path):
		EventBus.all_peers_scene_ready.emit(_pending_scene_path)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_register_player(player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if GameState.players.size() >= MAX_PLAYERS:
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(sender_id)
		return
	GameState.register_player(sender_id, player_name)
	GameState.broadcast_state()


@rpc("authority", "call_local", "reliable")
func _rpc_load_game_scene(scene_path: String) -> void:
	is_game_in_progress = true
	EventBus.game_started.emit(scene_path)


@rpc("any_peer", "call_local", "reliable")
func _rpc_peer_scene_ready(scene_path: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if scene_path != _pending_scene_path:
		return
	_scene_ready_peers[sender_id] = true
	if are_all_peers_scene_ready(scene_path):
		EventBus.all_peers_scene_ready.emit(scene_path)


func _sanitize_name(raw_name: String, fallback: String) -> String:
	var trimmed: String = raw_name.strip_edges()
	return fallback if trimmed.is_empty() else trimmed.left(24)
