# Effects System
*Tier 2 — System Spec. No code. No internal variable names.*

*Supersedes `system-combat_vfx.md` (archived in `docs/spec/.archive/`). The combat VFX behaviors (muzzle flashes, beams,
impacts, shield ripples, explosions) become composite effects authored within this
system rather than a separate subsystem.*

---

## 1. Overview

A general, data-driven effects system. Every visual effect in the game — engine burns,
weapon fire, impacts, explosions, warp fields, ambient world flickers — is built by
**compositing atoms**: small, typed, reusable building blocks arranged in time and space.

The system rests on a clean separation of three concerns, each owned by the tool best
suited to it:

- **Appearance** is authored in Godot's native **VisualShader editor**. Noise,
  gradients, masks, and color operations are wired together there and saved as
  `ShaderMaterial` resources. This system does not reinvent shader authoring.
- **Structure** is defined by **atom Resources** — typed primitives (`ParticleAtom`,
  `MeshAtom`, `LightAtom`, `DecalAtom`) that reference a `ShaderMaterial` and carry the
  structural parameters the runtime needs: lifetime, pool size, sustained vs. one-shot.
- **Composition** is owned by this system's **compositor** — an effect is an ordered
  collection of atom instances, each with a delay, duration, and scale. The compositor
  is atom-type-agnostic: it fires whatever atoms an effect lists, in sequence or in
  parallel, without knowing or caring what kind they are.

This system owns **world-space effects only** — anything that exists at a position in
the game world. **Screen-space effects** (camera shake, chromatic aberration, vignette
flash, FOV pulse) are a separate concern owned by `CameraEffects` in the camera system.
The two communicate only through `GameEventBus`: a warp jump emits one signal;
`EffectsService` spawns the warp field at the ship's position while `CameraEffects`
independently pulses the FOV.

**Design Goals:**
- One pattern for authoring every effect in the game — learn it once, apply it everywhere
- New atom *types* are added only when a genuinely new structural behavior is needed;
  the atom *library* stays lean because appearance lives in VisualShader, not in atoms
- Effects are composed visually in a dedicated in-editor tool, not hand-written
- Adding or changing an effect requires no code — only new Resources and new content folders
- The compositor never changes when a new atom type is introduced
- Y = 0 is enforced on all world-space effect spawns
- All tunable values are Inspector-editable without touching a script

---

## 2. Architecture

```
GameEventBus
    ├── effect_requested ───────────────────────────► EffectsService.gd
    ├── projectile_hit ─────────────────────────────► EffectsService.gd
    ├── shield_hit ─────────────────────────────────► EffectsService.gd → ShieldEffectPlayer
    ├── ship_destroyed ─────────────────────────────► EffectsService.gd
    ├── missile_detonated ──────────────────────────► EffectsService.gd
    └── warp_state_changed ─────────────────────────► EffectsService.gd (world-space warp field)
                                                       └─► CameraEffects.gd (screen-space; separate system)

WeaponComponent.gd (fires)
    ├── → MuzzleFlashPlayer.play()        (direct call — same node tree)
    └── → BeamRenderer.update(from, to)   (direct call — same node tree)

ThrusterComponent.gd (throttle changes)
    └── → EnginePlumePlayer.set_intensity()  (direct call — same node tree)

Ship (RigidBody3D)
    └── ShipVisual (Node3D)
            ├── [hull part MeshInstance3D]
            │       ├── EngineEmpty_{id} (Node3D)
            │       │       └── EnginePlumePlayer.gd     ◄ local; no bus; sustained
            │       └── HardpointEmpty_{part}_{id}_{size} (Node3D)
            │               └── WeaponModel (MeshInstance3D)
            │                       ├── Muzzle (Marker3D)
            │                       ├── MuzzleFlashPlayer.gd   ◄ local; no bus
            │                       └── BeamRenderer.gd        ◄ local; no bus
            └── ShieldMesh (MeshInstance3D)
                    └── ShieldEffectPlayer.gd                  ◄ resolved by EffectsService

EffectsService.gd (autoload)
    ├── Compositor                ← fires composite effects; atom-type-agnostic
    └── EffectPool.gd             ← generic ring-buffer pool; one per pooled atom instance
```

