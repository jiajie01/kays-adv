extends Control

signal navigate(screen_id: StringName)
signal save_requested
signal load_requested

const MINGYUE_COMPANION_PATH := "res://data/skills/companions/hero_2.tres"

var session: GameSession
var _summary_label: Label
var _quest_box: VBoxContainer
var _facility_box: VBoxContainer
var _save_button: Button
var _load_button: Button
var _resume_button: Button
var _log_label: Label
var _party_strip: PartySpriteStrip
var _market_box: HBoxContainer
var _market_title_label: Label
var _town_bg_preview: TextureRect


func _ready() -> void:
	var root := UiBuilder.make_root(self, 6)

	var header := UiTheme.make_header(root, "据点 · 委托板与设施", UiTheme.GOLD, 19)
	_summary_label = header.get_child(0)
	_party_strip = PartySpriteStrip.attach_to_header(self, header)
	# V4-16: embed a compact town backdrop thumbnail inside the header row so the
	# banner shows the town bg without adding vertical rows or blocking the strip.
	var header_row := HBoxContainer.new()
	header_row.name = "TownHeaderRow"
	header_row.add_theme_constant_override("separation", 8)
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.remove_child(_summary_label)
	header.add_child(header_row)
	_summary_label.size_flags_horizontal = Control.SIZE_FILL
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	header_row.add_child(_summary_label)
	_town_bg_preview = TextureRect.new()
	_town_bg_preview.name = "TownBgPreview"
	_town_bg_preview.custom_minimum_size = Vector2(104, 22)
	_town_bg_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_town_bg_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_town_bg_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(_town_bg_preview)
	var header_spacer := Control.new()
	header_spacer.name = "TownHeaderSpacer"
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(header_spacer)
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

	# V4-16: independent single-row market strip (never inside _quest_box / _facility_box).
	_market_box = HBoxContainer.new()
	_market_box.name = "MarketBox"
	_market_box.add_theme_constant_override("separation", 6)
	root.add_child(_market_box)

	_log_label = UiBuilder.add_label(root, "", 11, UiTheme.MUTED)
	# V4-09: clamp the log strip so a full 6-entry tail cannot overflow 720px.
	# V4-16: no line wrap so a long tail entry never wraps into extra height.
	_log_label.max_lines_visible = 4
	_log_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_log_label.clip_text = true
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
	_summary_label.tooltip_text = _town_weapon_tooltip()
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

	_refresh_town_bg()
	_refresh_market(st)

	# Keep the strip at 3 rendered lines: 1 weapon/supply status line + latest 2 log entries.
	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 2))
	_log_label.text = "%s\n记录：%s" % [_town_weapon_status_text(), ("\n".join(tail) if not tail.is_empty() else "")]


func _mingyue_unit() -> Dictionary:
	if session == null:
		return {}
	for unit in session.roster:
		if unit is Dictionary:
			var d := unit as Dictionary
			if StringName(str(d.get("id", ""))) == TideResonanceSystem.TIDE_HERO_ID \
				or StringName(str(d.get("role", ""))) == TideResonanceSystem.TIDE_ROLE:
				return d
	return {}


func _town_weapon_status_text() -> String:
	var supplies := session.get_supplies() if session != null else 0
	var unit := _mingyue_unit()
	if unit.is_empty():
		return "潮汐汤勺杖未随行 · 补给 %d" % supplies
	var weapon := {}
	var comp := load(MINGYUE_COMPANION_PATH) as CompanionData
	if comp != null:
		weapon = comp.weapon
	var glow_min := int(weapon.get("glow_min_supplies", TideResonanceSystem.SUPPLY_SUFFICIENT_THRESHOLD))
	if int(unit.get("tide_weak_rounds", 0)) > 0 or bool(unit.get("tide_apology_state", false)):
		return "汤勺光效：熄灭（抱勺认错） · 补给 %d" % supplies
	if supplies >= glow_min:
		return "汤勺光效：充盈 · 补给 %d" % supplies
	if supplies <= TideResonanceSystem.SUPPLY_LOW_THRESHOLD:
		return "汤勺光效：熄灭 · 补给 %d" % supplies
	return "汤勺光效：微光 · 补给 %d" % supplies


