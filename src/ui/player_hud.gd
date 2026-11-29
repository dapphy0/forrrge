class_name PlayerHUD
extends Control

## Minimal gameplay HUD: dynamic crosshair, grabbable prompt, HP/stamina, mic indicator, and ESC pause menu.

@export var crosshair_dot: ColorRect
@export var prompt_label: Label
@export var health_bar: ProgressBar
@export var stamina_bar: ProgressBar
@export var mic_label: Label
@export var pause_overlay: Control
@export var resume_button: Button
@export var leave_button: Button


func _ready() -> void:
	EventBus.local_hud_updated.connect(_on_local_hud_updated)
	EventBus.pause_toggled.connect(_on_pause_toggled)
	if resume_button != null:
		resume_button.pressed.connect(_on_resume_pressed)
	if leave_button != null:
		leave_button.pressed.connect(_on_leave_pressed)
	if pause_overlay != null:
		pause_overlay.visible = false
	if prompt_label != null:
		prompt_label.text = ""


func _on_local_hud_updated(data: Dictionary) -> void:
	var hp: float = float(data.get("health", 100.0))
	var max_hp: float = maxf(1.0, float(data.get("max_health", 100.0)))
	var stam: float = float(data.get("stamina", 100.0))
	var max_stam: float = maxf(1.0, float(data.get("max_stamina", 100.0)))
	var prompt: String = str(data.get("prompt", ""))
	var is_grabbing: bool = bool(data.get("is_grabbing", false))
	var is_speaking: bool = bool(data.get("is_speaking", false))

	if health_bar != null:
		health_bar.max_value = max_hp
		health_bar.value = hp
	if stamina_bar != null:
		stamina_bar.max_value = max_stam
		stamina_bar.value = stam
	if prompt_label != null:
		prompt_label.text = prompt
	if crosshair_dot != null:
		var active: bool = is_grabbing or not prompt.is_empty()
		var size_px: float = 10.0 if active else 6.0
		crosshair_dot.custom_minimum_size = Vector2(size_px, size_px)
		crosshair_dot.size = Vector2(size_px, size_px)
		crosshair_dot.offset_left = -size_px * 0.5
		crosshair_dot.offset_top = -size_px * 0.5
		crosshair_dot.offset_right = size_px * 0.5
		crosshair_dot.offset_bottom = size_px * 0.5
		crosshair_dot.color = Color(1.0, 0.78, 0.25, 0.95) if active else Color(1.0, 1.0, 1.0, 0.85)
	if mic_label != null:
		mic_label.text = "[V] TALKING" if is_speaking else "[V] Mic"
		mic_label.modulate = Color(0.4, 1.0, 0.5, 1.0) if is_speaking else Color(0.75, 0.75, 0.75, 0.85)


func _on_pause_toggled(is_paused: bool) -> void:
	if pause_overlay != null:
		pause_overlay.visible = is_paused


func _on_resume_pressed() -> void:
	EventBus.pause_toggled.emit(false)


func _on_leave_pressed() -> void:
	if pause_overlay != null:
		pause_overlay.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	NetworkManager.disconnect_from_game(true)
