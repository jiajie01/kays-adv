extends Control

## V4-24: TownHub rebuilt as "map backdrop + clickable building icons".
## Left: TownMap (backdrop + 6 building anchors + walking party leader).
## Right: per-building panel (guild quests / church sanitarium / inn supplies
## and rest / shop facilities & market / house rumors / gate departure).
## Top: slim header (city/day, resource pills, town bg preview, party strip).
## Bottom: primary action dock (推进一天 / 转职·天赋 / 出城 / 返回迷宫 + 更多).
## scripts/combat/ math and the Meta/Cycle-Local save split are untouched.

signal navigate(screen_id: StringName)
signal save_requested
signal load_requested

const MINGYUE_COMPANION_PATH := "res://data/skills/companions/hero_2.tres"
## V4-24: arrival pause before a building panel opens (spec: ~0.2s at the door).
const DOOR_PAUSE_SECONDS: float = 0.2

const TOWN_RUMORS: Dictionary = {
	&"city_a": [
		"哨站传闻：迷宫深处的守望者最近换了巡逻路线。",
		"酒馆醉汉说，岔路空地的洞穴里传来滴水声。",
		"铁匠铺老板娘抱怨锻造坊的炭火又涨价了。",
	],
	&"city_b": [
		"灰岩城传闻：商队最近绕开了林间小径的东侧岔路。",
		"码头水手说深夜能听见深渊方向的低语。",
		"市政厅贴出告示：走私贩悬赏金再次上调。",
	],
}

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
# V4-23: split top bar / quest-board focus / bottom action dock.
var _gold_pill: Label
var _rep_pill: Label
var _legacy_pill: Label
var _supply_pill: Label
var _sound_button: Button
var _fold_toggle: Button
var _fold_open: bool = false
var _mingyue_bubble: Label
var _more_toggle: Button
var _more_box: HBoxContainer
var _more_open: bool = false
# V4-24: town map + building panels.
var _town_map: TownMap
var _panel_title: Label
var _panel_desc: Label
var _panel_stack: VBoxContainer
var _building_panels: Dictionary = {}   # StringName -> VBoxContainer
var _supply_shop_box: VBoxContainer
var _rumor_box: VBoxContainer
var _gate_hint_label: Label
var _selected_building: StringName = &"guild"
var _pending_building: StringName = &""
var _door_pause_active: bool = false
var _map_missing_logged: bool = false
var _cycle_goal_label: Label
var _sanitarium_card: Label
var _church_bond_label: Label
var _church_upgrade_btn: Button
var _inn_supply_status: Label


