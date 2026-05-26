extends Resource
class_name AIProfile

## Typed resource for AI behavior profiles. Replaces raw JSON ai_profiles.

@export var id: String = ""
@export var display_name: String = ""

# ─── Detection & Engagement ───────────────────────────────────────────────────
@export var detection_range: float = 800.0
@export var leash_range: float = 1500.0
@export var engage_distance: float = 500.0
@export var preferred_engage_distance: float = 350.0

# ─── Navigation ─────────────────────────────────────────────────────────────────
@export var arrival_distance: float = 25.0
@export var brake_safety_margin: float = 1.25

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
