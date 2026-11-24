extends RefCounted
class_name ShipCommand

## One physics tick of player intent (system-command_input.md §2).
## Built by the client (InputManager), applied by the server to Ship.input_*.

const WIRE_SIZE := 16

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


## 16-byte wire form: tick u32, thrust s8, strafe s8, aim X/Z f32, fire u8, flags u8.
func encode() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(WIRE_SIZE)
	b.encode_u32(0, tick)
	b.encode_s8(4, int(round(clampf(thrust, -1.0, 1.0) * 127.0)))
	b.encode_s8(5, int(round(clampf(strafe, -1.0, 1.0) * 127.0)))
	b.encode_float(6, aim_point.x)
	b.encode_float(10, aim_point.z)
	b.encode_u8(14, fire_mask & 0xFF)
	b.encode_u8(15, 1 if pilot else 0)
	return b


static func decode(b: PackedByteArray) -> ShipCommand:
	if b.size() != WIRE_SIZE:
		return null
	var c := ShipCommand.new()
	c.tick = b.decode_u32(0)
	c.thrust = b.decode_s8(4) / 127.0
	c.strafe = b.decode_s8(5) / 127.0
	c.aim_point = Vector3(b.decode_float(6), 0.0, b.decode_float(10))
	c.fire_mask = b.decode_u8(14)
	c.pilot = b.decode_u8(15) & 1 == 1
	return c
