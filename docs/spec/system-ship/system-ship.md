# Ship System
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

The Ship System defines what a ship is, how it is assembled from data, and how it enters the world. Ships are `RigidBody3D` nodes configured entirely at spawn time from Resource files — no ship-type-specific scene files. Every ship is the same `Ship.tscn` with different data applied to it.

Three layered distinctions drive this entire system:

- **Ship class** — the broad category (fighter, corvette, frigate). One content folder per class containing a `ShipDefinition` (`ship.tres`) and a `parts.glb`.
- **Ship variant** — a specific named configuration of parts within that class. Variants are discovered in the world, not selected from a menu. The combination of parts determines the variant's stats and name.
- **Ship loadout** — what weapons and modules are currently installed. This is the only layer the player actively customizes.

Parts are not equipment. They are what the ship *is*. A player cannot swap hull variants at a station any more than they can swap the frame of a car. To reproduce a variant, they must find one, reverse engineer it, and unlock a blueprint.

**Design Goals:**
- One `Ship.tscn` for every ship type — configuration at spawn time from data
- All ship data lives in `.tres` Resource files (typed fields; sub-data in Dictionaries) — no JSON parsers
- Adding a new ship class means adding a content folder — no code changes
- Parts carry stat deltas — no part is purely cosmetic; all contribute meaningfully
- Variants are discovered, not selected — discovery is a gameplay loop
- Ship names reflect both variant identity and faction culture
- Weapons and modules are the player-customizable layer; parts are fixed at spawn
- The player's active ship is tracked by `PlayerState` — camera, input, and UI hold no hardcoded ship reference

---

## 2. Architecture

```
ContentRegistry (autoload)
    └── Scans /content/ at startup
        └── Loads the ShipDefinition (ship.tres) of each ship class folder

ShipFactory.gd
    └── spawn_ship(class_id, variant_id, pos, faction, is_player, loadout_override)
            ├── Reads the ShipDefinition from ContentRegistry
            ├── Resolves final stats: base_stats + part deltas from part_stats
            ├── Instantiates Ship.tscn
            ├── Loads parts.glb, instances named part nodes into ShipVisual
            ├── Discovers hardpoint empties from assembled part tree
            ├── Attaches HardpointComponent and WeaponComponent per discovered hardpoint
            ├── Resolves display name from faction + variant
            ├── Applies shared color material (vertex color channels)
            └── Attaches AIController (AI) or adds to "player" group (player)

Ship.tscn (RigidBody3D)
    ├── Ship.gd                        ← physics, stats, unified input interface
    └── ShipVisual (Node3D)
            ├── [hull part MeshInstance3D]
            │       ├── HardpointEmpty_hull_slim_hp_fore_port_small
            │       └── HardpointEmpty_hull_slim_hp_fore_stbd_small
            ├── [engine part MeshInstance3D]
            └── [bridge part MeshInstance3D]
                    └── HardpointEmpty_bridge_armored_hp_turret_medium

PlayerState (autoload)
    └── Tracks active player ship; emits player_ship_changed on GameEventBus
```

### 3D Play Plane

Ships live on the **XZ plane (Y = 0)**. Enforced explicitly at every physics step.

- All positions: `Vector3` with `position.y = 0` at all times
- All velocities: `Vector3` with `linear_velocity.y = 0` at all times
- Rotation: **Y axis only (yaw)**. Jolt axis locks prevent pitch and roll.
- Ship forward direction: `-transform.basis.z`
- Mouse-to-world: ray intersected with the Y = 0 plane — `get_global_mouse_position()` does not exist in 3D

### Physics Execution Model

Ship.gd is a translator between input intent and Jolt force commands. Three layers, strictly separated:

1. **Input layer** — Player or AI writes `input_forward`, `input_strafe`, `input_aim_target`, and `input_fire` each frame. No physics knowledge required.
2. **Ship.gd** — Reads the input interface, computes thrust and torque demands (including assisted-steering torque and alignment drag), and applies forces to the `RigidBody3D`. Nothing else.
3. **Jolt** — Integrates forces against mass and inertia, applies axis locks and damping, produces the next velocity and position.

