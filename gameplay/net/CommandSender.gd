extends Node
class_name CommandSender

## Client half of the command path (system-command_input.md §3): encodes each
## ShipCommand and sends it unreliable to the server through the Session transport.
## The command names no ship; the server applies it to the sender's controlled ship.
## The server half (store, stale drop, timeout, apply, N-20) is in Session.


func send(cmd: ShipCommand) -> void:
	Session.to_server(Session.server_receive_command, [cmd.encode()], false, ShipCommand.WIRE_SIZE)
