extends Resource
class_name FactionData

## Typed resource for faction definitions. Replaces raw JSON factions.

@export var id: String = ""
@export var name: String = ""
## Ship colours: {"primary": "#rrggbb", "secondary": "#rrggbb"} (system-ship.md §Faction colour scheme).
@export var color_scheme: Dictionary = {}
@export var primary_surface: ShipSurface
@export var secondary_surface: ShipSurface
## R+G vertex code.
@export var glow_color: Color = Color(1.0, 1.0, 1.0)
@export_range(0.0, 16.0) var glow_strength: float = 2.0
## B vertex code. Strength is GameplayBalance.engine_glow_strength (not per faction).
@export var engine_color: Color = Color(0.5, 0.75, 1.0)
@export var culture: String = ""
@export var name_vocabulary: Dictionary = {}
