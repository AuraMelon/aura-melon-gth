extends Node3D
## A chunky old-style computer - beige CRT monitor on a desk with a full poke keyboard - for
## typing a room code, the way you pick a lobby in Gorilla Tag. Poke the keys with your hands;
## the code shows on the green CRT. Press ENTER to join that room, DELETE to rub out a letter.
## The screen also shows whether you are connected and how many players are in your room.

const Geo = preload("res://scripts/world/geo.gd")
const Mats = preload("res://scripts/world/mats.gd")

const MAX_LEN := 8
const KEY := 0.052            # key size
const GAP := 0.06             # key spacing
const COOLDOWN := 0.28

var main = null
var origin: Vector3
var yaw: float
var _b: Basis

var _keys: Array = []         # [{pos: Vector3 (world), label: String}]
var _buf: String = ""
var _cd: float = 0.0
var _vp: SubViewport
var _label: Label
var _status: Label
var _last_text: String = "~"
var _flash: float = 0.0
var _finding: float = 0.0


func setup(m, pos: Vector3, facing_yaw: float) -> void:
	main = m
	origin = pos
	yaw = facing_yaw
	_b = Basis(Vector3.UP, yaw)


func L(p: Vector3) -> Vector3:
	return origin + _b * p


func _ready() -> void:
	var geo = Geo.new(self)
	Mats.build(geo)
	geo.mats["pc"] = geo.mats["siding_beige"]
	# desk
	geo.rbox("furn_wood", L(Vector3(0, 0.74, 0)), Vector3(1.3, 0.06, 0.7), yaw, 0.02, true, false)
	for q in [[-0.55, -0.28], [0.55, -0.28], [-0.55, 0.28], [0.55, 0.28]]:
		geo.rbox("furn_wood", L(Vector3(q[0], 0.37, q[1])), Vector3(0.07, 0.74, 0.07), yaw, 0.015, true, false)
	# monitor: body, bezel, a little stand, and vents
	geo.rbox("pc", L(Vector3(0, 1.02, -0.12)), Vector3(0.62, 0.52, 0.55), yaw, 0.05, true, false)
	geo.rbox("pc", L(Vector3(0, 0.8, -0.05)), Vector3(0.32, 0.06, 0.28), yaw, 0.03, true, false)
	geo.rbox("trim", L(Vector3(0, 1.04, 0.17)), Vector3(0.58, 0.46, 0.06), yaw, 0.03, false, false)
	# a power light
	var pl := StandardMaterial3D.new()
	pl.albedo_color = Color(0.2, 1.0, 0.3)
	pl.emission_enabled = true
	pl.emission = Color(0.2, 1.0, 0.3)
	pl.emission_energy_multiplier = 1.5
	var light := MeshInstance3D.new()
	var lm := SphereMesh.new()
	lm.radius = 0.012
	lm.height = 0.024
	light.mesh = lm
	light.material_override = pl
	light.position = L(Vector3(0.24, 0.82, 0.2))
	add_child(light)
	geo.commit(self)
	_build_screen()
	_build_keyboard()
	_render_screen()


func _build_screen() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(320, 240)
	_vp.transparent_bg = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.06, 0.03)
	bg.size = Vector2(320, 240)
	_vp.add_child(bg)
	var title := Label.new()
	title.text = "AURA-MELON NET"
	title.position = Vector2(14, 10)
	title.add_theme_color_override("font_color", Color(0.4, 1.0, 0.5))
	title.add_theme_font_size_override("font_size", 22)
	_vp.add_child(title)
	var tag := Label.new()
	tag.text = "ROOM CODE:"
	tag.position = Vector2(14, 70)
	tag.add_theme_color_override("font_color", Color(0.3, 0.9, 0.4))
	tag.add_theme_font_size_override("font_size", 20)
	_vp.add_child(tag)
	_label = Label.new()
	_label.position = Vector2(14, 100)
	_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.7))
	_label.add_theme_font_size_override("font_size", 40)
	_vp.add_child(_label)
	_status = Label.new()
	_status.position = Vector2(14, 185)
	_status.add_theme_color_override("font_color", Color(0.35, 0.95, 0.45))
	_status.add_theme_font_size_override("font_size", 20)
	_vp.add_child(_status)
	# the glowing screen quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = _vp.get_texture()
	mat.emission_enabled = true
	mat.emission_texture = _vp.get_texture()
	mat.emission_energy_multiplier = 1.3
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.5, 0.375)
	q.mesh = qm
	q.material_override = mat
	q.position = L(Vector3(0, 1.04, 0.205))
	q.rotation.y = yaw
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(q)


