extends Node
## Headless self-test of the game rules. Run with:
##   godot --headless --path . --fixed-fps 60 -- --autotest
## Prints AUTOTEST PASS / AUTOTEST FAIL and exits with 0 / 1.

const Config = preload("res://scripts/config.gd")
const Monster = preload("res://scripts/monster.gd")

var main = null

var _stage: int = 0
var _t: float = 0.0
var _stage_t: float = 0.0
var _min_center_dist: float = 1000.0
var _escapes_before: int = 0


func _ready() -> void:
	var seed_value: int = 1234
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seed_value = int(arg.substr(7))
	main.enter_level()
	# Make the monster's random choices repeatable so the test is deterministic.
	main.monster._rng.seed = seed_value
	main.monster.reset()
	Engine.time_scale = 8.0
	print("AUTOTEST start (xr_active=%s, seed=%d)" % [str(main.xr_active), seed_value])


func _fail(msg: String) -> void:
	print("AUTOTEST FAIL: ", msg)
	get_tree().quit(1)


func _next(stage: int) -> void:
	_stage = stage
	_stage_t = 0.0


func _process(delta: float) -> void:
	_t += delta
	_stage_t += delta
	var player = main.player
	var monster = main.monster
	var head: Vector2 = player.head_pos2()

	# The monster must never get inside the safe zone, at any point.
	_min_center_dist = minf(_min_center_dist, monster.pos2.length())
	if monster.pos2.length() < Config.MONSTER_KEEP_OUT - 0.01:
		_fail("monster entered the safe zone (%.2f m from centre)" % monster.pos2.length())
		return
	if _t > 600.0:
		_fail("timed out in stage %d" % _stage)
		return

	match _stage:
		0:
			# Standing in the safe zone: the monster must stay calm.
			if monster.state != Monster.State.LURK:
				_fail("monster not lurking while player is safe (state %s)" % monster.state_name())
				return
			if _stage_t > 3.0:
				# Face east and walk out of the safe zone.
				player.rotation.y = -PI / 2.0
				player.sim_input = Vector2(0.0, 1.0)
				_next(1)
		1:
			if not main.player_safe:
				if monster.state == Monster.State.WINDUP or monster.state == Monster.State.CHASE:
					print("AUTOTEST ok: monster reacted on leaving safe zone at %.1f m" % head.length())
					_next(2)
				elif _stage_t > 20.0:
					_fail("monster did not react to the player leaving the safe zone")
		2:
			# Keep walking away until the monster catches us.
			if main.caught_count >= 1:
				print("AUTOTEST ok: player caught after %.1f s of game time" % _stage_t)
				player.sim_input = Vector2.ZERO
				_next(3)
			elif _stage_t > 400.0:
				_fail("monster never caught the player")
		3:
			# Wait for respawn to finish.
			if not main.is_caught and _stage_t > 1.0:
				if head.distance_to(Config.SPAWN) > 1.5:
					_fail("player not back at spawn after being caught (at %s)" % str(head))
					return
				if monster.state != Monster.State.LURK:
					_fail("monster did not reset to lurking after the catch")
					return
				print("AUTOTEST ok: respawned at the safe zone, monster reset")
				_escapes_before = main.escapes
				# Walk out again, wait until it hunts us, then sprint home.
				player.rotation.y = -PI / 2.0
				player.sim_input = Vector2(0.0, 1.0)
				player.sim_sprint = false
				_next(4)
		4:
			if monster.state == Monster.State.CHASE:
				# Turn round and sprint back to the ring.
				player.rotation.y = PI / 2.0
				player.sim_sprint = true
				_next(5)
			elif _stage_t > 60.0:
				_fail("monster never started chasing in the escape test")
		5:
			if main.player_safe:
				player.sim_input = Vector2.ZERO
				player.sim_sprint = false
				_next(6)
			elif main.caught_count >= 2:
				_fail("player was caught while sprinting back (outran test failed)")
		6:
			if main.escapes > _escapes_before:
				print("AUTOTEST ok: escaped back into the safe zone, monster gave up")
				print("AUTOTEST PASS")
				get_tree().quit(0)
			elif _stage_t > 5.0:
				_fail("monster did not give up after the player returned to safety")
