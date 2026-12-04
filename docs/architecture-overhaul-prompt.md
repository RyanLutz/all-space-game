# Architecture Overhaul — Godot Anti-Pattern Fixes
*Prompt for Kimi k2.6 / Opencode — execute phases in order, one at a time*

---

## Context

This is **Deep March**, a top-down 3D space combat game built in Godot 4.6 / GDScript.
Physics on the XZ plane (Y = 0). No 2D nodes anywhere. The codebase is on branch
`claude/architecture-overhaul-DF8iP`.

A code audit identified several Godot anti-patterns and a widespread use of JSON data
files where Godot's native Resource (`.tres`) system is the correct tool. This document
is a sequenced set of fix phases. **Complete and commit each phase before starting the
next.** Each phase is independent of future phases but builds on previous ones.

Read `docs/agent_brief.md` and `docs/spec/core_spec.md` before starting any phase.
Any spec-breaking decision requires a deviation report — see agent_brief.md §Deviation
Protocol.

---

## Phase 1 — Signal & Type Cleanup (Mechanical, No Spec Changes)

### Goal
Replace all deprecated Godot 3-style `emit_signal("string")` calls with typed Godot 4
`.emit()` calls. Replace string-based `connect("signal", cb)` with typed
`signal.connect(cb)`. Fix duck-typing patterns with typed casts.

### What to do

**1a. Replace `emit_signal("name", ...)` → `signal_name.emit(...)`**

Every occurrence of `_event_bus.emit_signal(...)` must become `_event_bus.<signal>.emit(...)`.

Files with violations (grep confirms these):
- `gameplay/entities/Ship.gd` — lines with `emit_signal("shield_depleted", ...)`,
  `emit_signal("hull_critical", ...)`, `emit_signal("ship_destroyed", ...)`
- `gameplay/entities/ShipFactory.gd` — `emit_signal.call_deferred("ship_spawned", ship)`
  → `ship_spawned.emit.call_deferred(ship)`
- `gameplay/weapons/WeaponComponent.gd` — all `emit_signal("request_spawn_dumb", ...)`,
  `emit_signal("request_spawn_guided", ...)`, `emit_signal("weapon_fired", ...)`,
  `emit_signal("request_fire_hitscan", ...)`
- `gameplay/ai/AIController.gd` — all `emit_signal(...)` calls
- `gameplay/weapons/HardpointComponent.gd` — `emit_signal("hardpoint_state_changed", ...)`
- `core/services/PlayerState.gd` — any `emit_signal(...)` calls
- `gameplay/weapons/GuidedProjectilePool.gd` — any `emit_signal(...)` calls

**1b. Replace `connect("signal", cb)` → `signal.connect(cb)`**

String-based `.connect()` calls in:
- `gameplay/ai/AIController.gd` — `_event_bus.connect("request_tactical_move", ...)` etc.
- `gameplay/fleet_command/InputManager.gd` — `_event_bus.connect("player_ship_changed", ...)`
- All other `.connect("string_name", callback)` occurrences project-wide

Correct form: `_event_bus.request_tactical_move.connect(_on_request_tactical_move)`

**1c. Fix duck-typing property access**

In `gameplay/ai/AIController.gd`:
```gdscript
# BEFORE:
var ship := get_parent()
_is_player = ship.is_player if "is_player" in ship else false
_spawn_position = ship.global_position

# AFTER:
var ship := get_parent() as Ship
_is_player = ship.is_player if ship != null else false
_spawn_position = ship.global_position if ship != null else Vector3.ZERO
```

In `gameplay/vfx/VFXManager.gd`:
```gdscript
# BEFORE:
var class_id: String = ship.get("class_id") if "class_id" in ship else ""

# AFTER:
var ship_node := ship as Ship
var class_id: String = ship_node.class_id if ship_node != null else ""
```

In `gameplay/ai/AIController._on_exit_state()`:
```gdscript
# BEFORE:
var ship := get_parent()
if ship and "input_fire" in ship:

# AFTER:
var ship := get_parent() as Ship
if ship != null:
```

**1d. Fix absolute path node lookup**