func _ready() -> void:
	var root := UiBuilder.make_root(self, 6)

	# ---- Slim top bar: city/day · resource pills · town bg preview · avatars ----
	var header := UiTheme.make_header(root, "据点", UiTheme.GOLD, 15)
	_summary_label = header.get_child(0)
	_party_strip = PartySpriteStrip.attach_to_header(self, header)
	var header_row := HBoxContainer.new()
	header_row.name = "TownHeaderRow"
	header_row.add_theme_constant_override("separation", 8)
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.remove_child(_summary_label)
	header.add_child(header_row)
	_summary_label.size_flags_horizontal = Control.SIZE_FILL
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	header_row.add_child(_summary_label)
	header_row.add_child(_build_resource_pills())
	_town_bg_preview = TextureRect.new()
	_town_bg_preview.name = "TownBgPreview"
	_town_bg_preview.custom_minimum_size = Vector2(96, 22)
	_town_bg_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_town_bg_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_town_bg_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(_town_bg_preview)
	# Reserve the right zone for the party sprite strip so pills never slide under it.
	var avatar_reserve := Control.new()
	avatar_reserve.name = "AvatarReserve"
	avatar_reserve.custom_minimum_size = Vector2(200, 0)
	avatar_reserve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(avatar_reserve)

	# ---- Main area: town map (left) + selected building panel (right) ----
	var content := HBoxContainer.new()
	content.name = "TownContent"
	content.add_theme_constant_override("separation", 10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(content)

	var map_wrap := Control.new()
	map_wrap.name = "TownMapWrap"
	map_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_wrap.clip_contents = true
	content.add_child(map_wrap)
	# TownMap is declared in scenes/town/TownHub.tscn (V4-24); adopt it so the
	# scene tree carries the MapBackground stage, and fall back to building one
	# on the fly if the scene node was removed.
	var scene_map := get_node_or_null("TownMap") as TownMap
	if scene_map != null:
		scene_map.reparent(map_wrap)
		scene_map.set_anchors_preset(Control.PRESET_FULL_RECT)
		_town_map = scene_map
	else:
		_town_map = TownMap.new()
		_town_map.name = "TownMap"
		_town_map.set_anchors_preset(Control.PRESET_FULL_RECT)
		map_wrap.add_child(_town_map)
	_town_map.building_clicked.connect(Callable(self, "_on_building_clicked"))
	_town_map.get_walker().arrived.connect(Callable(self, "_on_walker_arrived"))

	content.add_child(_build_building_side_panel())

	# ---- Log strip: latest 1-2 entries only ----
	_log_label = UiBuilder.add_label(root, "", 11, UiTheme.MUTED)
	_log_label.max_lines_visible = 2
	_log_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_log_label.clip_text = true

	# ---- Bottom action dock: primary actions + collapsed secondary menu ----
	var dock := HBoxContainer.new()
	dock.name = "TownDock"
	dock.add_theme_constant_override("separation", 6)
	UiBuilder.add_button(dock, "推进一天", Callable(self, "_on_advance_day"), "ally")
	var job_btn := UiBuilder.add_button(dock, "转职·天赋", Callable(self, "_on_job_talents"), "normal")
	job_btn.name = "JobTalentButton"
	var enter_btn := UiBuilder.add_button(dock, "出城", Callable(self, "_on_enter_dungeon"), "primary")
	enter_btn.name = "EnterDungeonButton"
	_resume_button = UiBuilder.add_button(dock, "返回迷宫", Callable(self, "_on_resume_explore"), "craft")
	_resume_button.name = "ResumeExploreButton"
	var dock_spacer := Control.new()
	dock_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock.add_child(dock_spacer)
	_more_toggle = UiBuilder.add_button(dock, "更多 ▾", Callable(self, "_on_toggle_more"), "normal")
	_more_toggle.name = "MoreButton"
	_more_box = HBoxContainer.new()
	_more_box.name = "MoreMenu"
	_more_box.add_theme_constant_override("separation", 6)
	_more_box.visible = false
	_save_button = UiBuilder.add_button(_more_box, "保存进度", Callable(self, "_on_save_game"), "ally")
	_save_button.name = "SaveButton"
	_load_button = UiBuilder.add_button(_more_box, "读取进度", Callable(self, "_on_load_game"), "normal")
	_load_button.name = "LoadButton"
	UiBuilder.add_button(_more_box, "轮回结算", Callable(self, "_on_cycle_summary"), "danger")
	# V4-24: the standalone header sound toggle moved into the "更多" menu so the
	# top-right corner stays clear for the party strip.
	_sound_button = UiBuilder.add_button(_more_box, "音效：开", Callable(self, "_on_toggle_sound"), "normal")
	_sound_button.name = "TownSoundButton"
	_sound_button.tooltip_text = "切换音效与背景音乐（设置保存在本机）"
	UiTheme.style_button(_sound_button, "normal", 12)
	for child in _more_box.get_children():
		(child as Control).visible = false
	dock.add_child(_more_box)
	root.add_child(dock)

	_apply_selected_building(&"guild", false)
	refresh()


func _build_resource_pills() -> HBoxContainer:
	var pills := HBoxContainer.new()
	pills.name = "ResourcePills"
	pills.add_theme_constant_override("separation", 6)
	pills.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gold_pill = _make_pill(pills, "◆ 金币 0", UiTheme.GOLD, "金币：设施升级与市集消费的通货。")
	_rep_pill = _make_pill(pills, "◆ 声望 0", UiTheme.PURPLE, "声望：轮回结算评定依据。")
	_legacy_pill = _make_pill(pills, "◆ 遗产 0/0", UiTheme.CYAN, "遗产令牌：跨轮回兑换永久强化。")
	_supply_pill = _make_pill(pills, "◆ 补给 0", UiTheme.GREEN, "队伍补给：迷宫与战斗技能消耗。")
	return pills


func _make_pill(parent: Control, text: String, accent: Color, tip: String) -> Label:
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", UiTheme.town_pill_box(accent))
	pill.tooltip_text = tip
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiTheme.style_label(lbl, 12, accent)
	pill.add_child(lbl)
	parent.add_child(pill)
	return lbl


func _build_building_side_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "BuildingSidePanel"
	panel.custom_minimum_size = Vector2(390, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.TOWN_SECTION_BG, UiTheme.TOWN_EDGE.darkened(0.35), 1, 10, 8))
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 4)
	panel.add_child(outer)

	_panel_title = Label.new()
	_panel_title.name = "BuildingPanelTitle"
	_panel_title.text = "冒险者公会"
	UiTheme.style_label(_panel_title, 15, UiTheme.GOLD)
	_panel_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_panel_title.clip_text = true
	outer.add_child(_panel_title)
	_panel_desc = Label.new()
	_panel_desc.name = "BuildingPanelDesc"
	_panel_desc.text = ""
	UiTheme.style_label(_panel_desc, 11, UiTheme.MUTED)
	_panel_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(_panel_desc)

	var scroll := ScrollContainer.new()
	scroll.name = "BuildingPanelScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_panel_stack = VBoxContainer.new()
	_panel_stack.name = "BuildingPanelStack"
	_panel_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_stack.add_theme_constant_override("separation", 4)
	scroll.add_child(_panel_stack)

	_building_panels[&"guild"] = _build_guild_panel()
	_building_panels[&"church"] = _build_church_panel()
	_building_panels[&"inn"] = _build_inn_panel()
	_building_panels[&"shop"] = _build_shop_panel()
	_building_panels[&"house"] = _build_house_panel()
	_building_panels[&"gate"] = _build_gate_panel()
	return panel


