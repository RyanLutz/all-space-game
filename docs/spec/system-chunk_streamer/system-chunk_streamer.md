# ChunkStreamer System

> **SUPERSEDED 2026-11-24.** Replaced by `system-locations/system-locations.md` (revision
> plan D2). Not authoritative. The code is deleted in P3; this file is then moved to
> `docs/spec/.archive/`. Asteroid damage, destruction and Jolt configuration (§5) move to the
> locations spawn tables unchanged until a new asteroid spec exists.
*Tier 2 — System Spec. No code. No internal variable names.*

---

## 1. Overview

A world streaming system that loads and unloads rectangular map chunks around the
player as they fly. Each chunk is a `Node3D` container populated with procedurally
generated content — asteroid fields and AI spawn point markers — seeded
deterministically from the chunk's grid coordinates. The player sees a continuous,
seamless space with no loading screens and no visible pops.

**Design Goals:**
- Infinite-feeling world with bounded memory — only the player's local neighborhood
  is ever in the scene tree
- Procedural but deterministic — the same chunk coordinate always produces the same
  asteroid layout, so the world feels consistent on revisits
- Region-aware generation — asteroid belt chunks generate denser fields; open space
  generates sparse content; new region types require no code changes
- Decoupled from gameplay systems — chunks publish their existence via `GameEventBus`;
  AI spawners and other consumers react independently; `ChunkStreamer` knows nothing
  about them
- All tunable values live in `WorldConfigResource` — no hardcoded numbers in GDScript

---

## 2. Architecture

```
ChunkStreamer (Node3D — child of the world root; NOT an autoload)
    ├── Tracks follow target position each physics frame
    ├── Computes the square neighborhood of chunks that should be loaded
    ├── Loads chunks that just entered the neighborhood
    └── Unloads chunks that just left

Chunk (Node3D — created and freed at runtime)
    ├── Named "Chunk_{x}_{z}" per coordinate
    ├── Asteroid × N    (RigidBody3D — Jolt handles tumbling and collision)
    └── SpawnPoint × M  (Node3D markers — added to "ai_spawn_points" group)

Asteroid (RigidBody3D)
    ├── MeshInstance3D  (sphere placeholder; replaced by art pass)
    ├── CollisionShape3D
    └── Exposes apply_damage() — damageable; spawns Debris on destruction

Debris (Node3D — lightweight; no physics body)
    ├── MeshInstance3D
    └── Lifetime timer — fades alpha, then queue_frees
```

`ChunkStreamer` is a scene node, not an autoload, because it must be the parent of
the chunk `Node3D` containers it creates at runtime. Chunk content is generated from
a deterministic RNG seeded by the chunk's `Vector2i` grid coordinate. The same
coordinate always produces the same content. No per-chunk data files are required —
all generation parameters come from `WorldConfigResource`.

---

## 3. Resource Definitions

All resource scripts live in `/core/resources/world/`.

### WorldConfigResource

Single resource holding all world streaming and generation parameters. Lives at
`/data/world_config.tres`. Loaded by `ContentRegistry` at startup and provided to
`ChunkStreamer` at scene entry. Inspector-editable without opening a script.

Groups of fields:

- **Streaming** — chunk size, load radius
- **Open space generation** — asteroid field cluster bounds, asteroid count ranges, size probability weights
- **Asteroid belt overrides** — denser-field overrides for belt region chunks
- **Asteroid properties by size tier** — HP and visual scale for small / medium / large asteroids
- **AI spawn points** — maximum spawn markers per chunk, minimum distance from chunk center
- **Debris** — fragment count range, lifetime, outward speed range

Full field schema lives in `phase-chunk_lifecycle.md` and `phase-asteroid_generation.md`
(tier 3 — not yet written).

## 4. Chunk Coordinate System

Chunk coordinates are `Vector2i` — the only permitted use of `Vector2i` in this
project. The X axis maps to world X; the Y axis maps to world Z (world Y is always 0).
A chunk's world-space origin is its grid coordinate multiplied by `chunk_size`. The
loaded neighborhood is a square centered on the follow target's chunk, with side
length derived from `load_radius`. Exact formulas live in `phase-chunk_lifecycle.md`
(tier 3 — not yet written).

---

## 5. Key Behaviors

### Follow Target

`ChunkStreamer` resolves the player ship as its follow target via `PlayerState` at
scene entry. When `player_ship_changed` fires on `GameEventBus`, `ChunkStreamer`
retargets its follow reference to the new ship. If no valid follow target exists,
the streamer waits without updating.

### Load / Unload

The streamer runs each physics frame. It computes the chunk coordinate containing
the follow target's world position. If that coordinate is unchanged from the previous
frame, the streamer exits immediately — no work is done between boundary crossings.

When the coordinate changes, the streamer builds the desired neighborhood set, loads
chunks not yet present, and unloads chunks no longer in the neighborhood. Load and
unload passes are instrumented separately for performance monitoring. `chunk_loaded`
is emitted after each chunk's content is fully generated and added to the scene tree.
`chunk_unloaded` is emitted after the chunk node is freed.

