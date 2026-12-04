# Locations System
*Tier 2 — System Spec. Status: written 2026-11-24 (revision P1). Implemented in P3 (single
player) and P4 (isolation). Source: `docs/plan/revision_plan.md` §2, §4.*

Supersedes: `.archive/system-chunk_streamer.md` (whole), and the streaming,
origin-shift, orbit and in-system-warp parts of `system-solar_system/system-solar_system.md`.

---

## 1. Overview

A star system is a set of **locations**. A location is one small place where play happens:
a station, part of an asteroid belt, a planet orbit, a jump gate, the arrival point, or a
site (wreck, anomaly). Players move between locations with a warp transition
(`system-warp_transition.md`). Only occupied locations simulate.

A running copy of a location is an **instance**. It owns one physics space, one
`LocationEventBus`, one `EntityRegistry`, and every entity inside it
(`system-netcode/system-instance_isolation.md`).

There is no chunk streaming and no origin shifting. A location is small enough that all
positions stay inside float32 precision.

### Design goals

- A location loads in one step, at warp time, with the warp effect hiding the load.
- Adding a hand-authored location needs only a new `.tres` file. No code change.
- Generation is deterministic from `galaxy_seed + system_id`, as it is now.
- Planets and stars are backdrop only. They have no physics and no gameplay effect.
- Cost scales with occupied locations, not with system size.

---

## 2. Vocabulary

| Term | Meaning |
|---|---|
| System | One star and its locations. Data only. No live physics. |
| Location | A `LocationDefinition`: one place in a system. |
| Instance | One running copy of a location. |
| System map | The client view of one system. The player selects a location here. |
| Arrival location | The location where a ship appears after an interstellar jump. One per system. |
| Entry point | A position and heading inside a location where a warping ship appears. |
| Entity budget | Maximum physics entities and active ships per instance (§7). |

---

## 3. Architecture

```
Main
├── LocationManager            # server: definitions cache, instance lifecycle, warp transfers
│   ├── LocationInstance "sol_start/station_1"   # see system-instance_isolation.md
│   └── LocationInstance "sol_start/belt_2"
└── Client
    ├── SystemMap (UI)          # lists locations of the current system; emits request_warp
    └── (per instance) LocationBackdrop  # star lights + background layers (§4.5)
```

| Node | Side | Owns |
|---|---|---|
| `LocationManager` | Server | `LocationDefinition` lookup per system, instance creation, sleep, free, warp transfer (`system-warp_transition.md`) |
| `LocationInstance` | Server | One instance (physics space, buses, registry, entities). Defined in `system-instance_isolation.md` |
| `LocationBoundary` | Server, per instance | Edge warning and loss of ships past the lost distance (§6) |
| `SystemMap` | Client | System-map UI. Reads definitions; never reads instance state |
| `LocationBackdrop` | Per instance | Star lights and background layers of the location (§4.5) |

`LocationManager` is not an autoload. It is a child of the main scene on the server. It talks
to client systems only through `GameEventBus` (and from P5 through the netcode API).

### 3.1 Implementation (P3 shared world, P4 isolation) — updated 2026-11-24, P4

From P4 each instance has its own `World3D` and physics space
(`system-netcode/system-instance_isolation.md §2`):

- `LocationInstance.create()` makes a `SubViewport` (own `World3D`, rendering disabled) under
  `LocationManager` and a `LocationInstance` (`Node3D`, the instance root) inside it. All
  instances use local origin (0, 0, 0). The instance root carries the `entity_registry` and
  `location_event_bus` metas and holds the registry, bus, projectile pools and DamageResolver.
- `ACTIVE`: the `SubViewport` processes and its physics space steps. Any instance can be active,
  shown or not (an AI battle runs in an instance nobody looks at). `SLEEPING`: the `SubViewport`
  has `process_mode = DISABLED` and `PhysicsServer3D.space_set_active(space, false)`; the bodies
  stay in the paused space and keep their state (R2, C-11: `disable_mode` is not used).
  In single player only the player's instance is made active by `LocationManager` (§5.4).
- The shown instance is rendered by setting the root viewport's `world_3d` to its world.
- The main scene root's `entity_registry` and `location_event_bus` metas point at the **shown**
  instance. Nodes outside any instance (autoloads, the fleet-command layer, camera, HUD)
  therefore resolve the shown instance. `LocationManager` switches the metas, the root world and
  `InstanceRelay` before it emits `shown_location_changed`. `StarField` (autoload, connected
  before scene listeners) sets `StarField.current_system` from that signal when the system
  changes; `LocationManager` does not write it (C-13, R1a 2026-11-28).
- Definitions are content data, read on both sides through `LocationDirectory`
  (`gameplay/world/LocationDirectory.gd`): a static cache that runs the generator once per
  system and merges hand-authored `content/locations/` overrides. `SystemMap`, `GameCamera`
  (boundary hold) and the HUD read radius and positions from it, never from an instance.
- The start position of a new game is `orchestrator.start_location_id` in `data/world_config.tres`
  (`sol_start/station_1`, 2026-11-26 Q0). If that location does not exist, it is the `arrival`
  location of `orchestrator.starting_system_id`. The player ship appears at the location's first
  entry point (`entry_points[0]`, deterministic) with the usual scatter, facing the centre. Remote
  peers that join with no host ship also appear there.

---

## 4. Resources

### 4.1 `LocationDefinition` (`core/resources/LocationDefinition.gd`)

