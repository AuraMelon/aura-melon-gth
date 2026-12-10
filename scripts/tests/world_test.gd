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
	if OS.get_environment("OWNERONLY") != "":
		await _owner_test()
		print("WORLDTEST " + ("PASS" if _fails == 0 else "FAIL"))
		get_tree().quit()
		return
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
	var st: Vector3 = bh.h.L(Vector3(5.0, 0, -0.55))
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
	# --- Dreamcore: you surface in the pond, the hills are solid, the eyes open the gate
	main.go_dream(false)
	await _frames(10)
	var dc = main.dreamcore
	_check(main.place == main.Place.DREAM, "you can reach Dreamcore")
	_check(p.ground_h - dc.c.y > -0.6 and not dc.underwater(p.camera.global_position), "you arrive in the shallows at the pond's edge, head above water (ground %.2f)" % (p.ground_h - dc.c.y))
	p.teleport_to(Vector2(dc.c.x, dc.c.z))
	await _frames(10)
	_check(main.world_env.environment == main.env_underwater, "the middle of the pond is deep and looks like underwater")
	p.teleport_to(Vector2(dc.spawn.x, dc.spawn.z), PI)
	p.sim_input = Vector2(0, 1)
	await _frames(300)
	p.sim_input = Vector2.ZERO
	_check(p.ground_h - dc.c.y > 0.0 and main.world_env.environment == main.env_dream, "walked out of the pond onto the grass (ground %.2f)" % (p.ground_h - dc.c.y))
	# a hand shoved under the hills comes back up on top of them (no getting stuck in the ground)
	p.enabled = false
	var under: Vector3 = p.to_local(p.camera.global_position + Vector3(0.3, -2.5, -0.3))
	for i in 4:
		p.gorilla_step(1.0 / 60.0, [under, Vector3(0.28, 0.45, -0.35)])
	var fl: Vector3 = p.loco.follower[0]
	_check(fl.y >= dc.c.y + dc.height(fl.x - dc.c.x, fl.z - dc.c.z) - 0.01, "a hand pushed into the hills stays on top of them")
	p.enabled = true
	for spot: Vector2 in [Vector2(20, 30), Vector2(-50, -20), Vector2(60, -10), Vector2(-20, 70)]:
		p.teleport_to(Vector2(dc.c.x + spot.x, dc.c.z + spot.y))
		await _frames(20)
		var want: float = dc.height(spot.x, spot.y) + dc.c.y
		_check(absf(p.ground_h - want) < 0.25, "the hills are solid at %s (ground %.2f, hill %.2f)" % [spot, p.ground_h, want])
	var tw: Vector3 = dc.tower_pos
	p.teleport_to(Vector2(tw.x + 3.3, tw.z), NAN, tw.y + 30.0)
	await _frames(30)
	_check(p.ground_h > tw.y + 12.5, "you can stand on the water tower's balcony (ground %.2f)" % (p.ground_h - tw.y))
	# the rope on the water tower: grab it, pull down to climb, let go and fall
	var rope = dc.ropes[0]
	var rp0: Vector3 = rope.point(rope.length - 1.0)
	p.teleport_to(Vector2(rp0.x - 0.4, rp0.z), -PI * 0.5)
	await _frames(20)
	p.debug_grip = [1.0, 0.0]
	var hl: Vector3 = p.to_local(rope.point(rope.length - 1.3))
	p.left_hand.position = hl
	await _frames(3)
	_check(p._rope_hold[0] != null, "squeezing grip on the rope grabs it")
	var y0: float = p.camera.global_position.y
	for k in 30:
		p.left_hand.position = hl + Vector3(0, -0.6 * float(k + 1) / 30.0, 0)
		await _frames(1)
	await _frames(5)
	var y1: float = p.camera.global_position.y
	_check(y1 - y0 > 0.4, "pulling down on the rope hauls you up (%.2f m)" % (y1 - y0))
	p.debug_grip = [0.0, 0.0]
	await _frames(2)
	_check(p._rope_hold[0] == null, "letting go of grip lets go of the rope")
	p.debug_grip = null
	p.left_hand.position = Vector3(-0.28, 0.45, -0.35)
	await _frames(90)
	_check(p.ground_h > dc.c.y - 5.0 and p.camera.global_position.y < y1, "and you drop back down")

	# lights out: 30 s after the first eye, 20 s of dark with a huge monster; only the pond is safe
	dc.reset_eyes()
	var gotc := [0]
	dc.caught.connect(func() -> void: gotc[0] += 1)
	p.teleport_to(Vector2(dc.c.x + 60.0, dc.c.z + 20.0))
	await _frames(5)
	dc.touch_eye(0)
	await _frames(int(89.0 * 60))
	_check(not dc.dark, "still light just before 90 s")
	await _frames(int(1.5 * 60))
	_check(dc.dark and main._torch.visible and main.world_env.environment == main.env_dream_dark, "90 s after the first eye: click, dark, head torch on")
	_check(dc._monster != null and dc._monster.visible, "and the monster is out there")
	var mh: float = 0.0
	for m in dc._monster.find_children("*", "MeshInstance3D", true, false):
		mh = maxf(mh, (m as MeshInstance3D).get_aabb().size.y)
	_check(dc.MONSTER_HEIGHT >= 8.0, "it is huge (%.0f m tall)" % dc.MONSTER_HEIGHT)
	p.teleport_to(Vector2(dc.c.x, dc.c.z))
	await _frames(240)
	_check(gotc[0] == 0, "it can't get you in the pond")
	_check(Vector2(dc._monster.global_position.x - dc.c.x, dc._monster.global_position.z - dc.c.z).length() > dc.POND_R + 3.0, "it stays out of the water")
	var mpos: Vector3 = dc._monster.global_position
	var away := Vector2(mpos.x - dc.c.x, mpos.z - dc.c.z).normalized()
	p.teleport_to(Vector2(dc.c.x + away.x * (dc.POND_R + 14.0), dc.c.z + away.y * (dc.POND_R + 14.0)))
	await _frames(150)
	_check(gotc[0] >= 1 and dc.in_pond(p.camera.global_position), "out of the water it catches you, and you wake in the pond")
	await _frames(int(16.0 * 60))
	_check(not dc.dark and not dc._monster.visible and not main._torch.visible, "after 20 s the lights come back and it is gone")
	dc.reset_eyes()

	# the eyes: touching one turns it red; the gate stays shut until all five are red
	_check(dc.houses.size() == 5 and dc.eyes.size() == 6, "five houses and the water tower, one eye each")
	var gp: Vector3 = dc.gate_pos
	p.teleport_to(Vector2(gp.x, gp.z))
	await _frames(10)
	var ex0: Vector3 = dc.exit_pos
	p.sim_input = Vector2(0, 1)
	_face_toward(p, ex0)
	await _frames(240)
	p.sim_input = Vector2.ZERO
	_check(main.place == main.Place.DREAM, "the shut gate keeps you out")
	for k in dc.eyes.size():
		var e: Dictionary = dc.eyes[k]
		var hp2: Vector3 = (e["pos"] as Vector3) + (e["normal"] as Vector3) * 0.3
		p.teleport_to(Vector2(hp2.x + (e["normal"] as Vector3).x * 0.8, hp2.z + (e["normal"] as Vector3).z * 0.8))
		await _frames(3)
		p.right_hand.global_position = hp2
		await _frames(3)
		p.right_hand.position = Vector3(0.28, 0.45, -0.35)
		_check(e["red"], "touching eye %d turns it red" % (k + 1))
		if k < dc.eyes.size() - 1:
			_check(not dc.gate_open, "the gate stays shut with %d of %d red" % [k + 1, dc.eyes.size()])
	_check(dc.gate_open, "all five red: the gate opens")
	await _frames(200)
	p.teleport_to(Vector2(gp.x, gp.z))
	await _frames(10)
	p.sim_input = Vector2(0, 1)
	_face_toward(p, ex0)
	await _frames(300)
	p.sim_input = Vector2.ZERO
	_check(main.place == main.Place.SLIDING, "through the open gate, the hole pulls you in (place %d)" % main.place)
	await _frames(560)
	_check(main.place == main.Place.TOWN, "and drops you back home in the town (place %d)" % main.place)
	# --- the purple slide: a real hole in the forest floor, one continuous ride out of the hillside
	main.go_forest(false)
	await _frames(10)
	var hole: Vector3 = main.forest.hole_pos
	var sl = main.slide
	_check(sl.length > 120.0, "the slide is one long tube (%.0f m)" % sl.length)
	p.teleport_to(Vector2(hole.x + 3.0, hole.z))
	await _frames(10)
	_check(p.ground_h > -0.1, "the forest floor around the slide's mouth is solid")
	p.teleport_to(Vector2(hole.x, hole.z))
	await _frames(10)
	_check(main.place == main.Place.SLIDING, "stepping into the hole drops you into the slide (place %d)" % main.place)
	var t0: int = Engine.get_process_frames()
	var deepest: float = 0.0
	while main.place == main.Place.SLIDING and Engine.get_process_frames() - t0 < 3600:
		deepest = minf(deepest, p.camera.global_position.y - hole.y)
		await get_tree().process_frame
	var secs: float = float(Engine.get_process_frames() - t0) / 60.0
	_check(main.place == main.Place.DREAM, "the slide comes out in Dreamcore (place %d, %.1f s)" % [main.place, secs])
	_check(secs > 6.0 and secs < 30.0, "the ride takes a sensible time (%.1f s)" % secs)
	_check(main.max_ride_jump < 0.6, "no cut or teleport on the way (biggest step %.2f m)" % main.max_ride_jump)
	_check(deepest < -50.0, "it goes deep under the ground (%.0f m)" % deepest)
	var out: Vector3 = p.camera.global_position
	_check(Vector2(out.x - sl.exit_pos.x, out.z - sl.exit_pos.z).length() < 3.0 and Vector2(out.x - dc.spawn.x, out.z - dc.spawn.z).length() > 40.0, "you come out of the hillside at the edge, not at the pond")
	await _frames(120)
	var gr: float = dc.c.y + dc.height(p.camera.global_position.x - dc.c.x, p.camera.global_position.z - dc.c.z)
	_check(main.place == main.Place.DREAM and absf(p.ground_h - gr) < 0.5 and Vector2(p.camera.global_position.x - dc.c.x, p.camera.global_position.z - dc.c.z).length() < dc.SLIDE_WALL_Z, "and land on the grass inside Dreamcore (ground %.2f)" % (p.ground_h - gr))

	# --- the forest chaser: silent, only comes for you inside its radius, and catches
	var got := [false]
	main.forest.caught.connect(func() -> void: got[0] = true)
	main.go_forest(false)
	await _frames(10)
	main.forest._hunt_t = main.forest.HUNT_DELAY - 0.05
	await _frames(10)
	_check(main.forest._present and not main.forest._chasing, "it is out there, but not chasing you while you are far away")
	_check(main.forest.get_node_or_null("Scream") == null and main.forest._chaser.global_position.distance_to(p.camera.global_position) > 20.0, "it makes no sound and starts far away")
	var hp: Vector3 = p.camera.global_position
	var fw: Vector3 = Vector3(1, 0, 0)
	main.forest._chaser.global_position = Vector3(hp.x + main.forest.DETECT_DIST - 3.0, main.forest.center.y, hp.z)
	await _frames(5)
	_check(main.forest._chasing, "step inside its radius and it chases you")
	var d0: float = main.forest._chaser.global_position.distance_to(Vector3(hp.x, main.forest.center.y, hp.z))
	await _frames(60)
	var d1: float = main.forest._chaser.global_position.distance_to(Vector3(p.camera.global_position.x, main.forest.center.y, p.camera.global_position.z))
	_check(d0 - d1 > 4.5, "it is fast (closed %.1f m in a second)" % (d0 - d1))
	await _frames(60)
	_check(got[0], "the chaser catches you when it reaches you")

	await _owner_test()
	print("WORLDTEST " + ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit()


func _owner_test() -> void:
	# --- owner keypad on the snow island
	var p = main.player
	var om = main.owner_menu
	om.set_unlocked(false)
	await _frames(90)          # let any warp in progress finish first
	main.go_intro()
	await _frames(200)
	var k2: Dictionary = om._keys[1]
	var kn: Node3D = k2["node"]
	p.right_hand.global_position = kn.global_transform * Vector3(0, 0, 0.004)
	await _frames(4)
	print("poke dbg ", p.camera.global_position.distance_to(om._keypad.global_position), " ", kn.global_transform.affine_inverse() * p.fist_world(1), " typed ", om._typed)
	p.right_hand.position = Vector3(0.28, 0.45, -0.35)
	await _frames(4)
	_check(om._typed == "2", "poking a key types it (typed '%s')" % om._typed)
	om.press_key("*")
	for ch in "123456":
		om.press_key(ch)
	_check(not om.unlocked, "a wrong code is refused")
	for ch in "219607":
		om.press_key(ch)
	_check(om.unlocked, "the owner code unlocks the owner menu")
	om.toggle_menu()
	_check(om.menu_open, "the owner menu opens")
	om.press_button("speed")
	_check(p.loco.max_speed > 10.0, "super speed works")
	om.press_button("tp_dream")
	await _frames(5)
	_check(main.place == main.Place.DREAM, "owner teleport to Dreamcore works")
	om.set_unlocked(false)
	_check(p.loco.max_speed == main.Config.MAX_SPEED, "locking turns the mods off")



func _face_toward(p, target: Vector3) -> void:
	var d: Vector3 = target - p.camera.global_position
	p.teleport_to(Vector2(p.camera.global_position.x, p.camera.global_position.z), atan2(-d.x, -d.z))
