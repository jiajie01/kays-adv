extends Control

## Top-level screen router. Owns the session and wires EventBus signals.

signal navigate(screen_id: StringName)

const SCREEN_PATHS: Dictionary = {
	&"town": "res://scenes/town/TownHub.tscn",
	&"dungeon": "res://scenes/dungeon/DungeonMap.tscn",
	&"camp": "res://scenes/dungeon/CampView.tscn",
	&"battle": "res://scenes/battle/BattleScene.tscn",
	&"cycle": "res://scenes/cycle/CycleSummary.tscn",
	&"job": "res://scenes/town/JobTalentView.tscn",
}

var session: GameSession
var screens: Dictionary = {}
var current_screen_id: StringName = &""


func _ready() -> void:
	session = GameSession.new()
	GameState.reset_cycle_state(1)
	TideResonanceSystem.ensure_meta(GameState.get_cycle_state())
	session.apply_job_talents(GameState.get_cycle_state(), false)
	QuestManager.register_quest_templates(session.quest_templates)

	if not EventBus.days_advanced.is_connected(Callable(self, "_on_days_advanced")):
		EventBus.days_advanced.connect(Callable(self, "_on_days_advanced"))
	if not EventBus.battle_ended.is_connected(Callable(self, "_on_battle_ended")):
		EventBus.battle_ended.connect(Callable(self, "_on_battle_ended"))

	_build_screens()
	_build_mute_button()
	show_screen(&"town")


## V4-05: always-on audio toggle anchored at the top-right corner.
func _build_mute_button() -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am == null:
		return
	var btn := Button.new()
	btn.name = "MuteButton"
	btn.anchor_left = 1.0
	btn.anchor_top = 0.0
	btn.anchor_right = 1.0
	btn.anchor_bottom = 0.0
	btn.offset_left = -112.0
	btn.offset_top = 50.0
	btn.offset_right = -12.0
	btn.offset_bottom = 78.0
	btn.tooltip_text = "切换音效与背景音乐（设置保存在本机）"
	btn.pressed.connect(Callable(self, "_on_mute_toggled"))
	add_child(btn)
	_refresh_mute_button(btn, bool(am.call("is_muted")))


func _on_mute_toggled() -> void:
	var am := get_node_or_null("/root/AudioManager")
	var btn := get_node_or_null("MuteButton") as Button
	if am == null or btn == null:
		return
	_refresh_mute_button(btn, bool(am.call("toggle_mute")))


func _refresh_mute_button(btn: Button, muted: bool) -> void:
	btn.text = "音效: 关" if muted else "音效: 开"


func _build_screens() -> void:
	for id in SCREEN_PATHS:
		var packed: PackedScene = load(SCREEN_PATHS[id])
		if packed == null:
			push_error("Failed to load screen: %s" % str(SCREEN_PATHS[id]))
			continue
		var inst: Control = packed.instantiate()
		inst.set("session", session)
		if inst.has_signal("navigate"):
			inst.connect("navigate", Callable(self, "_on_navigate"))
		if inst.has_signal("save_requested"):
			inst.connect("save_requested", Callable(self, "save_progress"))
		if inst.has_signal("load_requested"):
			inst.connect("load_requested", Callable(self, "load_progress"))
		add_child(inst)
		inst.visible = false
		screens[id] = inst


func show_screen(id: StringName) -> void:
	if not screens.has(id):
		return
	# V4-05: UI click + screen-specific BGM (boss theme for pending boss battles).
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_sfx", &"ui_click")
		var is_boss := id == &"battle" and session != null and session.pending_boss_id != &""
		var bgm := StringName(str(am.call("bgm_for_screen", id, is_boss)))
		if bgm != &"":
			am.call("play_bgm", bgm)
	for key in screens:
		screens[key].visible = (key == id)
	current_screen_id = id
	var active: Control = screens[id]
	if id == &"battle" and active.has_method("reset_battle"):
		# Start a fresh board only for a new/ended encounter; if a battle is still
		# in progress and the player merely switched screens, keep its state intact.
		if not session.battle_session_active or bool(active.get("finished")):
			active.call("reset_battle")
			session.battle_session_active = true
		elif active.has_method("refresh"):
			active.call("refresh")
	elif active.has_method("refresh"):
		active.call("refresh")


func save_progress() -> bool:
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or not sm.has_method("save_session_game"):
		return false
	var result: Dictionary = sm.call("save_session_game", session)
	var ok := bool(result.get("ok", false))
	if ok:
		session.log_event("进度已保存（第 %d 天，金币 %d）。" % [
			int(GameState.get_cycle_state().current_day), int(GameState.get_cycle_state().gold)
		])
	else:
		session.log_event("保存失败：%s" % str(result.get("reason", &"unknown")))
	_refresh_visible_screen()
	return ok


func load_progress() -> bool:
	var sm := get_node_or_null("/root/SaveManager")
	if sm == null or not sm.has_method("load_session_game"):
		return false
	if not sm.has_method("has_save") or not bool(sm.call("has_save")):
		session.log_event("没有可读取的存档。")
		_refresh_visible_screen()
		return false
	var result: Dictionary = sm.call("load_session_game", session)
	if not bool(result.get("ok", false)):
		session.log_event("读档失败（已隔离异常存档）：%s" % str(result.get("reason", &"unknown")))
		_refresh_visible_screen()
		return false

	# Restored run resumes from town overview; never re-enter a half-loaded battle.
	session.battle_session_active = false
	TideResonanceSystem.ensure_meta(GameState.get_cycle_state())
	QuestManager.register_quest_templates(session.quest_templates)
	for key in screens:
		if screens[key].has_method("refresh"):
			screens[key].call("refresh")
	if String(result.get("warning", "")) == "invalid_sidecar":
		session.log_event("读档成功，但运行时快照损坏，队伍状态使用当前值。")
	session.log_event("读档成功：第 %d 轮回 / 第 %d 天。" % [
		int(GameState.get_cycle_state().cycle_number), int(GameState.get_cycle_state().current_day)
	])
	show_screen(&"town")
	return true


func _refresh_visible_screen() -> void:
	if screens.has(current_screen_id) and screens[current_screen_id].has_method("refresh"):
		screens[current_screen_id].call("refresh")


func _on_navigate(id: StringName) -> void:
	show_screen(id)


func _on_days_advanced(_days: int) -> void:
	session.log_event("时间推进。")


func _on_battle_ended(result: Dictionary) -> void:
	session.last_battle_result = result
	if bool(result.get("victory", false)):
		session.battles_won += 1
		var completed: Array = QuestManager.report_battle_result(result)
		session.log_event("战斗胜利，获得战利品。")
		for qid in completed:
			session.log_event("委托完成：%s" % QuestManager.get_quest_title(StringName(str(qid))))
	else:
		session.retreats += 1
		session.log_event("战斗失利，小队撤退。")