| Property | Type | Meaning |
|---|---|---|
| `id` | `StringName` | Globally unique: `"<system_id>/<local_id>"`, for example `"sol_start/station_1"` |
| `system_id` | `StringName` | Owning system |
| `kind` | `StringName` | A location kind id: folder name under `content/location_kinds/` (§4.6). Shipped: `arrival`, `planet_orbit`, `station`, `belt`, `site` |
| `display_name` | `String` | Name on the system map |
| `faction` | `StringName` | Owning faction id (`data/factions/`), empty = none. A generated `station` location takes the `faction` key of its station entry in the system data (`planets[].stations[]`); `sol_start` Station 1 is `independent` (2026-11-26 Q0). Data only: no hostility rule reads it yet |
| `system_position` | `Vector3` | Position on the system map, Y = 0. Used for the map and for warp time (§ warp spec). Not a physics position |
| `radius` | `float` | Playable radius in world units. 0 = use `LocationsConfig.default_radius` |
| `backdrop` | `Dictionary` | Visual placement of star(s), planets, nebula relative to the location origin: direction, distance, scale, ids into existing visual resources. Visual only |
| `spawn_tables` | `Array[Dictionary]` | What to spawn on activation: asteroid fields, debris, AI groups, station structures. Each entry: `type`, `count` or density, area, faction / variant weights |
| `entry_points` | `Array[Dictionary]` | Each entry: `position: Vector3` (Y = 0), `heading_deg: float`. At least one. Generated if empty (§5.2) |
| `entity_budget_override` | `int` | 0 = use `LocationsConfig.max_physics_entities` |

Location origin is (0, 0, 0) inside its own instance. All instance positions are local to it.

### 4.2 `LocationsConfig` (`core/resources/LocationsConfig.gd`, referenced from `data/world_config.tres` as `locations`)

