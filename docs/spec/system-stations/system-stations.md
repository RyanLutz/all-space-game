# Stations System
*Tier 2 — System Spec. Status: written 2026-12-02. Not built. Source: user design session
2026-12-02 (see `docs/decisions_log.md`). Research: station modules in other games (X4, Space
Engineers, Elite Dangerous, Starbase) — report published 2026-12-02.*

Replaces: the `StationPlacement` stub (`gameplay/world/Station.gd`, a visual box with no collision).

Related: `system-locations/system-locations.md` (spawn tables, entity budget),
`system-physics/system-physics_and_movement.md §2.1` (physics-only rule),
`system-weapons/phase-damage_resolution.md` (damage), `system-netcode/system-netcode.md`
(replication), `system-game_event_bus/system-game_event_bus.md` (signals).

---

## 1. Overview

A station is a fixed structure made of **station modules**. Modules sit on a grid and join at
**sockets**. A station can be authored, generated, or built by players. All three sources use
the same layout operation (§5), so one set of rules covers all of them.

A station can grow and shrink. Growth and shrinking follow the wealth of its star system (§9).
A station has one **core**. When the core is destroyed, the station becomes a **derelict**: its
modules drift apart as persistent wreckage that players can salvage or repair (§8).

### Design goals

- One layout operation serves the player builder, the AI, the generator and the authoring tool.
- Adding a station module or a station needs only a new `.tres` file and a Blender export. No code change.
- A station is cheap in physics: one static body, one collision shape per module.
- Wrecks stay in the world, but they must never cost more than the instance budget allows.
- Every station motion rule obeys the physics-only rule (§11).

### Out of scope (other specs, not written yet)

Economy and resources, docking and undocking states, construction bot ships, builder UI,
interiors, world save and load. Each is named where this spec touches it (§14).

---

## 2. Vocabulary

| Term | Meaning |
|---|---|
| Station module | One piece of a station. It has a size in grid cells, sockets, hull points and a role. Not the same as a ship `ModuleDefinition` (`content/modules/`, engine / shield / powerplant). |
| Grid unit | The edge length of one grid cell. Default 50 m (`StationConfig.grid_unit`). |
| Cell | One grid square, `Vector3i(x, 0, z)`. All cells lie on the play plane. |
| Socket | A join point on one face of one cell of a module. |
| Link | A pair of sockets that touch. A link joins two modules. |
| Layout | The list of modules in a station: module id, cell, rotation, stage. |
| Core | The one module that makes the station exist. It has a capacity. |
| Capacity | A whole number on the core. It is the total load the station can carry. A bigger core has more. |
| Load | A whole number on every other module. It is the part of the capacity that the module uses. |
| Derelict | A station with no working core. Its modules are wreckage. |
| Cluster | A group of wrecked modules that stay joined. One rigid body. |
| Stage | A number on each module. The game shows the modules up to the current stage. |
| Berth | A place in a dock module where a ship holds. Has an approach path. |

---

## 3. Decisions (user, 2026-12-02)

| # | Decision |
|---|---|
| 1 | Stations are modular. Modules follow a grid. A module can have any size, but the size is a whole number of grid cells. |
| 2 | All sockets have the same size. There is no socket size or socket type field in v1. |
| 3 | Modules join like Lego bricks. One matching pair of sockets is enough. |
| 4 | Factions have their own station modules, as they have their own ships. |
| 5 | Stations are authored, generated and player built. The player builder is also the authoring tool. The builder is built first. |
| 6 | Stations grow and shrink with system wealth. The AI does this without the player. |
| 7 | A station is fixed in space. Parts of it can move for looks only (spinning ring, drum). |
| 8 | No interiors for now. |
| 9 | A module can be damaged. A damaged module does not work until repaired. A module is never destroyed alone. |
| 10 | When the core is destroyed, the whole station is destroyed. Every module becomes destroyed or damaged and drifts away. The wreckage stays in the world. |
| 11 | Drag stops the wreckage. Some modules stay joined in clusters. A wreck can be salvaged for resources, or repaired and brought back together. |
| 12 | Construction has two methods: build in place, or build nearby, tow with thrust and weld. |
| 13 | The only change to the physics-only rule is the final snap of a welded part into its socket pose (§11). |
| 14 | Shipyards need capital-ship docks and support modules. A dock module can be very large. |
| 15 | The grid unit is 50 m. A 50 m cell can still carry a (large) turret. |
| 16 | The core has a capacity (name chosen 2026-12-02). Each module has a load. The loads of all placed modules must stay within the capacity. There are several core sizes. This limits the size of a station. |
| 18 | A station has a **role** (outpost, mining, manufacturing, shipyard, trade hub, garrison, ...). The role decides which modules the generator picks. What a docked ship can do at a station comes from the **functions** of the working modules (user, 2026-12-02). |
| 19 | A **landing dock** (a ship holds there and uses services) and a **construction dock** (a ship is built there) are different berth kinds. |
| 20 | A docked ship disappears from the world until it undocks (user, 2026-12-02). Escorts follow their leader into a dock in a procession. Any dock that is big enough will do; the smallest dock that fits is preferred. |
| 21 | A site (location) can hold several stations (user, 2026-12-02). |
| 17 | Station energy (power, solar distance to the star, brownouts) is **not** part of this spec yet. It was considered and postponed (user, 2026-12-02). |

---

## 4. Grid and sockets

### 4.1 Grid

- The station has its own frame: a fixed transform (position and yaw) inside the location.
- All layout math uses integers: `Vector3i` cells (y is always 0) and a rotation of 0–3
  (quarter turns about Y). No `Vector2i` (core rule: no 2D types for grid values).
- World position of a cell corner = `station_transform * (cell * grid_unit)`.
- Module height is a visual size only (`size_cells.y`). The play plane stays at Y = 0.

### 4.2 Footprint

A module occupies `cells`: a list of `Vector3i`, relative to the module origin. If the list is
empty, the footprint is the full rectangle `size_cells.x × size_cells.z`. A list is needed for
curved modules (a ring segment must not block the hub it surrounds).

Two modules must not occupy the same cell.

### 4.3 Sockets

A socket has two fields:

| Field | Type | Meaning |
|---|---|---|
| `cell` | `Vector3i` | A cell inside the module footprint |
| `face` | enum `PX`, `NX`, `PZ`, `NZ` | Which side of that cell has the join point |

Two sockets form a link when one socket is on cell `c`, face `f`, and the other is on cell
`c + f`, face `−f`, in world cells after rotation. A module needs one link to join the layout.
Every other pair of sockets that touch also becomes a link. This gives extra strength to the
wreck clusters in §8. Sockets that have no partner stay **open**.

