extends Node

## Scans /content/ at startup and indexes ships, weapons, modules, and effects
## by folder name. All content is Resource-driven (`.tres`) — adding a new ship
## requires only a new folder with a `.tres` file.

var ships: Dictionary = {}       # id -> ShipDefinition
var weapons: Dictionary = {}     # id -> WeaponDefinition
var modules: Dictionary = {}     # id -> ModuleDefinition
var effect_atoms: Dictionary = {}      # id -> AtomResource subclass
var effect_composites: Dictionary = {} # id -> EffectResource
var locations: Dictionary = {}   # folder -> LocationDefinition (hand-authored, system-locations.md §5.2)
var location_kinds: Dictionary = {}   # kind id (folder) -> LocationKind (system-locations.md §4.6)
var station_modules: Dictionary = {}  # id -> StationModuleDefinition (system-stations.md §6.1)
var stations: Dictionary = {}         # id -> StationDefinition (system-stations.md §6.2)
var station_roles: Dictionary = {}    # id -> StationRoleDefinition (system-stations.md §13.7)
var _station_config: StationConfig
var _factions: Dictionary = {}   # id -> FactionData
var _ai_profiles: Dictionary = {} # id -> AIProfile
var _damage_types: Dictionary = {} # archetype -> DamageTypeData

var _perf: Node

func _ready() -> void:
	_perf = PerformanceMonitor

	_perf.begin("ContentRegistry.load")

	_scan_content_directory("res://content/ships", ships, "ship.tres")
	_scan_content_directory("res://content/weapons", weapons, "weapon.tres")
	_scan_content_directory("res://content/modules", modules, "module.tres")
	_scan_content_directory("res://content/effects/atoms", effect_atoms, "atom.tres")
	_scan_content_directory("res://content/effects/composites", effect_composites, "effect.tres")
	_scan_content_directory("res://content/locations", locations, "location.tres")
	_scan_content_directory("res://content/location_kinds", location_kinds, "kind.tres")
	_scan_content_directory("res://content/station_modules", station_modules, "station_module.tres")
	_scan_content_directory("res://content/stations", stations, "station.tres")
	_scan_content_directory("res://content/station_roles", station_roles, "role.tres")
	_scan_data_directory("res://data/factions", _factions)
	_scan_data_directory("res://data/ai_profiles", _ai_profiles)
	_scan_data_directory("res://data/damage_types", _damage_types)

	_perf.end("ContentRegistry.load")
	_warn_size_classes()

	print("[ContentRegistry] Loaded: %d ships, %d weapons, %d modules, %d effect atoms, %d effect composites, %d factions, %d AI profiles, %d damage types, %d station modules, %d stations, %d station roles" % [
		ships.size(), weapons.size(), modules.size(),
		effect_atoms.size(), effect_composites.size(),
		_factions.size(), _ai_profiles.size(), _damage_types.size(),
		station_modules.size(), stations.size(), station_roles.size()
	])


## A ship with no valid size class cannot dock (refused `unknown_size_class`, system-docking.md §3.1).
func _warn_size_classes() -> void:
	var order: Array[StringName] = get_station_config().ship_size_order
	for id: String in ships:
		var sc: StringName = (ships[id] as ShipDefinition).size_class
		if sc == &"" or not order.has(sc):
			push_warning("ContentRegistry: ship '%s' has size_class '%s' (not in ship_size_order); it cannot dock" % [id, sc])


func _scan_content_directory(base_path: String, target: Dictionary, filename: String) -> void:
	# N-09: ResourceLoader lists and checks by the editor file names, so the scan also
	# works in exported builds (binary-converted .tres become .remap entries there).
	for entry in ResourceLoader.list_directory(base_path):
		var folder := entry.trim_suffix("/")
		if entry.ends_with("/") and not folder.begins_with("."):
			var tres_path := "%s/%s/%s" % [base_path, folder, filename]
			if ResourceLoader.exists(tres_path):
				var res: Resource = ResourceLoader.load(tres_path)
				if res != null:
					# Set internal metadata for asset path resolution
					if res.has_method("set"):
						res.set("_id", folder)
						res.set("_base_path", "%s/%s" % [base_path, folder])
					target[folder] = res
					# Weapons may have an additional weapon_id key
					if res is WeaponDefinition:
						var weapon_key: String = res.weapon_id
						if not weapon_key.is_empty() and weapon_key != folder:
							target[weapon_key] = res
				else:
					push_error("ContentRegistry: failed to load %s" % tres_path)


