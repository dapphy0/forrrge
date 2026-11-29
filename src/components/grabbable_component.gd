class_name GrabbableComponent
extends Node

## Server-authoritative cooperative R.E.P.O.-style physics grabbing & impact component.
## Attach as a child of any RigidBody3D on Physics Layer 3 (PhysicsItem).

signal grabbers_changed(grabber_count: int)
signal impacted(impact_speed: float)

const SPRING_STIFFNESS: float = 32.0
const SPRING_DAMPING: float = 8.5
const MAX_HOLD_DISTANCE: float = 6.5
const TORQUE_STRENGTH: float = 42.0
const IMPACT_COOLDOWN_MSEC: int = 250
const PLAYER_HIT_MIN_SPEED: float = 5.0
const THROW_SELF_IMMUNITY_MSEC: int = 300

@export var item_name: String = "Physics Item"
@export var weight_kg: float = 10.0
@export var required_lift_strength: float = 1.0
@export var is_fragile: bool = false
@export var impact_damage_threshold: float = 6.0
@export var noise_emitter: NoiseEmitterComponent

## Maps peer_id (int) -> grabber Node3D
var active_grabbers: Dictionary = {}

var _body: RigidBody3D
var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
var _prev_linear_velocity: Vector3 = Vector3.ZERO
var _last_impact_msec: int = 0
var _last_thrower_peer_id: int = 0
var _throw_timestamp_msec: int = 0


func _ready() -> void:
	add_to_group("grabbables")
	_body = get_parent() as RigidBody3D
	if _body == null:
		push_warning("GrabbableComponent must be a child of RigidBody3D.")
		set_physics_process(false)
		return

	_body.add_to_group("grabbables")
	_body.mass = maxf(weight_kg, 0.5)
	_body.contact_monitor = true
	_body.max_contacts_reported = 4

	if noise_emitter == null:
		for child: Node in _body.get_children():
			if child is NoiseEmitterComponent:
				noise_emitter = child
				break

	if NetworkManager.is_connected_to_network() and not multiplayer.is_server():
		_body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		_body.freeze = true
		set_physics_process(false)
		return

	_body.freeze = false
	_body.body_entered.connect(_on_body_entered)


func add_grabber(peer_id: int, player_node: Node3D) -> void:
	if not _is_server_or_offline() or _body == null or player_node == null:
		return
	active_grabbers[peer_id] = player_node
	_body.sleeping = false
	grabbers_changed.emit(active_grabbers.size())


func remove_grabber(peer_id: int) -> void:
	if not _is_server_or_offline():
		return
	if active_grabbers.erase(peer_id):
		grabbers_changed.emit(active_grabbers.size())


func apply_throw_impulse(direction: Vector3, force: float, thrower_peer_id: int = 0) -> void:
	if not _is_server_or_offline() or _body == null:
		return
	var had_grabbers: bool = not active_grabbers.is_empty()
	active_grabbers.clear()
	if had_grabbers:
		grabbers_changed.emit(0)

	_last_thrower_peer_id = thrower_peer_id
	_throw_timestamp_msec = Time.get_ticks_msec()

	var effective_required: float = maxf(0.5, required_lift_strength * GameState.get_player_scale_factor())
	var strength_factor: float = clampf(1.0 / effective_required, 0.35, 1.35)
	var dir_norm: Vector3 = direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
	var impulse: Vector3 = (dir_norm * force + Vector3.UP * (force * 0.16)) * _body.mass * strength_factor

	_body.sleeping = false
	_body.apply_central_impulse(impulse)


func _physics_process(delta: float) -> void:
	if _body == null or not _is_server_or_offline():
		return

	if not active_grabbers.is_empty():
		_apply_cooperative_hold_forces()

	var dv: float = (_body.linear_velocity - _prev_linear_velocity).length()
	if dv >= impact_damage_threshold and _body.get_contact_count() > 0:
		_trigger_impact(dv)
	_prev_linear_velocity = _body.linear_velocity
	var _unused_delta: float = delta