Ship.gd never writes directly to position or velocity to produce motion. The only direct position write is the Y = 0 backstop, which is defensive.

---

## 3. Resource Model

As built (B-23, rewritten 2026-11-28 R3): one Resource class per ship class,
`ShipDefinition` (`core/resources/ShipDefinition.gd`), saved as
`/content/ships/<class_id>/ship.tres`. Sub-data are typed Dictionaries / Arrays inside it,
not separate Resource classes.

| Field | Type | Content |
|---|---|---|
| `ship_class` | String | Class id = folder name (e.g. `axum-fighter-1`) |
| `display_name` | String | Class display name |
| `class_type` | String | Broad category for naming vocabulary — e.g. `"fighter"`, `"corvette"` |
| `description` | String | Flavor text for UI display |
| `base_stats` | Dictionary | Stat floor before part deltas: `hp`, `mass`, `max_speed`, `linear_drag`, `angular_drag`, `alignment_drag_base`, `thruster_force`, `torque_thrust_ratio`, `max_torque`, `power_capacity`, `power_regen`, `shield_max`, `shield_regen_rate`, `shield_regen_delay`, `shield_regen_power_draw` |
| `variants` | Dictionary | variant id → `{display_name, faction_display_names: {faction: name}, rarity, parts: {slot: part node name}}` |
| `part_stats` | Dictionary | part node name → additive stat deltas (same keys as `base_stats`) |
| `hardpoint_types` | Dictionary | hardpoint id → `fixed` / `gimbal` / `partial_turret` / `full_turret` (default `fixed`) |
| `module_slots` | Array | `{id, type, size}` per slot (modules are planned: Station / Loadout) |
| `default_loadout` | Dictionary | `weapons: {hardpoint id: weapon_id}`, `fire_groups: {hardpoint id: [group, …]}` (1-based in data), `modules: {slot id: module id}` |
| `color_scheme` | Dictionary | Optional class colours |
| `default_stance` | int (enum) | Default fleet stance: `0 = HOLD_FIRE`, `1 = DEFENSIVE` (default), `2 = AGGRESSIVE`. Read by `StanceController` (`system-fleet_command.md` §3, R1b) |
| `assets` | Dictionary | `parts` (the `parts.glb` file), `icon` |
| `effects` | Dictionary | Effect slots: `explosion` (id or `{id, scale}`), `shield_hit` (`system-vfx/system-effects.md §4`) |

Modules: `ModuleDefinition` (`/content/modules/<id>/module.tres`: `display_name`, `type`, `size`,
`stats`, `assets`). Factions: `FactionData` (below).

---

### Faction colour scheme

Part and weapon meshes carry **vertex colour codes** (user decision 2026-11-29). Each channel is
read as on (> 0.5) or off, and the code selects a material slot in
`assets/shaders/ship_colorize.gdshader`. Codes do not blend; paint them per face (face-corner
colours) so each face has one code.

| Code | Slot | Controlled by |
|---|---|---|
| R | primary | faction colour + `primary_surface` |
| G | secondary | faction colour + `secondary_surface` |
| R+G | glow | faction `glow_color` + `glow_strength` |
| B | engine | faction `engine_color`; strength fixed in `GameplayBalance.engine_glow_strength` (factions cannot change it) |
| other (R+B, G+B, R+G+B, black) | primary (reserved for later slots) | — |

Alpha is unused (reserved). A `ShipSurface` (`core/resources/ShipSurface.gd`) holds the
non-glow surface look of one slot: `roughness`, `metallic`, `clearcoat`,
`clearcoat_roughness`, `rim`, `rim_tint` (Godot spatial shader built-ins).

`ShipFactory` builds one `ShaderMaterial` per (class, faction) and caches it; every ship of
that pair shares it. `ShipDefinition.color_scheme` (keys `primary`, `secondary`) overrides
the faction colours for a class.

**Detail normal map (prototype, 2026-11-29).** Optional `assets.detail_normal`: a tangent-space
normal map baked in Blender from rule-placed detail (rivets along the primary/secondary paint
border, vents on side faces) onto the part meshes, in the meshes' UV map. The ship shader applies
it as `NORMAL_MAP`; a class without one shades flat.

