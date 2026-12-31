extends SceneTree

## V4-07 self-test: structural refactor of BattleScene into
## BattlePreviewController + BattleFXLayer. Locks the split boundary,
## legacy underscore property delegation, read-only preview guarantee,
## and exact hitstop / flash / shake / float-text / banner behaviour.

var _passed: int = 0
var _failures: Array[String] = []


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


func _assert_false(cond: bool, label: String) -> void:
	if not cond:
		_passed += 1
	else:
		_failures.append(label)


func _run_tests() -> void:
	_test_module_boundaries()
	await _test_live_contract()
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		print("  FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _test_module_boundaries() -> void:
	var scene_src := _read_text("res://scripts/ui/BattleScene.gd")
	var preview_src := _read_text("res://scripts/ui/BattlePreviewController.gd")
	var fx_src := _read_text("res://scripts/ui/BattleFXLayer.gd")
	var scene_lines := scene_src.split("\n").size()
	_assert_true(scene_lines < 1450 and scene_lines > 1100,
		"V4-07 BattleScene slims to a 1100..1450 line delegate layer (was 1724)")
	_assert_true(scene_src.contains("BattlePreviewController.new(self)"), "V4-07 BattleScene owns preview controller")
	_assert_true(scene_src.contains("_fx_layer.set_script(BattleFXLayer)"), "V4-07 BattleScene reuses .tscn FxLayer node")
	_assert_true(preview_src.contains("class_name BattlePreviewController"), "V4-07 preview module declares global class")
	_assert_true(fx_src.contains("class_name BattleFXLayer"), "V4-07 FX module declares global class")
	# Neither presentation module may mutate combat math state.
	for forbidden in ["resolve_action(", "advance_to_next_actor(", "consume_turn(",
			"start_round_reset(", "place_unit(", "remove_unit(", "claim_battle_loot("]:
		_assert_false(preview_src.contains(forbidden), "V4-07 preview never calls %s" % forbidden)
		_assert_false(fx_src.contains(forbidden), "V4-07 FX never calls %s" % forbidden)
	for forbidden in ["on_skill_hover(", "compute_hover_at_tags(", "preview_displacement(",
			"apply_target_preview(", "build_preview_queue("]:
		_assert_true(preview_src.contains(forbidden), "V4-07 preview owns %s" % forbidden)
	for forbidden in ["on_combat_event(", "trigger_hitstop(", "spawn_float_text(",
			"spawn_banner(", "flash_target_cell(", "start_shake("]:
		_assert_true(fx_src.contains(forbidden), "V4-07 FX owns %s" % forbidden)


func _find_child_label(parent: Node, text: String) -> Label:
	for child in parent.get_children():
		if child is Label and child.text == text:
			return child as Label
	return null


func _test_live_contract() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = (main.get("screens") as Dictionary)[&"battle"]

	var preview = battle.get("_preview")
	var fx = battle.get("_fx")
	_assert_true(preview != null and preview is BattlePreviewController,
		"V4-07 battle hosts BattlePreviewController")
	_assert_true(fx != null and fx is BattleFXLayer, "V4-07 battle hosts BattleFXLayer")
	_assert_eq(battle.get("_fx_layer"), fx, "V4-07 _fx_layer delegates to BattleFXLayer")
	_assert_eq((battle.get("_fx_layer") as Control).name, "FxLayer", "V4-07 FxLayer node name preserved from .tscn")
	var battle_rect: Rect2 = battle.get_global_rect()
	_assert_true((battle.get("_fx_layer") as Control).get_global_rect().size.is_equal_approx(battle_rect.size),
		"V4-07 FxLayer still covers the full battle screen")

	# ---- legacy underscore property delegation (read/write both directions) ----
	var preview_cases := {
		"_hovered_skill_index": 0,
		"_last_hovered_skill_index": 2,
		"_hovered_cell": Vector2i(5, 1),
		"_preview_aoe_cells": [Vector2i(5, 1), Vector2i(5, 0)] as Array[Vector2i],
		"_preview_arrow": "→",
		"_preview_wall_damage": 7,
		"_preview_destination": Vector2i(6, 1),
	}
	for key in preview_cases:
		battle.set(key, preview_cases[key])
		_assert_eq(battle.get(key), preview_cases[key], "V4-07 legacy %s write/read via _set/_get" % key)
		_assert_eq(preview.get(key.trim_prefix("_")), preview_cases[key],
			"V4-07 legacy %s syncs into BattlePreviewController" % key)
	battle.set("_hover_at_tags", {"hero_1": ["DELAY"] as Array[String]})
	_assert_eq((battle.get("_hover_at_tags") as Dictionary).size(), 1,
		"V4-07 legacy _hover_at_tags write/read via _set/_get")
	_assert_eq((preview.get("hover_at_tags") as Dictionary).size(), 1,
		"V4-07 legacy _hover_at_tags syncs into BattlePreviewController")

	var fx_cases := {
		"_damage_fx_count": 11,
		"_interrupt_fx_count": 3,
		"_hitstop_count": 9,
		"_shake_count": 9,
		"_hitstop_batch_running": true,
		"_hitstop_active": true,
		"_hitstop_pending_duration": 0.06,
		"_hitstop_pending_amplitude": 3.0,
		"_last_hitstop_duration": 0.06,
		"_shake_origin": Vector2(4, 8),
		"_shake_running": true,
		"_float_text_spawn_count": 5,
		"_last_float_text_cell": Vector2i(5, 0),
		"_crit_fx_count": 2,
		"_back_attack_fx_count": 1,
	}
	for key in fx_cases:
		battle.set(key, fx_cases[key])
		_assert_eq(battle.get(key), fx_cases[key], "V4-07 legacy %s write/read via _set/_get" % key)
		_assert_eq(fx.get(key.trim_prefix("_")), fx_cases[key],
			"V4-07 legacy %s syncs into BattleFXLayer" % key)
	battle.set("_last_fx_event", {"type": &"damage"})
	_assert_eq((battle.get("_last_fx_event") as Dictionary).get("type"), &"damage",
		"V4-07 legacy _last_fx_event syncs into BattleFXLayer")
	fx.call("cancel_transients")
	_assert_false(bool(battle.get("_hitstop_active")), "V4-07 cancel_transients clears hitstop_active")
	_assert_false(bool(battle.get("_hitstop_batch_running")), "V4-07 cancel_transients clears hitstop batch")
	_assert_eq((battle.get("_flash_overlays") as Dictionary).size(), 0,
		"V4-07 cancel_transients clears delegated flash overlays")

	# ---- read-only preview behaviour unchanged ----
	battle.call("_clear_target_preview")
	var board: GridBoard = battle.get("board")
	var queue: ATQueue = battle.get("at_queue")
	(battle.get("unit_states") as Dictionary)[battle.get("active_actor")]["cp"] = 100
	battle.call("_refresh_ui")
	await process_frame
	var occupants_before := str(board._occupants)
	var at_before := str(queue.preview_order(8))
	var states_before := str(battle.get("unit_states"))
	var skill_btn: Button = (battle.get("_skill_buttons") as Array)[0]
	skill_btn.emit_signal("mouse_entered")
	await process_frame
	_assert_eq(int(battle.get("_hovered_skill_index")), 0,
		"V4-07 skill hover drives delegated preview state")
	_assert_true(str((battle.get("_preview_label") as Label).text).contains("技能预览"),
		"V4-07 skill hover keeps coordinated skill preview hint")
	var target_view: Button = (battle.get("_cell_views") as Dictionary)[Vector2i(5, 1)]
	target_view.emit_signal("mouse_entered")
	await process_frame
	_assert_eq(battle.get("_hovered_cell"), Vector2i(5, 1), "V4-07 cell hover updates delegated hovered_cell")
	_assert_true((battle.get("_preview_aoe_cells") as Array).size() > 0, "V4-07 cell hover computes AoE ring")
	_assert_true((battle.get("_hover_at_tags") as Dictionary).size() > 0, "V4-07 cell hover computes AT preview tags")
	_assert_eq(str(board._occupants), occupants_before, "V4-07 preview never mutates board occupancy")
	_assert_eq(str(queue.preview_order(8)), at_before, "V4-07 preview never mutates live ATQueue")
	_assert_eq(str(battle.get("unit_states")), states_before, "V4-07 preview never mutates unit_states")
	target_view.emit_signal("mouse_exited")
	skill_btn.emit_signal("mouse_exited")
	await process_frame
	_assert_eq((battle.get("_hover_at_tags") as Dictionary).size(), 0, "V4-07 unhover clears AT tags")
	_assert_eq(str((battle.get("_preview_label") as Label).text), "", "V4-07 unhover clears preview label")

	# ---- FX behaviour unchanged ----
	var bus := root.get_node_or_null("EventBus")
	var fx_layer: Control = battle.get("_fx_layer")
	# Isolate visual children from earlier battle turns while preserving FX counters.
	for child in fx_layer.get_children():
		fx_layer.remove_child(child)
		child.queue_free()
	var hitstop_before := int(battle.get("_hitstop_count"))
	var damage_before := int(battle.get("_damage_fx_count"))
	var crit_before := int(battle.get("_crit_fx_count"))
	var back_before := int(battle.get("_back_attack_fx_count"))
	bus.combat_event.emit({"type": &"damage", "unit_id": &"enemy_1", "amount": 13,
		"hp": 11, "crit": true, "back_attack": true, "fx_cell": Vector2i(5, 0)})
	await process_frame
	_assert_eq(int(battle.get("_hitstop_count")), hitstop_before + 1, "V4-07 damage triggers hitstop")
	_assert_eq(int(battle.get("_damage_fx_count")), damage_before + 1, "V4-07 damage FX counted")
	_assert_eq(int(battle.get("_crit_fx_count")), crit_before + 1, "V4-07 crit FX counted")
	_assert_eq(int(battle.get("_back_attack_fx_count")), back_before + 1, "V4-07 back-attack FX counted")
	_assert_true(bool(battle.get("_hitstop_active")), "V4-07 hitstop window active right after damage")
	_assert_true((battle.get("_flash_overlays") as Dictionary).has(Vector2i(5, 0)),
		"V4-07 target flash overlay present during hitstop")
	var dmg_label := _find_child_label(fx_layer, "-13")
	_assert_true(dmg_label != null, "V4-07 damage float text spawned on FxLayer")
	_assert_true(_find_child_label(fx_layer, "CRIT!") != null, "V4-07 CRIT! float text spawned")
	_assert_true(_find_child_label(fx_layer, "背击!") != null, "V4-07 背击! float text spawned")
	var frozen_pos := Vector2.ZERO
	if dmg_label != null:
		frozen_pos = dmg_label.position
		await process_frame
		_assert_eq(dmg_label.position, frozen_pos, "V4-07 float text frozen during hitstop")
	await create_timer(0.09).timeout
	_assert_false(bool(battle.get("_hitstop_active")), "V4-07 hitstop ends after duration")
	_assert_eq((battle.get("_flash_overlays") as Dictionary).size(), 0, "V4-07 flash cleared after hitstop")
	await create_timer(0.32).timeout
	_assert_false(bool(battle.get("_shake_running")), "V4-07 shake finishes cleanly")

	for child in fx_layer.get_children():
		fx_layer.remove_child(child)
		child.queue_free()
	var interrupt_before := int(battle.get("_interrupt_fx_count"))
	bus.combat_event.emit({"type": &"cast_interrupted", "unit_id": &"enemy_1", "fx_cell": Vector2i(5, 0)})
	await process_frame
	_assert_eq(int(battle.get("_interrupt_fx_count")), interrupt_before + 1, "V4-07 cast_interrupted counted")
	var banner_ok := false
	for child in fx_layer.get_children():
		if child is Label and child.text == "INTERRUPT!":
			if absf(child.offset_left + 150.0) < 0.01 and absf(child.offset_right - 150.0) < 0.01:
				banner_ok = true
	_assert_true(banner_ok, "V4-07 INTERRUPT! banner spawned with symmetric centering on FxLayer")

	battle.call("reset_battle")
	await process_frame
	_assert_eq(fx_layer.get_child_count(), 0, "V4-07 reset_battle clears leftover FX nodes")
	_assert_false(bool(battle.get("_hitstop_active")), "V4-07 reset_battle clears hitstop_active")
	main.queue_free()
	await process_frame
