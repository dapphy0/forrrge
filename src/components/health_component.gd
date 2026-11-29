class_name HealthComponent
extends Node

## Server-authoritative health and damage component for players and destructibles.

signal health_changed(current_hp: float, max_hp: float)
signal damaged(amount: float, knockback: Vector3, attacker_peer_id: int)
signal died()

@export var max_health: float = 100.0
@export var owner_peer_id: int = 0

var current_health: float = 100.0
var is_dead: bool = false


func _ready() -> void:
	current_health = max_health
	is_dead = false


func take_damage(amount: float, knockback: Vector3 = Vector3.ZERO, attacker_peer_id: int = 0) -> void:
	if amount <= 0.0 or is_dead:
		return
	if NetworkManager.is_connected_to_network() and not multiplayer.is_server():
		_rpc_request_damage.rpc_id(1, amount, knockback, attacker_peer_id)
		return
	_apply_server_damage(amount, knockback, attacker_peer_id)


func heal(amount: float) -> void:
	if amount <= 0.0 or is_dead:
		return
	if NetworkManager.is_connected_to_network() and not multiplayer.is_server():
		return
	var next_hp: float = clampf(current_health + amount, 0.0, max_health)
	if NetworkManager.is_connected_to_network():
		_rpc_sync_health.rpc(next_hp, is_dead)
	else:
		_apply_health_local(next_hp, is_dead)


func reset_health() -> void:
	if NetworkManager.is_connected_to_network() and not multiplayer.is_server():
		return
	if NetworkManager.is_connected_to_network():
		_rpc_sync_health.rpc(max_health, false)
	else:
		_apply_health_local(max_health, false)


func _apply_server_damage(amount: float, knockback: Vector3, attacker_peer_id: int) -> void:
	if is_dead or amount <= 0.0:
		return
	var next_hp: float = clampf(current_health - amount, 0.0, max_health)
	var next_dead: bool = next_hp <= 0.0
	if NetworkManager.is_connected_to_network():
		_rpc_sync_damage.rpc(next_hp, amount, knockback, attacker_peer_id, next_dead)
	else:
		_apply_damage_local(next_hp, amount, knockback, attacker_peer_id, next_dead)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_damage(amount: float, knockback: Vector3, attacker_peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	_apply_server_damage(amount, knockback, attacker_peer_id)


@rpc("any_peer", "call_local", "reliable")
func _rpc_sync_damage(
	new_hp: float,
	amount: float,
	knockback: Vector3,
	attacker_peer_id: int,
	dead_state: bool
) -> void:
	if NetworkManager.is_connected_to_network():
		var sender: int = multiplayer.get_remote_sender_id()
		if sender != 0 and sender != 1:
			return
	_apply_damage_local(new_hp, amount, knockback, attacker_peer_id, dead_state)


@rpc("any_peer", "call_local", "reliable")
func _rpc_sync_health(new_hp: float, dead_state: bool) -> void:
	if NetworkManager.is_connected_to_network():
		var sender: int = multiplayer.get_remote_sender_id()
		if sender != 0 and sender != 1:
			return
	_apply_health_local(new_hp, dead_state)


func _apply_damage_local(
	new_hp: float,
	amount: float,
	knockback: Vector3,
	attacker_peer_id: int,
	dead_state: bool
) -> void:
	var was_dead: bool = is_dead
	current_health = clampf(new_hp, 0.0, max_health)
	is_dead = dead_state
	health_changed.emit(current_health, max_health)
	damaged.emit(amount, knockback, attacker_peer_id)
	if owner_peer_id > 0:
		EventBus.player_damaged.emit(owner_peer_id, amount, current_health)
	if is_dead and not was_dead:
		died.emit()
		if owner_peer_id > 0:
			EventBus.player_died.emit(owner_peer_id)


func _apply_health_local(new_hp: float, dead_state: bool) -> void:
	current_health = clampf(new_hp, 0.0, max_health)
	is_dead = dead_state
	health_changed.emit(current_health, max_health)
