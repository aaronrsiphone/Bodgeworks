extends Node
## Tiny original arcade sounds, made from sine waves. No asset downloads.
## Four voices keep rapid ring/pin rewards from cutting one another off.

var enabled := true
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _sounds := {}


func _ready() -> void:
	for i in 4:
		var voice := AudioStreamPlayer.new()
		voice.volume_db = -18
		add_child(voice)
		_voices.append(voice)


func play(kind: String, combo := 1) -> void:
	if not enabled or DisplayServer.get_name() == "headless":
		return
	var key := "%s/%d" % [kind, combo]
	if not _sounds.has(key):
		var notes: Array = [660.0, 880.0]
		if kind == "star": notes = [523.25, 659.25, 783.99, 1046.5]
		elif kind == "pin": notes = [220.0, 330.0]
		elif kind == "jump": notes = [440.0, 659.25, 880.0]
		elif kind == "power": notes = [330.0, 440.0, 660.0]
		var bytes := PackedByteArray()
		var rate := 22050
		var duration := 0.085
		for note: float in notes:
			for sample in int(rate * duration):
				var t := sample / float(rate)
				var envelope := sin(PI * t / duration)
				var frequency := note * pow(1.059463, combo - 1)
				var value := int(12000 * envelope * (sin(TAU * frequency * t) + 0.15 * sin(TAU * frequency * 2 * t)))
				bytes.append(value & 255)
				bytes.append((value >> 8) & 255)
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = rate
		stream.data = bytes
		_sounds[key] = stream
	var voice := _voices[_next]
	_next = (_next + 1) % _voices.size()
	voice.stream = _sounds[key]
	voice.play()