| Property | Default | Meaning | Decision |
|---|---|---|---|
| `default_radius` | 100000.0 | Playable radius (100 km) when a definition gives 0 | N-02 (revised) |
| `max_radius` | 100000.0 | Clamp for generated and authored radii (float32 precision ≈ 1 cm here) | N-02 |
| `lost_margin` | 10000.0 | Distance past `radius` at which a ship is lost (110 km at default) | N-02 |
| `sleep_timeout_sec` | 300.0 | Time an empty instance sleeps before it is freed | N-04 |
| `max_physics_entities` | 1000 | Default per-instance physics entity budget | D8 |
| `max_active_ships` | 250 | Default per-instance active ship budget | D8 |
| `entry_ring_fraction` | 0.05 | Generated entry points sit on a ring at `radius × entry_ring_fraction` (§5.2). 0.05 = 5 km at the 100 km radius, near the content | §5.2 |
| `spawn_zone_max_offset` | 3000.0 | Authored `spawn_zones` attach to the nearest location (or to the local id in the zone's optional `location` key, 2026-11-30); their local offset is clamped to this distance | §5.1 |
| `budget_report_interval_sec` | 1.0 | How often `entity_count` / `ship_count` are set | §9 |
| `boundary_warning_interval_sec` | 1.0 | Minimum time between `location_boundary_warning` emits per ship | §6 |
| `ring_show_fraction` | 0.1 | The boundary ring shows when the player ship is within this fraction of `radius` from it | §6 |
| `ring_color` | faint cyan | Boundary ring colour | §6 |
| `system_sky` | `SystemSkyConfig` | System sky tunables (§4.7) | 2026-11-30 (system sky) |

Q1 (2026-11-26): `belt_locations_min/max`, `arrival_min_star_clearance`, `planet_location_offset` and
`default_spawn_tables` moved out of `LocationsConfig` into the location kinds (§4.6).

All values are `@export` with type hints. No literals in code.

### 4.3 Removed data

`WorldConfig.chunk_size`, `WorldConfig.load_radius` and the chunk-based `asteroid_fields` and
`ai_spawn_points` blocks are removed in P3. Their content moves into location `spawn_tables`
and per-kind default spawn tables in `LocationsConfig`. The `debris` block stays in
`WorldConfig`: it configures asteroid break-up fragments, not chunks (decided 2026-11-24, P3).
The warp cinematic keys of `orchestrator` and the `origin_shift_threshold` / `warp_key` keys of
`solar_system` are removed. `SolarSystemArchetype.warp` and `.exclusion_zone` are removed
(replaced by `WarpConfig`; no exclusion zone exists).

### 4.4 Spawn table entries (P3)

| `type` | Keys | Spawns |
|---|---|---|
| `asteroids` | `count`, `area_radius`, `center` ([x, z]), `size_weights` | `Asteroid` bodies, HP and scale from `WorldConfig.asteroid_hp` / `asteroid_scale` |
| `ships` | `count`, `radius`, `center` ([x, z]), `ship_class`, `variant`, `faction`, `ai_profile` | AI ships through `ShipFactory`, added to the `enemies` group (same rule as the old `spawn_zones`; faction hostility is not modelled yet) |
| `station` | `station_id` (optional), `station_type` (legacy) | A `Station` entity (`system-stations/system-stations.md §13.5`) at `center`. `station_id` names an authored `content/stations/<id>/station.tres`. When it is missing, the station is `StationConfig.default_station_id`. Server and client both build it from this entry (collision on both) |

Optional keys on any generated entry (2026-11-26): `entry_inset` (m) places the entry's `center`
that far inside one entry point, picked at random; `chance` (0–1) keeps the entry only with that
probability. Both resolve at generation with an RNG seeded from the location id, so the system's
generation sequence does not change. Belt count scaling by density applies to `asteroids` only.
Default: `belt` locations get 3 pirates 1500 m inside an entry point with `chance` 0.6.

### 4.5 Backdrop and star light (P3, reworked Q2 2026-11-26)

**Backdrop dictionary.** `{ "center": [x, z], "stars": <manifest stars>, "planets": <manifest
planets, with their moons> }`. `center` is the system origin relative to the location origin
(`-system_position`). Authored locations write the same keys. (The Q2 anchor key `planet` is
gone, 2026-11-30: sky bodies come from geometry, below.)

**`LocationBackdrop`** (`gameplay/world/LocationBackdrop.gd`) is a child of each
`LocationInstance`, so its lights and meshes live in that instance's World3D (isolation). It is
built once, at instance creation, from the definition's `backdrop` and its kind
(`PerformanceMonitor` metric `LocationBackdrop.build`). The system star is not a location and
is not in the play plane: it only lights the location and may show as a background body.

**Star light.** One `DirectionalLight3D` per entry in `stars` (a binary system has 2).
Tunables in `LocationsConfig` (`data/locations_config.tres`, group *Star light*).

| Rule | Value |
|---|---|
| Yaw | True direction from the location (`system_position`) to the star (`center` + `position_offset`) on the system map |
| Elevation | Stars lie in the map plane (true elevation 0), so the light comes from `light_min_elevation_deg` (35°) above the play plane. A kind with `override_light_elevation` uses its own `light_min_elevation_deg` instead (0 = light along the plane: silhouettes) |
| Energy | `star.light_energy × light_energy_scale × max(light_floor, min(1, (light_reference_distance / d)²))`, `d` = map distance to the star. Full inside the reference distance, never below the floor (0.25) |
| Colour | Star 0 of a catalog system: the colour of its catalog star type (`GalaxyDataConfig.star_types`). Other stars and non-catalog systems: `star_light_colors[star_type]`. Then mixed toward white by `light_color_white_mix` so ships stay readable |
| Shadows | Off |

**Background layers.** The kind's `background_layers` (§4.6) choose the layers; each `source`
is a code strategy (or a `res://` scene path, instanced as is). All layer meshes are on visual
Layer 2 (backdrop pass, `system-camera.md`). Each layer has its own root; every frame, while
the instance is the shown one, the root is placed at `camera_position × (1 − parallax)`:
parallax 0 = fixed to the camera (does not move on screen, like the sky), 1 = fixed in the
world. Only this one transform write per layer runs per frame; meshes are built once.
Planets, moons, the star body and the nebula are not location layers: they are in the
system sky (§4.7, 2026-11-30). The location backdrop keeps the star lights and the
`asteroid_field` layers.

| `source` | Seeded by | Shows | Params |
|---|---|---|---|
| `nebula` | `galaxy_seed + system_id` | **Moved to the system sky (§4.7), 2026-11-30.** One soft noise cloud, colour from `GalaxyDataConfig.nebula_colors`, random yaw. All locations of a system share it. Kept with probability `chance` | `chance`, `offset_deg`, `distance`, `angular_radius_deg`, `opacity_min`, `opacity_max` |
| `star_body` | — | **Removed 2026-11-30: the star is a body in the system sky (§4.7).** Was: one corona body per star, only when the location is closer to the system centre than the first planet orbit (`orbit_fraction` × smallest planet `orbit_radius`; a system with no planets always shows it). Larger when nearer | `orbit_fraction`, `offset_deg`, `distance`, `max_angular_radius_deg` |
| `asteroid_field` | location id | `count` rocks between `depth_min` and `depth_max` below the layer root, in a square of side `2 × spread` that wraps around the camera (shader), lit by the star lights | `count`, `spread`, `depth_min`, `depth_max`, `size_min`, `size_max`, `color`, `emission` (self-lit colour, default black; space dust sets it, seed suffix `/dust`), `tumble_speed` (rad/s, default 0: each instance spins on a random axis in the shader), `glint_power` (emission × \|facing\|^power, default 1), `pixel_size` (> 0: each instance is this many screen pixels across at any depth; `size_min`/`size_max` then unused) |

The galaxy catalog skybox (`StarField`, `GalaxyContainer`) is unchanged. `asteroid_field` uses a
small parallax (belt: 0.15). A future
derelict kind adds a layer in data: an `asteroid_field` with other params, or a `res://` scene.

### 4.6 Location kinds (Q1, 2026-11-26)

One folder per kind: `content/location_kinds/<id>/kind.tres` holding a `LocationKind`
(`core/resources/LocationKind.gd`). The folder name is the kind id (`LocationDefinition.kind`).
`ContentRegistry` discovers kinds like other content (`location_kinds`, `get_location_kind(id)`).
A new kind that uses an existing placement strategy needs only a new folder.

| Property | Type | Meaning |
|---|---|---|
| `display_name` | `String` | Kind label for the player (system map, arrival banner) |
| `order` | `int` | Generation order (ties: kind id). Shared RNG draws follow it (§5.1) |
| `placement` | enum `String` | Placement strategy (§5.1): `none`, `near_star`, `at_planet`, `at_station`, `at_moon`, `along_belt`, `random` |
| `id_format` | `String` | Local id. `{n}` = planet number for `at_planet`, else the running count of this kind |
| `name_format` | `String` | Map name. Same `{n}`; `{planet_type}` (capitalized) for `at_planet` / `at_station` / `at_moon` (the parent planet's type) |
| `count_min`, `count_max` | `int` | Locations per belt (`along_belt`) or per system (`near_star`, `random`). No RNG draw when equal. `at_planet` / `at_station`: one per planet / station entry |
| `chance` | `float` 0–1 | Each location is kept with this probability. Rolled on the kind's own RNG, only when < 1 |
| `distance` | `float` | `near_star` / `random`: distance from the star on the map. `at_planet` / `at_station`: distance from the planet. `at_moon`: distance from the moon |
| `distance_max` | `float` | `random`: locations sit between `distance` and `distance_max` from the star |
| `spread_angle` | `float` (rad) | `at_station`: angle between successive stations of one planet |
| `entry_ring_m` | `float` (m) | Radius of the entry-point ring of generated locations of this kind. 0 = `radius × entry_ring_fraction` (§5.2). The `station` kind sets it so ships arrive outside the station and its braking distance (2026-12-02, stations are large) |
| `spawn_tables` | `Array[Dictionary]` | Spawn-table entries (§4.4) added to every generated location of this kind |
| `background_layers` | `Array[LocationBackgroundLayer]` | Background layers (§4.5). Each: `source` (layer type id or `res://` scene path), `scale`, `parallax` (0 = static like the sky, 1 = moves with the play plane), `tilt_follow` (sky layers: 0 = world rotation like the stars, 1 = camera rotation; default 0.5), `params` (source-specific extras) |
| `override_light_elevation`, `light_min_elevation_deg` | `bool`, `float` | Replace the global star-light elevation (`LocationsConfig.light_min_elevation_deg`) for this kind (§4.5) |

Shipped kinds: `arrival` (near_star, 8000), `planet_orbit` (at_planet, 2500, small asteroid field),
`moon_orbit` (at_moon, 800, chance 0.5, small asteroid field; 2026-11-30),
`station` (at_station, 2500, 0.6 rad, station structure), `belt` (along_belt, 1–3 per belt, asteroids
+ pirates at 0.6 chance), `site` (random, count 0: no site is generated; authored sites use the kind).
Authored locations are never generated from kinds; their own `spawn_tables` apply.
Background layers (Q2): every kind had `nebula` and `star_body`; both move to the system sky
(§4.7, 2026-11-30) and are removed from the kinds (planets and moons are system sky bodies too),
`belt` adds `asteroid_field` (parallax 0.15). Every kind also has a space dust layer (2026-11-29):
an `asteroid_field` of 500 tiny self-lit specks (`emission`, black `color`; one flat triangle each that tumbles, `tumble_speed` 1.5, `glint_power` 3, so it flashes face-on: a sparkle), depth 0.1–1.5,
`pixel_size` 1 (same screen size at every depth), spread 4, parallax 0.5, so the player sees motion in empty space. Authored locations use their kind's layers.

---

### 4.7 System backdrop

History: `docs/decisions_log.md` (2026-11-30 to 2026-12-01).

**Intent.** The background of a system is one small 3D model, not to scale. It looks the same
from every location of the system. The player never flies through it: the model slides so that
the active site is under the camera. The camera sees 3 layers at once, each at its own scale:
**play** (the location instance), **system backdrop** (this section), **galaxy** (`StarField`).

**Terms.**

| Term | Meaning |
|---|---|
| Site Plane | One horizontal plane in the backdrop, at backdrop height 0. All sites are on it. Nothing in the backdrop goes above it |
| Site | A point on the Site Plane. One site per location. When the location is shown, the model slides so this site is under the camera |
| Camera | The backdrop camera, on the Site Plane at the shown site. It copies the rotation, `fov` and `projection` of the shown camera (play or warp view), never its height |
| Body | A planet or a moon: a sphere below the Site Plane |
| Star | The system star (2 for a binary), below the Site Plane |
| Owner | The body a site belongs to: a planet, a moon, or none (free site). Stored on the site |
| Site Band | Ring around a body on the plane, between `inner_ratio` × R and `outer_ratio` × R. A body site is always in its owner's band |
| Free Site | A site with no owner (belt, arrival, survey site) |
| Exclusion Zone | Circle on the plane where no free site can be. Body: `exclusion_ratio` × R. Star: `star_exclusion_ratio` × star radius |

**Model moves, camera stays.** `SystemSky` (`gameplay/world/SystemSky.gd`, client) holds the model
in its own `World3D` and SubViewport. The camera is always at the origin. Each frame the model
root is placed at `−eye`, `eye` = the shown site's plane position (+ parallax), or the warp path
point during an in-system warp. So all positions near the camera stay small, and float precision
does not limit the system size. Light directions do not change when the whole model moves. The
nebula root and the star coronae follow the camera rotation.

**Rules: plane and camera.**
1. The camera height never changes: not between sites, not in a warp, not when the player
   zooms. The play camera zooms the play layer only. So the distance from the camera to every
   body stays fixed, and the bodies keep looking far away.
2. Play parallax: the eye moves `play_camera_xz × play_parallax` (backdrop units per play metre).

**Rules: bodies.**
1. Display radius: planets in `planet_radius_min`..`planet_radius_max`, moons in
   `moon_radius_min`..`moon_radius_max`; the generator's `visual_radius` maps linearly into the
   range (gas giants at the top).
2. Body centre: map position on the plane axes; depth from the offset rule (below).
3. No body crosses the Site Plane.
4. Look: the same `Planet` scene, shaders, bakes,
   visual profiles, atmosphere and close-range detail (system-solar_system.md §3.2a). The
   nebula is the same `build_nebula` cloud. Stars: corona quads facing the camera.

**Body offset.** Offset = distance from the top of a body to the Site Plane. Every body's top is
`offset` below the plane: centre y = −(R + offset). So a body's look depends only on its size: a
gas giant fills the view, a moon reads small. Test switches: `offset_min` ≠ `offset_max` gives a
seeded offset per body; `offset_mode` `proportional` uses `offset × R / planet_radius_max`.
Stars: centre at `star radius × star_depth` below the plane.

**Rules: sites.**
1. A body site (`at_planet`, `at_station`, `at_moon`) is in its owner's Site Band. Angle and
   band distance are seeded per site (hash, no RNG stream draw).
2. The site stores its owner and its position relative to the owner (angle, band distance).
   Plane position = owner position + that offset, so sites will move with their body when orbits
   move. A moon site's owner is the moon, never the planet; band overlap does not matter.
3. With `inner_ratio` 0.5 and `outer_ratio` 1.5, some sites are over the body (surface fills the
   view) and some past its edge (limb and space).
4. A free site is never over a body: it is outside every Exclusion Zone (bodies:
   `exclusion_ratio` 10 × R; stars: `star_exclusion_ratio` × star radius). The generator rerolls
   (seeded) a free site inside a zone.
5. Stars have an Exclusion Zone but no Site Band: no site belongs to a star.
6. One source of truth: the site's plane position is the location's map position
   (`LocationDefinition.system_position`).
7. Layout (`SystemLayout.apply`, `gameplay/world/SystemLayout.gd`, run by the generator on
   generated and authored manifests): body zone = max(`exclusion_ratio` × R, each moon's orbit +
   its zone); first orbit = star zone + first zone + `belt_room`; each next orbit = previous +
   both zones + `belt_room` + the original orbit step (kept as variety). Moon orbits keep their
   ratio to the planet radius. Belts move into the free gap after their planet (centre = orbit +
   zone + `belt_room` / 2). Writes `display_radius` (stars, planets, moons) and `visual_seed`
   (the look seed from the generator's original orbit, so re-spacing does not change a body's
   look). `WarpConfig.map_units_per_au` (100 000) and `LocationsConfig.light_reference_distance`
   (120 000) are set for this layout scale.
8. Authored sites (§5.2): a free authored site inside a zone is pushed out (warning); its
   backdrop is rebuilt from the laid-out manifest.

**Warp (in-system).**
1. The eye slides on the Site Plane from the departure site to the destination site; a retarget
   restarts from the current eye. The camera height does not change.
2. Progress follows the fleet's own warp motion (fraction of the map distance to the
   destination flown, from `WarpTransit`: accelerate, then brake). No extra slow-down between
   bodies.
3. A path point inside a star's Exclusion Zone is pushed out radially on the plane: the path
   curves around the star. It passes over planets and moons.
4. The fleet's map path (`WarpTransit`, system map) stays straight. A fold (jump) rebuilds the
   backdrop behind the black screen.

**Light.** Each body: `sun_direction` = body centre → star 0 centre, set once at build. The ships'
light in the play layer (§4.5 Star light) is unchanged.

**Render pass.** `SystemSky` is its own SubViewport. The existing composite quad draws the
celestial texture over the system texture (premultiplied "over"), so the render order does not
change (system-camera.md). The warp view composites the same texture with its own quad
(system-warp_transition.md §2.2). `SystemSky.active` is the client lookup (visual service, like
`StarField`); the warp view registers its camera with `set_view_camera` while it shows. Planet
surfaces write depth, so a nearer body hides a farther body and its atmosphere.

**Range limits.** Far / near must stay below about 1e6 (system-camera.md). Nothing is nearer
than the nearest body's offset, so `near` = that offset × `near_ratio` (0.1 → 45) and
`far` = `near × 1e6` (45 000 000).
With the model moving under a fixed camera there is no float precision limit on system size.

**`SystemSkyConfig`** (`core/resources/SystemSkyConfig.gd`, `LocationsConfig.system_sky`).

| Property | Default | Meaning |
|---|---|---|
| `offset` | 450 | Body top below the Site Plane (about 3000 km at planet scale) |
| `offset_min` / `offset_max` | 450 / 450 | Test: seeded offset per body when different |
| `offset_mode` | `fixed` | Test: `fixed` or `proportional` |
| `planet_radius_min` / `planet_radius_max` | 600 / 2000 | Planet display radius range |
| `planet_source_min` / `planet_source_max` | 300 / 2000 | Generator `visual_radius` range mapped onto it |
| `moon_radius_min` / `moon_radius_max` | 150 / 450 | Moon display radius range |
| `moon_source_min` / `moon_source_max` | 60 / 220 | Generator moon `visual_radius` range mapped onto it |
| `inner_ratio` / `outer_ratio` | 0.5 / 1.5 | Site Band, × body radius |
| `exclusion_ratio` | 10 | Free-site Exclusion Zone, × body radius |
| `star_exclusion_ratio` | 2 | Free-site Exclusion Zone and warp clearance, × star radius |
| `belt_room` | 10 000 | Free room between neighbouring zones (belts live there) |
| `free_site_tries` | 32 | Free-site rerolls before a push-out |
| `star_scale` / `star_depth` | 1.0 / 1.5 | Corona size factor; star centre below the plane, × star radius |
| `play_parallax` | 0.00015 | Backdrop units per play metre |
| `near_ratio` | 0.1 | `near` = nearest body offset × `near_ratio`; `far` = `near × 1e6` |
| `nebula_params`, `nebula_tilt_follow` | see file | The system nebula (`build_nebula` params, sky-root rotation rule) |

PerformanceMonitor metric `SystemSky.build`.

## 5. Key Behaviors

### 5.1 Generation

`SolarSystemGenerator.generate()` keeps its manifest of stars, planets, belts and stations,
and adds a list of `LocationDefinition` records:

Locations come from the location kinds (§4.6). The generator iterates every kind in `order`
(ties: kind id) and applies its placement strategy. Strategies are code; the choice and the
parameters are data:

| Placement | Locations | RNG |
|---|---|---|
| `near_star` | `count` per system, random angle, `distance` from the star (arrival) | shared |
| `at_planet` | One per planet, `distance` from the planet at the *site angle* (below; was "away from the star" until 2026-11-30) | body |
| `at_station` | One per station entry of each planet (`planets[].stations[]`), `distance` from the planet, rotated `spread_angle × (k + 1)` from the site angle; takes the entry's `faction` | body |
| `at_moon` | One per moon of each planet (`planets[].moons[]`), `distance` from the moon at the site angle | body |

| `along_belt` | `count` per belt at random angles on the belt's middle radius; asteroid `count` × belt density | shared |
| `random` | `count` per system, random angle, `distance`..`distance_max` from the star | kind's own |
| `none` | Not generated (authored only) | — |

**Site angle (user decision 2026-11-30).** Body sites sit at a seeded angle around their body:
`hash(galaxy_seed + system_id + "/site_angle/" + kind_id + "/" + body key) → [0, 2π)` (body key
`i` or `i/j`). No draw from any RNG stream, so other generation does not change; site positions
change once (golden file rewritten). Before, every site was on the side away from the star
(night side in the system sky).

**Site Band, owner, Exclusion Zones (2026-12-01, §4.7).** Body sites: distance
from the owner = seeded value in the owner's Site Band (replaces the kind `distance`), owner
stored on the `LocationDefinition` (`owner_body`: `"i"` or `"i/j"`, empty for free sites) with
its relative angle and distance. Free sites (`near_star`, `along_belt`, `random`): seeded reroll
while inside any Exclusion Zone.

The shared RNG is seeded `hash(galaxy_seed + system_id + "/locations")`; a kind's own RNG is seeded
`hash(galaxy_seed + system_id + "/kind/" + kind id)` and also rolls `chance`. A new kind with a
higher `order` than every existing kind, or any `random` kind, never changes existing locations.
**Bodies and sites (2026-11-30).** A site anchored to a body (`at_planet`, `at_station`,
`at_moon`) rolls `chance` (and any future draw) on its body's RNG, seeded
`hash(galaxy_seed + system_id + "/body/" + i)` (moon: `+ "/" + j`), in kind order. A new body
kind then changes only that body's sites. Sites with no body (`near_star`, `along_belt`,
`random`) keep the rules above.
Map order: `near_star` kinds, then per planet (its `at_planet` location before its `at_station`
and `at_moon` locations), then `along_belt`, then `random`; inside each group by `order`, then generation order.
Then each location gets its kind's `spawn_tables`, authored `spawn_zones` attach to the nearest
location, and the backdrop and entry points are set.

