class_name Player
extends CharacterBody3D

## Production FPS player controller with crouch, sprint, footsteps, knockback, and synced look/grab state.

const WALK_SPEED: float = 5.2
const SPRINT_SPEED: float = 8.0
const CROUCH_SPEED: float = 2.8
const JUMP_VELOCITY: float = 4.9
const MOUSE_SENSITIVITY: float = 0.0022
const MAX_PITCH_RAD: float = deg_to_rad(85.0)
const STAND_EYE_HEIGHT: float = 1.55
const CROUCH_EYE_HEIGHT: float = 0.95
const STAND_CAPSULE_HEIGHT: float = 1.8
const CROUCH_CAPSULE_HEIGHT: float = 1.15
const MAX_STAMINA: float = 100.0

@export var collision_shape: CollisionShape3D
@export var torso_mesh: MeshInstance3D
@export var visor_mesh: MeshInstance3D
@export var name_tag: Label3D
@export var head: Node3D
@export var camera: Camera3D
@export var interact_ray: RayCast3D
@export var health_component: HealthComponent
@export var noise_emitter: NoiseEmitterComponent
@export var grabber_component: GrabberComponent
@export var voice_component: VoiceChatComponent
@export var synchronizer: MultiplayerSynchronizer

var head_pitch: float = 0.0
var grab_distance: float = 2.4
var grab_rotate_delta: Vector2 = Vector2.ZERO
var is_crouching: bool = false
var is_speaking: bool = false
var grabbed_item_path: NodePath = NodePath("")

var player_display_name: String = "Blacksmith"
var player_color: Color = Color.ORANGE_RED
var is_paused: bool = false
var stamina: float = MAX_STAMINA

var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
var _stun_timer: float = 0.0
var _camera_roll: float = 0.0
var _camera_shake: float = 0.0
var _step_distance_acc: float = 0.0
var _hud_emit_acc: float = 0.0
var _exhausted: bool = false

func configure(p_peer_id: int, p_display_name: String, p_color: Color, spawn_position: Vector3) -> void:
	name = str(p_peer_id)
	set_multiplayer_authority(p_peer_id)
	player_display_name = p_display_name
	player_color = p_color
	position = spawn_position

func _enter_tree() -> void:
	if name.is_valid_int():
		set_multiplayer_authority(name.to_int())

func _ready() -> void:
	add_to_group("players")
	if collision_shape != null and collision_shape.shape != null:
		collision_shape.shape = collision_shape.shape.duplicate()
	if health_component != null:
		health_component.owner_peer_id = get_multiplayer_authority()
	if name_tag != null:
		name_tag.text = player_display_name
	if torso_mesh != null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = player_color
		torso_mesh.material_override = mat

	if is_multiplayer_authority():
		if camera != null:
			camera.make_current()
		if name_tag != null:
			name_tag.visible = false
		if torso_mesh != null:
			torso_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		if visor_mesh != null:
			visor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		EventBus.pause_toggled.connect(_on_pause_toggled)
	else:
		if camera != null:
			camera.current = false
		if name_tag != null:
			name_tag.visible = true
		set_physics_process(false)
		set_process_unhandled_input(false)

func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return
	if event.is_action_pressed("pause"):
		set_paused(not is_paused)
		return
	if is_paused or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not (event is InputEventMouseMotion):
		return
	var mm: InputEventMouseMotion = event as InputEventMouseMotion
	if grabber_component != null and grabber_component.is_rotating_item():
		grabber_component.add_rotate_input(mm.relative)
		return
	rotate_y(-mm.relative.x * MOUSE_SENSITIVITY)
	head_pitch = clampf(head_pitch - mm.relative.y * MOUSE_SENSITIVITY, -MAX_PITCH_RAD, MAX_PITCH_RAD)
	if head != null:
		head.rotation.x = head_pitch

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0

	is_crouching = Input.is_action_pressed("crouch") and not is_paused
	var input_dir: Vector2 = Vector2.ZERO
	if not is_paused and _stun_timer <= 0.0:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Input.is_action_just_pressed("jump") and is_on_floor() and not is_crouching:
			velocity.y = JUMP_VELOCITY

	var wants_sprint: bool = Input.is_action_pressed("sprint") and input_dir.y < -0.1 and not is_crouching and not is_paused
	if _exhausted and stamina >= 25.0:
		_exhausted = false
	var sprinting: bool = wants_sprint and not _exhausted and stamina > 0.0
	if sprinting:
		stamina = maxf(0.0, stamina - 28.0 * delta)
		_exhausted = stamina <= 0.0
	else:
		stamina = minf(MAX_STAMINA, stamina + 18.0 * delta)

	var target_speed: float = CROUCH_SPEED if is_crouching else (SPRINT_SPEED if sprinting else WALK_SPEED)
	if _stun_timer > 0.0:
		_stun_timer = maxf(0.0, _stun_timer - delta)
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
	else:
		var move_dir: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
		var accel: float = 38.0 if move_dir.length_squared() > 0.001 else 32.0
		velocity.x = move_toward(velocity.x, move_dir.x * target_speed, accel * delta)
		velocity.z = move_toward(velocity.z, move_dir.z * target_speed, accel * delta)

	move_and_slide()
	_emit_footstep_noise(delta, sprinting)

