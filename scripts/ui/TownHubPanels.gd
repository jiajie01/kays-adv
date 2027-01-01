class_name TownHubPanels
extends RefCounted

## V4-28: the six building panels and their live content split out of TownHub
## (which had grown to one 1283-line script). Owns the quest board, facility
## upgrades, market rows, inn supply shop, rumor board and gate hint.
## Presentation only: state reads go through GameState / QuestManager /
## FacilitySystem / ItemCatalog, and the Meta / Cycle-Local split is untouched.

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

var host: Control

var panel_stack: VBoxContainer
var panels: Dictionary = {}   # StringName -> VBoxContainer
var quest_box: VBoxContainer
var fold_toggle: Button
var cycle_goal_label: Label
var facility_box: VBoxContainer
var market_box: HBoxContainer
var market_title_label: Label
var supply_shop_box: VBoxContainer
var rumor_box: VBoxContainer
var gate_hint_label: Label
var sanitarium_card: Label
var church_bond_label: Label
var church_upgrade_button: Button
var inn_supply_status: Label
var mingyue_bubble: Label
var quest_rows: Array[HBoxContainer] = []
var quest_row_visible: Array[bool] = []
var fold_open: bool = false
var fold_toggle_should_show: bool = false


func build(p_host: Control, p_panel_stack: VBoxContainer) -> void:
	host = p_host
	panel_stack = p_panel_stack
	panels[&"guild"] = _build_guild_panel()
	panels[&"church"] = _build_church_panel()
	panels[&"inn"] = _build_inn_panel()
	panels[&"shop"] = _build_shop_panel()
	panels[&"house"] = _build_house_panel()
	panels[&"gate"] = _build_gate_panel()


## V4-28: legacy `_name` fields stay readable through TownHub._get(). The map is
## rebuilt per lookup so widgets replaced during refresh() (the market title,
## the fold toggle state) never go stale.
func get_legacy(name: String) -> Variant:
	return _legacy_fields().get(name, null)


func _legacy_fields() -> Dictionary:
	return {
		"_panel_stack": panel_stack,
		"_building_panels": panels,
		"_quest_box": quest_box,
		"_fold_toggle": fold_toggle,
		"_fold_open": fold_open,
		"_fold_toggle_should_show": fold_toggle_should_show,
		"_cycle_goal_label": cycle_goal_label,
		"_facility_box": facility_box,
		"_market_box": market_box,
		"_market_title_label": market_title_label,
		"_supply_shop_box": supply_shop_box,
		"_rumor_box": rumor_box,
		"_gate_hint_label": gate_hint_label,
		"_sanitarium_card": sanitarium_card,
		"_church_bond_label": church_bond_label,
		"_church_upgrade_btn": church_upgrade_button,
		"_inn_supply_status": inn_supply_status,
		"_mingyue_bubble": mingyue_bubble,
		"_quest_rows": quest_rows,
		"_quest_row_visible": quest_row_visible,
	}


# ---------- construction ----------

func _build_guild_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelGuild"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	panel_stack.add_child(panel)
	var quest_section := UiTheme.make_section(panel, "委托板（接取后按天数倒计时演化）", UiTheme.CYAN)
	fold_toggle = UiBuilder.add_button(quest_section, "", Callable(host, "_on_toggle_folded_quests"), "normal")
	fold_toggle.name = "FoldedQuestsToggle"
	fold_toggle.visible = false
	quest_box = VBoxContainer.new()
	quest_box.add_theme_constant_override("separation", 2)
	quest_section.add_child(quest_box)
	var goal := UiBuilder.add_label(panel, "", 11, UiTheme.MUTED)
	goal.name = "CycleGoalLabel"
	cycle_goal_label = goal
	return panel


func _build_church_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelChurch"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	panel_stack.add_child(panel)
	var section := UiTheme.make_section(panel, "疗养院（降压 · 恢复 · 祈祷）", UiTheme.CYAN)
	var card := Label.new()
	card.name = "SanitariumCard"
	card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiTheme.style_label(card, 12, UiTheme.TEXT)
	section.add_child(card)
	sanitarium_card = card
	var pray := Label.new()
	pray.name = "PrayHint"
	pray.text = "祈祷：灯下默祷一分钟，全队压力 -0（疗养院升级后营地降压更强）。出发前的羁绊事件会在营火发生。"
	pray.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiTheme.style_label(pray, 11, UiTheme.MUTED)
	section.add_child(pray)
	var bond := UiBuilder.add_label(panel, "", 11, UiTheme.CYAN)
	bond.name = "ChurchBondLabel"
	church_bond_label = bond
	var up_btn := UiBuilder.add_button(panel, "升级疗养院", Callable(host, "_on_upgrade_facility").bind(&"sanitarium"), "primary")
	up_btn.name = "ChurchUpgradeButton"
	church_upgrade_button = up_btn
	return panel