`EffectsService` subscribes to `GameEventBus` signals at `_ready()`. It holds no
references to ships or weapons — it receives world-space positions and resolves effect
Resources from `ContentRegistry`, then drives the compositor to fire them.

Local, per-frame, node-attached effects (muzzle flashes, beams, engine plumes) are
called directly by their owning component because they are siblings in the same scene
subtree. Routing those through the bus would add indirection at high call frequency.

---

## 3. The Atom Model

### What an atom is

An atom is a **Resource subclass paired with a runtime node**. The Resource holds the
authored, Inspector-editable parameters. When the compositor fires the atom, it asks the
Resource to produce a configured runtime node, then positions and plays it. The atom is
**structurally rigid** — its type defines exactly which parameters exist — but
**visually open**, because its appearance is supplied by a referenced `ShaderMaterial`
authored separately in VisualShader.

An atom **is**:
- A single, indivisible visual behavior — one thing happening
- A configuration of a typed primitive (a specific particle emitter, a specific mesh)
- Either one-shot (has a natural end) or sustained (runs until told to stop)
- Positioned and scaled by the compositor, not by itself

An atom **is not**:
- A composition of other atoms — that is what a composite effect is
- Aware of the other atoms playing alongside it
- Responsible for its own timing or sequencing — the compositor owns that
- A screen-space effect — those belong to `CameraEffects`

### Why this boundary

Appearance is the most open-ended axis of an effect, and Godot already has a mature
node-graph tool for it. By delegating appearance to VisualShader-authored
`ShaderMaterial` resources, the atom library stays small and structural. You do not
build a wide library of pre-defined looks; you build a handful of structural atom types
and point them at as many materials as you need. A new look is a new material, not a new
atom.

The Resource-plus-node pairing is what keeps the compositor ignorant of atom types. The
compositor never branches on atom kind. It calls one method to get a node and one method
to play it. Introducing a new atom type — say, a future `RibbonTrailAtom` — requires a
new Resource subclass and a new node script, and nothing in the compositor changes.

---

## 4. Resource Definitions

Atom and effect Resource scripts live in `/core/resources/effects/`. Effect and atom
content lives in `/content/effects/` — one folder per shared effect or atom, one `.tres`
per Resource.

> **Implementation notes.**
> - **Filenames.** Shared atoms are `content/effects/atoms/<id>/atom.tres`; composites
>   are `content/effects/composites/<id>/effect.tres` (fixed filenames, folder = id).
>   `ContentRegistry` scans both trees and exposes `get_atom(id)` / `get_composite(id)`.
> - **Placeholder builder fields.** `ParticleAtomResource` and `MeshAtomResource`
>   carry lightweight inline fields (color, sizes, speeds, emit shape) used to build a
>   placeholder material/process at runtime **when** the authored `process_material` /
>   `draw_material` / `material` slots are unset. The art pass authors VisualShader
>   materials into those slots and the placeholders fall away (spec §12).
> - **`DecalAtomResource`** is declared but `make_node()` returns null (reserved slot).
> - Content is regenerated by `tools/generate_effects_content.gd` (headless), which is
>   the authoritative source for the placeholder atom/composite set.

---

### AtomResource

Abstract base class. All atom-type Resources extend this. The base contract is the pair
of capabilities the compositor relies on: a way to produce a configured runtime node,
and a declaration of whether the atom is sustained or one-shot.

| Field | Type | Description |
|---|---|---|
| `atom_id` | String | Identifier; matches content folder name for shared atoms. Empty for inline atoms. |
| `sustained` | bool | `true` = runs until explicitly stopped (engine plume, beam, warp field). `false` = one-shot with a natural end (burst, flash). |

Every `AtomResource` exposes a way for the compositor to obtain a configured runtime
node. The runtime node type is determined by the concrete subclass. The compositor
treats all returned nodes uniformly through a shared play/stop interface.

---

### ParticleAtomResource

Extends `AtomResource`. Produces a `GPUParticles3D` node. Covers bursts, plumes, sparks,
exhaust, debris.

| Field | Type | Description |
|---|---|---|
| `pool_size` | int | Instances pre-allocated at startup. `0` = atom disabled; no pool, spawn calls ignored. |
| `process_material` | ParticleProcessMaterial | Drives emission shape, velocity, count, lifetime. Authored as a `.tres`. |
| `draw_material` | ShaderMaterial | Per-particle appearance. Authored in VisualShader. |
| `lifetime` | float | Effect lifetime in seconds (one-shot atoms). Sustained atoms ignore this. |
| `one_shot` | bool | Mirrors `GPUParticles3D` one-shot mode; set from `sustained` at build. |

