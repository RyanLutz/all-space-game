extends Resource
class_name StationConfig

## Global station tunables (system-stations.md §6.4): data/station_config.tres.

## Edge length of one grid cell (m).
@export var grid_unit: float = 50.0
@export var max_modules: int = 200
## Largest distance (cells) from the core, per axis.
@export var max_extent_cells: int = 40
## Station built by a `station` spawn entry that names no `station_id`.
@export var default_station_id: StringName = &"independent_station_a"
## Core module the builder starts a new station with (and Reset uses).
@export var default_core_id: StringName = &"independent_core_hub"
## Builder: a ghost snaps to an open socket within this many cells (system-stations.md §13.6).
@export var builder_snap_cells: int = 6

@export_group("Sites")
## Stations of one site lie within this distance of the site centre (m).
@export var site_cluster_radius_m: float = 2500.0
## Free space kept between two stations of a site (m).
@export var site_gap_m: float = 600.0
## Tries per module (and per station position) before the generator gives up.
@export var generation_try_limit: int = 40
## Module kit used when a location faction has no core of its own (system-stations.md §13.7).
@export var fallback_faction: StringName = &"independent"

@export_group("Weld")
@export var snap_tolerance_m: float = 2.0
@export var snap_tolerance_deg: float = 3.0
@export var snap_tolerance_speed: float = 1.0

@export_group("Wrecks")
@export var wreck_link_break_chance: float = 0.3
## Default chance that a module is destroyed (not damaged) in a derelict.
@export var wreck_destroyed_chance: float = 0.3
@export var wreck_scatter_speed: float = 6.0
@export var wreck_linear_drag: float = 0.4
@export var wreck_angular_drag: float = 0.4
@export var wreck_sleep_speed: float = 0.3
@export var wreck_sleep_sec: float = 3.0
@export var derelict_cluster_cap: int = 60

@export_group("Docking")
## Ordered ship size classes, small to large (system-docking.md §3.2).
@export var ship_size_order: Array[StringName] = [&"drone", &"shuttle", &"fighter", &"corvette", &"frigate", &"cruiser", &"capital"]
## Module functions that the services screen shows. Other functions are not services.
@export var service_functions: Array[StringName] = [&"landing", &"repair", &"refuel", &"market", &"storage", &"construction", &"ore_processing", &"manufacturing", &"survey"]
## A dock request is refused when the leader is farther than this from the station edge (nav_radius).
@export var dock_request_range_m: float = 10000.0
## The ship docks when it is this close to the hold point ...
@export var dock_tolerance_m: float = 10.0
## ... and slower than this (m/s).
@export var dock_tolerance_speed: float = 3.0
## A ship gets its lane only when it is this close to the lane mouth.
@export var lane_call_distance_m: float = 2000.0
## A lane holder that does not dock in this time is cancelled (timeout).
@export var lane_hold_timeout_sec: float = 300.0
## Lane mouth distance outside the station's nav circle.
@export var mouth_clearance_m: float = 100.0
## Distance between two wait points of a column.
@export var procession_spacing_m: float = 150.0
## Spawn speed of an undocked ship along the lane, out (capped by the ship's top speed).
@export var undock_exit_speed: float = 10.0
## No other ship may be this close to the exit point at the undock spawn.
@export var undock_exit_clearance_m: float = 40.0
## The undocked ship releases the lane at this distance from the exit point ...
@export var undock_clear_m: float = 300.0
## ... or after this time.
@export var undock_timeout_sec: float = 30.0
