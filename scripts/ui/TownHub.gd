extends Control

signal navigate(screen_id: StringName)
signal save_requested
signal load_requested

var session: GameSession
var _summary_label: Label
var _quest_box: VBoxContainer
var _facility_box: VBoxContainer
var _save_button: Button
var _load_button: Button
var _resume_button: Button
var _log_label: Label
var _party_strip: PartySpriteStrip


func _ready() -> void:
	var root := UiBuilder.make_root(self, 6)

	var header := UiTheme.make_header(root, "据点 · 委托板与设施", UiTheme.GOLD, 19)
	_summary_label = header.get_child(0)
	_party_strip = PartySpriteStrip.attach_to_header(self, header)
	UiBuilder.add_label(root, "委托板（接取后按天数倒计时演化）", 15, UiTheme.CYAN)

	_quest_box = VBoxContainer.new()
	_quest_box.add_theme_constant_override("separation", 2)
	root.add_child(_quest_box)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	UiBuilder.add_button(actions, "推进一天", Callable(self, "_on_advance_day"), "ally")
	UiBuilder.add_button(actions, "进入迷宫", Callable(self, "_on_enter_dungeon"), "primary")
	UiBuilder.add_button(actions, "轮回结算", Callable(self, "_on_cycle_summary"), "danger")
	_save_button = UiBuilder.add_button(actions, "保存进度", Callable(self, "_on_save_game"), "ally")
	_save_button.name = "SaveButton"
	_load_button = UiBuilder.add_button(actions, "读取进度", Callable(self, "_on_load_game"), "normal")
	_load_button.name = "LoadButton"
	_resume_button = UiBuilder.add_button(actions, "返回迷宫", Callable(self, "_on_resume_explore"), "craft")
	_resume_button.name = "ResumeExploreButton"
	var job_btn := UiBuilder.add_button(actions, "转职 / 天赋", Callable(self, "_on_job_talents"), "primary")
	job_btn.name = "JobTalentButton"
	root.add_child(actions)

	UiBuilder.add_label(root, "据点设施（升级消耗金币，等级跨轮回永久继承）", 14, UiTheme.PURPLE)
	_facility_box = VBoxContainer.new()
	_facility_box.add_theme_constant_override("separation", 2)
	root.add_child(_facility_box)

	_log_label = UiBuilder.add_label(root, "", 12, UiTheme.MUTED)
	# V4-09: clamp the log strip so a full 6-entry tail cannot overflow 720px.
	_log_label.max_lines_visible = 4
	refresh()


