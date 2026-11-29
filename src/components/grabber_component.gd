class_name GrabberComponent
extends Node

## Player-side R.E.P.O. grabber controller & synced tether beam visualizer.

const MIN_GRAB_DISTANCE: float = 1.4
const MAX_GRAB_DISTANCE: float = 4.5
const SCROLL_STEP: float = 0.28
const THROW_FORCE: float = 11.5
const ROTATE_SENSITIVITY: float = 0.015

@export var player: CharacterBody3D
@export var head: Node3D
@export var interact_ray: RayCast3D
@export var grab_beam_visual: MeshInstance3D

var _local_grabbed_body: RigidBody3D
var _hovered_grabbable: GrabbableComponent
var _pending_rotate_delta: Vector2 = Vector2.ZERO
var _server_held_grabbable: GrabbableComponent

func _ready() -> void:
	if grab_beam_visual != null:
		grab_beam_visual.top_level = true
		grab_beam_visual.visible = false
	if not is_multiplayer_authority():
		set_process_unhandled_input(false)

func _exit_tree() -> void:
	_server_detach_grab()

func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or player == null or bool(player.get("is_paused")):
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and _local_grabbed_body != null:
			var dist: float = float(player.get("grab_distance"))
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				player.set("grab_distance", clampf(dist + SCROLL_STEP, MIN_GRAB_DISTANCE, MAX_GRAB_DISTANCE))
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				player.set("grab_distance", clampf(dist - SCROLL_STEP, MIN_GRAB_DISTANCE, MAX_GRAB_DISTANCE))

	if event.is_action_pressed("grab"):
		_try_begin_grab()
	elif event.is_action_released("grab") or event.is_action_pressed("drop_item"):
		if _local_grabbed_body != null:
			_release_local_grab()
	elif event.is_action_pressed("throw_item") and _local_grabbed_body != null:
		_throw_local_grab()

func _physics_process(_delta: float) -> void:
	if not is_multiplayer_authority() or player == null:
		return
	player.set("grab_rotate_delta", _pending_rotate_delta)
	_pending_rotate_delta = Vector2.ZERO
	_update_hover_target()
	if _local_grabbed_body != null and (not is_instance_valid(_local_grabbed_body) or not Input.is_action_pressed("grab")):
		_release_local_grab()

func _process(_delta: float) -> void:
	_update_beam_visual()

func is_rotating_item() -> bool:
	return _local_grabbed_body != null and Input.is_action_pressed("use_secondary")

func add_rotate_input(relative: Vector2) -> void:
	_pending_rotate_delta += relative * ROTATE_SENSITIVITY

func is_grabbing() -> bool:
	return _local_grabbed_body != null and is_instance_valid(_local_grabbed_body)

func get_hover_prompt() -> String:
	if is_grabbing():
		return "[LMB/G] Release | [RMB] Rotate | [Scroll] Distance | [F] Throw"
	if _hovered_grabbable != null and is_instance_valid(_hovered_grabbable):
		return "%s (%.0f kg) - [LMB] Grab" % [_hovered_grabbable.item_name, _hovered_grabbable.weight_kg]
	return ""

func force_release_from_server() -> void:
	_server_detach_grab()
	if NetworkManager.is_connected_to_network() and player != null:
		_rpc_client_force_release.rpc_id(player.get_multiplayer_authority())
	else:
		_clear_local_grab_state()

func _update_hover_target() -> void:
	_hovered_grabbable = null
	if _local_grabbed_body != null or interact_ray == null or not interact_ray.is_colliding():
		return
	var collider: Object = interact_ray.get_collider()
	if collider is RigidBody3D:
		_hovered_grabbable = _find_grabbable(collider as Node)

func _try_begin_grab() -> void:
	if interact_ray == null or player == null:
		return
	interact_ray.force_raycast_update()
	if not interact_ray.is_colliding():
		return
	var collider: Object = interact_ray.get_collider()
	if not (collider is RigidBody3D):
		return
	var body: RigidBody3D = collider as RigidBody3D
	if _find_grabbable(body) == null:
		return

	_local_grabbed_body = body
	var hit_dist: float = interact_ray.global_position.distance_to(interact_ray.get_collision_point())
	player.set("grab_distance", clampf(hit_dist, MIN_GRAB_DISTANCE, MAX_GRAB_DISTANCE))
	player.set("grabbed_item_path", body.get_path())
	if NetworkManager.is_connected_to_network():
		_rpc_server_grab.rpc_id(1, body.get_path())
	else:
		_server_attach_grab(body.get_path())

