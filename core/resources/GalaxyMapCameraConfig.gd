extends Resource
class_name GalaxyMapCameraConfig

## Typed configuration for camera behavior and player interaction in galaxy map mode only.

@export var camera_rotation_speed: float = 0.003
@export var cluster_view_distance: float = 40.0
@export var cluster_view_angle: float = 45.0
@export var free_flight_speed: float = 10.0
@export var free_flight_fast_multiplier: float = 4.0
@export var pan_speed: float = 1.2
@export var focus_orbit_speed: float = 1.0
@export var focus_zoom_speed: float = 120.0
@export var focus_distance_min: float = 15.0
@export var focus_distance_max: float = 600.0
@export var focus_default_distance: float = 100.0

@export_group("Transition")
@export var transition_duration: float = 0.8
@export var transition_bodies_fade_fraction: float = 0.5