func _build_guild_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelGuild"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	_panel_stack.add_child(panel)
	var quest_section := UiTheme.make_section(panel, "委托板（接取后按天数倒计时演化）", UiTheme.CYAN)
	_fold_toggle = UiBuilder.add_button(quest_section, "", Callable(self, "_on_toggle_folded_quests"), "normal")
	_fold_toggle.name = "FoldedQuestsToggle"
	_fold_toggle.visible = false
	_quest_box = VBoxContainer.new()
	_quest_box.add_theme_constant_override("separation", 2)
	quest_section.add_child(_quest_box)
	var goal := UiBuilder.add_label(panel, "", 11, UiTheme.MUTED)
	goal.name = "CycleGoalLabel"
	_cycle_goal_label = goal
	return panel


func _build_church_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelChurch"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	_panel_stack.add_child(panel)
	var section := UiTheme.make_section(panel, "疗养院（降压 · 恢复 · 祈祷）", UiTheme.CYAN)
	var card := Label.new()
	card.name = "SanitariumCard"
	card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiTheme.style_label(card, 12, UiTheme.TEXT)
	section.add_child(card)
	_sanitarium_card = card
	var pray := Label.new()
	pray.name = "PrayHint"
	pray.text = "祈祷：灯下默祷一分钟，全队压力 -0（疗养院升级后营地降压更强）。出发前的羁绊事件会在营火发生。"
	pray.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiTheme.style_label(pray, 11, UiTheme.MUTED)
	section.add_child(pray)
	var bond := UiBuilder.add_label(panel, "", 11, UiTheme.CYAN)
	bond.name = "ChurchBondLabel"
	_church_bond_label = bond
	var up_btn := UiBuilder.add_button(panel, "升级疗养院", Callable(self, "_on_upgrade_facility").bind(&"sanitarium"), "primary")
	up_btn.name = "ChurchUpgradeButton"
	_church_upgrade_btn = up_btn
	return panel