Generation is deterministic from `galaxy_seed + system_id`. Location local ids are stable
(`station_<n>`, `belt_<n>`, `planet_<n>`, `arrival`, `site_<n>`), so the same seed always
produces the same `id` values. Check: `test/LocationKindCheck.tscn` (headless) compares the
generated locations of 21 systems with `test/location_golden.txt` and runs a throwaway `random`
kind (Q1: identical output to the pre-Q1 code, 334 locations).

### 5.2 Hand-authored locations

A hand-authored location is `content/locations/<folder>/location.tres` holding one
`LocationDefinition`. `ContentRegistry` discovers it like other content. If its `id` equals a
generated id, the authored definition replaces the generated one. Otherwise it is added to its
`system_id`. If `entry_points` is empty, the generator adds four entry points on a ring at
5 % of the radius (`entry_ring_fraction`, §4.2), so ships arrive near the content.

**Authored locations never change seeded generation (user decision 2026-11-24).** The
generator never reads authored locations. `LocationDirectory` merges them after generation
with no RNG draws, so the same seed gives the same generated ids and contents with or without
authored content. Instance spawns use a per-location seed (`hash(galaxy_seed + location id)`),
so they do not shift either. Check: `test/LocationSeedCheck.tscn` (headless) builds each
system with authored locations hidden and shown and compares every generated definition.
**Backdrop layout (2026-12-01, §4.7):** a free authored site (empty `owner_body`) inside an
Exclusion Zone is pushed out to the zone edge (warning), and every authored backdrop is rebuilt
from the laid-out manifest. Authored `spawn_zones` in sol_start name their `location` (the
layout moved every map position).

