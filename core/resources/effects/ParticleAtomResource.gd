extends AtomResource
class_name ParticleAtomResource

## A GPUParticles3D atom: bursts, plumes, sparks, exhaust, debris.
##
## Appearance/behavior are authoritative when `process_material` and
## `draw_material` are supplied (authored as .tres / in VisualShader). When they
## are unset, the runtime node builds placeholder materials from the lightweight
## inline fields below — these are the starting points an art pass replaces
## (spec §12). See docs/spec/system-vfx/system-effects.md §4.

## Instances pre-allocated at startup. 0 = atom disabled (no pool, spawns ignored).
@export var pool_size: int = 8
## Effect lifetime in seconds (one-shot atoms). Sustained atoms ignore this.
@export var lifetime: float = 0.5

## Authored materials (optional). When non-null they win over the placeholder fields.
@export var process_material: ParticleProcessMaterial = null
@export var draw_material: ShaderMaterial = null

@export_group("Placeholder (used only when materials are unset)")
@export var particle_count: int = 16
@export var speed_min: float = 20.0
@export var speed_max: float = 60.0
## "sphere" | "normal" (local +Y, oriented by the spawn basis) | "point" | "ring"
@export var emit_shape: String = "sphere"
@export var emit_radius: float = 0.05
@export var spread_degrees: float = 90.0
@export var gravity: Vector3 = Vector3.ZERO
@export var color: Color = Color.WHITE
## Optional end color for a fade ramp. Alpha 0 = particles wink out.
@export var color_end: Color = Color(1, 1, 1, 0)
@export var use_color_ramp: bool = false
@export var particle_size: float = 0.3
@export var billboard: bool = true


func make_node() -> Node3D:
	var node := ParticleAtomNode.new()
	node.configure(self)
	return node
