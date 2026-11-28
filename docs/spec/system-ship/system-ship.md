# Ship System
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

The Ship System defines what a ship is, how it is assembled from data, and how it enters the world. Ships are `RigidBody3D` nodes configured entirely at spawn time from Resource files — no ship-type-specific scene files. Every ship is the same `Ship.tscn` with different data applied to it.

Three layered distinctions drive this entire system:

- **Ship class** — the broad category (fighter, corvette, frigate). One content folder per class containing a `ShipClassResource` and a `parts.glb`.
- **Ship variant** — a specific named configuration of parts within that class. Variants are discovered in the world, not selected from a menu. The combination of parts determines the variant's stats and name.
- **Ship loadout** — what weapons and modules are currently installed. This is the only layer the player actively customizes.

Parts are not equipment. They are what the ship *is*. A player cannot swap hull variants at a station any more than they can swap the frame of a car. To reproduce a variant, they must find one, reverse engineer it, and unlock a blueprint.

**Design Goals:**
- One `Ship.tscn` for every ship type — configuration at spawn time from data
- All ship data lives in `.tres` Resource files — no JSON parsers, no string-key typos, full Inspector editability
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
        └── Loads ShipClassResource for each ship class folder

ShipFactory.gd
    └── spawn_ship(class_id, variant_id, pos, faction, is_player, loadout_override)
            ├── Reads ShipClassResource from ContentRegistry
            ├── Resolves final stats: base_stats + part deltas from PartStatsResources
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

Ship data uses a hierarchy of `.tres` Resource subclasses, all inspector-editable and
hot-reloadable. Scripts live in `/core/resources/ships/`.

**Core data Resources:**
- `ShipStatsResource` — stat floor before part deltas (hp, mass, thrust, shields, power)
- `PartStatsResource` — per-part delta values (all additive; zero = no contribution)
- `HardpointTypeResource` — hardpoint behavior type and fire arc constraints
- `ModuleSlotResource` — non-weapon system slot definitions (deferred to Station phase)

**Configuration Resources:**
- `WeaponAssignmentResource` — maps hardpoint → weapon + fire groups
- `ModuleAssignmentResource` — maps slot → module
- `DefaultLoadoutResource` — spawn-time weapon/module configuration

**Identity Resources:**
- `FactionNameResource` — per-faction display name for a variant
- `ShipVariantResource` — one named, discoverable configuration (parts list, rarity, names)
- `ShipClassResource` — top-level class Resource tying everything together

Full field schemas, defaults, and editor grouping live in `phase-ship_resource_schemas.md`
(tier 3 — not yet written).
| `class_type` | String | Broad category used for naming vocabulary lookup — e.g. `"corvette"` |
| `description` | String | Flavor text for UI display |
| `base_stats` | ShipStatsResource | Stat floor — the foundation before part deltas |
| `part_stats` | Array[PartStatsResource] | One entry per part node name that appears in any variant |
| `hardpoint_types` | Array[HardpointTypeResource] | Type declarations for all hardpoints in this class |
| `module_slots` | Array[ModuleSlotResource] | All module slot definitions for this class |
| `default_loadout` | DefaultLoadoutResource | Weapon and module assignments applied at spawn |
| `variants` | Array[ShipVariantResource] | All discoverable configurations of this class |
| `parts_mesh` | PackedScene | The `parts.glb` packed scene for this class |
| `icon` | Texture2D | Icon for UI display |
| `default_stance` | int | Default fleet stance: `0 = HOLD_FIRE`, `1 = DEFENSIVE`, `2 = AGGRESSIVE`. Default `DEFENSIVE`. As built (R1b): `ShipDefinition.default_stance`, read by `StanceController` (`system-fleet_command.md` §3). |
| `explosion_effect` | String | Content ID of the layered explosion effect used when this ship is destroyed. Null = use default. |
| `shield_hit_effect` | String | Content ID of the shield ripple effect. Null = no shield VFX. |

---

### FactionColorSchemeResource

Holds the four vertex color channels used to colorize ships of a faction via the
`ship_colorize.gdshader`. Full channel mapping lives in `phase-ship_visual_customization.md`
(tier 3 — not yet written).

### FactionResource

