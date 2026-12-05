extends Node
## Owner-only mod menu.
##
## There are no accounts in this game, so "owner" means "knows the secret code": a keypad hidden on
## the lobby wall (poke the digits with your fists). Only the SHA-256 of the code is in the game.
## Once unlocked (saved on this headset) the left Menu button, or the Y button, or the M key on
## desktop, opens a floating panel of mods. Press its buttons by poking them with a fist.
## The keypad's * clears what you typed and # locks owner mode again.

const Config = preload("res://scripts/config.gd")
const UiFont = preload("res://scripts/ui_font.gd")
const AudioGen = preload("res://scripts/audio_gen.gd")

const CODE_HASH := "0b43ac516a1b2f53c835a2d97988b8dd9d4767d9ccece246915495e071326998"
const SALT := "aura-melon-owner:"
const SAVE_PATH := "user://owner.cfg"
const KEYPAD_LOCAL := Vector3(-2.4, 1.3, 13.3)      # lobby-local, on the wall behind the spawn

var main = null                 # the Main node (set before add_child)
var unlocked: bool = false
var menu_open: bool = false

# mod states
var god: bool = false
var freeze_monster: bool = false
var speed_on: bool = false
var jump_on: bool = false
var bright: bool = false
var hammer_on: bool = false

var _typed: String = ""
var _keys: Array = []           # {pos: Vector3 (world), label: String}
var _lamps: Array[MeshInstance3D] = []
var _lamp_mats: Array[StandardMaterial3D] = []
var _keypad: Node3D
var _key_cd: float = 0.0
var _flash: float = 0.0

var _panel: Node3D
var _btns: Array = []           # {id, node, mat, label, toggle}
var _btn_cd: float = 0.0

var _hammer: Node3D
var _hammer_last: Vector3 = Vector3.ZERO
var _bonk: AudioStreamPlayer

const MODS: Array = [
	["fly", "FLY", true], ["noclip", "NO CLIP", true],
	["god", "GOD MODE", true], ["speed", "SUPER SPEED", true],
	["jump", "SUPER JUMP", true], ["freeze", "FREEZE MONSTER", true],
	["bright", "FULL BRIGHT", true], ["hammer", "BAN HAMMER", true],
	["banish", "BANISH MONSTER", false], ["call", "CALL MONSTER", false],
	["tp_spawn", "TP START", false], ["tp_goal", "TP GOAL", false],
	["power", "POWER ALL", false], ["lobby", "BACK TO LOBBY", false],
]


func _ready() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) == OK:
		unlocked = String(cf.get_value("owner", "key", "")) == CODE_HASH
	_bonk = AudioStreamPlayer.new()
	_bonk.stream = AudioGen.bonk()
	_bonk.volume_db = 4.0
	add_child(_bonk)
	_build_keypad()
	_build_panel()
	_build_hammer()
	var left: XRController3D = main.player.left_hand as XRController3D if main.player.xr_active else null
	if left != null:
		left.button_pressed.connect(func(n: String) -> void:
			if n == "menu_button" or n == "by_button":
				toggle_menu())


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_M:
		toggle_menu()


# ------------------------------------------------------------------ keypad

func _build_keypad() -> void:
	_keypad = Node3D.new()
	_keypad.position = KEYPAD_LOCAL
	_keypad.rotation.y = atan2(-KEYPAD_LOCAL.x, -KEYPAD_LOCAL.z)
	main.lobby.root.add_child(_keypad)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.06, 0.06, 0.07)
	dark.metallic = 0.4
	dark.roughness = 0.6
	var back := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.62, 0.9, 0.05)
	back.mesh = bm
	back.material_override = dark
	_keypad.add_child(back)
	var key_mat := StandardMaterial3D.new()
	key_mat.albedo_color = Color(0.2, 0.2, 0.22)
	key_mat.roughness = 0.5
	var layout: Array = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]
	for i in layout.size():
		var col: int = i % 3
		var row: int = i / 3
		var p := Vector3((float(col) - 1.0) * 0.17, 0.13 - float(row) * 0.15, 0.04)
		var kb := MeshInstance3D.new()
		var km := BoxMesh.new()
		km.size = Vector3(0.13, 0.11, 0.04)
		kb.mesh = km
		kb.material_override = key_mat
		kb.position = p
		_keypad.add_child(kb)
		var l := Label3D.new()
		l.text = layout[i]
		l.pixel_size = 0.004
		l.font_size = 44
		l.outline_size = 3
		l.modulate = Color(0.85, 0.85, 0.8)
		l.position = p + Vector3(0.0, 0.0, 0.025)
		UiFont.setup(l, 0.1, 0.09, 8.0)
		_keypad.add_child(l)
		_keys.append({"local": p, "label": layout[i]})
	for i in 6:
		var lamp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.025
		sm.height = 0.05
		sm.radial_segments = 8
		sm.rings = 4
		lamp.mesh = sm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.15, 0.04, 0.04)
		lamp.material_override = m
		lamp.position = Vector3((float(i) - 2.5) * 0.085, 0.36, 0.04)
		_keypad.add_child(lamp)
		_lamps.append(lamp)
		_lamp_mats.append(m)
	UiFont.far_hide(_keypad, 9.0)
	_refresh_lamps()


