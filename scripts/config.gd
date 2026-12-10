extends RefCounted
## Shared tuning values. Distances are in metres.

# Gorilla-style arm-swing locomotion
const HAND_RADIUS := 0.085
const ARM_SCALE := 1.0             # virtual hands reach this many times further than your real arms
const GRAVITY := 9.8
const JUMP_MULT := 1.35          # a little extra carry when you let go
const MAX_SPEED := 7.5
const MAX_JUMP_SPEED := 5.0        # about a 1.3 m jump at most
const GROUND_FRICTION := 6.0
const AIR_DRAG := 0.15
const EYE_DROP_FRAC := 0.68        # VR only: the ground sits this fraction of your standing eye height above your real floor
const CALIB_SECONDS := 6.0         # after a spawn the standing height is learned for this long, then frozen
const HEAD_RADIUS := 0.18          # only the head and the hands collide; the body has no hitbox
const STEP_UP := 0.45              # ledges lower than this (curbs, steps) are stepped onto
const SNAP_TURN_DEG := 30.0
const DESKTOP_SPEED := 3.5

# The world
const WORLD_RADIUS := 115.0        # the neighbourhood is fenced in by fog and an invisible wall here
const INTRO_CENTER := Vector3(0.0, 0.0, 600.0)
const FOREST_CENTER := Vector3(0.0, 0.0, -1500.0)

const DREAM_FROM_HOLE := Vector3(0.0, -70.0, -475.0)   # Dreamcore centre, from the slide mouth in the forest
const TUNNEL_CENTER := Vector3(-1500.0, 0.0, 0.0)
