extends Resource
class_name GalaxyMapConfig

## Typed configuration for the 3D galactic map scene (camera, LOD, billboards)

@export var galaxy_scale: float = 100.0
@export var billboard_pixel_size: float = 0.5
@export var billboard_dist_ref: float = 500.0
@export var billboard_scale_min: float = 0.5
@export var billboard_scale_max: float = 5.0
@export var billboard_scale_factor: float = 1.0
@export var billboard_core_size: float = 0.08
@export var billboard_core_intensity: float = 1.5
@export var billboard_halo_strength: float = 0.5
@export var mesh_star_radius: float = 0.5
@export var lod_mesh_distance: float = 10.0
@export var lod_fade_range: float = 40.0
@export var overview_height: float = 400.0
@export var camera_rotation_speed: float = 0.003
@export var star_spawn_check_interval: float = 0.25
@export var proc_field_cell_size: float = 800.0
@export var proc_field_sphere_radius: float = 8000.0
@export var free_flight_speed: float = 10.0
@export var free_flight_fast_multiplier: float = 4.0
@export var pan_speed: float = 1.2
@export var focus_orbit_speed: float = 1.0
@export var focus_zoom_speed: float = 120.0
@export var focus_distance_min: float = 15.0
@export var focus_distance_max: float = 600.0
@export var focus_default_distance: float = 100.0