### Deterministic Chunk Generation

Each chunk's content is produced from a `RandomNumberGenerator` seeded by a hash of
the chunk's `Vector2i` coordinate. The same coordinate always produces the same seed,
the same field layout, and the same asteroid positions. Generation proceeds in a fixed
sequence — fields first, spawn points second — so seed consumption is stable as long
as generation order does not change.

### Region-Aware Generation

At generation time, `ChunkStreamer` applies the parameter set matching the active
region type for that chunk coordinate. Two region types are defined:

| Region Type | Parameter Source |
|---|---|
| `"open_space"` | Default fields in `WorldConfigResource` (no suffix) |
| `"asteroid_belt"` | Belt override fields in `WorldConfigResource` (`belt_` prefix) |

The region type for a coordinate is supplied by the Solar System system via the
`chunk_region_changed` signal on `GameEventBus`, or defaults to `"open_space"` when
no region has been declared. Region type is resolved at generation time and not
re-evaluated on chunk reload — a chunk generated as open space remains open space
until it is unloaded and reloaded.

Additional region types are added by extending `WorldConfigResource` with new override
parameter groups and expanding the vocabulary. No code changes are required.

### Asteroid Field Placement

Asteroid fields are clusters placed procedurally within each chunk using a
deterministic RNG. The number of fields, cluster radii, asteroid counts, and size
tiers are all drawn from `WorldConfigResource` parameters. Empty chunks are valid
and intentional. Full placement algorithm, RNG seeding, and region override logic
live in `phase-asteroid_generation.md` (tier 3 — not yet written).

### AI Spawn Point Placement

Spawn point markers are plain `Node3D` instances added to the `"ai_spawn_points"`
group, placed at random positions within each chunk but outside a minimum distance
from the chunk center. The AI spawner listens to `chunk_loaded` and queries the group
to find marker positions. `ChunkStreamer` holds no reference to the AI spawner.

### Asteroid Damage and Destruction

`Asteroid.gd` exposes `apply_damage(amount, damage_type, hit_pos, component_ratio)`,
matching the signature of `Ship.apply_damage` exactly. The projectile hit pipeline
calls either without branching. When HP reaches zero, the asteroid emits
`explosion_triggered` on `GameEventBus`, spawns Debris fragments as siblings under
the chunk node, and queues itself for free.

Destruction RNG is seeded from the current time — non-deterministic by design, so
two identical asteroids destroyed in sequence look different. Debris fragments inherit
a fraction of the asteroid's linear velocity plus a random outward impulse. Debris Y
velocity is always zeroed. Debris fades alpha over its lifetime and queue_frees at
expiry. Debris has no collision shape and never participates in hit detection.

### Asteroid Jolt Configuration

Asteroids use `RigidBody3D` with Jolt axis locks: Y translation frozen, X and Z
rotation frozen. Asteroids tumble by yaw only. A random angular impulse is applied at
spawn. Jolt handles all collision response — no manual velocity management in
`Asteroid.gd`.

---

## 6. Signals

All cross-system signals route through `GameEventBus`.

| Signal | Payload | Direction | Description |
|---|---|---|---|
| `chunk_loaded` | `Vector2i` coord | ChunkStreamer → consumers | Emitted after a chunk's content is fully generated and in the scene tree |
| `chunk_unloaded` | `Vector2i` coord | ChunkStreamer → consumers | Emitted after a chunk node is freed |
| `explosion_triggered` | position, radius, intensity | Asteroid → consumers | Emitted on asteroid destruction — consumed by VFX and loot systems |
| `player_ship_changed` | ship node | PlayerState → ChunkStreamer | ChunkStreamer retargets its follow reference on receipt |
| `chunk_region_changed` | `Vector2i` coord, region_type | Solar System → ChunkStreamer | Declares the region type for a chunk coordinate before it is generated |

`chunk_loaded` and `chunk_unloaded` carry the coordinate only. Consumers that need
the chunk node must resolve it from the scene tree — `ChunkStreamer` does not pass
node references through the bus.

---

## 7. Performance Instrumentation

| Metric | Canonical Name |
|---|---|
| Chunk load | `ChunkStreamer.load` |
| Chunk unload | `ChunkStreamer.unload` |
| Loaded chunks (count) | `ChunkStreamer.loaded_chunks` |

`ChunkStreamer.load` wraps the full load pass for a boundary-crossing frame.
`ChunkStreamer.unload` wraps the full unload pass. `ChunkStreamer.loaded_chunks` is
set each frame to the current count of active chunks.

Load and unload only fire on chunk boundary crossings — they are near-zero cost on
most frames. The metric still captures occasional spikes when many chunks load at
once (e.g. game start, warp arrival).

---

## 8. Files

```
/core/
    /resources/
        /world/
            WorldConfigResource.gd

/gameplay/
    /world/
        ChunkStreamer.gd
        ChunkStreamer.tscn
        Asteroid.gd
        Debris.gd
        Debris.tscn

/data/
    world_config.tres           ← WorldConfigResource
```

