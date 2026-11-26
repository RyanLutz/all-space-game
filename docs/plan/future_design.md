# Future design notes (out of scope for the instanced-multiplayer series)

User design decisions 2026-11-26. Not scheduled. Read before building any of these systems.

## Friendly
A friendly station or location belongs to the player's faction, to a faction the player has good standing
with, or is neutral.

## Player death and respawn
- "SHIP LOST" screen with the cause, then respawn at the last friendly station location visited
  ("visited" = warped into it until docking exists).
- Respawn ship: the same ship and loadout if insured; else a faction starter vessel.
- Multiplayer: each player respawns separately; the session continues.

## Escorts after the owner dies
- Escorts stay, finish their last order, then switch to defensive.
- Each escort retreats on its own at 50% hull (threshold adjustable later) and warps to the last friendly
  station the owner visited, where it waits.
- Retrieval: within 3 km of the owner, out of combat, waiting escorts rejoin the escort queue automatically.
- Destroyed escorts: insured escorts respawn at the last friendly station visited; uninsured escorts are gone.

## Pirate presence (replaces fixed respawn rules)
- Systems and locations are controlled by factions. Pirates are one of those factions.
- When a system or location is not secure, pirates warp into the surrounding lawless or unsecured systems
  from their controlled systems.
- A limit caps how many pirates can warp in, so a region never becomes an unplayable pirate swamp.