func _build_inn_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelInn"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	panel_stack.add_child(panel)
	var section := UiTheme.make_section(panel, "休整与干粮补给", UiTheme.GREEN)
	var rest_btn := UiBuilder.add_button(section, "休整一天（推进一天）", Callable(host, "_on_advance_day"), "ally")
	rest_btn.name = "InnRestButton"
	var supply_status := UiBuilder.add_label(section, "", 12, UiTheme.GREEN)
	supply_status.name = "InnSupplyStatus"
	inn_supply_status = supply_status
	var shop_title := UiBuilder.add_label(section, "干粮补给（当日限购）", 12, UiTheme.GOLD)
	shop_title.name = "InnSupplyShopTitle"
	supply_shop_box = VBoxContainer.new()
	supply_shop_box.name = "SupplyShopBox"
	supply_shop_box.add_theme_constant_override("separation", 2)
	section.add_child(supply_shop_box)
	var bubble_panel := PanelContainer.new()
	bubble_panel.name = "MingyueBubble"
	bubble_panel.add_theme_stylebox_override("panel", UiTheme.town_bubble_box())
	mingyue_bubble = Label.new()
	mingyue_bubble.name = "MingyueBubbleLabel"
	mingyue_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiTheme.style_label(mingyue_bubble, 12, UiTheme.CYAN)
	bubble_panel.add_child(mingyue_bubble)
	section.add_child(bubble_panel)
	return panel


func _build_shop_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelShop"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	panel_stack.add_child(panel)
	var facility_section := UiTheme.make_section(panel, "设施升级", UiTheme.PURPLE)
	facility_box = VBoxContainer.new()
	facility_box.add_theme_constant_override("separation", 3)
	facility_section.add_child(facility_box)
	var market_section := UiTheme.make_section(panel, "市集", UiTheme.GOLD)
	market_box = HBoxContainer.new()
	market_box.name = "MarketBox"
	market_box.add_theme_constant_override("separation", 6)
	market_section.add_child(market_box)
	return panel


func _build_house_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelHouse"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	panel_stack.add_child(panel)
	var section := UiTheme.make_section(panel, "城邦传闻 · 他城受理情报", UiTheme.TEXT)
	rumor_box = VBoxContainer.new()
	rumor_box.name = "RumorBox"
	rumor_box.add_theme_constant_override("separation", 2)
	section.add_child(rumor_box)
	return panel


func _build_gate_panel() -> VBoxContainer:
	var panel := VBoxContainer.new()
	panel.name = "PanelGate"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 4)
	panel_stack.add_child(panel)
	var section := UiTheme.make_section(panel, "城门 · 驿站路牌", UiTheme.RED)
	UiBuilder.add_button(section, "出发森林（进入迷宫）", Callable(host, "_on_enter_dungeon"), "primary")
	UiBuilder.add_button(section, "返回迷宫", Callable(host, "_on_resume_explore"), "craft")
	UiBuilder.add_button(section, "轮回结算", Callable(host, "_on_cycle_summary"), "danger")
	gate_hint_label = UiBuilder.add_label(section, "", 11, UiTheme.MUTED)
	gate_hint_label.name = "GateHintLabel"
	return panel


# ---------- live content ----------