In `gameplay/world/GameOrchestrator.gd` `_ready()`:
```gdscript
# BEFORE:
_starfield = get_node_or_null("/root/StarField")

# AFTER:
_starfield = get_node_or_null("/root/StarField")  # StarField is an autoload
# Change to: _starfield = Engine.get_singleton("StarField") if Engine.has_singleton("StarField") else null
# OR if StarField is registered via ServiceLocator, use that.
# Check how StarField is declared in project.godot and use the matching access method.
```

### Acceptance criteria
- `grep -r 'emit_signal(' --include="*.gd" .` returns zero results
- `grep -r '\.connect("' --include="*.gd" .` returns zero results  
- No `"property" in node` guards remain where the type is known
- Game still runs; all existing test scenes open without errors

### Spec updates needed
None — this is a pure Godot 4 idiom correction.

---

## Phase 2 — ServiceLocator → Godot Autoloads

### Goal
Remove the C# `ServiceLocator` pattern. Replace the `Engine.get_singleton("ServiceLocator").GetService("X")` call chain (present in **every** GDScript system file — ~45 files) with direct autoload access, which is Godot's native dependency-injection mechanism.

### Background
`ServiceLocator.cs` is a C# autoload that holds a `Dictionary<string, Node>`. Every
GDScript system gets a reference to it, then calls `.GetService("Name")` to retrieve
another node. This adds a C# bridge hop for every service lookup and loses all type
information. Godot autoloads do exactly the same thing — they are globally accessible
named singletons — but with full type safety and editor integration.

