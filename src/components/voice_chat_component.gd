class_name VoiceChatComponent
extends Node

## Proximity voice chat via native AudioStreamMicrophone + AudioEffectCapture
## and per-player AudioStreamPlayer3D (AudioStreamGenerator) on the Voice bus.

const TARGET_SAMPLE_RATE: int = 16000
const MIC_BUS_NAME: StringName = &"MicCapture"
const VOICE_BUS_NAME: StringName = &"Voice"
const MAX_PACKET_FRAMES: int = 1024
const SPEAK_NOISE_THRESHOLD: float = 0.08
const NOISE_PULSE_INTERVAL_MSEC: int = 450

@export var player: CharacterBody3D
@export var noise_emitter: NoiseEmitterComponent
@export var voice_player_3d: AudioStreamPlayer3D

var _capture: AudioEffectCapture
var _mic_player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _last_noise_msec: int = 0


func _ready() -> void:
	if is_multiplayer_authority():
		_setup_local_capture()
	else:
		_setup_remote_playback()


func _process(_delta: float) -> void:
	if not is_multiplayer_authority() or player == null:
		return

	var is_paused: bool = bool(player.get("is_paused"))
	var ptt_active: bool = Input.is_action_pressed("push_to_talk") and not is_paused
	player.set("is_speaking", ptt_active)

	if _capture == null:
		return
	if not ptt_active:
		_capture.clear_buffer()
		return

	var available: int = _capture.get_frames_available()
	if available <= 0:
		return

	var input_rate: float = AudioServer.get_mix_rate()
	var step: float = maxf(1.0, input_rate / float(TARGET_SAMPLE_RATE))
	var max_pull: int = mini(available, int(float(MAX_PACKET_FRAMES) * step))
	var stereo_frames: PackedVector2Array = _capture.get_buffer(max_pull)
	if stereo_frames.is_empty():
		return

	var downsampled: PackedFloat32Array = _downsample_to_mono(stereo_frames, step)
	if downsampled.is_empty():
		return

	var rms: float = _compute_rms(downsampled)
	if rms >= SPEAK_NOISE_THRESHOLD and noise_emitter != null:
		var now_msec: int = Time.get_ticks_msec()
		if now_msec - _last_noise_msec >= NOISE_PULSE_INTERVAL_MSEC:
			_last_noise_msec = now_msec
			var loudness: float = clampf(rms * 3.0, 0.25, 1.1)
			noise_emitter.emit_noise(8.0 + loudness * 8.0, loudness, player.get_multiplayer_authority())

	if NetworkManager.is_connected_to_network():
		var pcm_bytes: PackedByteArray = _encode_s16_pcm(downsampled)
		if not pcm_bytes.is_empty():
			_rpc_receive_voice_packet.rpc(pcm_bytes, TARGET_SAMPLE_RATE)


func _setup_local_capture() -> void:
	if not bool(ProjectSettings.get_setting("audio/driver/enable_input", false)):
		return
	var devices: PackedStringArray = AudioServer.get_input_device_list()
	if devices.is_empty():
		return

	var bus_idx: int = AudioServer.get_bus_index(MIC_BUS_NAME)
	if bus_idx < 0:
		return

	for i: int in range(AudioServer.get_bus_effect_count(bus_idx)):
		var effect: AudioEffect = AudioServer.get_bus_effect(bus_idx, i)
		if effect is AudioEffectCapture:
			_capture = effect as AudioEffectCapture
			break

	if _capture == null:
		return

	_mic_player = AudioStreamPlayer.new()
	_mic_player.name = "LocalMicInput"
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = MIC_BUS_NAME
	add_child(_mic_player)
	_mic_player.play()


func _setup_remote_playback() -> void:
	if voice_player_3d == null:
		return
	voice_player_3d.bus = VOICE_BUS_NAME
	voice_player_3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	voice_player_3d.unit_size = 3.0
	voice_player_3d.max_distance = 28.0

	var generator := AudioStreamGenerator.new()
	generator.mix_rate = float(TARGET_SAMPLE_RATE)
	generator.buffer_length = 0.25
	voice_player_3d.stream = generator
	voice_player_3d.play()
	_playback = voice_player_3d.get_stream_playback() as AudioStreamGeneratorPlayback


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_receive_voice_packet(pcm_bytes: PackedByteArray, _sample_rate: int) -> void:
	if is_multiplayer_authority() or _playback == null or player == null:
		return
	if multiplayer.get_remote_sender_id() != player.get_multiplayer_authority():
		return
	if pcm_bytes.size() < 2:
		return
	if voice_player_3d != null and not voice_player_3d.playing:
		voice_player_3d.play()
		_playback = voice_player_3d.get_stream_playback() as AudioStreamGeneratorPlayback
		if _playback == null:
			return

	var sample_count: int = pcm_bytes.size() / 2
	var frames := PackedVector2Array()
	frames.resize(sample_count)
	for i: int in range(sample_count):
		var sample_val: float = float(pcm_bytes.decode_s16(i * 2)) / 32768.0
		frames[i] = Vector2(sample_val, sample_val)
	_playback.push_buffer(frames)


func _downsample_to_mono(stereo: PackedVector2Array, step: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var idx: float = 0.0
	var max_idx: float = float(stereo.size())
	while idx < max_idx and out.size() < MAX_PACKET_FRAMES:
		var sample_frame: Vector2 = stereo[int(idx)]
		out.append((sample_frame.x + sample_frame.y) * 0.5)
		idx += step
	return out


func _compute_rms(samples: PackedFloat32Array) -> float:
	if samples.is_empty():
		return 0.0
	var sum_sq: float = 0.0
	for s: float in samples:
		sum_sq += s * s
	return sqrt(sum_sq / float(samples.size()))


func _encode_s16_pcm(samples: PackedFloat32Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		var clamped: int = int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		bytes.encode_s16(i * 2, clamped)
	return bytes