func _build_inn_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelInn"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	_panel_stack.add_child(panel)
	var section := UiTheme.make_section(panel, "休整与干粮补给", UiTheme.GREEN)
	var rest_btn := UiBuilder.add_button(section, "休整一天（推进一天）", Callable(self, "_on_advance_day"), "ally")
	rest_btn.name = "InnRestButton"
	var supply_status := UiBuilder.add_label(section, "", 12, UiTheme.GREEN)
	supply_status.name = "InnSupplyStatus"
	_inn_supply_status = supply_status
	var shop_title := UiBuilder.add_label(section, "干粮补给（当日限购）", 12, UiTheme.GOLD)
	shop_title.name = "InnSupplyShopTitle"
	_supply_shop_box = VBoxContainer.new()
	_supply_shop_box.name = "SupplyShopBox"
	_supply_shop_box.add_theme_constant_override("separation", 2)
	section.add_child(_supply_shop_box)
	var bubble_panel := PanelContainer.new()
	bubble_panel.name = "MingyueBubble"
	bubble_panel.add_theme_stylebox_override("panel", UiTheme.town_bubble_box())
	_mingyue_bubble = Label.new()
	_mingyue_bubble.name = "MingyueBubbleLabel"
	_mingyue_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiTheme.style_label(_mingyue_bubble, 12, UiTheme.CYAN)
	bubble_panel.add_child(_mingyue_bubble)
	section.add_child(bubble_panel)
	return panel


func _build_shop_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelShop"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	_panel_stack.add_child(panel)
	var facility_section := UiTheme.make_section(panel, "设施升级", UiTheme.PURPLE)
	_facility_box = VBoxContainer.new()
	_facility_box.add_theme_constant_override("separation", 3)
	facility_section.add_child(_facility_box)
	var market_section := UiTheme.make_section(panel, "市集", UiTheme.GOLD)
	_market_box = HBoxContainer.new()
	_market_box.name = "MarketBox"
	_market_box.add_theme_constant_override("separation", 6)
	market_section.add_child(_market_box)
	return panel


func _build_house_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelHouse"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	_panel_stack.add_child(panel)
	var section := UiTheme.make_section(panel, "城邦传闻 · 他城受理情报", UiTheme.TEXT)
	_rumor_box = VBoxContainer.new()
	_rumor_box.name = "RumorBox"
	_rumor_box.add_theme_constant_override("separation", 2)
	section.add_child(_rumor_box)
	return panel


func _build_gate_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelGate"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	_panel_stack.add_child(panel)
	var section := UiTheme.make_section(panel, "城门 · 驿站路牌", UiTheme.RED)
	UiBuilder.add_button(section, "出发森林（进入迷宫）", Callable(self, "_on_enter_dungeon"), "primary")
	UiBuilder.add_button(section, "返回迷宫", Callable(self, "_on_resume_explore"), "craft")
	UiBuilder.add_button(section, "轮回结算", Callable(self, "_on_cycle_summary"), "danger")
	_gate_hint_label = UiBuilder.add_label(section, "", 11, UiTheme.MUTED)
	_gate_hint_label.name = "GateHintLabel"
	return panel


