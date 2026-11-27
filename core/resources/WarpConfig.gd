extends Resource
class_name WarpConfig

## Warp transition tunables (system-warp_transition.md §6). Referenced from
## world_config.tres as `warp`. Per-ship `warp` stats override the first three.

@export_group("Charge")
@export var charge_time: float = 2.5
@export var charge_energy_rate: float = 15.0
## A single hit above this cancels a charge.
@export var interrupt_damage: float = 20.0
## Taking or dealing damage within this many seconds blocks a warp request.
@export var combat_lock_sec: float = 5.0

@export_group("Travel")
## In-system: t = sec_per_au × sqrt(map distance / map_units_per_au), at least min_travel_sec (Q4).
@export var sec_per_au: float = 5.0
@export var map_units_per_au: float = 10000.0
@export var min_travel_sec: float = 2.0
@export var jump_min_sec: float = 8.0
@export var jump_max_sec: float = 30.0

@export_group("Arrival")
@export var entry_scatter: float = 300.0
@export var entry_clearance: float = 150.0
## Escort-queue ships this close to the owner at charge completion warp with it.
@export var escort_warp_radius: float = 3000.0

@export_group("Streak view (client, in-system warp)")
@export var streak_count: int = 260
@export var streak_color: Color = Color(0.75, 0.88, 1.0, 1.0)
## HDR multiplier on the streak colour (glow).
@export var streak_energy: float = 4.0
@export var streak_width: float = 1.5
## Streak length = streak_min_length + view speed × streak_length_per_speed.
@export var streak_min_length: float = 2.0
@export var streak_length_per_speed: float = 0.06
## View speed (m/s in the streak view) = streak_speed_scale × sqrt(map speed in units/s).
@export var streak_speed_scale: float = 20.0
## Streaks fill a box around the fleet: half-width = camera height × streak_field_scale,
## depth below the ships = camera height × streak_depth_scale.
@export var streak_field_scale: float = 2.5
@export var streak_depth_scale: float = 1.0
## Camera height = max(camera_min_height, formation radius × camera_frame_factor).
@export var camera_min_height: float = 60.0
@export var camera_frame_factor: float = 2.2
## Added to the formation radius for the hull size of the outer ships.
@export var camera_ship_radius: float = 15.0
@export var camera_pitch_deg: float = 60.0
## Seconds for the 180° flip (and for turning onto a new course after a retarget).
@export var flip_sec: float = 1.2
@export var fade_in_sec: float = 0.4
@export var arrival_fade_sec: float = 0.8
