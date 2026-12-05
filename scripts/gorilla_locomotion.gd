extends RefCounted
## Gorilla Tag style hand locomotion.
##
## This is a GDScript port of `Player.cs` from GorillaLocomotion by Another-Axiom
## (https://github.com/Another-Axiom/GorillaLocomotion), MIT licence, Copyright (c) 2021
## Another-Axiom. The original licence is kept in third_party/GorillaLocomotion/LICENSE.
##
## How it works (same as the original):
##  * Every frame each hand is swept (sphere cast) from where it was last frame to where it
##    is now. If it hits something, the hand "follower" stays on the surface it touched.
##  * While a hand keeps touching, the hand's old position is the zero point: the player is moved
##    by (touch point - where the real hand is now), so pulling your arm moves YOU.
##  * Both hands touching averages the two movements.
##  * The player's own velocity over the last few frames is stored; when you let go the average
##    velocity (x jump multiplier, capped) carries you.
##  * A hand clamped to `max_arm_length` from the head, and a hand that ends up far from its
##    follower with nothing in between is un-stuck.
##
## Differences from the Unity version:
##  * Unity's physics engine is replaced by a small swept test against the ground plane and the
##    vertical cylinders in ObstacleGrid.
##  * No singleton: every player owns its own instance and state, so several players (for example
##    remote players in a networked game) can each run a copy. `snapshot()` / `apply_snapshot()`
##    expose the state that needs replicating and `step()` takes plain data as input.

const Config = preload("res://scripts/config.gd")

# Tunables (names follow the Unity inspector fields).
var velocity_history_size: int = 8
var max_arm_length: float = 1.5
var un_stick_distance: float = 1.0
var velocity_limit: float = 0.3          # m/s: slower than this is not a jump
var jump_multiplier: float = Config.JUMP_MULT
var max_speed: float = Config.MAX_SPEED
var max_jump_speed: float = Config.MAX_JUMP_SPEED
var hand_radius: float = Config.HAND_RADIUS     # radius of the sphere cast (minimumRaycastDistance)
var default_slide_factor: float = 0.03
var default_precision: float = 0.995
var ground_y: float = 0.0                # world height of the ground plane
var obstacles = null                     # ObstacleGrid (vertical cylinders)

# State.
var follower: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]    # hands as they appear (stuck to surfaces)
var touching: Array[bool] = [false, false]                      # wasLeft/RightHandTouching
var velocity: Vector3 = Vector3.ZERO                            # the "rigidbody" velocity
var disable_movement: bool = false

var _last_hand: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _history: Array[Vector3] = []
var _avg_velocity: Vector3 = Vector3.ZERO
var _last_position: Vector3 = Vector3.ZERO
var _initialised: bool = false


func reset(player_pos: Vector3, hands: Array) -> void:
	_last_hand = [hands[0], hands[1]]
	follower = [hands[0], hands[1]]
	touching = [false, false]
	velocity = Vector3.ZERO
	_history.clear()
	for i in velocity_history_size:
		_history.append(Vector3.ZERO)
	_avg_velocity = Vector3.ZERO
	_last_position = player_pos
	_initialised = true


## Call after the rig was moved from outside (teleport): hands restart from where they are.
func reset_pending() -> void:
	_initialised = false
	velocity = Vector3.ZERO


## Turn about the head (snap turn): rotate the stored velocities with the player.
func turn(angle: float) -> void:
	var rot := Basis(Vector3.UP, angle)
	_avg_velocity = rot * _avg_velocity
	velocity = rot * velocity
	for i in _history.size():
		_history[i] = rot * _history[i]


func snapshot() -> Dictionary:
	return {"follower": follower.duplicate(), "touching": touching.duplicate(), "velocity": velocity}


func apply_snapshot(s: Dictionary) -> void:
	follower = [s["follower"][0], s["follower"][1]]
	touching = [s["touching"][0], s["touching"][1]]
	velocity = s["velocity"]


