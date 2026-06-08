extends SceneTree

## One-shot content generator for the Effects System migration. Builds every
## shared atom and composite .tres under content/effects/{atoms,composites}/ via
## ResourceSaver (guaranteed-valid resources). Run headless:
##   godot-mono --headless --script res://tools/generate_effects_content.gd
##
## Placeholder appearance only — colors/sizes are starting points an art pass
## (VisualShader) replaces (system-vfx/system-effects.md §12). Re-runnable.

const ATOMS_DIR := "res://content/effects/atoms"
const COMP_DIR := "res://content/effects/composites"

var _atoms: Dictionary = {}   # id -> AtomResource (with resource_path set)


func _initialize() -> void:
	_build_atoms()
	_build_composites()
	print("[gen] Done: %d atoms, composites written." % _atoms.size())
	quit()


# ── Atoms ────────────────────────────────────────────────────────────────────

func _build_atoms() -> void:
	# Sparks / bursts
	_particle("particle_spark", 16, 0.35, 20, 30.0, 100.0, "normal", 35.0,
		Color(1.0, 0.6, 0.15, 1.0), 0.3)
	_particle("particle_spark_energy", 12, 0.30, 16, 25.0, 80.0, "normal", 40.0,
		Color(0.6, 0.9, 1.0, 1.0), 0.3)
	# Explosion sub-atoms
	_particle_ramp("particle_fireball", 6, 0.5, 30, 20.0, 80.0, "sphere", 0.0,
		Color(1.0, 0.5, 0.1, 1.0), Color(1.0, 0.2, 0.0, 0.0), 0.5)
	_particle("particle_debris", 6, 0.8, 24, 40.0, 120.0, "sphere", 0.0,
		Color(0.45, 0.45, 0.45, 1.0), 0.25)
	# Trails — preserved as disabled (pool_size 0), matching prior behavior.
	_particle("particle_trail_kinetic", 0, 0.3, 4, 0.0, 2.0, "normal", 20.0,
		Color(1.0, 0.7, 0.3, 0.8), 0.4)
	_particle("particle_trail_exhaust", 0, 0.4, 6, 0.0, 3.0, "normal", 25.0,
		Color(0.8, 0.5, 0.2, 0.8), 0.5)
	# Engine plume — sustained; built per-attach by EnginePlumePlayer (pool 0).
	var plume := _particle("particle_engine_plume", 0, 0.6, 40, 10.0, 30.0, "normal",
		18.0, Color(0.5, 0.7, 1.0, 0.9), 0.4)
	plume.sustained = true
	_resave(plume)

	# Mesh atoms
	_mesh_torus("mesh_shockwave", 4, 0.6, Color(0.9, 0.9, 1.0, 0.6), 0.2, 2.5)
	_mesh_beam("mesh_beam_blue", Color(0.55, 0.85, 1.0, 1.0))
	_mesh_beam("mesh_beam_red", Color(1.0, 0.4, 0.3, 1.0))
	var shell := _mesh_sphere("mesh_warp_shell", Color(0.5, 0.6, 1.0, 0.3))
	shell.sustained = true
	_resave(shell)

	# Light atoms (pool 0 → built transiently by the compositor)
	# Unified light_point replaces light_flash + light_muzzle_glow;
	# per-composite default_params set energy/range/sustained.
	_light("light_point", Color(1.0, 0.9, 0.7, 1.0), 6.0, 10.0, 0.18)


func _particle(id: String, pool: int, life: float, count: int, smin: float,
		smax: float, shape: String, spread: float, col: Color, size: float) -> ParticleAtomResource:
	var a := ParticleAtomResource.new()
	a.atom_id = id
	a.pool_size = pool
	a.lifetime = life
	a.particle_count = count
	a.speed_min = smin
	a.speed_max = smax
	a.emit_shape = shape
	a.spread_degrees = spread
	a.color = col
	a.particle_size = size
	a.billboard = true
	_save_atom(a)
	return a


func _particle_ramp(id: String, pool: int, life: float, count: int, smin: float,
		smax: float, shape: String, spread: float, col: Color, col_end: Color,
		size: float) -> ParticleAtomResource:
	var a := _particle(id, pool, life, count, smin, smax, shape, spread, col, size)
	a.use_color_ramp = true
	a.color_end = col_end
	_resave(a)
	return a


func _mesh_torus(id: String, pool: int, life: float, col: Color,
		start_s: float, end_s: float) -> MeshAtomResource:
	var a := MeshAtomResource.new()
	a.atom_id = id
	a.pool_size = pool
	a.lifetime = life
	a.color = col
	a.start_scale = start_s
	a.end_scale = end_s
	var torus := TorusMesh.new()
	torus.inner_radius = 0.8
	torus.outer_radius = 1.0
	a.mesh = torus
	_save_atom(a)
	return a


