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
	_check(main.place == main.Place.INTRO, "the game starts on the snowy island")
	_check(absf(p.ground_h - main.Config.INTRO_CENTER.y) < 0.3, "standing on the snow (ground %.2f)" % p.ground_h)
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
	print("WORLDTEST " + ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit()
