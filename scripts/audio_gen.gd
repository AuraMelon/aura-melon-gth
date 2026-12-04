extends RefCounted
## Procedurally generated sound effects, so the game needs no audio files.

const RATE := 22050


static func _to_stream(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var v: int = int(clampf(samples[i], -1.0, 1.0) * 32000.0)
		data.encode_s16(i * 2, v)
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = samples.size()
	return s


## Low, distorted monster roar (~1.6 s).
static func roar() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var n: int = int(RATE * 1.6)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE)
		var freq: float = lerpf(150.0, 62.0, clampf(t / 1.5, 0.0, 1.0)) + sin(t * 38.0) * 9.0
		phase += TAU * freq / float(RATE)
		var tone: float = sin(phase) + 0.5 * sin(phase * 2.0) + 0.3 * sin(phase * 3.0)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.25
		var env: float = minf(t / 0.12, 1.0) * clampf((1.6 - t) / 0.5, 0.0, 1.0)
		out[i] = tanh((tone * 0.8 + lp * 1.2) * 1.6) * env * 0.8
	return _to_stream(out, false)


## A heavy footstep thud (~0.3 s).
static func thud() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var n: int = int(RATE * 0.3)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE)
		var env: float = exp(-t * 14.0)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.08
		out[i] = (sin(TAU * 52.0 * t) * 0.9 + lp * 0.6) * env
	return _to_stream(out, false)


## Looping double heartbeat (1 s).
static func heartbeat() -> AudioStreamWAV:
	var n: int = RATE
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t: float = float(i) / float(RATE)
		var v: float = 0.0
		v += sin(TAU * 48.0 * t) * exp(-t * 22.0)
		var t2: float = t - 0.22
		if t2 > 0.0:
			v += sin(TAU * 42.0 * t2) * exp(-t2 * 22.0) * 0.75
		out[i] = v * 0.9
	return _to_stream(out, true)


## Looping soft wind bed (4 s).
static func wind() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var body: int = RATE * 4
	var overlap: int = RATE / 2
	var raw := PackedFloat32Array()
	raw.resize(body + overlap)
	var lp: float = 0.0
	for i in raw.size():
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.03
		raw[i] = lp
	var out := PackedFloat32Array()
	out.resize(body)
	for i in body:
		var v: float = raw[i]
		if i < overlap:
			var w: float = float(i) / float(overlap)
			v = lerpf(raw[body + i], raw[i], w)
		var t: float = float(i) / float(RATE)
		var swell: float = 0.65 + 0.35 * sin(TAU * t / 4.0)
		out[i] = v * 3.0 * swell
	return _to_stream(out, true)
