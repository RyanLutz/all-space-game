# World Configuration

`world_config.tres` drives world generation, environment tuning, and the galaxy map for the **All Space** combat MVP.

## File Layout

| File | Contents |
|------|----------|
| `world_config.tres` | Top-level wiring. References the three galaxy sub-configs below plus asteroid, debris, orchestrator, and solar system blocks. |
| `galaxy_data_config.tres` | **GalaxyDataConfig** — what the galaxy *is*: seed, system count, zones, star types, nebulae, warp ranges. |
| `galaxy_scene_config.tres` | **GalaxySceneConfig** — how it is *presented*: scale, billboards, mesh/SDF LOD, procedural backdrop. |
| `galaxy_camera_config.tres` | **GalaxyMapCameraConfig** — map-mode interaction: camera speeds, zoom, orbit, focus. |

**Editing values:** Open the relevant `.tres` file directly in the Godot inspector. External `.tres` files persist inspector edits reliably; embedded sub-resources do not.

---

## Table of Contents

- [Chunk Streaming](#chunk-streaming)
- [Asteroid Fields](#asteroid-fields)
- [AI Spawn Points](#ai-spawn-points)
- [Debris](#debris)
- [Galaxy Data](#galaxy-data)
- [Galaxy Scene](#galaxy-scene)
- [Galaxy Map Camera](#galaxy-map-camera)
- [Solar System](#solar-system)
- [Orchestrator](#orchestrator)

---

## Chunk Streaming

Controls how the `ChunkStreamer` divides the world and loads content around the player.

| Key | Type | Description |
|-----|------|-------------|
| `chunk_size` | float | Width/height of a world chunk in meters. |
| `load_radius` | int | Number of chunks to load around the current chunk. |

---

## Asteroid Fields

Procedural asteroid field parameters for each chunk.

| Key | Type | Description |
|-----|------|-------------|
| `max_fields_per_chunk` | int | Maximum asteroid fields generated per chunk. |
| `field_radius_min` | float | Minimum radius of a field (meters). |
| `field_radius_max` | float | Maximum radius of a field (meters). |
| `asteroids_per_field_min` | int | Minimum asteroids in a field. |
| `asteroids_per_field_max` | int | Maximum asteroids in a field. |
| `size_weights` | object | Probability weights for asteroid sizes: `small`, `medium`, `large`. |

### Asteroid Stats

Health and visual scale per size class.

| Size | `asteroid_hp` | `asteroid_scale` |
|------|--------------|------------------|
| small | 40.0 | 0.6 |
| medium | 100.0 | 1.0 |
| large | 250.0 | 1.8 |

---

## AI Spawn Points

Limits and placement rules for hostile AI.

| Key | Type | Description |
|-----|------|-------------|
| `max_per_chunk` | int | Maximum AI spawn points per chunk. |
| `min_distance_from_center` | float | Minimum distance from chunk center (meters). |

---

## Debris

Combat debris (e.g., destroyed ship parts).

| Key | Type | Description |
|-----|------|-------------|
| `count_min` | int | Minimum debris pieces spawned. |
| `count_max` | int | Maximum debris pieces spawned. |
| `lifetime` | float | Seconds before debris despawns. |
| `speed_min` | float | Minimum drift speed (m/s). |
| `speed_max` | float | Maximum drift speed (m/s). |

---

## Galaxy Data

Settings for the `StarField` autoload — procedural galaxy catalog, nebulae, and warp travel.
Every star in the catalog is a visitable system.

### Galaxy Shape

| Key | Type | Description |
|-----|------|-------------|
| `galaxy_seed` | int | RNG seed for deterministic galaxy generation. |
| `system_count` | int | Total generated star systems. |
| `galaxy_radius` | float | Galaxy radius in meters. |

### Zones

Define the density distribution of the galaxy.

- **`zone_core_center`** — Dense central bulge.
- **`zone_core_outer`** — Outer bulge with falloff.
- **`zone_arms`** — Spiral arms.
- **`zone_disc`** — Flat outer disc.
- **`zone_overlap_pct`** | int | Percentage overlap between zones for smooth blending.

### Colors

- **`color_core`** / `color_outer` — RGB gradients for galactic regions.
- **`color_variation`** — Random tint variation (0-1).

### Nebulae

| Key | Type | Description |
|-----|------|-------------|
| `nebula_count` | int | Number of nebula clouds. |
| `nebula_radius_min` / `max` | float | Size range of nebulae. |
| `nebula_colors` | array | List of RGB color presets for nebulae. |

### Warp Travel

| Key | Type | Description |
|-----|------|-------------|
| `warp_range_min` | float | Minimum warp jump distance. |
| `warp_range_max` | float | Maximum warp jump distance. |

### Star Types

Weights and visual properties for generated stars.

| Type | Weight | Color | Brightness | Apparent Size |
|------|--------|-------|------------|---------------|
| red_dwarf | 0.60 | [1.0, 0.3, 0.1] | 0.35 | 1.5 |
| yellow_dwarf | 0.25 | [1.0, 0.9, 0.5] | 0.70 | 2.0 |
| blue_giant | 0.08 | [0.5, 0.7, 1.0] | 1.40 | 3.5 |
| neutron_star | 0.05 | [0.8, 0.9, 1.0] | 0.90 | 1.2 |
| white_dwarf | 0.02 | [0.95, 0.97, 1.0] | 0.50 | 1.5 |

---

## Galaxy Scene

3D galaxy scene presentation — coordinate mapping, billboards, mesh/SDF LOD, and procedural backdrop.
Applies in ALL game modes.

| Key | Type | Description |
|-----|------|-------------|
| `galaxy_scale` | float | Visual scale of the galaxy model (data units → world units). |
| `billboard_pixel_size` | float | Base pixel size for star billboards. |
| `billboard_dist_ref` | float | Distance reference for billboard scaling. |
| `billboard_scale_min` / `max` | float | Billboard scale clamp. |
| `billboard_scale_factor` | float | Global billboard scale multiplier. |
| `billboard_core_size` | float | Core glow size in billboard shader. |
| `billboard_core_intensity` | float | Core brightness multiplier. |
| `billboard_halo_strength` | float | Halo glow strength. |
| `mesh_star_radius` | float | Radius of 3D star meshes (close LOD tier). |
| `lod_distance` | float | Distance at which close-detail representation begins. |
| `lod_fade_range` | float | Distance over which LOD crossfades. |
| `spawn_check_interval` | float | Seconds between star spawn checks. |
| `proc_field_cell_size` | float | Size of procedural backdrop field cells. |
| `proc_field_sphere_radius` | float | Radius of procedural backdrop influence sphere. |

---

## Galaxy Map Camera

Camera behavior and player interaction in galaxy map mode only.

| Key | Type | Description |
|-----|------|-------------|
| `overview_height` | float | Default camera height in overview mode. |
| `camera_rotation_speed` | float | Mouse drag rotation speed. |
| `free_flight_speed` | float | Camera free-flight base speed. |
| `free_flight_fast_multiplier` | float | Speed multiplier when holding "fast" input. |
| `pan_speed` | float | Pan drag speed. |
| `focus_orbit_speed` | float | Orbit speed around a focused star. |
| `focus_zoom_speed` | float | Zoom speed when focusing. |
| `focus_distance_min` / `max` | float | Zoom clamp distances. |
| `focus_default_distance` | float | Default camera distance on focus. |

---

## Solar System

Runtime solar system behavior.

| Key | Type | Description |
|-----|------|-------------|
| `origin_shift_threshold` | float | Distance at which the world origin is re-centered. |
| `physics_bodies_group` | string | Godot node group for physics bodies. |
| `icon_lod_distance` | float | Distance at which icons switch to LOD. |
| `warp_key` | string | Input action name for warp activation. |

---

## Orchestrator

Game start / spawn sequencing.

| Key | Type | Description |
|-----|------|-------------|
| `starting_system_id` | string | ID of the initial solar system. |
| `player_ship_class` | string | Default ship class key. |
| `player_ship_variant` | string | Default ship variant key. |
| `player_faction` | string | Player's starting faction. |
| `entry_distance` | float | Spawn distance from system center. |
| `exit_thrust_duration` | float | Seconds of thrust before warp exit. |
| `fly_in_duration` | float | Duration of the entry fly-in animation. |
| `fade_duration` | float | Seconds for screen fade transitions. |
| `cinematic_thrust_fraction` | float | Thrust level during cinematic sequences. |
| `fly_in_thrust_fraction` | float | Thrust level during fly-in. |

---

## Notes

- All distances are in **meters** unless noted otherwise.
- All times are in **seconds**.
- Colors are given as `[R, G, B]` floats (0-1 range).
