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

# --- Run Loop & Economy Signals ---
signal quota_updated(current_value: int, target_value: int)
signal gold_changed(new_gold: int, delta: int)
signal day_changed(new_day: int)
signal phase_changed(new_phase: String)

@warning_ignore_restore("unused_signal")

# --- Future Phase Signal Categories (Add typed signals in their respective phases) ---
# Phase 2–3: Physics & Interaction (item_grabbed, item_released, item_thrown, noise_emitted)
# Phase 4–5: Mining & Dungeon (ore_mined, vein_depleted, cave_collapsed)
# Phase 6–7: Forging & Weapons (smelt_started, ingot_forged, weapon_assembled, card_drafted)
# Phase 8–9: Enemies & Horror (enemy_alerted, player_downed, quota_failed)
