extends Node
## Headless self-test of the monster rules. Run with:
##   godot --headless --path . --fixed-fps 60 -- --autotest [--seed=N]
## Prints AUTOTEST PASS / AUTOTEST FAIL and exits with 0 / 1.
##
## Rules under test:
##   - the monster never enters the safe zone
##   - it ignores a player who is outside the safe zone but outside its detection radius
##   - it hunts a player inside the radius, catches a slow one, can be outrun back to safety
##   - it loses a player who gets far away

const Config = preload("res://scripts/config.gd")
const Monster = preload("res://scripts/monster.gd")

var main = null

var _stage: String = "calm"
var _t: float = 0.0
var _stage_t: float = 0.0
var _hold: int = 0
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
	_park_monster_far()
	Engine.time_scale = 8.0
	print("AUTOTEST start (xr_active=%s, seed=%d)" % [str(main.xr_active), seed_value])


## Parks the monster on the far west side, well away from anything the test does.
func _park_monster_far() -> void:
	main.monster.pos2 = Vector2(-150.0, 0.0)
	main.monster._target = Vector2(-150.0, 30.0)
	main.monster._timer = 60.0


## Puts the monster `dist` metres from the player, off to the side (never inside the safe zone).
func _monster_near(dist: float) -> void:
	var h: Vector2 = main.player.head_pos2()
	main.monster.pos2 = h + Vector2(0.0, dist)


func _fail(msg: String) -> void:
	print("AUTOTEST FAIL: ", msg)
	get_tree().quit(1)


func _next(stage: String) -> void:
	_stage = stage
	_stage_t = 0.0
	_hold = 0


func _process(delta: float) -> void:
	_t += delta
	_stage_t += delta
	var player = main.player
	var monster = main.monster
	var head: Vector2 = player.head_pos2()

	# The monster must never get inside the safe zone, at any point.
	if monster.pos2.length() < Config.MONSTER_KEEP_OUT - 0.01:
		_fail("monster entered the safe zone (%.2f m from centre)" % monster.pos2.length())
		return
	if _t > 600.0:
		_fail("timed out in stage %s" % _stage)
		return

	match _stage:
		"calm":
			# Standing in the safe zone: the monster must stay calm.
			if monster.state != Monster.State.LURK:
				_fail("monster not lurking while player is safe (state %s)" % monster.state_name())
				return
			if _stage_t > 3.0:
				# Face east and walk out of the safe zone.
				player.rotation.y = -PI / 2.0
				player.sim_input = Vector2(0.0, 1.0)
				_next("walk_out")
		"walk_out":
			# Out of the safe zone but far from the monster: it must NOT react.
			if not main.player_safe and head.length() > 26.0:
				player.sim_input = Vector2.ZERO
				if monster.state != Monster.State.LURK:
					_fail("monster reacted although the player was far outside its radius")
					return
				print("AUTOTEST ok: monster ignores a player outside the safe zone but out of its radius (%.0f m away)" % monster.pos2.distance_to(head))
				_next("just_outside")
		"just_outside":
			# Just outside its radius: still nothing, even after a while.
			monster.pos2 = head + Vector2(0.0, Config.MONSTER_DETECT_RADIUS + 3.0)
			_hold += 1
			if monster.state != Monster.State.LURK:
				_fail("monster reacted from outside its detection radius")
				return
			if _hold > 20:
				print("AUTOTEST ok: no reaction at %.0f m (radius is %.0f m)" % [monster.pos2.distance_to(head), Config.MONSTER_DETECT_RADIUS])
				_next("inside")
		"inside":
			# Inside its radius: it roars and hunts.
			if _hold == 0:
				_monster_near(Config.MONSTER_DETECT_RADIUS - 6.0)
				_hold = 1
			if monster.state == Monster.State.WINDUP or monster.state == Monster.State.CHASE:
				print("AUTOTEST ok: monster hunts a player inside its radius")
				player.sim_input = Vector2(0.0, 1.0)
				_next("caught")
			elif _stage_t > 10.0:
				_fail("monster did not react to a player inside its radius")
		"caught":
			# Keep walking away until the monster catches us.
			if main.caught_count >= 1:
				print("AUTOTEST ok: player caught after %.1f s of game time" % _stage_t)
				player.sim_input = Vector2.ZERO
				_next("respawn")
			elif _stage_t > 400.0:
				_fail("monster never caught the player")
		"respawn":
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
				player.rotation.y = -PI / 2.0
				player.sim_input = Vector2(0.0, 1.0)
				player.sim_sprint = false
				_park_monster_far()
				_next("walk_out_2")
		"walk_out_2":
			if not main.player_safe and head.length() > 22.0:
				player.sim_input = Vector2(0.0, 1.0)
				_monster_near(15.0)
				_next("chase_2")
		"chase_2":
			if monster.state == Monster.State.CHASE:
				# Turn round and sprint back to the ring.
				player.rotation.y = PI / 2.0
				player.sim_sprint = true
				_next("sprint_home")
			elif _stage_t > 60.0:
				_fail("monster never started chasing in the escape test")
		"sprint_home":
			if main.player_safe:
				player.sim_input = Vector2.ZERO
				player.sim_sprint = false
				_next("gave_up")
			elif main.caught_count >= 2:
				_fail("player was caught while sprinting back (outran test failed)")
		"gave_up":
			if main.escapes > _escapes_before:
				print("AUTOTEST ok: escaped back into the safe zone, monster gave up")
				_next("prowl_again")
			elif _stage_t > 5.0:
				_fail("monster did not give up after the player returned to safety")
		"prowl_again":
			# Wait for the monster to go back to prowling, then test losing it by distance.
			if monster.state == Monster.State.LURK:
				player.teleport_to(Vector2(60.0, 0.0))
				_monster_near(12.0)
				_next("chase_3")
			elif _stage_t > 40.0:
				_fail("monster did not return to prowling")
		"chase_3":
			if monster.state == Monster.State.CHASE:
				# The player is suddenly far away: it must lose the trail.
				monster.pos2 = Vector2(-60.0, 0.0)
				_next("lose")
			elif _stage_t > 20.0:
				_fail("monster did not chase a player inside its radius (second test)")
		"lose":
			if monster.state == Monster.State.RETREAT or monster.state == Monster.State.LURK:
				print("AUTOTEST ok: monster loses a player who gets far away")
				print("AUTOTEST PASS")
				get_tree().quit(0)
			elif _stage_t > 3.0:
				_fail("monster kept hunting a player more than %.0f m away" % Config.MONSTER_LOSE_RADIUS)