func refresh() -> void:
	if session == null:
		return
	var st: CycleStateData = GameState.get_cycle_state()
	var tide_hint := TideResonanceSystem.town_bond_hint(session.roster, st)
	var tide_suffix := (" · " + tide_hint) if tide_hint != "" else ""
	# V4-13: the stationed town (city A departure -> city B arrival) titles the hub
	# and gates which quest board rows are locally acceptable.
	var town_title := RouteTemplates.town_label(session.current_town_id) if RouteTemplates.is_valid_town(session.current_town_id) else ""
	var town_prefix := (town_title + " 据点") if town_title != "" else "据点"
	var town_quests: Array = []
	if RouteTemplates.is_valid_town(session.current_town_id):
		town_quests = (RouteTemplates.town_info(session.current_town_id) as Dictionary).get("quest_ids", [])
	# V4-10 (O-05): legacy tokens + cumulative progress are shown here too so the
	# stored progress is visible between cycles, not only on the cycle summary.
	var legacy_per := FacilitySystem.LEGACY_REP_PER_TOKEN
	_summary_label.text = "%s · 第 %d 轮回 / 第 %d 天 / 金币 %d / 声望 %d / 遗产 %d（%d/%d）/ 补给 %d%s" % [
		town_prefix, st.cycle_number, st.current_day, st.gold, st.reputation,
		st.legacy_tokens, clampi(int(st.legacy_progress), 0, legacy_per - 1), legacy_per,
		session.get_supplies(), tide_suffix
	]
	if _load_button != null:
		_load_button.disabled = not SaveManager.has_save()
	if _resume_button != null:
		_resume_button.text = "继续战斗" if session.battle_session_active else "返回迷宫"
	if _party_strip != null:
		_party_strip.refresh_from_roster(session.roster)

	UiBuilder.clear_children(_quest_box)
	for tpl in session.quest_templates:
		var row := HBoxContainer.new()
		var quest_id := String(tpl.id)
		var rt: Dictionary = st.quest_states.get(quest_id, {})
		var can_accept := QuestManager.can_accept(tpl.id)
		# V4-13: quests handled at another town stay visible but cannot be accepted here
		# unless they are already active (progress rows keep their status display).
		var in_town: bool = (town_quests as Array).has(StringName(quest_id)) or not rt.is_empty()
		var status := "未接取" if rt.is_empty() else str(rt.get("status", ""))
		if rt.is_empty() and not can_accept:
			status = "未解锁"
		var days_left := str(tpl.duration_days) if tpl.duration_days > 0 else "无期限"
		if not rt.is_empty():
			days_left = str(rt.get("days_left", 0))
		var town_tag := "" if in_town else "（他城受理）"
		var line := Label.new()
		line.text = "%s%s [%s] 剩余 %s 天 | %s" % [town_tag, tpl.title, status, days_left, tpl.description]
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiTheme.style_label(line, 13, _status_color(status))
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(line)
		var btn := UiBuilder.add_button(row, "接取" if (can_accept and in_town) else ("他城" if not in_town else "锁定"),
			Callable(self, "_on_accept_quest").bind(tpl.id), "primary")
		btn.disabled = not can_accept or not in_town
		_quest_box.add_child(row)

	UiBuilder.clear_children(_facility_box)
	for facility_id in FacilitySystem.FACILITY_ORDER:
		var def: Dictionary = FacilitySystem.get_definition(facility_id)
		var level := FacilitySystem.get_level(st, facility_id)
		var cost := FacilitySystem.get_upgrade_cost(st, facility_id)
		var row := HBoxContainer.new()
		var info := Label.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.text = "%s Lv.%d | %s | %s" % [
			str(def.get("name", facility_id)),
			level,
			FacilitySystem.describe_bonus(facility_id, level),
			("升级需 %d 金币" % cost) if cost > 0 else "已达最高等级",
		]
		row.add_child(info)
		var up_btn := UiBuilder.add_button(row, "升级" if cost > 0 else "满级", Callable(self, "_on_upgrade_facility").bind(facility_id))
		up_btn.disabled = not FacilitySystem.can_upgrade(st, facility_id)
		_facility_box.add_child(row)

	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 3))
	_log_label.text = "记录：\n" + "\n".join(tail)


func _status_color(status: String) -> Color:
	if status == "completed":
		return UiTheme.GREEN
	if status == "active":
		return UiTheme.GOLD
	if status == "未解锁":
		return UiTheme.MUTED
	return UiTheme.TEXT


func _on_upgrade_facility(facility_id: StringName) -> void:
	var st: CycleStateData = GameState.get_cycle_state()
	var def: Dictionary = FacilitySystem.get_definition(facility_id)
	var cost := FacilitySystem.get_upgrade_cost(st, facility_id)
	if FacilitySystem.upgrade(st, facility_id):
		session.log_event("设施升级：%s → Lv.%d（花费 %d 金币）。" % [
			str(def.get("name", facility_id)), FacilitySystem.get_level(st, facility_id), cost
		])
	else:
		session.log_event("无法升级设施：%s（金币不足或已达上限）。" % str(def.get("name", facility_id)))
	refresh()


func _on_accept_quest(quest_id: StringName) -> void:
	if QuestManager.accept_quest(quest_id):
		session.log_event("接取委托：%s" % str(quest_id))
		# V4-08: route template follows the accepted quest when no run is underway.
		session.select_route(GameState.get_cycle_state())
	else:
		session.log_event("无法接取委托：%s" % str(quest_id))
	refresh()


func _on_advance_day() -> void:
	GameState.advance_days(1)
	session.log_event("在据点休整一天。")
	refresh()


func _on_enter_dungeon() -> void:
	# V3-06: returning from town mid-expedition resumes from current_node instead
	# of a free node rewind; only a fresh expedition starts before node 0.
	if not session.expedition_active:
		session.current_node = -1
	session.expedition_active = true
	session.pending_boss_id = &""
	session.pending_encounter_id = &""
	session.log_event("进入迷宫，光照 %d，补给 %d。" % [session.light_system.light, session.get_supplies()])
	navigate.emit(&"dungeon")


func _on_cycle_summary() -> void:
	navigate.emit(&"cycle")


func _on_job_talents() -> void:
	navigate.emit(&"job")


func _on_save_game() -> void:
	save_requested.emit()


func _on_load_game() -> void:
	load_requested.emit()


func _on_resume_explore() -> void:
	navigate.emit(&"battle" if session.battle_session_active else &"dungeon")
