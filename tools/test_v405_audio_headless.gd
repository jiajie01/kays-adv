extends SceneTree

## V4-05 self-test: chiptune SFX/BGM assets and AudioManager autoload.
## Locks the headless-safe audio contract: 12 SFX + 4 looping BGM WAV files,
## EventBus combat/battle/cycle -> SFX routing, boss/dungeon/town BGM selection,
## persistent mute + volume settings, and the in-game mute toggle button.

const SFX_DIR: String = "res://assets/audio/"
const SETTINGS_PATH: String = "user://audio_settings.cfg"
const SFX_FILES: Array[String] = [
	"sfx_ui_click.wav", "sfx_ui_confirm.wav", "sfx_hit_light.wav",
	"sfx_hit_heavy.wav", "sfx_crit.wav", "sfx_interrupt.wav",
	"sfx_s_craft.wav", "sfx_downed.wav", "sfx_haste.wav",
	"sfx_status.wav", "sfx_victory.wav", "sfx_defeat.wav",
]
const BGM_FILES: Array[String] = [
	"bgm_town.mp3", "bgm_dungeon.wav", "bgm_battle.wav", "bgm_boss.wav",
]

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _assert_true(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _assert_false(cond: bool, label: String) -> void:
	if not cond:
		_passed += 1
	else:
		_failures.append(label)


func _assert_almost(actual: float, expected: float, label: String) -> void:
	if absf(actual - expected) <= 0.0001:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _run_tests() -> void:
	_test_assets()
	_test_mapping_and_headless_safety()
	_test_event_routing()
	_test_mute_and_settings()
	await _test_live_ui()
	await _test_dungeon_mute_button_exposed()
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		print("  FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func _wav_header_ok(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	if f.get_buffer(4).get_string_from_ascii() != "RIFF":
		f.close()
		return false
	f.seek(8)
	if f.get_buffer(4).get_string_from_ascii() != "WAVE":
		f.close()
		return false
	# Locate the fmt chunk and verify PCM mono 16-bit 22050 Hz.
	var fmt_ok := false
	while not f.eof_reached():
		var chunk_id := f.get_buffer(4).get_string_from_ascii()
		var chunk_size := f.get_32()
		if chunk_id == "fmt ":
			var fmt := f.get_buffer(chunk_size)
			if fmt.size() >= 16:
				var audio_format := int(fmt[0]) | (int(fmt[1]) << 8)
				var channels := int(fmt[2]) | (int(fmt[3]) << 8)
				var rate := int(fmt[4]) | (int(fmt[5]) << 8) | (int(fmt[6]) << 16) | (int(fmt[7]) << 24)
				var bits := int(fmt[14]) | (int(fmt[15]) << 8)
				fmt_ok = (audio_format == 1 and channels == 1 and rate == 22050 and bits == 16)
			break
		f.seek(f.get_position() + chunk_size + (chunk_size % 2))
	f.close()
	return fmt_ok


func _test_assets() -> void:
	for name in SFX_FILES:
		var path := SFX_DIR + name
		_assert_true(FileAccess.file_exists(path), "V4-05 sfx asset exists: %s" % name)
		_assert_true(_wav_header_ok(path), "V4-05 sfx PCM 16-bit mono 22050Hz: %s" % name)
		var stream := load(path) as AudioStreamWAV
		_assert_true(stream != null, "V4-05 sfx imports as AudioStreamWAV: %s" % name)
		if stream != null:
			_assert_true(stream.get_length() > 0.03 and stream.get_length() < 1.2,
				"V4-05 sfx duration in 0.03..1.2s: %s" % name)
	for name in BGM_FILES:
		var path := SFX_DIR + name
		_assert_true(FileAccess.file_exists(path), "V4-05 bgm asset exists: %s" % name)
		if name.ends_with(".mp3"):
			# V4-51: the town theme ships as a real MP3 track, not the old 8s WAV.
			var mp3_stream := load(path) as AudioStreamMP3
			_assert_true(mp3_stream != null, "V4-05 bgm imports as AudioStreamMP3: %s" % name)
			if mp3_stream != null:
				_assert_true(mp3_stream.get_length() > 30.0, "V4-05 bgm is a full-length track: %s" % name)
			continue
		_assert_true(_wav_header_ok(path), "V4-05 bgm PCM 16-bit mono 22050Hz: %s" % name)
		var stream := load(path) as AudioStreamWAV
		_assert_true(stream != null, "V4-05 bgm imports as AudioStreamWAV: %s" % name)
		if stream != null:
			_assert_almost(stream.get_length(), 8.0, "V4-05 bgm 8s seamless loop: %s" % name)
	var cfg := ConfigFile.new()
	cfg.load(SFX_DIR + "bgm_boss.wav.import")
	_assert_eq(str(cfg.get_value("remap", "type", "")), "AudioStreamWAV",
		"V4-05 WAV import remap type is AudioStreamWAV")
	_assert_eq(str(cfg.get_value("remap", "importer", "")), "wav",
		"V4-05 WAV import uses wav importer")
	var am := root.get_node_or_null("AudioManager")
	if am != null:
		for id in am.get("SFX_IDS"):
			var stream = am.call("_load_stream", id, false)
			_assert_true(stream != null and str(stream.resource_path).ends_with("sfx_" + str(id) + ".wav"),
				"V4-05 AudioManager resolves sfx_%s.wav" % str(id))
		for id in am.get("BGM_IDS"):
			var stream = am.call("_load_stream", id, true)
			if str(id) == "bgm_town":
				_assert_true(stream != null and stream is AudioStreamMP3,
					"V4-05 AudioManager resolves bgm_town.mp3")
				if stream != null and stream is AudioStreamMP3:
					_assert_true((stream as AudioStreamMP3).loop, "V4-05 BGM bgm_town loops")
				continue
			_assert_true(stream != null and absf(stream.get_length() - 8.0) < 0.01,
				"V4-05 AudioManager resolves 8s %s.wav" % str(id))
			if stream != null:
				_assert_eq((stream as AudioStreamWAV).loop_mode, AudioStreamWAV.LOOP_FORWARD,
					"V4-05 BGM %s loops forward" % str(id))


func _test_mapping_and_headless_safety() -> void:
	var am := root.get_node_or_null("AudioManager")
	_assert_true(am != null, "V4-05 AudioManager autoload is registered")
	if am == null:
		return
	_assert_true(am is Node, "V4-05 AudioManager extends Node")
	_assert_true(bool(am.call("is_headless")), "V4-05 headless detection is true in gate")
	_assert_eq(int(am.call("active_sfx_player_count")), 0,
		"V4-05 headless creates no AudioStreamPlayer nodes")
	_assert_false(bool(am.call("has_bgm_player")), "V4-05 headless creates no BGM player")
	_assert_eq(int(am.call("actual_play_count")), 0, "V4-05 headless never calls AudioStreamPlayer.play")
	_assert_eq(int(am.call("bgm_play_count")), 0, "V4-05 headless never calls BGM player.play")
	_assert_eq((am.get("SFX_IDS") as Array).size(), 12, "V4-05 12 named SFX ids")
	_assert_eq((am.get("BGM_IDS") as Array).size(), 4, "V4-05 4 named BGM ids")
	_assert_true((am.get("SFX_IDS") as Array).has(&"s_craft"), "V4-05 S-Craft insertion cue exists")
	_assert_true((am.get("SFX_IDS") as Array).has(&"interrupt"), "V4-05 INTERRUPT cue exists")

	var cases: Array = [
		[{"type": &"damage", "amount": 5}, &"hit_light"],
		[{"type": &"damage", "amount": 15}, &"hit_light"],
		[{"type": &"damage", "amount": 16}, &"hit_heavy"],
		[{"type": &"damage", "amount": 24, "crit": true}, &"crit"],
		[{"type": &"damage", "amount": 3, "crit": true}, &"crit"],
		[{"type": &"cast_interrupted"}, &"interrupt"],
		[{"type": &"downed"}, &"downed"],
		[{"type": &"displaced"}, &"status"],
		[{"type": &"delay_applied"}, &"status"],
		[{"type": &"delay_capped"}, &"status"],
		[{"type": &"haste_progress"}, &"haste"],
		[{"type": &"haste_speed"}, &"haste"],
		[{"type": &"stress_break"}, &"status"],
		[{"type": &"cp_changed"}, &""],
		[{}, &""],
		[{"type": &"unknown_event"}, &""],
	]
	for pair in cases:
		var ev: Dictionary = pair[0]
		var expected: StringName = pair[1]
		_assert_eq(StringName(str(am.call("sfx_for_event", ev))), expected,
			"V4-05 event %s -> sfx %s" % [str(ev.get("type", "")), str(expected)])
	_assert_eq(int(am.get("HEAVY_DAMAGE_THRESHOLD")), 16, "V4-05 heavy hit threshold is 16")

	for screen_case in [
		[&"town", false, &"bgm_town"],
		[&"job", false, &"bgm_town"],
		[&"cycle", false, &"bgm_town"],
		[&"dungeon", false, &"bgm_dungeon"],
		[&"camp", false, &"bgm_dungeon"],
		[&"battle", false, &"bgm_battle"],
		[&"battle", true, &"bgm_boss"],
		[&"town", true, &"bgm_town"],
		[&"unknown", false, &""],
	]:
		var sid: StringName = screen_case[0]
		var boss: bool = screen_case[1]
		var expected: StringName = screen_case[2]
		_assert_eq(StringName(str(am.call("bgm_for_screen", sid, boss))), expected,
			"V4-05 screen %s boss=%s -> bgm %s" % [str(sid), str(boss), str(expected)])


func _test_event_routing() -> void:
	var am := root.get_node_or_null("AudioManager")
	var bus := root.get_node_or_null("EventBus")
	if am == null or bus == null:
		_assert_true(false, "V4-05 AudioManager and EventBus available for routing")
		return
	var was_muted := bool(am.call("is_muted"))
	am.call("set_muted", false)
	am.call("reset_runtime_state")

	bus.combat_event.emit({"type": &"damage", "amount": 8, "unit_id": &"enemy_1"})
	bus.combat_event.emit({"type": &"damage", "amount": 20, "unit_id": &"enemy_2"})
	bus.combat_event.emit({"type": &"damage", "amount": 12, "crit": true, "unit_id": &"enemy_1"})
	bus.combat_event.emit({"type": &"cast_interrupted", "target_id": &"hero_1"})
	bus.combat_event.emit({"type": &"downed", "unit_id": &"enemy_3"})
	bus.combat_event.emit({"type": &"stress_break", "unit_id": &"hero_2"})
	bus.combat_event.emit({"type": &"haste_speed", "unit_id": &"hero_1"})
	_assert_eq(int(am.call("triggered_count", &"hit_light")), 1, "V4-05 light damage triggers hit_light")
	_assert_eq(int(am.call("triggered_count", &"hit_heavy")), 1, "V4-05 heavy damage triggers hit_heavy")
	_assert_eq(int(am.call("triggered_count", &"crit")), 1, "V4-05 crit damage triggers crit")
	_assert_eq(int(am.call("triggered_count", &"interrupt")), 1, "V4-05 cast_interrupted triggers interrupt")
	_assert_eq(int(am.call("triggered_count", &"downed")), 1, "V4-05 downed triggers downed")
	_assert_eq(int(am.call("triggered_count", &"status")), 1, "V4-05 stress_break triggers status")
	_assert_eq(int(am.call("triggered_count", &"haste")), 1, "V4-05 haste_speed triggers haste")
	_assert_eq(int(am.call("total_triggered")), 7, "V4-05 exactly 7 SFX triggered by combat events")
	_assert_eq(StringName(str(am.call("last_sfx"))), &"haste", "V4-05 last_sfx tracks the latest cue")

	_assert_true(bool(am.call("play_sfx", &"s_craft")), "V4-05 S-Craft cue accepted")
	_assert_eq(int(am.call("triggered_count", &"s_craft")), 1, "V4-05 S-Craft cue counted")
	_assert_false(bool(am.call("play_sfx", &"no_such_sfx")), "V4-05 unknown SFX id rejected")
	_assert_false(bool(am.call("play_bgm", &"no_such_bgm")), "V4-05 unknown BGM id rejected")

	bus.battle_ended.emit({"victory": true})
	_assert_eq(int(am.call("triggered_count", &"victory")), 1, "V4-05 battle victory plays victory SFX")
	_assert_eq(StringName(str(am.call("current_bgm"))), &"bgm_dungeon",
		"V4-05 battle end returns to dungeon BGM")
	bus.battle_ended.emit({"victory": false, "retreated": true})
	_assert_eq(int(am.call("triggered_count", &"defeat")), 1, "V4-05 defeat/retreat plays defeat SFX")
	bus.cycle_started.emit(2)
	_assert_eq(int(am.call("triggered_count", &"ui_confirm")), 1, "V4-05 new cycle plays confirm SFX")
	_assert_eq(StringName(str(am.call("current_bgm"))), &"bgm_town", "V4-05 new cycle plays town BGM")
	_assert_true(bool(am.call("play_bgm", &"bgm_town")), "V4-05 same BGM replay is a safe no-op")
	_assert_eq(int(am.call("bgm_play_count")), 0, "V4-05 same BGM never re-triggers playback")
	am.call("set_muted", was_muted)


func _test_mute_and_settings() -> void:
	var am := root.get_node_or_null("AudioManager")
	var bus := root.get_node_or_null("EventBus")
	if am == null or bus == null:
		_assert_true(false, "V4-05 AudioManager available for settings")
		return
	var orig_muted := bool(am.call("is_muted"))
	var orig_sfx := float(am.call("sfx_volume"))
	var orig_bgm := float(am.call("bgm_volume"))
	var had_settings := FileAccess.file_exists(SETTINGS_PATH)

	am.call("set_muted", false)
	am.call("set_sfx_volume", 0.8)
	am.call("set_bgm_volume", 0.45)
	_assert_false(bool(am.call("is_muted")), "V4-05 unmuted state set")
	_assert_almost(float(am.call("sfx_volume")), 0.8, "V4-05 default sfx volume 0.8")
	_assert_almost(float(am.call("bgm_volume")), 0.45, "V4-05 default bgm volume 0.45")
	am.call("reset_runtime_state")

	_assert_true(bool(am.call("toggle_mute")), "V4-05 toggle_mute turns mute on")
	_assert_true(bool(am.call("is_muted")), "V4-05 is_muted reflects toggle")
	_assert_false(bool(am.call("play_sfx", &"ui_click")), "V4-05 muted play_sfx rejected")
	bus.combat_event.emit({"type": &"damage", "amount": 10})
	_assert_eq(int(am.call("total_triggered")), 0, "V4-05 muted combat events do not trigger SFX")
	_assert_eq(StringName(str(am.call("last_sfx"))), &"", "V4-05 muted events do not update last_sfx")
	_assert_true(FileAccess.file_exists(SETTINGS_PATH), "V4-05 mute setting persisted to user://")

	var cfg := ConfigFile.new()
	_assert_eq(cfg.load(SETTINGS_PATH), OK, "V4-05 settings ConfigFile readable")
	_assert_true(bool(cfg.get_value("audio", "muted", false)), "V4-05 persisted muted=true")

	_assert_false(bool(am.call("toggle_mute")), "V4-05 toggle_mute turns mute off")
	_assert_true(bool(am.call("play_sfx", &"ui_click")), "V4-05 unmuted play_sfx accepted")
	_assert_eq(int(am.call("triggered_count", &"ui_click")), 1, "V4-05 unmuted SFX counted")

	am.call("set_sfx_volume", -0.5)
	am.call("set_bgm_volume", 2.0)
	_assert_almost(float(am.call("sfx_volume")), 0.0, "V4-05 sfx volume clamped to 0")
	_assert_almost(float(am.call("bgm_volume")), 1.0, "V4-05 bgm volume clamped to 1")
	am.call("set_sfx_volume", 0.35)
	am.call("set_bgm_volume", 0.6)
	_assert_eq(cfg.load(SETTINGS_PATH), OK, "V4-05 volume settings readable")
	_assert_almost(float(cfg.get_value("audio", "sfx_volume", 0.0)), 0.35,
		"V4-05 sfx volume persisted")
	_assert_almost(float(cfg.get_value("audio", "bgm_volume", 0.0)), 0.6,
		"V4-05 bgm volume persisted")

	# Restore prior user settings; delete the file if it did not exist before.
	am.call("set_muted", orig_muted)
	am.call("set_sfx_volume", orig_sfx)
	am.call("set_bgm_volume", orig_bgm)
	if not had_settings:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	_assert_eq(bool(am.call("is_muted")), orig_muted, "V4-05 original mute restored")
	_assert_almost(float(am.call("sfx_volume")), orig_sfx, "V4-05 original sfx volume restored")


func _test_live_ui() -> void:
	var am := root.get_node_or_null("AudioManager")
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var btn := main.get_node_or_null("MuteButton") as Button
	_assert_true(btn != null, "V4-05 Main renders MuteButton")
	if btn != null:
		var rect := btn.get_global_rect()
		_assert_true(rect.end.x <= 1280.5 and rect.end.y <= 720.5,
			"V4-05 MuteButton stays inside 1280x720 viewport")
		_assert_true(rect.position.x >= 0.0 and rect.position.y >= 0.0,
			"V4-05 MuteButton anchored inside viewport")
		var muted0 := bool(am.call("is_muted"))
		_assert_eq(btn.text, "音效: 关" if muted0 else "音效: 开",
			"V4-05 MuteButton text matches initial AudioManager state")
		btn.pressed.emit()
		_assert_eq(bool(am.call("is_muted")), not muted0, "V4-05 MuteButton toggles AudioManager")
		_assert_eq(btn.text, "音效: 开" if muted0 else "音效: 关",
			"V4-05 MuteButton text updates after toggle")
		btn.pressed.emit()
		_assert_eq(bool(am.call("is_muted")), muted0, "V4-05 MuteButton second press restores state")

	am.call("set_muted", false)
	am.call("reset_runtime_state")
	main.call("show_screen", &"town")
	_assert_eq(StringName(str(am.call("current_bgm"))), &"bgm_town",
		"V4-05 live town screen selects bgm_town")
	_assert_true(int(am.call("triggered_count", &"ui_click")) >= 1,
		"V4-05 live screen switch plays ui_click")
	main.call("show_screen", &"dungeon")
	_assert_eq(StringName(str(am.call("current_bgm"))), &"bgm_dungeon",
		"V4-05 live dungeon screen selects bgm_dungeon")
	main.call("show_screen", &"camp")
	_assert_eq(StringName(str(am.call("current_bgm"))), &"bgm_dungeon",
		"V4-05 live camp screen selects bgm_dungeon")
	main.call("show_screen", &"job")
	_assert_eq(StringName(str(am.call("current_bgm"))), &"bgm_town",
		"V4-05 live job screen selects bgm_town")
	var session: GameSession = main.get("session")
	session.pending_boss_id = &"boss_abyss_warden"
	main.call("show_screen", &"battle")
	_assert_eq(StringName(str(am.call("current_bgm"))), &"bgm_boss",
		"V4-05 live pending boss battle selects bgm_boss")
	session.pending_boss_id = &""
	var battle: Control = main.get("screens")[&"battle"]
	battle.call("_on_skill_selected", 0)
	_assert_eq(int(am.call("triggered_count", &"ui_click")), 6,
		"V4-05 battle skill selection plays ui_click")

	main.queue_free()
	await process_frame


## The dungeon top bar (1248x68 at z=2, opaque) covers the global mute toggle, so
## the button sits inside the bar and its rect stays clear of the party strip.
## This probe drives real mouse input at the button centre and at the legacy
## hot spot.
func _test_dungeon_mute_button_exposed() -> void:
	var am := root.get_node_or_null("AudioManager")
	_assert_true(am != null, "AudioManager autoload reachable for the mute probe")
	if am == null:
		return
	var muted_before := bool(am.call("is_muted"))
	am.call("set_muted", false)
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.call("show_screen", &"dungeon")
	await process_frame
	await process_frame
	await process_frame
	var btn := main.get_node_or_null("MuteButton") as Button
	var topbar := main.find_child("DungeonTopBar", true, false) as Control
	var dungeon: Control = main.get("screens")[&"dungeon"] as Control
	var strip: Control = null
	var status_label: Control = null
	if dungeon != null:
		strip = dungeon.get("_party_strip") as Control
		status_label = dungeon.get("_status_label") as Control
	_assert_true(btn != null and topbar != null and strip != null and status_label != null,
		"dungeon screen exposes MuteButton, top bar, party strip and status read-out")
	am.call("set_muted", false)
	if btn != null and topbar != null and strip != null and status_label != null:
		var btn_rect := btn.get_global_rect()
		var top_rect := topbar.get_global_rect()
		_assert_true(btn.is_visible_in_tree(), "MuteButton stays visible on the dungeon screen")
		_assert_true(btn_rect.size.x >= 30.0, "V4-54 dungeon mute control shrinks to a compact 30px+ chip")
		_assert_eq(btn.text, "♪ 开", "V4-54 dungeon mute chip uses the compact 音符 caption")
		_assert_true(top_rect.encloses(btn_rect), "MuteButton sits inside the dungeon top bar frame")
		_assert_false(btn_rect.intersects(strip.get_global_rect()),
			"MuteButton never overlaps the party strip")
		_assert_false(btn_rect.intersects(status_label.get_global_rect()),
			"MuteButton never overlaps the status read-out")
		_assert_eq(btn.z_index, 3, "MuteButton draws above the MAP_Z_UI dungeon top bar")

		# The status read-out clips at the bar edge even when the live session
		# title is far longer than the bar.
		status_label.text = "悬赏 超长委托标题用于测试 · 第30天 · 当前 深渊回廊极长地点名称占位测试"
		await process_frame
		await process_frame
		_assert_false(btn.get_global_rect().intersects(status_label.get_global_rect()),
			"an overlong status read-out still stops before the mute button")
		main.call("show_screen", &"dungeon")
		await process_frame
		await process_frame

		# Engine hover pick proves the button is the top-most control under the
		# pointer.
		btn_rect = btn.get_global_rect()
		var center := btn_rect.get_center()
		var motion := InputEventMouseMotion.new()
		motion.position = center
		motion.global_position = center
		# Headless windows report a 64x64 OS rect against a 1280x720 viewport, so a
		# global event gets rescaled away; feeding viewport-local coords is the
		# route that actually reaches the GUI pick.
		root.push_input(motion, true)
		await process_frame
		await process_frame
		var hovered := root.gui_get_hovered_control()
		if hovered == null:
			hovered = btn.get_viewport().gui_get_hovered_control()
		_assert_eq(hovered, btn, "the mute button centre is the top-most hovered control")

		# Real press/release at the centre toggles the AudioManager twice.
		am.call("set_muted", false)
		await _click_at_point(center)
		_assert_true(bool(am.call("is_muted")), "a real mouse click mutes the audio")
		_assert_eq(btn.text, "♪ 关", "V4-54 muted state updates the compact dungeon caption")
		await _click_at_point(center)
		_assert_false(bool(am.call("is_muted")), "a second real click unmutes the audio")
		_assert_eq(btn.text, "♪ 开", "V4-54 unmuted state updates the compact dungeon caption")

		# Legacy hot spot: the old invisible rect must not toggle anything any more.
		var old_hot := Vector2(1218.0, 65.5)
		_assert_false(btn.get_global_rect().has_point(old_hot),
			"the legacy mute hot spot sits outside the new dungeon button rect")
		am.call("set_muted", false)
		await _click_at_point(old_hot)
		_assert_false(bool(am.call("is_muted")),
			"a click on the legacy hot spot no longer toggles the audio")

		# Leaving the dungeon restores the legacy corner button and its z order.
		main.call("show_screen", &"town")
		await process_frame
		await process_frame
		_assert_false(btn.visible, "town keeps the global mute button hidden")
		_assert_true(absf(btn.get_global_rect().position.y - 50.0) < 0.5,
			"town restores the legacy mute offset")
		main.call("show_screen", &"camp")
		await process_frame
		await process_frame
		_assert_true(btn.visible, "camp keeps the global mute button visible")
		_assert_true(absf(btn.get_global_rect().position.y - 50.0) < 0.5,
			"non-dungeon screens restore the legacy mute offset")
		_assert_eq(btn.z_index, 0, "non-dungeon screens restore the legacy mute z order")
		_assert_true(btn.get_global_rect().size.x >= 80.0,
			"V4-54 the full-width 音效 caption returns outside the dungeon")
		_assert_eq(btn.text, "音效: 开", "V4-54 non-dungeon screens restore the verbose 音效 caption")

	main.queue_free()
	await process_frame
	am.call("set_muted", muted_before)


func _click_at_point(point: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.position = point
	press.global_position = point
	press.pressed = true
	root.push_input(press, true)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = point
	release.global_position = point
	release.pressed = false
	root.push_input(release, true)
	await process_frame
	await process_frame