func _refresh_lamps() -> void:
	for i in 6:
		var on: bool = i < _typed.length()
		_lamp_mats[i].albedo_color = (Color(1.0, 0.75, 0.2) if on else Color(0.15, 0.04, 0.04)) if _flash <= 0.0 else (Color(0.2, 1.0, 0.35) if unlocked else Color(1.0, 0.1, 0.1))


func _press_key(label: String) -> void:
	if label == "*":
		_typed = ""
	elif label == "#":
		_typed = ""
		if unlocked:
			unlocked = false
			_save(false)
			_close_menu()
	else:
		_typed += label
		if _typed.length() >= 6:
			var ok: bool = (SALT + _typed).sha256_text() == CODE_HASH
			_typed = ""
			if ok:
				unlocked = true
				_save(true)
			_flash = 1.2
	_refresh_lamps()


func _save(on: bool) -> void:
	var cf := ConfigFile.new()
	cf.set_value("owner", "key", CODE_HASH if on else "")
	cf.save(SAVE_PATH)


# -------------------------------------------------------------------- panel

func _build_panel() -> void:
	_panel = Node3D.new()
	_panel.visible = false
	main.add_child(_panel)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.04, 0.04, 0.06)
	dark.roughness = 0.5
	var rows: int = (MODS.size() + 1) / 2
	var w: float = 0.78
	var h: float = 0.16 + float(rows) * 0.105
	var bg := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, h, 0.02)
	bg.mesh = bm
	bg.material_override = dark
	_panel.add_child(bg)
	var title := Label3D.new()
	title.text = "OWNER"
	title.pixel_size = 0.004
	title.font_size = 56
	title.outline_size = 4
	title.modulate = Color(1.0, 0.8, 0.25)
	title.position = Vector3(0.0, h * 0.5 - 0.045, 0.014)
	UiFont.setup(title, 0.5, 0.07, 8.0)
	_panel.add_child(title)
	for i in MODS.size():
		var col: int = i % 2
		var row: int = i / 2
		var pos := Vector3((float(col) - 0.5) * 0.37, h * 0.5 - 0.13 - float(row) * 0.105, 0.02)
		var node := Node3D.new()
		node.position = pos
		_panel.add_child(node)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.3, 0.08, 0.08)
		m.roughness = 0.6
		var b := MeshInstance3D.new()
		var bb := BoxMesh.new()
		bb.size = Vector3(0.35, 0.09, 0.02)
		b.mesh = bb
		b.material_override = m
		node.add_child(b)
		var l := Label3D.new()
		l.text = MODS[i][1]
		l.pixel_size = 0.0035
		l.font_size = 40
		l.outline_size = 3
		l.modulate = Color(0.95, 0.95, 0.9)
		l.position = Vector3(0.0, 0.0, 0.013)
		UiFont.setup(l, 0.32, 0.07, 8.0)
		node.add_child(l)
		_btns.append({"id": MODS[i][0], "node": node, "mat": m, "toggle": MODS[i][2]})


func toggle_menu() -> void:
	if not unlocked:
		return
	if menu_open:
		_close_menu()
		return
	menu_open = true
	var cam: Camera3D = main.player.camera
	var f: Vector3 = -cam.global_transform.basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	_panel.global_position = cam.global_position + f * 0.75 + Vector3(0.0, -0.12, 0.0)
	_panel.look_at(cam.global_position + Vector3(0.0, -0.12, 0.0), Vector3.UP, true)
	_panel.visible = true
	_refresh_buttons()


func _close_menu() -> void:
	menu_open = false
	_panel.visible = false


func _state_of(id: String) -> bool:
	match id:
		"fly": return main.player.fly_mode
		"noclip": return main.player.noclip
		"god": return god
		"speed": return speed_on
		"jump": return jump_on
		"freeze": return freeze_monster
		"bright": return bright
		"hammer": return hammer_on
	return false


func _refresh_buttons() -> void:
	for b: Dictionary in _btns:
		var m: StandardMaterial3D = b["mat"]
		if b["toggle"]:
			m.albedo_color = Color(0.1, 0.5, 0.18) if _state_of(b["id"]) else Color(0.32, 0.08, 0.08)
		else:
			m.albedo_color = Color(0.12, 0.22, 0.45)


