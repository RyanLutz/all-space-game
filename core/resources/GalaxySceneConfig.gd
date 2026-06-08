extends Resource
class_name GalaxySceneConfig

## Typed configuration for the 3D galaxy scene presentation.
## Bridges galaxy data units to world units and controls all visual parameters.
## Applies in ALL game modes (pilot, tactical, galaxy map).

# ─── Coordinate mapping ───────────────────────────────────────────────────────
@export var galaxy_scale: float = 100.0

# ─── Billboard field ──────────────────────────────────────────────────────────
@export var billboard_pixel_size: float = 0.5
@export var billboard_dist_ref: float = 500.0
@export var billboard_scale_min: float = 0.5
@export var billboard_scale_max: float = 5.0
@export var billboard_scale_factor: float = 1.0
@export var billboard_core_size: float = 0.08
@export var billboard_core_intensity: float = 1.5
@export var billboard_halo_strength: float = 0.5

# ─── Mesh / SDF LOD tier ──────────────────────────────────────────────────────
@export var mesh_star_radius: float = 0.5
@export var lod_distance: float = 10.0
@export var lod_fade_range: float = 40.0
@export var spawn_check_interval: float = 0.25

# ─── Procedural backdrop field (pilot/tactical mode) ──────────────────────────
@export var proc_field_cell_size: float = 800.0
@export var proc_field_sphere_radius: float = 8000.0
