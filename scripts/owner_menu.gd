extends Node3D
## Owner menu.
##
## There are no accounts in this game, so "owner" means "knows the code": a keypad on a post on the
## snowy island. Poke the digits with a fingertip. Only the SHA-256 of the code is stored in the
## game. Six right digits unlock it (remembered on this headset); `*` clears what you typed, `#`
## locks owner mode again.
## Once unlocked, the left Y or Menu button (M on desktop) opens a floating panel in front of you.
## Poke its buttons. Toggles light up green.

const Config = preload("res://scripts/config.gd")

const CODE_HASH := "0b43ac516a1b2f53c835a2d97988b8dd9d4767d9ccece246915495e071326998"
const SALT := "aura-melon-owner:"
const SAVE_PATH := "user://owner.cfg"

const MODS: Array = [
	["fly", "FLY", true], ["noclip", "NO CLIP", true],
	["speed", "SUPER SPEED", true], ["jump", "SUPER JUMP", true],
	["lowgrav", "LOW GRAVITY", true], ["bright", "FULL BRIGHT", true],
	["freeze", "FREEZE MONSTER", true], ["banish", "BANISH MONSTER", false],
	["summon", "SUMMON MONSTER", false], ["tp_island", "TP SNOW ISLAND", false],
	["tp_town", "TP TOWN", false], ["tp_black", "TP BLACK HOUSE", false],
	["tp_forest", "TP FOREST", false], ["tp_hole", "TP SLIDE", false],
	["tp_dream", "TP DREAMCORE", false], ["lock", "LOCK MENU", false],
]

var main = null
var unlocked: bool = false
var menu_open: bool = false
var state: Dictionary = {}

var _typed: String = ""
var _keypad: Node3D
var _keys: Array = []            # {label, local: Vector3, node: MeshInstance3D}
var _display: Label3D
var _status_mat: StandardMaterial3D
var _flash: float = 0.0
var _flash_ok: bool = false
var _down: Array = [null, null]
const PRESS_COOLDOWN := 0.3      # seconds between presses (no accidental double taps)
var _cool: float = 0.0

var _panel: Node3D
var _btns: Array = []            # {id, node, mat, toggle, local}
var _light: OmniLight3D
var _beep: AudioStreamPlayer


func setup(pad_pos: Vector3, pad_yaw: float) -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) == OK:
		unlocked = String(cf.get_value("owner", "key", "")) == CODE_HASH
	for m: Array in MODS:
		state[m[0]] = false
	_beep = AudioStreamPlayer.new()
	_beep.stream = load("res://audio/tap.wav")
	_beep.volume_db = -4.0
	add_child(_beep)
	_build_keypad(pad_pos, pad_yaw)
	_build_panel()
	_light = OmniLight3D.new()
	_light.omni_range = 45.0
	_light.light_energy = 1.6
	_light.omni_attenuation = 0.6
	_light.visible = false
	main.player.camera.add_child(_light)
	if main.player.xr_active:
		var left: XRController3D = main.player.left_hand as XRController3D
		left.button_pressed.connect(func(n: String) -> void:
			if n == "menu_button" or n == "by_button":
				toggle_menu())
	_refresh_display()


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_M:
		toggle_menu()