func _activate(id: String) -> void:
	var p = main.player
	match id:
		"fly":
			p.fly_mode = not p.fly_mode
			if not p.fly_mode:
				p.loco.reset_pending()
		"noclip": p.noclip = not p.noclip
		"god": god = not god
		"speed": speed_on = not speed_on
		"jump": jump_on = not jump_on
		"freeze": freeze_monster = not freeze_monster
		"bright":
			bright = not bright
			if not bright:
				main.restore_environment()
		"hammer":
			hammer_on = not hammer_on
			_hammer.visible = hammer_on
		"banish":
			if main.phase == main.Phase.PLAYING:
				main.monster.banish(90.0)
				_bonk.play()
		"call":
			if main.phase == main.Phase.PLAYING:
				main.monster.summon(p.head_pos2())
		"tp_spawn":
			p.reset_motion()
			p.teleport_to(main.current_spawn())
		"tp_goal":
			if main.phase == main.Phase.PLAYING:
				var g: Vector2 = main.world.vent_pos if main.level_num == 1 else main.level2.exit_pos
				p.reset_motion()
				p.teleport_to(g + Vector2(2.0, 0.0))
		"power":
			if main.phase == main.Phase.PLAYING and main.level_num == 1:
				for i in main.world.generators.size():
					main.world.switch_on(i)
		"lobby":
			if main.phase == main.Phase.PLAYING:
				main.leave_level()
	_apply_locomotion()
	_refresh_buttons()


func _apply_locomotion() -> void:
	var loco = main.player.loco
	loco.max_speed = Config.MAX_SPEED * (2.4 if speed_on else 1.0)
	loco.jump_multiplier = Config.JUMP_MULT * (1.5 if speed_on else 1.0) * (2.2 if jump_on else 1.0)
	loco.max_jump_speed = Config.MAX_JUMP_SPEED * (3.0 if jump_on else 1.0)
	main.player.fly_speed = 9.0 if speed_on else 6.0


# ------------------------------------------------------------------- hammer

func _build_hammer() -> void:
	_hammer = Node3D.new()
	_hammer.visible = false
	main.player.right_hand.add_child(_hammer)
	_hammer.rotation_degrees = Vector3(-35.0, 0.0, 0.0)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.25, 0.14, 0.07)
	var hd := StandardMaterial3D.new()
	hd.albedo_color = Color(0.7, 0.05, 0.05)
	hd.emission_enabled = true
	hd.emission = Color(0.9, 0.05, 0.05)
	hd.emission_energy_multiplier = 0.6
	var handle := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.018
	cm.bottom_radius = 0.022
	cm.height = 0.5
	handle.mesh = cm
	handle.material_override = wood
	handle.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	handle.position = Vector3(0.0, 0.0, -0.22)
	_hammer.add_child(handle)
	var head := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 0.14, 0.24)
	head.mesh = bm
	head.material_override = hd
	head.position = Vector3(0.0, 0.0, -0.5)
	head.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	_hammer.add_child(head)


func _hammer_head_world() -> Vector3:
	return _hammer.global_transform * Vector3(0.0, 0.0, -0.5)


# --------------------------------------------------------------------- loop

func _process(delta: float) -> void:
	_key_cd = maxf(0.0, _key_cd - delta)
	_btn_cd = maxf(0.0, _btn_cd - delta)
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			_refresh_lamps()
	var player = main.player
	var fists: Array = [player.fist_world(0), player.fist_world(1), player.loco.follower[0], player.loco.follower[1]]

	if main.lobby.root.visible and _key_cd <= 0.0:
		for k: Dictionary in _keys:
			var wp: Vector3 = _keypad.global_transform * (k["local"] as Vector3)
			for f: Vector3 in fists:
				if f.distance_to(wp) < 0.075:
					_key_cd = 0.35
					_press_key(k["label"])
					break
			if _key_cd > 0.0:
				break

	if menu_open and _btn_cd <= 0.0:
		for b: Dictionary in _btns:
			var wp: Vector3 = (b["node"] as Node3D).global_position
			var hit: bool = false
			for f: Vector3 in fists:
				var loc: Vector3 = _panel.global_transform.affine_inverse() * f
				var nl: Vector3 = _panel.global_transform.affine_inverse() * wp
				if absf(loc.x - nl.x) < 0.17 and absf(loc.y - nl.y) < 0.042 and absf(loc.z) < 0.07:
					hit = true
			if hit:
				_btn_cd = 0.4
				_activate(b["id"])
				break

	if bright:
		var e: Environment = main.world.environment
		if e != null:
			e.ambient_light_energy = 1.8
			e.ambient_light_color = Color(0.8, 0.82, 0.9)
			e.fog_density = 0.004

	if hammer_on and main.phase == main.Phase.PLAYING and main.monster.visible:
		var hp: Vector3 = _hammer_head_world()
		var speed: float = hp.distance_to(_hammer_last) / maxf(delta, 0.0001)
		_hammer_last = hp
		var target: Vector3 = main.monster.global_position + Vector3(0.0, 1.0, 0.0)
		if speed > 2.2 and hp.distance_to(target) < 1.0:
			main.monster.banish(90.0)
			_bonk.play()
	else:
		_hammer_last = _hammer_head_world() if _hammer != null else Vector3.ZERO
