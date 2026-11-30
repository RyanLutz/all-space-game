extends Resource
class_name LocationBackgroundLayer

## One background layer of a location kind (system-locations.md §4.6). Q1 defines the schema;
## Q2 renders it.

## Layer type id (Q2 defines the set, e.g. "planet", "star_body", "asteroid_field", "derelict")
## or a res:// scene path.
@export var source: String = ""
@export var scale: float = 1.0
## 0 = static (fixed like the sky), 1 = moves with the play plane.
@export_range(0.0, 1.0) var parallax: float = 0.0
## Sky layers: 0 = world rotation (slides with the camera tilt, like the galaxy stars),
## 1 = camera rotation (fixed on screen). Asteroid fields ignore it (system-locations.md §4.5).
@export_range(0.0, 1.0) var tilt_follow: float = 0.5
## Source-specific extras.
@export var params: Dictionary = {}