## One frame. `player_pos` is the rig position, `head` the head in world space and `hands` the two
## real (tracked) hand positions in world space. Returns the movement to add to the rig.
func step(delta: float, player_pos: Vector3, head: Vector3, hands: Array) -> Vector3:
	if not _initialised:
		reset(player_pos, [_clamp_arm(head, hands[0]), _clamp_arm(head, hands[1])])
	var cur: Array[Vector3] = [_clamp_arm(head, hands[0]), _clamp_arm(head, hands[1])]
	var colliding: Array[bool] = [false, false]
	var first: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var sink: Vector3 = Vector3.DOWN * 2.0 * 9.8 * delta * delta

	# 1. Both hands: sweep from the last follower position to where the hand is now.
	for h in 2:
		var travelled: Vector3 = cur[h] - _last_hand[h] + sink
		var res: Dictionary = _iterative_cast(_last_hand[h], hand_radius, travelled, true)
		if res["hit"]:
			# "this lets you stick to the position you touch, as long as you keep touching the
			# surface this will be the zero point for that hand"
			if touching[h]:
				first[h] = _last_hand[h] - cur[h]
			else:
				first[h] = res["pos"] - cur[h]
			velocity = Vector3.ZERO
			colliding[h] = true

	# 2. Average or add.
	var movement: Vector3
	if (colliding[0] or touching[0]) and (colliding[1] or touching[1]):
		movement = (first[0] + first[1]) / 2.0     # grabbing with both hands
	else:
		movement = first[0] + first[1]

	# The rig (and with it the real hands and head) now moves by `movement`.
	cur[0] += movement
	cur[1] += movement
	head += movement

	# 3. Final hand positions (followers).
	var both: bool = (colliding[0] or touching[0]) and (colliding[1] or touching[1])
	for h in 2:
		var tr2: Vector3 = cur[h] - _last_hand[h]
		var res2: Dictionary = _iterative_cast(_last_hand[h], hand_radius, tr2, not both)
		if res2["hit"]:
			_last_hand[h] = res2["pos"]
			colliding[h] = true
		else:
			_last_hand[h] = cur[h]
		both = (colliding[0] or touching[0]) and (colliding[1] or touching[1])

	# 4. Velocity history, jump on release.
	var new_pos: Vector3 = player_pos + movement
	var current_velocity: Vector3 = (new_pos - _last_position) / maxf(delta, 0.0001)
	_last_position = new_pos
	var oldest: Vector3 = _history.pop_front()
	_avg_velocity += (current_velocity - oldest) / float(velocity_history_size)
	_history.append(current_velocity)

	if (colliding[0] or colliding[1]) and not disable_movement:
		if _avg_velocity.length() > velocity_limit:
			var v: Vector3 = jump_multiplier * _avg_velocity
			if v.length() > max_speed:
				v = v.normalized() * max_speed
			v.y = minf(v.y, max_jump_speed)
			velocity = v

	# 5. Un-stick a hand that is far from its follower with nothing in the way.
	for h in 2:
		if colliding[h] and (cur[h] - _last_hand[h]).length() > un_stick_distance:
			var to_hand: Vector3 = cur[h] - head
			if not _blocked(head, hand_radius * default_precision, to_hand):
				_last_hand[h] = cur[h]
				colliding[h] = false

	follower = [_last_hand[0], _last_hand[1]]
	touching = [colliding[0], colliding[1]]
	return movement


# ------------------------------------------------------------------ helpers

func _clamp_arm(head: Vector3, hand: Vector3) -> Vector3:
	var off: Vector3 = hand - head
	if off.length() < max_arm_length:
		return hand
	return head + off.normalized() * max_arm_length


## Port of IterativeCollisionSphereCast: cast, then slide a little along the surface.
func _iterative_cast(start: Vector3, r: float, motion: Vector3, single_hand: bool) -> Dictionary:
	var hit: Dictionary = _collisions_cast(start, r * default_precision, motion, default_precision)
	if hit["hit"]:
		var first_pos: Vector3 = hit["pos"]
		var slip: float = default_slide_factor if not single_hand else 0.001
		var along: Vector3 = (start + motion - first_pos).slide(hit["normal"]) * slip
		var slid: Dictionary = _collisions_cast(first_pos, r, along, default_precision * default_precision)
		if slid["hit"]:
			return {"hit": true, "pos": slid["pos"]}
		var rest: Vector3 = start + motion - (along + first_pos)
		var toward: Dictionary = _collisions_cast(along + first_pos, r, rest, default_precision * default_precision * default_precision)
		if toward["hit"]:
			return {"hit": true, "pos": toward["pos"]}
		return {"hit": true, "pos": first_pos}
	return {"hit": false, "pos": Vector3.ZERO}


## Sphere sweep against ground + cylinders. A hit returns the sphere centre when touching
## (pushed back to exactly one radius from the surface) and the surface normal.
func _collisions_cast(start: Vector3, r: float, motion: Vector3, precision: float) -> Dictionary:
	var best_t: float = 2.0
	var normal: Vector3 = Vector3.UP
	# ground plane, and the tops of barrels, walls and rocks the hand is above
	var y0: float = start.y - r
	var g0: float = ground_y
	var g1: float = ground_y
	if obstacles != null:
		g0 = maxf(g0, obstacles.surface_at(Vector2(start.x, start.z), y0 + 0.03))
		g1 = maxf(g1, obstacles.surface_at(Vector2(start.x + motion.x, start.z + motion.z), y0 + 0.03))
	var end_y: float = start.y + motion.y - r
	if end_y < g1:
		if y0 <= g0:
			best_t = 0.0
		elif (g1 - g0) - motion.y > 0.00001:
			best_t = clampf((y0 - g0) / ((g1 - g0) - motion.y), 0.0, 1.0)
		normal = Vector3.UP
	if obstacles != null:
		var s: Dictionary = obstacles.sweep_sphere(start, r, motion)
		if not s.is_empty() and s["t"] < best_t:
			best_t = s["t"]
			normal = s["normal"]
	if best_t > 1.5:
		return {"hit": false, "pos": Vector3.ZERO, "normal": Vector3.UP}
	var pos: Vector3 = start + motion * best_t
	if normal == Vector3.UP:
		pos.y = maxf(pos.y, g1 + r if best_t > 0.0 else g0 + r)
	pos += normal * 0.0005
	return {"hit": true, "pos": pos, "normal": normal}


func _blocked(from: Vector3, r: float, motion: Vector3) -> bool:
	return _collisions_cast(from, r, motion * 0.97, default_precision)["hit"]
