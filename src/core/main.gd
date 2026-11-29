class_name Main
extends Node

## Persistent root scene managing level swaps, networked players, physics props, and UI layers.

const PLAYER_SCENE: PackedScene = preload("res://src/player/player.tscn")
const LIGHT_CRATE_SCENE: PackedScene = preload("res://src/workshop/props/test_light_crate.tscn")
const HEAVY_SAFE_SCENE: PackedScene = preload("res://src/workshop/props/test_heavy_safe.tscn")
const FRAGILE_CRYSTAL_SCENE: PackedScene = preload("res://src/workshop/props/test_fragile_crystal.tscn")

@export var level_container: Node3D
@export var players_container: Node3D
@export var persistent_items_container: Node3D
@export var player_spawner: MultiplayerSpawner
@export var item_spawner: MultiplayerSpawner
@export var main_menu: Control
@export var player_hud: Control

var _active_level: Node
var _active_scene_path: String = ""
var _has_spawned_for_level: bool = false


func _ready() -> void:
	if player_spawner != null:
		player_spawner.spawn_function = _spawn_player_node
	if item_spawner != null:
		item_spawner.spawn_function = _spawn_item_node

	EventBus.game_started.connect(_on_game_started)
	EventBus.all_peers_scene_ready.connect(_on_all_peers_scene_ready)
	EventBus.player_disconnected.connect(_on_player_disconnected)
	EventBus.returned_to_menu.connect(_on_returned_to_menu)
	EventBus.server_disconnected.connect(_on_returned_to_menu)

	_show_menu_state()


func _on_game_started(scene_path: String) -> void:
	_load_level(scene_path)
	if main_menu != null:
		main_menu.visible = false
	if player_hud != null:
		player_hud.visible = true

	NetworkManager.notify_scene_ready.call_deferred(scene_path)
	if NetworkManager.is_host():
		if NetworkManager.are_all_peers_scene_ready(scene_path):
			_spawn_level_entities()
		else:
			get_tree().create_timer(3.0).timeout.connect(_on_ready_timeout)


func _on_all_peers_scene_ready(ready_scene_path: String) -> void:
	if ready_scene_path == _active_scene_path and NetworkManager.is_host():
		_spawn_level_entities()


func _on_ready_timeout() -> void:
	if not _has_spawned_for_level and NetworkManager.is_host() and not _active_scene_path.is_empty():
		_spawn_level_entities()


func _load_level(scene_path: String) -> void:
	_clear_container(level_container)
	_active_level = null
	_active_scene_path = scene_path
	_has_spawned_for_level = false

	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		push_error("Main: Failed to load level scene '%s'." % scene_path)
		return
	var instance: Node = packed.instantiate()
	if level_container != null:
		level_container.add_child(instance)
	_active_level = instance


func _spawn_level_entities() -> void:
	if _has_spawned_for_level or not multiplayer.is_server():
		return
	_has_spawned_for_level = true

	var player_spawns: Array[Vector3] = []
	if _active_level != null and _active_level.has_method("get_player_spawn_positions"):
		player_spawns = _active_level.call("get_player_spawn_positions")
	if player_spawns.is_empty():
		player_spawns.append(Vector3(0.0, 0.2, 0.0))

	var peer_ids: Array[int] = GameState.get_sorted_peer_ids()
	for index: int in range(peer_ids.size()):
		var peer_id: int = peer_ids[index]
		if players_container != null and players_container.get_node_or_null(str(peer_id)) != null:
			continue
		var info: Dictionary = GameState.get_player_info(peer_id)
		var spawn_data: Dictionary = {
			"peer_id": peer_id,
			"name": str(info.get("name", "Smith %d" % peer_id)),
			"color": info.get("color", GameState.PLAYER_COLORS[index % GameState.PLAYER_COLORS.size()]),
			"spawn_pos": player_spawns[index % player_spawns.size()],
		}
		if player_spawner != null:
			player_spawner.spawn(spawn_data)

	if _active_scene_path == NetworkManager.GAME_SCENE_PATH and persistent_items_container != null:
		if persistent_items_container.get_child_count() == 0:
			_spawn_workshop_test_props()


func _spawn_workshop_test_props() -> void:
	if item_spawner == null:
		return
	var specs: Array[Dictionary] = []
	if _active_level != null and _active_level.has_method("get_prop_spawn_specs"):
		specs = _active_level.call("get_prop_spawn_specs")

	if specs.is_empty():
		specs = [
			{"prop_type": "light_crate", "spawn_pos": Vector3(-2.5, 0.7, -4.5)},
			{"prop_type": "light_crate", "spawn_pos": Vector3(-1.0, 0.7, -4.5)},
			{"prop_type": "heavy_safe", "spawn_pos": Vector3(1.5, 0.8, -4.5)},
			{"prop_type": "fragile_crystal", "spawn_pos": Vector3(3.8, 0.8, -4.5)},
		]

	var crate_idx: int = 0
	var safe_idx: int = 0
	var crystal_idx: int = 0
	for spec: Dictionary in specs:
		var ptype: String = str(spec.get("prop_type", ""))
		var item_name: String = "Prop"
		match ptype:
			"light_crate":
				crate_idx += 1
				item_name = "LightCrate_%d" % crate_idx
			"heavy_safe":
				safe_idx += 1
				item_name = "HeavySafe_%d" % safe_idx
			"fragile_crystal":
				crystal_idx += 1
				item_name = "FragileCrystal_%d" % crystal_idx
		item_spawner.spawn({
			"prop_type": ptype,
			"name": item_name,
			"spawn_pos": spec.get("spawn_pos", Vector3.ZERO),
		})


func _spawn_player_node(data: Variant) -> Node:
	var payload: Dictionary = data as Dictionary
	var player: Player = PLAYER_SCENE.instantiate() as Player
	var peer_id: int = int(payload.get("peer_id", 1))
	var display_name: String = str(payload.get("name", "Smith"))
	var color: Color = payload.get("color", GameState.PLAYER_COLORS[0])
	var spawn_pos: Vector3 = payload.get("spawn_pos", Vector3.ZERO)
	player.configure(peer_id, display_name, color, spawn_pos)
	return player


func _spawn_item_node(data: Variant) -> Node:
	var payload: Dictionary = data as Dictionary
	var ptype: String = str(payload.get("prop_type", "light_crate"))
	var scene: PackedScene = LIGHT_CRATE_SCENE
	match ptype:
		"heavy_safe":
			scene = HEAVY_SAFE_SCENE
		"fragile_crystal":
			scene = FRAGILE_CRYSTAL_SCENE
	var item: Node3D = scene.instantiate() as Node3D
	item.name = str(payload.get("name", ptype))
	item.position = payload.get("spawn_pos", Vector3.ZERO)
	item.set_multiplayer_authority(1)
	return item


func _on_player_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server() or players_container == null:
		return
	var player_node: Node = players_container.get_node_or_null(str(peer_id))
	if player_node != null:
		player_node.queue_free()


func _on_returned_to_menu() -> void:
	_active_level = null
	_active_scene_path = ""
	_has_spawned_for_level = false
	_clear_container(level_container)
	_clear_container(players_container)
	_clear_container(persistent_items_container)
	_show_menu_state()


func _show_menu_state() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if main_menu != null:
		main_menu.visible = true
	if player_hud != null:
		player_hud.visible = false


func _clear_container(container: Node) -> void:
	if container == null:
		return
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()
