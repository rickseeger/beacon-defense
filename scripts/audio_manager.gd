class_name AudioManager
extends Node

## G29 Beacon Defense — audio manager.
##
## Loads the curated dark-cinematic WAV samples (see audio/ATTRIBUTION.md) into a
## small pool of AudioStreamPlayer nodes and routes one-shot SFX plus a looping
## ambient drone bed. Created only on the interactive path: main.gd skips it in
## headless sim so the balance harness and smoke test never touch the audio
## device (a server build has no audio driver).
##
## Dark-cinematic sound style (locked by Rick): orchestral stings, deep drones,
## choral accents for the void horde, clean impact hits.

const SFX := {
	"tower_shoot": "res://audio/tower_shoot.wav",
	"tower_shoot_artillery": "res://audio/tower_shoot_artillery.wav",
	"hit": "res://audio/hit.wav",
	"build": "res://audio/build.wav",
	"sell": "res://audio/sell.wav",
	"wave_clear": "res://audio/wave_clear.wav",
	"core_damaged": "res://audio/core_damaged.wav",
	"victory": "res://audio/victory.wav",
	"game_over": "res://audio/game_over.wav",
}

const MUSIC_PATH := "res://audio/ambient_bed.wav"

const _POOL_SIZE := 16

var _sfx_players: Array[AudioStreamPlayer] = []
var _music_player: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()


## Players are built in _init (not _ready) so `play()` / `start_music()` work
## the moment the manager is constructed — main.gd calls them immediately after
## add_child(), before a deferred _ready() would have run.
func _init() -> void:
	_rng.randomize()
	for i in range(_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "SFX%d" % i
		p.volume_db = -8.0
		add_child(p)
		_sfx_players.append(p)
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "Music"
	_music_player.volume_db = -20.0
	add_child(_music_player)


## Play a named one-shot. `pitch_jitter` randomizes pitch by +/- that fraction
## (0.0 = none) so rapid repeats (e.g. projectile impacts) don't sound mechanical.
func play(sfx_name: String, pitch_jitter: float = 0.0) -> void:
	if not SFX.has(sfx_name):
		return
	var p := _free_player()
	if p == null:
		return
	p.stream = load(SFX[sfx_name])
	if p.stream == null:
		return
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter) if pitch_jitter > 0.0 else 1.0
	p.play()


func start_music() -> void:
	if _music_player.playing:
		return
	var stream := load(MUSIC_PATH)
	if stream == null:
		return
	if stream is AudioStreamWAV:
		# Loop the ambient drone bed end-to-end (the file is a seamless 60 s loop).
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = 0  # 0 = loop to the end of the stream
	_music_player.stream = stream
	_music_player.play()


func stop_music() -> void:
	_music_player.stop()


func _free_player() -> AudioStreamPlayer:
	for p in _sfx_players:
		if not p.playing:
			return p
	return null
