extends Control

signal navigate(screen_id: StringName)
signal save_requested
signal load_requested

const AMBUSH_BASE_CHANCE: float = 0.3
## V4-02: light-caused camp ambush pulls this encounter from data/encounters/encounters.json.
const AMBUSH_ENCOUNTER_ID: StringName = &"crag_skirmishers"

var session: GameSession
var _status_label: Label
var _corridor_label: Label
var _log_label: Label
var _camp_button: Button
var _continue_battle_button: Button
var _load_button: Button
var _rng: RandomNumberGenerator = null
var _route_box: HBoxContainer
var _light_bar: ProgressBar
var _risk_label: Label
var _party_strip: PartySpriteStrip


func _ready() -> void:
	var root := UiBuilder.make_root(self, 8)

	var header := UiTheme.make_header(root, "迷宫走廊 · 光暗与路线", UiTheme.GOLD, 19)
	_status_label = header.get_child(0)
	_party_strip = PartySpriteStrip.attach_to_header(self, header)

	var route_section := UiTheme.make_section(root, "节点路线图", UiTheme.CYAN)
	_corridor_label = UiBuilder.add_label(route_section, "", 14, UiTheme.MUTED)
	_route_box = HBoxContainer.new()
	_route_box.add_theme_constant_override("separation", 6)
	route_section.add_child(_route_box)

	var light_section := UiTheme.make_section(root, "光照与遇敌风险", UiTheme.PURPLE)
	_light_bar = UiTheme.make_hp_bar(light_section, 1.0, true)
	_risk_label = UiBuilder.add_label(light_section, "", 13, UiTheme.MUTED)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	UiBuilder.add_button(actions, "前进（消耗光照与 1 天）", Callable(self, "_on_advance"), "primary")
	UiBuilder.add_button(actions, "点火把（-1 补给 / +25 光照）", Callable(self, "_on_torch"), "ally")
	_camp_button = UiBuilder.add_button(actions, "营地休整", Callable(self, "_on_camp"), "craft")
	UiBuilder.add_button(actions, "撤退（损失 20% 本趟收益）", Callable(self, "_on_retreat"), "danger")
	_continue_battle_button = UiBuilder.add_button(actions, "继续战斗", Callable(self, "_on_continue_battle"), "craft")
	_continue_battle_button.name = "ContinueBattleButton"
	UiBuilder.add_button(actions, "返回据点", Callable(self, "_on_back_town"), "normal")
	var save_btn := UiBuilder.add_button(actions, "保存进度", Callable(self, "_on_save_game"), "normal")
	save_btn.name = "SaveButton"
	_load_button = UiBuilder.add_button(actions, "读取进度", Callable(self, "_on_load_game"), "normal")
	_load_button.name = "LoadButton"
	root.add_child(actions)

	var log_section := UiTheme.make_section(root, "探索记录", UiTheme.GOLD)
	_log_label = UiBuilder.add_label(log_section, "", 13)
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	refresh()


func refresh() -> void:
	if session == null:
		return
	var ls: LightSystem = session.light_system
	var mods: Dictionary = ls.get_modifiers()
	_status_label.text = "迷宫走廊 · 第 %d 天 / 光照 %d (%s) / 补给 %d / 火把 %s / 遇敌×%.2f" % [
		int(GameState.get_cycle_state().current_day),
		ls.light,
		str(mods["tier"]),
		ls.supplies,
		"已点燃" if ls.torch_lit else "未点燃",
		float(mods["encounter_rate_mult"]),
	]
	var parts: Array[String] = []
	for i in range(session.dungeon_nodes.size()):
		var node: Dictionary = session.dungeon_nodes[i]
		var mark := "▶" if i == session.current_node else "·"
		parts.append("%s%d:%s" % [mark, i + 1, str(node["label"])])
	_corridor_label.text = "节点路线：" + "  ".join(parts)
	_refresh_route_cards()
	_light_bar.value = clampf(float(ls.light) / float(LightSystem.MAX_LIGHT), 0.0, 1.0) * 100.0
	UiTheme.style_progress(_light_bar,
		UiTheme.GREEN if str(mods["tier"]) == "bright" else (UiTheme.GOLD if str(mods["tier"]) == "dim" else UiTheme.RED))
	_risk_label.text = "光照 %d / %d · 档位 %s · 遇敌倍率 ×%.2f · 火把 %s" % [
		ls.light, LightSystem.MAX_LIGHT, str(mods["tier"]),
		float(mods["encounter_rate_mult"]),
		"已点燃" if ls.torch_lit else "未点燃",
	]
	if _party_strip != null:
		_party_strip.refresh_from_roster(session.roster)
	_camp_button.disabled = not session.camp_resolver.can_camp(session.current_node_info()["kind"])
	if _continue_battle_button != null:
		_continue_battle_button.disabled = not session.battle_session_active
	if _load_button != null:
		_load_button.disabled = not SaveManager.has_save()

	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 6))
	_log_label.text = "记录：\n" + "\n".join(tail)