func refresh() -> void:
	if session == null:
		return
	var st: CycleStateData = GameState.get_cycle_state()
	var tide_hint := TideResonanceSystem.town_bond_hint(session.roster, st)
	# V4-13: the stationed town (city A departure -> city B arrival) titles the hub
	# and gates which quest board rows are locally acceptable.
	var town_title := RouteTemplates.town_label(session.current_town_id) if RouteTemplates.is_valid_town(session.current_town_id) else ""
	var town_prefix := (town_title + "据点") if town_title != "" else "据点"
	var town_quests: Array = []
	if RouteTemplates.is_valid_town(session.current_town_id):
		town_quests = (RouteTemplates.town_info(session.current_town_id) as Dictionary).get("quest_ids", [])
	_summary_label.text = "%s · 第 %d 轮回 / 第 %d 天" % [
		town_prefix, st.cycle_number, st.current_day
	]
	# V4-23: iconized resource pills replace the slash-concatenated summary tail.
	var legacy_per := FacilitySystem.LEGACY_REP_PER_TOKEN
	_gold_pill.text = "◆ 金币 %d" % st.gold
	_rep_pill.text = "◆ 声望 %d" % st.reputation
	_legacy_pill.text = "◆ 遗产 %d/%d" % [clampi(int(st.legacy_progress), 0, legacy_per - 1), legacy_per]
	_supply_pill.text = "◆ 补给 %d" % session.get_supplies()
	if _load_button != null:
		_load_button.disabled = not SaveManager.has_save()
	if _resume_button != null:
		_resume_button.text = "继续战斗" if session.battle_session_active else "返回迷宫"
	if _party_strip != null:
		_party_strip.refresh_from_roster(session.roster)
	if _town_map != null:
		_town_map.get_walker().refresh_leader(session.roster)

	var hidden_count := 0
	var other_town_count := 0
	var locked_count := 0
	var can_accept_any := false
	var completed_any := false
	var rows: Array[HBoxContainer] = []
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
		# V4-23: the board defaults to locally acceptable / in-progress cards;
		# other-town and locked rows fold behind the toggle (active rows stay out).
		# Children are hidden too: layout checkers only consult each control's own
		# visible flag, so a hidden row's children must not stay "visible".
		if rt.is_empty() and (not in_town or not can_accept):
			_set_row_visible(row, _fold_open)
			hidden_count += 1
			if not in_town:
				other_town_count += 1
			else:
				locked_count += 1
		else:
			_set_row_visible(row, true)
		if can_accept and in_town:
			can_accept_any = true
		if status == "completed":
			completed_any = true
		rows.append(row)
		_quest_box.add_child(row)
	_fold_toggle.visible = hidden_count > 0
	if hidden_count > 0:
		if locked_count == 0:
			_fold_toggle.text = ("收起他城受理 ▴" if _fold_open else "他城受理（%d）▾") % hidden_count
		else:
			_fold_toggle.text = ("收起更多委托 ▴" if _fold_open else "更多委托（%d）▾") % hidden_count
		_fold_toggle.tooltip_text = "展开/折叠暂不可在本城接取的委托（他城受理 %d · 未解锁 %d）" % [other_town_count, locked_count]

	if _cycle_goal_label != null:
		_cycle_goal_label.text = "当前轮回目标：第 %d 轮回时限 %d 天，已推进 %d 天；完成委托与讨伐累积声望。" % [
			st.cycle_number, st.doom_day_limit, st.current_day
		]

	UiBuilder.clear_children(_facility_box)
	var upgrade_any := false
	for facility_id in FacilitySystem.FACILITY_ORDER:
		var def: Dictionary = FacilitySystem.get_definition(facility_id)
		var level := FacilitySystem.get_level(st, facility_id)
		var cost := FacilitySystem.get_upgrade_cost(st, facility_id)
		var row := HBoxContainer.new()
		var info := Label.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# V4-23: compact three-line facility card copy.
		info.text = "%s Lv.%d\n%s\n%s" % [
			str(def.get("name", facility_id)),
			level,
			FacilitySystem.describe_bonus(facility_id, level),
			("升级 %d金" % cost) if cost > 0 else "已达最高等级",
		]
		row.add_child(info)
		var up_btn := UiBuilder.add_button(row, "升级" if cost > 0 else "满级", Callable(self, "_on_upgrade_facility").bind(facility_id))
		up_btn.disabled = not FacilitySystem.can_upgrade(st, facility_id)
		if not up_btn.disabled:
			upgrade_any = true
		_facility_box.add_child(row)

	_refresh_town_bg()
	_refresh_market(st)
	_refresh_church_panel(st, tide_hint)
	_refresh_inn_panel(st, tide_hint)
	_refresh_house_panel(st, town_quests)
	_refresh_gate_panel(st)

	# V4-23: mingyue status bubble (weapon glow + tide bond hint).
	var bubble_lines := [_town_weapon_status_text()]
	if tide_hint != "":
		bubble_lines.append(tide_hint)
	_mingyue_bubble.text = "\n".join(bubble_lines)
	_mingyue_bubble.tooltip_text = _town_weapon_tooltip()

	# V4-24: building status badges (placeholder dots until icon art lands).
	_town_map.set_badge(&"guild", &"quest" if (can_accept_any or completed_any) else &"")
	_town_map.set_badge(&"shop", &"upgrade" if upgrade_any else &"")
	var mingyue_unit := _mingyue_unit()
	var supply_badge := session.get_supplies() <= TideResonanceSystem.SUPPLY_LOW_THRESHOLD \
		or bool(mingyue_unit.get("tide_apology_state", false)) or int(mingyue_unit.get("tide_weak_rounds", 0)) > 0
	_town_map.set_badge(&"inn", &"supply" if supply_badge else &"")

	# Keep the log strip to the latest 1-2 entries (full tail lives in the event log).
	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 2))
	_log_label.text = "记录：%s" % ("\n".join(tail) if not tail.is_empty() else "（暂无）")

	if not _map_missing_logged:
		_map_missing_logged = true
		var missing := _town_map.missing_asset_paths()
		if not missing.is_empty():
			print("[TownHub] town art placeholders active, pending assets: %s" % ", ".join(missing))


