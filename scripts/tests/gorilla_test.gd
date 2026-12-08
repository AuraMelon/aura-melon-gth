extends Node
## --gorillatest: arm-swing locomotion against real physics colliders.
var main = null
var _fails: int = 0


func _check(c: bool, msg: String) -> void:
	print(("gorilla ok: " if c else "gorilla FAIL: ") + msg)
	if not c:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		await get_tree().process_frame


func _step(p, l: Vector3, r: Vector3) -> void:
	p.gorilla_step(1.0 / 72.0, [l, r])


func _ready() -> void:
	await _frames(3)
	var p = main.player
	main.go_town(false)
	p.enabled = false                 # the test drives the locomotion directly
	p.teleport_to(Vector2(30.0, 28.0), 0.0)   # open back lawn, facing -z
	await _frames(3)
	var y0: float = p.global_position.y
	var air := Vector3(0.3, 0.6, -0.3)
	# 1. hand in the air touches nothing
	for i in 3:
		_step(p, Vector3(-0.3, 0.6, -0.3), air)
	_check(not p.pinned[0], "a hand in the air touches nothing")
	# 2. hand pressed to the ground sticks; pushing down lifts you
	_step(p, Vector3(-0.3, 0.05, -0.3), air)
	_check(p.pinned[0], "a hand on the lawn touches the ground")
	var before: float = p.global_position.y
	for i in 10:
		_step(p, Vector3(-0.3, 0.05 - 0.03 * float(i + 1), -0.3), air)
	_check(p.global_position.y > before + 0.2, "pushing the hand down lifts you (%.2f -> %.2f)" % [before, p.global_position.y])
	# 3. pulling the hand back moves you forward
	p.global_position.y = y0
	p.loco.reset_pending()
	for i in 3:
		_step(p, Vector3(-0.3, 0.6, -0.4), air)
	_step(p, Vector3(-0.3, 0.0, -0.4), air)
	var z0: float = p.global_position.z
	for i in 12:
		_step(p, Vector3(-0.3, 0.0, -0.4 + 0.04 * float(i + 1)), air)
	_check(p.global_position.z < z0 - 0.3, "pulling the hand back moves you forward (dz %.2f)" % (p.global_position.z - z0))
	# 4. a fast swing then letting go keeps the momentum
	p.loco.reset_pending()
	for i in 3:
		_step(p, Vector3(-0.3, 0.6, -0.4), air)
	for i in 6:
		_step(p, Vector3(-0.3, 0.0 - 0.06 * float(i), -0.4), air)
	for i in 3:
		_step(p, Vector3(-0.3, 0.9, -0.4), air)
	_check(p.vel.y > 0.5, "letting go mid-swing launches you (vy %.2f)" % p.vel.y)
	for i in 120:
		_step(p, Vector3(-0.3, 0.9, -0.4), air)
	_check(absf(p.global_position.y - p._floor_y()) < 0.02, "you land back on the lawn")
	# 5. thin fence: a very fast hand can't tunnel through it
	var fz: float = main.town.spawn_fence_z
	p.teleport_to(Vector2(-8.0, fz + 0.9), 0.0)  # just in front of the spawn yard's back fence
	await _frames(3)
	var fence_z: float = main.town.spawn.z
	for i in 3:
		_step(p, Vector3(0.0, 0.8, 0.0), air)
	_step(p, Vector3(0.0, 0.8, -2.5), air)      # 2.5 m in one frame, straight through the fence line
	var f: Vector3 = p.loco.follower[0]
	_check(p.pinned[0] and f.z > fz, "a fast hand stops at the fence (follower z %.2f)" % f.z)
	print("GORILLATEST " + ("PASS" if _fails == 0 else "FAIL"))
	get_tree().quit()