## Rebuilds the quest board; returns whether any locally acceptable quest exists
## and whether the board carries a completed row (drives the guild badge).
func refresh_quest_board(p_session: GameSession, st: CycleStateData, town_quests: Array) -> Dictionary:
	var hidden_count := 0
	var other_town_count := 0
	var locked_count := 0
	var can_accept_any := false
	var completed_any := false
	var rows: Array[HBoxContainer] = []
	UiBuilder.clear_children(quest_box)
	for tpl in p_session.quest_templates:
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
		UiTheme.style_label(line, 13, status_color(status))
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(line)
		var btn := UiBuilder.add_button(row, "接取" if (can_accept and in_town) else ("他城" if not in_town else "锁定"),
			Callable(host, "_on_accept_quest").bind(tpl.id), "primary")
		btn.disabled = not can_accept or not in_town
		# V4-23: the board defaults to locally acceptable / in-progress cards;
		# other-town and locked rows fold behind the toggle (active rows stay out).
		# Children are hidden too: layout checkers only consult each control's own
		# visible flag, so a hidden row's children must not stay "visible".
		if rt.is_empty() and (not in_town or not can_accept):
			set_row_visible(row, fold_open)
			hidden_count += 1
			if not in_town:
				other_town_count += 1
			else:
				locked_count += 1
		else:
			set_row_visible(row, true)
		if can_accept and in_town:
			can_accept_any = true
		if status == "completed":
			completed_any = true
		rows.append(row)
		quest_box.add_child(row)
	quest_rows = rows
	quest_row_visible.clear()
	for r in rows:
		quest_row_visible.append(r.visible)
	fold_toggle_should_show = hidden_count > 0
	fold_toggle.visible = fold_toggle_should_show
	if hidden_count > 0:
		if locked_count == 0:
			fold_toggle.text = ("收起他城受理 ▴" if fold_open else "他城受理（%d）▾") % hidden_count
		else:
			fold_toggle.text = ("收起更多委托 ▴" if fold_open else "更多委托（%d）▾") % hidden_count
		fold_toggle.tooltip_text = "展开/折叠暂不可在本城接取的委托（他城受理 %d · 未解锁 %d）" % [other_town_count, locked_count]

	if cycle_goal_label != null:
		cycle_goal_label.text = "当前轮回目标：第 %d 轮回时限 %d 天，已推进 %d 天；完成委托与讨伐累积声望。" % [
			st.cycle_number, st.doom_day_limit, st.current_day
		]
	return {"can_accept_any": can_accept_any, "completed_any": completed_any}


## Rebuilds the facility upgrade rows; returns true when any upgrade is affordable.
func refresh_facilities(st: CycleStateData) -> bool:
	UiBuilder.clear_children(facility_box)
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
		var up_btn := UiBuilder.add_button(row, "升级" if cost > 0 else "满级", Callable(host, "_on_upgrade_facility").bind(facility_id))
		up_btn.disabled = not FacilitySystem.can_upgrade(st, facility_id)
		if not up_btn.disabled:
			upgrade_any = true
		facility_box.add_child(row)
	return upgrade_any


func refresh_church(st: CycleStateData, tide_hint: String) -> void:
	if sanitarium_card != null:
		var def: Dictionary = FacilitySystem.get_definition(&"sanitarium")
		var level := FacilitySystem.get_level(st, &"sanitarium")
		sanitarium_card.text = "%s Lv.%d\n%s\n营火休整时按等级提高回血与压力释放。" % [
			str(def.get("name", "疗养院")), level, FacilitySystem.describe_bonus(&"sanitarium", level)
		]
	if church_bond_label != null:
		church_bond_label.text = tide_hint if tide_hint != "" else "（溟月未随行，无潮汐共鸣提示）"
	if church_upgrade_button != null:
		church_upgrade_button.disabled = not FacilitySystem.can_upgrade(st, &"sanitarium")
		church_upgrade_button.text = "升级疗养院 %d金" % FacilitySystem.get_upgrade_cost(st, &"sanitarium")


func refresh_inn(p_session: GameSession, st: CycleStateData) -> void:
	if inn_supply_status != null:
		inn_supply_status.text = "补给储备：%d（迷宫与技能消耗；低于 %d 时溟月汤勺熄灭）" % [
			p_session.get_supplies(), TideResonanceSystem.SUPPLY_LOW_THRESHOLD
		]
	UiBuilder.clear_children(supply_shop_box)
	var town_id: StringName = p_session.current_town_id
	var offers := ItemCatalog.market_stock_for(town_id)
	var supply_offers := 0
	for offer in offers:
		if int(offer.get("supplies_bonus", 0)) <= 0:
			continue
		supply_offers += 1
		var offer_id := StringName(str(offer.get("id", "")))
		var price := int(offer.get("price", 0))
		var remaining := ItemCatalog.market_remaining(offer_id, p_session)
		var text := "购买·%s %d金（+%d 补给） 余%d" % [
			str(offer.get("short_name", offer.get("name", offer_id))),
			price, int(offer.get("supplies_bonus", 0)), remaining,
		]
		var btn := UiBuilder.add_button(supply_shop_box, text, Callable(host, "_on_buy_market_offer").bind(offer_id), "ally")
		btn.name = "InnBuy_" + str(offer_id)
		btn.set_meta("offer_id", offer_id)
		UiTheme.style_button(btn, "ally", 12)
		btn.disabled = int(st.gold) < price or remaining <= 0
	if supply_offers == 0:
		var empty := UiBuilder.add_label(supply_shop_box, "当前城邦没有干粮补给品（去商店看看）。", 11, UiTheme.MUTED)
		empty.name = "InnSupplyEmptyHint"