**Important:** `ProjectileManager` must remain C# per the project spec. It can stay as
a regular autoload (no ServiceLocator needed for it either — it's already in the tree).

### What to do

**2a. Register all GDScript services as autoloads in `project.godot`**

The services currently registered by `GameBootstrap.gd` are:
- `PerformanceMonitor` → `core/services/PerformanceMonitor.gd`
- `ContentRegistry` → `core/services/ContentRegistry.gd`
- `GameEventBus` → `core/GameEventBus.gd`
- `PlayerState` → `core/services/PlayerState.gd`
- `VFXManager` → `gameplay/vfx/VFXManager.gd`
- `ProjectileManager` → `gameplay/weapons/ProjectileManager.cs` (already should be)
- `StanceController` is registered dynamically in GameOrchestrator — move it to a
  static autoload or restructure (see Phase 4)

Add each to `project.godot` under `[autoload]`:
```
PerformanceMonitor="*res://core/services/PerformanceMonitor.gd"
GameEventBus="*res://core/GameEventBus.gd"
ContentRegistry="*res://core/services/ContentRegistry.gd"
PlayerState="*res://core/services/PlayerState.gd"
VFXManager="*res://gameplay/vfx/VFXManager.gd"
```
Keep the `*` prefix for autoloads that need to be instantiated (it means "create an
instance", not "preload"). Confirm the correct Godot 4 project.godot syntax.

**2b. Replace all `Engine.get_singleton("ServiceLocator").GetService("X")` call sites**

The pattern to replace across all ~45 GDScript files:
```gdscript
# BEFORE (in every _ready()):
var service_locator := Engine.get_singleton("ServiceLocator")
_perf = service_locator.GetService("PerformanceMonitor")
_event_bus = service_locator.GetService("GameEventBus")

# AFTER:
# No _ready() lookup needed — access directly by autoload name
# _perf and _event_bus vars can be removed entirely; just call PerformanceMonitor.begin() etc.
# OR keep cached refs if the system calls them frequently:
var _perf: PerformanceMonitor  # typed!
var _event_bus: GameEventBus   # typed!

func _ready() -> void:
    _perf = PerformanceMonitor
    _event_bus = GameEventBus
```

Since autoloads are globally accessible by name, the cached-reference pattern is still
fine for readability but the lookup is now free (no Dictionary, no C# bridge).

**2c. Simplify or remove `GameBootstrap.gd`**

Once services are autoloads, `GameBootstrap` no longer needs to create and register them.
Its remaining job is registering custom `Performance` monitors. Move that logic into each
system's own `_ready()`, or keep a slim `GameBootstrap` that only does monitor
registration. Delete or gut the file.

**2d. Delete `ServiceLocator.cs`**

Once no GDScript file references `Engine.get_singleton("ServiceLocator")`, the C# file
can be deleted and its autoload entry removed from `project.godot`.

**2e. Handle `StanceController` dynamic registration**

`GameOrchestrator` currently does:
```gdscript
_service_locator.Register("StanceController", stance_controller)
```
After this phase, either:
- Make `StanceController` a static autoload (preferred — it's a singleton in practice)
- Or have `AIController` find it via `get_tree().get_nodes_in_group("stance_controller")[0]`
  after `StanceController.add_to_group("stance_controller")` in its `_ready()`

### Acceptance criteria
- `grep -r 'GetService\|ServiceLocator' --include="*.gd" .` returns zero results
- `ServiceLocator.cs` deleted (or kept only if ProjectileManager still needs it — check)
- All services accessible as typed autoload references
- Game still boots and all test scenes run

### Spec updates needed
- `docs/spec/core_spec.md` §5 Tech Stack: change "Service registry | ServiceLocator (C# autoload)" to "Service registry | Godot autoloads (project.godot)"
- `docs/agent_brief.md` Tech Stack table: same update
- `CLAUDE.md` Hard Constraints: remove ServiceLocator from the C#-only rule
- `docs/decisions_log.md`: append decision entry

---

## Phase 3 — Fix Scene Instantiation (`set_script` and `.new()` Anti-Patterns)

### Goal
Replace `Node3D.new()` + `set_script(load(...))` with proper PackedScene instantiation.
Fix factory methods that bypass existing `.tscn` files.

### What to do

**3a. Create `Star.tscn`, `Planet.tscn`, `Station.tscn`**

`gameplay/world/SolarSystem.gd` currently does:
```gdscript
var star := Node3D.new()
star.set_script(load("res://gameplay/world/Star.gd"))
# ...
var planet := Node3D.new()
planet.set_script(load("res://gameplay/world/Planet.gd"))
# ...
var station := Node3D.new()
station.set_script(load("res://gameplay/world/Station.gd"))
```

For each:
1. Create `Star.tscn` — root is a Node3D with `Star.gd` attached as script
2. Create `Planet.tscn` — root is a Node3D with `Planet.gd` attached as script
3. Create `Station.tscn` — root is a Node3D with `Station.gd` attached as script

Then update `SolarSystem.gd`:
```gdscript
const _STAR_SCENE := preload("res://gameplay/world/Star.tscn")
const _PLANET_SCENE := preload("res://gameplay/world/Planet.tscn")
const _STATION_SCENE := preload("res://gameplay/world/Station.tscn")

# In _build_stars():
var star := _STAR_SCENE.instantiate()
star.name = "Star_%d" % i
_star_group.add_child(star)
(star as StarBody).setup(data)

# In _build_planets() / _spawn_planet():
var planet := _PLANET_SCENE.instantiate()
# etc.
```

Check `Star.gd`, `Planet.gd`, `Station.gd` for their class_names — use those for the
typed casts.

**3b. Fix `ShipFactory` to use `AIController.tscn`**

`gameplay/ai/AIController.tscn` exists but is unused. In `ShipFactory._attach_ai_components()`:
```gdscript
# BEFORE:
var ai := AIController.new()

# AFTER:
const _AI_SCENE := preload("res://gameplay/ai/AIController.tscn")
var ai := _AI_SCENE.instantiate() as AIController
```

**3c. Fix `WarpDrive` instantiation in `ShipFactory`**

```gdscript
# BEFORE:
var warp := preload("res://gameplay/world/WarpDrive.gd").new()

# AFTER: Create WarpDrive.tscn (root Node with WarpDrive.gd script), then:
const _WARP_SCENE := preload("res://gameplay/world/WarpDrive.tscn")
var warp := _WARP_SCENE.instantiate() as WarpDrive
```

**3d. Fix `ShipFactory` parenting ships to World node instead of scene root**

```gdscript
# BEFORE:
get_tree().get_root().add_child.call_deferred(ship)

# AFTER: Find or accept a reference to the world node
# Option A: ShipFactory gets an @export var world_node: Node3D set by GameOrchestrator
# Option B: ShipFactory looks up a group: get_tree().get_nodes_in_group("world")[0]
# The World node in Main.tscn should call add_to_group("world") in its _ready()
# Then:
var world := get_tree().get_first_node_in_group("world")
if world:
    world.add_child.call_deferred(ship)
else:
    get_tree().get_root().add_child.call_deferred(ship)  # fallback
```

**3e. Fix shield mesh creation in `ShipFactory._create_shield_mesh()`**

The current method creates SphereMesh, ShaderMaterial, MeshInstance3D, and
ShieldEffectPlayer all procedurally. Create `ShieldMesh.tscn`:
- Root: `MeshInstance3D` named `ShieldMesh`, with `ShieldEffectPlayer` child
- `ShieldMesh.gd` script handles setup: `setup(radius, shader, color_params)`

Then in ShipFactory:
```gdscript
const _SHIELD_MESH_SCENE := preload("res://gameplay/entities/ShieldMesh.tscn")
var shield_mesh := _SHIELD_MESH_SCENE.instantiate()
shield_mesh.setup(radius, shader_params)
```

### Acceptance criteria
- `grep -r 'set_script' --include="*.gd" .` returns zero results
- `grep -r '\.new()' gameplay/world/SolarSystem.gd` returns zero results for Star/Planet/Station
- `Star.tscn`, `Planet.tscn`, `Station.tscn`, `WarpDrive.tscn`, `ShieldMesh.tscn` created
- SolarSystem test scene runs without errors

### Spec updates needed
- `docs/spec/core_spec.md` §8 Project Structure: add new scene files
- `docs/decisions_log.md`: append

---

## Phase 4 — UI as Scenes (Move Layout Out of Code)

### Goal
`GameOrchestrator._setup_fleet_command()` constructs an entire UI layer in GDScript,
including hardcoded pixel anchors and offsets. Move all of this into a proper scene.

### What to do

**4a. Create `FleetCommandLayer.tscn`**

This scene replaces everything `_setup_fleet_command()` builds in code. Structure:

```
FleetCommandLayer (Node)          ← FleetCommandLayer.gd script
    InputManager (Node)           ← InputManager.gd
    SelectionState (Node)         ← SelectionState.gd
    TacticalInputHandler (Node)   ← TacticalInputHandler.gd
    EscortQueue (Node)            ← EscortQueue.gd
    FormationController (Node)    ← FormationController.gd
    ShipFactory (Node)            ← ShipFactory.gd
    TacticalUI (CanvasLayer)      ← layer = 5
        ContextMenu (Control)     ← TacticalContextMenu.gd
        EscortPanel (Control)     ← EscortPanel.gd (use anchors set IN THE SCENE EDITOR)
    StanceController (Node)       ← StanceController.gd
```

`FleetCommandLayer.gd` wires the inter-node references that currently happen in
`_setup_fleet_command()`:
```gdscript
func _ready() -> void:
    $TacticalInputHandler.set_selection_state($SelectionState)
    $FormationController.set_escort_queue($EscortQueue)
    $TacticalUI/ContextMenu.set_escort_queue($EscortQueue)
    # Register StanceController as autoload or use group lookup
    $ShipFactory  # no wiring needed if services are autoloads (Phase 2)
```

**4b. Set EscortPanel layout in the scene editor, not in code**

The hardcoded values currently in GameOrchestrator:
```gdscript
escort_panel.anchor_left = 1.0
escort_panel.anchor_right = 1.0
escort_panel.offset_left = -220
escort_panel.offset_right = -10
escort_panel.offset_top = 10
escort_panel.offset_bottom = 200
```
Delete these and set the equivalent in `FleetCommandLayer.tscn` via the editor's
Layout controls on `EscortPanel`.

**4c. Simplify `GameOrchestrator._setup_fleet_command()`**

Replace the entire method body with:
```gdscript
func _setup_fleet_command() -> void:
    const FCL := preload("res://gameplay/fleet_command/FleetCommandLayer.tscn")
    var fcl := FCL.instantiate()
    add_child(fcl)
    _ship_factory = fcl.get_node("ShipFactory") as ShipFactory
    if _game_camera:
        fcl.get_node("InputManager").set_camera(_game_camera)
```

**4d. Move `StanceController` to a static autoload**

`StanceController` is registered as a service dynamically in `_setup_fleet_command()`.
If Phase 2 has been completed, add it to `project.godot` as a static autoload instead.
`AIController` currently retrieves it via ServiceLocator — after Phase 2 it accesses it
as `StanceController` directly.

### Acceptance criteria
- `FleetCommandLayer.tscn` exists and contains all the fleet subsystem nodes
- `GameOrchestrator._setup_fleet_command()` is ≤ 10 lines
- No anchor/offset values set in GDScript for EscortPanel
- PilotLoopTest.tscn and CombatTest.tscn still run

### Spec updates needed
- `docs/spec/core_spec.md` §8 Project Structure: add FleetCommandLayer.tscn
- `docs/decisions_log.md`: append

---

## Phase 5 — `_process` → `_physics_process` for Weapon/Heat Logic

### Goal
`WeaponComponent` and `HardpointComponent` run on `_process` (display framerate).
Both write state that `Ship._physics_process` consumes (`ship.input_fire`,
`hardpoint.is_overheated`). This causes a variable one-frame timing gap. Move them
to `_physics_process`.

### What to do

**5a. `HardpointComponent.gd`: rename `_process` → `_physics_process`**

The heat cooling logic in `HardpointComponent._process(delta)` runs every display frame.
Rename to `_physics_process(delta)`. Heat values are consumed by WeaponComponent which
also runs each frame; synchronizing both to the physics tick eliminates the desync.

```gdscript
# BEFORE:
func _process(delta: float) -> void:

# AFTER:
func _physics_process(delta: float) -> void:
```

**5b. `WeaponComponent.gd`: rename `_process` → `_physics_process`**

```gdscript
# BEFORE:
func _process(delta: float) -> void:

# AFTER:
func _physics_process(delta: float) -> void:
```

Note: The beam renderer visual update (`_beam_renderer.update(from, to)`) and pulse
timer are also in this method. These visual updates at physics tick rate is fine for
a top-down game — the difference between 60Hz visual and 60Hz physics is zero at
standard Godot settings. If physics tick rate is set lower than display rate in
project settings, visual-only updates (the beam line renderer) may need to stay in
`_process` separately. Check `ProjectSettings.physics/common/physics_ticks_per_second`.

**5c. Verify beam renderer visual smoothness**

If the physics tick rate is lower than display rate (common: 60Hz display, 60Hz physics
ticks is fine; but if physics is 30Hz, beams will stutter). Check project settings.
If they differ, split WeaponComponent: keep fire decisions in `_physics_process`,
keep beam line visual update in `_process`.

### Acceptance criteria
- `WeaponComponent._process` renamed to `_physics_process`
- `HardpointComponent._process` renamed to `_physics_process`
- Weapons fire correctly in combat test scenes
- Beam weapons render without stuttering

### Spec updates needed
- None if this is considered an implementation detail
- `docs/decisions_log.md`: append

---

## Phase 6 — JSON → Godot Resources (`.tres`) for Data

### Goal
Replace JSON data files with typed Godot `Resource` classes. This eliminates `JSON.new()`
boilerplate in every system, gives type safety, enables editor tweaking, and allows
`ResourceLoader` caching.

### Design decision required before starting

**The spec explicitly says:** "Data / modding: JSON — All tunable values; no recompile
for balance passes."

`.tres` files satisfy "no recompile for balance passes" equally — they are plain text,
hot-reloaded by Godot, and editable outside the engine in any text editor.

**The only genuine advantage JSON has over .tres is external moddability** — users
editing content without the Godot editor. If mod support is a design goal (Star Valor,
cited as inspiration, is heavily moddable), the right architecture is:
- Internal data (configs, archetypes, AI profiles) → `.tres` Resources
- Content data (ships, weapons, modules, effects) → keep JSON **at the mod-loading
  boundary only**, but parse them into typed Resource instances at startup

Write a deviation report and get confirmation before implementing this phase. The
deviation report format is in `docs/agent_brief.md` §Deviation Protocol.

Suggested deviation report:
```
[DEVIATION REQUIRED]
Spec:     core_spec.md §5, §7, §11
Problem:  Spec mandates JSON for all tunable data. JSON requires per-system
          parsing boilerplate, loses type safety, and is invisible to the editor.
          .tres files satisfy all stated requirements (no recompile, text format,
          version-controlled) while adding type safety and editor integration.
Options:
  A. Full migration to .tres — delete all JSON, create Resource classes for
     all data types. ContentRegistry scans for .tres instead of .json.
     Loses external moddability (mods need Godot editor).
  B. Hybrid — internal/config data (.tres): world_config, ai_profiles, factions,
     archetypes, damage_types. Content data (JSON): ships, weapons, modules, effects.
     ContentRegistry parses JSON into typed Resources at startup. Mods still work.
  C. No change — JSON stays everywhere.
Recommendation: B because it eliminates boilerplate for config while preserving
the modding story for player-facing content, which is the actual motivation for JSON.
```

### If Option A or B is confirmed — implementation steps

**6a. Create Resource class files**

For each data type, create a GDScript Resource class:

`core/resources/ShipDefinition.gd`:
```gdscript
extends Resource
class_name ShipDefinition

@export var class_id: String = ""
@export var class_type: String = ""   # "fighter", "corvette" etc.
@export var base_stats: Dictionary = {}
@export var variants: Dictionary = {}
@export var hardpoint_types: Dictionary = {}
@export var default_loadout: Dictionary = {}
@export var part_stats: Dictionary = {}
@export var effects: Dictionary = {}
@export var assets: Dictionary = {}
```

Similarly for:
- `WeaponDefinition.gd` — archetype, stats sub-resource, effects, assets
- `ModuleDefinition.gd`
- `EffectDefinition.gd` — type, pool_size, layers
- `AIProfile.gd` — detection_range, wander params, engage params
- `WorldConfig.gd` — chunk_size, load_radius, asteroid fields config, orchestrator config
- `FactionData.gd` — id, color_scheme, name_vocabulary

**6b. Update ContentRegistry to load `.tres`**

For Option A (full migration):
```gdscript
func _scan_directory(base_path: String, target: Dictionary, resource_class: String) -> void:
    # scan for .tres files instead of .json
    # ResourceLoader.load(path) returns the typed Resource
    # target[folder] = resource_instance
```

For Option B (hybrid — JSON → Resource at load time):
```gdscript
func _load_ship_json(path: String) -> ShipDefinition:
    var data := _parse_json(path)
    var res := ShipDefinition.new()
    res.class_id = data.get("class", "")
    # ... populate all fields
    return res
```

**6c. Update all callers to use typed resource access**

Replace all `class_data.get("base_stats", {})` with `class_data.base_stats`.
Replace all `stats.get("fire_rate", 1.0)` patterns with typed property access.

**6d. Duplicate each existing JSON file as `.tres` (Option A only)**

Use `ResourceSaver.save(resource, "res://content/ships/axum-fighter-1/ship.tres")`.
Can be done with an editor tool script or by hand for the small number of existing files.
After migration, delete the `.json` files.

**6e. Eliminate per-system JSON parsing**

`ChunkStreamer._load_config()` and `GameOrchestrator._load_config()` /
`_load_archetype_config()` each have their own `FileAccess` + `JSON.new()` + `parse()`
blocks. After this phase, they become:
```gdscript
var _config: WorldConfig = ResourceLoader.load("res://data/world_config.tres")
```

### Acceptance criteria (if approved)
- Zero `JSON.new()` calls in source files that are reading game data (graphify/build tools excluded)
- `ContentRegistry` returns typed Resource instances, not raw Dictionaries
- `ShipFactory`, `WeaponComponent`, `AIController` access data via typed properties
- All existing content loads correctly; no missing stats

### Spec updates needed
- `docs/spec/core_spec.md` §5 Tech Stack: update "Data / modding" row
- `docs/spec/core_spec.md` §11 Content Architecture: update to reference .tres
- `docs/SYSTEMS.md` JSON ownership column: update affected rows
- `docs/decisions_log.md`: append with confirmed option

---

## Execution Order Summary

| Phase | Risk | Spec Change | Estimated Scope |
|-------|------|-------------|-----------------|
| 1 — Signal/type cleanup | Low | None | ~50 line edits across 10 files |
| 2 — ServiceLocator → Autoloads | Medium | Yes | ~45 files touched, project.godot |
| 3 — Scene instantiation | Low-Med | Yes | 5 new .tscn files, 3 .gd files |
| 4 — UI as scenes | Medium | Yes | 1 new .tscn, GameOrchestrator simplified |
| 5 — _process → _physics_process | Low | No | 2 files, rename only |
| 6 — JSON → .tres | High | Yes | Requires deviation approval first |

**Do not batch phases.** Complete, test, and commit each phase before moving to the next.
After each phase, run all test scenes in `/test/` to verify nothing regressed.

After completing all phases, run `graphify update .` and update `docs/agent_brief.md`
build status, then append to `docs/decisions_log.md`.
