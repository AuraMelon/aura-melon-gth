extends Node
## --dreamshot: renders Dreamcore rooms, the forest slide, and the chaser.
var main = null
func _s(name: String) -> void:
	for i in 30: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/claude-0/shots/%s.png" % name)
	print("SHOT %s tris=%d" % [name, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])

func _look(p, at: Vector3, from: Vector3, px: float = 0.0) -> void:
	p.teleport_to(Vector2(from.x, from.z), 0.0)
	p.global_position.y = from.y
	var d: Vector3 = at - p.camera.global_position
	p.rotation.y = atan2(-d.x, -d.z)
	p.camera.rotation.x = px

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/claude-0/shots")
	await get_tree().create_timer(0.5).timeout
	var p = main.player
	var dc = main.dreamcore
	main.go_dream(false)
	await get_tree().process_frame
	# Room A
	_look(p, dc.W(0, 1.5, 0), dc.W(-6, 1.6, -6), -0.05)
	await _s("dream_a")
	# alley bend
	_look(p, dc.W(16.5, 1.4, 6), dc.W(10, 1.6, 0), 0.0)
	await _s("dream_alley")
	# Room B (red slide pool)
	_look(p, dc.W(18, 1.5, 24), dc.W(12, 1.6, 20), 0.05)
	await _s("dream_b")
	# Room C (cloud pool)
	_look(p, dc.W(16, 1.5, 48), dc.W(16.5, 1.6, 40), 0.0)
	await _s("dream_c")
	# forest slide + chaser
	main.go_forest(false)
	main.forest._hunt_t = 13.9
	await get_tree().create_timer(0.3).timeout
	var st: Vector3 = main.forest.slide_top
	_look(p, st, st + Vector3(3, 1.0, 3), -0.1)
	await _s("forest_slide")
	# force the chaser to appear in front
	main.forest._chasing = false; main.forest._hunt_t = 14.0
	main.forest._update_chaser(0.1, p.camera.global_position, Vector3.FORWARD)
	main.forest._chaser.global_position = p.camera.global_position + Vector3(0, -1.6, -6)
	_look(p, p.camera.global_position + Vector3(0, 0, -6), p.camera.global_position, 0.1)
	main.forest._chaser.global_position = main.forest.center + Vector3(0,0,0)
	var cpos: Vector3 = p.camera.global_position - p.camera.global_transform.basis.z * 6.0
	cpos.y = main.forest.center.y
	main.forest._chaser.global_position = cpos
	main.forest._chaser.visible = true
	var rev := OmniLight3D.new()       # a faint reveal just for the screenshot
	rev.light_color = Color(0.6, 0.65, 0.8); rev.light_energy = 2.5; rev.omni_range = 12.0
	rev.position = p.camera.global_position + Vector3(0, 0.5, 0)
	main.add_child(rev)
	await _s("chaser")
	get_tree().quit()
