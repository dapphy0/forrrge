extends Node

## Global event bus for decoupled cross-system communication.
## Autoload singleton: omit `class_name` to prevent shadowing the `EventBus` global.

@warning_ignore_start("unused_signal")

# --- Lobby & Network Signals ---
signal player_connected(peer_id: int, player_info: Dictionary)
signal player_disconnected(peer_id: int)
signal lobby_updated(players: Dictionary)
signal connection_succeeded()
signal connection_failed(reason: String)
signal server_disconnected()
signal game_started(scene_path: String)
signal all_peers_scene_ready(scene_path: String)
signal returned_to_menu()

# --- Run Loop & Economy Signals ---
signal quota_updated(current_value: int, target_value: int)
signal gold_changed(new_gold: int, delta: int)
signal day_changed(new_day: int)
signal phase_changed(new_phase: String)

# --- Phase 2: Physics, Player & Voice Signals ---
signal noise_emitted(world_pos: Vector3, radius: float, loudness: float, source_peer_id: int)
signal player_damaged(peer_id: int, amount: float, remaining_hp: float)
signal player_died(peer_id: int)
signal local_hud_updated(data: Dictionary)
signal pause_toggled(is_paused: bool)

@warning_ignore_restore("unused_signal")

# --- Future Phase Signal Categories (Add typed signals in their respective phases) ---
# Phase 4-5: Mining & Dungeon (ore_mined, vein_depleted, cave_collapsed)
# Phase 6-7: Forging & Weapons (smelt_started, ingot_forged, weapon_assembled, card_drafted)
# Phase 8-9: Enemies & Horror (enemy_alerted, player_downed, quota_failed)
