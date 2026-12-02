extends RefCounted
class_name SystemLayout

## System backdrop layout (system-locations.md §4.7): display radii, Exclusion Zones, orbit
## spacing, Site Band positions. Pure. Shared by the generator (map positions), the location
## directory (authored sites) and SystemSky (visual), so map and backdrop are one source of truth.


static func planet_radius(vr: float, cfg: SystemSkyConfig) -> float:
	var t := clampf(inverse_lerp(cfg.planet_source_min, cfg.planet_source_max, vr), 0.0, 1.0)
	return lerpf(cfg.planet_radius_min, cfg.planet_radius_max, t)


static func moon_radius(vr: float, cfg: SystemSkyConfig) -> float:
	var t := clampf(inverse_lerp(cfg.moon_source_min, cfg.moon_source_max, vr), 0.0, 1.0)
	return lerpf(cfg.moon_radius_min, cfg.moon_radius_max, t)


static func star_radius(s: Dictionary, cfg: SystemSkyConfig) -> float:
	return float(s.get("visual_radius", 3000.0)) * cfg.star_scale


static func orbit_pos(d: Dictionary) -> Vector3:
	var a := float(d.get("orbit_angle", 0.0))
	return Vector3(cos(a), 0.0, sin(a)) * float(d.get("orbit_radius", 0.0))


static func star_pos(s: Dictionary) -> Vector3:
	var o: Array = s.get("position_offset", [0.0, 0.0, 0.0])
	return Vector3(float(o[0]), 0.0, float(o[2]))


## Planet look seed (Planet._derive_seed formula) from the original orbit, so re-spacing does
## not change how a body looks.
static func _visual_seed(d: Dictionary, type_name: String) -> int:
	return hash("%s|%f|%f|%f" % [type_name, float(d.get("orbit_radius", 0.0)),
		float(d.get("orbit_angle", 0.0)), float(d.get("visual_radius", 600.0))])


## Re-spaces a manifest in place (§4.7 Layout): display radii, moon orbits (ratio kept), orbit
## radii from the Exclusion Zones (original steps kept as variety), belts into the free gaps.
## Writes `display_radius` (stars, planets, moons) and `visual_seed` (planets, moons).
static func apply(manifest: Dictionary, cfg: SystemSkyConfig) -> void:
	var star_zone := 0.0
	for s: Dictionary in manifest.get("stars", []):
		s["display_radius"] = star_radius(s, cfg)
		star_zone = maxf(star_zone, star_pos(s).length() + float(s.display_radius) * cfg.star_exclusion_ratio)
	var planets: Array = manifest.get("planets", [])
	var orig: Array[float] = []
	var zones: Array[float] = []
	for p: Dictionary in planets:
		orig.append(float(p.get("orbit_radius", 0.0)))
		var vr := float(p.get("visual_radius", 600.0))
		p["visual_seed"] = _visual_seed(p, String(p.get("planet_type", "terrestrial")))
		var r := planet_radius(vr, cfg)
		p["display_radius"] = r
		var zone := r * cfg.exclusion_ratio
		for m: Dictionary in p.get("moons", []):
			m["visual_seed"] = _visual_seed(m, String(m.get("planet_type", "barren")))
			var rm := moon_radius(float(m.get("visual_radius", 100.0)), cfg)
			m["display_radius"] = rm
			m["orbit_radius"] = float(m.get("orbit_radius", 0.0)) / maxf(vr, 1.0) * r
			zone = maxf(zone, float(m.orbit_radius) + rm * cfg.exclusion_ratio)
		zones.append(zone)
	var radii: Array[float] = []
	for i in planets.size():
		if i == 0:
			radii.append(star_zone + zones[0] + cfg.belt_room)
		else:
			radii.append(radii[i - 1] + zones[i - 1] + zones[i] + cfg.belt_room + maxf(orig[i] - orig[i - 1], 0.0))
		planets[i]["orbit_radius"] = radii[i]
	for b: Dictionary in manifest.get("belts", []):
		var inner := float(b.get("inner_radius", 0.0))
		var outer := float(b.get("outer_radius", 0.0))
		var c := (inner + outer) * 0.5
		var w := outer - inner
		var i := -1
		for k in orig.size():
			if orig[k] <= c:
				i = k
		var nc: float
		if i < 0:
			nc = star_zone + cfg.belt_room * 0.5
		elif i == orig.size() - 1:
			nc = radii[i] + zones[i] + cfg.belt_room * 0.5 + (c - orig[i])
		else:
			nc = radii[i] + zones[i] + cfg.belt_room * 0.5
		b["inner_radius"] = maxf(0.0, nc - w * 0.5)
		b["outer_radius"] = nc + w * 0.5


## Free-site Exclusion Zones: [[centre (plane), radius]] for stars, planets and moons.
static func zones(manifest: Dictionary, cfg: SystemSkyConfig) -> Array:
	var out: Array = []
	for s: Dictionary in manifest.get("stars", []):
		out.append([star_pos(s), star_radius(s, cfg) * cfg.star_exclusion_ratio])
	for p: Dictionary in manifest.get("planets", []):
		var pp := orbit_pos(p)
		out.append([pp, float(p.get("display_radius", 0.0)) * cfg.exclusion_ratio])
		for m: Dictionary in p.get("moons", []):
			out.append([pp + orbit_pos(m), float(m.get("display_radius", 0.0)) * cfg.exclusion_ratio])
	return out


## Star clearance circles for the warp path (same radius as the star zones).
static func star_zones(stars: Array, cfg: SystemSkyConfig) -> Array:
	var out: Array = []
	for s: Dictionary in stars:
		out.append([star_pos(s), star_radius(s, cfg) * cfg.star_exclusion_ratio])
	return out


static func inside_any(p: Vector3, obstacles: Array) -> bool:
	for o: Array in obstacles:
		var c: Vector3 = o[0]
		if Vector2(p.x - c.x, p.z - c.z).length() < float(o[1]):
			return true
	return false


## Pushes `p` out of every circle on the plane (radially); y is kept.
static func push_out(p: Vector3, obstacles: Array) -> Vector3:
	for o: Array in obstacles:
		var c: Vector3 = o[0]
		var r: float = o[1]
		var d := Vector3(p.x - c.x, 0.0, p.z - c.z)
		var l := d.length()
		if l < r:
			var n := d / l if l > 0.001 else Vector3.RIGHT
			p = Vector3(c.x + n.x * r, p.y, c.z + n.z * r)
	return p


## Seeded fraction 0..1 from a key (hash, no RNG stream draw).
static func hash01(key: String) -> float:
	return float(hash(key) & 0xffffff) / float(0x1000000)
