extends Resource
class_name LocationsConfig

## Location tunables (system-locations.md §4.2). Referenced from world_config.tres as `locations`.

@export_group("Boundary")
## Playable radius (world units) when a definition gives 0.
@export var default_radius: float = 100000.0
## Clamp for generated and authored radii.
@export var max_radius: float = 100000.0
## Distance past radius at which a ship is lost.
@export var lost_margin: float = 10000.0
## Minimum seconds between location_boundary_warning emits per ship.
@export var boundary_warning_interval_sec: float = 1.0
## The boundary ring shows when the player is within this fraction of radius from it.
@export var ring_show_fraction: float = 0.1
@export var ring_color: Color = Color(0.4, 0.85, 1.0, 0.35)

@export_group("Lifecycle")
## Seconds an empty instance sleeps before it is freed (N-04).
@export var sleep_timeout_sec: float = 300.0

@export_group("Budget")
@export var max_physics_entities: int = 1000
@export var max_active_ships: int = 250
@export var budget_report_interval_sec: float = 1.0

@export_group("Generation")
# Per-kind generation rules and spawn tables: content/location_kinds/<id>/kind.tres (§4.6).
## Generated entry points sit on a ring at radius × this fraction.
@export var entry_ring_fraction: float = 0.05
## Authored spawn_zones attach to the nearest location; local offset is clamped to this.
@export var spawn_zone_max_offset: float = 3000.0

@export_group("Star light")
# One DirectionalLight3D per star in each location (system-locations.md §4.5).
## Map distance (units) inside which a star gives full light; inverse-square beyond it.
@export var light_reference_distance: float = 12000.0
## Light never falls below this fraction of full.
@export_range(0.0, 1.0) var light_floor: float = 0.25
## Multiplies each manifest star's light_energy.
@export var light_energy_scale: float = 1.0
## Light comes from at least this elevation above the play plane (a kind may override it).
@export_range(0.0, 89.0) var light_min_elevation_deg: float = 35.0
## Light colour per manifest star_type (catalog systems use the catalog type colour for star 0).
@export var star_light_colors: Dictionary = {}
## Mix of the star colour toward white, so tinted light keeps ships readable.
@export_range(0.0, 1.0) var light_color_white_mix: float = 0.4

@export_group("Sky bodies")
# Planets and moons every location sees from its map position (system-locations.md §4.5).
## Size factor in the apparent radius atan(scale × visual_radius / map distance).
@export var sky_body_scale: float = 2.5
## Bodies smaller than this apparent radius are not shown.
@export var sky_body_min_angular_radius_deg: float = 2.0
@export var sky_body_max_angular_radius_deg: float = 40.0
## Most bodies shown per location (largest first).
@export var sky_body_max_count: int = 3
## Sky sphere distance of the farthest shown body.
@export var sky_body_distance: float = 600000.0
## The largest body sits at distance × (1 − spread): nearer bodies draw over farther ones.
@export_range(0.0, 0.9) var sky_body_depth_spread: float = 0.3
## Angle from the frame centre toward the body's map yaw (sky sphere rule).
@export var sky_body_offset_deg: float = 22.0
## Root rotation: 0 = world (like the stars), 1 = camera (§4.5).
@export_range(0.0, 1.0) var sky_body_tilt_follow: float = 0.5
