extends SceneTree

## T-20 self-test: causally linked quests (2 new expiry-evolution crisis chains)
## + final boss with phase-based counter-interrupts.

const NEW_QUEST_IDS: Array[StringName] = [
	&"followup_ruin_echo",
	&"crisis_ruin_breach",
	&"bounty_smuggler_ring",
	&"crisis_smuggler_uprising",
	&"main_abyss_gate",
	&"main_warden_showdown",
]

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


func _rt(qm: Node, quest_id: StringName) -> Dictionary:
	return qm.call("get_quest_runtime", quest_id)


func _run_tests() -> void:
	await _test_quest_templates()
	await _test_quest_causal_flow()
	_test_boss_phase_controller()
	await _test_boss_battle_integration()
	await _test_job_and_talent_system()
	await _test_job_extensibility_data_driven()

	print("=== T-20 Content Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func _test_quest_templates() -> void:
	var session := GameSession.new()
	var qm: Node = root.get_node_or_null("QuestManager")
	var gs: Node = root.get_node_or_null("GameState")
	_assert_true(qm != null and gs != null, "T-20 QuestManager and GameState autoloads exist")
	if qm == null or gs == null:
		return
	qm.call("register_quest_templates", session.quest_templates)
	gs.call("reset_cycle_state", 1)

	var by_id: Dictionary = {}
	for tpl in session.quest_templates:
		by_id[tpl.id] = tpl
	_assert_eq(session.quest_templates.size(), 10, "T-20 ten quest templates registered in session")
	_assert_eq(by_id.size(), 10, "T-20 quest ids are unique")
	for qid in NEW_QUEST_IDS:
		_assert_true(by_id.has(qid), "T-20 new quest exists: %s" % String(qid))
	for qid in by_id:
		var tpl: QuestData = by_id[qid]
		_assert_true(tpl.title.length() > 0, "T-20 quest has title: %s" % String(qid))
		_assert_true(tpl.description.length() > 0, "T-20 quest has description: %s" % String(qid))

	# Chain A: followup_ruin_echo --expire--> crisis_ruin_breach
	var followup: QuestData = by_id[&"followup_ruin_echo"]
	_assert_eq(followup.expire_action, QuestData.ExpireAction.EVOLVE, "T-20 ruin chain lead uses EVOLVE")
	_assert_eq(followup.evolve_to_quest_id, &"crisis_ruin_breach", "T-20 ruin chain evolves into crisis_ruin_breach")
	_assert_true(by_id.has(followup.evolve_to_quest_id), "T-20 ruin crisis target template exists")
	_assert_eq((by_id[&"crisis_ruin_breach"] as QuestData).type, QuestData.QuestType.MAIN, "T-20 ruin crisis is a MAIN quest")
	_assert_eq((by_id[&"crisis_ruin_breach"] as QuestData).expire_action, QuestData.ExpireAction.FAIL, "T-20 ruin crisis fails on expiry")

	# Chain B: bounty_smuggler_ring --expire--> crisis_smuggler_uprising
	var smuggler: QuestData = by_id[&"bounty_smuggler_ring"]
	_assert_eq(smuggler.expire_action, QuestData.ExpireAction.EVOLVE, "T-20 smuggler chain lead uses EVOLVE")
	_assert_eq(smuggler.evolve_to_quest_id, &"crisis_smuggler_uprising", "T-20 smuggler chain evolves into crisis_smuggler_uprising")
	_assert_true(by_id.has(smuggler.evolve_to_quest_id), "T-20 smuggler crisis target template exists")
	_assert_eq((by_id[&"crisis_smuggler_uprising"] as QuestData).type, QuestData.QuestType.MAIN, "T-20 smuggler crisis is a MAIN quest")

	var evolve_chain_count := 0
	for qid in by_id:
		var tpl: QuestData = by_id[qid]
		if tpl.expire_action == QuestData.ExpireAction.EVOLVE:
			evolve_chain_count += 1
			_assert_true(by_id.has(tpl.evolve_to_quest_id), "T-20 evolve target exists: %s" % String(qid))
		for req in tpl.required_quests:
			_assert_true(by_id.has(req), "T-20 required quest exists: %s -> %s" % [String(qid), String(req)])
	_assert_eq(evolve_chain_count, 3, "T-20 three expiry-evolution chains total (1 baseline + 2 new)")

	# Causal links: survey -> followup; both crises -> abyss gate -> warden showdown.
	_assert_true(followup.required_quests.has(&"survey_ruins"), "T-20 ruin follow-up requires survey_ruins completed")
	var gate: QuestData = by_id[&"main_abyss_gate"]
	_assert_true(gate.required_quests.has(&"crisis_ruin_breach") and gate.required_quests.has(&"crisis_smuggler_uprising"), "T-20 abyss gate requires both crises completed")
	var showdown: QuestData = by_id[&"main_warden_showdown"]
	_assert_true(showdown.required_quests.has(&"main_abyss_gate"), "T-20 final quest requires abyss gate completed")
	_assert_eq(showdown.target_type, &"clear_boss", "T-20 final quest targets a boss kill")
	_assert_eq(showdown.target_id, &"boss_abyss_warden", "T-20 final quest targets boss_abyss_warden")


func _test_quest_causal_flow() -> void:
	var session := GameSession.new()
	var qm: Node = root.get_node_or_null("QuestManager")
	var gs: Node = root.get_node_or_null("GameState")
	if qm == null or gs == null:
		return
	qm.call("register_quest_templates", session.quest_templates)
	gs.call("reset_cycle_state", 1)
	var st: CycleStateData = gs.call("get_cycle_state")
	var by_id: Dictionary = {}
	for tpl in session.quest_templates:
		by_id[tpl.id] = tpl

	# Locked at cycle start.
	_assert_true(not bool(qm.call("can_accept", &"followup_ruin_echo")), "T-20 follow-up locked before survey_ruins completes")
	_assert_true(not bool(qm.call("accept_quest", &"followup_ruin_echo")), "T-20 locked quest refuses accept")
	_assert_true(_rt(qm, &"followup_ruin_echo").is_empty(), "T-20 locked quest not written to quest_states")
	_assert_true(not bool(qm.call("can_accept", &"main_abyss_gate")), "T-20 abyss gate locked at cycle start")
	_assert_true(not bool(qm.call("can_accept", &"main_warden_showdown")), "T-20 final quest locked at cycle start")
	_assert_true(bool(qm.call("can_accept", &"bounty_smuggler_ring")), "T-20 smuggler bounty open at cycle start")

	# Complete survey_ruins with a battle win.
	_assert_true(bool(qm.call("accept_quest", &"survey_ruins")), "T-20 accept survey_ruins")
	var gold_before := int(st.gold)
	var rep_before := int(st.reputation)
	var done_survey: Array = qm.call("report_battle_result", {"victory": true})
	_assert_true(done_survey.has(&"survey_ruins"), "T-20 battle win completes survey_ruins")
	_assert_eq(String(_rt(qm, &"survey_ruins").get("status", "")), "completed", "T-20 survey_ruins status completed")
	_assert_eq(int(st.gold), gold_before + int((by_id[&"survey_ruins"] as QuestData).reward_gold), "T-20 survey gold reward granted")
	_assert_eq(int(st.reputation), rep_before + int((by_id[&"survey_ruins"] as QuestData).reward_reputation), "T-20 survey reputation reward granted")

	# Defeat does not progress quests.
	_assert_true(bool(qm.call("can_accept", &"followup_ruin_echo")), "T-20 follow-up unlocked after survey completed")
	_assert_true(bool(qm.call("accept_quest", &"followup_ruin_echo")), "T-20 accept follow-up")
	var done_loss: Array = qm.call("report_battle_result", {"victory": false})
	_assert_true(not done_loss.has(&"followup_ruin_echo"), "T-20 defeat completes nothing")
	_assert_eq(int(_rt(qm, &"followup_ruin_echo").get("progress", -1)), 0, "T-20 defeat grants no progress")

	# Chain A expiry: follow-up expires into ruin crisis.
	gs.call("advance_days", 3)
	_assert_eq(String(_rt(qm, &"followup_ruin_echo").get("status", "")), "expired", "T-20 follow-up expired at deadline")
	_assert_true(gs.call("get_world_flags").has(&"ruin_echo_lost"), "T-20 ruin follow-up expiry writes fail flag")
	var ruin_crisis: Dictionary = _rt(qm, &"crisis_ruin_breach")
	_assert_eq(String(ruin_crisis.get("status", "")), "active", "T-20 chain A evolves into crisis_ruin_breach")
	_assert_eq(int(ruin_crisis.get("days_left", -1)), 4, "T-20 evolved ruin crisis starts with 4 days")

	# Chain B expiry: smuggler bounty expires into uprising.
	_assert_true(bool(qm.call("accept_quest", &"bounty_smuggler_ring")), "T-20 accept smuggler bounty")
	gs.call("advance_days", 3)
	_assert_eq(String(_rt(qm, &"bounty_smuggler_ring").get("status", "")), "expired", "T-20 smuggler bounty expired at deadline")
	_assert_true(gs.call("get_world_flags").has(&"smuggler_escaped"), "T-20 smuggler expiry writes fail flag")
	var smuggler_crisis: Dictionary = _rt(qm, &"crisis_smuggler_uprising")
	_assert_eq(String(smuggler_crisis.get("status", "")), "active", "T-20 chain B evolves into crisis_smuggler_uprising")
	_assert_eq(int(_rt(qm, &"crisis_ruin_breach").get("days_left", -1)), 1, "T-20 other active crisis keeps ticking")

	# Active crises are not completed yet -> gate stays locked.
	_assert_true(not bool(qm.call("can_accept", &"main_abyss_gate")), "T-20 gate locked while crises only active")
	var win1: Array = qm.call("report_battle_result", {"victory": true})
	_assert_true(not win1.has(&"crisis_ruin_breach") and not win1.has(&"crisis_smuggler_uprising"), "T-20 crises need two wins each")
	_assert_eq(int(_rt(qm, &"crisis_ruin_breach").get("progress", -1)), 1, "T-20 crisis progress increments per win")
	_assert_eq(int(_rt(qm, &"crisis_smuggler_uprising").get("progress", -1)), 1, "T-20 second crisis progress increments per win")

	var gold_before_crises := int(st.gold)
	var win2: Array = qm.call("report_battle_result", {"victory": true})
	_assert_true(win2.has(&"crisis_ruin_breach"), "T-20 second win completes crisis_ruin_breach")
	_assert_true(win2.has(&"crisis_smuggler_uprising"), "T-20 second win completes crisis_smuggler_uprising")
	_assert_eq(int(st.gold), gold_before_crises + int((by_id[&"crisis_ruin_breach"] as QuestData).reward_gold) + int((by_id[&"crisis_smuggler_uprising"] as QuestData).reward_gold), "T-20 both crisis gold rewards granted")
	var flags_mid: Array = gs.call("get_world_flags")
	_assert_true(flags_mid.has(&"ruin_breach_sealed"), "T-20 ruin crisis reward flag written")
	_assert_true(flags_mid.has(&"smuggler_ring_broken"), "T-20 smuggler crisis reward flag written")

	# Abyss gate: both crises completed unlocks it; 3 wins complete it.
	_assert_true(bool(qm.call("can_accept", &"main_abyss_gate")), "T-20 gate unlocks after both crises completed")
	_assert_true(bool(qm.call("accept_quest", &"main_abyss_gate")), "T-20 accept abyss gate")
	_assert_true(not bool(qm.call("can_accept", &"main_warden_showdown")), "T-20 final quest locked before gate completes")
	var gate_wins_1: Array = qm.call("report_battle_result", {"victory": true})
	var gate_wins_2: Array = qm.call("report_battle_result", {"victory": true})
	_assert_true(not gate_wins_1.has(&"main_abyss_gate") and not gate_wins_2.has(&"main_abyss_gate"), "T-20 gate needs three wins")
	var gate_wins_3: Array = qm.call("report_battle_result", {"victory": true})
	_assert_true(gate_wins_3.has(&"main_abyss_gate"), "T-20 third win completes abyss gate")
	_assert_true(gs.call("get_world_flags").has(&"abyss_gate_keyed"), "T-20 gate reward flag written")

	# Final showdown: only a win over the boss completes it.
	_assert_true(bool(qm.call("can_accept", &"main_warden_showdown")), "T-20 final quest unlocked after gate completed")
	_assert_true(bool(qm.call("accept_quest", &"main_warden_showdown")), "T-20 accept final boss quest")
	var non_boss_win: Array = qm.call("report_battle_result", {"victory": true})
	_assert_true(not non_boss_win.has(&"main_warden_showdown"), "T-20 normal win does not complete boss quest")
	_assert_eq(int(_rt(qm, &"main_warden_showdown").get("progress", -1)), 0, "T-20 clear_boss progress untouched by normal win")
	var wrong_boss_win: Array = qm.call("report_battle_result", {"victory": true, "boss_id": &"some_other_boss"})
	_assert_true(not wrong_boss_win.has(&"main_warden_showdown"), "T-20 other boss win does not complete final quest")
	var gold_before_final := int(st.gold)
	var rep_before_final := int(st.reputation)
	var boss_win: Array = qm.call("report_battle_result", {"victory": true, "boss_id": &"boss_abyss_warden"})
	_assert_true(boss_win.has(&"main_warden_showdown"), "T-20 boss win completes final quest")
	_assert_eq(String(_rt(qm, &"main_warden_showdown").get("status", "")), "completed", "T-20 final quest status completed")
	_assert_eq(int(st.gold), gold_before_final + int((by_id[&"main_warden_showdown"] as QuestData).reward_gold), "T-20 final gold reward granted")
	_assert_eq(int(st.reputation), rep_before_final + int((by_id[&"main_warden_showdown"] as QuestData).reward_reputation), "T-20 final reputation reward granted")
	_assert_true(gs.call("get_world_flags").has(&"abyss_warden_slain"), "T-20 final reward flag written")
	_assert_eq(str(qm.call("get_quest_title", &"main_warden_showdown")), "主线：终末守望者", "T-20 quest title lookup")


func _test_boss_phase_controller() -> void:
	var def := BossPhaseController.get_boss_definition(&"boss_abyss_warden")
	_assert_eq(str(def.get("name", "")), "终末守望者", "T-20 boss definition name")
	# V4-03: boss re-checked for low party counts (180/14 -> 100/8), adds 26/8 -> 14/5.
	_assert_eq(int(def.get("hp", 0)), 100, "T-20 boss definition HP (V4-03 100)")
	_assert_eq(int(def.get("atk", 0)), 8, "T-20 boss definition ATK (V4-03 8)")
	_assert_true(BossPhaseController.get_boss_definition(&"no_such_boss").is_empty(), "T-20 unknown boss id returns empty definition")
	_assert_eq(BossPhaseController.get_boss_adds(&"boss_abyss_warden").size(), 2, "T-20 boss comes with two adds")
	var add_defs := BossPhaseController.get_boss_adds(&"boss_abyss_warden")
	_assert_eq(int(add_defs[0].get("hp", 0)), 14, "V4-03 boss add HP 14")
	_assert_eq(int(add_defs[0].get("atk", 0)), 5, "V4-03 boss add ATK 5")
	_assert_eq(int(add_defs[1].get("hp", 0)), 14, "V4-03 second boss add HP 14")
	_assert_eq(int(add_defs[1].get("atk", 0)), 5, "V4-03 second boss add ATK 5")

	var ctrl := BossPhaseController.new()
	_assert_eq(ctrl.phase, 1, "T-20 boss starts in phase 1")
	_assert_eq(ctrl.phase_for_hp(100, 100), 1, "T-20 full HP is phase 1")
	_assert_eq(ctrl.phase_for_hp(61, 100), 1, "T-20 just above 60% stays phase 1")
	_assert_eq(ctrl.phase_for_hp(60, 100), 2, "T-20 60% enters phase 2")
	_assert_eq(ctrl.phase_for_hp(31, 100), 2, "T-20 just above 30% stays phase 2")
	_assert_eq(ctrl.phase_for_hp(30, 100), 3, "T-20 30% enters phase 3")
	_assert_eq(ctrl.phase_for_hp(0, 100), 3, "T-20 zero HP counts as phase 3")
	_assert_true(not ctrl.can_counter_interrupt(), "T-20 phase 1 never counters interrupt")
	_assert_true(not ctrl.consume_counter_interrupt(), "T-20 phase 1 counter consume is refused")

	var r1: Dictionary = ctrl.evaluate_phase(80, 100)
	_assert_true(not bool(r1["changed"]), "T-20 phase 1 evaluation unchanged at 80 HP")
	_assert_true(not bool(r1["force_interrupt"]), "T-20 phase 1 evaluation never forces interrupt")
	_assert_true(is_equal_approx(float(r1["atk_multiplier"]), 1.0), "T-20 phase 1 ATK multiplier is 1.0")

	var r2: Dictionary = ctrl.evaluate_phase(60, 100)
	_assert_true(bool(r2["changed"]), "T-20 phase 1 -> 2 reports changed")
	_assert_eq(int(r2["entered_phase"]), 2, "T-20 entered phase recorded as 2")
	_assert_true(not bool(r2["force_interrupt"]), "T-20 entering phase 2 does not force interrupt")
	_assert_true(is_equal_approx(float(r2["atk_multiplier"]), 1.08), "T-20 phase 2 ATK multiplier is 1.08 (V4-03)")
	_assert_true(ctrl.can_counter_interrupt(), "T-20 phase 2 can counter")
	_assert_true(ctrl.consume_counter_interrupt(), "T-20 phase 2 counter consumed")
	_assert_true(not ctrl.can_counter_interrupt(), "T-20 phase 2 counter limited to once per round")
	_assert_true(not ctrl.consume_counter_interrupt(), "T-20 phase 2 second counter in same round refused")
	ctrl.on_round_reset()
	_assert_true(ctrl.can_counter_interrupt(), "T-20 round reset restores phase 2 counter")

	var r3: Dictionary = ctrl.evaluate_phase(30, 100)
	_assert_true(bool(r3["changed"]), "T-20 phase 2 -> 3 reports changed")
	_assert_eq(int(r3["entered_phase"]), 3, "T-20 entered phase recorded as 3")
	_assert_true(bool(r3["force_interrupt"]), "T-20 entering phase 3 forces an interrupt")
	_assert_true(is_equal_approx(float(r3["atk_multiplier"]), 1.18), "T-20 phase 3 ATK multiplier is 1.18 (V4-03)")
	_assert_true(ctrl.consume_counter_interrupt(), "T-20 phase 3 first counter allowed")
	_assert_true(ctrl.consume_counter_interrupt(), "T-20 phase 3 counter has no per-round cap")

	var base := {"damage_ratio": 1.0, "shape": &"single"}
	var c2 := BossPhaseController.new()
	c2.evaluate_phase(60, 100)
	var p2_normal: Dictionary = c2.boss_attack_spec(base, false)
	_assert_true(is_equal_approx(float(p2_normal["damage_ratio"]), 1.08), "T-20 phase 2 boss attack scaled by 1.08")
	var p2_counter: Dictionary = c2.boss_attack_spec(base, true)
	_assert_true(is_equal_approx(float(p2_counter["damage_ratio"]), 1.08 * 1.2), "T-20 phase 2 counter attack scaled by 1.08 * 1.2 (V4-03 counter ratio 1.2)")
	_assert_true(is_equal_approx(float(base["damage_ratio"]), 1.0), "T-20 boss_attack_spec does not mutate base spec")
	var c3 := BossPhaseController.new()
	c3.evaluate_phase(30, 100)
	_assert_true(is_equal_approx(float(c3.boss_attack_spec(base, true)["damage_ratio"]), 1.18 * 1.2), "T-20 phase 3 counter attack scaled by 1.18 * 1.2 (V4-03)")

	# V3-05: boss_action_spec adds counter AT delay / P3 cross shockwave while keeping
	# boss_attack_spec damage ratios and non-mutation contract untouched.
	var p2_counter_action: Dictionary = c2.boss_action_spec(base, true)
	_assert_true(is_equal_approx(float(p2_counter_action["damage_ratio"]), 1.08 * 1.2) and is_equal_approx(float(p2_counter_action.get("delay_at", 0.0)), 12.0),
		"V3-05 P2 boss counter action keeps 1.08*1.2 ratio (V4-03) with AT-12 delay")
	_assert_eq(StringName(p2_counter_action.get("shape", &"")), &"single", "V3-05 P2 counter stays single-target")
	var p3_counter_action: Dictionary = c3.boss_action_spec(base, true)
	_assert_true(is_equal_approx(float(p3_counter_action["damage_ratio"]), 1.18 * 1.2) and is_equal_approx(float(p3_counter_action.get("delay_at", 0.0)), 18.0),
		"V3-05 P3 boss counter action keeps 1.18*1.2 ratio (V4-03) with AT-18 delay")
	_assert_eq(StringName(p3_counter_action.get("shape", &"")), &"cross", "V3-05 P3 counter uses cross shockwave shape")
	_assert_true(float(c3.boss_attack_spec(base, true).get("delay_at", 0.0)) == 0.0 and StringName(base.get("shape", &"single")) == &"single",
		"V3-05 boss_attack_spec stays unmodified by boss_action_spec extras")
	_assert_true(c3.describe_counter_rule().contains("终末反制") and c2.describe_counter_rule().contains("每轮 1 次"),
		"V3-05 boss counter rules telegraphed by phase")


func _test_boss_battle_integration() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var screens: Dictionary = main.get("screens")
	var live_session: GameSession = main.get("session")
	var qm: Node = root.get_node_or_null("QuestManager")
	var gs: Node = root.get_node_or_null("GameState")
	var battle: Control = screens[&"battle"]
	var dungeon: Control = screens[&"dungeon"]

	# Normal encounters are unaffected by the boss addition.
	_assert_true(battle.get("boss_phase") == null, "T-20 normal battle has no boss phase controller")
	battle.call("reset_battle")
	await process_frame
	var normal_states: Dictionary = battle.get("unit_states")
	_assert_true(not normal_states.has(&"boss_abyss_warden"), "T-20 normal battle has no boss unit")
	_assert_eq(normal_states.size(), 5, "T-20 normal battle has 2 heroes (凯 + 溟月) + 3 enemies")

	# V4-04: pin the live battle RNG before the boss-curve S-Craft checks. The light
	# tier grants a 5% player crit; an unlucky crit pushed the S-Craft past the phase-2
	# HP band and made this gate flaky (seen once in the V4-04 gate run). Fixed seed
	# keeps the expected 61-damage P2 band (100 -> 39) deterministic.
	(battle.get("_rng") as RandomNumberGenerator).seed = 424242

	# Boss encounter setup through pending_boss_id.
	live_session.pending_boss_id = &"boss_abyss_warden"
	for hero in live_session.roster:
		hero["hp"] = int(hero["max_hp"])
	battle.call("reset_battle")
	await process_frame
	var states: Dictionary = battle.get("unit_states")
	for hid in [&"hero_1", &"hero_2"]:
		states[hid]["max_hp"] = 500
		states[hid]["hp"] = 500
	var at_queue: ATQueue = battle.get("at_queue")
	_assert_true(states.has(&"boss_abyss_warden"), "T-20 boss encounter spawns boss_abyss_warden")
	_assert_true(states.has(&"boss_add_1") and states.has(&"boss_add_2"), "T-20 boss encounter spawns two adds")
	_assert_true(not states.has(&"enemy_1"), "T-20 boss encounter replaces normal enemies")
	_assert_eq(int(states[&"boss_abyss_warden"]["hp"]), 100, "T-20 boss starts at 100 HP (V4-03, 2-hero baseline)")
	_assert_eq(int(states[&"boss_abyss_warden"]["atk"]), 8, "T-20 boss starts at 8 ATK (V4-03, 2-hero baseline)")
	_assert_true(battle.get("boss_phase") != null, "T-20 boss encounter attaches phase controller")
	_assert_eq(int(battle.get("board")._occupants.size()), 5, "T-20 boss board has 5 occupants (2 heroes + boss + 2 adds)")
	_assert_true(states.has(&"hero_1") and states.has(&"hero_2") and not states.has(&"hero_4"), "T-20 duo party places 凯 and 溟月 on board")
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	battle.call("_refresh_ui")

	# Phase 2: boss counter-interrupts a player S-Craft (boss override).
	states[&"boss_abyss_warden"]["hp"] = 100  # full 100 HP (P1); Kai S-Craft (~61 dmg) lands in the 31..60 phase-2 band
	states[&"hero_1"]["hp"] = 500
	states[&"hero_1"]["cp"] = 100
	battle.call("_on_scraft_selected")
	_assert_eq(int(battle.get("selected_skill_index")), -2, "T-20 S-Craft selectable in boss battle")
	battle.call("_on_cell_pressed", Vector2i(5, 1))
	await process_frame
	var phase_ctrl: BossPhaseController = battle.get("boss_phase")
	_assert_eq(phase_ctrl.phase, 2, "T-20 boss enters phase 2 after S-Craft drops HP below 60%")
	_assert_true(int(states[&"boss_abyss_warden"]["hp"]) < 100 and int(states[&"boss_abyss_warden"]["hp"]) > 30, "T-20 S-Craft drops boss into phase 2 HP band")
	_assert_true(bool(at_queue.get_entry_snapshot(&"boss_abyss_warden").get("s_craft_queued", false)), "T-20 phase 2 boss counter-interrupt queues itself")
	_assert_true(str(battle.get("_log_text")).contains("反制插队"), "T-20 counter-interrupt is logged")

	# The S-Craft follow-up turn lets the queued boss counter resolve.
	var hero_hp_before := 0
	for hid in [&"hero_1", &"hero_2"]:
		hero_hp_before += int(states[hid]["hp"])
	battle.call("_on_guard")
	await process_frame
	var hero_hp_after := 0
	for hid in [&"hero_1", &"hero_2"]:
		hero_hp_after += int(states[hid]["hp"])
	_assert_true(hero_hp_after < hero_hp_before, "T-20 boss counter turn attacks a hero")
	_assert_true(not bool(at_queue.get_entry_snapshot(&"boss_abyss_warden").get("s_craft_queued", false)), "T-20 boss counter turn consumed")
	_assert_true(str(battle.get("_log_text")).contains("发动反制插队"), "T-20 boss counter attack is logged")

	# Phase 3: entering it forces an interrupt immediately.
	live_session.pending_boss_id = &"boss_abyss_warden"
	for hero in live_session.roster:
		hero["hp"] = int(hero["max_hp"])
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	for hid in [&"hero_1", &"hero_2"]:
		states[hid]["max_hp"] = 500
		states[hid]["hp"] = 500
	at_queue = battle.get("at_queue")
	phase_ctrl = battle.get("boss_phase")
	states[&"boss_abyss_warden"]["hp"] = 85  # P1 HP; S-Craft (~61 dmg) leaves ~24, at/below the 30% phase-3 threshold (30)
	states[&"hero_1"]["cp"] = 100
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	battle.call("_refresh_ui")
	battle.call("_on_scraft_selected")
	battle.call("_on_cell_pressed", Vector2i(5, 1))
	await process_frame
	_assert_eq(phase_ctrl.phase, 3, "T-20 boss enters phase 3 after S-Craft drops HP below 30%")
	_assert_true(int(states[&"boss_abyss_warden"]["hp"]) <= 30, "T-20 phase 3 triggered below 30% HP threshold (30)")
	_assert_true(bool(at_queue.get_entry_snapshot(&"boss_abyss_warden").get("s_craft_queued", false)), "T-20 entering phase 3 forces boss interrupt")
	_assert_true(str(battle.get("_log_text")).contains("终末反制"), "T-20 phase 3 entry is logged")

	# V4-08: pre-boss restoration node sits immediately before the final boss.
	_assert_eq(StringName(live_session.dungeon_nodes[4]["kind"]), &"shrine", "T-20 node 5 is the pre-boss restoration shrine")
	_assert_eq(StringName(live_session.dungeon_nodes[5]["kind"]), &"boss", "T-20 node 6 is the boss node")
	live_session.current_node = 4
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(live_session.current_node), 5, "T-20 dungeon step reaches boss node")
	_assert_eq(live_session.pending_boss_id, &"boss_abyss_warden", "T-20 boss node arms the final boss")
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "T-20 boss node enters battle screen")

	# Seed the causal chain up to the final quest, then defeat the boss.
	_assert_true(bool(qm.call("accept_quest", &"crisis_ruin_breach")), "T-20 seed accept ruin crisis")
	_assert_true(bool(qm.call("complete_quest", &"crisis_ruin_breach")), "T-20 seed complete ruin crisis")
	_assert_true(bool(qm.call("accept_quest", &"crisis_smuggler_uprising")), "T-20 seed accept smuggler crisis")
	_assert_true(bool(qm.call("complete_quest", &"crisis_smuggler_uprising")), "T-20 seed complete smuggler crisis")
	_assert_true(bool(qm.call("accept_quest", &"main_abyss_gate")), "T-20 seed accept abyss gate")
	_assert_true(bool(qm.call("complete_quest", &"main_abyss_gate")), "T-20 seed complete abyss gate")
	_assert_true(bool(qm.call("accept_quest", &"main_warden_showdown")), "T-20 seed accept final quest")

	states = battle.get("unit_states")
	_assert_true(states.has(&"boss_abyss_warden"), "T-20 boss node battle spawns the boss")
	_assert_eq(live_session.pending_boss_id, &"boss_abyss_warden", "T-20 pending boss id kept while battle is running")
	states[&"boss_abyss_warden"]["hp"] = 1
	states[&"boss_add_1"]["hp"] = 0
	states[&"boss_add_2"]["hp"] = 0
	battle.call("_on_basic_attack_selected")
	battle.call("_on_cell_pressed", Vector2i(5, 1))
	await process_frame
	_assert_true(bool(battle.get("finished")), "T-20 boss battle finishes when boss falls")
	var done_rt: Dictionary = _rt(qm, &"main_warden_showdown")
	_assert_eq(String(done_rt.get("status", "")), "completed", "T-20 boss victory completes final quest")
	var flags: Array = gs.call("get_world_flags")
	_assert_true(flags.has(&"abyss_warden_slain"), "T-20 boss victory writes warden slayed flag")
	_assert_eq(live_session.pending_boss_id, &"", "T-20 pending boss id cleared after battle")
	var result: Dictionary = live_session.last_battle_result
	_assert_true(bool(result.get("victory", false)), "T-20 boss result reported as victory")
	_assert_eq(StringName(str(result.get("boss_id", ""))), &"boss_abyss_warden", "T-20 boss result carries boss_id")


