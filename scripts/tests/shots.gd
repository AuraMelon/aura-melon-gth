extends Node
## --shots: saves screenshots from a few viewpoints (desktop renderer) to /tmp/claude-0/shots.
var main = null
func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/claude-0/shots")
	await get_tree().create_timer(0.5).timeout
	var p = main.player
	var views: Array = [
		["intro", "intro", Vector2(0, 0), 0.0, -0.25],
		["yard", "town", Vector2(0, 0), 0.0, 0.0],
		["yard2", "town", Vector2(0, 0), 2.4, -0.05],
		["street", "town", Vector2(-20, 0), -PI * 0.5, 0.02],
		["street2", "town", Vector2(30, -1), PI * 0.5, 0.0],
		["bridge", "town", Vector2(74, 0), -PI * 0.5 + 0.2, -0.05],
		["roof", "town", Vector2(-2, -21), 1.2, -0.25],
	]
	for v: Array in views:
		if v[1] == "intro":
			main.go_intro()
		else:
			main.go_town(false)
			var s: Vector3 = main.town.spawn
			if v[0] != "yard" and v[0] != "yard2":
				p.teleport_to(v[2], v[3])
			else:
				p.teleport_to(Vector2(s.x, s.z), main.town.spawn_yaw + v[3])
		if v[1] == "intro":
			p.rotation.y = v[3]
		p.camera.rotation.x = v[4]
		for i in 40:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/claude-0/shots/%s.png" % v[0])
		print("SHOT %s tris=%d draws=%d" % [v[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	get_tree().quit()