---

### MeshAtomResource

Extends `AtomResource`. Produces a `MeshInstance3D`. Covers shockwave rings, warp field
geometry, beam bodies, energy domes, distortion shells.

| Field | Type | Description |
|---|---|---|
| `mesh` | Mesh | The geometry. Shockwave ring, sphere, quad, etc. |
| `material` | ShaderMaterial | Appearance and animation. Authored in VisualShader; typically time-driven for expansion/fade. |
| `lifetime` | float | Seconds before the mesh is hidden and reclaimed (one-shot atoms). |
| `billboard` | bool | Whether the mesh faces the camera. |

**Mesh primitive Y-axis trap:** `CapsuleMesh` and `CylinderMesh` run their length along
local Y by default. Any atom whose mesh must orient along local Z (beams, directional
shells) must correct for this. The canonical correction lives in `EffectsUtils.gd`;
implementing agents read it before writing any oriented mesh logic.

---

### LightAtomResource

Extends `AtomResource`. Produces an `OmniLight3D` or `SpotLight3D`. Covers explosion
flashes, muzzle light kicks, warp glow, ambient pulses. Explosions read as flat without
a light kick.

| Field | Type | Description |
|---|---|---|
| `light_type` | String | `"omni"` or `"spot"`. |
| `color` | Color | Light color. |
| `energy_curve` | Curve | Energy over normalized lifetime — drives the flash/pulse shape. |
| `range` | float | Light range in world units. |
| `lifetime` | float | Seconds the light is active (one-shot atoms). |

---

### DecalAtomResource

Extends `AtomResource`. Produces a `Decal`. Covers scorch marks, hull damage projection.
Slot reserved; not built until a consuming effect requires it.

| Field | Type | Description |
|---|---|---|
| `texture` | Texture2D | Projected texture. |
| `size` | Vector3 | Decal projection box dimensions. |
| `fade_time` | float | Seconds over which the decal fades out. |

---

### CompositeLayerResource

One entry per atom slot inside a composite effect. Holds the atom plus its timing and
transform within the effect. The atom reference may be a shared `.tres` or an atom
defined inline in this composite.

| Field | Type | Description |
|---|---|---|
| `atom` | AtomResource | The atom this layer fires. Any `AtomResource` subclass. |
| `delay` | float | Seconds after effect start before this layer fires. |
| `scale` | float | Scale multiplier applied to this layer's atom instance. |
| `offset` | Vector3 | Local positional offset from the effect's spawn position. Y kept at 0 for world effects. |
| `stop_at` | float | For sustained atoms within a one-shot composite: seconds after start to stop this layer. `0` = lives with the effect. |

---

### EffectResource

Extends `AtomResource` is **not** used here — a composite is its own type. An
`EffectResource` is the composite: an ordered list of layers fired in time. It is the
authored unit that gameplay systems reference.

| Field | Type | Description |
|---|---|---|
| `effect_id` | String | Identifier; matches content folder name. |
| `layers` | Array[CompositeLayerResource] | Ordered layers. Fired by the compositor with per-layer delays, scales, and offsets. |
| `sustained` | bool | `true` = the composite runs until explicitly stopped (engine burn, warp field). `false` = one-shot (explosion, impact). |
| `dynamic_params` | Array[String] | Names of runtime parameters this effect accepts (e.g. `["intensity"]`). Empty for fully-authored effects. |

A composite is never pooled directly. Its pooling happens at the atom layer — each
`ParticleAtomResource` and `MeshAtomResource` with a pool size owns its own pool, shared
across every composite that references it.

---

### Dynamic Parameters

Most effects are fully authored — every value lives on the Resources. A minority need a
runtime or per-caller value the Resource cannot know at author time, such as engine plume
intensity driven by throttle, or a beam colour that varies per weapon. For these, the
composite declares parameter names in `dynamic_params`, and a spawning system passes a
small dictionary of named values when it requests the effect (e.g. `{ "color":
Color(0,0.8,1), "alpha": 0.8 }`). The same dictionary is delivered to **every** layer's
atom; each atom reads the keys it understands and ignores the rest. This is why a single
generic composite (one `beam_laser`, one `explosion`) replaces former colour/size variant
families — the variation is a caller param, not a separate Resource.

