extends Node
## Internet multiplayer for Modded by Aura Melon.
##
## Players connect to a small WebSocket relay (the SAME game binary run with `--server`). Each
## client sends its pose - head, both hands, grip amounts and which area it is in - about
## Config.NET_HZ times a second; the relay forwards it to the other clients in the same room code.
## No game logic runs on the server, it only relays poses, so a tiny/cheap host can serve a
## friends-sized lobby. Every remote avatar's arms are solved locally from its hands, exactly like
## your own, so the network only carries a few transforms per player.
##
## The RPC methods live on this node, which is at the same scene path (/root/Main/Net) on the
## server and every client, so Godot's high-level multiplayer matches them up.

signal remote_updated(id: int, pose: Dictionary)
signal remote_left(id: int)

var is_server: bool = false
var is_host: bool = false        # we are hosting on this device (server AND a player)
var announce_port: int = 9001    # UDP port used to find a host on the same WiFi
var connected: bool = false
var my_room: String = ""
var my_color: int = 0

var _peer: WebSocketMultiplayerPeer
var _room_of: Dictionary = {}       # server: peer id -> room code
var _color_of: Dictionary = {}      # server: peer id -> colour index


func start_client(url: String, room: String, color: int) -> void:
	my_room = room
	my_color = color
	_peer = WebSocketMultiplayerPeer.new()
	var err: int = _peer.create_client(url)
	if err != OK:
		push_warning("net: could not open a client for %s (err %d)" % [url, err])
		return
	multiplayer.multiplayer_peer = _peer
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: connected = false)
	multiplayer.server_disconnected.connect(func() -> void: connected = false)
	print("net: connecting to ", url)


func start_server(port: int) -> void:
	is_server = true
	_peer = WebSocketMultiplayerPeer.new()
	var err: int = _peer.create_server(port)
	if err != OK:
		push_error("net: could not listen on port %d (err %d)" % [port, err])
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = _peer
	multiplayer.peer_disconnected.connect(_on_server_peer_left)
	print("relay listening on ws port %d" % port)


## Host on THIS device over the local network: we are the relay and also a player. One tap, no
## accounts, no outside server - anyone on the same WiFi can join by our IP (or by FIND).
func start_host(port: int, room: String, color: int) -> void:
	is_host = true
	my_room = room
	my_color = color
	_peer = WebSocketMultiplayerPeer.new()
	var err: int = _peer.create_server(port)
	if err != OK:
		push_warning("net: could not host on port %d (err %d)" % [port, err])
		is_host = false
		return
	is_server = true
	connected = true
	multiplayer.multiplayer_peer = _peer
	multiplayer.peer_disconnected.connect(_on_server_peer_left)
	_start_announce(port)
	print("net: hosting on ", local_ip(), ":", port)


## Best WiFi/LAN address of this device, for a friend to type in.
func local_ip() -> String:
	for a: String in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			return a
	return "127.0.0.1"


# --- find a host on the same WiFi by UDP broadcast ---
var _announce: PacketPeerUDP
var _finder: PacketPeerUDP

func _start_announce(port: int) -> void:
	_announce = PacketPeerUDP.new()
	_announce.set_broadcast_enabled(true)
	_announce.set_dest_address("255.255.255.255", announce_port)


func _poll_announce(port: int) -> void:
	if _announce != null:
		_announce.put_packet(("AURAMELON:%d" % port).to_utf8_buffer())


## Listen briefly for a host's broadcast; returns its "ip:port" or "" if none found.
func find_host_url() -> String:
	if _finder == null:
		_finder = PacketPeerUDP.new()
		_finder.bind(announce_port)
	var tries: int = 0
	while tries < 1 and _finder.get_available_packet_count() > 0:
		var pkt: PackedByteArray = _finder.get_packet()
		var ip: String = _finder.get_packet_ip()
		var txt: String = pkt.get_string_from_utf8()
		if txt.begins_with("AURAMELON:"):
			return "ws://%s:%s" % [ip, txt.substr(10)]
	return ""


func _on_connected() -> void:
	connected = true
	rpc_id(1, "join", my_room, my_color)
	print("net: connected, joined room ", my_room)


func _on_server_peer_left(id: int) -> void:
	_room_of.erase(id)
	_color_of.erase(id)
	rpc("peer_left", id)        # clients ignore ids they are not tracking


# ---------------------------------------------------------------- client -> server

@rpc("any_peer", "reliable")
func join(room: String, color: int) -> void:
	if not is_server:
		return
	var id: int = multiplayer.get_remote_sender_id()
	_room_of[id] = room
	_color_of[id] = color


@rpc("any_peer", "unreliable_ordered")
func push(data: PackedFloat32Array) -> void:
	if not is_server:
		return
	var id: int = multiplayer.get_remote_sender_id()
	var room: String = _room_of.get(id, "")
	if room == "":
		return
	for other: int in _room_of:
		if other != id and _room_of[other] == room:
			rpc_id(other, "recv", id, int(_color_of.get(id, 0)), data)
	# the host is a player too, so it sees clients in its own room
	if is_host and room == my_room:
		remote_updated.emit(id, decode(data, int(_color_of.get(id, 0))))


## Host: send our own pose to every client in our room.
func host_send(data: PackedFloat32Array) -> void:
	if not is_host:
		return
	for peer: int in _room_of:
		if _room_of[peer] == my_room:
			rpc_id(peer, "recv", 1, my_color, data)


# ---------------------------------------------------------------- server -> client

@rpc("authority", "unreliable_ordered")
func recv(id: int, color: int, data: PackedFloat32Array) -> void:
	if data.size() >= 24:
		remote_updated.emit(id, decode(data, color))


@rpc("authority", "reliable")
func peer_left(id: int) -> void:
	remote_left.emit(id)


## Switch to a different room code (the retro computer calls this). The relay just updates our room.
func set_room(room: String) -> void:
	my_room = room
	if connected and not is_server:
		rpc_id(1, "join", room, my_color)


func send_pose(data: PackedFloat32Array) -> void:
	if connected and not is_server:
		rpc_id(1, "push", data)


# ---------------------------------------------------------------- pose encoding

static func _q(b: Basis) -> Quaternion:
	return b.orthonormalized().get_rotation_quaternion()


## head / left / right are global transforms; gl, gr are grip 0..1; area is 0 intro, 1 town, 2 forest.
static func encode(head: Transform3D, left: Transform3D, right: Transform3D, gl: float, gr: float, area: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for tr: Transform3D in [head, left, right]:
		var p: Vector3 = tr.origin
		var q: Quaternion = _q(tr.basis)
		out.append_array([p.x, p.y, p.z, q.x, q.y, q.z, q.w])
	out.append_array([gl, gr, float(area)])
	return out


static func decode(d: PackedFloat32Array, color: int) -> Dictionary:
	var tr := func(o: int) -> Transform3D:
		return Transform3D(Basis(Quaternion(d[o + 3], d[o + 4], d[o + 5], d[o + 6])), Vector3(d[o], d[o + 1], d[o + 2]))
	return {
		"head": tr.call(0), "left": tr.call(7), "right": tr.call(14),
		"gl": d[21], "gr": d[22], "area": int(d[23]), "color": color,
	}
