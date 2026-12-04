extends Resource
class_name StationDefinition

## A starting station layout (system-stations.md §6.2):
## content/stations/<id>/station.tres. Not the live state.

@export var id: StringName = &""
@export var display_name: String = ""
@export var faction: StringName = &""
## Role id of a generated station (empty for authored ones).
@export var role: StringName = &""
## Each entry: {"module_id": StringName, "cell": Vector3i, "rotation": int, "stage": int}.
@export var modules: Array[Dictionary] = []
## Highest stage.
@export var stage_max: int = 0