func _process(delta: float) -> void:
	_update_visual_fx(delta)
	if not is_multiplayer_authority():
		if head != null:
			head.rotation.x = lerpf(head.rotation.x, head_pitch, clampf(delta * 18.0, 0.0, 1.0))
		if name_tag != null:
			name_tag.text = ("%s [MIC]" % player_display_name) if is_speaking else player_display_name
			name_tag.modulate = Color(0.45, 1.0, 0.55, 1.0) if is_speaking else Color.WHITE
		return

	_hud_emit_acc += delta
	if _hud_emit_acc >= 0.05:
		_hud_emit_acc = 0.0
		_emit_hud_snapshot()

func set_paused(paused: bool) -> void:
	if is_paused == paused:
		return
	is_paused = paused
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED
	EventBus.pause_toggled.emit(paused)

func apply_knockback_from_server(impulse: Vector3, stun_duration: float = 0.5) -> void:
	if NetworkManager.is_connected_to_network():
		_rpc_apply_knockback.rpc_id(get_multiplayer_authority(), impulse, stun_duration)
	else:
		apply_knockback(impulse, stun_duration)

@rpc("any_peer", "call_local", "reliable")
func _rpc_apply_knockback(impulse: Vector3, stun_duration: float) -> void:
	if NetworkManager.is_connected_to_network():
		var sender: int = multiplayer.get_remote_sender_id()
		if sender != 0 and sender != 1:
			return
	apply_knockback(impulse, stun_duration)

func apply_knockback(impulse: Vector3, stun_duration: float = 0.5) -> void:
	if not is_multiplayer_authority():
		return
	velocity += impulse
	_stun_timer = maxf(_stun_timer, stun_duration)
	_camera_roll = deg_to_rad(14.0) * (-1.0 if randf() < 0.5 else 1.0)
	_camera_shake = 0.12

func get_grab_forward() -> Vector3:
	return -head.global_transform.basis.z if head != null else -global_transform.basis.z

func get_grab_target_position() -> Vector3:
	if head == null:
		return global_position + Vector3.UP * STAND_EYE_HEIGHT
	var forward: Vector3 = global_transform.basis * Vector3.FORWARD.rotated(Vector3.RIGHT, head_pitch)
	return head.global_position + forward * clampf(grab_distance, 1.4, 4.5)

func get_head_basis() -> Basis:
	return Basis(Vector3.UP, rotation.y) * Basis(Vector3.RIGHT, head_pitch)

func get_grab_rotate_delta() -> Vector2:
	return grab_rotate_delta

func get_lift_strength() -> float:
	return 1.0

func force_release_grab() -> void:
	if grabber_component != null:
		grabber_component.force_release_from_server()

func _emit_footstep_noise(delta: float, sprinting: bool) -> void:
	if noise_emitter == null or not is_on_floor() or is_crouching:
		_step_distance_acc = 0.0
		return
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if horiz_speed < 1.2:
		_step_distance_acc = 0.0
		return
	_step_distance_acc += horiz_speed * delta
	if _step_distance_acc >= (1.9 if sprinting else 2.2):
		_step_distance_acc = 0.0
		noise_emitter.emit_noise(14.0 if sprinting else 5.5, 0.85 if sprinting else 0.3, get_multiplayer_authority())

func _update_visual_fx(delta: float) -> void:
	var t: float = clampf(delta * 12.0, 0.0, 1.0)
	if head != null:
		head.position.y = lerpf(head.position.y, CROUCH_EYE_HEIGHT if is_crouching else STAND_EYE_HEIGHT, t)
	if collision_shape != null and collision_shape.shape is CapsuleShape3D:
		var cap: CapsuleShape3D = collision_shape.shape as CapsuleShape3D
		cap.height = lerpf(cap.height, CROUCH_CAPSULE_HEIGHT if is_crouching else STAND_CAPSULE_HEIGHT, t)
		collision_shape.position.y = cap.height * 0.5
	if is_multiplayer_authority() and camera != null:
		_camera_roll = lerpf(_camera_roll, 0.0, clampf(delta * 8.0, 0.0, 1.0))
		_camera_shake = maxf(0.0, _camera_shake - delta * 0.45)
		camera.rotation.z = _camera_roll
		camera.h_offset = randf_range(-_camera_shake, _camera_shake) if _camera_shake > 0.001 else 0.0
		camera.v_offset = randf_range(-_camera_shake, _camera_shake) if _camera_shake > 0.001 else 0.0

func _emit_hud_snapshot() -> void:
	EventBus.local_hud_updated.emit({
		"health": health_component.current_health if health_component != null else 100.0,
		"max_health": health_component.max_health if health_component != null else 100.0,
		"stamina": stamina,
		"max_stamina": MAX_STAMINA,
		"prompt": grabber_component.get_hover_prompt() if grabber_component != null else "",
		"is_grabbing": grabber_component.is_grabbing() if grabber_component != null else false,
		"is_speaking": is_speaking,
	})

func _on_pause_toggled(paused: bool) -> void:
	if is_paused != paused:
		is_paused = paused
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED
