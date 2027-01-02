extends Node

## V4-05: lightweight chiptune audio layer (autoload).
##
## Owns music/SFX playback, a persistent mute + volume toggle, and maps EventBus
## combat/battle/cycle signals to short 8-bit style WAV assets in
## `res://assets/audio/`. Gameplay math lives exclusively in scripts/combat/;
## this autoload only reacts to presentation events and never mutates battle state.
##
## Headless safety: when DisplayServer is "headless", no AudioStreamPlayer nodes
## are created and no audio server calls are issued. Logic counters still track
## requested SFX/BGM so the headless gate can verify event routing deterministically.

const SETTINGS_PATH: String = "user://audio_settings.cfg"
const SFX_DIR: String = "res://assets/audio/"
const DEFAULT_SFX_VOLUME: float = 0.8
const DEFAULT_BGM_VOLUME: float = 0.45
const HEAVY_DAMAGE_THRESHOLD: int = 16
const MAX_SFX_PLAYERS: int = 6
const BGM_FADE_IN_SEC: float = 0.25
const BGM_FADE_DROP_DB: float = 24.0
const BGM_DUCK_DEFAULT_COOLDOWN: float = 0.25

const SFX_IDS: Array[StringName] = [
	&"ui_click",
	&"ui_confirm",
	&"hit_light",
	&"hit_heavy",
	&"crit",
	&"interrupt",
	&"s_craft",
	&"downed",
	&"haste",
	&"status",
	&"victory",
	&"defeat",
]

const BGM_IDS: Array[StringName] = [
	&"bgm_town",
	&"bgm_dungeon",
	&"bgm_battle",
	&"bgm_boss",
]

## Static event -> SFX mapping; `damage` is resolved dynamically by amount/crit.
const SFX_BY_EVENT: Dictionary = {
	&"cast_interrupted": &"interrupt",
	&"downed": &"downed",
	&"displaced": &"status",
	&"delay_applied": &"status",
	&"delay_capped": &"status",
	&"haste_progress": &"haste",
	&"haste_speed": &"haste",
	&"stress_break": &"status",
}

const BGM_BY_SCREEN: Dictionary = {
	&"town": &"bgm_town",
	&"job": &"bgm_town",
	&"cycle": &"bgm_town",
	&"dungeon": &"bgm_dungeon",
	&"camp": &"bgm_dungeon",
	&"battle": &"bgm_battle",
}
const BOSS_BGM: StringName = &"bgm_boss"

var _muted: bool = false
var _sfx_volume: float = DEFAULT_SFX_VOLUME
var _bgm_volume: float = DEFAULT_BGM_VOLUME
var _settings_loaded: bool = false

var _current_bgm: StringName = &""
var _last_sfx: StringName = &""
var _triggered: Dictionary = {}
var _actual_plays: int = 0
var _bgm_actual_plays: int = 0
var _sfx_cursor: int = 0

var _streams: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []
var _bgm_player: AudioStreamPlayer = null
var _bgm_fade_tween: Tween = null
var _bgm_duck_tween: Tween = null
var _bgm_duck_count: int = 0
var _bgm_duck_throttled: int = 0
var _bgm_duck_until_msec: int = 0
var _bgm_duck_ready_msec: int = 0
var last_bgm_duck_amount_db: float = 0.0


func _ready() -> void:
	_load_settings()
	_connect_events()


func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _connect_events() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus == null:
		return
	if not bus.combat_event.is_connected(Callable(self, "_on_combat_event")):
		bus.combat_event.connect(Callable(self, "_on_combat_event"))
	if not bus.battle_ended.is_connected(Callable(self, "_on_battle_ended")):
		bus.battle_ended.connect(Callable(self, "_on_battle_ended"))
	if not bus.cycle_started.is_connected(Callable(self, "_on_cycle_started")):
		bus.cycle_started.connect(Callable(self, "_on_cycle_started"))


func _on_combat_event(ev: Dictionary) -> void:
	var sfx := sfx_for_event(ev)
	if sfx != &"":
		play_sfx(sfx)


func _on_battle_ended(result: Dictionary) -> void:
	if bool(result.get("victory", false)):
		play_sfx(&"victory")
	else:
		play_sfx(&"defeat")
	play_bgm(&"bgm_dungeon")


func _on_cycle_started(_cycle_number: int) -> void:
	play_sfx(&"ui_confirm")
	play_bgm(&"bgm_town")


## Pure mapping used by EventBus routing and locked by the headless gate.
func sfx_for_event(ev: Dictionary) -> StringName:
	var ev_type := StringName(str(ev.get("type", "")))
	if ev_type == &"damage":
		if bool(ev.get("crit", false)):
			return &"crit"
		if int(ev.get("amount", 0)) >= HEAVY_DAMAGE_THRESHOLD:
			return &"hit_heavy"
		return &"hit_light"
	var mapped = SFX_BY_EVENT.get(ev_type, &"")
	return StringName(str(mapped))


func bgm_for_screen(screen_id: StringName, is_boss: bool = false) -> StringName:
	if is_boss and screen_id == &"battle":
		return BOSS_BGM
	var mapped = BGM_BY_SCREEN.get(screen_id, &"")
	return StringName(str(mapped))


func is_muted() -> bool:
	return _muted


func sfx_volume() -> float:
	return _sfx_volume


func bgm_volume() -> float:
	return _bgm_volume


func settings_loaded() -> bool:
	return _settings_loaded


func current_bgm() -> StringName:
	return _current_bgm


func last_sfx() -> StringName:
	return _last_sfx


func triggered_count(id: StringName) -> int:
	return int(_triggered.get(id, 0))


func total_triggered() -> int:
	var total := 0
	for key in _triggered:
		total += int(_triggered[key])
	return total


func actual_play_count() -> int:
	return _actual_plays


func bgm_play_count() -> int:
	return _bgm_actual_plays


func active_sfx_player_count() -> int:
	return _sfx_players.size()


func has_bgm_player() -> bool:
	return _bgm_player != null


func set_muted(value: bool) -> void:
	_muted = value
	if _muted:
		_kill_bgm_tweens()
		_bgm_duck_until_msec = 0
		_bgm_duck_ready_msec = 0
		_stop_all_players()
	else:
		_apply_volumes()
		if _current_bgm != &"":
			_play_bgm_internal(_current_bgm)
	_save_settings()


func toggle_mute() -> bool:
	set_muted(not _muted)
	return _muted


func set_sfx_volume(value: float) -> void:
	_sfx_volume = clampf(value, 0.0, 1.0)
	_apply_volumes()
	_save_settings()


func set_bgm_volume(value: float) -> void:
	_bgm_volume = clampf(value, 0.0, 1.0)
	_cancel_duck_tween()
	_apply_volumes()
	_save_settings()


## Returns true when the SFX was accepted (valid id and unmuted).
func play_sfx(id: StringName) -> bool:
	if not SFX_IDS.has(id) or _muted:
		return false
	_last_sfx = id
	_triggered[id] = int(_triggered.get(id, 0)) + 1
	if is_headless():
		return true
	var player := _acquire_sfx_player()
	if player == null:
		return true
	var stream := _load_stream(id, false)
	if stream == null:
		return true
	player.stream = stream
	player.volume_db = _volume_to_db(_sfx_volume)
	player.play()
	_actual_plays += 1
	return true


## Switches BGM; replaying the same track is a no-op.
func play_bgm(id: StringName) -> bool:
	if not BGM_IDS.has(id):
		return false
	if _current_bgm == id:
		return true
	_current_bgm = id
	if _muted or is_headless():
		return true
	_play_bgm_internal(id)
	return true


func reset_runtime_state() -> void:
	_current_bgm = &""
	_last_sfx = &""
	_triggered.clear()
	_actual_plays = 0
	_bgm_actual_plays = 0
	_kill_bgm_tweens()
	_bgm_duck_until_msec = 0
	_bgm_duck_ready_msec = 0
	_bgm_duck_count = 0
	_bgm_duck_throttled = 0
	last_bgm_duck_amount_db = 0.0
	if _bgm_player != null and is_instance_valid(_bgm_player) and not _muted:
		_bgm_player.volume_db = _bgm_target_db()