Sockets exist only where the artist placed them. A large face does not need a socket on
every cell.

### 4.4 Rotation

Rotation turns the footprint, the socket cells and the socket faces by quarter turns about
the module origin. One quarter turn sends `px` to `pz`, `pz` to `nx`, `nx` to `nz`, `nz` to `px`
(plan view, z down). In Godot this is a yaw of **−90°** per turn: visuals use
`rotation.y = -turns × π/2`. Raw cell rotation of a unit cell (x, z): turn 1 `(−z−1, x)`, turn 2
`(−x−1, −z−1)`, turn 3 `(z, −x−1)`. Any integer is accepted and reduced modulo 4. The module origin is the **minimum corner** of the footprint (smallest x,
smallest z). After rotation the layout stores the new min corner as `cell`.

---

## 5. Layout operations

All changes to a layout go through `StationLayout`. It is a pure class with no scene
dependency, so it runs headless and in tests.

| Function | Result |
|---|---|
| `can_place(layout, module_def, cell, rotation)` | `ok` or a reason code |
| `place(layout, module_def, cell, rotation, stage)` | Adds a module. Calls `can_place` first. |
| `remove(layout, index)` | Removes a module. Fails if the rest would not stay connected to the core. |
| `links(layout)` | All links. |
| `open_sockets(layout)` | All sockets that have no partner, with their world cell and face. |
| `connected_to_core(layout)` | The set of modules reachable from the core through links. |

### 5.1 `can_place` rules

`can_place` returns `ok` or the first reason that fails. The order is binding. Cheap checks
come first.

| # | Reason | Rule |
|---|---|---|
| 1 | `bad_cell` | The cell has y = 0. |
| 2 | `first_must_be_core` | The first module of a layout has role `core`. |
| 3 | `core_exists` | A layout has exactly one core. |
| 4 | `wrong_faction` | The module faction is the layout faction, or empty (shared). The first module sets the layout faction if it is empty. |
| 5 | `too_many_modules` | The layout stays under `StationConfig.max_modules` (a performance limit). |
| 6 | `over_capacity` | The loads of the placed modules plus the load of the new module stay within the core's capacity. |
| 7 | `too_far` | Every new cell lies within `max_extent_cells` of the core's footprint box, on all four sides. |
| 8 | `overlap` | No new cell is already occupied. |
| 9 | `berth_blocked` | No new cell lies in the reserved lane of a placed berth, and no lane of the new module covers an occupied cell. Checked in both directions. |
| 10 | `no_link` | At least one socket of the new module forms a link with an existing module (not checked for the first module). |

A berth lane (§10) is `approach_cells` long and `approach_width_cells` wide.

The first module of a new layout must have role `core`. A layout has exactly one core.

### 5.2 Who calls it

| Caller | Where | How |
|---|---|---|
| Player builder | Server | `request_station_place_module` → `RequestRouter` (ownership check) → `place` |
| AI growth | Server | Direct call from the growth tick (§9) |
| Generator | Server, at location activation | Direct calls in a seeded loop (§6.3) |
| Authoring tool | Editor and builder | Same builder, then Save writes `station.tres` (§6.1) |

### 5.3 Core and capacity

The core limits the size of a station. The limit is a number, not a distance.

- Every layout has one core (role `core`). The core has a **capacity** (`StationModuleDefinition.capacity`).
- Every other module has a **load** (`StationModuleDefinition.load_cost`). A core has load 0.
- `used_capacity()` is the sum of the loads of all placed modules. `capacity()` is the capacity of the core.
- A module can be placed only when `used_capacity() + load_cost <= capacity()` (reason `over_capacity`, §5.1).
- Removing a module frees its load. A damaged module keeps its load, because it is still part of the station.
- The load is a whole number set by hand for each module. It is not computed from the footprint. A cheap spine costs little. A dock costs a lot.
- There are several core sizes. Each is a normal module with role `core` and its own capacity, footprint and sockets. Planned sizes:

| Core | Status | Capacity |
|---|---|---|
| Outpost core | Not modelled | To be set (small) |
| Station core (`independent_core_hub`, 3 × 3) | Built | 60 |
| Citadel core | Not modelled | To be set (large) |

- The capacity values are first values. They are tuned in play. A bigger station needs a bigger core.
- `StationConfig.max_modules` stays as a performance limit. The capacity is the design limit and is normally reached first.
- The AI growth rules (§9) and the builder UI use the same two numbers: they show and respect `used_capacity()` and `capacity()`.
- A derelict (§8) has no capacity. The numbers are not used on wreckage.
- Out of scope for now: swapping a core for a bigger one, and station energy (power output, distance to the star, brownouts). Both are listed in §14.

---

## 6. Data

All data follows the project rule: `.tres` Resources with typed `@export` properties.

### 6.1 `StationModuleDefinition` — `content/station_modules/<id>/station_module.tres`

The file name is `station_module.tres` and not `module.tres`. `ContentRegistry` already uses
`module.tres` for ship modules.

