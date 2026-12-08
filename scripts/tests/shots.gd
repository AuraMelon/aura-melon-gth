extends Node
## --shots: screenshots from a few viewpoints (desktop renderer) to /tmp/claude-0/shots.
var main = null


func _shot(name: String) -> void:
	for i in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/claude-0/shots/%s.png" % name)
	print("SHOT %s tris=%d draws=%d" % [name, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/claude-0/shots")
	await get_tree().create_timer(0.5).timeout
	var p = main.player
	main.go_intro()
	p.camera.rotation.x = -0.2
	await _shot("intro")
	main.go_town(false)
	p.camera.rotation.x = 0.0
	await _shot("yard")
	var sp: Vector3 = main.town.spawn
	p.teleport_to(Vector2(sp.x - 6.0, sp.z + 2.0), -PI * 0.3)
	p.camera.rotation.x = 0.3
	await _shot("tree")
	p.camera.rotation.x = 0.0
	p.teleport_to(Vector2(-20, 0), -PI * 0.5)
	await _shot("street")
	p.teleport_to(Vector2(30, -1), PI * 0.5)
	await _shot("street2")
	var bh = main.town.black
	var a: Vector3 = bh.h.L(Vector3(2.0, 0, 9.0))
	p.teleport_to(Vector2(a.x, a.z), bh.h.yaw)
	p.camera.rotation.x = 0.12
	await _shot("black_ext")
	if OS.get_environment("NOFOG") != "":
		main.env_day.fog_enabled = false
		await _shot("black_ext_nofog")
		main.env_day.fog_enabled = true
		main.env_day.glow_enabled = false
		await _shot("black_ext_noglow")
		main.env_day.fog_enabled = true
		main.env_day.glow_enabled = true
	var b: Vector3 = bh.h.L(Vector3(1.5, 0, -3.0))
	p.teleport_to(Vector2(b.x, b.z), bh.h.yaw + PI * 0.45, 1.6)
	p.camera.rotation.x = -0.1
	await _shot("living")
	var c: Vector3 = bh.h.L(Vector3(2.5, 0, -1.0))
	p.teleport_to(Vector2(c.x, c.z), bh.h.yaw - PI * 0.5, 1.6)
	p.camera.rotation.x = 0.25
	await _shot("stairs")
	var d: Vector3 = bh.h.L(Vector3(-3.4, 0, -6.2))
	p.teleport_to(Vector2(d.x, d.z), bh.h.yaw + 0.25, 4.6)
	p.camera.rotation.x = -0.45
	await _shot("bathroom")
	main.go_forest(false)
	p.camera.rotation.x = 0.0
	await _shot("forest")
	p.rotation.y += 2.0
	await _shot("forest2")
	get_tree().quit()
