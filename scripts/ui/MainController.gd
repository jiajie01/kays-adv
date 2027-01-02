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
## V4-06: lightweight narrative banner + one-shot boss pre-battle cue.
var _event_banner: Label
var _event_banner_panel: PanelContainer
var _banner_timer: float = 0.0
var _announced_boss_id: StringName = &""
## V4-15: boss pre-battle cue text retained in label without occupying the top-right panel.
var _last_suppressed_boss_banner: String = ""


func _ready() -> void:
	session = GameSession.new()
	GameState.reset_cycle_state(1)
	TideResonanceSystem.ensure_meta(GameState.get_cycle_state())
	session.apply_job_talents(GameState.get_cycle_state(), false)
	QuestManager.register_quest_templates(session.quest_templates)
	# V4-08: pick the route template matching active quests at session start.
	session.select_route(GameState.get_cycle_state(), true)

	if not EventBus.days_advanced.is_connected(Callable(self, "_on_days_advanced")):
		EventBus.days_advanced.connect(Callable(self, "_on_days_advanced"))
	if not EventBus.battle_ended.is_connected(Callable(self, "_on_battle_ended")):
		EventBus.battle_ended.connect(Callable(self, "_on_battle_ended"))
	# V4-06: quest completion / crisis evolution / boss pre-battle narrative cues.
	EventBus.quest_completed.connect(Callable(self, "_on_quest_completed"))
	EventBus.quest_evolved.connect(Callable(self, "_on_quest_evolved"))
	EventBus.boss_announced.connect(Callable(self, "_on_boss_announced"))
	EventBus.shrine_restored.connect(Callable(self, "_on_shrine_restored"))
	EventBus.item_used.connect(Callable(self, "_on_item_used"))

	_build_screens()
	_build_mute_button()
	_build_event_banner()
	show_screen(&"town")


func _exit_tree() -> void:
	for sig in ["quest_completed", "quest_evolved", "boss_announced", "shrine_restored", "item_used"]:
		var cb := Callable(self, "_on_" + sig)
		if EventBus.is_connected(sig, cb):
			EventBus.disconnect(sig, cb)


## V4-06: non-blocking event cue anchored under the mute button (top-right).
func _build_event_banner() -> void:
	_event_banner_panel = PanelContainer.new()
	_event_banner_panel.name = "EventBannerPanel"
	_event_banner_panel.anchor_left = 1.0
	_event_banner_panel.anchor_top = 0.0
	_event_banner_panel.anchor_right = 1.0
	_event_banner_panel.anchor_bottom = 0.0
	_event_banner_panel.offset_left = -460.0
	_event_banner_panel.offset_top = 84.0
	_event_banner_panel.offset_right = -12.0
	_event_banner_panel.offset_bottom = 128.0
	_event_banner_panel.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.PANEL_DARK, UiTheme.GOLD, 1, 6, 4
	))
	_event_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_banner = Label.new()
	_event_banner.name = "EventBanner"
	UiTheme.style_label(_event_banner, 14, UiTheme.GOLD)
	_event_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_event_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_event_banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_event_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_banner_panel.add_child(_event_banner)
	add_child(_event_banner_panel)
	_event_banner_panel.visible = false


func show_event_banner(text: String, seconds: float = 5.0) -> void:
	if _event_banner == null or _event_banner_panel == null:
		return
	_event_banner.text = text
	_event_banner_panel.visible = true
	_banner_timer = maxf(0.5, seconds)


## V4-10 (O-06): dismiss the top-right event banner right away. Used when entering
## the cycle summary, where a lingering boss/quest banner would overlap the first
## Meta line of the settlement screen.
func clear_event_banner() -> void:
	_banner_timer = 0.0
	if _event_banner_panel != null:
		_event_banner_panel.visible = false


## V4-15: boss pre-battle banners never pop over the battle top-right HUD.
static func boss_banner_suppressed_on_battle() -> bool:
	return true


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer = maxf(0.0, _banner_timer - delta)
		if _banner_timer <= 0.0 and _event_banner_panel != null:
			_event_banner_panel.visible = false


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
	UiTheme.style_button(btn, "normal", 12)
	_apply_mute_button_hud_style(btn)
	_refresh_mute_button(btn, bool(am.call("is_muted")))


## The corner toggle wears the same four-colour dungeon HUD frame as the dungeon
## bar it sits in.
func _apply_mute_button_hud_style(btn: Button) -> void:
	if btn == null:
		return
	var bg := Color("#13222A")
	var teal := Color("#2A4A4F")
	var brass := Color("#D9A441")
	var amber := Color("#F29D38")
	btn.add_theme_stylebox_override("normal", UiTheme.make_style(bg, brass, 1, 6, 4))
	btn.add_theme_stylebox_override("hover", UiTheme.make_style(teal, brass, 1, 6, 4))
	btn.add_theme_stylebox_override("pressed", UiTheme.make_style(teal, amber, 1, 6, 4))
	btn.add_theme_stylebox_override("focus", UiTheme.make_style(bg, brass, 1, 6, 4))
	btn.add_theme_stylebox_override("disabled", UiTheme.make_style(bg, teal, 1, 6, 4))
	btn.add_theme_color_override("font_color", brass)
	btn.add_theme_color_override("font_focus_color", brass)
	btn.add_theme_color_override("font_hover_color", amber)
	btn.add_theme_color_override("font_pressed_color", brass)
	btn.add_theme_color_override("font_disabled_color", teal.lightened(0.45))
	btn.add_theme_font_size_override("font_size", 12)


