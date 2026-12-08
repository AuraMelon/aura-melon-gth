extends Node
## --nettest=A / =B : connect to a local relay, swap poses, confirm the other player is received.
const Netcode = preload("res://scripts/net/netcode.gd")
const Config = preload("res://scripts/config.gd")
var main = null
var tag: String = "A"
var _seen: bool = false


func _ready() -> void:
	main.set("_nettest", true)
	var url: String = "ws://127.0.0.1:%d" % Config.SERVER_PORT
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--neturl="):
			url = a.substr(a.find("=") + 1)
	main.net.start_client(url, "nettest", 0 if tag == "A" else 1)
	main.net.remote_updated.connect(_on_remote)
	var mine: float = 10.0 if tag == "A" else 20.0
	var t: float = 0.0
	while t < 8.0:                 # keep pushing the whole window so both sides overlap
		if main.net.connected:
			var h := Transform3D(Basis(), Vector3(mine, 1.0, 0.0))
			main.net.send_pose(Netcode.encode(h, h, h, 0.0, 0.0, 1))
		await get_tree().create_timer(0.1).timeout
		t += 0.1
	print("NETTEST %s %s" % [tag, "PASS" if _seen else "FAIL"])
	get_tree().quit(0 if _seen else 1)


func _on_remote(_id: int, pose: Dictionary) -> void:
	var want: float = 20.0 if tag == "A" else 10.0
	if absf((pose["head"] as Transform3D).origin.x - want) < 0.5:
		_seen = true