func _set_row_visible(row: HBoxContainer, vis: bool) -> void:
	row.visible = vis
	for child in row.get_children():
		(child as Control).visible = vis


func _refresh_church_panel(st: CycleStateData, tide_hint: String) -> void:
	if _sanitarium_card != null:
		var def: Dictionary = FacilitySystem.get_definition(&"sanitarium")
		var level := FacilitySystem.get_level(st, &"sanitarium")
		_sanitarium_card.text = "%s Lv.%d\n%s\n营火休整时按等级提高回血与压力释放。" % [
			str(def.get("name", "疗养院")), level, FacilitySystem.describe_bonus(&"sanitarium", level)
		]
	if _church_bond_label != null:
		_church_bond_label.text = tide_hint if tide_hint != "" else "（溟月未随行，无潮汐共鸣提示）"
	if _church_upgrade_btn != null:
		_church_upgrade_btn.disabled = not FacilitySystem.can_upgrade(st, &"sanitarium")
		_church_upgrade_btn.text = "升级疗养院 %d金" % FacilitySystem.get_upgrade_cost(st, &"sanitarium")


func _refresh_inn_panel(st: CycleStateData, tide_hint: String) -> void:
	if _inn_supply_status != null:
		_inn_supply_status.text = "补给储备：%d（迷宫与技能消耗；低于 %d 时溟月汤勺熄灭）" % [
			session.get_supplies(), TideResonanceSystem.SUPPLY_LOW_THRESHOLD
		]
	UiBuilder.clear_children(_supply_shop_box)
	var town_id: StringName = session.current_town_id
	var offers := ItemCatalog.market_stock_for(town_id)
	var supply_offers := 0
	for offer in offers:
		if int(offer.get("supplies_bonus", 0)) <= 0:
			continue
		supply_offers += 1
		var offer_id := StringName(str(offer.get("id", "")))
		var price := int(offer.get("price", 0))
		var remaining := ItemCatalog.market_remaining(offer_id, session)
		var text := "购买·%s %d金（+%d 补给） 余%d" % [
			str(offer.get("short_name", offer.get("name", offer_id))),
			price, int(offer.get("supplies_bonus", 0)), remaining,
		]
		var btn := UiBuilder.add_button(_supply_shop_box, text, Callable(self, "_on_buy_market_offer").bind(offer_id), "ally")
		btn.name = "InnBuy_" + str(offer_id)
		btn.set_meta("offer_id", offer_id)
		UiTheme.style_button(btn, "ally", 12)
		btn.disabled = int(st.gold) < price or remaining <= 0
	if supply_offers == 0:
		var empty := UiBuilder.add_label(_supply_shop_box, "当前城邦没有干粮补给品（去商店看看）。", 11, UiTheme.MUTED)
		empty.name = "InnSupplyEmptyHint"


func _refresh_house_panel(st: CycleStateData, town_quests: Array) -> void:
	UiBuilder.clear_children(_rumor_box)
	var rumors: Array = TOWN_RUMORS.get(session.current_town_id, [])
	if rumors.is_empty():
		rumors = ["（这座城邦还没有流传开的消息。）"]
	for rumor in rumors:
		var lbl := Label.new()
		lbl.name = "Rumor_" + str(rumor.hash())
		lbl.text = "· " + str(rumor)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UiTheme.style_label(lbl, 12, UiTheme.TEXT)
		_rumor_box.add_child(lbl)
	var divider := UiBuilder.add_label(_rumor_box, "—— 他城受理的委托 ——", 11, UiTheme.MUTED)
	divider.name = "OtherTownDivider"
	var other_count := 0
	for tpl in session.quest_templates:
		var quest_id := String(tpl.id)
		var rt: Dictionary = st.quest_states.get(quest_id, {})
		if not rt.is_empty():
			continue
		var in_town: bool = (town_quests as Array).has(StringName(quest_id))
		if in_town:
			continue
		other_count += 1
		var line := Label.new()
		line.name = "OtherTownQuest_" + quest_id
		line.text = "· %s（受理于他处）" % str(tpl.title)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UiTheme.style_label(line, 12, UiTheme.MUTED)
		_rumor_box.add_child(line)
	if other_count == 0:
		var none := UiBuilder.add_label(_rumor_box, "（本轮回没有搁置在他城的委托。）", 11, UiTheme.MUTED)
		none.name = "OtherTownEmptyHint"


