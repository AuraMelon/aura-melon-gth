extends Node
## Developer tool: renders still frames of the game from camera positions listed in a JSON file.
##   godot --path . -- --shots=views.json --out=/some/dir
## Each view: {"name": "x", "mode": "level"|"lobby", "pos": [x,y,z], "target": [x,y,z]}

var main = null


func _ready() -> void:
	var views_path: String = ""
	var out_dir: String = "."
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			views_path = a.substr(8)
		elif a.begins_with("--out="):
			out_dir = a.substr(6)
	var views: Array = JSON.parse_string(FileAccess.get_file_as_string(views_path))
	main.player.enabled = false
	main.player.camera.fov = 90.0
	await get_tree().create_timer(1.5).timeout
	for v: Dictionary in views:
		if main.has_method("dev_show"):
			main.dev_show(str(v.get("mode", "level")))
		var pos := Vector3(v["pos"][0], v["pos"][1], v["pos"][2])
		var target := Vector3(v["target"][0], v["target"][1], v["target"][2])
		main.player.global_position = pos - Vector3(0.0, 1.7, 0.0)
		var d: Vector3 = target - pos
		main.player.rotation.y = atan2(-d.x, -d.z)
		main.player.camera.rotation.x = atan2(d.y, Vector2(d.x, d.z).length())
		if v.has("left_hand"):
			var h: Array = v["left_hand"]
			main.player.left_hand.position = Vector3(h[0], h[1], h[2])
			if v.has("left_rot"):
				var r: Array = v["left_rot"]
				main.player.left_hand.rotation_degrees = Vector3(r[0], r[1], r[2])
		main.player.camera.fov = float(v.get("fov", 90.0))
		if v.has("time_scale"):
			Engine.time_scale = float(v["time_scale"])
		await get_tree().create_timer(float(v.get("wait", 1.2))).timeout
		await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [out_dir, str(v["name"])])
		print("saved ", v["name"])
	get_tree().quit(0)
