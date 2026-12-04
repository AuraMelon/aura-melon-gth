extends RefCounted
## Shared tuning values for the whole game. Distances are in metres.

const MAP_RADIUS := 200.0          # playable circular map
const SAFE_RADIUS := 14.0          # inside this (from the campfire) you are safe
const MONSTER_KEEP_OUT := 14.3     # the monster can never get closer to the centre than this
const SPAWN := Vector2(0.0, 6.5)   # (x, z) where the player starts / respawns

# The lobby is a separate room far away from the forest.
const LOBBY_CENTER := Vector3(0.0, 0.0, 700.0)
const LOBBY_RADIUS := 13.6
const LOBBY_SPAWN := Vector2(0.0, 8.5)   # relative to LOBBY_CENTER
const COUNTDOWN_SECONDS := 5

const WALK_SPEED := 3.0
const SPRINT_SPEED := 5.2
const STAMINA_MAX := 6.0           # seconds of sprint
const STAMINA_REGEN := 1.0         # per second while not sprinting
const STAMINA_RESUME := 1.5        # after running dry you need this much before sprinting again
const SNAP_TURN_DEG := 30.0
const DEADZONE := 0.15

# Gorilla-style arm-swing locomotion
const HAND_RADIUS := 0.085
const ARM_SCALE := 1.0             # virtual fists reach this many times further than your real arms
const RELEASE_MARGIN := 0.03
const GRAVITY := 9.8
const JUMP_MULT := 1.1
const MAX_SPEED := 7.5
const MAX_JUMP_SPEED := 4.5        # about a 1 m jump at most
const GROUND_FRICTION := 6.0
const AIR_DRAG := 0.15
const SAMPLE_FRAMES := 5
const EYE_DROP_FRAC := 0.38        # VR only: the ground sits this fraction of your standing eye height above your real floor
const CALIB_DECAY := 0.01          # m/s the standing-height estimate drifts down when you stay lower
const BODY_RADIUS := 0.07          # small torso hitbox (head uses PLAYER_RADIUS)
const PLAYER_RADIUS := 0.18          # only the head collides with trees and walls; the body has no hitbox

const MONSTER_WANDER_SPEED := 1.6
const MONSTER_CHASE_MIN := 6.0
const MONSTER_CHASE_MAX := 8.5
const MONSTER_RAMP_SECONDS := 40.0
const MONSTER_WINDUP := 1.6
const MONSTER_RADIUS := 0.5
const CATCH_DISTANCE := 1.0
const MONSTER_DETECT_RADIUS := 22.0   # it only notices you inside this distance
const MONSTER_LOSE_RADIUS := 45.0     # get this far away and it loses you

# Objectives (level 1) and the second level
const GENERATOR_COUNT := 3
const LEVEL2_CENTER := Vector3(0.0, 0.0, -700.0)
const LEVEL2_RADIUS := 58.0
const LEVEL2_SAFE_RADIUS := 6.5
const LEVEL2_KEEP_OUT := 6.8

const FOG_COLOR := Color(0.03, 0.04, 0.06)
const SAFE_COLOR := Color(0.25, 1.0, 0.5)
const DANGER_COLOR := Color(1.0, 0.25, 0.2)