One per faction. Lives in `/data/factions/`. Defines faction ID, display name,
color scheme, and name vocabulary for procedural ship naming.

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
        /fighter_light/
            fighter_light.tres      ← ShipClassResource
            parts.glb               ← all part meshes for this class
            icon.png
        /corvette_patrol/           ← test-only class (R1b B-28): ship.tres only, no parts.glb
            corvette_patrol.tres
            parts.glb
            icon.png
        /frigate_heavy/
            frigate_heavy.tres
            parts.glb
            icon.png
    /weapons/
        /autocannon_light/
            autocannon_light.tres   ← WeaponResource (Weapons spec)
            model.glb
            icon.png
    /modules/
        /shield_standard/
            shield_standard.tres    ← ModuleResource (Loadout spec)
            icon.png

/data/
    /factions/
        militia.tres                ← FactionResource
        pirate.tres
        megacorp.tres
        scavenger.tres
    damage_types.tres
    world_config.tres
```

**Rule:** Something the player can see, equip, or interact with → `/content/`. System configuration tables → `/data/`.

**Adding a new ship class requires only a new folder with a `.tres` and a `parts.glb`. No code changes.**

---

## 5. Parts GLB Structure

Each ship class has one `parts.glb` containing all part variant meshes as separate named objects. This is the single Blender source for that class.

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

### Hardpoint Empties

Hardpoint positions and facing directions are baked into Blender as named empty
objects. They travel with the part when instanced into `ShipVisual`. The empty's
`Transform` defines both position and muzzle facing direction (`-Z` = forward).
No position or orientation data lives in Resources — the artist bakes this into
the empty.

**Hardpoints appear and disappear with the parts that contain them.** A part
configuration without wing hardpoints simply omits the empties — no enable/disable
logic exists.

Full naming convention, parsing rules, and assembly steps live in
`phase-ship_part_assembly.md` (tier 3 — not yet written).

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

Group assignments live in `WeaponAssignmentResource.fire_groups` inside `DefaultLoadoutResource`. Post-station-spec, the player reconfigures these at the loadout screen and they persist in save data.

---

## 7. Hardpoint Component Properties

`HardpointComponent.gd` attaches to each discovered hardpoint empty after part assembly. The system reads these as the live runtime state of the hardpoint.

**Identity and configuration** — set at spawn from the discovered node name and the class's `HardpointTypeResource` entries:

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
2. **Faction vocabulary fallback** — if no explicit entry exists, select deterministically from `FactionResource.name_vocabulary` using the variant's dominant part stat theme as the category key. The same variant-and-faction combination always produces the same name.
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
produces the same name. Full algorithm and categorization thresholds live in
`phase-ship_spawn_pipeline.md` (tier 3 — not yet written).

---

## 9. Ship Spawning Flow

`ShipFactory.gd` is the only system that instantiates ships. Other systems call its
`spawn_ship()` method with a class ID, variant ID, position, faction, and optional
loadout override. Parts are fixed by the variant; only weapons and modules can be
overridden at spawn.

The spawn flow resolves stats from the class Resource, assembles the part tree,
discovers hardpoints, mounts weapons, applies faction colors, and attaches AI or
player components. Full step-by-step assembly logic lives in
`phase-ship_spawn_pipeline.md` (tier 3 — not yet written).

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
/core/
    /resources/
        /ships/
            ShipClassResource.gd
            ShipStatsResource.gd
            PartStatsResource.gd
            HardpointTypeResource.gd
            ModuleSlotResource.gd
            WeaponAssignmentResource.gd
            ModuleAssignmentResource.gd
            DefaultLoadoutResource.gd
            ShipVariantResource.gd
            FactionNameResource.gd
        /factions/
            FactionResource.gd
            FactionColorSchemeResource.gd
    /services/
        ContentRegistry.gd
        PlayerState.gd

/gameplay/
    /entities/
        Ship.tscn               ← RigidBody3D — shared for all ship types
        Ship.gd
        ShipFactory.gd
    /weapons/
        HardpointComponent.gd
        WeaponComponent.gd

/content/
    /ships/
        /corvette_patrol/
            corvette_patrol.tres
            parts.glb
            icon.png
    /weapons/
    /modules/

/data/
    /factions/
        militia.tres
        pirate.tres
        megacorp.tres
        scavenger.tres
    damage_types.tres
    world_config.tres

/assets/
    /shaders/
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
- Vertex colors painted on all part meshes per the four-channel convention (R=hull, G=accent, B=glow, A=window)

---

## 17. Assumptions

- All `ShipStatsResource.base_stats` values are placeholders — tune after first playtest
- Every part referenced in any variant must have a `PartStatsResource` entry; a warning is emitted for missing entries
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
- [ ] Adding a new variant requires only a new `ShipVariantResource` in the class `.tres` and `PartStatsResources` for any new parts — no code changes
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
