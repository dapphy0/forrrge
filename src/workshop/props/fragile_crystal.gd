class_name FragileCrystal
extends RigidBody3D

## Test fragile prop that flashes bright red and logs an impact warning when slammed hard.

@export var grabbable: GrabbableComponent
@export var crystal_mesh: MeshInstance3D

var _base_material: Material
var _flash_material: StandardMaterial3D
var _flash_token: int = 0


func _ready() -> void:
	if crystal_mesh != null:
		_base_material = crystal_mesh.get_active_material(0)
	_flash_material = StandardMaterial3D.new()
	_flash_material.albedo_color = Color(1.0, 0.15, 0.15, 1.0)
	_flash_material.emission_enabled = true
	_flash_material.emission = Color(1.0, 0.1, 0.1, 1.0)
	_flash_material.emission_energy_multiplier = 3.5

	if grabbable != null:
		grabbable.impacted.connect(_on_impacted)


func _on_impacted(impact_speed: float) -> void:
	if NetworkManager.is_connected_to_network():
		if multiplayer.is_server():
			_rpc_flash_impact.rpc(impact_speed)
	else:
		_trigger_impact_feedback(impact_speed)


@rpc("any_peer", "call_local", "reliable")
func _rpc_flash_impact(impact_speed: float) -> void:
	if NetworkManager.is_connected_to_network():
		var sender: int = multiplayer.get_remote_sender_id()
		if sender != 0 and sender != 1:
			return
	_trigger_impact_feedback(impact_speed)


func _trigger_impact_feedback(impact_speed: float) -> void:
	print("FRAGILE IMPACT WARNING: Fragile Crystal hit at %.2f m/s!" % impact_speed)
	if crystal_mesh == null:
		return
	_flash_token += 1
	var my_token: int = _flash_token
	crystal_mesh.material_override = _flash_material
	get_tree().create_timer(0.5).timeout.connect(func() -> void:
		if is_instance_valid(self) and is_instance_valid(crystal_mesh) and _flash_token == my_token:
			crystal_mesh.material_override = null
	)
