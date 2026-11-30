extends Resource
class_name WarpConfig

## Warp transition tunables (system-warp_transition.md §6). Referenced from
## world_config.tres as `warp`. Per-ship `warp` stats override the first three.

@export_group("Charge")
@export var charge_time: float = 2.5
@export var charge_energy_rate: float = 15.0
## Damage summed since the charge started (shield + hull) at or above this cancels it (F5).
@export var interrupt_damage: float = 20.0
## Taking or dealing damage within this many seconds blocks a warp request.
@export var combat_lock_sec: float = 5.0

@export_group("Travel")
## In-system: t = sec_per_au × sqrt(map distance / map_units_per_au), at least min_travel_sec (Q4).
@export var sec_per_au: float = 5.0
@export var map_units_per_au: float = 10000.0
@export var min_travel_sec: float = 2.0

@export_group("Jump (fold, Q5)")
## Jump charge = lerp(min, max, galaxy distance / destination warp_range). Distance changes only this.
@export var jump_charge_min_sec: float = 4.0
@export var jump_charge_max_sec: float = 10.0
## Departure → arrival = jump_flash_sec + jump_dark_sec (fixed).
@export var jump_flash_sec: float = 0.4
@export var jump_dark_sec: float = 2.5

@export_group("Arrival")
@export var entry_scatter: float = 300.0
@export var entry_clearance: float = 150.0
## Escort-queue ships this close to the owner at the warp request warp with it (set fixed at form-up).
@export var escort_warp_radius: float = 3000.0

@export_group("Forming up (server, before a warp)")
## Warp formation slots (system-warp_transition.md §2.5), escort-queue order. Lead-local offsets
## in the travel-heading frame: +X right, +Z behind. Escorts past the count keep their offset.
@export var form_up_slots: Array[Vector3] = [
	Vector3(-60, 0, 60), Vector3(60, 0, 60), Vector3(-120, 0, 120), Vector3(120, 0, 120),
	Vector3(-180, 0, 180), Vector3(180, 0, 180), Vector3(-240, 0, 240), Vector3(240, 0, 240)]
## In slot = within this many metres of it (more than the AI arrival_distance).
@export var form_up_slot_tolerance: float = 40.0
## Aligned = forward within this many degrees of the travel heading.
@export var form_up_align_deg: float = 12.0
## The warp goes anyway this many seconds after the request, with the same escorts.
@export var form_up_timeout_sec: float = 8.0

@export_group("Flown departure and arrival (server, physics-only rule)")
## After forming up and a full charge, the fleet burns forward on the heading this long, then departs.
@export var departure_burn_sec: float = 1.5
## Exit speed on arrival (m/s), capped by the slowest fleet ship's top speed.
@export var arrival_speed: float = 150.0
## The arrival brake ends below this lead speed (m/s), or after form_up_timeout_sec.
@export var arrival_stop_speed: float = 2.0
## Brake thrust = forward speed / (accel × this), clamped to 1: smaller = harder to the end.
@export var arrival_brake_response_sec: float = 0.3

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
@export var camera_fov: float = 60.0
@export var camera_far: float = 20000.0
## Streak view lighting (its own World3D). Star lights follow the fleet's map position (§2.2).
@export var view_ambient_color: Color = Color(0.4, 0.45, 0.6)
@export var view_ambient_energy: float = 0.4
@export var view_glow_intensity: float = 1.0
@export var view_glow_bloom: float = 0.1
## Seconds between star light updates during a transit.
@export var light_update_sec: float = 0.1
## Seconds for a 180° turn onto a new course after a retarget (ships never flip to brake).
@export var turn_sec: float = 1.2
## Streak view start fade; 0 = hard cut (§2.2, camera matched instead).
@export var fade_in_sec: float = 0.0
## Fold (jump) arrival: black fades out over this.
@export var arrival_fade_sec: float = 0.8
## Streak view arrival fade; 0 = hard cut.
@export var streak_arrival_fade_sec: float = 0.0
## Seconds the view camera blends from the shown camera pose to the framing pose (and back
## before arrival). Each capped to half the transit.
@export var camera_blend_sec: float = 1.0
## Streak speed (view units/s) at which streaks reach full energy; dark at rest (cuts).
@export var streak_dim_speed: float = 150.0
## Sky bodies (planet, star_body) of both ends in the streak view (§2.2): seconds the departure
## set takes to leave and the destination set takes to arrive (each capped to half the transit).
@export var sky_approach_sec: float = 2.5
## How far off its place a sky body starts (destination) or ends (departure), in tangent units.
@export var sky_entry_offset: float = 1.6
## Scale of a sky body at that far point (1 = its location size): emulates distance.
@export var sky_start_scale: float = 0.6

@export_group("Fold view (client, jump)")
@export var fold_glow_color: Color = Color(0.55, 0.8, 1.0, 1.0)
## HDR multiplier on the glow colour at full charge.
@export var fold_glow_energy: float = 6.0
## Glow halo radius at full charge, × the ship's radius.
@export var fold_glow_radius: float = 1.6
## Screen UV offset of the distortion ripple at full charge.
@export var fold_distortion_strength: float = 0.04
## Distortion disc radius, × the ship's radius.
@export var fold_distortion_radius: float = 4.0
## Seconds of the bright pop where a ship leaves (and of the fade on interrupt).
@export var fold_pop_sec: float = 0.35
@export var fold_flash_color: Color = Color(1, 1, 1, 1)
@export var arrival_ring_color: Color = Color(0.7, 0.88, 1.0, 1.0)
@export var arrival_ring_energy: float = 5.0
## Final ring radius (m) around the arriving player ship.
@export var arrival_ring_radius: float = 250.0
@export var arrival_ring_width: float = 20.0
@export var arrival_ring_sec: float = 1.4
