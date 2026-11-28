# Tier 2 → Tier 3 Spec Breakdown Plan

## Why This Is Needed

Several system specs have drifted from "design authority" into "implementation blueprint." They contain exact Resource field tables, step-by-step algorithms, exact node naming conventions, and detailed pseudocode. This makes them hard to change, hard to review, and creates tight coupling between design decisions and implementation details.

**Tier 2** = design authority. What the system does, why it exists, how it relates to other systems, and what success looks like. No code. No internal variable names. No step-by-step algorithms.

**Tier 3** = implementation detail. Full Resource schemas, exact algorithms, signal wiring tables, file paths, node trees, step-by-step build instructions. These can be phased, per-feature, or per-session.

---

## Specs Requiring Breakdown

| System | Status | Why It's Too Technical | Tier 3 Breakdown Strategy |
|---|---|---|---|
| `system-ship` | **Too technical** | 12 complete Resource definitions with every field, exact node naming convention, 12-step spawn flow, exact vertex color mapping | Extract into `phase-ship_spawn_pipeline.md`, `phase-ship_part_assembly.md`, `phase-ship_visual_customization.md` |
| `system-physics` | **Too technical** | Exact `RigidBody3D` property values, 7-step per-frame pipeline, exact formulas, velocity-write prohibitions | Extract into `phase-physics_forces.md`, `phase-physics_assisted_steering.md`, `phase-physics_alignment_drag.md` |
| `system-weapons` | **Too technical** | 7 complete Resource definitions, 10-step damage resolution pipeline, exact heat/power/shield behavior rules, exact projectile pool architecture | Extract into `phase-weapon_archetypes.md`, `phase-damage_resolution.md`, `phase-projectile_pools.md`, `phase-weapon_heat_power.md` |
| `system-chunk_streamer` | **Too technical** | 25+ exact Resource fields, exact chunk coordinate math, exact RNG seeding sequence, step-by-step asteroid placement algorithm | Extract into `phase-chunk_lifecycle.md`, `phase-asteroid_generation.md`, `phase-debris_system.md` |
| `system-vfx` | **Too technical** | 6 complete Resource definitions, exact node tree diagrams, exact `MultiMesh` buffer descriptions, step-by-step spawn/sequencing logic | Extract into `phase-vfx_pools.md`, `phase-local_effect_players.md`, `phase-shader_integration.md` |
| `system-tactical_mode` | **Too technical** | Exact Resource definitions, exact data model rules, exact behavioral subsections 5.1–5.9, exact signal payload tables | Extract into `phase-selection_system.md`, `phase-order_routing.md`, `phase-escort_queue.md`, `phase-stance_system.md`, `phase-formation_controller.md` |
| `system-galaxy_map` | **Too technical** | 20+ exact `GalaxyMapConfig` fields, exact `MultiMesh` buffer descriptions, exact LOD thresholds, exact shader parameters | Extract into `phase-galaxy_catalog.md`, `phase-galaxy_lod_system.md`, `phase-galaxy_navigation.md` |
| `system-solar_system` | **Too technical** | 5 complete Resource definitions, exact scene tree, exact warp state machine, exact coordinate rules, exact orbital drift batch loop | Extract into `phase-solar_generation.md`, `phase-warp_drive.md`, `phase-origin_shifting.md`, `phase-exclusion_zones.md` |
| `system-game_event_bus` | **Too technical** | 90-line verbatim GDScript signal-definition block — this is literally code in a tier 2 spec | Extract GDScript block into a `SIGNAL_CATALOG.md` reference doc; keep tier 2 as contract only |
| `system-performance_monitor` | **Borderline** | Exact method signatures, literal font names, ASCII overlay format | Move method signatures and overlay format to a `phase-performance_overlay.md`; keep tier 2 as contract only |

---

## Tier 3 Spec Template

Each tier 3 spec must follow this structure:

```
# [System] — [Phase/Feature Name]
*Tier 3 — Implementation Spec*

## Overview
What this phase builds and why it is sequenced here.

## Prerequisites
What must exist before this phase can be built (dependencies on other tier 3 phases).

## Resource Schema
Full field tables for any Resources created or modified in this phase.

## Algorithms
Step-by-step logic with GDScript pseudocode where helpful.

## Signal Wiring
Exact signal connections: emitter → signal → listener → handler method.

## Node Tree
Exact scene tree structure with node names and types.

## Files
Exact file paths for all files created or modified.

## Performance Instrumentation
Which metrics to add and where.

## Build Order
Step-by-step implementation order within this phase.

## Success Criteria
Concrete, testable checklist.
```

---

## File Structure

```
/docs/spec/
    core_spec.md                               ← tier 1 (unchanged)
    system-ship/
        system-ship.md                          ← tier 2 (cleaned)
        phase-1-spawn_pipeline.md
        phase-2-part_assembly.md
        phase-3-visual_customization.md
    system-weapons/
        system-weapons.md                     ← tier 2 (cleaned)
        phase-1-archetypes.md
        phase-2-damage_resolution.md
        phase-3-projectile_pools.md
        phase-4-heat_power.md
    ... (etc)
```

---

## Recommended Build Priority

Not all tier 3 specs need to be written immediately. Prioritize by:
1. **Blockers** — specs that other systems depend on
2. **Instability** — specs where the code review found the most conflicts with the spec
3. **Active development** — systems being worked on in the next 2–3 phases

**Priority 1 (write next):**
- `system-weapons/phase-2-damage_resolution.md` — the code review found the damage pipeline is completely missing. The spec describes a 10-step pipeline that doesn't exist in code.
- `system-weapons/phase-4-heat_power.md` — WeaponComponent and HardpointComponent use `_process` instead of `_physics_process`, making fire rates framerate-dependent.
- `system-game_event_bus/SIGNAL_CATALOG.md` — the signal catalog is the contract everything else depends on.

**Priority 2 (write after Priority 1):**
- `system-tactical_mode/phase-5-stance_system.md` — stance enum was a cross-cutting conflict
- `system-tactical_mode/phase-6-formation_controller.md` — formation logic uses instance IDs instead of node references
- `system-ship/phase-1-spawn_pipeline.md` — ShipFactory embeds too many hardcoded defaults

**Priority 3 (defer until needed):**
- `system-galaxy_map/` phases — system is functional but has architectural debt
- `system-solar_system/` phases — system is functional but GameOrchestrator couples too tightly
- `system-vfx/` phases — cosmetic systems, can be deferred
- `system-chunk_streamer/` phases — system is functional, debt is manageable

---

## How Tier 2 Specs Will Be Cleaned

For each overly-technical tier 2 spec, the cleanup process is:

1. **Remove** all Resource field tables with > 10 fields. Replace with a summary paragraph naming the Resource and what it conceptually holds.
2. **Remove** all step-by-step algorithms. Replace with a conceptual description of what the algorithm achieves.
3. **Remove** all exact node naming conventions. Replace with a pattern description.
4. **Remove** all exact file path tables. Replace with a directory structure diagram.
5. **Remove** all verbatim code blocks. Replace with a reference to the tier 3 spec.
6. **Keep** the Overview, Architecture diagram, Design Goals, Dependencies, Assumptions, and Success Criteria.
7. **Keep** high-level JSON/Resource format descriptions (schema shape, not every field).
8. **Keep** Performance Instrumentation as a contract (metric names and what they measure, not how to implement).

---

## Next Steps

1. Approve this plan
2. Execute Priority 1 tier 3 specs (starting with damage resolution)
3. Clean the corresponding tier 2 specs in parallel
4. Repeat for Priority 2 and 3
