extends Resource
class_name GameplayBalance

## Global gameplay balance tunables. Content designers can edit the exported
## values in default_balance.tres without recompiling.

# ─── Weapon Defaults ─────────────────────────────────────────────────────────
@export_group("Weapon Defaults")
@export var default_projectile_lifetime: float = 2.0
@export var default_component_damage_ratio: float = 0.1
@export var pulse_beam_duration: float = 0.08
@export var default_missile_turn_rate: float = 90.0
@export var default_missile_fuel: float = 4.0
@export var default_missile_lock_cone_degrees: float = 60.0
@export var default_missile_blast_radius: float = 80.0
## Steer point distance ahead of a missile with no target (dumb-fire continuation).
@export var missile_fallback_lead_distance: float = 1000.0

# ─── Hardpoint Defaults ──────────────────────────────────────────────────────
@export_group("Hardpoint Defaults")
@export var default_heat_capacity: float = 100.0
@export var default_passive_cooling: float = 15.0
@export var default_overheat_cooldown: float = 2.0
@export var default_hardpoint_hp: float = 50.0
@export var default_fire_arc_degrees: float = 5.0

# ─── Damage State Multipliers ────────────────────────────────────────────────
@export_group("Damage State Multipliers")
@export var damaged_heat_multiplier: float = 1.3
@export var critical_heat_multiplier: float = 1.8
@export var damaged_fire_rate_multiplier: float = 0.7
@export var critical_fire_rate_multiplier: float = 0.4
@export var critical_misfire_chance: float = 0.15

# ─── AI Defaults ─────────────────────────────────────────────────────────────
@export_group("AI Defaults")
@export var default_ai_arrival_distance: float = 25.0
@export var default_ai_brake_safety_margin: float = 1.25
@export var default_ai_wander_arrival_distance: float = 40.0
@export var default_ai_wander_radius: float = 600.0
@export var default_ai_wander_pause_min: float = 1.0
@export var default_ai_wander_pause_max: float = 3.0
@export var default_ai_leash_range: float = 1500.0
@export var default_ai_engage_distance: float = 500.0
@export var default_ai_pursue_thrust_fraction: float = 0.85
@export var default_ai_preferred_engage_distance: float = 350.0
@export var default_ai_engage_thrust_fraction: float = 0.7
@export var default_ai_engagement_ratio_close: float = 0.7
@export var default_ai_engagement_ratio_far: float = 1.3
@export var default_ai_retreat_distance: float = 200.0
@export var default_ai_strafe_thrust_fraction: float = 0.3
@export var default_ai_fire_angle_threshold: float = 15.0
@export var default_ai_aim_accuracy: float = 0.7
@export var default_ai_emergency_stop_speed: float = 1.0
@export var default_ai_primary_muzzle_speed: float = 600.0

# ─── Fleet / Formation ───────────────────────────────────────────────────────
@export_group("Fleet / Formation")
@export var formation_tick_interval: float = 0.25

# ─── Ship Status ─────────────────────────────────────────────────────────────
@export_group("Ship Status")
## hull_critical is emitted when hull crosses below this fraction of max.
@export var hull_critical_fraction: float = 0.25