### 5.3 Contents of an instance

- **Physics entities:** ships, asteroids, debris, station collision. Counted against the budget (§7).
- **Backdrop:** `LocationBackdrop` (§4.5): star lights, nebula, star body, planet, debris layers,
  built from `backdrop` and the kind. Visual only. No collision, no physics, no exclusion zone,
  no star fire wall (removed Q2), no gameplay signals.
- **Planets are static** (N-05). There is no orbital drift in this revision.
- No star exclusion zone exists in any location. The `exclusion_zone_*` signals are deleted in P3.

### 5.4 Instance lifecycle

```
DORMANT ──first ship or player enters──▶ ACTIVE ──last player leaves──▶ SLEEPING
   ▲                                       ▲                              │
   │                                       └──── a player enters ─────────┤
   └──────────────── sleep_timeout_sec elapses (N-04) ◀───────────────────┘
```

| State | Physics / AI | Memory | Rendering |
|---|---|---|---|
| `DORMANT` | None | Freed. Definition only | None |
| `ACTIVE` | Running | Kept | Only if it is the shown instance on this machine |
| `SLEEPING` | Paused (`SubViewport` process mode disabled, physics space inactive) | Kept | Off |

- **Activation** (`DORMANT → ACTIVE`): create the instance, run the spawn tables from a seed
  derived from `galaxy_seed + location id`, then place the arriving ship.
