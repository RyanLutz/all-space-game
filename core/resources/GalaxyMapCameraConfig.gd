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

# ── Transition tuning (feature_spec-pilot_galaxy_transition.md §4, §10) ──────────
@export_group("Transition")
## Pilot ↔ galaxy-map zoom-out/zoom-in (ascent/descent) duration, in seconds.
## This is the overall transition speed.
@export var transition_duration: float = 2.5
## Sun ↔ galaxy-star crossfade duration, in seconds. The fade runs in the first
## (enter) / last (exit) `crossfade_duration` seconds of the transition. Keep ≤
## transition_duration.
@export var crossfade_duration: float = 0.6

# ── Pilot offset + map interaction (feature_spec-pilot_galaxy_transition.md §4) ──
@export_group("Pilot & Map Interaction")
## Tiny height above the play plane (along the tilted up-axis) where the current
## system's galaxy-map star is anchored, in world units. Makes the galaxy star sit
## just over the sun so the crossfade lands them in the same spot. See §6.
@export var pilot_offset_distance: float = 50.0
## Maximum random tilt magnitude (degrees) for the per-system visual tilt. 0 disables tilt.
@export var system_tilt_max_degrees: float = 20.0
## Translation speed when the player drags the container on its XZ plane.
@export var container_drag_speed: float = 1.0
## Yaw speed when the player rotates the container.
@export var container_rotation_speed: float = 0.005
## Container Y-translation step (fraction of current distance) per scroll notch.
@export var container_zoom_speed: float = 0.1
## Closest the container may sit below the fixed camera (Y clamp).
@export var container_zoom_min: float = 50.0
## Farthest the container may sit below the fixed camera (Y clamp).
@export var container_zoom_max: float = 10000.0
## Momentum decay rate (1/seconds; higher = faster stop). Applied to translation
## and rotation independently after input ends: velocity *= exp(-damping * delta).
@export var container_drag_damping: float = 4.0