`ChunkStreamer.tscn` is placed directly in the main scene as a child of the world
root. It is not an autoload.

---

## 9. Dependencies

- `PerformanceMonitor` registered before `ChunkStreamer` enters the scene tree
- `ContentRegistry` loaded — provides `WorldConfigResource` from `/data/world_config.tres`
  at scene entry
- `PlayerState` available — `ChunkStreamer` reads the active ship reference and
  subscribes to `player_ship_changed`
- `GameEventBus` defines `chunk_loaded`, `chunk_unloaded`, `explosion_triggered`,
  `player_ship_changed`, and `chunk_region_changed` before any chunk loads
- `Debris.tscn` built and available — loaded by `Asteroid.gd` at destruction time
- No dependency on `Ship.gd`, `AIController.gd`, or any gameplay system — consumers
  react to chunk signals independently

---

## 10. Assumptions

- `chunk_size` of 2000 units. A 5×5 grid covers a 10,000 × 10,000 unit neighborhood.
  Reduce `load_radius` to 1 if chunk population proves expensive; increase if the
  player can see bare space at the grid edge.
- `max_fields_per_chunk` of 3 and field radii of 80–300 are conservative starting
  values. Increase after the physics/performance baseline is established.
- Asteroid visual meshes are placeholder `SphereMesh` with per-tier scale applied.
  Art replacement requires only swapping the mesh resource — no code changes.
- Debris does not collide with projectiles or ships — purely visual.
- Chunk persistence (remembering asteroid damage between visits) is deferred —
  revisited chunks regenerate fresh.
- The `hash(coord)` function used as the RNG seed is assumed stable across Godot
  versions. If reproducibility breaks, replace with a manual hash.
- AI spawn point `min_distance_from_center` of 400 units is a starting estimate;
  tune so AI ships do not appear in the player's immediate field of view on chunk load.
- Belt override defaults are placeholders. Tune after the Solar System region system
  is in place and actual belt extents are known.
- All numeric values in `WorldConfigResource` are placeholder starting points — tune
  after the first playtest session.

---

## 11. Future Extension Points

| Feature | How It Fits |
|---|---|
| Named / curated chunks | At generation time, check for an authored data override by coordinate before falling back to procedural. No signal or interface change. |
| Station placement | `ChunkStreamer` places a station marker node; a Station system listens to `chunk_loaded` and spawns the station independently. |
| Loot / resource nodes | `explosion_triggered` is already on the bus. A loot system listens and spawns collectibles at the position. |
| Nebula zones | Add `"nebula"` to the region type vocabulary and a nebula override group to `WorldConfigResource`. A drag-modifier system applies area effects for nebula chunks. |
| Patrol region volumes | `Area3D` nodes added to chunks by region type define AI wander bounds. `AIController` reads the patrol region from the chunk it spawned in. |
| Chunk persistence | A state dictionary keyed by `Vector2i` stores damaged asteroid states. Loaded chunks restore from saved state instead of regenerating fresh. |
| Additional region types | Add override parameter groups to `WorldConfigResource` and expand the region type vocabulary. No code changes required. |

---

## 12. Success Criteria

- [ ] Flying in any direction continuously reveals a populated neighborhood — no void
      at the edges
- [ ] Crossing a chunk boundary loads new edge chunks and unloads distant ones within
      one physics frame with no dropped frame
- [ ] The same chunk coordinate always produces the same asteroid layout on repeated
      visits
- [ ] Empty chunks exist — not every area of space is filled with rocks
- [ ] Asteroid belt region chunks generate noticeably denser fields than open space
      chunks using the same code path
- [ ] Changing `WorldConfigResource` values in the Inspector takes effect on the next
      chunk generation without a recompile
- [ ] Asteroids receive `apply_damage()` from the projectile pipeline using the same
      signature as `Ship.apply_damage` — no special-casing in the hit pipeline
- [ ] Destroyed asteroid spawns debris that drifts outward, fades over its lifetime,
      and queue_frees
- [ ] Asteroids remain at Y = 0 — Jolt axis locks prevent them from being knocked off
      the play plane
- [ ] Asteroids yaw-tumble only — no pitch or roll
- [ ] `chunk_loaded` and `chunk_unloaded` signals emit the correct `Vector2i`
      coordinate
- [ ] AI spawn point markers appear in chunks in the `"ai_spawn_points"` group and
      are discoverable by the AI spawner without any reference to `ChunkStreamer`
- [ ] All tunable values are in `world_config.tres` — no hardcoded numbers in GDScript
- [ ] `ChunkStreamer.load`, `ChunkStreamer.unload`, and `ChunkStreamer.loaded_chunks`
      are visible in the performance overlay
- [ ] 25 loaded chunks (5×5 grid) with asteroid fields run within frame budget at
      60fps alongside active combat load
- [ ] No `Vector2`, `Node2D`, or 2D physics nodes appear anywhere in this system