func _mesh_beam(id: String, col: Color) -> MeshAtomResource:
	var a := MeshAtomResource.new()
	a.atom_id = id
	a.pool_size = 0   # BeamRenderer owns beams per-weapon; not pooled
	a.color = col
	a.orient_to_z = false
	var box := BoxMesh.new()
	box.size = Vector3(0.08, 0.08, 1.0)
	a.mesh = box
	_save_atom(a)
	return a


func _mesh_sphere(id: String, col: Color) -> MeshAtomResource:
	var a := MeshAtomResource.new()
	a.atom_id = id
	a.pool_size = 0
	a.color = col
	a.billboard = false
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	a.mesh = sph
	_save_atom(a)
	return a


func _light(id: String, col: Color, energy: float, rng: float, life: float) -> LightAtomResource:
	var a := LightAtomResource.new()
	a.atom_id = id
	a.light_type = "omni"
	a.color = col
	a.energy = energy
	a.range = rng
	a.lifetime = life
	_save_atom(a)
	return a


# ── Composites ────────────────────────────────────────────────────────────────

func _build_composites() -> void:
	_composite("impact_hull", false, [_layer("particle_spark")])
	_composite("impact_shield", false, [_layer("particle_spark_energy")])

	_composite("explosion_small", false, [
		_layer("light_point", 0.0, 0.8), _layer("particle_fireball", 0.03, 1.0),
		_layer("mesh_shockwave", 0.06, 1.2), _layer("particle_debris", 0.03, 0.7)])
	_composite("explosion_medium", false, [
		_layer("light_point", 0.0, 1.2), _layer("particle_fireball", 0.04, 1.5),
		_layer("mesh_shockwave", 0.08, 1.8), _layer("particle_debris", 0.04, 1.1)])
	_composite("explosion_large", false, [
		_layer("light_point", 0.0, 1.8), _layer("particle_fireball", 0.05, 2.2),
		_layer("mesh_shockwave", 0.10, 2.6), _layer("particle_debris", 0.05, 1.6)])

	_composite("muzzle_autocannon", false, [_layer("particle_muzzle_puff", 0.0, 1.0)])
	_composite("muzzle_pulse_laser", false, [_layer("particle_spark_energy", 0.0, 0.7)])
	_composite("muzzle_beam_ignite", false, [_layer("particle_spark_energy", 0.0, 0.6)])
	_composite("muzzle_missile_launch", false, [_layer("particle_spark", 0.0, 1.0)])

	# Beams — sustained; BeamRenderer reads the mesh atom's color.
	_composite("beam_laser_blue", true, [_layer("mesh_beam_blue")])
	_composite("beam_laser_red", true, [_layer("mesh_beam_red")])

	# Shield ripples — driven by ShieldEffectPlayer's shader, not the compositor.
	# Empty-layer composites so the ids resolve as an "enabled" gate.
	_composite("shield_ripple_light", false, [])
	_composite("shield_ripple_heavy", false, [])

	# Trails — disabled atoms; ids resolve for parity. Enabling needs ProjectileManager.
	_composite("trail_ballistic", false, [_layer("particle_trail_kinetic")])
	_composite("trail_missile_exhaust", false, [_layer("particle_trail_exhaust")])

	# New sustained slots (no content references them yet).
	_composite("engine_plume_standard", true, [_layer("particle_engine_plume")])
	_composite("warp_field", true, [_layer("mesh_warp_shell")])


func _layer(atom_id: String, delay: float = 0.0, scale: float = 1.0) -> CompositeLayerResource:
	var l := CompositeLayerResource.new()
	l.atom = _atoms[atom_id]
	l.delay = delay
	l.scale = scale
	return l


func _composite(id: String, sustained: bool, layers: Array) -> void:
	var e := EffectResource.new()
	e.effect_id = id
	e.sustained = sustained
	var typed: Array[CompositeLayerResource] = []
	for l in layers:
		typed.append(l)
	e.layers = typed
	var dir := "%s/%s" % [COMP_DIR, id]
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/effect.tres" % dir
	var err := ResourceSaver.save(e, path)
	if err != OK:
		push_error("[gen] save composite %s failed: %d" % [id, err])


# ── Save helpers ────────────────────────────────────────────────────────────────

func _save_atom(a: AtomResource) -> void:
	var dir := "%s/%s" % [ATOMS_DIR, a.atom_id]
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/atom.tres" % dir
	a.resource_path = path
	var err := ResourceSaver.save(a, path)
	if err != OK:
		push_error("[gen] save atom %s failed: %d" % [a.atom_id, err])
	_atoms[a.atom_id] = a


func _resave(a: AtomResource) -> void:
	ResourceSaver.save(a, a.resource_path)
