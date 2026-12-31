extends Control

signal navigate(screen_id: StringName)

const MINGYUE_COMPANION_PATH := "res://data/skills/companions/hero_2.tres"

var session: GameSession
var _status_label: Label
var _rule_label: Label
var _mode_label: Label
var _dialogue_label: Label
var _hint_label: Label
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
	_mode_label = UiBuilder.add_label(dialogue_section, "", 12, UiTheme.CYAN)
	_dialogue_label = UiBuilder.add_label(dialogue_section, "", 15, UiTheme.GOLD)
	_dialogue_label.max_lines_visible = 5

	var hint_section := UiTheme.make_section(root, "火光形势", UiTheme.RED)
	_hint_label = UiBuilder.add_label(hint_section, "", 13, UiTheme.CYAN)

	var log_section := UiTheme.make_section(root, "营地记录", UiTheme.GOLD)
	_log_label = UiBuilder.add_label(log_section, "", 13)
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# V4-09: header + 5 entries is the tail cap; keep the strip inside 720px.
	_log_label.max_lines_visible = 6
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
	if not _mingyue_member(session.roster).is_empty():
		_rule_label.text += " · " + _weapon_status_hint(session.get_supplies(), _mingyue_is_weak(_mingyue_member(session.roster)))
	_refresh_party_rows()
	if _party_strip != null:
		_party_strip.refresh_from_roster(session.roster)
	# V4-06: dynamic camp dialogue perspective and situation cue.
	if _mode_label != null:
		var mode := CampResolver.dialogue_mode(session.roster)
		_mode_label.text = "对话视角：%s（%d 人）" % [
			CampResolver.dialogue_mode_label(mode), session.roster.size()
		]
	if _hint_label != null:
		_hint_label.text = CampResolver.context_hint(_camp_context())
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


## V4-06: collects structured camp context for the pure CampResolver.context_hint().
func _camp_context() -> Dictionary:
	var ctx := {
		"boss_pending": session.pending_boss_id != &"",
		"evolved_title": "",
		"completed_title": "",
		"urgent_title": "",
		"urgent_days_left": 0,
	}
	var evolve_marker := "危机演化："
	var complete_marker := "委托完成："
	for i in range(session.event_log.size() - 1, -1, -1):
		var line := str(session.event_log[i])
		if str(ctx["evolved_title"]).is_empty() and line.contains(evolve_marker):
			var tail := line.substr(line.find(evolve_marker) + evolve_marker.length())
			var arrow := tail.find(" → ")
			ctx["evolved_title"] = tail.substr(arrow + 3) if arrow >= 0 else tail
		if str(ctx["completed_title"]).is_empty() and line.contains(complete_marker):
			ctx["completed_title"] = line.substr(line.find(complete_marker) + complete_marker.length())
		if not str(ctx["evolved_title"]).is_empty() and not str(ctx["completed_title"]).is_empty():
			break
	var st: CycleStateData = GameState.get_cycle_state()
	if st != null:
		var best_days := 1 << 30
		for key in st.quest_states.keys():
			var entry = st.quest_states[key]
			if not (entry is Dictionary) or String(entry.get("status", "")) != "active":
				continue
			var days_left := int(entry.get("days_left", 0))
			if days_left <= 0 or days_left >= best_days:
				continue
			var qid := StringName(String(entry.get("quest_id", key)))
			best_days = days_left
			ctx["urgent_title"] = QuestManager.get_quest_title(qid)
			ctx["urgent_days_left"] = days_left
	return ctx


## V4-15: optional bond/story context passed into CampResolver.resolve_rest bonuses.
func _rest_narrative_bonuses() -> Dictionary:
	var bonuses := _camp_bonuses()
	var st: CycleStateData = GameState.get_cycle_state()
	var bond_level := 1
	if st != null:
		bond_level = int(st.hero_bond_levels.get("hero_2", 1))
	bonuses["bond_level"] = bond_level
	var story_ctx := _camp_context()
	if st != null:
		story_ctx["cycle_number"] = st.cycle_number
		story_ctx["in_cycle"] = st.cycle_number
		story_ctx["legacy_tokens"] = st.legacy_tokens
		story_ctx["boss_cleared"] = st.world_flags.has(&"abyss_warden_slain")
	story_ctx["supplies_left"] = maxi(0, session.get_supplies() - CampResolver.SUPPLY_COST)
	bonuses["story_context"] = story_ctx
	return bonuses