- **Wake** (`SLEEPING → ACTIVE`): resume processing. Entity state is as it was when it slept.
- **Free** (`SLEEPING → DORMANT`): free the instance. The next activation regenerates it.
  Player-owned objects left in a location are lost on free in this revision; save logic is a
  later spec (N-04).
- Only players keep an instance `ACTIVE`. AI ships alone do not. From P6 the server tracks the
  instance of every peer (`PlayerRecord.bus`): it wakes an instance when a peer enters it and
  puts it to sleep when its last peer leaves, so every occupied location runs (Option A). An
  instance nobody ever occupied keeps the state it was given (test scenes set it by hand).
  Showing an instance on a machine no longer changes its state. (`test/InstanceIsolationTest`
  keeps a second instance active by hand to stand in for a second player before P6.)

### 5.5 Mode support

Pilot and Tactical modes work inside one instance as they do now. Tactical mode never shows
another instance. The physics-sleep-by-LOD rule from `system-solar_system.md §6.7` is not
carried over in this revision.

---

## 6. Boundary (N-02, revised 2026-11-24)

The playable area is a circle of `radius` (default 100 km) around the location origin on the XZ
plane. There is no wall and no push-back. Ships can drift out, and drifting too far is fatal.

- Inside `radius`: no effect. The camera follows the ship normally.
- Between `radius` and `radius + lost_margin` (the outer zone, 100–110 km at default):
  - The camera stops following. It stays on the `radius` circle, at the point nearest the ship
    (camera rule, see system-camera spec). Losing the camera is the player's severe warning.
  - The HUD shows an edge arrow toward the ship with the distance to `radius + lost_margin`.
  - `location_boundary_warning(ship, distance_outside)` is emitted at most once per second.