## The 68px dungeon top bar covers the legacy corner offsets, so the toggle sits
## in the bar's right end and rides above DungeonMap's MAP_Z_UI.
func _place_mute_button(btn: Button, in_dungeon: bool) -> void:
	if btn == null:
		return
	if in_dungeon:
		# V4-54: a compact glyph toggle in the top bar's right end replaces the old
		# 96px "音效: 开" text block (the caption switches to ♪ 开 / ♪ 关 there).
		# The chip parks in the top bar's reserved party-strip bay (left of the
		# 4-slot 262px strip), so it never covers the sprites or the plaques.
		btn.offset_left = -336.0
		btn.offset_top = 30.0
		btn.offset_right = -300.0
		btn.offset_bottom = 56.0
		btn.z_index = 3
		btn.z_as_relative = true
	else:
		btn.offset_left = -112.0
		btn.offset_top = 50.0
		btn.offset_right = -12.0
		btn.offset_bottom = 78.0
		btn.z_index = 0


func _on_mute_toggled() -> void:
	var am := get_node_or_null("/root/AudioManager")
	var btn := get_node_or_null("MuteButton") as Button
	if am == null or btn == null:
		return
	_refresh_mute_button(btn, bool(am.call("toggle_mute")), current_screen_id == &"dungeon")


## V4-54: the caption follows the screen. The dungeon bar is compact, so it shows
## the glyph pair the town nav bar already uses; every other screen keeps the
## readable 音效 wording.
func _refresh_mute_button(btn: Button, muted: bool, compact: bool = false) -> void:
	if compact:
		btn.text = "♪ 关" if muted else "♪ 开"
		btn.tooltip_text = "切换音效与背景音乐（设置保存在本机）"
	else:
		btn.text = "音效: 关" if muted else "音效: 开"
		btn.tooltip_text = "切换音效与背景音乐（设置保存在本机）"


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
	# V4-10 (O-06): the cycle summary is a full-screen settlement view; clear any
	# lingering boss/quest banner so it cannot overlap the first Meta line.
	if id == &"cycle" or id == &"battle":
		clear_event_banner()
	var is_boss := id == &"battle" and session != null and session.pending_boss_id != &""
	# V4-05: UI click + screen-specific BGM (boss theme for pending boss battles).
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.call("play_sfx", &"ui_click")
		var bgm := StringName(str(am.call("bgm_for_screen", id, is_boss)))
		if bgm != &"":
			am.call("play_bgm", bgm)
	# V4-06: announce the final boss once when entering its battle screen.
	if is_boss:
		if _announced_boss_id != session.pending_boss_id:
			_announced_boss_id = session.pending_boss_id
			_on_boss_announced(session.pending_boss_id)
	else:
		_announced_boss_id = &""
	for key in screens:
		screens[key].visible = (key == id)
	# V4-49: a hidden screen must never keep the GUI focus (a battle button that
	# owned focus when the victory switched screens would swallow keyboard input).
	var vp := get_viewport()
	if vp != null:
		var focus_owner := vp.gui_get_focus_owner()
		if focus_owner != null and not focus_owner.is_visible_in_tree():
			vp.gui_release_focus()
	# V4-24: the town hub hosts its own sound toggle inside the 「更多」 menu and
	# puts the party strip in the top-right corner, so the global corner
	# MuteButton is hidden while the town screen is active (no overlap).
	var mute_btn := get_node_or_null("MuteButton") as Button
	if mute_btn != null:
		mute_btn.visible = (id != &"town")
		_place_mute_button(mute_btn, id == &"dungeon")
		if am != null:
			_refresh_mute_button(mute_btn, bool(am.call("is_muted")), id == &"dungeon")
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
		# V4-06: quest completion cues are emitted by QuestManager via EventBus.
		QuestManager.report_battle_result(result)
		session.log_event("战斗胜利，获得战利品。")
	else:
		session.retreats += 1
		session.log_event("战斗失利，小队撤退。")


## V4-06: quest completion cue (log + brief on-screen banner).
func _on_quest_completed(_quest_id: StringName, title: String) -> void:
	if session == null:
		return
	session.log_event("委托完成：%s" % title)
	session.select_route(GameState.get_cycle_state())
	show_event_banner("委托完成 · %s" % title)


## V4-06: crisis evolution cue when an expired quest spawns its successor.
func _on_quest_evolved(from_id: StringName, _to_quest_id: StringName, title: String) -> void:
	if session == null:
		return
	session.log_event("危机演化：%s → %s" % [QuestManager.get_quest_title(from_id), title])
	session.select_route(GameState.get_cycle_state())
	show_event_banner("危机演化 · %s" % title)


## V4-06: final boss pre-battle cue.
## V4-15: keeps the log and label text for compatibility, but never shows the
## top-right banner panel over the battle screen (44px overlay removed).
func _on_boss_announced(boss_id: StringName) -> void:
	if session == null:
		return
	var label := "终末守望者" if boss_id == &"boss_abyss_warden" else str(boss_id)
	session.log_event("战前提示：%s 已在深处苏醒。" % label)
	_last_suppressed_boss_banner = "决战将至 · %s" % label
	if _event_banner != null:
		_event_banner.text = _last_suppressed_boss_banner
	clear_event_banner()


## V4-08: pre-boss shrine and consumable cues (logs are written by DungeonMap).
func _on_shrine_restored(heal_pct: int) -> void:
	show_event_banner("战前恢复点 · 全队回复 %d%% 最大 HP" % heal_pct, 5.0)


func _on_item_used(_item_id: StringName, item_name: String) -> void:
	show_event_banner("使用道具 · %s" % item_name, 3.5)
