# Project Architecture Rules (`forrrge`)

This document defines the strict architectural rules for all phases (Phases 1–10) of our 6-player co-op physics-based blacksmithing, mining, and horror-comedy roguelite.

---

## 1. Engine & Language Standards
- **Engine:** Godot `4.7.2-stable` (Forward Plus renderer, Jolt Physics 3D).
- **Language:** GDScript 2.0 with **strict static typing** everywhere:
  - Always type variables (`var count: int = 0`), parameters, and return types (`func get_gold() -> int:`).
  - Always type signals (`signal gold_changed(new_gold: int, delta: int)`).
  - Declare `class_name` on all reusable scripts and components.
  - **Exception:** Autoload singletons (`EventBus`, `GameState`, `NetworkManager`) omit `class_name` to avoid shadowing the global singleton identifier.

## 2. Modularity & Script Size
- **Composition over Inheritance:** Build gameplay behaviors using small, focused Component nodes under `res://src/components/` (e.g., `Grabbable`, `Health`, `NoiseEmitter`) rather than deep class hierarchies.
- **Script Size Limit:** Keep every script focused on a single responsibility and under **~250 lines**. Split large systems into cleanly composed sub-components or helper classes.

## 3. Decoupling & Node References
- **No Fragile Relative Paths:** NEVER use relative traversal paths like `get_node("../../...")` or `$"../../SomeNode"`.
- **Allowed Wiring:**
  - `@export` node or resource references wired in the inspector.
  - `Groups` for discovering dynamic scene actors (`players`, `grabbables`, `spawn_points`, etc.).
  - Global `EventBus` autoload signals for cross-system communication without tight coupling.

## 4. Data-Driven Design
- All game content—ores, weapon parts, cards, upgrades—must live as typed Godot `Resource` scripts and `.tres` asset files under `res://data/`.
- Systems should read stats, meshes, icons, and modifiers from `.tres` resources instead of hardcoding content tables inside gameplay scripts.

## 5. Multiplayer Authority Model
- **Server-Authoritative (`multiplayer.is_server()` / Peer ID `1`):**
  - World state, physics item ownership/transforms, crafting & furnace progress, economy (gold, quota), RNG seeds, day/phase transitions, and enemy AI are authoritative on the server.
  - Clients only hold authority over their own player input, movement stub/character controller, and local camera, sending gameplay interaction requests to the server via `@rpc`.
- **Transport Abstraction:** `NetworkManager` isolates peer creation behind `TransportType` (`ENET`, `STEAM_P2P`) so Steam P2P can be integrated in Phase 10 without rewriting lobby or gameplay RPCs.

## 6. Scene Integrity
- Keep `.tscn` files clean and minimal.
- Avoid hand-editing conflicting `uid://` strings; let Godot generate and manage resource `.uid` sidecars through editor saves and `EditorFileSystem.scan()`.

---

## 7. Folder Hierarchy

```text
res://
├── ARCHITECTURE.md
├── project.godot
├── src/
│   ├── core/          # Autoloads (EventBus, GameState, NetworkManager)
│   ├── components/    # Reusable composition nodes (Grabbable, Health, NoiseEmitter)
│   ├── player/        # Player controller, camera, player_stub
│   ├── workshop/      # Forge, anvil, bellows, workshop scenes
│   ├── mine/          # Procedural mine, ore veins, hazards
│   ├── enemies/       # Horror-comedy AI entities
│   ├── weapons/       # Modular weapon assembly & combat hitboxes
│   └── ui/            # Main menu, lobby, HUD, card selection
├── data/
│   ├── ores/          # Ore Resource definitions & .tres files
│   ├── weapons/       # Weapon part Resources & .tres files
│   ├── cards/         # Roguelite modifier cards
│   └── upgrades/      # Workshop & player upgrades
└── assets/
    ├── materials/     # Shared StandardMaterial3D / ShaderMaterial assets
    ├── shaders/       # Custom .gdshader files
    └── audio/         # SFX & ambience
```

---

## 8. 3D Physics Layers

| Layer | Name | Purpose |
| :--- | :--- | :--- |
| 1 | `World` | Static geometry, floors, walls, terrain |
| 2 | `Player` | Player `CharacterBody3D` capsules |
| 3 | `PhysicsItem` | Grabbable ores, ingots, weapons, props |
| 4 | `Interactable` | Workstations, doors, levers, buttons |
| 5 | `Enemy` | Monsters and enemy hitboxes/bodies |
| 6 | `WeaponHitbox` | Active swing/projectile damage volumes |

---

## 9. Input Map Actions

| Action | Default Binding | Action | Default Binding |
| :--- | :--- | :--- | :--- |
| `move_forward` | `W` | `interact` | `E` |
| `move_back` | `S` | `grab` | Left Mouse (`1`) |
| `move_left` | `A` | `use_secondary` | Right Mouse (`2`) |
| `move_right` | `D` | `throw_item` | `F` |
| `jump` | `Space` | `drop_item` | `G` |
| `sprint` | `Shift` | `push_to_talk` | `V` |
| `crouch` | `Ctrl` | `pause` | `Escape` |