**Engine points.** Each connected island of B faces on a part is one engine point:
position = area-weighted centre of the island, exhaust direction = area-weighted average
face normal. `ShipFactory` adds a `Marker3D` named `EngineEmpty_<category>_<n>` under the
part (`-Z` = exhaust direction), computed once per mesh and cached. Plumes and streamers
attach to these markers. Paint each nozzle as its own B island, with its faces pointing aft;
nozzles that touch merge into one point.

### FactionData

`FactionData` (`core/resources/FactionData.gd`), one per faction in `/data/factions/<id>.tres`
(`axum`, `independent`, `militia`, `pirate`): `id`, `name`, `color_scheme` (`primary`,
`secondary` hex colours), `primary_surface` and `secondary_surface` (`ShipSurface`),
`glow_color`, `glow_strength`, `engine_color`, `culture`, `name_vocabulary` for procedural
ship naming.

Faction `independent` (`data/factions/independent.tres`, 2026-11-26 Q0) is the neutral faction:
the player, the starting escorts (`world_config.orchestrator.player_faction`) and the start
station belong to it. It replaces the unused `player_default`. Faction sets colour and names
only; hostility is the `enemies` group, not the faction (system-locations.md §4.4). A ship class
is never a faction (a hull maker such as Axum builds ships for every faction).

---

## 4. Content Directory Structure

```
/content/
    /ships/
        /axum-fighter-1/
            ship.tres               ← ShipDefinition
            parts.glb               ← all part meshes for this class
            model.glb               ← (extra model asset)
        /corvette_patrol/           ← test-only class (R1b B-28): ship.tres only, no parts.glb
            ship.tres
    /weapons/<id>/weapon.tres       ← WeaponDefinition (Weapons spec)
    /modules/
        /engine_standard/module.tres    ← ModuleDefinition
        /shield_standard/module.tres

/data/
    /factions/
        axum.tres, independent.tres, militia.tres, pirate.tres   ← FactionData
    /damage_types/<id>.tres
    world_config.tres
```

**Rule:** Something the player can see, equip, or interact with → `/content/`. System configuration tables → `/data/`.

**Adding a new ship class requires only a new folder with a `ship.tres` and a `parts.glb`. No code changes.**

---

## 5. Parts GLB Structure

Each ship class has one parts file (`parts.blend` or `parts.glb`) containing all part variant meshes as separate named objects. This is the single Blender source for that class.

```
# corvette_patrol/parts.glb contains:
corvette_hull_standard
corvette_hull_heavy
corvette_engine_dual
corvette_engine_overdriven
corvette_bridge_open
corvette_bridge_armored
```

Each class owns its namespace entirely. Part node names across different class GLBs never interact.