func _release_local_grab() -> void:
	_clear_local_grab_state()
	if NetworkManager.is_connected_to_network():
		_rpc_server_release.rpc_id(1)
	else:
		_server_detach_grab()

func _throw_local_grab() -> void:
	var forward: Vector3 = -head.global_transform.basis.z if head != null else Vector3.FORWARD
	if player != null and player.has_method("get_grab_forward"):
		forward = player.call("get_grab_forward")
	_clear_local_grab_state()
	if NetworkManager.is_connected_to_network():
		_rpc_server_throw.rpc_id(1, forward, THROW_FORCE)
	else:
		_server_throw_grab(forward, THROW_FORCE)

func _clear_local_grab_state() -> void:
	_local_grabbed_body = null
	_pending_rotate_delta = Vector2.ZERO
	if player != null:
		player.set("grab_rotate_delta", Vector2.ZERO)
		player.set("grabbed_item_path", NodePath(""))

func _is_valid_owner_rpc() -> bool:
	if not multiplayer.is_server() or player == null:
		return false
	var sender_id: int = multiplayer.get_remote_sender_id()
	return sender_id == 0 or sender_id == player.get_multiplayer_authority()

@rpc("any_peer", "call_local", "reliable")
func _rpc_server_grab(item_path: NodePath) -> void:
	if _is_valid_owner_rpc():
		_server_attach_grab(item_path)

@rpc("any_peer", "call_local", "reliable")
func _rpc_server_release() -> void:
	if _is_valid_owner_rpc():
		_server_detach_grab()

@rpc("any_peer", "call_local", "reliable")
func _rpc_server_throw(direction: Vector3, force: float) -> void:
	if _is_valid_owner_rpc():
		_server_throw_grab(direction, clampf(force, 0.0, 20.0))

@rpc("any_peer", "call_local", "reliable")
func _rpc_client_force_release() -> void:
	if NetworkManager.is_connected_to_network():
		var sender: int = multiplayer.get_remote_sender_id()
		if sender != 0 and sender != 1:
			return
	_clear_local_grab_state()

func _server_attach_grab(item_path: NodePath) -> void:
	_server_detach_grab()
	if item_path.is_empty() or player == null:
		return
	var target_node: Node = get_node_or_null(item_path)
	if not (target_node is RigidBody3D):
		return
	var grabbable: GrabbableComponent = _find_grabbable(target_node)
	if grabbable == null:
		return
	_server_held_grabbable = grabbable
	grabbable.add_grabber(player.get_multiplayer_authority(), player)

func _server_detach_grab() -> void:
	if _server_held_grabbable != null and is_instance_valid(_server_held_grabbable) and player != null:
		_server_held_grabbable.remove_grabber(player.get_multiplayer_authority())
	_server_held_grabbable = null

func _server_throw_grab(direction: Vector3, force: float) -> void:
	if _server_held_grabbable == null or not is_instance_valid(_server_held_grabbable) or player == null:
		_server_held_grabbable = null
		return
	var held: GrabbableComponent = _server_held_grabbable
	_server_held_grabbable = null
	held.apply_throw_impulse(direction, force, player.get_multiplayer_authority())

func _update_beam_visual() -> void:
	if grab_beam_visual == null or player == null or head == null:
		return
	var item_path: NodePath = player.get("grabbed_item_path") as NodePath
	var target_node: Node3D = get_node_or_null(item_path) as Node3D if not item_path.is_empty() else null
	if target_node == null or not is_instance_valid(target_node):
		grab_beam_visual.visible = false
		return

	var h_basis: Basis = head.global_transform.basis
	var start_pos: Vector3 = head.global_position + h_basis.x * 0.22 - h_basis.y * 0.16 - h_basis.z * 0.35
	var delta_vec: Vector3 = target_node.global_position - start_pos
	var dist: float = delta_vec.length()
	if dist < 0.05:
		grab_beam_visual.visible = false
		return

	grab_beam_visual.visible = true
	grab_beam_visual.global_position = (start_pos + target_node.global_position) * 0.5
	var up_dir: Vector3 = delta_vec / dist
	var ref_axis: Vector3 = Vector3.FORWARD if absf(up_dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	var right_dir: Vector3 = up_dir.cross(ref_axis).normalized()
	grab_beam_visual.global_basis = Basis(right_dir, up_dir, right_dir.cross(up_dir).normalized())
	grab_beam_visual.scale = Vector3(1.0, dist, 1.0)

func _find_grabbable(body_node: Node) -> GrabbableComponent:
	for child: Node in body_node.get_children():
		if child is GrabbableComponent:
			return child as GrabbableComponent
	return null