func _refresh_gate_panel(st: CycleStateData) -> void:
	if _gate_hint_label == null:
		return
	if session.battle_session_active:
		_gate_hint_label.text = "迷宫中有未结束的战斗，可直接返回战场。"
	elif session.expedition_active:
		_gate_hint_label.text = "当前远征仍在进行（节点 %d），返回迷宫继续推进。" % session.current_node
	else:
		_gate_hint_label.text = "下一座城邦需要沿官道行进；轮回第 %d 天 / 时限 %d 天。" % [
			st.current_day, st.doom_day_limit
		]


func _on_toggle_folded_quests() -> void:
	_fold_open = not _fold_open
	refresh()


func _on_toggle_more() -> void:
	_more_open = not _more_open
	_more_box.visible = _more_open
	for child in _more_box.get_children():
		(child as Control).visible = _more_open
	_more_toggle.text = "更多 ▴" if _more_open else "更多 ▾"


func _on_toggle_sound() -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am == null:
		return
	var muted := bool(am.call("toggle_mute"))
	_sound_button.text = "音效：关" if muted else "音效：开"
	# Keep the global (per-screen) mute toggle's label in sync with this one.
	var global_btn := get_node_or_null("../MuteButton") as Button
	if global_btn != null:
		global_btn.text = "音效: 关" if muted else "音效: 开"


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
	var unit := _mingyue_unit()
	if unit.is_empty():
		return "溟月未随行 · 汤勺光效：熄灭"
	var weapon := {}
	var comp := load(MINGYUE_COMPANION_PATH) as CompanionData
	if comp != null:
		weapon = comp.weapon
	var glow_min := int(weapon.get("glow_min_supplies", TideResonanceSystem.SUPPLY_SUFFICIENT_THRESHOLD))
	if int(unit.get("tide_weak_rounds", 0)) > 0 or bool(unit.get("tide_apology_state", false)):
		return "汤勺光效：熄灭（抱勺认错）"
	if session.get_supplies() >= glow_min:
		return "汤勺光效：充盈"
	if session.get_supplies() <= TideResonanceSystem.SUPPLY_LOW_THRESHOLD:
		return "汤勺光效：熄灭"
	return "汤勺光效：微光"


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
	if _town_map != null:
		_town_map.set_town(session.current_town_id)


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


# ---------- V4-24: town map interaction ----------

func _building_def(building_id: StringName) -> Dictionary:
	for def in TownMap.BUILDINGS:
		if def["id"] == building_id:
			return def
	return {}


func _on_building_clicked(building_id: StringName) -> void:
	_pending_building = building_id
	_town_map.walk_to_building(building_id)


func _on_walker_arrived() -> void:
	if _pending_building == &"" or _door_pause_active:
		return
	_door_pause_active = true
	# Spec: pause ~0.2s at the door, then open the building panel.
	await get_tree().create_timer(DOOR_PAUSE_SECONDS).timeout
	_door_pause_active = false
	if _pending_building != &"":
		_open_building_panel(_pending_building)


func _open_building_panel(building_id: StringName) -> void:
	_apply_selected_building(building_id, true)


func _apply_selected_building(building_id: StringName, refresh_after: bool) -> void:
	var def := _building_def(building_id)
	if def.is_empty():
		return
	if _selected_building != building_id and _town_map != null:
		_town_map.highlight_building(_selected_building, false)
	_selected_building = building_id
	_panel_title.text = str(def.get("label", building_id))
	_panel_desc.text = str(def.get("desc", ""))
	for id in _building_panels:
		var panel := _building_panels[id] as Control
		_set_panel_visible(panel, id == building_id)
	if _town_map != null:
		_town_map.highlight_building(building_id, true)
	if refresh_after:
		refresh()


## Hide/show a building panel together with every descendant control. Hidden
## container children otherwise keep stale rects (autowrap labels collapse to
## 1px wide and report absurd heights in the 1280x720 layout checkers).
func _set_panel_visible(panel: Control, vis: bool) -> void:
	panel.visible = vis
	for child in panel.get_children():
		if child is Control:
			_set_panel_visible(child as Control, vis)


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
