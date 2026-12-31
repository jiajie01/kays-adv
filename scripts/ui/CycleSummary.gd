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
	refresh()


func refresh() -> void:
	if session == null:
		return
	var st: CycleStateData = GameState.get_cycle_state()
	_meta_label.text = "跨轮回继承（不清空）：轮回 %d / 建筑 %s / 羁绊 %s / 永久旗标 %s / 遗产 %d" % [
		st.cycle_number, str(st.building_levels), str(st.hero_bond_levels),
		str(st.permanent_flags), st.legacy_tokens
	]
	_local_label.text = "当前轮回（重置）：第 %d 天 / 金币 %d / 声望 %d / 世界旗标 %s / 委托 %d 项 / 胜场 %d / 撤退 %d" % [
		st.current_day, st.gold, st.reputation, str(st.world_flags),
		st.quest_states.size(), session.battles_won, session.retreats
	]
	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 6))
	_log_label.text = "记录：\n" + "\n".join(tail)


func _on_start_next_cycle() -> void:
	var next_state := CycleManager.start_next_cycle()
	if next_state != null:
		session.current_node = 0
		session.light_system = LightSystem.new(LightSystem.MAX_LIGHT, GameSession.STARTING_SUPPLIES)
		session.log_event("进入第 %d 轮回，天数与委托已重置。" % next_state.cycle_number)
	navigate.emit(&"town")


func _on_back() -> void:
	navigate.emit(&"town")