| Field | Type | Meaning |
|---|---|---|
| `id` | `StringName` | Unique. Folder name. |
| `display_name` | `String` | |
| `faction` | `StringName` | Faction id (`data/factions/`). Empty = shared by all factions. |
| `functions` | `Array[StringName]` | What the module does for a docked or nearby ship: `landing`, `construction`, `ore_processing`, `manufacturing`, `storage`, `market`, `repair`, `refuel`, `survey`, `habitat`, `power`, `defense`, `command`. A station offers the union of the functions of its working modules (a damaged module offers none). The list can grow. |
| `role` | enum | `core`, `structure`, `dock`, `hangar`, `yard`, `habitat`, `industry`, `power`, `defense` |
| `size_cells` | `Vector3i` | Bounding size in cells. y = visual height. |
| `cells` | `Array[Vector3i]` | Footprint. Empty = full rectangle. |
| `sockets` | `Array[StationSocket]` | `cell` + `face` (§4.3) |
| `hull_hp` | `float` | Hit points of the module |
| `capacity` | `int` | Core only (role `core`): the total load the station can carry. Zero on all other modules. |
| `load_cost` | `int` | The load this module uses. Zero on a core. (Not named `load`: that is a GDScript function.) |
| `repair_cost`, `build_cost`, `salvage_yield` | `Dictionary` | Resource id → amount. The resource list belongs to the economy spec. |
| `build_time` | `float` | Seconds of construction work |
| `berths` | `Array[BerthDefinition]` | Dock modules only (§10) |
| `spin` | `Array[Dictionary]` | Visual spin entries: `node` (name of a node in the model), `axis` (`Vector3`, in the node's own space), `rate_deg_sec` (§12) |
| `wreck_destroyed_chance` | `float` | Chance (0–1) that this module becomes destroyed (not damaged) in a derelict. Default from `StationConfig`. |
| `model` | path | The parts file of the set, `parts.blend` or `parts.glb` (one file for all modules of a faction set, like ship parts files) |
| `part` | `String` | Name of the module's top-level object in the parts file, for example `independent_core_hub` |

Model rules (same colour codes and part naming as ships, see `system-ship.md` and
`assets/blender/README.md`):

- **Units and axes.** One Blender unit is one metre. The footprint lies in Blender X from 0 to
  `W × grid_unit` and Blender Y from `−D × grid_unit` to 0. Blender +Y is Godot −Z, so a Blender
  −Y face is the Godot `PZ` face. Height is centred on the play plane (Z = 0).
- **Origin.** The module object sits at the Blender origin. Its geometry is placed in module
  space, so the module origin is the minimum corner of the footprint (smallest Godot x and z).
- **Sockets.** An empty named `SOCK_<part>_<face>_<n>` (`face` = `px nx pz nz` in Godot axes,
  `n` counts from 1). The empty sits at the **centre** of its cell on the play plane. The
  importer reads the cell from the position and the face from the **name**. It must not read
  the empty's rotation (a rotation did not import in Godot 4.2.2; test again in 4.7). The empty
  is a child of the module object. Its arrow display is only an aid for the artist.
- **Collision.** One or more convex objects named `<part>-hitbox<n>-convcolonly`. Godot strips
  the suffix on import. A part with an open bay has one hitbox per wall. Stations are static
  bodies, so convex pieces are enough and concave pieces could also be used later.
- **Hardpoints.** Empties named `HardpointEmpty_<part>_<location>_<size>`, as on ships. The
  empty's −Z axis in Godot is the muzzle direction.
- **Spin.** A child object of the module, named `<part>-spin`. Its origin is the spin pivot.
- **One file per faction.** All station modules of a faction live in ONE parts file (`content/station_modules/<faction>/parts.blend` and its `parts.glb`). Adding modules means adding objects to that file. A generator script that adds parts (`tools/blender/`) must refuse to overwrite a part that already exists.
- **Windows and lights** use the glow code (R+G).
- **Colours.** Vertex colour codes as on ships: primary `FF0000`, secondary `00FF00`, glow
  `FFFF00`. Engine blue is not used on stations.
- **Open from above.** A dock or bay that must show docked ships has no roof, because the
  camera looks down. A hangar (a closed space) may have a roof.
- **Edge rule.** A hull face on a socket side stops 4 m short of the cell face. A socket
  collar fills the last 4 m. This keeps faces from lying in the same plane when modules join.

### 6.1.1 First kit: Independent (2026-12-02)

File: `content/station_modules/independent/parts.blend` (and an exported `parts.glb`).
Look: curves joined with structural right angles. Utilitarian and sleek.

| Part (object name) | Cells (x × z) | Role | Sockets (cell, face) |
|---|---|---|---|
| `independent_core_hub` | 3 × 3 | core | (1,0) nz, (2,1) px, (1,2) pz, (0,1) nx |
| `independent_node_cross` | 1 × 1 | structure | (0,0) nz, px, pz, nx |
| `independent_spine_2` | 1 × 2 | structure | (0,0) nz, (0,1) pz |
| `independent_spine_4` | 1 × 4 | structure | (0,0) nz, (0,3) pz |
| `independent_end_cap` | 1 × 1 | structure | (0,0) pz |
| `independent_habitat_drum` | 3 × 4 | habitat (spins) | (1,0) nz, (1,3) pz |
| `independent_dock_arm` | 3 × 4 | dock (8 berths, open top) | (1,0) nz, (1,3) pz |
| `independent_hangar_bay` | 3 × 3 | hangar (mouth faces nz) | (1,2) pz, (0,1) nx, (2,1) px |
| `independent_dock_capital` | 10 × 5 | dock (capital bay, open top, mouth faces nz) | (1,4) (3,4) (6,4) (8,4) pz, (0,2) nx, (9,2) px |
| `independent_reactor` | 2 × 2 | power | (0,0) nz, (1,1) pz, (0,1) nx, (1,0) px |
| `independent_industry_block` | 2 × 3 | industry | (0,0) nz, (1,2) pz, (0,1) nx, (1,1) px |
| `independent_defense_mount` | 1 × 1 | defense (1 large hardpoint) | (0,0) pz |
| `independent_solar_array` | 5 × 1 | power | (2,0) pz |
| `independent_yard_gantry` | 4 × 4 | yard | (1,3) pz, (2,3) pz |

Loads (`load_cost`) of the first kit. They are first values to tune in play: end cap 1, cross node 2, spine 2 cells 2, spine 4 cells 3, solar array 3, defense mount 4, reactor 6, habitat drum 8, industry block 8, hangar bay 10, dock arm 12, yard gantry 20, capital dock 40. The core hub has capacity 60. Smaller and larger cores (outpost, citadel) need new Blender models and are on the todo.

Functions of the first kit (first values; roles in §13.7 use them). `structure` is a function too: the generator uses it to branch the layout.

| Module | `functions` |
|---|---|
| `independent_core_hub` | `command` |
| `independent_node_cross`, `independent_spine_2`, `independent_spine_4` | `structure` |
| `independent_end_cap` | none |
| `independent_habitat_drum` | `habitat` |
| `independent_dock_arm` | `landing` |
| `independent_hangar_bay` | `landing`, `storage` |
| `independent_dock_capital` | `landing`, `storage` |
| `independent_reactor`, `independent_solar_array` | `power` |
| `independent_industry_block` | `ore_processing`, `manufacturing`, `storage` (interim: one generic industry module until the specialised ones exist) |
| `independent_defense_mount` | `defense` |
| `independent_yard_gantry` | `construction` |

With the second wave (§6.1.2) the kit has `survey`, `market`, `refuel`, `repair` and a second `construction` module. A role that requires a function no module has reports it as **unmet** (§13.7) and the station is built without it.

The end cap has only a `pz` socket. It caps an open `nz` socket from the north. Capping the
other three directions needs rotation, which the layout supports (§4.4).

### 6.1.2 Second wave (2026-12-02)

Added to the same file for the roles (§13.7). Loads and capacities are first values. Windows and lights are painted with the glow code.

| Part | Cells | Role | Functions | Load / capacity | Notes |
|---|---|---|---|---|---|
| `independent_core_outpost` | 2 × 2 | core | `command` | capacity 24 | small core, 4 sockets |
| `independent_core_citadel` | 5 × 5 | core | `command` | capacity 160 | large core, 8 sockets |
| `independent_ore_processor` | 2 × 2 | industry | `ore_processing` | 6 | |
| `independent_refinery` | 3 × 4 | industry | `ore_processing` | 14 | |
| `independent_factory` | 3 × 3 | industry | `manufacturing` | 12 | |
| `independent_storage_depot` | 2 × 2 | industry | `storage` | 4 | |
| `independent_market_hub` | 3 × 3 | habitat | `market` | 10 | |
| `independent_survey_array` | 1 × 2 | structure | `survey` | 3 | spin node `independent_survey_array-spin`, axis (0,1,0), 6 deg/s |
| `independent_repair_bay` | 3 × 2 | yard | `repair` | 8 | open top, no berth yet |
| `independent_fuel_depot` | 2 × 2 | industry | `refuel` | 5 | |
| `independent_landing_pad` | 2 × 3 | dock | `landing` | 5 | one landing berth (nz, lane 2 wide, 2 long, `corvette`) |
| `independent_slipway` | 5 × 8 | yard | `construction` | 30 | one construction berth (nz, lane 4 wide, 4 long, `cruiser`) |

Sockets and berth points are in the `.tres` files. The ship size classes `corvette` and `cruiser` are placeholders (§10.2).

### 6.2 `StationDefinition` — `content/stations/<id>/station.tres`

| Field | Type | Meaning |
|---|---|---|
| `id`, `display_name` | | |
| `faction` | `StringName` | |
| `modules` | `Array[Dictionary]` | `{module_id, cell: Vector3i, rotation: int, stage: int}` |
| `stage_max` | `int` | Highest stage. A new station starts at its stage in the spawn entry. |

This file is the **starting layout**. It is not the live state. Entries are in place order:
each module joins one that is already placed.

### 6.3 Generated stations

A generator builds a `StationDefinition` in memory:

1. Seed an RNG from `galaxy_seed + location id` (same rule as location generation).
2. Place a core module of the faction.
3. Repeat until the target module count is reached or no open socket works: pick a module by
   role weights (`StationGenerationRules`), pick an open socket by the compactness rule,
   try `place`.

The generator must not draw from the RNG that location generation uses.
`test/LocationSeedCheck.tscn` must still pass.

### 6.4 `StationConfig` — `data/station_config.tres`

`grid_unit` (50), `max_modules`, `max_extent_cells`, `snap_tolerance_m`, `snap_tolerance_deg`,
`snap_tolerance_speed`, `default_station_id`, `builder_snap_cells`, `site_cluster_radius_m`, `site_gap_m`, `generation_try_limit`, `fallback_faction`,
`wreck_link_break_chance`, `wreck_destroyed_chance` (default), `wreck_scatter_speed`,
`wreck_linear_drag`, `wreck_angular_drag`, `wreck_sleep_speed`, `wreck_sleep_sec`,
`derelict_cluster_cap`. Values are tuned in play. They are not fixed by this spec.

### 6.5 Live state — `StationState`

Server only. One per station instance in a location.

| Field | Meaning |
|---|---|
| `layout` | Modules with their cell, rotation, stage |
| `module_hp[]`, `module_state[]` | `ok`, `damaged`, `destroyed` per module |
| `status` | `active` or `derelict` |
| `sites[]` | Construction sites (§7) |
| `clusters[]` | Wreck clusters with pose and velocity (derelict only) |

Removing a module shifts the index of every later module down by one. `module_hp[]`,
`module_state[]` and `sites[]` shift with it.

`ContentRegistry` gets two new categories: `station_modules` and `stations`.

---

## 7. Construction

A player (or the AI) **designates** a module: station, module id, cell, rotation. The server
runs `can_place`. If it passes, the server creates a **construction site**.

A site reserves its cells (no other site or module can use them) and reserves the cost in
resources. A site has a method.

| Method | What happens |
|---|---|
| `in_place` | Bots work at the cell. The scaffold shows progress. When the work is done, the module appears at its exact cell. This is **spawn placement**, so it needs no snap. |
| `tow` | Bots build the module at a build point near the station. The finished module is a rigid body. Bots tow it with thrust to the target pose. At the target pose the server welds it: it snaps the body to the exact pose and joins it to the station (§11). |

If a site is cancelled, cells and cost are freed. If the station becomes a derelict, all its
sites are cancelled.

Bot ship classes and bot behavior (an AI goal for towing) belong to a construction spec.
This spec only defines the site, the two methods and the weld rule.

The weld requires the body to be within `snap_tolerance_m` and `snap_tolerance_deg` of the
target pose, and slower than `snap_tolerance_speed`. Outside the tolerance, the weld does
not happen and the bots keep flying.

---

## 8. Damage, destruction and derelicts

### 8.1 Module damage

- Each module has `hull_hp`. Damage resolution reduces it (the pipeline is
  `phase-damage_resolution.md`; it must be extended to station modules; hardpoint damage is
  the open item D-4).
- At 0 hp the module becomes `damaged`. HP stays at 0. It does not work: its berths, its
  hardpoints and its role functions are off.
- Repair raises hp above 0 and returns the module to `ok`.
- A module is never destroyed alone.
- The core follows the same rule, with one exception: core hp 0 destroys the station (§8.2).

### 8.2 Core destroyed

When the core reaches 0 hp, the server runs these steps once:

1. `StationState.status = derelict`. Construction sites are cancelled. Berths release their ships.
2. Each module becomes `destroyed` with chance `wreck_destroyed_chance`, or `damaged` if not.
   A `destroyed` module can only be salvaged. A `damaged` module can be repaired.
3. Each link breaks with chance `wreck_link_break_chance`.
4. The modules that are still joined by links form **clusters**. Each cluster is one `RigidBody3D`
   with one collision shape per module.
5. Each cluster gets a small scatter velocity away from the core. Angular velocity is random.
   This is spawn state of a new body (§11).
6. The station's static body is removed. The cluster bodies are added.
7. `station_destroyed` is emitted.

### 8.3 Persistence and cost

- Clusters use `wreck_linear_drag` and `wreck_angular_drag`. Drag stops them.
- A cluster whose speed is below `wreck_sleep_speed` for `wreck_sleep_sec` goes to sleep
  (`can_sleep`). A sleeping body costs almost no physics time.
- Clusters count as physics entities in the instance budget (`system-locations.md §7`).
  `derelict_cluster_cap` limits clusters in one instance. When the cap is reached, the oldest
  fully wrecked cluster with no ship near it is removed.
- Salvage removes a module from its cluster and pays `salvage_yield`.

### 8.4 Repair and reassembly

- A `damaged` module in a cluster can be repaired for `repair_cost`.
- A derelict becomes a station again when (a) its core is repaired to `ok` and (b) the
  clusters are welded back to the core's cluster by the §7 `tow` method. The target pose of a
  welded cluster is the layout cell and rotation in the original station frame.
- A cluster can also be welded to a different station, if every module passes `can_place`
  against that station's layout.

---

## 9. Growth and atrophy

Growth is data driven. The economy supplies one number per system: **wealth**. The economy
spec does not exist yet. Until it does, wealth is a plain `float` on the location definition.

| Rule | Behavior |
|---|---|
| Growth tick | Every `growth_interval_sec` (server time) the station may add one module. |
| Budget | The core's capacity is a hard limit: growth stops when the load is full. The station adds a module when wealth is above the module's `wealth_threshold` and the station is below the module limit for its wealth tier. |
| Choice | Pick a role by need weights (`StationGrowthRules`), pick a module of the station faction, pick an open socket. Prefer sockets close to the core (compactness weight). |
| Placement | Use `StationLayout.place`. The site uses an `in_place` construction site with AI bots, or appears directly while the economy spec is missing. |
| Atrophy tick | Wealth below the station's maintenance level means damaged modules are not repaired. After `abandon_after_sec` with a damaged core-adjacent chain, the station becomes a derelict by the same steps as §8.2 steps 1–6. |
| Stages | A faction event may raise `stage_max`. Modules with a higher stage appear. |

Atrophy ends in the same state as destruction. The only difference is speed.

The AI and the player builder use the same `place` function. A player station has the same
growth rules if its owner enables them.

---

## 10. Docks and yards

Docking states are not specified here. This section defines only the **data** that docking
needs.

A `BerthDefinition` (in a dock or hangar module) has:

| Field | Meaning |
|---|---|
| `cell`, `face` | Where the berth opens |
| `kind` | `landing` (default) or `construction` |
| `ship_class_max` | Largest ship class that fits |
| `approach_cells` | Length of the reserved approach lane, in cells |
| `approach_width_cells` | Width of the lane in cells, across the berth face. An even width extends one more cell to the positive side. The capital dock uses 6 (its mouth) |
| `entry`, `hold`, `exit` | Three points in module space (m) |
| `speed_bands` | Array of `{distance, max_speed}`, from far to near |

- The approach volume is a funnel in front of the berth. `can_place` refuses any footprint
  that overlaps it (§5.1 rule 9).
- Ships fly the approach path with thrust. The path only gives the pilot a target and a
  speed limit. It never moves a ship.
- A shipyard has module roles `yard` and `hangar`. A capital dock is one large module (for
  example 10 × 5 cells = 500 m × 250 m) with the standard sockets on its back and a berth
  on its front. Support modules (power, industry) join to it through the same sockets.

A dock spec will define: berth reservation, docked state, launch, and AI dock goals.

---

### 10.1 Docking, first iteration (not built)

Goal: prove the loop dock → services → undock with the physics-only rule. Small on purpose.

1. **Request.** A ship asks a station to dock (`request_dock(ship, station_key)`, server). The server picks a `landing` berth of a working module. A berth fits a ship when `ship_class_max` is at least the ship's size class (§10.2). Among the berths that fit, it takes the smallest `ship_class_max`, then the nearest. No berth fits: the request is refused (`no_berth`, `no_landing_dock`). A berth is reserved only while a ship uses its lane (see 3).
2. **Approach.** Docking is always flown by the autopilot (owner decision 2026-12-02): the ship flies to the start of the lane (the runway), then drives itself in slowly within the speed bands, with thrust. Any thrust input by the player interrupts the procedure. Nothing moves the ship except thrust. Full design: `system-docking.md`.
3. **Docked.** When the ship is inside a tolerance of the hold point and slower than a limit, the server **removes the ship from the world** and stores it in the station (a stored-ship record, the same mechanism as a warp transfer: `ShipTransferRecord`, same `net_id`). The ship is gone from the plan view until it undocks. There is no snap and no teleport: the ship has flown there. Because the ship disappears at once, the berth is free again for the next ship. One berth can take a whole fleet, one ship after another.
4. **Procession.** When the leader docks, its escorts get a dock order (the escort queue). Each escort flies in column behind the one in front, along the leader's approach lane, and docks in the smallest berth that fits it (it can be another berth than the leader's). A lane holds one ship at a time. Ships wait behind it. The server hands out the berths when the order is given.
5. **Services.** While docked, the player sees the services of the station: the functions of its working modules (`repair`, `refuel`, `market`, `storage`, ...). In the first iteration the screen only lists them. What each service does comes later.
6. **Undock.** The server builds the ship again at the berth's `exit` point, heading out along the lane, at a small exit speed (spawn state, allowed by the physics rule), with the same `net_id`. The ship flies out with thrust. The escorts undock in a procession as well.
7. **Construction docks** (`kind = construction`) do not take a landing ship. A shipyard builds a hull there (S5/S8 and the economy spec). The new ship appears at the spawn point of the dock and flies out. Spawn placement is allowed by the physics rule.
8. **Network.** The server owns berths, lane use and the stored ships. Signals `dock_requested`, `dock_complete`, `undock_requested` already exist in the catalog (reserved). The Tactical dock order (`request_tactical_dock`) is the way to send escorts; it needs the station key (§13.5).

