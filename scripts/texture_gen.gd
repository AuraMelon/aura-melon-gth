extends RefCounted
## Procedural textures (generated once at start-up, so the game ships with no image files).


static func _noise(seed_value: int, freq: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	return n


## Returns {"albedo": ImageTexture, "normal": ImageTexture}. Seamless, so it tiles.
## contrast > 0 turns the blend between the two colours into distinct patches.
static func make_pair(seed_value: int, freq: float, octaves: int, col_a: Color, col_b: Color,
		bump: float, size: int = 128, contrast: float = 0.0) -> Dictionary:
	var big: Image = _noise(seed_value, freq, octaves).get_seamless_image(size, size, false)
	var fine: Image = _noise(seed_value + 101, freq * 5.0, 3).get_seamless_image(size, size, false)
	var heights := PackedFloat32Array()
	heights.resize(size * size)
	var albedo := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var b: float = big.get_pixel(x, y).r
			var f: float = fine.get_pixel(x, y).r
			var v: float = b * 0.7 + f * 0.3
			if contrast > 0.0:
				v = smoothstep(0.5 - contrast, 0.5 + contrast, v)
			heights[y * size + x] = b * 0.5 + f * 0.5
			var shade: float = 0.75 + 0.5 * f
			albedo.set_pixel(x, y, col_a.lerp(col_b, v) * shade)
	var normal := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var xl: float = heights[y * size + (x - 1 + size) % size]
			var xr: float = heights[y * size + (x + 1) % size]
			var yu: float = heights[((y - 1 + size) % size) * size + x]
			var yd: float = heights[((y + 1) % size) * size + x]
			var n := Vector3((xl - xr) * bump, (yu - yd) * bump, 1.0).normalized()
			normal.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	albedo.generate_mipmaps()
	normal.generate_mipmaps()
	return {"albedo": ImageTexture.create_from_image(albedo), "normal": ImageTexture.create_from_image(normal)}


## A soft round glow, used for flames, smoke, fireflies, stars and light halos.
static func glow_texture(size: int = 64, sharp: float = 1.6) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c: float = float(size - 1) * 0.5
	for y in size:
		for x in size:
			var d: float = Vector2(float(x) - c, float(y) - c).length() / c
			var a: float = pow(clampf(1.0 - d, 0.0, 1.0), sharp)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)
