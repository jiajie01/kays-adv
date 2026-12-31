extends Control

signal navigate(screen_id: StringName)

var session: GameSession
var _status_label: Label
var _rule_label: Label
var _dialogue_label: Label
var _log_label: Label
var _party_box: VBoxContainer
var _party_rows: Dictionary = {}
var _party_strip: PartySpriteStrip


func _ready() -> void:
	var root := UiBuilder.make_root(self, 8)

	var header := UiTheme.make_header(root, "营地 · 营火与同伴", UiTheme.GOLD, 19)
	_status_label = header.get_child(0)
	_party_strip = PartySpriteStrip.attach_to_header(self, header)

	var rule_section := UiTheme.make_section(root, "休整规则", UiTheme.CYAN)
	_rule_label = UiBuilder.add_label(rule_section, "", 14, UiTheme.MUTED)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	UiBuilder.add_button(actions, "生火休整", Callable(self, "_on_rest"), "primary")
	UiBuilder.add_button(actions, "返回走廊", Callable(self, "_on_back"), "ally")
	root.add_child(actions)

	var party_section := UiTheme.make_section(root, "小队状态", UiTheme.GREEN)
	_party_box = VBoxContainer.new()
	_party_box.add_theme_constant_override("separation", 3)
	party_section.add_child(_party_box)

	var dialogue_section := UiTheme.make_section(root, "营火对话", UiTheme.PURPLE)
	_dialogue_label = UiBuilder.add_label(dialogue_section, "", 15, UiTheme.GOLD)

	var log_section := UiTheme.make_section(root, "营地记录", UiTheme.GOLD)
	_log_label = UiBuilder.add_label(log_section, "", 13)
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	refresh()


func _camp_bonuses() -> Dictionary:
	var base := FacilitySystem.get_effects(GameState.get_cycle_state())
	if session == null:
		return base
	# V4-01: 溟月在队且补给充足时，营地降压收益略微放大。
	return TideResonanceSystem.camp_bonuses_for(session.roster, session.get_supplies(), base)


func refresh() -> void:
	if session == null:
		return
	_status_label.text = "营地 · 第 %d 天 / 补给 %d / 光照 %d" % [
		int(GameState.get_cycle_state().current_day), session.get_supplies(), session.light_system.light
	]
	var eff := _camp_bonuses()
	var heal_pct := int(round((CampResolver.HEAL_RATIO + float(eff.get("camp_heal_bonus", 0.0))) * 100.0))
	var relief := CampResolver.STRESS_RELIEF + int(eff.get("camp_stress_bonus", 0))
	_rule_label.text = "营地生火（消耗 1 补给与 1 天，全队回复 %d%% 最大 HP、降低 %d 压力）" % [heal_pct, relief]
	var deep_pct := float(eff.get("camp_deep_stress_relief_pct", 0.0))
	if deep_pct > 0.0:
		_rule_label.text += "，深度疗养额外清除剩余压力 %d%%" % int(round(deep_pct * 100.0))
	_refresh_party_rows()
	if _party_strip != null:
		_party_strip.refresh_from_roster(session.roster)
	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 5))
	_log_label.text = "记录：\n" + "\n".join(tail)


## O-01: companion HP/stress gauges in the camp screen.
func _refresh_party_rows() -> void:
	if _party_box == null:
		return
	for hero in session.roster:
		var uid := StringName(str(hero.get("id", "")))
		var row: Dictionary = _party_rows.get(uid, {})
		if row.is_empty():
			var hbox := HBoxContainer.new()
			hbox.add_theme_constant_override("separation", 5)
			var name_label := UiBuilder.add_label(hbox, str(hero.get("name", uid)), 12, UiTheme.CYAN)
			name_label.custom_minimum_size = Vector2(90, 0)
			name_label.size_flags_horizontal = Control.SIZE_FILL
			var bar := UiTheme.make_hp_bar(hbox, 1.0, true)
			var stat_label := UiBuilder.add_label(hbox, "", 11, UiTheme.MUTED)
			stat_label.custom_minimum_size = Vector2(150, 0)
			stat_label.size_flags_horizontal = Control.SIZE_FILL
			_party_box.add_child(hbox)
			row = {"name": name_label, "bar": bar, "stat": stat_label}
			_party_rows[uid] = row
		var hp := int(hero.get("hp", 0))
		var max_hp := maxi(1, int(hero.get("max_hp", 1)))
		row["name"].text = "%s [%s]" % [str(hero.get("name", uid)), str(hero.get("role_label", ""))]
		var weak_suffix := " · 示弱认错" if int(hero.get("tide_weak_rounds", 0)) > 0 else ""
		row["stat"].text = "HP %d/%d · 压 %d%s" % [hp, max_hp, int(hero.get("stress", 0)), weak_suffix]
		var bar: ProgressBar = row["bar"]
		bar.value = clampf(float(hp) / float(max_hp), 0.0, 1.0) * 100.0


func _on_rest() -> void:
	var rng := RandomNumberGenerator.new()
	var result := session.camp_resolver.resolve_rest(
		session.roster, session.get_supplies(), rng, _camp_bonuses()
	)
	if not bool(result["ok"]):
		_dialogue_label.text = "补给不足，无法生火休整。"
		return

	session.set_supplies(int(result["supplies_left"]))
	GameState.advance_days(int(result["days_spent"]))
	var dialogue_text := str(result["dialogue"])
	if TideResonanceSystem.roster_has_tide_sorceress(session.roster):
		if TideResonanceSystem.is_supply_sufficient(session.get_supplies()):
			dialogue_text += "\n溟月：「收到，共鸣频道已经对齐啦～」"
		elif TideResonanceSystem.is_supply_low(session.get_supplies()):
			dialogue_text += "\n溟月：「对不起，白饭不够，潮汐要散掉啦……」"
	_dialogue_label.text = dialogue_text
	var summary: Array[String] = []
	for entry in result["results"]:
		summary.append("%s HP+%d 压力-%d" % [
			str(entry["unit_id"]), int(entry["hp_gain"]), int(entry["stress_relief"])
		])
	session.log_event("营地休整：" + "，".join(summary))
	if TideResonanceSystem.roster_has_tide_sorceress(session.roster):
		var bond_lv := TideResonanceSystem.register_camp_bond(GameState.get_cycle_state())
		session.log_event("溟月在营火旁对齐了共鸣频道，羁绊提升至 Lv.%d。" % bond_lv)
	refresh()


func _on_back() -> void:
	navigate.emit(&"dungeon")
