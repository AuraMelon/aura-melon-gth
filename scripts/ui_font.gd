extends RefCounted
## One scary font for every sign, plus an auto-fit so the words always stay inside the board.

const FONT_PATH := "res://fonts/GochiHand-Regular.ttf"

static var _font: Font = null


static func font() -> Font:
	if _font == null:
		_font = load(FONT_PATH)
		if _font == null:
			_font = ThemeDB.fallback_font
	return _font


## Gives the label the scary font and remembers the box (metres) its text must fit in.
static func setup(l: Label3D, max_w: float, max_h: float, see_range: float = 10.0) -> void:
	l.font = font()
	l.visibility_range_end = see_range
	l.set_meta("fit_w", max_w)
	l.set_meta("fit_h", max_h)
	l.set_meta("base_px", l.pixel_size)
	fit(l)


## Makes a sign (every mesh and label under `n`) disappear beyond `see_range` metres.
static func far_hide(n: Node, see_range: float = 10.0) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).visibility_range_end = see_range
	for c in n.get_children():
		far_hide(c, see_range)


static func set_text(l: Label3D, t: String) -> void:
	l.text = t
	fit(l)


## Shrinks the text (never enlarges it) until it fits its box.
static func fit(l: Label3D) -> void:
	if not l.has_meta("base_px"):
		return
	var px: float = l.get_meta("base_px")
	var box := Vector2(float(l.get_meta("fit_w")), float(l.get_meta("fit_h")))
	var sz: Vector2 = font().get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_CENTER, -1, l.font_size)
	sz += Vector2(l.outline_size, l.outline_size) * 2.0
	var k: float = 1.0
	if sz.x * px > box.x:
		k = minf(k, box.x / (sz.x * px))
	if sz.y * px > box.y:
		k = minf(k, box.y / (sz.y * px))
	l.pixel_size = px * k


## Fit size of the text in metres (used by tests).
static func text_size(l: Label3D) -> Vector2:
	var sz: Vector2 = font().get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_CENTER, -1, l.font_size)
	sz += Vector2(l.outline_size, l.outline_size) * 2.0
	return sz * l.pixel_size
