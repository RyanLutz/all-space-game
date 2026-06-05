extends Resource
class_name PlanetVisualLibrary

## Collection of PlanetVisualProfile entries, one per planet_type. Loaded once by
## Planet.gd (cached) and queried with get_profile(type_name). Adding a new planet
## look means adding a profile to data/planet_visuals.tres — no code changes.
## See docs/spec/system-solar_system/system-solar_system.md §3.

# Untyped Array (holds PlanetVisualProfile entries) so the hand-authored
# data/planet_visuals.tres parses without typed-array serialisation quirks.
@export var profiles: Array = []

## Returns the profile matching type_name, or the first profile as a fallback so
## an unknown type still renders something rather than crashing. Null only if the
## library is empty.
func get_profile(type_name: String) -> PlanetVisualProfile:
	for p in profiles:
		if p != null and p.type_name == type_name:
			return p
	for p in profiles:
		if p != null:
			return p
	return null