func _make_unit(hp: int, atk: float, speed: float, is_player: bool) -> Dictionary:
	return {
		"hp": hp, "max_hp": hp, "atk": atk, "speed": speed, "is_player": is_player,
		"cp": 100, "stress": 0, "facing": Vector2i.RIGHT if is_player else Vector2i.LEFT,
	}


func _test_job_and_talent_system() -> void:
	# --- Pure talent/job rules on an isolated CycleStateData (no GameState mutation) ---
	var st := CycleStateData.new()
	_assert_eq(JobTalentSystem.get_job_ids(), [&"warrior", &"mage", &"archer"], "JOB three jobs in fixed order")
	_assert_eq(JobTalentSystem.TALENT_ORDER.size(), 11, "JOB 11 talent nodes defined")
	_assert_eq(JobTalentSystem.get_job_id(st), &"warrior", "JOB default job is warrior")
	_assert_eq(st.talent_points, JobTalentSystem.INITIAL_TALENT_POINTS, "JOB initial talent points is 2")

	var base_w := JobTalentSystem.get_effective_stats(st, &"warrior")
	_assert_true(int(base_w["max_hp"]) == 44 and int(base_w["atk"]) == 13 and is_equal_approx(float(base_w["speed"]), 11.0),
		"JOB default warrior preserves legacy Kai base stats (HP44 ATK13 SPD11)")

	_assert_true(JobTalentSystem.learn_talent(st, &"tal_root_atk"), "JOB learn root atk talent")
	_assert_true(not JobTalentSystem.learn_talent(st, &"tal_root_atk"), "JOB cannot learn same talent twice")
	_assert_true(JobTalentSystem.learn_talent(st, &"tal_war_hp"), "JOB learn warrior hp node")
	_assert_eq(int(st.talent_points), 0, "JOB learning 2 cost-1 talents spends 2 points")
	_assert_true(not bool(JobTalentSystem.can_learn(st, &"tal_war_master")["ok"]), "JOB master talent blocked without prerequisite")
	_assert_eq(String(JobTalentSystem.can_learn(st, &"tal_war_atk")["reason"]), "天赋点不足（需 1）",
		"JOB insufficient-point reason reported once prereq is met")

	var w_stats := JobTalentSystem.get_effective_stats(st, &"warrior")
	_assert_true(int(w_stats["max_hp"]) == 56 and int(w_stats["atk"]) == 15, "JOB warrior talents add HP12 and ATK2 (+root)")

	JobTalentSystem.change_job(st, &"mage")
	var m_stats := JobTalentSystem.get_effective_stats(st)
	_assert_true(int(m_stats["max_hp"]) == 36 and int(m_stats["atk"]) == 17 and is_equal_approx(float(m_stats["speed"]), 12.0),
		"JOB root talent carries to mage (+2 atk), warrior-only HP+12 does not")
	_assert_true(not JobTalentSystem.change_job(st, &"paladin"), "JOB invalid job rejected")
	_assert_eq(JobTalentSystem.get_job_id(st), &"mage", "JOB invalid change leaves current job unchanged")

	var bq := QuestData.new()
	bq.type = QuestData.QuestType.BOUNTY
	var mq := QuestData.new()
	mq.type = QuestData.QuestType.MAIN
	_assert_eq(JobTalentSystem.grant_for_quest_completion(st, bq), 1, "JOB normal quest grants +1 point")
	_assert_eq(JobTalentSystem.grant_for_quest_completion(st, mq), 2, "JOB main quest grants +2 points (1+1 bonus)")
	_assert_eq(int(st.talent_points), 3, "JOB points after 1 normal + 1 main quest from 0 is 3")

	_assert_true(not JobTalentSystem.learn_talent(st, &"tal_mag_spd"), "JOB mage spd blocked before mage atk prereq")
	_assert_true(JobTalentSystem.learn_talent(st, &"tal_mag_atk"), "JOB learn mage atk")
	_assert_true(JobTalentSystem.learn_talent(st, &"tal_mag_spd"), "JOB learn mage spd after prereq")
	_assert_eq(int(st.talent_points), 1, "JOB mage atk+spd cost 1+1 from 3 points leaves 1")
	_assert_true(not JobTalentSystem.learn_talent(st, &"tal_mag_master"), "JOB cost-2 master blocked at 1 point")
	JobTalentSystem.grant_for_new_cycle(st)
	_assert_eq(int(st.talent_points), 3, "JOB new cycle grants +2 points")
	_assert_true(JobTalentSystem.learn_talent(st, &"tal_mag_master"), "JOB learn cost-2 master after cycle grant")
	var master_stats := JobTalentSystem.get_effective_stats(st, &"mage")
	_assert_true(int(master_stats["atk"]) == 15 + 2 + 3 + 5 and int(master_stats["max_hp"]) == 36 + 4
		and is_equal_approx(float(master_stats["speed"]), 13.5) and is_equal_approx(float(master_stats["crit_bonus"]), 0.10),
		"JOB full mage branch bonuses stack correctly")
	var points_before_respec := int(st.talent_points)
	var refund := JobTalentSystem.respec_talents(st)
	_assert_eq(refund, 6, "JOB respec refunds exact spent points (1+1+1+1+2=6)")
	_assert_eq(int(st.talent_points), points_before_respec + 6, "JOB respec restores point pool")
	_assert_eq(st.unlocked_talents.size(), 0, "JOB respec clears unlocked talents")

	# --- Roster entry application: identity/CP/stress preserved, HP rescale & idempotency ---
	JobTalentSystem.change_job(st, &"archer")
	JobTalentSystem.learn_talent(st, &"tal_root_hp")  # +8 HP -> archer max_hp = 38+8 = 46
	var entry := {
		"id": &"hero_1", "name": "凯", "hp": 40, "max_hp": 44, "atk": 13, "speed": 11.0,
		"cp": 55, "stress": 30, "skill_ids": PackedStringArray(["breaker_shield_bash"]),
		"s_craft_id": &"dawn_judgment_scraft", "is_player": true,
	}
	JobTalentSystem.apply_to_roster_entry(entry, st, true)
	_assert_true(str(entry["name"]) == "凯" and int(entry["cp"]) == 55 and int(entry["stress"]) == 30,
		"JOB roster apply keeps Kai name, CP and stress untouched")
	_assert_true(int(entry["max_hp"]) == 46 and int(entry["hp"]) == roundi(40.0 * 46.0 / 44.0),
		"JOB job switch rescales HP by max_hp ratio (40/44 -> 46 max)")
	_assert_eq(StringName(str(entry["s_craft_id"])), &"kai_archer_skyfall_barrage_scraft", "JOB archer S-Craft equipped")
	_assert_eq((entry["skill_ids"] as PackedStringArray).size(), 3, "JOB archer 3 battle skills equipped")
	var hp_after_switch := int(entry["hp"])
	JobTalentSystem.apply_to_roster_entry(entry, st, false)
	_assert_eq(int(entry["hp"]), hp_after_switch, "JOB non-rescale reapply is idempotent (no free heal/drift)")
	entry["hp"] = 0
	JobTalentSystem.change_job(st, &"warrior")
	JobTalentSystem.apply_to_roster_entry(entry, st, true)
	_assert_eq(int(entry["hp"]), 0, "JOB dead Kai stays at 0 HP across job switch")
	_assert_eq(str(entry["name"]), "凯", "JOB warrior switch still named 凯")

	# --- Skill catalog: 16 .tres (Kai 12 + 溟月 4) and new job skill contracts ---
	var skill_dir := DirAccess.open("res://data/skills")
	var tres_count := 0
	if skill_dir != null:
		for fn in skill_dir.get_files():
			if fn.ends_with(".tres"):
				tres_count += 1
	_assert_eq(tres_count, 16, "JOB exactly 16 skill .tres files exported (Kai 12 + 溟月 4)")
	var specs: Dictionary = {}
	for fn in skill_dir.get_files():
		if fn.ends_with(".tres"):
			var res: SkillData = load("res://data/skills/" + fn) as SkillData
			if res != null:
				specs[res.id] = res.to_spec()
	for jid in JobTalentSystem.get_job_ids():
		var def := JobTalentSystem.get_job_def(jid)
		for sid_var in def.get("skill_ids", []):
			_assert_true(specs.has(StringName(str(sid_var))), "JOB %s skill %s loaded from .tres" % [String(jid), str(sid_var)])
		_assert_true(specs.has(StringName(str(def.get("s_craft_id", "")))), "JOB %s S-Craft loaded from .tres" % String(jid))

	var ward: Dictionary = specs[&"kai_mage_star_ward"]
	_assert_true(bool(ward["ally_only"]) and int(ward["stress_delta"]) == -18 and float(ward["damage_ratio"]) == 0.0,
		"JOB star ward is ally-only stress relief with 0 damage")
	var tether: Dictionary = specs[&"kai_archer_tether_shot"]
	_assert_true(int(tether["push_distance"]) == -2 and int(tether["interrupt_on_knockback_tiles"]) == 2,
		"JOB tether shot pulls 2 tiles with 2-tile interrupt threshold")
	for sc_id in [&"kai_mage_celestial_nova_scraft", &"kai_archer_skyfall_barrage_scraft"]:
		var sc: Dictionary = specs[sc_id]
		_assert_true(StringName(str(sc["kind"])) == &"s_craft" and int(sc["cp_cost"]) == 100
			and bool(sc["allow_interrupt_queue"]) and int(sc["overload_stress"]) == 12,
			"JOB %s S-Craft obeys 100CP / interrupt-queue / overload-12 contract" % String(sc_id))

	# --- CombatResolver integration: pull 2 tiles + ally-only stress ward ---
	var board := GridBoard.new(7, 3)
	var queue := ATQueue.new()
	var units: Dictionary = {}
	var positions := {
		&"hero_1": Vector2i(1, 1), &"hero_2": Vector2i(1, 2), &"enemy_e": Vector2i(4, 1),
	}
	for uid_var in positions.keys():
		var uid := StringName(str(uid_var))
		var isp := uid != &"enemy_e"
		units[uid] = _make_unit(38 if uid == &"hero_1" else 100, 12.0, 14.0, isp)
		board.place_unit(uid, positions[uid])
		queue.register_unit(uid, isp, 14.0)
	units[&"hero_2"]["stress"] = 40
	units[&"hero_2"]["hp"] = 40
	units[&"hero_2"]["max_hp"] = 40
	units[&"enemy_e"]["stress"] = 15

	var resolver := CombatResolver.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261231
	var tether_res: Dictionary = resolver.resolve_action(&"hero_1", tether, Vector2i(4, 1), board, queue, units, rng, {})
	_assert_true(bool(tether_res["ok"]), "JOB CombatResolver tether shot resolves ok")
	_assert_eq(board.get_unit_cell(&"enemy_e"), Vector2i(2, 1), "JOB tether shot pulls enemy from x=4 to x=2 (2 tiles)")

	var enemy_stress_before_ward := int((units[&"enemy_e"] as Dictionary)["stress"])
	var enemy_hp_before_ward := int((units[&"enemy_e"] as Dictionary)["hp"])
	var ward_res: Dictionary = resolver.resolve_action(&"hero_1", ward, Vector2i(1, 1), board, queue, units, rng, {})
	_assert_true(bool(ward_res["ok"]), "JOB CombatResolver star ward resolves ok")
	_assert_eq(int((units[&"hero_1"] as Dictionary)["stress"]), 0,
		"JOB star ward stress reduction clamps at 0 for caster")
	_assert_eq(int((units[&"hero_2"] as Dictionary)["stress"]), 22, "JOB star ward reduces ally stress 40 -> 22")
	_assert_eq(int((units[&"hero_2"] as Dictionary)["hp"]), 40, "JOB star ward deals 0 damage to ally")
	_assert_eq(int((units[&"enemy_e"] as Dictionary)["stress"]), enemy_stress_before_ward,
		"JOB star ward does not change enemy stress inside cross (ally_only)")
	_assert_eq(int((units[&"enemy_e"] as Dictionary)["hp"]), enemy_hp_before_ward,
		"JOB star ward deals no damage to enemy inside cross")

	# --- BattleScene crit bonus isolation: only hero_1 gets talent crit ---
	var gs: Node = root.get_node_or_null("GameState")
	var prev_state: CycleStateData = gs.call("get_cycle_state") if gs != null else null
	var crit_state := CycleStateData.new()
	crit_state.protagonist_job_id = &"archer"
	crit_state.unlocked_talents = [&"tal_arc_crit", &"tal_arc_spd", &"tal_arc_master"] as Array[StringName]
	crit_state.talent_points = 1
	if gs != null:
		gs.call("set_cycle_state", crit_state)
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = (main.get("screens") as Dictionary)[&"battle"]
	battle.set("unit_states", {
		&"hero_1": {"job_id": &"archer", "is_player": true},
		&"hero_2": {"job_id": &"", "is_player": true},
	})
	var base_env: Dictionary = battle.get("_light_modifiers")
	var env_kai: Dictionary = battle.call("_env_for_attacker", &"hero_1")
	var env_ally: Dictionary = battle.call("_env_for_attacker", &"hero_2")
	_assert_true(absf(float(env_kai.get("player_crit_bonus", 0.0)) - (float(base_env.get("player_crit_bonus", 0.0)) + 0.18)) < 0.001,
		"JOB hero_1 env gains archer talent crit bonus (+8% +10% = +18%)")
	_assert_eq(env_ally, base_env, "JOB hero_2 env does not receive Kai talent crit bonus")
	root.remove_child(main)
	main.free()
	if gs != null and prev_state != null:
		gs.call("set_cycle_state", prev_state)