func _mingyue_weapon() -> Dictionary:
	var comp := load(MINGYUE_COMPANION_PATH) as CompanionData
	if comp != null and not comp.weapon.is_empty():
		return comp.weapon
	return {}


func _mingyue_member(roster: Array) -> Dictionary:
	for unit in roster:
		if unit is Dictionary:
			var d := unit as Dictionary
			if StringName(str(d.get("id", ""))) == TideResonanceSystem.TIDE_HERO_ID \
				or StringName(str(d.get("role", ""))) == TideResonanceSystem.TIDE_ROLE:
				return d
	return {}


func _mingyue_is_weak(unit: Dictionary) -> bool:
	return not unit.is_empty() and (int(unit.get("tide_weak_rounds", 0)) > 0 or bool(unit.get("tide_apology_state", false)))


func _weapon_glow_min() -> int:
	var weapon := _mingyue_weapon()
	return maxi(0, int(weapon.get("glow_min_supplies", TideResonanceSystem.SUPPLY_SUFFICIENT_THRESHOLD)))


func _weapon_status_hint(supplies: int, is_weak: bool) -> String:
	if is_weak:
		return "汤勺光效：熄灭（抱勺认错）"
	if supplies >= _weapon_glow_min():
		return "汤勺光效：充盈"
	if supplies <= TideResonanceSystem.SUPPLY_LOW_THRESHOLD:
		return "汤勺光效：熄灭"
	return "汤勺光效：微光"


func _mingyue_rest_extra_lines(supplies_after: int, before_unit: Dictionary, result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if before_unit.is_empty():
		return out
	var cleared_weak := _mingyue_is_weak(before_unit)
	for entry in result.get("results", []):
		if entry is Dictionary and StringName(str((entry as Dictionary).get("unit_id", ""))) == TideResonanceSystem.TIDE_HERO_ID:
			if bool((entry as Dictionary).get("tide_weak_cleared", false)):
				cleared_weak = true
	if cleared_weak:
		if supplies_after <= TideResonanceSystem.SUPPLY_LOW_THRESHOLD:
			out.append("溟月：「对不起……刚才抱着空勺子慌了神。火边暖过来了，接下来我乖乖听你的节拍。」")
		else:
			out.append("溟月：「呜……抱空勺认错的样子被你看光了。谢谢你没有丢下我，汤勺杖的光又亮起来了。」")
	elif supplies_after >= _weapon_glow_min():
		out.append("溟月：「白饭够够的，你看汤勺杖勺碗里满是蓝潮微光！今晚的热汤也让我来盛吧。」")
	elif supplies_after <= TideResonanceSystem.SUPPLY_LOW_THRESHOLD:
		out.append("溟月：「（抱紧空汤勺缩在火边）白饭快见底了……凯，我们接下来不透支强开，好不好？」")
	return out


func _on_rest() -> void:
	var before_mingyue := _mingyue_member(session.roster).duplicate(true)
	var rng := RandomNumberGenerator.new()
	var result := session.camp_resolver.resolve_rest(
		session.roster, session.get_supplies(), rng, _rest_narrative_bonuses()
	)
	if not bool(result["ok"]):
		_dialogue_label.text = "补给不足，无法生火休整。"
		return

	session.set_supplies(int(result["supplies_left"]))
	GameState.advance_days(int(result["days_spent"]))
	# V4-06: dynamic dialogue pool by party size + role-aware follow-up.
	# Situational hint is rendered in its own "火光形势" section (avoid duplication).
	var dialogue_text := str(result["dialogue"])
	for line in result.get("role_lines", []):
		dialogue_text += "\n" + str(line)
	var line_cap := _dialogue_label.max_lines_visible if _dialogue_label.max_lines_visible > 0 else 5
	for extra_line in _mingyue_rest_extra_lines(session.get_supplies(), before_mingyue, result):
		if dialogue_text.split("\n").size() >= line_cap:
			break
		dialogue_text += "\n" + extra_line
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