## O-01: visual route cards with current/visited/upcoming accents.
func _refresh_route_cards() -> void:
	if _route_box == null:
		return
	UiBuilder.clear_children(_route_box)
	for i in range(session.dungeon_nodes.size()):
		var node: Dictionary = session.dungeon_nodes[i]
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var is_current := i == session.current_node
		var is_visited := i < session.current_node
		var accent := UiTheme.GOLD if is_current else (UiTheme.MUTED if is_visited else UiTheme.CYAN)
		card.add_theme_stylebox_override("panel", UiTheme.make_style(
			UiTheme.PANEL_ALT if is_current else UiTheme.PANEL_DARK,
			accent, 2 if is_current else 1, 7, 5
		))
		var lbl := UiBuilder.add_label(card, "%s%d·%s" % [
			"▶" if is_current else ("✓" if is_visited else "○"), i + 1, str(node["label"])
		], 12, accent)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_route_box.add_child(card)


func _on_advance() -> void:
	session.expedition_active = true
	var step := session.light_system.advance_step(true)
	session.set_supplies(int(step["supplies"]))
	GameState.advance_days(1)
	session.current_node += 1
	session.log_event("前进至节点 %d，光照 %d（%s）。" % [
		session.current_node + 1, int(step["light"]), str(step["modifiers"]["tier"])
	])

	if session.current_node >= session.dungeon_nodes.size():
		session.expedition_active = false
		session.log_event("走出迷宫，返回据点。")
		navigate.emit(&"town")
		return

	match session.current_node_info()["kind"]:
		&"battle":
			session.pending_boss_id = &""
			session.pending_encounter_id = StringName(str(session.current_node_info().get("encounter_id", "")))
			session.battle_session_active = false
			session.log_event("遭遇敌军，进入战斗。")
			navigate.emit(&"battle")
		&"boss":
			session.pending_boss_id = &"boss_abyss_warden"
			session.pending_encounter_id = &""
			session.battle_session_active = false
			session.log_event("抵达迷宫深处，终末守望者苏醒！")
			navigate.emit(&"battle")
		&"camp":
			# O-04: low light raises the encounter rate; stepping into the camp node
			# can trigger an ambush battle before the party gets to rest.
			if _roll_ambush(AMBUSH_BASE_CHANCE):
				session.pending_boss_id = &""
				session.pending_encounter_id = AMBUSH_ENCOUNTER_ID
				session.battle_session_active = false
				session.log_event("昏暗光线下在营地附近遭遇伏击（遇敌 ×%.2f）！" % float(session.light_system.get_modifiers()["encounter_rate_mult"]))
				navigate.emit(&"battle")
				return
			session.log_event("抵达营火节点，可生火休整。")
		&"treasure":
			var gold := session.claim_treasure_gold(session.current_node, int(GameState.get_cycle_state().cycle_number))
			GameState.get_cycle_state().gold += gold
			if gold > 0:
				session.log_event("在密室获得 %d 金币（本趟收益累计 %d）。" % [gold, session.run_gold_earned])
			else:
				session.log_event("密室已被搜刮过，没有额外金币。")
		&"exit":
			session.expedition_active = false
			session.log_event("抵达出口，返回据点。")
			navigate.emit(&"town")
	refresh()


## O-04: rolls an ambush against the light-scaled encounter chance (read-only on AT/board).
func _roll_ambush(base_chance: float) -> bool:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()
	return _rng.randf() < session.light_system.get_encounter_chance(base_chance)


## Deterministic seeding hook for headless tests only.
func set_ambush_seed(seed_value: int) -> void:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
	_rng.seed = seed_value


func _on_save_game() -> void:
	save_requested.emit()


func _on_load_game() -> void:
	load_requested.emit()


func _on_continue_battle() -> void:
	if session.battle_session_active:
		navigate.emit(&"battle")


func _on_back_town() -> void:
	navigate.emit(&"town")


func _on_torch() -> void:
	if session.light_system.light_torch():
		session.set_supplies(session.light_system.supplies)
		session.log_event("点燃火把，光照恢复至 %d。" % session.light_system.light)
	else:
		session.log_event("无法点火把（补给不足或光照已满）。")
	refresh()


func _on_camp() -> void:
	if session.camp_resolver.can_camp(session.current_node_info()["kind"]):
		navigate.emit(&"camp")


func _on_retreat() -> void:
	var st: CycleStateData = GameState.get_cycle_state()
	var res := session.apply_retreat_settlement(st)
	session.retreats += 1
	session.log_event("主动撤退：扣除本趟收益 20%% 税款 %d 金币（据点存款不受影响，当前 %d）。" % [
		int(res["tax"]), int(res["gold_after"])
	])
	navigate.emit(&"town")
