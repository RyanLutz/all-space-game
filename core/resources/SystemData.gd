extends Resource
class_name SystemData

## Typed resource for solar system definitions. Replaces raw JSON system configs.

@export var system_id: String = ""
@export var display_name: String = ""
@export var archetype: String = ""
@export var galaxy_position: Array = [0.0, 0.0, 0.0]
@export var stars: Array = []
@export var planets: Array = []
@export var belts: Array = []
@export var spawn_zones: Array = []
