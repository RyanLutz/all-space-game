extends Resource
class_name ShipSurface

## Non-glow surface look of one ship colour slot (system-ship.md §Faction colour scheme).

@export_range(0.0, 1.0) var roughness: float = 0.5
@export_range(0.0, 1.0) var metallic: float = 0.2
## Lacquer layer on top of the base surface (0 = none).
@export_range(0.0, 1.0) var clearcoat: float = 0.0
@export_range(0.0, 1.0) var clearcoat_roughness: float = 0.3
## Edge highlight strength (0 = none).
@export_range(0.0, 1.0) var rim: float = 0.0
## 0 = white rim, 1 = rim tinted by the slot colour.
@export_range(0.0, 1.0) var rim_tint: float = 0.5
