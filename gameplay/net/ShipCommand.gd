extends RefCounted
class_name ShipCommand

## One physics tick of player intent (system-command_input.md §2).
## Built by the client (InputManager), applied by the server to Ship.input_*.

var tick: int = 0
var thrust: float = 0.0          # -1..1 → Ship.input_forward
var strafe: float = 0.0          # -1..1 → Ship.input_strafe
var aim_point: Vector3 = Vector3.ZERO   # Y = 0 → Ship.input_aim_target
var fire_mask: int = 0           # bit i → Ship.input_fire[i]
var pilot: bool = false          # built in Pilot mode: direct control (N-20)


func is_firing(group: int) -> bool:
	return (fire_mask >> group) & 1 == 1


## Neutral command: no thrust, no fire. The aim point is kept so the
## ship holds its heading instead of turning toward the world origin.
static func neutral(aim: Vector3) -> ShipCommand:
	var c := ShipCommand.new()
	c.aim_point = aim
	return c