## BGM ducking with cooldown throttle: always presses down from the target volume
## derived from _bgm_volume (never from an already-lowered player volume), so
## rapid crits / interrupts cannot stack restore tweens or cause downward drift.
func duck_bgm(duration: float = 0.35, amount_db: float = 10.0, cooldown: float = 0.25) -> bool:
	var now := Time.get_ticks_msec()
	if now < _bgm_duck_ready_msec:
		_bgm_duck_throttled += 1
		return false
	var dur := clampf(duration, 0.05, 2.0)
	var amt := clampf(absf(amount_db), 0.0, 30.0)
	_bgm_duck_ready_msec = now + maxi(0, int(round(maxf(0.0, cooldown) * 1000.0)))
	_bgm_duck_until_msec = now + int(round(dur * 1000.0))
	_bgm_duck_count += 1
	last_bgm_duck_amount_db = amt
	if _muted or is_headless():
		return true
	if _bgm_player == null or not is_instance_valid(_bgm_player):
		return true
	_cancel_duck_tween()
	if _bgm_fade_tween != null and _bgm_fade_tween.is_valid():
		_bgm_fade_tween.kill()
	_bgm_fade_tween = null
	var base_db := _bgm_target_db()
	_bgm_player.volume_db = maxf(-80.0, base_db - amt)
	var hold := minf(0.05, dur * 0.25)
	_bgm_duck_tween = create_tween()
	_bgm_duck_tween.tween_interval(hold)
	_bgm_duck_tween.tween_property(_bgm_player, "volume_db", base_db, maxf(0.05, dur - hold)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	return true


func stop_bgm_duck() -> void:
	_cancel_duck_tween()
	_bgm_duck_until_msec = 0
	_bgm_duck_ready_msec = 0
	if _bgm_player != null and is_instance_valid(_bgm_player) and not _muted:
		_bgm_player.volume_db = _bgm_target_db()


func is_bgm_ducking() -> bool:
	return not _muted and Time.get_ticks_msec() < _bgm_duck_until_msec


func bgm_target_db() -> float:
	return _bgm_target_db()


func bgm_duck_count() -> int:
	return _bgm_duck_count


func bgm_duck_throttled_count() -> int:
	return _bgm_duck_throttled


func _bgm_target_db() -> float:
	return _volume_to_db(_bgm_volume)


func _cancel_duck_tween() -> void:
	if _bgm_duck_tween != null and _bgm_duck_tween.is_valid():
		_bgm_duck_tween.kill()
	_bgm_duck_tween = null
	if _bgm_duck_count > 0:
		_bgm_duck_until_msec = 0


func _kill_bgm_tweens() -> void:
	_cancel_duck_tween()
	if _bgm_fade_tween != null and _bgm_fade_tween.is_valid():
		_bgm_fade_tween.kill()
	_bgm_fade_tween = null


func _play_bgm_internal(id: StringName) -> void:
	if is_headless():
		return
	_kill_bgm_tweens()
	_bgm_duck_until_msec = 0
	_bgm_duck_ready_msec = 0
	if _bgm_player == null:
		_bgm_player = AudioStreamPlayer.new()
		_bgm_player.name = "BgmPlayer"
		add_child(_bgm_player)
	var stream := _load_stream(id, true)
	if stream == null:
		return
	var target_db := _bgm_target_db()
	var start_db := maxf(-80.0, target_db - BGM_FADE_DROP_DB) if not _muted else target_db
	_bgm_player.stop()
	_bgm_player.stream = stream
	_bgm_player.volume_db = start_db
	_bgm_player.play()
	_bgm_actual_plays += 1
	if is_inside_tree() and not _muted and BGM_FADE_IN_SEC > 0.0:
		_bgm_fade_tween = create_tween()
		_bgm_fade_tween.tween_property(_bgm_player, "volume_db", target_db, BGM_FADE_IN_SEC).set_trans(Tween.TRANS_LINEAR)


func _acquire_sfx_player() -> AudioStreamPlayer:
	if _sfx_players.is_empty():
		for i in range(MAX_SFX_PLAYERS):
			var p := AudioStreamPlayer.new()
			p.name = "SfxPlayer_%d" % i
			add_child(p)
			_sfx_players.append(p)
	for i in range(_sfx_players.size()):
		var idx := (_sfx_cursor + i) % _sfx_players.size()
		if not _sfx_players[idx].playing:
			_sfx_cursor = (idx + 1) % _sfx_players.size()
			return _sfx_players[idx]
	var fallback := _sfx_players[_sfx_cursor % _sfx_players.size()]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	return fallback


func _load_stream(id: StringName, loop: bool) -> AudioStream:
	var key := "%s|%d" % [str(id), 1 if loop else 0]
	if _streams.has(key):
		return _streams[key]
	var file_id := String(id)
	if not file_id.begins_with("sfx_") and not file_id.begins_with("bgm_"):
		file_id = "sfx_" + file_id
	# V4-51: tracks may ship as MP3 (streamed BGM) or as the original short WAV
	# loops; resolve whichever asset is present for this id.
	var res = null
	for ext: String in [".wav", ".mp3"]:
		var path: String = SFX_DIR + file_id + ext
		if ResourceLoader.exists(path):
			res = load(path)
			if res != null:
				break
	var stream := res as AudioStream
	if stream == null:
		return null
	if loop:
		var copy = stream.duplicate()
		var wav := copy as AudioStreamWAV
		if wav != null:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			# V4-09: loop_end defaults to 0 (an empty loop) so the stream ended after
			# one mix block in practice; pin the full length as the loop boundary.
			wav.loop_begin = 0
			wav.loop_end = int(round(wav.get_length() * float(wav.mix_rate)))
		var mp3 := copy as AudioStreamMP3
		if mp3 != null:
			mp3.loop = true
		stream = copy as AudioStream
	_streams[key] = stream
	return stream


func _apply_volumes() -> void:
	for p in _sfx_players:
		p.volume_db = _volume_to_db(_sfx_volume)
	if _bgm_player != null:
		_bgm_player.volume_db = _bgm_target_db()


func _stop_all_players() -> void:
	for p in _sfx_players:
		p.stop()
	if _bgm_player != null:
		_bgm_player.stop()


func _volume_to_db(value: float) -> float:
	if value <= 0.001:
		return -80.0
	return 20.0 * log(value) / log(10.0)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	_muted = bool(cfg.get_value("audio", "muted", false))
	_sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", DEFAULT_SFX_VOLUME)), 0.0, 1.0)
	_bgm_volume = clampf(float(cfg.get_value("audio", "bgm_volume", DEFAULT_BGM_VOLUME)), 0.0, 1.0)
	_settings_loaded = true


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "muted", _muted)
	cfg.set_value("audio", "sfx_volume", _sfx_volume)
	cfg.set_value("audio", "bgm_volume", _bgm_volume)
	cfg.save(SETTINGS_PATH)
