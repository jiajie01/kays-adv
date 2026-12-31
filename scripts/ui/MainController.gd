extends Control

## Top-level screen router. Owns the session and wires EventBus signals.

signal navigate(screen_id: StringName)

const SCREEN_PATHS: Dictionary = {
	&"town": "res://scenes/town/TownHub.tscn",
	&"dungeon": "res://scenes/dungeon/DungeonMap.tscn",
	&"camp": "res://scenes/dungeon/CampView.tscn",
	&"battle": "res://scenes/battle/BattleScene.tscn",
	&"cycle": "res://scenes/cycle/CycleSummary.tscn",
}

var session: GameSession
var screens: Dictionary = {}
var current_screen_id: StringName = &""


func _ready() -> void:
	session = GameSession.new()
	GameState.reset_cycle_state(1)
	QuestManager.register_quest_templates(session.quest_templates)

	if not EventBus.days_advanced.is_connected(Callable(self, "_on_days_advanced")):
		EventBus.days_advanced.connect(Callable(self, "_on_days_advanced"))
	if not EventBus.battle_ended.is_connected(Callable(self, "_on_battle_ended")):
		EventBus.battle_ended.connect(Callable(self, "_on_battle_ended"))

	_build_screens()
	show_screen(&"town")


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
		add_child(inst)
		inst.visible = false
		screens[id] = inst


func show_screen(id: StringName) -> void:
	if not screens.has(id):
		return
	for key in screens:
		screens[key].visible = (key == id)
	current_screen_id = id
	var active: Control = screens[id]
	if id == &"battle" and active.has_method("reset_battle"):
		active.call("reset_battle")
	elif active.has_method("refresh"):
		active.call("refresh")


func _on_navigate(id: StringName) -> void:
	show_screen(id)


func _on_days_advanced(_days: int) -> void:
	session.log_event("时间推进。")


func _on_battle_ended(result: Dictionary) -> void:
	session.last_battle_result = result
	if bool(result.get("victory", false)):
		session.battles_won += 1
		var completed: Array = QuestManager.report_battle_result(result)
		session.log_event("战斗胜利，获得战利品。")
		for qid in completed:
			session.log_event("委托完成：%s" % QuestManager.get_quest_title(StringName(str(qid))))
	else:
		session.retreats += 1
		session.log_event("战斗失利，小队撤退。")
