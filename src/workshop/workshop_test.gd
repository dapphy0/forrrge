class_name WorkshopTest
extends Node3D

## Phase 2 workshop test arena: exposes player and physics prop spawn markers to Main.

@export var spawn_points_container: Node3D
@export var prop_spawn_points_container: Node3D


func get_player_spawn_positions() -> Array[Vector3]:
	var positions: Array[Vector3] = []
	if spawn_points_container != null:
		for child: Node in spawn_points_container.get_children():
			if child is Marker3D:
				positions.append((child as Marker3D).global_position)
	if positions.is_empty():
		positions.append(Vector3(0.0, 0.2, 0.0))
	return positions


func get_prop_spawn_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	if prop_spawn_points_container == null:
		return specs
	for child: Node in prop_spawn_points_container.get_children():
		if not (child is Marker3D):
			continue
		var marker: Marker3D = child as Marker3D
		var prop_type: String = ""
		if marker.name.begins_with("LightCrate"):
			prop_type = "light_crate"
		elif marker.name.begins_with("HeavySafe"):
			prop_type = "heavy_safe"
		elif marker.name.begins_with("FragileCrystal"):
			prop_type = "fragile_crystal"
		if not prop_type.is_empty():
			specs.append({
				"prop_type": prop_type,
				"name": marker.name,
				"spawn_pos": marker.global_position,
			})
	return specs