func _mat(col: Color, metal: float = 0.0, rough: float = 0.5, unshaded: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _boxm(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _label(parent: Node3D, text: String, pos: Vector3, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.0008
	l.outline_size = 0
	l.modulate = col
	l.shaded = false
	l.position = pos
	parent.add_child(l)
	return l


# ------------------------------------------------------------------ keypad

## A steel keypad on a short post, tilted up toward you (gorilla height), with a little screen.
func _build_keypad(pos: Vector3, yaw: float) -> void:
	_keypad = Node3D.new()
	_keypad.name = "OwnerKeypad"
	add_child(_keypad)
	_keypad.global_position = pos
	_keypad.rotation.y = yaw
	var steel := _mat(Color(0.32, 0.34, 0.37), 0.7, 0.35)
	var dark := _mat(Color(0.06, 0.065, 0.07), 0.3, 0.5)
	# post set in a little concrete footing
	var post := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.045
	cm.bottom_radius = 0.055
	cm.height = 0.62
	cm.radial_segments = 12
	post.mesh = cm
	post.material_override = steel
	post.position = Vector3(0, 0.31, -0.05)
	_keypad.add_child(post)
	var foot := MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.top_radius = 0.16
	fm.bottom_radius = 0.2
	fm.height = 0.08
	foot.mesh = fm
	foot.material_override = _mat(Color(0.7, 0.7, 0.72), 0.0, 0.9)
	foot.position = Vector3(0, 0.03, -0.05)
	_keypad.add_child(foot)
	var col := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.06
	cyl.height = 0.6
	cs.shape = cyl
	cs.position = Vector3(0, 0.3, -0.05)
	col.add_child(cs)
	_keypad.add_child(col)
	# the head of the keypad, tilted back 35 degrees
	var head := Node3D.new()
	head.name = "Face"
	head.position = Vector3(0, 0.74, 0)
	head.rotation.x = -deg_to_rad(35.0)
	_keypad.add_child(head)
	_boxm(head, Vector3(0.26, 0.36, 0.05), Vector3(0, 0, -0.025), steel)
	_boxm(head, Vector3(0.23, 0.33, 0.01), Vector3(0, 0, 0.002), dark)
	# screen strip at the top
	_boxm(head, Vector3(0.2, 0.06, 0.006), Vector3(0, 0.125, 0.008), _mat(Color(0.02, 0.06, 0.04), 0.0, 0.2))
	_display = _label(head, "", Vector3(0, 0.125, 0.0125), 34, Color(0.4, 1.0, 0.55))
	var lamp := _boxm(head, Vector3(0.018, 0.018, 0.008), Vector3(0.09, 0.155, 0.01), null)
	_status_mat = _mat(Color(0.8, 0.1, 0.08), 0.0, 0.5, true)
	lamp.material_override = _status_mat
	var key_mat := _mat(Color(0.75, 0.76, 0.78), 0.6, 0.3)
	var layout: Array = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]
	for i in layout.size():
		var cx: int = i % 3
		var cy: int = i / 3
		var p := Vector3((float(cx) - 1.0) * 0.066, 0.055 - float(cy) * 0.058, 0.014)
		var k := _boxm(head, Vector3(0.054, 0.046, 0.016), p, key_mat)
		_label(k, layout[i], Vector3(0, 0, 0.0085), 40, Color(0.08, 0.08, 0.09))
		_keys.append({"label": layout[i], "local": p, "node": k, "face": head})
	_label(head, "FREE RAT", Vector3(0, -0.16, 0.008), 22, Color(0.55, 0.57, 0.6))


func _refresh_display() -> void:
	if _flash > 0.0:
		_display.text = "ACCESS OK" if _flash_ok else "DENIED"
		_display.modulate = Color(0.4, 1.0, 0.55) if _flash_ok else Color(1.0, 0.35, 0.3)
	elif _typed.length() > 0:
		_display.text = "*".repeat(_typed.length())
		_display.modulate = Color(0.4, 1.0, 0.55)
	else:
		_display.text = "UNLOCKED" if unlocked else "ENTER CODE"
		_display.modulate = Color(0.4, 1.0, 0.55)
	_status_mat.albedo_color = Color(0.2, 1.0, 0.35) if unlocked else Color(0.8, 0.1, 0.08)


func press_key(label: String) -> void:
	_beep.pitch_scale = 1.6
	_beep.play()
	if label == "*":
		_typed = ""
	elif label == "#":
		_typed = ""
		if unlocked:
			set_unlocked(false)
	else:
		_typed += label
		if _typed.length() >= 6:
			var ok: bool = (SALT + _typed).sha256_text() == CODE_HASH
			_typed = ""
			_flash = 1.5
			_flash_ok = ok
			if ok:
				set_unlocked(true)
	_refresh_display()


func set_unlocked(on: bool) -> void:
	unlocked = on
	var cf := ConfigFile.new()
	cf.set_value("owner", "key", CODE_HASH if on else "")
	cf.save(SAVE_PATH)
	if not on:
		for id: String in state:
			if state[id]:
				_set_mod(id, false)
		menu_open = false
		_panel.visible = false
	_refresh_display()


# ------------------------------------------------------------------ the menu panel

func _build_panel() -> void:
	_panel = Node3D.new()
	_panel.name = "OwnerPanel"
	_panel.visible = false
	main.player.add_child(_panel)
	var cols: int = 2
	var rows: int = int(ceil(float(MODS.size()) / float(cols)))
	var bw: float = 0.15
	var bh: float = 0.042
	var gap: float = 0.01
	var w: float = cols * bw + (cols + 1) * gap
	var h: float = rows * (bh + gap) + gap + 0.05
	_boxm(_panel, Vector3(w, h, 0.012), Vector3(0, -h * 0.5 + 0.025, -0.008), _mat(Color(0.05, 0.055, 0.07), 0.2, 0.6))
	_label(_panel, "FREE RAT MENU", Vector3(0, 0.0, 0.001), 30, Color(1.0, 0.82, 0.35))
	for i in MODS.size():
		var m: Array = MODS[i]
		var cx: int = i % cols
		var cy: int = i / cols
		var p := Vector3(-w * 0.5 + gap + bw * 0.5 + float(cx) * (bw + gap), -0.045 - float(cy) * (bh + gap), 0.006)
		var mat := _mat(Color(0.22, 0.23, 0.27), 0.2, 0.5)
		var b := _boxm(_panel, Vector3(bw, bh, 0.012), p, mat)
		_label(b, m[1], Vector3(0, 0, 0.0065), 19, Color(0.95, 0.95, 0.95))
		_btns.append({"id": m[0], "node": b, "mat": mat, "toggle": m[2], "local": p})


func toggle_menu() -> void:
	if not unlocked:
		return
	menu_open = not menu_open
	_panel.visible = menu_open
	if menu_open:
		_follow_hand()
	_beep.pitch_scale = 1.2
	_beep.play()


## The menu rides on your left hand: it floats just above the back of the hand and turns to face
## your eyes, so you can read it wherever the hand is. Poke it with your right hand.
const PANEL_SCALE := 0.6


func _follow_hand() -> void:
	var p = main.player
	var cam: Vector3 = p.camera.global_position
	var hand: Vector3 = (p.fists[0] as Node3D).global_position
	var pos: Vector3 = hand + Vector3.UP * 0.36 + (cam - hand).normalized() * 0.03     # its top edge; it hangs down to just above the hand
	var away: Vector3 = pos - cam
	if away.length() < 0.05:
		away = -p.camera.global_transform.basis.z
	var up: Vector3 = Vector3.UP if absf(away.normalized().y) < 0.95 else p.camera.global_transform.basis.y
	_panel.global_transform = Transform3D(Basis.looking_at(away, up).scaled(Vector3.ONE * PANEL_SCALE), pos)


func press_button(id: String) -> void:
	for b: Dictionary in _btns:
		if b["id"] == id:
			if b["toggle"]:
				_set_mod(id, not state[id])
			else:
				_action(id)
	_beep.pitch_scale = 1.4
	_beep.play()


func _set_mod(id: String, on: bool) -> void:
	state[id] = on
	var p = main.player
	match id:
		"fly":
			p.fly = on
			p.vel = Vector3.ZERO
		"noclip":
			p.noclip = on
		"speed":
			p.loco.max_speed = 16.0 if on else Config.MAX_SPEED
			p.loco.jump_multiplier = 2.0 if on else Config.JUMP_MULT
		"jump":
			p.loco.max_jump_speed = 13.0 if on else Config.MAX_JUMP_SPEED
		"lowgrav":
			p.gravity_scale = 0.3 if on else 1.0
		"bright":
			_light.visible = on
		"freeze":
			main.forest.frozen = on
	for b: Dictionary in _btns:
		if b["id"] == id:
			(b["mat"] as StandardMaterial3D).albedo_color = Color(0.15, 0.6, 0.25) if on else Color(0.22, 0.23, 0.27)


func _action(id: String) -> void:
	var cam: Node3D = main.player.camera
	var f: Vector3 = -cam.global_transform.basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	if menu_open:
		toggle_menu()
	match id:
		"banish":
			main.forest.banish_chaser()
		"summon":
			if main.place == main.Place.FOREST:
				main.forest.summon_chaser(cam.global_position, f)
		"tp_island":
			main.go_intro()
		"tp_town":
			main.go_town()
		"tp_black":
			var bh = main.town.black
			main._enter_town(Vector2(bh.return_spawn.x, bh.return_spawn.z), bh.return_yaw, true, Color(1, 0.95, 0.8), bh.return_spawn.y + 1.2)
		"tp_forest":
			main.go_forest()
		"tp_hole":
			main.go_forest()
			var hp: Vector3 = main.forest.hole_pos
			main.player.teleport_to(Vector2(hp.x + 4.0, hp.z + 4.0), NAN)
		"tp_dream":
			main.go_dream()
		"lock":
			set_unlocked(false)


# ------------------------------------------------------------------ poking

## Fingertips of hand i in world space. Only these press keys and menu buttons; the fingers have
## no collision with the ground or walls (only the hand does).
func _tips(i: int) -> Array:
	var p = main.player
	var t: Array = []
	if p.arms != null and p.xr_active:
		t = p.arms.tips(i)
	if t.is_empty():
		t = [p.fist_world(i)]
	return t


func _poke(targets: Array, half: Vector2, i: int) -> Variant:
	for tip: Vector3 in _tips(i):
		for t: Dictionary in targets:
			var n: Node3D = t["node"]
			var l: Vector3 = n.global_transform.affine_inverse() * tip
			if absf(l.x) < half.x and absf(l.y) < half.y and l.z < 0.012 and l.z > -0.06:
				return t
	return null


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			_refresh_display()
	_cool = maxf(0.0, _cool - delta)
	var p = main.player
	if p == null or not is_instance_valid(p):
		return
	var near_pad: bool = _keypad.is_visible_in_tree() and p.camera.global_position.distance_to(_keypad.global_position) < 4.0
	if menu_open:
		_follow_hand()
	for i in 2:
		var hit = null
		if menu_open:
			if i == 0:
				_down[i] = null
				continue          # the menu is on the left hand: only the right hand presses it
			hit = _poke(_btns, Vector2(0.075, 0.021), i)
			if hit != null and _down[i] == null and _cool <= 0.0:
				_cool = PRESS_COOLDOWN
				press_button(hit["id"])
				if p.xr_active:
					((p.left_hand if i == 0 else p.right_hand) as XRController3D).trigger_haptic_pulse(&"haptic", 200.0, 0.4, 0.05, 0.0)
		elif near_pad:
			hit = _poke(_keys, Vector2(0.027, 0.023), i)
			if hit != null and _down[i] == null and _cool <= 0.0:
				_cool = PRESS_COOLDOWN
				press_key(hit["label"])
				(hit["node"] as Node3D).position.z = (hit["local"] as Vector3).z - 0.006
				if p.xr_active:
					((p.left_hand if i == 0 else p.right_hand) as XRController3D).trigger_haptic_pulse(&"haptic", 200.0, 0.4, 0.05, 0.0)
		if hit == null and _down[i] != null:
			var prev: Dictionary = _down[i]
			if prev.has("label"):
				(prev["node"] as Node3D).position.z = (prev["local"] as Vector3).z
		_down[i] = hit
	# flying: point the right hand and hold its trigger (W/S on desktop)
	if state.get("fly", false):
		var amount: float = 0.0
		var dir: Vector3 = Vector3.ZERO
		if p.xr_active:
			amount = (p.right_hand as XRController3D).get_float("trigger")
			dir = -(p.global_transform.basis * p.hand_basis(1)).z
		else:
			dir = -p.camera.global_transform.basis.z
			amount = 1.0 if Input.is_key_pressed(KEY_SPACE) else 0.0
		if amount > 0.1:
			var d: Vector3 = dir.normalized() * 9.0 * amount * delta
			p.global_position += d
			p.loco.shift(d)
			p.vel = Vector3.ZERO
			p.loco.velocity = Vector3.ZERO
