extends Control

signal navigate(screen_id: StringName)

var session: GameSession
var _meta_label: Label
var _local_label: Label
var _log_label: Label


func _ready() -> void:
	var root := UiBuilder.make_root(self, 8)

	var header := UiTheme.make_header(root, "轮回结算 · 继承隔离", UiTheme.GOLD, 19)
	header.get_child(0).text = "轮回结算 · 继承隔离"

	var meta_section := UiTheme.make_section(root, "跨轮回继承（Meta，不清空）", UiTheme.CYAN)
	_meta_label = UiBuilder.add_label(meta_section, "", 14, UiTheme.CYAN)

	var local_section := UiTheme.make_section(root, "当前轮回（Cycle Local，重置）", UiTheme.GOLD)
	_local_label = UiBuilder.add_label(local_section, "", 14, UiTheme.GOLD)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	UiBuilder.add_button(actions, "开启下一轮轮回", Callable(self, "_on_start_next_cycle"), "primary")
	UiBuilder.add_button(actions, "返回据点", Callable(self, "_on_back"), "ally")
	root.add_child(actions)

	var log_section := UiTheme.make_section(root, "轮回记录", UiTheme.PURPLE)
	_log_label = UiBuilder.add_label(log_section, "", 13)
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# V4-09: header + 6 entries is the tail cap; keep the strip inside 720px.
	_log_label.max_lines_visible = 7
	refresh()


func refresh() -> void:
	if session == null:
		return
	var st: CycleStateData = GameState.get_cycle_state()
	# V4-10 (O-05): show cumulative legacy progress instead of a bare token count so a
	# cycle that converts < 1 token reads as progress (e.g. 10/20), not as "lost".
	var plan := FacilitySystem.compute_reputation_inheritance(st)
	var per_token := int(plan["rep_per_token"])
	_meta_label.text = "跨轮回继承（不清空）：轮回 %d / 建筑 %s / 羁绊 %s / 永久旗标 %s / 遗产代币 %d（累计进度 %d/%d）/ 遗物 %s" % [
		st.cycle_number, str(st.building_levels), str(st.hero_bond_levels),
		str(st.permanent_flags), st.legacy_tokens, int(plan["progress_before"]), per_token,
		str(st.carried_item_ids)
	]
	_local_label.text = "当前轮回（重置）：第 %d 天 / 金币 %d / 声望 %d（按 %d%% 折算 %d，累加进度 %d/%d → 本轮 +%d 遗产代币，结算后进度 %d/%d）/ 世界旗标 %s / 委托 %d 项 / 胜场 %d / 撤退 %d / 消耗品 %d" % [
		st.current_day, st.gold, st.reputation, int(round(float(plan["rate"]) * 100.0)),
		int(plan["inherited_reputation"]), int(plan["progress_before"]), per_token,
		int(plan["legacy_gain"]), int(plan["progress_after"]), per_token,
		str(st.world_flags), st.quest_states.size(), session.battles_won, session.retreats,
		session.inventory_ids.size()
	]
	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 6))
	_log_label.text = "记录：\n" + "\n".join(tail)


func _on_start_next_cycle() -> void:
	# V3-06: convert cycle reputation into permanent legacy_tokens before reset
	# (CycleManager itself keeps legacy_tokens untouched and resets reputation/gold).
	var cur_state := GameState.get_cycle_state()
	# V4-10 (O-05): plan carries the cumulative progress ledger (before/after, +tokens).
	var plan := FacilitySystem.compute_reputation_inheritance(cur_state)
	var gain := FacilitySystem.settle_reputation_inheritance(cur_state)
	var per_token := int(plan["rep_per_token"])
	var next_state := CycleManager.start_next_cycle()
	if next_state != null:
		session.current_node = -1
		session.expedition_active = false
		session.battle_session_active = false
		session.pending_boss_id = &""
		session.pending_encounter_id = &""
		session.reset_economy_for_cycle(next_state.cycle_number)
		# V4-08: consumables are Cycle Local; relics in carried_item_ids stay Meta.
		session.inventory_ids.clear()
		session.select_route(next_state, true)
		# V4-01: Meta bond persists across cycles; Cycle Local weak/apology states reset.
		TideResonanceSystem.ensure_meta(next_state)
		TideResonanceSystem.reset_cycle_local(session.roster)
		session.apply_job_talents(next_state, false)
		# V4-09: Cycle Local party state (HP / CP / stress) resets on a new cycle.
		session.reset_roster_for_new_cycle()
		session.light_system = LightSystem.new(LightSystem.MAX_LIGHT, GameSession.STARTING_SUPPLIES)
		session.log_event("遗产结算：声望 %d 按 %d%% 折算 %d，累计进度 %d/%d → +%d 遗产代币（进度余 %d/%d）；进入第 %d 轮回，天数与委托已重置。" % [
			int(plan["reputation"]), int(round(float(plan["rate"]) * 100.0)), int(plan["inherited_reputation"]),
			int(plan["progress_before"]), per_token, gain, int(plan["progress_after"]), per_token,
			next_state.cycle_number
		])
	navigate.emit(&"town")


func _on_back() -> void:
	navigate.emit(&"town")