- Past `radius + lost_margin`: the ship is **lost**. `LocationBoundary` calls the normal death
  path (`apply_damage` to destruction, cause `"lost"`), so loot, fleet and respawn rules are the same
  as for any destroyed ship. This applies to AI and fleet ships too.
- Projectiles past `radius + lost_margin` are despawned. **P3:** not done explicitly. Every
  projectile has a lifetime of a few seconds (dumb: `lifetime`, guided: `fuel`), so one that
  leaves the area expires within that time. The explicit check moves into the per-instance
  `ProjectileManager` in P4, where the pool can read its own instance radius.
- Loss: `LocationBoundary` sets the meta `death_cause = "lost"` on the ship, calls
  `apply_damage(hull_hp + shield_hp)`, and emits `ship_destroyed` (the same signal
  `DamageResolver` emits for a weapon kill).
- The boundary is visual on the client: a faint ring at `radius`, shown when the player ship is
  within 10 % of it (ring tunables in `LocationsConfig`).
- Content (spawn tables, stations, arrival points) stays inside `radius`.

---

## 7. Entity Budget (D8)

| Budget | Default | Counted |
|---|---|---|
| Physics entities | 1000 | Every `RigidBody3D` in the instance (ships, asteroids, debris, station collision). Projectiles excluded |
| Active ships | 250 | Ships with an `AIController` or a player owner |

Spawn tables stop spawning when a budget is reached and log a warning once per activation.
`Debris` fragments are visual `Node3D`s (no `RigidBody3D`), so they are not counted and need no replacement rule. The budgets are
targets; P7 measures them and records the result in `docs/decisions_log.md`.

**P7 result (2026-11-25): D8 confirmed, defaults unchanged.** `test/StressTest.tscn`: 250 AI ships in two
sides attacking each other + 750 asteroids (1000 physics entities) in one location, Apple M4 Pro,
exported release dedicated server, headless. Server ms per physics frame (scripts + Jolt step, mean of
5 s windows, t = 20–70 s): 4.2 ms with 1 remote client, 5.5 ms with 3 (budget 16.7 ms at 60 Hz).
Bandwidth ≈ 180 kB/s (1.5 Mbps) per client, peaks ≈ 300 kB/s; 4 clients ≈ 5.8 Mbps upload
(R2 limit 10 Mbps). Client (windowed, vsync off) 115–118 fps with 1000 replicas. Limits found:
AI detection volumes must not see every body (system-ai_behavior.md §9; Jolt step was 11–14 ms
before the fix), and dumb-projectile collision sweeps cost ≈ 4 µs per projectile, so the opening
volley of 250 ships (3000–4000 projectiles) costs 13–16 ms for a few seconds. Full table in
`system-netcode.md` §13.

---

## 8. Signals

| Signal | Scope | Emitted By | Listened By |
|---|---|---|---|
| `system_map_toggled(open: bool)` | G | SystemMap UI | InputManager, GameCamera, HUD |
| `request_warp(location_id: StringName)` | G→I | SystemMap UI, galaxy-map flow | LocationManager |
| `shown_location_changed(location_id: StringName)` | G | LocationManager (`_show`, client view) | HUD, Radar, GameCamera, StarField (sets `current_system`), Backdrop, EffectsService |
| `location_boundary_warning(ship: Node, distance_outside: float)` | I+M(owner) | LocationBoundary | HUD |

**System map UI (P3, redrawn Q3):** the `toggle_system_map` action (key Y; it replaces the P2
`warp_initiate` key) opens and closes it in Pilot and Tactical mode, instantly. It is a window
over the game, `UITokens.MAP_WINDOW_FRACTION` (80 %) of the screen. Left: the drawn map
(`SystemMapView`); right: the location list. Travel needs a button (user, 2026-12-02): a list
row shows a WARP button while the mouse is on the row or the location is selected. One click on
WARP emits `request_warp(id)` and closes the map. A click on a row or a map dot only selects the
location. The current location has no WARP button.

The drawn map shows, scaled to fit the outermost body or location:
- the star(s) at their manifest position (`position_offset`; a binary shows both);
- one circle per planet orbit (`orbit_radius`), and a wide ring per belt (`inner_radius` to
  `outer_radius`);
- one dot per location at `system_position`; the current location has a ring. A dot shows its name only
  while the mouse is on the dot or on its list row (user, 2026-12-02); a click on it selects the
  location. The selected dot is larger.