**Canonical param keys** (atoms apply them to the *placeholder* material only; authored
`ShaderMaterial`s manage their own appearance). Every atom re-reads its params on each
`play()`, so pooled reuse falls back to the Resource default when a key is absent:

| Key | Type | Honoured by | Effect |
|---|---|---|---|
| `color` | Color | Mesh, Particle, Light | Primary tint (albedo + emission / light colour / particle start colour) |
| `alpha` | float | Mesh, Particle | Multiplies the colour's alpha |
| `color_end` | Color | Particle (when `use_color_ramp`) | Ramp end colour |
| `energy` | float | Light | Overrides light energy |
| `intensity` | float | Particle | Drives `amount_ratio` (throttle-style) |
| `scale` | float | *EffectsService* | Master multiplier on **every** layer's authored scale, preserving per-layer ratios (one `explosion` composite drives all size tiers) |

`scale` is handled by `EffectsService` (multiplied into each layer's scale before
`play()`); the rest are read by the atom nodes themselves.

**Effect-slot shape.** Ship/weapon `effects` dictionary values are resolved by
`EffectsUtils.resolve_slot(value) -> [id, params]`. A slot is either a bare composite-id
`String` (no params) or a `{ "id": "...", <param>: <value>, ... }` Dictionary whose
remaining keys become the spawn params. Authors write the bare string when no override is
needed and the dict form only when a param is set.

---

### Additions to existing Resources

The Combat VFX fields fold into this model. Weapon and ship Resources reference
`EffectResource` composites rather than the old per-category effect types.

> **Implementation note (reference by id + params).** This codebase references all
> content by **string id** through a per-resource `effects: Dictionary`
> (`ShipDefinition.effects`, `WeaponDefinition.effects` — mirroring `assets`).
> Each slot value is resolved by `EffectsUtils.resolve_slot()` (see §4 Dynamic
> Parameters) and is either a bare composite-id `String` or a `{ "id": ...,
> <params> }` Dictionary. Examples in use today:
> `effects = {"muzzle_flash": "muzzle_autocannon"}` (bare),
> `effects = {"beam": {"id": "beam_laser", "color": Color(1,0.4,0.3,1), "alpha": 1.0}}`
> (weapon beam colour), `effects = {"explosion": {"id": "explosion", "scale": 1.5}}`
> (ship explosion size tier). Composites resolve via `ContentRegistry.get_composite(id)`;
> params flow to the atoms at spawn. The keys in use today: ship `explosion` /
> `shield_hit`; weapon `muzzle_flash` / `beam` / `projectile_trail`. Keys
> `engine_plume` / `warp_field` are reserved for when ships opt in.
>
> **Removed:** the former `WeaponDefinition.visual` dictionary. Its `beam_alpha` is
> now the `alpha` param on the weapon's `beam` effect slot; its `linger_duration` —
> being beam *behaviour*, not appearance — moved into `WeaponDefinition.stats`
> (read by `ShipFactory` when configuring `BeamRenderer`).

The slot keys (as built):

| Resource | `effects` key | Use |
|---|---|---|
| `WeaponDefinition` | `muzzle_flash` | Fired at every shot (`MuzzleFlashPlayer`) |
| `WeaponDefinition` | `beam` | Beam composite + colour / alpha (`BeamRenderer`) |
| `WeaponDefinition` | `projectile_trail` | Declared; trails not wired (Migration status) |
| `ShipDefinition` | `explosion` | Explosion at destruction (`{id, scale}` for size tiers) |
| `ShipDefinition` | `shield_hit` | Shield ripple composite (`ShieldEffectPlayer`) |
| `ShipDefinition` | `engine_plume`, `warp_field` | Reserved; no ship uses them yet |

---

## 5. The Compositor

The compositor is the heart of the system and the part that must stay atom-agnostic.