The parts file may be the Blender source itself (`parts.blend`, imported by Godot through
Blender's glTF exporter) or an exported `parts.glb`; `assets.parts` names the file. A
`.blend` needs Blender on every machine that imports the project. Godot imports hidden
objects only with the import option **Nodes → Visible = All** (the default).

### Collision Meshes

Each part has one top-level collision object named `<part>-hitbox-convcolonly`
(convex; the ship is a dynamic Jolt body, so no concave `-colonly` shapes). Godot strips
the suffix on import and names the body `<part>-hitbox`; the `-hitbox` tag keeps that name
apart from the part mesh (a bare `<part>-colonly` collides with the mesh name and Godot
renames the body, so the factory cannot find it). `ShipFactory` copies the
`CollisionShape3D` onto the ship and tags it with `part_category`. A part without a hitbox
keeps the placeholder box collider.

### Hardpoint Empties

Hardpoint positions and facing directions are baked into Blender as named empty
objects. They travel with the part when instanced into `ShipVisual`. The empty's
`Transform` defines both position and muzzle facing direction (`-Z` = forward).
No position or orientation data lives in Resources — the artist bakes this into
the empty.

**Hardpoints appear and disappear with the parts that contain them.** A part
configuration without wing hardpoints simply omits the empties — no enable/disable
logic exists.

`ShipFactory._parse_hardpoint_name()` parses the empty name; `_discover_hardpoints()` walks the
assembled part tree.

### Weapon Model Scene Structure

```
HardpointEmpty_hull_slim_hp_fore_port_small (Node3D)
    └── WeaponModel (MeshInstance3D)    ← from /content/weapons/<id>/model.glb
            └── Muzzle (Marker3D)       ← projectile spawn point
```

`WeaponComponent.gd` attaches to `WeaponModel`. `Muzzle`'s world transform provides the exact spawn position and direction.

---

## 6. Unified Input Interface

All ships — player and AI — are driven through the same four fields. The physics system reads only from these fields; it never checks which control mode is active.

| Field | Type | Description |
|---|---|---|
| `input_forward` | float | -1.0 to 1.0 |
| `input_strafe` | float | -1.0 to 1.0 |
| `input_aim_target` | Vector3 | World-space aim point (Y = 0) |
| `input_fire` | Array[bool] | One entry per fire group — true means the group is currently active |

In Pilot mode, player keyboard and mouse populate these fields. In Tactical mode or AI control, `AIPilot.gd` populates them. Ship.gd reads unconditionally.

### Weapon Fire Groups

Weapons are assigned to fire groups. The player fires groups, not individual hardpoints. Hardpoints have a many-to-many relationship with groups.

| Group | Index | Default Input |
|---|---|---|
| Primary | 0 | Left click |
| Secondary | 1 | Right click |
| Tertiary | 2 | TBD |

Group assignments live in `ShipDefinition.default_loadout.fire_groups` (1-based in data; `ShipFactory` stores them 0-based). Post-station-spec, the player reconfigures these at the loadout screen and they persist in save data.

---

## 7. Hardpoint Component Properties

`HardpointComponent.gd` attaches to each discovered hardpoint empty after part assembly. The system reads these as the live runtime state of the hardpoint.

**Identity and configuration** — set at spawn from the discovered node name and the class's `hardpoint_types` entries:

| Property | Type | Description |
|---|---|---|
| `hardpoint_id` | String | Parsed from node name |
| `hardpoint_type` | String | `"fixed"`, `"gimbal"`, `"partial_turret"`, or `"full_turret"` |
| `size` | String | `"small"`, `"medium"`, or `"large"` — parsed from node name |
| `fire_groups` | Array[int] | Which fire groups this hardpoint belongs to |

**Heat** — owned by HardpointComponent, not by WeaponComponent or Ship:

| Property | Type | Description |
|---|---|---|
| `heat_capacity` | float | Maximum heat before overheat lockout |
| `heat_current` | float | Current heat level |
| `passive_cooling` | float | Heat dissipated per second when not firing |
| `overheat_cooldown` | float | Lockout duration after reaching capacity |

**Damage state:**

| Property | Type | Description |
|---|---|---|
| `hull_hp` | float | Hardpoint's own HP |
| `damage_state` | String | `"nominal"`, `"damaged"`, `"critical"`, or `"destroyed"`. Always `"nominal"` for now: hardpoint damage is not built yet (todo, weapons spec §5, D-4) |

**Damage state thresholds:**

| State | HP% | Effect |
|---|---|---|
| Nominal | 100–60% | Full performance |
| Damaged | 59–25% | Reduced fire rate, increased heat generation |
| Critical | 24–1% | Fires unreliably — chance to misfire per shot |
| Destroyed | 0% | Non-functional until repaired |

---

## 8. Ship Naming

### Resolution Order

When a ship is spawned, its display name resolves in this priority order:

1. **Explicit faction name** — if the variant's `faction_names` array has an entry for the spawned faction, use it. This is the preferred path for any variant that matters.
2. **Faction vocabulary fallback** — if no explicit entry exists, select deterministically from `FactionData.name_vocabulary` using the variant's dominant part stat theme as the category key. The same variant-and-faction combination always produces the same name.
3. **Default display name** — if the faction has no vocabulary for this class type, use the variant's base `display_name`.

### Effect in the World

The same physical ship — same stats, same hardpoints — reads completely differently depending on who built it:

| Variant | Neutral | Militia | Pirate | Megacorp | Scavenger |
|---|---|---|---|---|---|
| `corvette_patrol_standard` | Wanderer | Vigil | The Opportunist | Patrol Unit | Close Enough |
| `corvette_patrol_heavy` | Ironside | Rampart | Broadside | Suppressor | Still Works |
| `corvette_patrol_raider` | Cutthroat | Pursuit | Bloodwake | Enforcer MK-II | Fast Enough |

### Vocabulary Fallback

When no explicit faction name exists, the system inspects the variant's part stat
deltas to determine its dominant theme (e.g., heavy hull, fast engine) and selects
deterministically from that faction's vocabulary pool. Same variant + faction always
produces the same name.

---

## 9. Ship Spawning Flow

`ShipFactory.gd` is the only system that instantiates ships. Other systems call its
`spawn_ship()` method with a class ID, variant ID, position, faction, and optional
loadout override. Parts are fixed by the variant; only weapons and modules can be
overridden at spawn.

The spawn flow resolves stats from the class Resource, assembles the part tree,
discovers hardpoints, mounts weapons, applies faction colors, and attaches AI or
player components. `ShipFactory.build_visual(class_id, variant_id, faction)` builds the same
visual without a body (warp stand-ins, Q4).

---

## 10. ContentRegistry

`ContentRegistry` is an autoload. It scans `/content/` at startup and indexes all ship, weapon, and module Resources by their folder name.

- Ship Resources are indexed by `ship_class` field value (which matches the folder name)
- Faction Resources are loaded from `/data/factions/` and indexed by `faction_id`
- `ContentRegistry` provides lookup by content ID for all registered types
- `ContentRegistry` does not instantiate anything — it stores Resource references only

---

## 11. PlayerState

`PlayerState` is an autoload. It tracks which ship the player currently controls.

- `set_active_ship(ship)` updates the tracked reference and emits `player_ship_changed` on `GameEventBus`
- No system holds a hardcoded ship reference — camera, input, and UI all listen to `player_ship_changed` and update accordingly

---

## 12. Signals

All cross-system signals route through `GameEventBus`.

| Signal | Payload | Description |
|---|---|---|
| `player_ship_changed` | ship node | Emitted when `PlayerState.set_active_ship()` is called — any change in which ship the player controls |
| `ship_destroyed` | ship node, position, faction | Emitted when a ship's hull HP reaches zero, before the node is freed |

Local signals (within the ship scene itself) between `Ship.gd` and its child components use Godot signals directly and do not route through the bus.

---

## 13. Ship Classes

| Class | Role | Mass Range | Turn Feel |
|---|---|---|---|
| Fighter | Single-pilot combat | Low | Snappy |
| Corvette | Light multi-role | Low–medium | Responsive |
| Frigate | Medium warship | Medium | Deliberate |
| Destroyer | Heavy combat | Medium–high | Sluggish |
| Cruiser | Large multi-role | High | Very sluggish |
| Battleship | Fleet centerpiece | Very high | Ponderous |
| Transport | Cargo | Medium | Deliberate |
| Industrial | Mining / support | Medium | Deliberate |
| Explorer | Long-range | Low–medium | Responsive |

---

## 14. Performance Instrumentation

| Metric | Name |
|---|---|
| Content registry startup scan | `ContentRegistry.load` |
| Ship assembly | `ShipFactory.assemble` |
| Thruster allocation | `Physics.thruster_allocation` |
| Active ships | `Ships.active_count` |

`ContentRegistry.load` wraps the full startup scan. `ShipFactory.assemble` wraps the full `spawn_ship` call. `Physics.thruster_allocation` wraps the thrust and alignment drag computation inside `Ship.gd`'s physics step. `Ships.active_count` is set each frame by the scene manager.

---

## 15. Files

```
/core/resources/
    ShipDefinition.gd, ModuleDefinition.gd, FactionData.gd
/core/services/
    ContentRegistry.gd, PlayerState.gd

/gameplay/entities/
    Ship.tscn               ← RigidBody3D — shared for all ship types
    Ship.gd
    ShipFactory.gd
    ShieldMesh.gd / .tscn
/gameplay/weapons/
    HardpointComponent.gd, WeaponComponent.gd

/content/ships/<class_id>/ship.tres (+ parts.glb)
/content/modules/<id>/module.tres
/data/factions/<id>.tres

/assets/shaders/
    ship_colorize.gdshader
```

---

## 16. Dependencies

- `PerformanceMonitor` registered before `ContentRegistry` loads
- `ContentRegistry` loaded before any `ShipFactory.spawn_ship()` call
- `PlayerState` available before camera or input initialization
- `GameEventBus` defines `player_ship_changed` and `ship_destroyed` before any ship spawns
- `WeaponComponent.gd` and `HardpointComponent.gd` from the Weapons spec
- `AIPilot.gd` and `AIBehavior.gd` from the AI specs — AIPilot executes goals on every ship; AIBehavior drives autonomous decision-making
- `parts.glb` for each ship class authored with hardpoint empty nodes named per convention
- Vertex colour codes painted on all part meshes (R primary, G secondary, R+G glow, B engine; §Faction colour scheme)

---

## 17. Assumptions

- All `base_stats` values are placeholders — tune after first playtest
- Every part referenced in any variant must have a `part_stats` entry; a warning is emitted for missing entries
- Dominant part category thresholds (for vocabulary fallback) are deferred — implement with conservative defaults and tune with content
- Rarity values (`"common"`, `"uncommon"`, `"rare"`) are defined but spawn weighting is deferred to the world population spec
- `max_angular_accel` derivation from thruster force and mass is deferred to implementation — validate that Fighter feels snappy and Destroyer feels sluggish
- Quality-tier color variation (battle-worn ships, elite ships) deferred to a content pass
- Full module stat processing deferred to the Station & Loadout spec
- Reverse engineering mechanic (cost, time, required station) deferred to the Station spec
- Blueprint construction at shipyard deferred to Phase 3
- No validation that default loadout weapon IDs exist in `ContentRegistry` at this phase — add post-loadout-spec

---

## 18. Success Criteria

- [ ] `ContentRegistry` loads all ship class, faction, weapon, and module Resources at startup with no JSON parsing
- [ ] Adding a new ship class requires only a new content folder with a `.tres` and `parts.glb` — no code changes
- [ ] Adding a new variant requires only a new `variants` entry in the class `ship.tres` and `part_stats` for any new parts — no code changes
- [ ] `spawn_ship("corvette_patrol", "corvette_patrol_heavy", pos, "pirate")` produces a ship named "Broadside" in < 5ms (`corvette_patrol` is test-only, no `parts.glb`: naming and stats only)
- [ ] The variant's `parts` Dictionary category keys are never read by assembly code — only values (part node names) matter
- [ ] A variant using `wing_none` has no wing hardpoints in the assembled tree
- [ ] A variant using `hull_wide` has its extra mid hardpoint; `hull_slim` does not
- [ ] Hardpoints absent from the default loadout's weapon assignments are present in the scene tree but have no weapon — no error
- [ ] `position.y` and `linear_velocity.y` are both 0 after every physics update — enforced, not assumed
- [ ] Ship rotation uses Y axis only — `rotation.x` and `rotation.z` remain 0 always
- [ ] Mouse aim resolves via ray-plane intersection — `get_global_mouse_position()` is never called
- [ ] The same variant always produces the same display name for the same faction (deterministic)
- [ ] Different factions produce different names for the same variant
- [ ] A faction with no vocabulary for a class falls back to the variant's `display_name`
- [ ] All assembled parts and weapon models share one material instance — one color change recolors the entire ship
- [ ] Fire groups route correctly — activating group 0 fires all hardpoints assigned to it
- [ ] `PlayerState.active_ship` correctly tracks the player ship; `player_ship_changed` fires on every change
- [ ] Fighter and Destroyer feel meaningfully different — angular inertia difference is palpable
- [ ] All ship stats flow from Resource files — no tunable values hardcoded in GDScript
- [ ] 20 simultaneously assembled ships run within frame budget at 60fps
- [ ] `ShipFactory.assemble`, `ContentRegistry.load`, and `Physics.thruster_allocation` are visible in the performance overlay
- [ ] All ship stat, variant, part, hardpoint, module, and faction data is editable in the Godot Inspector without opening a script