func _build_keyboard() -> void:
	var geo = Geo.new(self)
	Mats.build(geo)
	geo.mats["key"] = geo.mats["concrete_plain"]
	var rows: Array = ["1234567890", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
	var kb_y: float = 0.785
	var kb_z: float = 0.18
	var tilt: float = 0.12
	for r in rows.size():
		var row: String = rows[r]
		var z: float = kb_z + float(r) * GAP
		var y: float = kb_y + float(r) * GAP * tilt
		var w: float = float(row.length()) * GAP
		for i in row.length():
			var x: float = -w * 0.5 + GAP * 0.5 + float(i) * GAP
			_key(geo, x, y, z, row[i])
	# bottom row: DEL, FIND (auto-join a host on this WiFi), HOST (be the host), GO (join typed address)
	var by: float = kb_y + 4.0 * GAP * tilt
	var bz: float = kb_z + 4.0 * GAP
	_key(geo, -0.27, by, bz, "DEL", 0.11, Color(0.7, 0.3, 0.2))
	_key(geo, -0.09, by, bz, "FIND", 0.12, Color(0.2, 0.45, 0.75))
	_key(geo, 0.10, by, bz, "HOST", 0.12, Color(0.75, 0.55, 0.2))
	_key(geo, 0.28, by, bz, "GO", 0.11, Color(0.25, 0.6, 0.3))
	geo.commit(self)


func _key(geo, x: float, y: float, z: float, label: String, w: float = KEY, tint: Color = Color(1, 1, 1)) -> void:
	var mname: String = "key"
	if tint != Color(1, 1, 1):
		mname = "key_" + label
		var m := StandardMaterial3D.new()
		m.albedo_color = tint
		m.roughness = 0.5
		m.vertex_color_use_as_albedo = true
		geo.mats[mname] = m
	geo.rbox(mname, L(Vector3(x, y, z)), Vector3(w, 0.03, KEY), yaw, 0.012, false, false)
	# cap label
	var cap := Label3D.new()
	cap.text = label
	cap.font_size = 48 if label.length() == 1 else 28
	cap.pixel_size = 0.0012
	cap.modulate = Color(0.1, 0.1, 0.12)
	cap.outline_size = 0
	cap.rotation_degrees = Vector3(-90, rad_to_deg(yaw) + 180.0, 0)
	cap.position = L(Vector3(x, y + 0.018, z))
	add_child(cap)
	_keys.append({"pos": L(Vector3(x, y + 0.02, z)), "label": label})


func _render_screen() -> void:
	var shown: String = _buf
	if _flash > 0.0:
		shown = _buf + " OK"
	_label.text = shown if shown != "" else "_"
	var st: String = ""
	if main == null or main.net == null:
		st = "OFFLINE"
	elif main.net.is_host:
		st = "HOSTING  %s\nPLAYERS:%d" % [main.net.local_ip(), main.remotes.size() + 1]
	elif main.net.connected:
		st = "ONLINE  PLAYERS:%d" % (main.remotes.size() + 1)
	elif _finding > 0.0:
		st = "LOOKING FOR A HOST..."
	elif main.Config.SERVER_URL != "":
		st = "CONNECTING..."
	else:
		st = "HOST, or FIND to join"
	_status.text = st


func _press(label: String) -> void:
	match label:
		"DEL":
			if _buf.length() > 0:
				_buf = _buf.substr(0, _buf.length() - 1)
		"HOST":
			if main != null:
				main.net_host()
				_flash = 1.2
		"FIND":
			if main != null:
				_finding = 4.0
		"GO":
			if main == null:
				pass
			elif _buf.find(".") != -1:
				main.net_join(_buf)           # a typed IP address
				_flash = 1.2
			elif _buf.length() > 0:
				main.change_room(_buf.to_lower())   # a room code on the internet server
				_flash = 1.2
		_:
			if _buf.length() < MAX_LEN:
				_buf += label
	_render_screen()


func _process(delta: float) -> void:
	_cd = maxf(0.0, _cd - delta)
	if _finding > 0.0 and main != null and main.net != null:
		_finding -= delta
		var url: String = main.net.find_host_url()
		if url != "":
			_finding = 0.0
			main.net_join(url)
			_flash = 1.2
		_render_screen()
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			_render_screen()
	# keep the player count fresh
	if Engine.get_process_frames() % 20 == 0:
		_render_screen()
	if main == null or main.player == null or _cd > 0.0:
		return
	var hands: Array = [main.player.fist_world(0), main.player.fist_world(1), main.player.loco.follower[0], main.player.loco.follower[1]]
	for k: Dictionary in _keys:
		var wp: Vector3 = k["pos"]
		for f: Vector3 in hands:
			if f.distance_to(wp) < 0.05:
				_cd = COOLDOWN
				_press(k["label"])
				return