func _town_weapon_tooltip() -> String:
	return "溟月武器：潮汐汤勺杖（补给 ≥%d 蓝潮微光充盈，≤%d 或示弱认错时熄灭抱勺）" % [
		TideResonanceSystem.SUPPLY_SUFFICIENT_THRESHOLD, TideResonanceSystem.SUPPLY_LOW_THRESHOLD
	]


func _refresh_town_bg() -> void:
	if _town_bg_preview == null or session == null:
		return
	var info := RouteTemplates.town_info(session.current_town_id)
	var bg_key := str(info.get("bg", ""))
	var path := "res://assets/dungeon/backgrounds/%s.png" % bg_key
	var tex: Texture2D = null
	if bg_key != "" and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_town_bg_preview.texture = tex
	_town_bg_preview.tooltip_text = "城邦风貌：%s" % bg_key if tex != null else ""


func _refresh_market(st: CycleStateData) -> void:
	if _market_box == null:
		return
	for child in _market_box.get_children():
		_market_box.remove_child(child)
		child.queue_free()
	_market_title_label = null
	if session == null:
		return
	var town_id: StringName = session.current_town_id
	var offers := ItemCatalog.market_stock_for(town_id)
	var title_text := str(RouteTemplates.town_info(town_id).get("market_title", ""))
	if title_text.is_empty():
		title_text = "城邦市集"

	_market_title_label = Label.new()
	_market_title_label.name = "MarketTitle"
	_market_title_label.text = title_text
	_market_title_label.custom_minimum_size = Vector2(128, 0)
	_market_title_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_market_title_label.clip_text = true
	UiTheme.style_label(_market_title_label, 13, UiTheme.GOLD)
	_market_box.add_child(_market_title_label)

	if offers.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "当前城邦暂无专属市集（仅注册城邦开放整备）"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		empty_lbl.clip_text = true
		empty_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiTheme.style_label(empty_lbl, 12, UiTheme.MUTED)
		_market_box.add_child(empty_lbl)
		return

	for offer in offers:
		var offer_id := StringName(str(offer.get("id", "")))
		var price := int(offer.get("price", 0))
		var limit := maxi(0, int(offer.get("limit_per_cycle", 0)))
		var remaining := ItemCatalog.market_remaining(offer_id, session)
		var text := "购买·%s %d金 %s 余%d" % [
			str(offer.get("short_name", offer.get("name", offer_id))),
			price,
			str(offer.get("short_effect", "")),
			remaining,
		]
		var kind := "ally" if town_id == &"city_a" else "primary"
		var btn := UiBuilder.add_button(_market_box, text, Callable(self, "_on_buy_market_offer").bind(offer_id), kind)
		btn.name = "Buy_" + str(offer_id)
		UiTheme.style_button(btn, kind, 12)
		for sb_name in [&"normal", &"hover", &"pressed", &"disabled"]:
			var sb := btn.get_theme_stylebox(sb_name) as StyleBoxFlat
			if sb != null:
				sb.content_margin_top = 3
				sb.content_margin_bottom = 3
		btn.clip_text = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.set_meta("offer_id", offer_id)
		btn.tooltip_text = "%s（%d 金）\n%s\n本轮回限购 %d 次，已购 %d，剩余 %d" % [
			str(offer.get("name", offer_id)), price, str(offer.get("description", "")),
			limit, session.market_bought_count(offer_id), remaining,
		]
		btn.disabled = st == null or int(st.gold) < price or remaining <= 0 or session.current_town_id != town_id


func _on_buy_market_offer(offer_id: StringName) -> Dictionary:
	if session == null:
		return {"ok": false, "reason": &"null_session"}
	var st: CycleStateData = GameState.get_cycle_state()
	var res := ItemCatalog.buy_market_offer(offer_id, session.current_town_id, session, st)
	var offer_name := str(ItemCatalog.market_item_def(offer_id).get("name", offer_id))
	if bool(res.get("ok", false)):
		session.log_event("市集购买：%s（-%d 金）。" % [offer_name, int(res.get("price", 0))])
	else:
		session.log_event("市集购买失败：%s（%s）。" % [offer_name, str(res.get("reason", "unknown"))])
	refresh()
	return res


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
