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


## Looping fire crackle: soft noise bed plus random pops (4 s).
static func crackle() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var n: int = RATE * 4
	var out := PackedFloat32Array()
	out.resize(n)
	var lp: float = 0.0
	for i in n:
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.12
		out[i] = lp * 0.18
	for k in 38:
		var start: int = rng.randi_range(0, n - 800)
		var amp: float = rng.randf_range(0.15, 0.7)
		var len: int = rng.randi_range(60, 400)
		var decay: float = rng.randf_range(8.0, 30.0)
		for j in len:
			var t: float = float(j) / float(RATE)
			out[start + j] += rng.randf_range(-1.0, 1.0) * amp * exp(-t * decay * 20.0)
	return _to_stream(out, true)


## A short UI beep at the given frequency.
static func beep(freq: float, seconds: float = 0.18) -> AudioStreamWAV:
	var n: int = int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t: float = float(i) / float(RATE)
		var env: float = minf(t / 0.01, 1.0) * clampf((seconds - t) / 0.06, 0.0, 1.0)
		out[i] = sin(TAU * freq * t) * env * 0.5 + sin(TAU * freq * 2.0 * t) * env * 0.15
	return _to_stream(out, false)


## Deep rumble for the big door (2.5 s).
static func rumble() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var n: int = int(RATE * 2.5)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.02
		var env: float = minf(t / 0.3, 1.0) * clampf((2.5 - t) / 0.6, 0.0, 1.0)
		out[i] = (lp * 6.0 + sin(TAU * 38.0 * t) * 0.5 + sin(TAU * 55.0 * t) * 0.25) * env * 0.5
	return _to_stream(out, false)


## Dark ambient drone for the lobby (6 s, loops).
static func drone() -> AudioStreamWAV:
	var n: int = RATE * 6
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t: float = float(i) / float(RATE)
		# whole numbers of cycles per 6 s so the loop has no click at the seam
		var v: float = sin(TAU * 55.0 * t) * 0.5 + sin(TAU * 82.5 * t) * 0.25 + sin(TAU * 110.0 * t) * 0.12
		v *= 0.6 + 0.4 * sin(TAU * t / 6.0)
		out[i] = v * 0.35
	return _to_stream(out, true)


## A single water drip.
static func drip() -> AudioStreamWAV:
	# soft wet "tick" made of low-passed noise - no pitched, beep-like tone
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var n: int = int(RATE * 0.25)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.12
		out[i] = lp * exp(-t * 30.0) * 0.8
	return _to_stream(out, false)


## Piercing shriek that rises and cracks: played when the monster spots you (~1.6 s).
static func scream() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	var seconds: float = 1.7
	var n: int = int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	var phase2: float = 0.0
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE)
		var env: float = minf(t / 0.03, 1.0) * clampf((seconds - t) / 0.5, 0.0, 1.0)
		var f: float = 520.0 + 900.0 * minf(t / 0.9, 1.0) + sin(TAU * 7.0 * t) * 70.0
		phase += TAU * f / float(RATE)
		phase2 += TAU * f * 1.51 / float(RATE)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.35
		var v: float = sin(phase) * 0.55 + sin(phase2) * 0.35 + lp * 0.35
		v = tanh(v * 3.2)
		var boom: float = sin(TAU * 48.0 * t) * exp(-t * 3.0) * 0.8
		out[i] = (v * 0.55 + boom) * env
	return _to_stream(out, false)


## Heavy crash, descending wail and low boom: played when it catches you (~2.4 s).
static func catch_sting() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 313
	var seconds: float = 2.4
	var n: int = int(RATE * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.5
		var crash: float = lp * exp(-t * 5.0) * 1.1
		var f: float = 1100.0 * exp(-t * 1.6) + 90.0
		phase += TAU * f / float(RATE)
		var wail: float = tanh(sin(phase) * 3.0) * clampf(t / 0.02, 0.0, 1.0) * exp(-t * 0.9) * 0.55
		var boom: float = sin(TAU * (52.0 - t * 12.0) * t) * exp(-t * 1.8) * 1.0
		out[i] = clampf((crash + wail + boom) * clampf((seconds - t) / 0.4, 0.0, 1.0), -1.0, 1.0)
	return _to_stream(out, false)


## A heavy "bonk" for the owner's ban hammer.
static func bonk() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var n: int = int(RATE * 0.7)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.35
		var thud: float = sin(TAU * (130.0 - t * 90.0) * t) * exp(-t * 7.0)
		var ring: float = sin(TAU * 880.0 * t) * exp(-t * 14.0) * 0.4 + sin(TAU * 1320.0 * t) * exp(-t * 18.0) * 0.25
		var snap: float = lp * exp(-t * 60.0) * 0.8
		out[i] = clampf((thud + ring + snap) * 0.9, -1.0, 1.0)
	return _to_stream(out, false)