func refresh_house(p_session: GameSession, st: CycleStateData, town_quests: Array) -> void:
	UiBuilder.clear_children(rumor_box)
	var rumors: Array = TOWN_RUMORS.get(p_session.current_town_id, [])
	if rumors.is_empty():
		rumors = ["（这座城邦还没有流传开的消息。）"]
	for rumor in rumors:
		var lbl := Label.new()
		lbl.name = "Rumor_" + str(rumor.hash())
		lbl.text = "· " + str(rumor)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UiTheme.style_label(lbl, 12, UiTheme.TEXT)
		rumor_box.add_child(lbl)
	var divider := UiBuilder.add_label(rumor_box, "—— 他城受理的委托 ——", 11, UiTheme.MUTED)
	divider.name = "OtherTownDivider"
	var other_count := 0
	for tpl in p_session.quest_templates:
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
		rumor_box.add_child(line)
	if other_count == 0:
		var none := UiBuilder.add_label(rumor_box, "（本轮回没有搁置在他城的委托。）", 11, UiTheme.MUTED)
		none.name = "OtherTownEmptyHint"


func refresh_gate(p_session: GameSession, st: CycleStateData) -> void:
	if gate_hint_label == null:
		return
	if p_session.battle_session_active:
		gate_hint_label.text = "迷宫中有未结束的战斗，可直接返回战场。"
	elif p_session.expedition_active:
		gate_hint_label.text = "当前远征仍在进行（节点 %d），返回迷宫继续推进。" % p_session.current_node
	else:
		gate_hint_label.text = "下一座城邦需要沿官道行进；轮回第 %d 天 / 时限 %d 天。" % [
			st.current_day, st.doom_day_limit
		]


func refresh_market(p_session: GameSession, st: CycleStateData) -> void:
	if market_box == null:
		return
	for child in market_box.get_children():
		market_box.remove_child(child)
		child.queue_free()
	market_title_label = null
	if p_session == null:
		return
	var town_id: StringName = p_session.current_town_id
	var offers := ItemCatalog.market_stock_for(town_id)
	var title_text := str(RouteTemplates.town_info(town_id).get("market_title", ""))
	if title_text.is_empty():
		title_text = "城邦市集"

	market_title_label = Label.new()
	market_title_label.name = "MarketTitle"
	market_title_label.text = title_text
	market_title_label.custom_minimum_size = Vector2(128, 0)
	market_title_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	market_title_label.clip_text = true
	UiTheme.style_label(market_title_label, 13, UiTheme.GOLD)
	market_box.add_child(market_title_label)

	if offers.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "当前城邦暂无专属市集（仅注册城邦开放整备）"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		empty_lbl.clip_text = true
		empty_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiTheme.style_label(empty_lbl, 12, UiTheme.MUTED)
		market_box.add_child(empty_lbl)
		return

	for offer in offers:
		var offer_id := StringName(str(offer.get("id", "")))
		var price := int(offer.get("price", 0))
		var limit := maxi(0, int(offer.get("limit_per_cycle", 0)))
		var remaining := ItemCatalog.market_remaining(offer_id, p_session)
		var text := "购买·%s %d金 %s 余%d" % [
			str(offer.get("short_name", offer.get("name", offer_id))),
			price,
			str(offer.get("short_effect", "")),
			remaining,
		]
		var kind := "ally" if town_id == &"city_a" else "primary"
		var btn := UiBuilder.add_button(market_box, text, Callable(host, "_on_buy_market_offer").bind(offer_id), kind)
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
			limit, p_session.market_bought_count(offer_id), remaining,
		]
		btn.disabled = st == null or int(st.gold) < price or remaining <= 0 or p_session.current_town_id != town_id


# ---------- helpers ----------

static func status_color(status: String) -> Color:
	if status == "completed":
		return UiTheme.GREEN
	if status == "active":
		return UiTheme.GOLD
	if status == "未解锁":
		return UiTheme.MUTED
	return UiTheme.TEXT


static func set_row_visible(row: HBoxContainer, vis: bool) -> void:
	row.visible = vis
	for child in row.get_children():
		(child as Control).visible = vis