func _scan_data_directory(base_path: String, target: Dictionary) -> void:
	for file in ResourceLoader.list_directory(base_path):   # N-09, see above
		if file.ends_with(".tres"):
			var tres_path := "%s/%s" % [base_path, file]
			var res: Resource = ResourceLoader.load(tres_path)
			if res != null:
				var id := file.get_basename()
				if res is FactionData:
					id = res.id if not res.id.is_empty() else id
				elif res is AIProfile:
					id = res.id if not res.id.is_empty() else id
				target[id] = res
			else:
				push_error("ContentRegistry: failed to load %s or wrong type" % tres_path)


# ─── Public API ─────────────────────────────────────────────────────────────

func get_ship(id: String) -> ShipDefinition:
	return ships.get(id, null)


func get_weapon(id: String) -> WeaponDefinition:
	return weapons.get(id, null)


func get_module(id: String) -> ModuleDefinition:
	return modules.get(id, null)


func get_composite(id: String) -> EffectResource:
	return effect_composites.get(id, null)


func get_atom(id: String) -> AtomResource:
	return effect_atoms.get(id, null)


func get_all_ids(category: String) -> Array:
	match category:
		"ships": return ships.keys()
		"weapons": return weapons.keys()
		"modules": return modules.keys()
		"effect_atoms": return effect_atoms.keys()
		"effect_composites": return effect_composites.keys()
		"station_modules": return station_modules.keys()
		"stations": return stations.keys()
		"station_roles": return station_roles.keys()
		_:
			return []


## Hand-authored locations of one system.
func get_locations_for_system(system_id: StringName) -> Array[LocationDefinition]:
	var out: Array[LocationDefinition] = []
	for d: LocationDefinition in locations.values():
		if d.system_id == system_id:
			out.append(d)
	return out


func get_location_kind(id: StringName) -> LocationKind:
	return location_kinds.get(String(id), null)


func get_station_module(id: StringName) -> StationModuleDefinition:
	return station_modules.get(String(id), null)


func get_station(id: StringName) -> StationDefinition:
	return stations.get(String(id), null)


func get_station_role(id: StringName) -> StationRoleDefinition:
	return station_roles.get(String(id), null)


func get_station_config() -> StationConfig:
	if _station_config == null:
		_station_config = load("res://data/station_config.tres")
	return _station_config


func get_faction(id: String) -> FactionData:
	return _factions.get(id, null)


func get_ai_profile(id: String) -> AIProfile:
	return _ai_profiles.get(id, null)


func get_damage_type(archetype: String) -> DamageTypeData:
	return _damage_types.get(archetype, null)


func get_asset_path(content_data: Resource, asset_key: String) -> String:
	var base_path: String = ""
	if content_data.has_method("get_base_path"):
		base_path = content_data.get("_base_path")
	elif content_data is ShipDefinition:
		base_path = content_data._base_path
	elif content_data is WeaponDefinition:
		base_path = content_data._base_path
	elif content_data is ModuleDefinition:
		base_path = content_data._base_path

	var assets: Dictionary = {}
	if content_data is ShipDefinition:
		assets = content_data.assets
	elif content_data is WeaponDefinition:
		assets = content_data.assets
	elif content_data is ModuleDefinition:
		assets = content_data.assets

	var filename: String = assets.get(asset_key, "")
	if filename.is_empty() or base_path.is_empty():
		return ""
	return "%s/%s" % [base_path, filename]


func get_variant(class_id: String, variant_id: String) -> Dictionary:
	var class_data := get_ship(class_id)
	if class_data == null:
		return {}
	return class_data.variants.get(variant_id, {})


func get_class_for_variant(variant_id: String) -> String:
	for class_id in ships:
		var ship_def: ShipDefinition = ships[class_id]
		if ship_def.variants.has(variant_id):
			return class_id
	return ""