func _apply_cooperative_hold_forces() -> void:
	var to_remove: Array[int] = []
	var target_sum: Vector3 = Vector3.ZERO
	var total_strength: float = 0.0
	var rotate_sum: Vector2 = Vector2.ZERO
	var rot_basis: Basis = Basis.IDENTITY
	var valid_count: int = 0

	for key: Variant in active_grabbers.keys():
		var peer_id: int = int(key)
		var grabber: Node3D = active_grabbers[key] as Node3D
		if grabber == null or not is_instance_valid(grabber):
			to_remove.append(peer_id)
			continue
		if grabber.global_position.distance_to(_body.global_position) > MAX_HOLD_DISTANCE:
			if grabber.has_method("force_release_grab"):
				grabber.call("force_release_grab")
			to_remove.append(peer_id)
			continue

		var target_pos: Vector3 = grabber.global_position
		if grabber.has_method("get_grab_target_position"):
			target_pos = grabber.call("get_grab_target_position")
		var lift_str: float = 1.0
		if grabber.has_method("get_lift_strength"):
			lift_str = float(grabber.call("get_lift_strength"))
		var rot_delta: Vector2 = Vector2.ZERO
		if grabber.has_method("get_grab_rotate_delta"):
			rot_delta = grabber.call("get_grab_rotate_delta")
		else:
			var raw_rot: Variant = grabber.get("grab_rotate_delta")
			if raw_rot is Vector2:
				rot_delta = raw_rot
		if rot_delta.length_squared() > 0.00001 and grabber.has_method("get_head_basis"):
			rot_basis = grabber.call("get_head_basis")

		target_sum += target_pos
		total_strength += lift_str
		rotate_sum += rot_delta
		valid_count += 1

	for pid: int in to_remove:
		active_grabbers.erase(pid)
	if not to_remove.is_empty():
		grabbers_changed.emit(active_grabbers.size())
	if valid_count == 0:
		return

	var avg_target: Vector3 = target_sum / float(valid_count)
	var effective_required: float = maxf(0.1, required_lift_strength * GameState.get_player_scale_factor())
	var strength_ratio: float = total_strength / effective_required

	var pos_error: Vector3 = avg_target - _body.global_position
	var pd_accel: Vector3 = pos_error * SPRING_STIFFNESS - _body.linear_velocity * SPRING_DAMPING
	var horiz_scale: float = clampf(strength_ratio, 0.28, 1.2)

	var accel_x: float = clampf(pd_accel.x * horiz_scale, -45.0, 45.0)
	var accel_z: float = clampf(pd_accel.z * horiz_scale, -45.0, 45.0)
	var accel_y: float = 0.0
	if strength_ratio >= 1.0:
		accel_y = clampf(pd_accel.y + _gravity, -30.0, 45.0)
	else:
		var partial_antigrav: float = _gravity * clampf(strength_ratio * 0.82, 0.0, 0.85)
		var vertical_pull: float = clampf(pd_accel.y * strength_ratio, -20.0, 8.0 * strength_ratio)
		accel_y = partial_antigrav + vertical_pull

	_body.sleeping = false
	_body.apply_central_force(Vector3(accel_x, accel_y, accel_z) * _body.mass)

	var ang_damping: Vector3 = -_body.angular_velocity * 6.0 * _body.mass * 0.15
	_body.apply_torque(ang_damping)
	if rotate_sum.length_squared() > 0.00001:
		var yaw_torque: Vector3 = Vector3.UP * rotate_sum.x * TORQUE_STRENGTH * _body.mass
		var pitch_torque: Vector3 = rot_basis.x * rotate_sum.y * TORQUE_STRENGTH * _body.mass
		_body.apply_torque(yaw_torque + pitch_torque)


func _on_body_entered(other: Node) -> void:
	if not _is_server_or_offline() or _body == null:
		return
	var rel_speed: float = _prev_linear_velocity.length()
	if other.is_in_group("players") and rel_speed >= PLAYER_HIT_MIN_SPEED:
		var target_peer_id: int = other.get_multiplayer_authority()
		if active_grabbers.has(target_peer_id):
			return
		var since_throw: int = Time.get_ticks_msec() - _throw_timestamp_msec
		if target_peer_id == _last_thrower_peer_id and since_throw < THROW_SELF_IMMUNITY_MSEC:
			return
		_apply_player_impact(other, rel_speed)
		_trigger_impact(rel_speed)
	elif rel_speed >= impact_damage_threshold:
		_trigger_impact(rel_speed)


func _apply_player_impact(player_node: Node, impact_speed: float) -> void:
	var dir: Vector3 = _prev_linear_velocity.normalized()
	var knockback: Vector3 = (dir + Vector3.UP * 0.35).normalized() * clampf(impact_speed * 0.85, 5.0, 14.0)
	var dmg: float = clampf((impact_speed - 4.0) * (weight_kg * 0.08), 5.0, 35.0)
	if player_node.has_method("apply_knockback_from_server"):
		player_node.call("apply_knockback_from_server", knockback, 0.55)
	for child: Node in player_node.get_children():
		if child is HealthComponent:
			(child as HealthComponent).take_damage(dmg, knockback, _last_thrower_peer_id)
			break


func _trigger_impact(impact_speed: float) -> void:
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _last_impact_msec < IMPACT_COOLDOWN_MSEC:
		return
	_last_impact_msec = now_msec
	impacted.emit(impact_speed)
	if noise_emitter != null:
		var radius: float = clampf(impact_speed * 1.4, 4.0, 24.0)
		var loudness: float = clampf(impact_speed / 12.0, 0.2, 1.5)
		noise_emitter.emit_noise(radius, loudness, _last_thrower_peer_id)


func _is_server_or_offline() -> bool:
	return not NetworkManager.is_connected_to_network() or multiplayer.is_server()