Body data comes from `LocationDirectory.bodies_of(system_id)` (stars, planets, belts of the
generator manifest or authored `SystemData`), cached with the locations: no generation per frame.
Overlay API for later phases (Q4 transit marker, flip point, route): `SystemMapView.set_overlay(key,
map_points, color, label)` / `clear_overlay(key)`. One point draws a marker, two or more draw a
polyline; points are system-map coordinates (`Vector3`, Y = 0). `map_to_view()` converts.
While the player ship is charging, the map shows a Cancel button (`request_warp(&"")`).
Y also works while the galaxy map is open: it returns to Pilot and opens the system map. The
map screen carries the SYSTEM / GALAXY view switch (`system-galaxy_map.md §4.1`, user
decision 2026-11-24). Tab stays the Pilot ↔ Tactical toggle. Esc closes.

Warp-transition signals are in `system-warp_transition.md §6`. All are listed in
`system-game_event_bus/system-game_event_bus.md`.

---

## 9. Performance Instrumentation

| Metric | Trigger |
|---|---|
| `LocationManager.activate` | Wraps instance creation and spawn-table execution |
| `LocationManager.deactivate` | Wraps sleep and free |
| `LocationManager.active_instances` | Set on every state change |
| `LocationManager.sleeping_instances` | Set on every state change |
| `LocationManager.entity_count` | Physics entities in the shown instance, set once per second |
| `LocationManager.ship_count` | Active ships in the shown instance, set once per second |

`LocationManager.entity_count` counts the shown registry's `ship` and `asteroid` kinds;
`LocationManager.ship_count` counts its `ship` kind (every ship has an `AIController`).
Both are shown in
`PerformanceOverlay` (P3 exit criterion). Removed in P3: `ChunkStreamer.load`,
`ChunkStreamer.unload`, `ChunkStreamer.loaded_chunks`, `SolarSystem.orbit_update`,
`SolarSystem.origin_shift`, and (with the `SolarSystem` node) `SolarSystem.generate`,
`SolarSystem.planet_count`, `SolarSystem.belt_count`, `SolarSystem.station_count`.

Expected: `LocationManager.activate` under 50 ms for a full-budget belt (hidden by the warp
effect). A sleeping instance costs about 0 ms per frame.

---

## 10. Files

```
core/resources/LocationDefinition.gd     new (P3)
core/resources/LocationsConfig.gd        new (P3)
data/world_config.tres                   + locations: LocationsConfig; chunk fields removed (P3)
gameplay/world/LocationManager.gd        new (P3)
gameplay/world/LocationInstance.gd       new (P3): instance root, state, backdrop build
gameplay/world/LocationDirectory.gd      new (P3): static definition cache (client + server)
gameplay/world/LocationSpawner.gd        new (P3): spawn-table execution (also used by test scenes)
gameplay/world/LocationBoundary.gd       new (P3)
ui/pilot/BoundaryIndicator.gd            new (P3): edge arrow + boundary ring (client)
gameplay/world/SolarSystem.gd            deleted (P3): replaced by the per-instance backdrop
gameplay/world/SolarSystemGenerator.gd   + location output (P3)
ui/system_map/SystemMap.tscn/.gd         new (P3), window + list (Q3)
ui/system_map/SystemMapView.gd           new (Q3): drawn map, dot click, overlay API
content/locations/<folder>/location.tres hand-authored locations (P3)
core/resources/LocationKind.gd           new (Q1): location kind resource (§4.6)
core/resources/LocationBackgroundLayer.gd new (Q1): background layer schema (§4.6)
content/location_kinds/<id>/kind.tres    location kinds (Q1); background layers (Q2)
gameplay/world/LocationBackdrop.gd       new (Q2): star lights + background layer strategies (§4.5)
gameplay/world/backdrop_nebula.gdshader  new (Q2)
gameplay/world/SystemSky.gd             new (2026-11-30, §4.7)
core/resources/SystemSkyConfig.gd       new (2026-11-30, §4.7)
gameplay/world/backdrop_debris.gdshader  new (Q2): camera-wrapped asteroid backdrop
test/BackdropCheck.tscn/.gd              new (Q2): headless light / layer rules check
gameplay/world/Star.gd/.tscn, star_fire_wall.gdshader  deleted (Q2): star is light + background only
test/LocationKindCheck.tscn/.gd          new (Q1): golden generation check + random-kind check
gameplay/world/ChunkStreamer.gd          deleted (P3)
gameplay/world/OriginShifter.gd          deleted (P3)
```

---

## 11. Dependencies

- `ContentRegistry` (hand-authored location discovery).
- `SolarSystemGenerator` (generated definitions).
- `system-warp_transition.md` (moving ships between instances).
- `system-netcode/system-instance_isolation.md` (`LocationInstance`, buses, registry). Before P4,
  P3 runs one instance in the main world.

---

## 12. Assumptions

- A 100 km radius with content grouped near the centre gives enough room. P3 play-testing
  confirms it. Float32 precision at 110 km is about 1 cm, which is acceptable.
- Spawn tables at full budget generate in under one warp effect duration.
- Static planets are acceptable for this revision (N-05).

---

## 13. Success Criteria

Ticked (R2, C-26): passed in LocationWarpTest / LocationSeedCheck runs (2026-11-28).

- [x] `sol_start` has at least 3 locations; the player warps between them (P3 exit).
- [x] The player jumps to a second system and appears at its arrival location (P3 exit).
- [ ] Same seed gives identical location ids and contents.
- [ ] A new `content/locations/<folder>/location.tres` appears on the system map with no code change.
- [x] Past `radius` the camera holds on the circle and the edge arrow shows; past
  `radius + lost_margin` the ship is destroyed with cause `"lost"`.
- [ ] Budget counters are visible in `PerformanceOverlay`.
- [x] No chunk code, chunk config, or `Vector2i` grid remains (P3 exit).
- [x] An empty instance sleeps, then frees after `sleep_timeout_sec`.
