extends Resource
class_name AIProfile

## Typed resource for AI behavior profiles. Replaces raw JSON ai_profiles.

@export var id: String = ""
@export var display_name: String = ""

# ─── Detection & Engagement ───────────────────────────────────────────────────
@export var detection_range: float = 800.0
## Node groups this ship treats as targets (system-ai_behavior.md §3, §9).
@export var detection_groups: PackedStringArray = PackedStringArray(["player"])
@export var leash_range: float = 1500.0
@export var engage_distance: float = 500.0
@export var preferred_engage_distance: float = 350.0

# ─── Navigation ─────────────────────────────────────────────────────────────────
@export var arrival_distance: float = 25.0
@export var brake_safety_margin: float = 1.25
## Speed (m/s) below which a ship within arrival_distance has arrived (system-ai_pilot.md §7).
@export var arrival_speed: float = 3.0
## Seconds to correct a velocity error; also sets the final-approach slope (AIPilot).
@export var velocity_response_sec: float = 0.15
## Inside this distance of the target the nose turns to the goal facing and strafe is free.
@export var station_keep_distance: float = 60.0
## Dock lane drive-in (system-docking.md §11.1): the aim point sits this far ahead on the lane axis
## (m). A ship that is off the axis curves onto it; inside this distance the aim is the hold point.
@export var dock_lane_lead: float = 100.0

# ─── Wander ─────────────────────────────────────────────────────────────────────
@export var wander_radius: float = 600.0
@export var wander_thrust_fraction: float = 0.4
@export var wander_arrival_distance: float = 40.0
@export var wander_pause_min: float = 1.0
@export var wander_pause_max: float = 3.0

# ─── Thrust fractions ───────────────────────────────────────────────────────────
@export var pursue_thrust_fraction: float = 0.85
@export var autopilot_thrust_fraction: float = 0.85
@export var formation_thrust_fraction: float = 0.85
@export var engage_thrust_fraction: float = 0.7
@export var strafe_thrust_fraction: float = 0.3

# ─── Combat ─────────────────────────────────────────────────────────────────────
@export var fire_angle_threshold: float = 15.0
@export var aim_accuracy: float = 0.7