func _test_job_extensibility_data_driven() -> void:
	# --- 1. Strict import validator (static pure validator on import_skills.gd) ---
	var imp = load("res://tools/import_skills.gd")
	var prod_raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/skills/mvp_skills.json"))
	_assert_eq(imp.validate_talent_tree(prod_raw.get("talent_tree"), prod_raw.get("job_classes", [])), "",
		"JOB-EXT production talent_tree passes strict import validator")

	var cyclic_tt := {
		"root_branch": "root",
		"branches": [{"id": "root", "title": "根基"}],
		"nodes": [
			{"id": "a", "branch": "root", "cost": 1, "req": "b", "bonus": {"atk": 1}},
			{"id": "b", "branch": "root", "cost": 1, "req": "a", "bonus": {"atk": 1}},
		],
	}
	_assert_true(str(imp.validate_talent_tree(cyclic_tt, [])).contains("cycle"),
		"JOB-EXT import validator rejects cyclic talent prerequisites")

	var bad_branch_tt := {
		"root_branch": "root",
		"branches": [{"id": "root", "title": "根基"}],
		"nodes": [{"id": "a", "branch": "missing_branch", "cost": 1, "bonus": {"atk": 1}}],
	}
	_assert_true(str(imp.validate_talent_tree(bad_branch_tt, [])).contains("unknown branch"),
		"JOB-EXT import validator rejects unknown branch reference")

	var bad_job_ref_tt := {
		"root_branch": "root",
		"branches": [{"id": "root", "title": "根基"}],
		"nodes": [{"id": "a", "branch": "root", "cost": 1, "job": "ghost_job", "bonus": {"atk": 1}}],
	}
	_assert_true(str(imp.validate_talent_tree(bad_job_ref_tt, prod_raw.get("job_classes", []))).contains("unknown job"),
		"JOB-EXT import validator rejects talent scoped to unknown job id")

	# --- 2. Runtime data-driven reload with a new job + new talent nodes (no code change) ---
	var warrior_def: Dictionary = JobTalentSystem.get_job_def(&"warrior")
	var warrior_base_skills: Array = warrior_def.get("skill_ids", []).duplicate()
	var custom_jobs: Array = [
		{
			"id": "warrior", "name": "战士", "role": "vanguard_breaker", "role_label": "战士",
			"skill_ids": warrior_base_skills, "s_craft_id": "dawn_judgment_scraft",
			"max_hp": 44, "atk": 13, "speed": 11.0,
		},
		{
			"id": "paladin", "name": "圣骑士", "role": "job_paladin", "role_label": "圣骑 · 庇护",
			"skill_ids": ["breaker_shield_bash", "iron_wall_counter"], "skill_slot_count": 2,
			"s_craft_id": "kai_mage_celestial_nova_scraft", "max_hp": 52, "atk": 12, "speed": 10.0,
			"sprite_sheet": "hero_1_paladin.png",
		},
		{
			"id": "monk", "name": "武僧", "role": "job_monk", "role_label": "武僧 · 体术",
			"skill_ids": ["breaker_shield_bash", "piercing_lunge", "iron_wall_counter"],
			"s_craft_id": "dawn_judgment_scraft", "max_hp": 40, "atk": 14, "speed": 13.0,
		},
	]
	# Warrior & paladin & monk share S-Craft only inside pure-logic synthetic test (import not called).
	custom_jobs[2]["s_craft_id"] = "kai_archer_skyfall_barrage_scraft"
	var custom_tree := {
		"root_branch": "root",
		"economy": {"initial_points": 5, "quest_points": 2, "main_quest_extra_points": 3, "cycle_points": 4},
		"branches": [
			{"id": "root", "title": "圣堂根基", "label": "圣堂根基", "color": "#4fd8eb", "jobs": []},
			{"id": "paladin", "title": "圣骑系天赋", "label": "圣骑系天赋", "color": "#e8c66a", "jobs": ["paladin"]},
		],
		"nodes": [
			{"id": "tal_root_hp", "name": "圣泉根基", "branch": "root", "cost": 1, "req": "", "bonus": {"max_hp": 5}, "desc": "全职业：生命+5"},
			{"id": "tal_pal_oath", "name": "白银誓约", "branch": "paladin", "cost": 1, "req": "", "job": "paladin", "bonus": {"max_hp": 10, "speed": 0.5}, "desc": "圣骑：生命+10 速度+0.5"},
			{"id": "tal_pal_banner", "name": "圣旗庇护", "branch": "paladin", "cost": 2, "req": ["tal_root_hp", "tal_pal_oath"], "job": "paladin", "bonus": {"atk": 4, "crit_bonus": 0.05, "stress_resist": 0.1}, "desc": "圣骑：攻+4 暴击+5%"},
			{"id": "tal_monk_iron", "name": "金刚拳骨", "branch": "monk", "cost": 1, "req": "", "job": "monk", "bonus": {"atk": 2}, "desc": "武僧：攻击+2"},
		],
	}
	# Note: custom_jobs share s_craft only as dummy data for pure logic; override warrior's S id not needed for pure logic.
	JobTalentSystem.reload_from_dict({"job_classes": custom_jobs, "talent_tree": custom_tree})

	_assert_eq(JobTalentSystem.get_job_ids(), [&"warrior", &"paladin", &"monk"], "JOB-EXT job order comes from JSON array (not hardcoded)")
	_assert_eq(JobTalentSystem.get_initial_talent_points(), 5, "JOB-EXT initial talent points read from JSON economy")
	_assert_eq(JobTalentSystem.get_economy()["cycle_points"], 4, "JOB-EXT cycle points read from JSON economy")
	var pal_branch := JobTalentSystem.get_talent_branch(&"paladin")
	_assert_eq(str(pal_branch.get("title", "")), "圣骑系天赋", "JOB-EXT custom branch title loaded from JSON")
	var monk_branch := JobTalentSystem.get_talent_branch(&"monk")
	_assert_true(not monk_branch.is_empty() and (monk_branch["jobs"] as Array).has(&"monk"),
		"JOB-EXT undeclared branch id referenced by a talent auto-creates branch column metadata")
	_assert_eq(JobTalentSystem.get_job_sprite_path(&"paladin"), "res://assets/battle/heroes/hero_1_paladin.png",
		"JOB-EXT job sprite_sheet override resolves to heroes directory path")
	_assert_eq(JobTalentSystem.get_job_sprite_path(&"monk"), "res://assets/battle/heroes/hero_1_monk.png",
		"JOB-EXT missing sprite_sheet falls back to hero_1_<job> naming convention")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"hero_1", &"paladin"), "res://assets/battle/heroes/hero_1.png",
		"JOB-EXT new job without art file yet safely falls back to default Kai sheet")

	var st := CycleStateData.new()
	st.protagonist_job_id = &"paladin"
	st.talent_points = 4
	_assert_eq(JobTalentSystem.grant_for_new_cycle(st), 4, "JOB-EXT new cycle grant uses configured 4 points")
	st.talent_points = 4
	var q_normal := QuestData.new()
	q_normal.type = QuestData.QuestType.BOUNTY
	var q_main := QuestData.new()
	q_main.type = QuestData.QuestType.MAIN
	_assert_eq(JobTalentSystem.grant_for_quest_completion(st, q_normal), 2, "JOB-EXT normal quest grant uses configured 2 points")
	_assert_eq(JobTalentSystem.grant_for_quest_completion(st, q_main), 5, "JOB-EXT main quest grant uses configured 2+3=5 points")
	st.talent_points = 4

	_assert_true(JobTalentSystem.learn_talent(st, &"tal_pal_oath"), "JOB-EXT learns tier-1 paladin node")
	var multi_check: Dictionary = JobTalentSystem.can_learn(st, &"tal_pal_banner")
	_assert_true(not bool(multi_check["ok"]) and str(multi_check["reason"]).contains("圣泉根基"),
		"JOB-EXT multi-prereq array blocks and names missing root prerequisite")
	_assert_true(JobTalentSystem.learn_talent(st, &"tal_root_hp"), "JOB-EXT learns root prerequisite node")
	_assert_true(JobTalentSystem.learn_talent(st, &"tal_pal_banner"), "JOB-EXT learns multi-prereq master node once all prereqs met")
	_assert_eq(int(st.talent_points), 0, "JOB-EXT cost 1+1+2 deducts exact 4 points")

	var pal_stats := JobTalentSystem.get_effective_stats(st, &"paladin")
	_assert_true(int(pal_stats["max_hp"]) == 67 and int(pal_stats["atk"]) == 16 and absf(float(pal_stats["speed"]) - 10.5) < 0.01
		and absf(float(pal_stats["crit_bonus"]) - 0.05) < 0.001,
		"JOB-EXT paladin bonuses apply in paladin job (HP 52+15=67, ATK 12+4=16)")
	var extra_b := JobTalentSystem.get_talent_bonuses(st, &"paladin")
	_assert_true(absf(float(extra_b.get("stress_resist", 0.0)) - 0.1) < 0.001, "JOB-EXT custom numeric bonus keys are summed dynamically")
	JobTalentSystem.change_job(st, &"warrior")
	var war_stats := JobTalentSystem.get_effective_stats(st, &"warrior")
	_assert_eq(int(war_stats["atk"]), 13, "JOB-EXT paladin-only attack bonus does not leak into warrior")
	JobTalentSystem.change_job(st, &"paladin")
	_assert_eq(JobTalentSystem.respec_talents(st), 4, "JOB-EXT respec refunds exact points across custom nodes")

	# --- 3. Dynamic UI generation for expanded job & talent config ---
	var gs: Node = root.get_node_or_null("GameState")
	var prev_state: CycleStateData = gs.call("get_cycle_state") if gs != null else null
	if gs != null:
		st.talent_points = 20
		gs.call("set_cycle_state", st)
	var local_session := GameSession.new()
	local_session.apply_job_talents(st, true)
	var view: Control = load("res://scenes/town/JobTalentView.tscn").instantiate()
	view.set("session", local_session)
	root.add_child(view)
	await process_frame
	view.call("refresh")
	await process_frame

	_assert_true(_find_named_node(view, "JobButton_paladin") != null and _find_named_node(view, "JobButton_monk") != null,
		"JOB-EXT UI creates JobButton cards dynamically for new jobs")
	_assert_true(_find_named_node(view, "TalentButton_tal_pal_banner") != null and _find_named_node(view, "TalentButton_tal_monk_iron") != null,
		"JOB-EXT UI creates talent buttons dynamically for custom branches")

	var monk_btn := _find_named_node(view, "JobButton_monk") as Button
	if monk_btn != null:
		monk_btn.emit_signal("pressed")
		await process_frame
	_assert_true(st.protagonist_job_id == &"monk", "JOB-EXT clicking dynamically created monk job card switches job")

	var monk_tal_btn := _find_named_node(view, "TalentButton_tal_monk_iron") as Button
	if monk_tal_btn != null and not monk_tal_btn.disabled:
		monk_tal_btn.emit_signal("pressed")
		await process_frame
	_assert_true(st.unlocked_talents.has(&"tal_monk_iron"), "JOB-EXT clicking dynamically created monk talent learns it")

	root.remove_child(view)
	view.free()
	if gs != null and prev_state != null:
		gs.call("set_cycle_state", prev_state)
	JobTalentSystem.reload_from_file()


func _find_named_node(n: Node, target_name: String) -> Node:
	if n.name == target_name:
		return n
	for c in n.get_children():
		var found := _find_named_node(c, target_name)
		if found != null:
			return found
	return null
