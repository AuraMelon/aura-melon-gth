extends Node
const Config = preload("res://scripts/config.gd")
## --ownertest: keypad unlock, menu actions, ban hammer, god mode (headless).
var main = null
var _fails: int = 0

func _check(c: bool, msg: String) -> void:
	if c:
		print("owner ok: ", msg)
	else:
		print("owner FAIL: ", msg)
		_fails += 1

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var om = main.owner_mod
	om.unlocked = false
	om.toggle_menu()
	_check(not om.menu_open, "menu stays shut while locked")
	for c in "000000":
		om._press_key(c)
	_check(not om.unlocked, "a wrong code does not unlock")
	var code: String = FileAccess.get_file_as_string("/tmp/owner_code.txt") if FileAccess.file_exists("/tmp/owner_code.txt") else ""
	if code != "":
		for c in code:
			om._press_key(c)
		_check(om.unlocked, "the right code unlocks owner mode")
	else:
		om.unlocked = true
	om.toggle_menu()
	_check(om.menu_open, "menu opens when unlocked")
	var p = main.player
	om._activate("fly")
	_check(p.fly_mode, "fly turns on")
	om._activate("fly")
	_check(not p.fly_mode, "fly turns off")
	om._activate("speed")
	_check(p.loco.max_speed > Config.MAX_SPEED * 2.0, "super speed raises the speed cap")
	om._activate("speed")
	om._activate("god")
	_check(om.god, "god mode on")
	# monster banish
	main.enter_level()
	await get_tree().process_frame
	main.monster.pos2 = Vector2(30.0, 30.0)
	om._activate("banish")
	_check(main.monster.banished_t > 0.0 and not main.monster.visible, "banish hides the monster")
	main.monster.update_ai(100.0, Vector2.ZERO, true)
	_check(main.monster.visible and main.monster.banished_t == 0.0, "the monster comes back after the ban")
	om._activate("power")
	_check(main.world.vent_open, "power all opens the vent")
	om._press_key("#")
	_check(not om.unlocked, "# locks owner mode again")
	print("OWNERTEST ", "PASS" if _fails == 0 else "FAIL")
	get_tree().quit()
