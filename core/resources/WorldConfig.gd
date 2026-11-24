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

# ─── Galaxy Data (procedural generation) ────────────────────────────────────────
@export var galaxy_data: GalaxyDataConfig = null

# ─── Galaxy Scene (3D presentation) ───────────────────────────────────────────────
@export var galaxy_scene: GalaxySceneConfig = null

# ─── Galaxy Map Camera (interaction in map mode only) ─────────────────────────────
@export var galaxy_camera: GalaxyMapCameraConfig = null

# ─── Orchestrator ───────────────────────────────────────────────────────────────
@export var orchestrator: Dictionary = {}

# ─── Solar System ───────────────────────────────────────────────────────────────
@export var solar_system: Dictionary = {}

# ─── Net / command path (system-netcode.md §6) ─────────────────────────────────────
@export var net: NetConfig = null
