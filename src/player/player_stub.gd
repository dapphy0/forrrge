class_name PlayerStub
extends CharacterBody3D

## Minimal networked player stub for Phase 1 multiplayer movement verification.

@export var move_speed: float = 6.0
@export var mesh_instance: MeshInstance3D
@export var name_label: Label3D
@export var synchronizer: MultiplayerSynchronizer

var player_display_name: String = "Blacksmith"
var player_color: Color = Color.ORANGE_RED
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)


func configure(
	p_peer_id: int,
	p_display_name: String,
	p_color: Color,
	spawn_position: Vector3
) -> void:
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
	_apply_visuals()
	set_physics_process(is_multiplayer_authority())


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = 0.0

	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var move_dir := Vector3(input_dir.x, 0.0, input_dir.y)
	if move_dir.length_squared() > 0.001:
		move_dir = move_dir.normalized()
		velocity.x = move_dir.x * move_speed
		velocity.z = move_dir.z * move_speed
		rotation.y = atan2(-move_dir.x, -move_dir.z)
	else:
		velocity.x = move_toward(velocity.x, 0.0, move_speed * 6.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, move_speed * 6.0 * delta)

	move_and_slide()


func _apply_visuals() -> void:
	if name_label != null:
		name_label.text = player_display_name
	if mesh_instance != null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = player_color
		mesh_instance.material_override = mat
