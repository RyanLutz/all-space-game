extends Resource
class_name WorldConfig

## Typed resource for world configuration. Replaces raw JSON world_config.

@export var chunk_size: float = 2000.0
@export var load_radius: int = 2

# ─── Asteroid Fields ────────────────────────────────────────────────────────────
@export var asteroid_fields: Dictionary = {}

# ─── Asteroid HP & Scale ────────────────────────────────────────────────────────
@export var asteroid_hp: Dictionary = {}
@export var asteroid_scale: Dictionary = {}

# ─── AI Spawn Points ────────────────────────────────────────────────────────────
@export var ai_spawn_points: Dictionary = {}

# ─── Debris ─────────────────────────────────────────────────────────────────────
@export var debris: Dictionary = {}

# ─── Starfield ──────────────────────────────────────────────────────────────────
@export var starfield: Dictionary = {}

# ─── Galaxy Map ─────────────────────────────────────────────────────────────────
@export var galaxy_map: Dictionary = {}

# ─── Orchestrator ───────────────────────────────────────────────────────────────
@export var orchestrator: Dictionary = {}

# ─── Solar System ───────────────────────────────────────────────────────────────
@export var solar_system: Dictionary = {}
