extends Node
## Headless physics test for the gorilla locomotion. Run with:
##   godot --headless --path . --fixed-fps 72 -- --gorillatest
## Prints GORILLATEST PASS / FAIL and exits with 0 / 1.

const Config = preload("res://scripts/config.gd")

var main = null
var _failed: bool = false

const DT := 1.0 / 72.0
const AIR_L := Vector3(-0.3, 1.0, -0.3)
const AIR_R := Vector3(0.3, 1.0, -0.3)


func _ready() -> void:
	var p = main.player
	main.enter_level()
	p.enabled = false          # we drive the physics by hand
	# In VR the head is about 1.1 m above the (raised) ground; mimic that so arm reach matches.
	p.camera.position.y = 1.2
	await get_tree().process_frame
	_run(p)
	if _failed:
		print("GORILLATEST FAIL")
		get_tree().quit(1)
	else:
		print("GORILLATEST PASS")
		get_tree().quit(0)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("gorilla ok: ", msg)
	else:
		print("gorilla FAIL: ", msg)
		_failed = true


func _step(p, l: Vector3, r: Vector3, n: int = 1) -> void:
	for i in n:
		p.gorilla_step(DT, [l, r])


func _run(p) -> void:
	# --- 1. Standing with hands in the air: nothing moves, player stays on the floor.
	p.reset_motion()
	var z0: float = p.global_position.z
	_step(p, AIR_L, AIR_R, 30)
	_check(absf(p.global_position.z - z0) < 0.001 and p.global_position.y == 0.0, "idle in the air does not move the player")

	# --- 2. Plant a fist on the ground and pull it back: the player moves forward.
	var start_z: float = p.global_position.z
	_step(p, Vector3(-0.3, 0.05, -0.45), AIR_R)
	_check(p.pinned[0], "fist sticks to the ground when pushed into it")
	for i in 30:
		var z: float = lerpf(-0.45, 0.15, float(i + 1) / 30.0)
		_step(p, Vector3(-0.3, 0.05, z), AIR_R)
	var pulled: float = start_z - p.global_position.z
	_check(absf(pulled - 0.6) < 0.05, "pulling the fist back 0.6 m moved the player forward %.2f m" % pulled)

	# --- 3. Let go: momentum carries on, then friction stops the player.
	var before_release: float = p.global_position.z
	_step(p, Vector3(-0.3, 0.45, 0.15), AIR_R)
	_check(not p.pinned[0], "lifting the fist lets go")
	_step(p, Vector3(-0.3, 0.45, 0.15), AIR_R, 5)
	_check(before_release - p.global_position.z > 0.05, "keeps coasting after letting go (%.2f m)" % (before_release - p.global_position.z))
	_step(p, AIR_L, AIR_R, 150)
	_check(Vector2(p.vel.x, p.vel.z).length() < 0.01 and p.global_position.y == 0.0, "friction brings the player to a stop on the ground")

	# --- 4. Push both fists down hard and let go: the player jumps and lands again.
	p.reset_motion()
	var peak: float = 0.0
	for i in 6:
		var y: float = lerpf(0.3, -0.3, float(i + 1) / 6.0)
		_step(p, Vector3(-0.3, y, -0.3), Vector3(0.3, y, -0.3))
		peak = maxf(peak, p.global_position.y)
	_step(p, Vector3(-0.3, 0.7, -0.3), Vector3(0.3, 0.7, -0.3))
	for i in 144:
		_step(p, AIR_L, AIR_R)
		peak = maxf(peak, p.global_position.y)
	_check(peak > 0.8, "pushing down hard launched the player %.2f m up" % peak)
	_check(p.global_position.y == 0.0 and absf(p.vel.y) < 0.01, "player lands back on the ground")

	# --- 5. Speed never exceeds the cap.
	p.reset_motion()
	_step(p, Vector3(-0.3, 0.05, -0.8), AIR_R)
	for i in 6:
		_step(p, Vector3(-0.3, 0.05, lerpf(-0.8, 0.6, float(i + 1) / 6.0)), AIR_R)
	_step(p, Vector3(-0.3, 0.5, 0.6), AIR_R)
	_check(p.vel.length() <= 7.5 + 0.001, "launch speed is capped (%.2f m/s)" % p.vel.length())

	# --- 6. Pushing off a tree trunk works like pushing off the ground.
	p.reset_motion()
	p.teleport_to(Vector2(0.0, 40.0))
	var tree_pos := Vector2(1.7, 40.0)
	p.obstacles.add(tree_pos, 0.4, 3.0)
	var x0: float = p.global_position.x
	# Hand at the trunk surface, then pushed into it from the left (local +x is world +x).
	var surface_x: float = tree_pos.x - 0.4 - Config.HAND_RADIUS + 0.01
	var local_x: float = surface_x - x0 + 0.03
	_step(p, Vector3(local_x, 1.0, 0.0), AIR_R)
	_check(p.pinned[0], "fist sticks to a tree trunk")
	for i in 10:
		var lx: float = lerpf(local_x, local_x + 0.4, float(i + 1) / 10.0)
		_step(p, Vector3(lx, 1.0, 0.0), AIR_R)
	_check(p.global_position.x < x0 - 0.2, "pushing off the trunk moved the player away from it (%.2f m)" % (x0 - p.global_position.x))

	# --- 7. The player cannot be dragged outside the map.
	p.reset_motion()
	p.teleport_to(Vector2(0.0, Config.MAP_RADIUS - 0.5))
	for i in 20:
		_step(p, Vector3(-0.3, 0.05, -0.45 + 0.03 * float(i)), AIR_R)
	_check(p.head_pos2().length() <= Config.MAP_RADIUS + 0.001, "map boundary still holds")

	# --- 7b. Barrels, walls and rocks are solid on top: you can stand on one and your hands
	# rest on the top instead of getting stuck inside it.
	p.reset_motion()
	p.teleport_to(Vector2(0.0, 60.0))
	p.obstacles.add(Vector2(0.0, 60.0), 0.5, 1.0)
	p.global_position.y = 1.0
	for i in 5:
		p._update_support()
		_step(p, Vector3(-0.3, 0.9, -0.2), AIR_R)
	_check(p.global_position.y > 0.99, "standing over a 1 m barrel top keeps you on top of it (y %.2f)" % p.global_position.y)
	_step(p, Vector3(0.0, 0.3, 0.0), AIR_R)
	_step(p, Vector3(0.0, -0.02, 0.0), AIR_R)
	_check(p.pinned[0] and p.loco.follower[0].y > 1.07, "a fist pressed on the barrel top rests on it (y %.2f)" % p.loco.follower[0].y)
	var fx0: float = p.loco.follower[0].x
	for i in 10:
		p._update_support()
		_step(p, Vector3(0.0 + 0.03 * float(i + 1), -0.02, 0.0), AIR_R)
	_check(p.global_position.y > 0.99 and p.loco.follower[0].y > 1.07, "pulling across the barrel top does not sink the hand")
	p.global_position += Vector3(2.0, 0.0, 0.0)      # walk off the edge
	p._update_support()
	_check(p._support == 0.0, "off the edge there is no support")

	# --- 8. A natural arm swing with REAL (short) arms reaches the ground and moves you.
	# Fists are exactly where the real hands are, so the hand must really be down at the floor.
	p.reset_motion()
	p.teleport_to(Vector2(0.0, 30.0))
	var z_start: float = p.global_position.z
	var real_l := Vector3(-0.2, 0.06, -0.35)
	_step_real(p, real_l, Vector3(0.2, 1.1, -0.1))
	_check(p.pinned[0], "a hand at ground level (real hand, no scaling) touches the ground (virtual y %.2f)" % p._virtual_hand(real_l).y)
	for i in 20:
		var z: float = lerpf(-0.35, 0.05, float(i + 1) / 20.0)
		_step_real(p, Vector3(-0.2, 0.06, z), Vector3(0.2, 1.1, -0.1))
	_check(z_start - p.global_position.z > 0.35, "pulling that hand back 0.4 m moved the player forward %.2f m" % (z_start - p.global_position.z))
	# A hand held at the hip does not touch anything.
	p.reset_motion()
	_step_real(p, Vector3(-0.2, 1.0, -0.1), Vector3(0.2, 1.0, -0.1), 5)
	_check(not p.pinned[0] and not p.pinned[1], "hands held at the hip don't touch the ground")

	# --- 9. VR: the ground is EYE_DROP above the real floor, so fists at their real positions
	# reach it with a short reach, and a standing player rests at the lowered rig height.
	p.xr_active = true
	p._drop = 0.65
	p.reset_motion()
	_check(is_equal_approx(p.global_position.y, -p._drop), "VR rig rests %.2f m below the ground plane" % p._drop)
	_step_real(p, Vector3(-0.2, p._drop + 0.35, -0.1), Vector3(0.2, p._drop + 0.35, -0.1), 5)
	_check(not p.pinned[0] and not p.pinned[1], "VR: hands hanging at the hips don't touch the ground")
	_step_real(p, Vector3(-0.2, p._drop + 0.05, -0.3), Vector3(0.2, p._drop + 0.35, -0.1))
	_check(p.pinned[0], "VR: a hand reaching down to knee height touches the ground")
	# Auto calibration learns your standing height right after spawning, then freezes.
	p.camera.position.y = 1.9
	p.reset_motion()
	_check(absf(p._drop - 1.9 * Config.EYE_DROP_FRAC) < 0.02, "ground sits at %.0f%% of a 1.9 m player's height (%.2f m up)" % [Config.EYE_DROP_FRAC * 100.0, p._drop])
	for i in 500:     # the calibration window passes while standing normally
		p.calibrate(1.9, 1.0 / 72.0)
		p.apply_height_lock()
	var head_world: float = p.camera.global_position.y
	# Standing on a chair / going on tiptoes (real head +0.5 m) must NOT move the player model.
	p.camera.position.y = 2.4
	for i in 700:
		p.calibrate(p.camera.position.y, 1.0 / 72.0)
		p.apply_height_lock()
	_check(absf(p.camera.global_position.y - head_world) < 0.001, "standing on a chair does not lift the player (head world y %.3f -> %.3f)" % [head_world, p.camera.global_position.y])
	_check(absf(p._drop - 1.9 * Config.EYE_DROP_FRAC) < 0.02, "calibration is frozen after spawning (ground still %.2f m)" % p._drop)
	# Crouching does not drop the player model either.
	p.camera.position.y = 1.0
	p.apply_height_lock()
	_check(absf(p.camera.global_position.y - head_world) < 0.001, "crouching does not lower the player")
	p.camera.position.y = 1.2
	p.xr_active = false

	# --- 10. Port details: followers stay on the surface, no tunnelling, state is per player.
	var GL = preload("res://scripts/gorilla_locomotion.gd")
	var a = GL.new()
	var b = GL.new()
	var head := Vector3(0.0, 1.2, 0.0)
	a.step(DT, Vector3.ZERO, head, [Vector3(-0.3, 1.0, -0.3), Vector3(0.3, 1.0, -0.3)])
	b.step(DT, Vector3.ZERO, head, [Vector3(-0.3, 1.0, -0.3), Vector3(0.3, 1.0, -0.3)])
	# a hand slammed from 1 m up to 0.3 m BELOW the ground in a single frame must not pass through it
	a.step(DT, Vector3.ZERO, head, [Vector3(-0.3, -0.3, -0.3), Vector3(0.3, 1.0, -0.3)])
	_check(a.touching[0] and a.follower[0].y >= a.hand_radius * 0.99, "fast hand stops on the ground instead of tunnelling (follower y %.3f)" % a.follower[0].y)
	_check(not b.touching[0] and not b.touching[1], "two players keep separate state (no singleton)")
	var snap: Dictionary = a.snapshot()
	b.apply_snapshot(snap)
	_check(b.touching[0] and b.follower[0].is_equal_approx(a.follower[0]), "state can be snapshotted and applied to another instance (for networking)")
	p.reset_motion()


func _step_real(p, l: Vector3, r: Vector3, n: int = 1) -> void:
	for i in n:
		p.gorilla_step(DT, [p._virtual_hand(l), p._virtual_hand(r)])
