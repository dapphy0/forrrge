extends Node

## Authoritative run state container.
## Server (Peer ID 1) owns mutations and replicates snapshots to clients.

const PHASE_LOBBY: String = "lobby"
const PHASE_WORKSHOP: String = "workshop"
const PHASE_MINE: String = "mine"
const PHASE_RESULTS: String = "results"
const DEFAULT_QUOTA: int = 500

const PLAYER_COLORS: Array[Color] = [
	Color("#E85D2A"), # Forge Ember
	Color("#3A86FF"), # Cobalt Steel
	Color("#2EC4B6"), # Quench Teal
	Color("#FFBE0B"), # Molten Gold
	Color("#FF006E"), # Crimson Spark
	Color("#8338EC"), # Arcane Violet
]

## Maps peer_id (int) -> {"name": String, "color": Color, "is_ready": bool}
var players: Dictionary = {}
var current_day: int = 1
var gold: int = 0
var quota_target: int = DEFAULT_QUOTA
var quota_progress: int = 0
var run_seed: int = 0
var current_phase: String = PHASE_LOBBY


func reset_run(new_seed: int = 0) -> void:
	current_day = 1
	gold = 0
	quota_target = DEFAULT_QUOTA
	quota_progress = 0
	run_seed = new_seed if new_seed != 0 else randi()
	current_phase = PHASE_LOBBY
	EventBus.day_changed.emit(current_day)
	EventBus.gold_changed.emit(gold, 0)
	EventBus.quota_updated.emit(quota_progress, quota_target)
	EventBus.phase_changed.emit(current_phase)


func clear_players() -> void:
	players.clear()
	EventBus.lobby_updated.emit(players.duplicate(true))


func register_player(
	peer_id: int,
	player_name: String,
	color: Color = Color.TRANSPARENT,
	is_ready: bool = false
) -> Dictionary:
	var clean_name: String = player_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "Smith %d" % peer_id

	var assigned_color: Color = color
	if assigned_color == Color.TRANSPARENT:
		assigned_color = _pick_available_color()

	var info: Dictionary = {
		"name": clean_name,
		"color": assigned_color,
		"is_ready": is_ready,
	}
	players[peer_id] = info
	EventBus.player_connected.emit(peer_id, info.duplicate())
	EventBus.lobby_updated.emit(players.duplicate(true))
	return info


func unregister_player(peer_id: int) -> void:
	if not players.has(peer_id):
		return
	players.erase(peer_id)
	EventBus.player_disconnected.emit(peer_id)
	EventBus.lobby_updated.emit(players.duplicate(true))


func set_player_ready(peer_id: int, is_ready: bool) -> void:
	if not players.has(peer_id):
		return
	var info: Dictionary = players[peer_id]
	info["is_ready"] = is_ready
	players[peer_id] = info
	EventBus.lobby_updated.emit(players.duplicate(true))


func get_player_info(peer_id: int) -> Dictionary:
	if players.has(peer_id):
		return players[peer_id]
	return {}


func get_player_name(peer_id: int) -> String:
	var info: Dictionary = get_player_info(peer_id)
	return str(info.get("name", "Smith %d" % peer_id))


func get_player_color(peer_id: int) -> Color:
	var info: Dictionary = get_player_info(peer_id)
	return info.get("color", PLAYER_COLORS[0])


func get_sorted_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	for key: Variant in players.keys():
		ids.append(int(key))
	ids.sort()
	return ids


## Scales heavy-lift thresholds by party size:
## 1 player -> 0.75 (solo can drag heavy safes slowly along the floor)
## 2 players -> 1.0 (2 players combining 2.0 strength effortlessly lift 1.8 safes)
## 3-6 players -> slight upward scaling (+0.08 per extra smith).
func get_player_scale_factor() -> float:
	var count: int = maxi(1, players.size())
	if count == 1:
		return 0.75
	return 1.0 + float(count - 2) * 0.08


func set_phase(new_phase: String) -> void:
	if current_phase == new_phase:
		return
	current_phase = new_phase
	EventBus.phase_changed.emit(current_phase)


func add_gold(amount: int) -> void:
	gold = maxi(0, gold + amount)
	EventBus.gold_changed.emit(gold, amount)


func set_quota(progress: int, target: int) -> void:
	quota_progress = maxi(0, progress)
	quota_target = maxi(1, target)
	EventBus.quota_updated.emit(quota_progress, quota_target)


func advance_day() -> void:
	current_day += 1
	EventBus.day_changed.emit(current_day)


func serialize_state() -> Dictionary:
	return {
		"players": players.duplicate(true),
		"current_day": current_day,
		"gold": gold,
		"quota_target": quota_target,
		"quota_progress": quota_progress,
		"run_seed": run_seed,
		"current_phase": current_phase,
	}


func apply_state_snapshot(snapshot: Dictionary) -> void:
	var normalized_players: Dictionary = {}
	var raw_players: Dictionary = snapshot.get("players", {})
	for key: Variant in raw_players.keys():
		normalized_players[int(key)] = raw_players[key]

	var prev_gold: int = gold
	players = normalized_players
	current_day = int(snapshot.get("current_day", 1))
	gold = int(snapshot.get("gold", 0))
	quota_target = int(snapshot.get("quota_target", DEFAULT_QUOTA))
	quota_progress = int(snapshot.get("quota_progress", 0))
	run_seed = int(snapshot.get("run_seed", 0))
	current_phase = str(snapshot.get("current_phase", PHASE_LOBBY))

	EventBus.lobby_updated.emit(players.duplicate(true))
	EventBus.day_changed.emit(current_day)
	EventBus.gold_changed.emit(gold, gold - prev_gold)
	EventBus.quota_updated.emit(quota_progress, quota_target)
	EventBus.phase_changed.emit(current_phase)


func sync_state_to_peer(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	_rpc_receive_state_snapshot.rpc_id(peer_id, serialize_state())


func broadcast_state() -> void:
	if not multiplayer.is_server():
		return
	_rpc_receive_state_snapshot.rpc(serialize_state())


@rpc("authority", "call_remote", "reliable")
func _rpc_receive_state_snapshot(snapshot: Dictionary) -> void:
	apply_state_snapshot(snapshot)


func _pick_available_color() -> Color:
	var used_colors: Array[Color] = []
	for info: Dictionary in players.values():
		var col: Variant = info.get("color", Color.TRANSPARENT)
		if col is Color:
			used_colors.append(col)
	for candidate: Color in PLAYER_COLORS:
		if not used_colors.has(candidate):
			return candidate
	return PLAYER_COLORS[players.size() % PLAYER_COLORS.size()]
