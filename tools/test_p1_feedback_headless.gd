extends SceneTree

## P1 feedback self-test: T-16 AT hover highlights, T-17 target preview, T-18 hit feedback.

var _passed: int = 0
var _failures: Array[String] = []
var _bus_events: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _assert_true(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _on_bus_event(ev: Dictionary) -> void:
	_bus_events.append(ev)


func _make_feedback_loadout(battle: Control) -> Array[Dictionary]:
	var catalog: Dictionary = battle.get("_skill_catalog")
	return [catalog[&"kai_archer_tether_shot"], catalog[&"breaker_shield_bash"], catalog[&"dawn_judgment_scraft"]]


func _tags_for(battle: Control, uid: StringName) -> Array:
	var raw: Dictionary = battle.get("_hover_at_tags")
	if not raw.has(uid):
		return []
	return raw[uid]


func _run_tests() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame

	var battle: Control = main.get("screens")[&"battle"]
	var board: GridBoard = battle.get("board")
	var at_queue: ATQueue = battle.get("at_queue")
	var unit_states: Dictionary = battle.get("unit_states")
	var at_bar: ATBar = battle.get("_at_bar")
	var cell_views: Dictionary = battle.get("_cell_views")
	var actor_id: StringName = battle.get("active_actor")
	var origin := board.get_unit_cell(actor_id)
	# P1 feedback contract uses a fixed 3-slot loadout (pull / push / S-Craft from remaining Kai skills)
	# regardless of which companion currently acts; P2 tests verify per-hero loadouts.
	battle.set("skills", _make_feedback_loadout(battle))

	var bus: Node = root.get_node_or_null("EventBus")
	if bus != null and not bus.is_connected("combat_event", Callable(self, "_on_bus_event")):
		bus.connect("combat_event", Callable(self, "_on_bus_event"))

	# ---- T-16: hover skill 0 (kai_archer_tether_shot: pull 2 + AT delay 25) ----
	at_queue.begin_cast(&"enemy_2", &"astral_nova_cast", Vector2i(1, 1), 40.0)
	var baseline_order: Array[Dictionary] = at_queue.preview_order(8)
	unit_states[actor_id]["cp"] = 100
	battle.call("_refresh_ui")
	_assert_true(at_bar != null, "ATBar instantiated")

	battle.call("_on_skill_hover", 0)
	battle.call("_on_cell_hover", Vector2i(5, 1))
	await process_frame

	var enemy2_tags: Array = _tags_for(battle, &"enemy_2")
	_assert_true(enemy2_tags.has("DELAY"), "T-16 hover marks AT delay on affected enemy")
	_assert_true(enemy2_tags.has("INTERRUPT"), "T-16 hover marks cast interrupt on casting target")
	_assert_eq(at_queue.preview_order(8), baseline_order, "T-16 hover preview never mutates live AT queue")
	var highlighted: Array[Dictionary] = at_bar.get_highlighted_slots()
	_assert_true(not highlighted.is_empty(), "T-16 AT bar renders highlighted slots")
	var slot_text := " ".join(at_bar.get_slot_texts())
	_assert_true(slot_text.contains("[延迟]"), "T-16 AT bar displays DELAY tag")
	_assert_true(slot_text.contains("[打断]"), "T-16 AT bar displays INTERRUPT tag")

	# Hover an S-Craft (allow_interrupt_queue) -> INSERT tag on actor.
	battle.call("_on_skill_hover", 2)
	await process_frame
	var actor_tags: Array = _tags_for(battle, actor_id)
	_assert_true(actor_tags.has("S-CRAFT"), "T-16 S-Craft hover marks queue insertion")

	battle.call("_on_skill_unhover")
	battle.call("_on_cell_unhover", Vector2i(5, 1))
	await process_frame
	_assert_eq(battle.get("_hover_at_tags").size(), 0, "T-16 unhover clears AT highlights")
	_assert_eq(at_bar.highlight_label.text, "", "T-16 unhover clears AT highlight label")

	# ---- T-17: AoE red ring + push/pull arrow + wall collision estimate ----
	battle.call("_on_skill_hover", 0)
	battle.call("_on_cell_hover", Vector2i(5, 1))
	await process_frame
	var slot0_spec: Dictionary = (battle.get("skills") as Array)[0]
	var expected_aoe: Array[Dictionary] = board.get_aoe_cells(origin, Vector2i(5, 1), StringName(str(slot0_spec.get("shape", &"single"))), int(slot0_spec.get("radius", 1)), CombatResolver.get_facing(unit_states[actor_id]))
	var expected_cells: Array[Vector2i] = []
	for e in expected_aoe:
		expected_cells.append(e["cell"])
	_assert_eq(battle.get("_preview_aoe_cells"), expected_cells, "T-17 AoE cells use GridBoard.get_aoe_cells()")
	_assert_true(str(cell_views[Vector2i(5, 1)].text).begins_with("◎"), "T-17 AoE red ring marker on cell view")
	_assert_true(str(battle.get("_preview_arrow")) != "", "T-17 pull direction arrow rendered")
	var dest: Vector2i = battle.get("_preview_destination")
	_assert_true(dest.x >= 0 and dest != Vector2i(5, 1), "T-17 destination cell estimated")
	_assert_true(str(battle.get("_preview_label").text).contains("拉"), "T-17 pull label shown")

	# Push toward out-of-bounds / wall -> estimated collision damage.
	battle.call("_on_skill_hover", 1)
	battle.call("_on_cell_hover", Vector2i(5, 0))
	await process_frame
	_assert_true(int(battle.get("_preview_wall_damage")) > 0, "T-17 wall impact damage estimated")
	_assert_true(str(battle.get("_preview_label").text).contains("撞墙预估钝击"), "T-17 wall impact hint shown")

	battle.call("_on_skill_unhover")
	battle.call("_on_cell_unhover", Vector2i(5, 0))
	await process_frame
	_assert_eq(battle.get("_preview_label").text, "", "T-17 unhover clears preview label")
	_assert_true(not str(cell_views[Vector2i(5, 0)].text).contains("◎"), "T-17 unhover clears AoE markers")

	# ---- T-18: damage / cast_interrupted hooks -> hitstop, shake, float text, INTERRUPT! ----
	var damage_fx_before: int = int(battle.get("_damage_fx_count"))
	var hitstop_before: int = int(battle.get("_hitstop_count"))
	var shake_before: int = int(battle.get("_shake_count"))
	var bus_before: int = _bus_events.size()

	unit_states[actor_id]["hp"] = int(unit_states[actor_id]["max_hp"])
	battle.call("_on_basic_attack_selected")
	battle.call("_on_cell_pressed", Vector2i(5, 0))
	await process_frame

	_assert_true(int(battle.get("_damage_fx_count")) > damage_fx_before, "T-18 damage event triggers floating damage FX (plus solo enemy follow-up turns)")
	_assert_true(int(battle.get("_hitstop_count")) > hitstop_before, "T-18 damage event triggers hitstop")
	_assert_true(int(battle.get("_shake_count")) > shake_before, "T-18 damage event triggers micro shake")
	_assert_true(_bus_events.size() > bus_before, "T-18 EventBus.combat_event emits damage event")
	var fx_layer: Control = battle.get("_fx_layer")
	var float_texts: Array[String] = []
	for child in fx_layer.get_children():
		if child is Label:
			float_texts.append((child as Label).text)
	_assert_true(float_texts.has("-%d" % int(_bus_events[bus_before].get("amount", -1))), "T-18 floating damage number matches event")

	# Cast interruption: S-Craft stun on a casting enemy.
	battle.call("reset_battle")
	await process_frame
	at_queue = battle.get("at_queue")
	unit_states = battle.get("unit_states")
	actor_id = battle.get("active_actor")
	battle.set("skills", _make_feedback_loadout(battle))
	unit_states[actor_id]["cp"] = 100
	at_queue.begin_cast(&"enemy_2", &"astral_nova_cast", Vector2i(1, 1), 40.0)
	var interrupt_before: int = int(battle.get("_interrupt_fx_count"))
	var bus_interrupt_before := 0
	for ev in _bus_events:
		if StringName(str(ev.get("type", ""))) == &"cast_interrupted":
			bus_interrupt_before += 1
	battle.call("_on_skill_selected", 2)
	battle.call("_on_cell_pressed", Vector2i(5, 1))
	await process_frame
	_assert_eq(int(battle.get("_interrupt_fx_count")), interrupt_before + 1, "T-18 cast_interrupted triggers INTERRUPT! FX")
	var bus_interrupt_after := 0
	for ev in _bus_events:
		if StringName(str(ev.get("type", ""))) == &"cast_interrupted":
			bus_interrupt_after += 1
	_assert_eq(bus_interrupt_after, bus_interrupt_before + 1, "T-18 EventBus emits cast_interrupted event")
	var banner_found := false
	for child in fx_layer.get_children():
		if child is Label and (child as Label).text == "INTERRUPT!":
			banner_found = true
	_assert_true(banner_found, "T-18 INTERRUPT! banner spawned")

	print("=== P1 Feedback Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)
