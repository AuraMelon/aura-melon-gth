extends Node
## Checks that every sign's text sits inside its board and uses the scary font.
##   godot --headless --path . --fixed-fps 60 -- --signtest

const UiFont = preload("res://scripts/ui_font.gd")

var main = null


func _ready() -> void:
	await get_tree().process_frame
	var failed: bool = false
	var count: int = 0
	var labels: Array = []
	_collect(main, labels)
	# Worst-case dynamic texts
	main.lobby.set_stats(99999, 99999, 99999)
	main.world.reset_objectives()
	for l: Label3D in labels:
		if not l.has_meta("fit_w"):
			print("signtest FAIL: label without a board box: '%s'" % l.text)
			failed = true
			continue
		var sz: Vector2 = UiFont.text_size(l)
		var ok: bool = sz.x <= float(l.get_meta("fit_w")) + 0.001 and sz.y <= float(l.get_meta("fit_h")) + 0.001
		if l.font != UiFont.font() or l.visibility_range_end < 1.0 or l.visibility_range_end > 15.0:
			ok = false
		count += 1
		if not ok:
			print("signtest FAIL: '%s' is %.2f x %.2f m, box %.2f x %.2f" % [l.text.replace("\n", " / "), sz.x, sz.y, float(l.get_meta("fit_w")), float(l.get_meta("fit_h"))])
			failed = true
	for t: String in ["1", "2", "3", "4", "5", "GO", ""]:
		UiFont.set_text(main.lobby.countdown_label, t)
		var s2: Vector2 = UiFont.text_size(main.lobby.countdown_label)
		if s2.x > 1.201 or s2.y > 0.951:
			print("signtest FAIL: countdown '%s' too big" % t)
			failed = true
	print("signtest checked %d signs" % count)
	print("SIGNTEST FAIL" if failed else "SIGNTEST PASS")
	get_tree().quit(1 if failed else 0)


func _collect(n: Node, out: Array) -> void:
	if n is Label3D:
		out.append(n)
	for c in n.get_children():
		_collect(c, out)
