class_name EffectsUtils

## Shared utilities for the effects runtime. Static-only; never instantiated.
## See docs/spec/system-vfx/system-effects.md §4.

## Mesh primitive Y-axis trap: CapsuleMesh and CylinderMesh extend along local +Y
## by default. An atom whose mesh must orient along local -Z (beams, directional
## shells — so that look_at(target) aims the mesh at the target) bakes this
## correction into its basis. Rotating -90° about X maps local +Y onto local -Z
## (and local +Z onto local +Y). This is the canonical correction — use it
## instead of re-deriving the rotation per atom.
const Y_TO_Z := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))


## Resolve an effect-slot value from a `ShipDefinition`/`WeaponDefinition`
## `effects` dictionary. A slot is either a bare composite-id String (no params)
## or a `{ "id": "...", <param>: <value>, ... }` Dictionary whose remaining keys
## become spawn params (e.g. `color`, `alpha`, `scale`). Returns `[id, params]`.
## See docs/spec/system-vfx/system-effects.md §4 (Dynamic Parameters).
static func resolve_slot(value: Variant) -> Array:
	if value is String:
		return [value as String, {}]
	if value is Dictionary:
		var d: Dictionary = value
		var params: Dictionary = d.duplicate(true)
		params.erase("id")
		return [String(d.get("id", "")), params]
	return ["", {}]


## Build a transform that places a Y-length mesh spanning `from`→`to`, oriented
## along its length, with the Y→Z correction applied. The mesh must still be
## scaled to the segment length by the caller (its local Y span = 1).
static func aim_y_mesh(from: Vector3, to: Vector3) -> Transform3D:
	var dir := to - from
	if dir.length_squared() < 0.0001:
		return Transform3D(Y_TO_Z, from)
	var t := Transform3D.IDENTITY.looking_at(dir.normalized(), Vector3.UP)
	# looking_at points local -Z down `dir`; compose the Y→Z correction so the
	# mesh's +Y length lands on that -Z.
	t.basis = t.basis * Y_TO_Z
	t.origin = (from + to) * 0.5
	return t
