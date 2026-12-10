extends Node
## --shots: screenshots from a few viewpoints (desktop renderer) to /tmp/claude-0/shots.
## SHOTSET=town,house,dream,ride,owner picks groups (default: all).
var main = null


func _shot(name: String) -> void:
	for i in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/claude-0/shots/%s.png" % name)
	print("SHOT %s tris=%d draws=%d" % [name, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])


func _want(set_name: String) -> bool:
	var s: String = OS.get_environment("SHOTSET")
	return s == "" or set_name in s.split(",")


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/claude-0/shots")
	await get_tree().create_timer(0.5).timeout
	var p = main.player
	if _want("owner"):
		main.go_intro()
		await get_tree().create_timer(3.0).timeout
		var kp: Vector3 = main.intro.keypad_pos
		var sp: Vector3 = main.intro.spawn
		var d: Vector3 = (kp - sp).normalized()
		p.teleport_to(Vector2(kp.x - d.x * 1.1, kp.z - d.z * 1.1), atan2(-d.x, -d.z))
		p.camera.rotation.x = -0.35
		await _shot("keypad")
		main.owner_menu.unlocked = true
		main.owner_menu.toggle_menu()
		main.owner_menu.press_button("speed")
		main.owner_menu.toggle_menu()
		main.owner_menu.toggle_menu()
		p.camera.rotation.x = -0.45
		p.left_hand.position = Vector3(-0.12, 0.55, -0.42)
		await _shot("owner_menu")
		main.owner_menu.set_unlocked(false)
	if _want("hands"):
		main.go_town(false)
		p.teleport_to(Vector2(-20, 0), -PI * 0.5)
		p.camera.rotation.x = -0.25
		p.left_hand.position = Vector3(-0.32, 0.5, -0.45)
		p.right_hand.position = Vector3(0.3, 0.62, -0.5)
		p.right_hand.rotation = Vector3(0.0, 0.0, -1.2)
		p.set("debug_curl", [1.0, 0.0])
		await _shot("hands_grip")
		p.set("debug_curl", [0.0, 1.0])
		p.left_hand.rotation = Vector3(1.2, 0.0, 0.0)
		await _shot("hands_grip2")
		p.set("debug_curl", null)
	if _want("town"):
		main.go_town(false)
		p.camera.rotation.x = 0.0
		p.teleport_to(Vector2(-20, 0), -PI * 0.5)
		await _shot("street")
		p.teleport_to(Vector2(30, -1), PI * 0.5)
		await _shot("street2")
	if _want("house"):
		main.go_town(false)
		p.teleport_to(Vector2(-2.0, -8.0), 0.0)
		p.camera.rotation.x = 0.25
		await _shot("house_front")
		var bh = main.town.black
		var a: Vector3 = bh.h.L(Vector3(2.0, 0, 9.0))
		p.teleport_to(Vector2(a.x, a.z), bh.h.yaw)
		p.camera.rotation.x = 0.12
		await _shot("black_ext")
		var c: Vector3 = bh.h.L(Vector3(2.4, 0, -0.6))
		p.teleport_to(Vector2(c.x, c.z), bh.h.yaw - PI * 0.62, 1.6)
		p.camera.rotation.x = 0.3
		await _shot("stairs")
		var c2: Vector3 = bh.h.L(Vector3(3.0, 0, -5.2))
		p.teleport_to(Vector2(c2.x, c2.z), bh.h.yaw - PI * 0.3, 4.6)
		p.camera.rotation.x = -0.4
		await _shot("stairs_top")
	if _want("dream"):
		main.go_dream(false)
		p.camera.rotation.x = 0.1
		await _shot("dream_underwater")
		var dc = main.dreamcore
		p.teleport_to(Vector2(dc.c.x + 4.0, dc.c.z - 12.0), PI * 0.8)
		p.camera.rotation.x = 0.08
		await _shot("dream_hills")
		p.teleport_to(Vector2(dc.c.x - 8.0, dc.c.z - 12.0), PI * 0.2)
		await _shot("dream_tower")
		p.teleport_to(Vector2(dc.c.x + 10.0, dc.c.z + 16.0), PI * 0.1)
		p.camera.rotation.x = 0.15
		await _shot("dream_poles")
		var gp: Vector3 = dc.gate_pos
		var ex: Vector3 = dc.exit_pos
		var dir: Vector3 = (gp - ex).normalized()
		p.teleport_to(Vector2(gp.x + dir.x * 6.0, gp.z + dir.z * 6.0), atan2(dir.x, dir.z))
		p.camera.rotation.x = 0.1
		await _shot("dream_gate")
		for k in 5:
			var e: Dictionary = dc.eyes[k]
			var n: Vector3 = e["normal"]
			var pp: Vector3 = (e["pos"] as Vector3) + Vector3(n.x, 0, n.z).normalized() * 9.0 if absf(n.y) < 0.9 else (e["pos"] as Vector3)
			if k == 0:
				pp = (e["pos"] as Vector3) + Vector3(n.x, 0, n.z).normalized() * 12.0
			p.teleport_to(Vector2(pp.x, pp.z), atan2(n.x, n.z))
			p.camera.rotation.x = 0.35 if k == 0 else 0.12
			if k == 2:
				dc.touch_eye(2)
			await _shot("dream_house%d" % k)
		for k in 5:
			dc.touch_eye(k)
		await get_tree().create_timer(3.5).timeout
		p.teleport_to(Vector2(gp.x + dir.x * 6.0, gp.z + dir.z * 6.0), atan2(dir.x, dir.z))
		p.camera.rotation.x = 0.1
		await _shot("dream_gate_open")
	if _want("rope"):
		main.go_dream(false)
		var dc = main.dreamcore
		var rp: Vector3 = dc.ropes[0].point(dc.ropes[0].length - 2.0)
		p.teleport_to(Vector2(rp.x + 3.0, rp.z + 2.5), atan2(3.0, 2.5))
		p.camera.rotation.x = 0.35
		await _shot("tower_rope")
	if _want("dark"):
		main.go_dream(false)
		var dc = main.dreamcore
		p.teleport_to(Vector2(dc.c.x + 40.0, dc.c.z + 40.0), 0.0)
		await get_tree().create_timer(0.3).timeout
		dc._start_dark(p.camera.global_position, -p.camera.global_transform.basis.z)
		var f: Vector3 = -p.camera.global_transform.basis.z
		f.y = 0.0
		var mp: Vector3 = p.camera.global_position + f.normalized() * 28.0
		dc._monster.global_position = dc.W(mp.x - dc.c.x, mp.z - dc.c.z)
		dc._dark_t = -100.0
		p.camera.rotation.x = 0.12
		await _shot("dark_monster")
		dc._end_dark()
		dc.dark = true
		main._torch.visible = false
		main.world_env.environment = main.env_dream
		dc._monster.visible = true
		dc._mcaught_t = 100.0
		await _shot("light_monster")
		dc.reset_eyes()
	if _want("ride"):
		main.go_forest(false)
		var hp: Vector3 = main.forest.hole_pos
		p.teleport_to(Vector2(hp.x, hp.z + 3.4), 0.0)
		p.camera.rotation.x = -0.55
		await _shot("slide_mouth")
		p.camera.rotation.x = -0.2
		main.ride_slide()
		await get_tree().create_timer(1.0).timeout
		p.camera.rotation.x = -1.2
		await _shot("slide_drop")
		await get_tree().create_timer(4.0).timeout
		p.camera.rotation.x = -0.1
		await _shot("slide_inside")
		await get_tree().create_timer(12.5).timeout
		await _shot("slide_end")
		await get_tree().create_timer(3.5).timeout
		var sl = main.slide
		var back: Vector3 = sl.exit_pos + sl.exit_dir * 12.0
		p.teleport_to(Vector2(back.x, back.z), atan2(sl.exit_dir.x, sl.exit_dir.z))
		p.camera.rotation.x = 0.05
		await _shot("slide_exit")
	get_tree().quit()
