class_name NoiseEmitterComponent
extends Node

## Emits server-authoritative noise events into EventBus for AI & audio systems.

@export var source_node: Node3D
@export var default_cooldown: float = 0.15

var _last_emit_msec: int = 0


func emit_noise(radius: float, loudness: float, source_peer_id: int = 0) -> void:
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _last_emit_msec < int(default_cooldown * 1000.0):
		return
	_last_emit_msec = now_msec

	var world_pos: Vector3 = _resolve_world_position()
	var clamped_radius: float = clampf(radius, 0.0, 60.0)
	var clamped_loudness: float = clampf(loudness, 0.0, 2.0)

	if NetworkManager.is_connected_to_network() and not multiplayer.is_server():
		_rpc_emit_noise.rpc_id(1, world_pos, clamped_radius, clamped_loudness, source_peer_id)
	else:
		EventBus.noise_emitted.emit(world_pos, clamped_radius, clamped_loudness, source_peer_id)


func _resolve_world_position() -> Vector3:
	if source_node != null and is_instance_valid(source_node):
		return source_node.global_position
	var parent_3d: Node3D = get_parent() as Node3D
	if parent_3d != null:
		return parent_3d.global_position
	return Vector3.ZERO


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_emit_noise(
	world_pos: Vector3,
	radius: float,
	loudness: float,
	source_peer_id: int
) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var resolved_peer_id: int = source_peer_id if source_peer_id > 0 else sender_id
	var clamped_radius: float = clampf(radius, 0.0, 60.0)
	var clamped_loudness: float = clampf(loudness, 0.0, 2.0)
	EventBus.noise_emitted.emit(world_pos, clamped_radius, clamped_loudness, resolved_peer_id)
