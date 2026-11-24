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
@export var belt_locations_min: int = 1
@export var belt_locations_max: int = 3
## Arrival location distance from the star on the system map.
@export var arrival_min_star_clearance: float = 8000.0
## Generated entry points sit on a ring at radius × this fraction.
@export var entry_ring_fraction: float = 0.5
## Authored spawn_zones attach to the nearest location; local offset is clamped to this.
@export var spawn_zone_max_offset: float = 3000.0
## Distance from a planet's map position to its planet_orbit / station location.
@export var planet_location_offset: float = 2500.0
## kind (String) → Array of spawn-table entries added to every generated location of that kind.
@export var default_spawn_tables: Dictionary = {}