Station storage: there is **no limit** on stored ships (user, 2026-12-02; multiplayer: many players dock at one station). Do not add a ship capacity without a new decision.

### 10.2 Ship size classes

Berths and ships share one ordered list of size classes (data, `StationConfig.ship_size_order`). First list: `drone`, `shuttle`, `fighter`, `corvette`, `frigate`, `cruiser`, `capital` (placeholder names; the ships define the real ones). `ShipDefinition` gets a `size_class`. The Axum fighter is the third smallest, so it is `fighter`. A berth with `ship_class_max = capital` takes every ship, but a smaller ship prefers a smaller berth (§10.1 step 1).

## 11. Physics-only rule

The rule is in `system-physics_and_movement.md §2.1`. It covers ships. This spec adds:

| Case | Rule |
|---|---|
| Station | Fixed. A `StaticBody3D` at the station transform. No code moves it after spawn. |
| Station modules | Static collision shapes, never inside a spinning node (§12). |
| Wreck clusters | New `RigidBody3D`. Position, rotation and scatter velocity are set once before the body enters the tree. This is spawn state. Drag and collisions move them after that. |
| Towed module | A `RigidBody3D`. Bots move it with thrust (forces). Nothing else moves it. |
| **Weld snap** | **The one new exception (user, 2026-12-02).** When a towed module or a wreck cluster passes the §7 tolerance test, the server writes its final pose and freezes it into the station. This is one write. It must not happen at any other time. |

