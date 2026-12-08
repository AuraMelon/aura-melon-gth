extends Node
## --worldtest: the neighbourhood is solid where it should be (lawns, sidewalks, house walls,
## roofs, the bridge) and open where it should be (the creek, the intro hole).
var main = null
var _fails: int = 0


func _check(c: bool, msg: String) -> void:
	print(("world ok: " if c else "world FAIL: ") + msg)
	if not c:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		await get_tree().process_frame


func _ready() -> void:
	await _frames(3)
	var p = main.player
	# --- intro: spawn on snow, the hole drops you into the town
	_check(main.place == main.Place.INTRO and p.camera.global_position.y > 15.0, "the game starts high in the sky above the snowy island")
	await _frames(200)
	_check(main.place == main.Place.INTRO, "you land on the island, not in the hole")
	_check(absf(p.ground_h - main.Config.INTRO_CENTER.y) < 0.3 and p.global_position.y < 0.5, "standing on the snow (ground %.2f)" % p.ground_h)
	var c: Vector3 = main.Config.INTRO_CENTER
	p.teleport_to(Vector2(c.x + 0.2, c.z + 0.1))
	await _frames(90)
	_check(main.place == main.Place.FALLING or main.place == main.Place.TOWN, "stepping over the glowing hole makes you fall in")
	await _frames(120)
	_check(main.place == main.Place.TOWN, "you arrive in the town")
	var s: Vector3 = main.town.spawn
	_check(p.head_pos2().distance_to(Vector2(s.x, s.z)) < 0.5 and absf(p.ground_h) < 0.05, "spawned on the backyard lawn")
	# --- house wall blocks the head
	var hz: float = -16.0            # front wall of the spawn house (north side, x = -2 centre)
	p.teleport_to(Vector2(-4.0, -12.0), 0.0)
	p.sim_input = Vector2(0, 1)      # walk forward (-z) into the front wall
	await _frames(150)
	p.sim_input = Vector2.ZERO
	_check(p.camera.global_position.z > hz + 0.15, "the house wall stops you (head z %.2f)" % p.camera.global_position.z)
	# --- roofs are solid: standing on the roof ridge
	p.teleport_to(Vector2(-2.0, -21.0))
	await _frames(3)
	p.global_position.y = 20.0
	await _frames(90)
	_check(p.ground_h > 7.0, "you can stand on a roof (ground %.2f)" % p.ground_h)
	# --- sidewalk curb is stepped onto
	p.teleport_to(Vector2(10.0, 2.0), PI)     # on the street, facing +z toward the south sidewalk
	p.sim_input = Vector2(0, 1)
	await _frames(70)
	p.sim_input = Vector2.ZERO
	_check(absf(p.ground_h - 0.12) < 0.03, "walked up the curb onto the sidewalk (ground %.2f)" % p.ground_h)
	# --- bridge over the creek, the creek itself is lower
	p.teleport_to(Vector2(main.town.CREEK_X, 0.0))
	await _frames(5)
	_check(p.ground_h > 0.15, "the footbridge holds you (ground %.2f)" % p.ground_h)
	p.teleport_to(Vector2(main.town.CREEK_X, 12.0))
	await _frames(90)
	_check(p.ground_h < -1.0, "the creek bed is below the lawns (ground %.2f)" % p.ground_h)
	# --- the black house: in through the front door, up the stairs, into the toilet
	var bh = main.town.black
	_check(bh != null, "the black house exists")
	var dw: Vector3 = bh.door_world
	p.teleport_to(Vector2(dw.x, dw.z + 2.5), 0.0)
	p.sim_input = Vector2(0, 1)
	await _frames(160)
	p.sim_input = Vector2.ZERO
	var hd: Vector3 = p.camera.global_position
	_check(bh.contains(hd) and absf(p.ground_h - 0.5) < 0.05, "walked in through the open front door (ground %.2f)" % p.ground_h)
	_check(main.world_env.environment == main.env_indoor, "it is darker inside")
	var st: Vector3 = bh.h.L(Vector3(5.2, 0, -0.2))
	p.teleport_to(Vector2(st.x, st.z), bh.h.yaw, 1.6)
	p.sim_input = Vector2(0, 1)
	await _frames(200)
	p.sim_input = Vector2.ZERO
	_check(p.ground_h > 3.3, "walked up the stairs (ground %.2f)" % p.ground_h)
	var tp: Vector3 = bh.portal_pos
	p.teleport_to(Vector2(tp.x, tp.z + 0.9), 0.0, tp.y + 1.5)
	await _frames(5)
	_check(absf(p.ground_h - 3.4) < 0.06 and main.place == main.Place.TOWN, "standing in the bathroom (ground %.2f)" % p.ground_h)
	p.left_hand.global_position = tp + Vector3(0, 0.05, 0)
	await _frames(5)
	_check(main.place == main.Place.WARPING, "putting a hand in the swirling toilet warps you")
	await _frames(90)
	_check(main.place == main.Place.FOREST, "you arrive in the dark forest")
	p.left_hand.position = Vector3(-0.28, 0.45, -0.35)
	_check(absf(p.ground_h) < 0.05 and main.world_env.environment == main.env_forest, "standing on the forest floor in the dark")
	_check(p.head_pos2().distance_to(Vector2(main.forest.center.x, main.forest.center.z)) < 1.0, "spawned in the middle of the forest")
	# walk a while: the trees are solid
	var f0: Vector2 = p.head_pos2()
	p.sim_input = Vector2(0, 1)
	await _frames(400)
	p.sim_input = Vector2.ZERO
	_check(p.head_pos2().distance_to(f0) > 3.0, "you can walk through the forest")
	# the far portal brings you back into the black house
	var ex: Vector3 = main.forest.exit_pos
	p.teleport_to(Vector2(ex.x, ex.z))
	await _frames(100)
	_check(main.place == main.Place.TOWN and bh.contains(p.camera.global_position) and absf(p.ground_h - 3.4) < 0.06, "the blue portal in the forest takes you back upstairs in the black house")
	print("WORLDTEST " + ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit()