When a composite effect is fired, the compositor iterates its layers. For each layer it
waits the layer's delay, asks the layer's atom Resource for a configured runtime node
(drawing from the atom's pool if it is pooled), applies the layer's scale and offset,
enforces `position.y = 0` on the final world position, and plays the node. For sustained
atoms inside a one-shot composite, it honors `stop_at`.

The compositor handles one-shot and sustained composites differently:

- **One-shot** composites are fire-and-forget. Multiple instances of the same composite
  sequence concurrently without blocking. The compositor does not retain a handle.
- **Sustained** composites return a handle to the caller. The caller holds the handle and
  calls stop on it to end the effect (warp field on warp exit, engine plume on shutdown).
  The compositor tracks active sustained effects for cleanup and performance counting.

The compositor never inspects atom type. It relies entirely on the shared node interface
returned by `AtomResource`. This is the property that lets new atom types be added
without touching the compositor.

---

## 6. Effect Categories (composed from atoms)

These are not distinct subsystems — they are composites built from the atom types above.
Listed to show how the general model covers the concrete cases.

**Muzzle flash** — a `ParticleAtom` burst plus a short `LightAtom` kick. One-shot. Fired
locally by `MuzzleFlashPlayer` via direct call from `WeaponComponent`.

**Beam** — a sustained `MeshAtom` stretched from `Muzzle` to hit point, plus an optional
`LightAtom` at the impact end. Driven locally by `BeamRenderer`, updated each physics
frame while firing, stopped the same frame fire ceases. Colour comes from the weapon's
`beam` effect slot (`effects.beam.color`) via `BeamRenderer.set_color_override()`, falling
back to the composite `MeshAtom` colour; `alpha` from the slot, `linger_duration` from the
weapon's `stats`. One generic `beam_laser` composite serves every beam colour.

**Engine plume** — a sustained `ParticleAtom`, intensity driven by throttle through
`dynamic_params`. Owned locally by `EnginePlumePlayer`, updated by `ThrusterComponent`.

**Engine streamer** (2026-11-29) — a world-space ribbon behind each `EngineEmpty_*` marker
(markers come from B-coded faces, system-ship.md §Faction colour scheme). `ShipFactory` adds
one `EngineStreamer` (`MeshInstance3D`, `top_level`) under each marker. Each frame it keeps a
point history: a new point when the marker has moved `streamer_sample_distance` from the last
one, points older than `streamer_lifetime` dropped, at most `streamer_max_points`. It rebuilds
one flat ribbon (in the XZ plane, so the top-down camera sees its full width) whose width and
alpha fall from head to tail. Colour = the faction `engine_color`, carried in vertex colour,
so every streamer shares one additive unshaded material. A ship at rest has no trail (no new
points; old ones expire). Pure visual: reads the marker's `global_position`, writes no ship
state, so replicas get streamers for free. Not built on a headless (dedicated server) process;
skipped while not visible in the tree (non-shown instances). Tunables: `GameplayBalance`
"Ship Visuals" group (`streamer_lifetime`, `streamer_sample_distance`, `streamer_max_points`,
`streamer_width`, `streamer_alpha`).

**Impact** — a one-shot spark burst oriented to the surface normal: `impact_hull` or
`impact_shield` by `surface_type`.

**Shield ripple** — a `MeshAtom`/shader effect on the ship's `ShieldMesh`, driven locally
by `ShieldEffectPlayer` from a `ShaderMaterial`'s hit-origin uniforms. `ShieldEffectPlayer`
subscribes to `GameEventBus.shield_hit` itself and reacts only to its own ship;
`EffectsService` does nothing for `shield_hit`. One generic
`shield_ripple` composite (intensity/colour are caller params, not separate Resources).

**Explosion** — a one-shot composite layering `LightAtom` flash, `ParticleAtom` fireball,
`MeshAtom` shockwave ring, and `ParticleAtom` debris, each with its own delay and authored
per-layer scale. A single generic `explosion` composite drives all size tiers: the ship's
`explosion` effect slot (`ShipDefinition.effects`) is a bare id or `{id, scale}` (the
corvette uses `scale` 1.5). `EffectsService` caches the slot per `net_id` at `ship_spawned`
and multiplies the master `scale` into every layer's authored scale on `ship_destroyed`.

**Warp field** — a sustained composite (`warp_field`: `MeshAtom` distortion shell +
`ParticleAtom` streaks), spawned at the ship by `EffectsService` while `warp_state_changed`
reports `CHARGING`, stopped on any other state and on `shown_location_changed`. Only a ship
whose `effects` has a `warp_field` slot gets it; no ship has one now.

**Warp transition visuals (Q4, Q5)** are not composites. They are client nodes owned by
`WarpEffect` (`gameplay/effects/WarpEffect.gd`, `system-locations/system-warp_transition.md §2`):
- `WarpStreakView` — in-system transit view in its own `World3D`: fleet stand-ins
  (`ShipFactory.build_visual`), streaks that follow the sampled transit speed, the 180° flip.
- `FoldCharge` — interstellar fold: halo + light + screen-space distortion on the charging lead
  and the owner's fleet within `escort_warp_radius` (on `warp_charge_started` with `jump`), pop on
  departure, fade on interrupt, arrival ring.
- `WarpEffect` itself — the white flash and dark hold of a jump, `cinematic_active_changed`.

---

## 7. Signals

`EffectsService` is a client autoload. It listens only to `GameEventBus` (the client mirror
of the shown instance, `core_spec.md §5.1`).

| Signal | Payload | Source | `EffectsService` action |
|---|---|---|---|
| `effect_requested` | `effect_id: String, position: Vector3, params: Dictionary` | Any system (Asteroid) | Spawns the composite at `position` with `params` |
| `projectile_hit` | `position: Vector3, normal: Vector3, surface_type: String` | ProjectileManager, GuidedProjectilePool | `impact_hull` / `impact_shield`, oriented to `normal` |
| `shield_hit` | `ship: Node3D, hit_position_local: Vector3` | DamageResolver | None (the ship's `ShieldEffectPlayer` listens itself) |
| `ship_spawned` | `ship: Node` | ShipFactory | Caches the ship's `explosion` slot by `net_id` |
| `ship_destroyed` | `ship: Node, position: Vector3, faction: String` | DamageResolver, LocationBoundary | Spawns the cached explosion; a null ship is found through `InstanceRelay.event_net_ids` |
| `missile_detonated` | `position: Vector3, explosion_id: String` | GuidedProjectilePool | Spawns `explosion_id` |
| `warp_state_changed` | `ship: Node, old_state: String, new_state: String` | WarpDrive | Starts the ship's `warp_field` on `CHARGING`, stops it on other states |
| `shown_location_changed` | `location_id: StringName` | LocationManager | Stops every warp field |

Local effects (muzzle flash, beam, engine plume) use direct calls, not bus signals.

---

## 8. The Effects Editor (dev tool)

> **Not built yet** (D-22). There is no `tools/effects_editor/`; effect content is authored as
> `.tres` (and generated by `tools/generate_effects_content.gd`). The design below stays for a
> later item.

A standalone in-editor authoring scene, in the pattern of the existing Ship Viewer. It
is a development tool, not a shipped feature. It owns no game logic — it drives the same
compositor the game uses, so what it previews is exactly what the game renders.

**Layout:**
- **Left panel — library.** All existing composite `EffectResource`s and all shared
  atom `.tres` files, browseable and selectable.
- **Center — preview viewport.** A 3D viewport that fires the selected composite on
  demand, with a reset/clear control and a fire control. Uses the real renderer,
  shaders, and lighting.
- **Right panel — composition editor.** The selected effect's layer list. Each layer is
  expandable to edit its atom reference, delay, scale, and offset inline. Inline atoms
  edit their parameters here; shared atoms show a reference that can be swapped.

**Authoring loop:** top-down for creation, bottom-up for reuse. You create a composite
and define its atoms inline; when you recognize an atom should be shared (an
`explosion_flash` reused across tiers), you promote the inline atom to a saved `.tres`
and the layer references it. Appearance work happens in Godot's VisualShader editor —
the effects editor references the materials produced there; it does not author shaders.

**Preview trigger:** to be decided in dev-spec — manual fire control vs. auto-replay on
parameter change. Recommendation: manual fire, since auto-replay on every keystroke is
distracting for sustained effects.

A dedicated tier 3 dev spec covers the editor's construction. This section establishes
its role and boundaries only.

---

## 9. Performance Instrumentation

| Metric | Name |
|---|---|
| Pool construction at startup | `EffectsService.pool_build` |
| Active atom instances (count) | `EffectsService.active_atoms` |
| Active sustained composites (count) | `EffectsService.active_sustained` |
| Pool reclaim pass | `EffectsService.pool_reclaim` |
| Composite spawn (per one-shot effect) | `EffectsService.composite_spawn` |
| Engine streamer ribbon rebuild (per streamer) | `EngineStreamer.update` |


`EffectsService.pool_build` wraps pool construction in `_ready()`.
`EffectsService.composite_spawn` wraps each one-shot composite dispatch.
`EffectsService.pool_reclaim` wraps the periodic reclaim pass.
`EffectsService.active_atoms` and `active_sustained` are set each frame.
There is no `BeamRenderer` metric (D-23).

---

## 10. Files

```
/core/
    /resources/
        /effects/
            AtomResource.gd                     ← abstract base
            ParticleAtomResource.gd
            MeshAtomResource.gd
            LightAtomResource.gd
            DecalAtomResource.gd
            CompositeLayerResource.gd
            EffectResource.gd                   ← the composite

/gameplay/
    /effects/
        EffectsService.gd                       ← autoload; GameEventBus subscriber; owns compositor + pools
        EffectPool.gd                           ← generic ring-buffer pool
        MuzzleFlashPlayer.gd                    ← local to WeaponModel; no bus
        BeamRenderer.gd                         ← local to WeaponModel; no bus
        EnginePlumePlayer.gd                    ← local to EngineEmpty; no bus; sustained
        ShieldEffectPlayer.gd                   ← local to ShieldMesh; called by EffectsService
        EffectsUtils.gd                         ← shared utilities; canonical mesh Y-axis correction
        ParticleAtomNode.gd, MeshAtomNode.gd, LightAtomNode.gd   ← runtime atom nodes
        WarpEffect.gd, WarpStreakView.gd, FoldCharge.gd          ← warp transition visuals (client)

/tools/
    generate_effects_content.gd                 ← writes the atom / composite .tres content

/content/
    /effects/
        /atoms/<id>/atom.tres                   ← 17 shared atoms: light_flash, light_muzzle_glow,
                                                   light_point, mesh_beam, mesh_muzzle_glow, mesh_shockwave,
                                                   mesh_sphere_flash, mesh_warp_shell, particle_debris,
                                                   particle_engine_plume, particle_fireball, particle_muzzle_flame,
                                                   particle_muzzle_puff, ... (ls content/effects/atoms)
        /composites/<id>/effect.tres            ← 16 composites: beam_laser, engine_plume_standard, explosion,
                                                   impact_hull, impact_shield, muzzle_autocannon, muzzle_beam_glow,
                                                   muzzle_beam_ignite, muzzle_lazer, muzzle_missile_launch,
                                                   muzzle_plasma_burst, muzzle_pulse_laser, shield_ripple,
                                                   trail_ballistic, trail_missile_exhaust, warp_field
```

**Files retired:** `system-combat_vfx.md` and its `VFXManager.gd` / category-specific
effect Resources are superseded by this system.

### Migration status & follow-ups

The architecture, runtime, content, and signal/autoload wiring are implemented and
boot clean. `ContentRegistry` loads 17 atoms + 16 composites; `EffectsService` pools
and the compositor are live; impacts, muzzle flashes, beams, shield ripples, and
explosions route through the new model with behavior parity. The atom param contract
(§4 Dynamic Parameters) collapsed former colour/size variant families into generic
composites: `beam_laser_blue`+`beam_laser_red` → `beam_laser` (and `mesh_beam_*` →
`mesh_beam`); `shield_ripple_light`+`heavy` → `shield_ripple`;
`explosion_small`/`medium`/`large` → `explosion` (+ `scale` param). Per-instance colour,
alpha, and size are now caller params. Three items are
intentionally **shipped but not yet active**, matching prior behavior, and are
follow-ups (flagged, not regressions):

- **Engine plume** — `EnginePlumePlayer` + `engine_plume_standard` exist. `ShipFactory` now
  adds `EngineEmpty_*` markers from B-coded faces (system-ship.md §Faction colour scheme),
  but nothing attaches the player and there is no `ThrusterComponent` calling
  `set_intensity()`. Wiring it needs a thruster caller.
- **Projectile trails** — `trail_ballistic` / `trail_missile_exhaust` ship as disabled
  atoms (`pool_size = 0`), exactly as before. Enabling needs `ProjectileManager` to
  attach `projectile_trail` at spawn and manage trail lifetimes.
- **Warp field** — `EffectsService` starts it on `warp_state_changed == "CHARGING"` and stops
  it on any other state, but no ship references a `warp_field` composite yet; opt in via the
  ship `effects` key.

The screen-space companion (`CameraEffects`) remains out of scope for this system.

---

## 11. Dependencies

- `PerformanceMonitor` registered before `EffectsService` initializes
- `ContentRegistry` loaded before `EffectsService._ready()`; must scan
  `/content/effects/atoms/` and `/content/effects/composites/` at startup
- `GameEventBus.gd` defining all signals in §7 before `EffectsService` enters the tree (client mirror)
- `WeaponComponent.gd` — calls `MuzzleFlashPlayer` and `BeamRenderer` directly; caches
  references at `_ready()`
- `ThrusterComponent.gd` — calls `EnginePlumePlayer.set_intensity()` on throttle change
- `ShipFactory.gd` — attaches and initializes `EnginePlumePlayer`, `ShieldEffectPlayer`
  from the ship class's effect fields during assembly
- `ProjectileManager.cs` — projectile trails not wired (see Migration status);
  `GuidedProjectilePool` emits `missile_detonated`
- Camera system — must add `CameraEffects.gd` to own the screen-space side; out of scope
  for this spec beyond the contract that it subscribes to the same bus signals
- `EffectsUtils.gd` — must exist before `BeamRenderer` or any oriented `MeshAtom` is built
- Godot VisualShader editor — appearance is authored there; this system references the
  resulting `ShaderMaterial` resources

---

## 12. Assumptions

- `GPUParticles3D` is the particle renderer throughout; `CPUParticles3D` is not used
- Appearance is authored entirely in VisualShader; this system never generates shaders
- Atom mesh type is deferred to the implementing agent per atom, subject to the Y-axis
  correction in `EffectsUtils.gd`
- Explosion debris is purely visual; no `RigidBody3D` fragments are spawned
- All world-space spawn positions enforce `position.y = 0`, including debris and offsets
- Color and shader values are placeholder starting points; an art pass tunes them once
  combat and movement feel correct
- `ShieldMesh` is present on all ships regardless of shield capacity
- Screen-space effects are entirely out of scope here; `CameraEffects` is specified
  separately in the camera system
- The named-parameter (`dynamic_params`) mechanism stays minimal — it is an escape hatch
  for genuine runtime values (throttle, charge level), not a general scripting layer
- The effects editor is a dev tool with no presence in shipped builds

---

## 13. Success Criteria

- [ ] A new look is added by authoring a `ShaderMaterial` in VisualShader and pointing a
      new or existing atom `.tres` at it — no code, no new atom type
- [ ] A new effect is composed from existing atoms in a new `effect.tres` — no code
- [ ] A new atom *type* requires only a new `AtomResource` subclass and runtime node;
      the compositor is not modified
- [ ] An inline atom in a composite can be promoted to a shared `.tres` and referenced
      from multiple composites
- [ ] One-shot composites (explosion, impact, muzzle flash) fire and clean up without a
      retained handle; multiple instances sequence concurrently
- [ ] Sustained composites (engine plume, warp field, beam) return a handle and stop
      cleanly when the handle is told to stop
- [ ] Engine plume intensity responds to throttle via `dynamic_params` with no hardcoded
      values
- [ ] Multi-layer explosion fires each layer at its authored delay, scale, and offset
- [ ] The `explosion` composite at `scale` 1.0 and 1.5 reads visually distinct at gameplay distance
- [ ] Beam renders from `Muzzle` to hit point, updates each frame, disappears the same
      frame fire ceases or the weapon overheats
- [ ] Shield ripple activates on the correct ship's shield mesh on a shielded hit
- [ ] Warp field spawns at the ship on warp entry and stops on warp exit; the screen-space
      response is handled independently by `CameraEffects` from the same signal
- [ ] All world-space spawn positions enforce `position.y = 0`
- [ ] Setting `pool_size = 0` on any atom disables it with no errors
- [ ] (Not built) the effects editor previews a composite using the same compositor the game uses
- [ ] 50+ simultaneous active atom instances run within frame budget at 60fps
- [ ] `EffectsService.active_atoms` and `active_sustained` are visible in the PerformanceOverlay
- [ ] All effect and atom parameters are editable in the Inspector without opening a script