`system-physics_and_movement.md §2.1` lists the weld snap as an allowed exception. The
`PhysicsOnlyCheck` allow-list needs one reviewed entry for the weld function. A planted
second write must fail the check.

---

## 12. Moving parts (looks only)

A module can list `spin` entries. Each entry names a visual node, an axis and a rate in degrees
per second.

- The spin is a rotation of a visual node about `axis` (in the node's own space). It is not a
  physics body. The habitat drum spins about its long axis.
- Collision shapes are built from the `-colonly` meshes, which must not be children of a
  spin node. The collision of a spinning ring stays still.
- Spin has no gameplay effect. A ship cannot dock inside a spinning part (no interiors).
- The server does not send spin. Each client rotates the node from the server time, so all
  clients show the same angle.

---

## 13. Netcode, signals, performance

### 13.1 Replication

- A station is an entity with a `net_id` (`system-instance_isolation.md`).
- On spawn, the server sends the layout (module id, cell, rotation, stage) and the module
  states as one reliable event. Clients build the visuals with the same `StationLayout`.
- Later changes go as reliable events: module added, module removed, module state changed,
  site changed, station destroyed.
- Stations are fixed, so they are not in the 20 Hz snapshots.
- Wreck clusters are rigid bodies. They are in snapshots while awake. Sleeping clusters are
  not sent.
- A client sends `request_station_place_module` and similar requests. The server checks
  ownership and `can_place`. The client never decides.

### 13.2 Signals (scope per `core_spec §5.1`)

| Signal | Scope | Arguments |
|---|---|---|
| `request_station_place_module` | I | `station_id, module_id, cell, rotation, method` |
| `request_station_remove_module` | I | `station_id, index` |
| `station_module_placed` | I+M | `station_id, index` |
| `station_module_removed` | I+M | `station_id, index` |
| `station_module_state_changed` | I+M | `station_id, index, state` |
| `station_site_changed` | I+M | `station_id, site_id, progress` |
| `station_destroyed` | I+M | `station_id` |
| `station_cluster_spawned` | I | `station_id, cluster_id` |

I = instance bus, M = mirrored to `GameEventBus` for the client. The signals are added to
`SIGNAL_CATALOG.md` in the commit that builds them. This is `Spec updated: pending` until then.

### 13.3 PerformanceMonitor metrics (add to `core_spec §7` when built)

`Stations.layout_validate`, `Stations.growth_tick`, `Stations.derelict_split`,
`Stations.module_count`, `Stations.cluster_count`. Do not instrument inside inner loops.

### 13.4 Budgets

- One `StaticBody3D` per station. One collision shape per module. Static bodies do not count
  as physics entities of the instance, but each shape costs broad-phase time.
  `StationConfig.max_modules` is the limit. Measure with `test/StressTest.tscn`.
- Wreck clusters count in the 1000 physics entity budget. `derelict_cluster_cap` protects it.

### 13.5 Station entity (S2)

`Station` (`gameplay/world/Station.gd`) is a `StaticBody3D`. It replaces the old `StationPlacement` stub.

- **Build.** `Station.build(parent, definition, center)` makes the node, places it, and
  registers it in the instance's `EntityRegistry` as kind `station`. The core's centre sits at `center`
  (the spawn entry's `center`). Yaw is 0.
- **Spawn entry.** The `station` entry of a location spawn table (`system-locations.md §4.4`) has an
  optional `station_id`. Without it, the station is `StationConfig.default_station_id`.
- **Server and client.** Both build the station from the same spawn entry. The layout is fixed data,
  so no network event is needed until stations can change (S3, S4). The spin angle uses a local clock
  until a shared server clock exists (§12 asks for one). A replica instance builds the same
  station with collision shapes too: the replica has its own projectile pool, and its raycasts must stop
  at the station. The shapes are static, so they cost little. The client `net_id` of a station is local;
  Several stations can share a site, so a station has a **key** both sides derive: `"<location id>#<n>"`,
  where `n` is the index of the station among the `station` entries of the site (generated stations get
  their index from the generator's order). Requests and events name a station by its key.
- **Module placement.** A module with rotation `r` and layout cell `cell` sits at the transform
  `Transform3D(Basis(UP, -r × π/2), StationLayout.module_origin(def, cell, r) × grid_unit)`, relative to the
  station frame. `module_origin` is the world cell where the module-space origin lands after the
  rotation and the shift of the footprint to `cell`.
- **Visuals.** The module visual is the object named `part` in the parts file `model`. It gets the same
  faction colour material as a ship (vertex colour codes through `ship_colorize.gdshader`, with the
  faction's primary and secondary surface and glow colour). The faction is `StationDefinition.faction`; a
  module with its own non-empty `faction` uses that one. One prototype
  of each part is loaded once and duplicated per module (the meshes are shared).
- **Collision.** The `-hitbox<n>` bodies of the part give convex shapes. The station body has one
  `CollisionShape3D` per shape, at the module transform. The body keeps the default layer 1 and mask 1,
  as asteroids do, so ships collide with it. A projectile that hits a station is absorbed. Damage is S4.
- **Navigation.** `nav_radius` and `nav_center()` (used by `GroupPath`) describe the circle that
  contains all modules (`nav_center` = centre of the module bounding box, y = 0).
- **Spin.** For each `spin` entry the node of that name rotates about `axis` by `rate_deg_sec` times
  the time. The server does not send it. Visual only (§12). `_process` runs only when the station has a
  spin entry, and never on a dedicated server (headless).
- **Sockets.** The `SOCK_` empties of a part are not needed at run time (the sockets are in the
  definition). They are ignored.

### 13.6 Builder (S3)

The builder is the authoring tool for stations (decision 5). It edits a **working layout** and saves it
as a `station.tres`. S3 does not touch a live station, the network or construction sites; those come
with S5. The look follows the published mock-up (2026-12-02): module list left, plan view in the
centre, station panel right.

**Model: `StationBuilderModel`** (`gameplay/world/StationBuilderModel.gd`, `RefCounted`, no scene, no autoload).
All editing rules live here, so a headless check can test them.

| Member | Meaning |
|---|---|
| `layout: StationLayout` | The working layout. Only the model changes it. |
| `module_id`, `rotation`, `auto_turn`, `tool` (`build` or `select`), `selected: int` | Editing state |
| `ghost_at(mouse: Vector3) -> Dictionary` | `{cell: Vector3i, rotation: int, reason: StringName, snap: bool, load: int}` for the module being placed (`load` feeds the capacity preview). The mouse is a world position in metres, relative to the station frame |
| `place_ghost() -> StringName` | Places the module of the last ghost. Returns the `can_place` reason (`ok` on success), or `no_ghost` when there is no valid last ghost. Any change of module, rotation, tool or layout clears the last ghost |
| `remove_selected() -> StringName` | `StationLayout.remove` reasons |
| `rotate_manual()` | Turns the module by one quarter turn from the rotation the ghost shows, and sets `auto_turn` to false |
| `select_at(mouse: Vector3) -> int` | Index of the placed module under the mouse, or -1 |
| `set_stage(index, stage)` | Stage number of a placed module (min 0) |
| `reset(core_id)` | New layout with that core at cell (0, 0, 0) |
| `to_definition(id, display_name) -> StationDefinition`, `load_definition(sdef)` | Save and load, through `StationLayout.to_entries` / `from_definition` |
| signal `changed` | Emitted after every edit |

**Snap.** The candidates are all open sockets (not linked, not blocked) of the layout. For each rotation
(all four when `auto_turn`, else the current one) and each socket of the new module whose face is the
opposite of the open socket, the cell follows from putting the two sockets side by side. A candidate
counts only when `can_place` returns `ok`. The ghost takes the candidate whose footprint centre is nearest
to the mouse, if it lies within `StationConfig.builder_snap_cells` (6) cells; then `snap = true`. Otherwise
the ghost is free: its footprint is centred on the mouse, and the reason comes from `can_place`.

**UI: `StationBuilder`** (`ui/StationBuilder.tscn`, UI controls plus one `SubViewport`).
- The plan view is a 3D view: a `Camera3D` looks straight down (orthographic, zoom by size), with a
  grid plane, the real module visuals (the same code path as `Station`), a transparent ghost
  (teal when `ok`, red when not, with the reason text), small markers for open sockets (warning color), linked
  sockets (accent), blocked sockets (danger color), and flat quads for dock lanes. No 2D nodes (hard constraint).
- The 3D view renders at the full screen resolution (it is not stretched from the logical UI size). The light has no shadows and shines from above, so every module reads the same. The faction glow is scaled down (`UITokens.BUILDER_GLOW_SCALE`).
- The side panels follow the UI design system (`system-ui_design.md`): square panels, general tokens, module thumbnails in one neutral color (accent when selected), not role colors.
- The side panels use `UITokens` and the project fonts. The capacity bar shows the load of the ghost
  as a preview. The module list marks modules that do not fit the free capacity.
- Keys: left click place (or select in the select tool), right click remove, `R` rotate, `V` select
  tool, `Del` remove, wheel zoom, `Space` + drag or middle drag pan, `F` fit, `Esc` deselect.
- Save rules: the id is lowercase and passes `is_valid_identifier()`. The id in `StationConfig.default_station_id` (the authored test station) can never be overwritten. An id that already has a file needs a second click on Save (a log line asks for it). The log names the path, and says that a file under `user://` is not scanned by `ContentRegistry`.
- Save: writes `content/stations/<id>/station.tres`. In the editor this is under `res://`; in an export it
  is under `user://stations/`. The id comes from a text field. The file lists modules in place order.
- Entry: `test/StationBuilderTest.tscn` (S3). An in-game entry with ownership comes later.
- Not in S3: construction method, load into a running world, undo, other factions' module sets.

### 13.7 Roles and generated stations (S6, not built)

A station has a **role**. The role is data: `content/station_roles/<id>/role.tres`
(`StationRoleDefinition`).

| Field | Meaning |
|---|---|
| `id`, `display_name` | |
| `weight` | Base chance that a generated station gets this role |
| `planet_type_weights` | `Dictionary` planet type → factor on `weight` (the generated station location knows its planet type) |
| `core_choices` | Core module ids with weights (small roles pick small cores) |
| `required` | `Array[Dictionary]` of `{"function": StringName, "min": int}`. The generator places at least `min` working modules with that function |
| `optional` | `Array[Dictionary]` of `{"function": StringName, "weight": float}` (or `"module_id"`). Chosen by weight while the layout fills |
| `fill_min`, `fill_max` | Target share of the core capacity to use (0–1) |
| `max_per_site` | Most stations of this role in one site (rare roles: 1) |
| `defense_min`, `defense_max` | Range of the **total** number of `defense` modules (required ones count). The generator adds more only while it has fewer than a number drawn from the range (may depend on the location's faction in a later version) |

First roles (the list grows):

| Role | Required functions | Notes |
|---|---|---|
| `outpost` | `landing` (small), `survey`, optionally `defense` | Common. A core, a small dock and a few modules. |
| `mining` | `ore_processing` ×2, `landing`, `storage` | Near asteroid belts. |
| `manufacturing` | `manufacturing` ×2, `storage`, `landing`, `power` | Turns raw materials into parts and goods. |
| `shipyard` | `construction` ×1–3, `landing` ×2+, `storage`, `repair` | Rare. Large core. Many docks. |
| `trade_hub` | `market`, `landing` ×3+, `storage`, `refuel` | Near planets. |
| `garrison` | `defense` ×3+, `landing`, `repair` | Military. |

**Several stations per site.** A `station` spawn entry has `count_min` and `count_max` (default 1). The
generator draws the count and places the stations on a ring-like cluster: each station gets a position
that keeps its radius plus `StationConfig.site_gap_m` clear of the others (the radius is measured from the core centre, which is the station centre, to the farthest corner of any module), within
`StationConfig.site_cluster_radius_m` of the site centre. The site is then a small complex, for example a
shipyard, a trade hub and a garrison around one planet. Roles are drawn one by one; a rare role is not
drawn twice in a site (`max_per_site` on the role). The ships' entry ring of `station` locations
(`entry_ring_m`) must lie outside the cluster: `entry_ring_m ≥ site_cluster_radius_m + the largest
station radius + a braking margin` (to be re-tuned when this is built; the golden file changes once).

**Generator** (server and client run the same code with the same seed, so both build the same station):
1. Seed an RNG from `galaxy_seed + location id + the index of the first station of the entry`. This RNG is separate from the location generator's RNG. The role list and the module list are sorted by `id` before use, so the result does not depend on the folder order.
2. Pick the role by `weight × planet_type_weights`. A `station` spawn entry with a `station_id` skips generation (an authored station); one with a `role` forces that role.
3. Pick a core from `core_choices` of the station faction; when the role has no core for that faction, use the `StationConfig.fallback_faction` kit (`independent`). Place it with `StationLayout`.
4. For each `required` entry, pick a module of the station faction (or shared) that has the function, and place it: try the open sockets nearest to the core, in all four rotations, with `can_place`. If a requirement cannot be met within a try limit, it is reported as unmet and the generator carries on with the rest (the fill still runs; the kit has gaps for now).
4a. A placement tries the open sockets nearest to the core first (ties broken by the RNG), all rotations, and every socket of the new module that faces the open socket. If no open socket works, the generator first places one `structure` module (spine or cross node) at the nearest open socket to open new sockets, then tries again (at most `StationConfig.generation_try_limit` tries per module).
5. Fill with `optional` modules by weight until the load reaches a random value between `fill_min` and `fill_max` of the capacity, or no placement works.
6. The result is a `StationDefinition` in memory. `Station.build` builds it as before.

Choosing among several modules that have a required function: the generator picks in a weighted order (weight 1 / load, so small modules are likelier), and each required pick keeps room in the capacity for the cheapest module of every requirement still to come. Without this a capital dock (load 40) was often picked first and starved the other requirements.

A `station` spawn entry without `station_id` is **generated**. An authored station needs `station_id`. If the location's faction is empty or has no core module, generation uses the `independent` module set (a fallback until more faction kits exist). Each `plan_site` entry also carries `relaxed` (true when the gap rule had to be relaxed for that station).

Unmet requirements go into the generator's result (`unmet`: function names); they are not an error.

The role is stored on `StationDefinition.role` (`StringName`, empty for authored stations that do not use one). A check (`StationGenerationCheck`) proves: the same seed gives the same layout, every layout passes `StationLayout` rules, every `required` function is present, all stations stay within capacity, and different seeds give different roles and layouts.

New modules are needed for these roles (Blender, per faction): ore processor, refinery, factory, storage, market hub, survey array, repair bay, fuel depot, a small landing dock, a construction dock (slipway), and smaller and larger cores. The shipyard uses `independent_yard_gantry` as a first construction dock.

---

## 14. Open items and dependencies

| Item | Needs |
|---|---|
| Resource list and wealth | Economy spec |
| Docked state, launch, AI dock goals, berth reservation | Docking spec |
| Construction bot ships and towing behavior | Construction spec |
| Builder UI (placement ghost, validity colors, save) | UI spec |
| Wreckage that survives when an instance is freed | A world-save system. None exists (`system-netcode.md §1`: save / load is out of scope). Until then, wrecks live as long as the instance. **Decision needed.** |
| Station ownership by a player (`owner_peer`) | Player economy and permissions |
| Station energy (power output, distance to the star, brownouts) | Postponed. A later spec. It would add power fields next to `capacity` and `load_cost` |
| Core upgrades (swap a core for a bigger one) and more core sizes (outpost, citadel) | New Blender models and swap rules |
| Hardpoint damage (D-4) | Weapons spec. Module hp works without it. |
| Location spawn table entry `station` | `station_id` (authored) or `generate` with `faction`. The stub's `station_type` maps to one default authored station until all stations are authored. |
| `CLAUDE.md` hard-constraint wording | The weld exception lives in the physics spec. Whether `CLAUDE.md` points to it is a separate task. |

---

## 15. Build order

| Step | Scope | Check |
|---|---|---|
| S1 | **Built 2026-12-02.** `StationModuleDefinition` (with `validate()`), `StationSocket`, `BerthDefinition`, `StationDefinition`, `StationConfig`, `StationLayout` (pure), Independent kit `.tres` | `test/StationLayoutCheck.tscn` (headless): overlap, one-link join, rotation, core connectivity, remove rule, faction rule, determinism of a seeded layout |
| S2 | Station entity (§13.5): static body, visuals from the parts file, collision from the hitboxes, spawn entry in `LocationSpawner`, one authored station (`independent_station_a`), removal of the `StationPlacement` stub | `test/StationEntityCheck.tscn` (collision shapes and bounds), `LocationSeedCheck`, `PhysicsOnlyCheck`, `GroupMoveCheck`, `LocationWarpTest` PASS. Live look in `sol_start/station_1` |
| S3 | Builder (§13.6): `StationBuilderModel` (pure editing rules, snap, auto-turn), `StationBuilder` UI (3D plan view, panels), Save to `station.tres` | `test/StationBuilderModelCheck.tscn` (rules, snap, round trip, station A rebuilt), a UI smoke test, `StationLayoutCheck`. Live look in `test/StationBuilderTest.tscn` |
| S4 | Module damage, core destruction, derelict clusters, salvage | `test/DerelictCheck.tscn`: cluster count, scatter, drag, sleep, cap |
| S5 | Construction sites: `in_place` and `tow`, weld snap | `PhysicsOnlyCheck` allow-list entry. A tolerance test for the weld. |
| S6 | Role-based generated stations (§13.7): `StationRoleDefinition`, role `.tres` files, generator, `functions` on modules, `StationDefinition.role`, new modules (Blender) | `StationGenerationCheck` (same seed same layout, rules, required functions, capacity). `LocationSeedCheck` unchanged |
| S8 | Docking, first iteration (§10.1): request, approach, docked (frozen), services list, undock | A dock check with the AI pilot. Own spec for HUD guidance |
| S7 | Growth and atrophy | Needs the economy spec |
| — | Docking and yards | Own spec, in parallel with S3 |

---

## 16. Acceptance checks (summary)

- [ ] Two modules join with one link. Overlap and missing links are refused.
- [ ] Rotation turns cells and socket faces correctly for all four quarter turns.
- [ ] Removing a module that disconnects part of the layout is refused.
- [ ] A seeded generated station is identical on two runs. Location generation is unchanged.
- [ ] A damaged module is off. Repair turns it on. A module is never destroyed alone.
- [ ] Core destruction makes clusters, scatter velocity, drag, then sleep. The cluster count never exceeds the cap.
- [ ] The weld happens only inside the tolerance. `PhysicsOnlyCheck` and `PhysicsMotionCheck` accept it and still catch a planted write.
- [ ] A spinning part never moves its collision.
- [ ] A client in a hosted session sees the same layout and the same module states.
