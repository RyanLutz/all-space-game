extends Resource
class_name WorldConfig

## Typed resource for world configuration. Replaces raw JSON world_config.

# ─── Asteroid HP & Scale ────────────────────────────────────────────────────────
@export var asteroid_hp: Dictionary = {}
@export var asteroid_scale: Dictionary = {}

# ─── Debris (asteroid break-up fragments) ────────────────────────────────────────
@export var debris: Dictionary = {}

# ─── Galaxy Data (procedural generation) ────────────────────────────────────────
@export var galaxy_data: GalaxyDataConfig = null

# ─── Galaxy Scene (3D presentation) ───────────────────────────────────────────────
@export var galaxy_scene: GalaxySceneConfig = null

# ─── Galaxy Map Camera (interaction in map mode only) ─────────────────────────────
@export var galaxy_camera: GalaxyMapCameraConfig = null

# ─── Orchestrator ───────────────────────────────────────────────────────────────
@export var orchestrator: Dictionary = {}

# ─── Locations + warp (system-locations.md §4.2, system-warp_transition.md §6) ───
@export var locations: LocationsConfig = null
@export var warp: WarpConfig = null

# ─── Net / command path (system-netcode.md §6) ─────────────────────────────────────
@export var net: NetConfig = null
