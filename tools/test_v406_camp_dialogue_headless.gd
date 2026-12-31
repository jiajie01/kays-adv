extends SceneTree

## V4-06 self-test: dynamic campfire dialogue + lightweight narrative cues.
## Locks the pure CampResolver perspective/role/hint contract (with rng injection),
## QuestManager narrative signals, and the live MainController/CampView presentation.

var _passed: int = 0
var _failures: Array[String] = []
var _captured_completed: Array[String] = []
var _captured_evolved: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test_resolver_perspectives()
	_test_resolver_context_hints()
	_test_resolver_rest_dialogue()
	await _test_narrative_signals()
	await _test_live_ui()
	await _test_v415_extensions()
	print("=== V4-06 Camp Dialogue Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		print("  FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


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
	_assert_true(not cond, label)


func _make_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _hero(uid: StringName = &"hero_1", role: String = "vanguard_breaker") -> Dictionary:
	return {"id": uid, "role": role, "hp": 20, "max_hp": 40, "stress": 40}


func _test_resolver_perspectives() -> void:
	_assert_eq(CampResolver.dialogue_mode([]), CampResolver.DIALOGUE_MODE_SOLO,
		"V4-06 empty roster falls back to solo perspective")
	_assert_eq(CampResolver.dialogue_mode([_hero()]), CampResolver.DIALOGUE_MODE_SOLO,
		"V4-06 one hero uses solo perspective")
	_assert_eq(CampResolver.dialogue_mode([_hero(), _hero(&"hero_2", "tide_sorceress")]),
		CampResolver.DIALOGUE_MODE_DUO, "V4-06 two heroes use duo perspective")
	_assert_eq(CampResolver.dialogue_mode([
		_hero(), _hero(&"hero_2", "tide_sorceress"), _hero(&"hero_3", "ranger")
	]), CampResolver.DIALOGUE_MODE_SQUAD, "V4-06 three heroes use squad perspective")

	_assert_eq(CampResolver.dialogue_mode_label(&"solo"), "单人独白", "V4-06 solo label")
	_assert_eq(CampResolver.dialogue_mode_label(&"duo"), "双人互动", "V4-06 duo label")
	_assert_eq(CampResolver.dialogue_mode_label(&"squad"), "小队闲谈", "V4-06 squad label")
	_assert_eq(CampResolver.dialogue_mode_label(&"none"), "营地独白", "V4-06 unknown mode label fallback")

	_assert_eq(CampResolver.dialogue_pool([_hero()]), CampResolver.SOLO_DIALOGUES,
		"V4-06 solo pool selected")
	_assert_eq(CampResolver.dialogue_pool([_hero(), _hero(&"hero_2", "tide_sorceress")]),
		CampResolver.DUO_DIALOGUES, "V4-06 duo pool selected")
	_assert_eq(CampResolver.dialogue_pool([
		_hero(), _hero(&"hero_2", "tide_sorceress"), _hero(&"hero_3", "ranger")
	]), CampResolver.SQUAD_DIALOGUES, "V4-06 squad pool selected")

	for pool in [CampResolver.SOLO_DIALOGUES, CampResolver.DUO_DIALOGUES,
			CampResolver.SQUAD_DIALOGUES, CampResolver.DIALOGUES]:
		_assert_true(pool.size() >= 3, "V4-06 dialogue pool has >= 3 variants")
		for line in pool:
			_assert_false(str(line).is_empty(), "V4-06 dialogue line is non-empty")

	var solo_all: Dictionary = {}
	for line in CampResolver.SOLO_DIALOGUES:
		_assert_false(solo_all.has(line), "V4-06 solo pool lines are distinct")
		_assert_true(str(line).contains("凯"), "V4-06 solo monologue centers on Kai")
		solo_all[line] = true
	for line in CampResolver.DUO_DIALOGUES:
		_assert_true(str(line).contains("凯") and str(line).contains("溟月"),
			"V4-06 duo dialogue features both heroes")
	for line in CampResolver.SQUAD_DIALOGUES:
		_assert_true(str(line).contains("小队") or str(line).contains("轮流守夜") or str(line).contains("火光围成一圈"),
			"V4-06 squad dialogue depicts group interaction")

	# Role-aware follow-up lines.
	_assert_eq(CampResolver.role_lines([_hero()], 3),
		["凯：「补给还稳，今晚可以多看一页地图。」"], "V4-06 solo Kai line at sufficient supplies")
	_assert_eq(CampResolver.role_lines([_hero()], 1),
		["凯：「白饭见底了……明天的路得省着点走。」"], "V4-06 solo Kai line at low supplies")
	_assert_eq(CampResolver.role_lines([_hero()], 2), [],
		"V4-06 solo Kai has no extra line at mid supplies")
	_assert_eq(CampResolver.role_lines([_hero(), _hero(&"hero_2", "tide_sorceress")], 3),
		["溟月：「收到，共鸣频道已经对齐啦～」"], "V4-06 Mingyue sufficient-supply line preserved")
	_assert_eq(CampResolver.role_lines([_hero(), _hero(&"hero_2", "tide_sorceress")], 0),
		["溟月：「对不起，白饭不够，潮汐要散掉啦……」"], "V4-06 Mingyue low-supply apology preserved")
	_assert_eq(CampResolver.role_lines([_hero(), _hero(&"hero_2", "tide_sorceress")], 2),
		["溟月：「白饭还够撑一阵，我把潮汐调稳些。」"], "V4-06 Mingyue mid-supply line")
	_assert_eq(CampResolver.role_lines([_hero(), _hero(&"hero_3", "ranger")], 4),
		["同伴：「火还亮着，明天的路线就还走得通。」"], "V4-06 generic companion line without Mingyue")
	_assert_eq(CampResolver.role_lines([_hero(&"h3", "tide_sorceress")], 3),
		["溟月：「收到，共鸣频道已经对齐啦～」"], "V4-06 tide_sorceress role triggers Mingyue line")


func _test_resolver_context_hints() -> void:
	_assert_eq(CampResolver.context_hint({}), CampResolver.HINT_CALM,
		"V4-06 calm hint when no pressing context")
	_assert_eq(CampResolver.context_hint({"urgent_title": "悬赏：哥布林头目", "urgent_days_left": 1}),
		"时限告急｜悬赏：哥布林头目 仅剩 1 日，休整前先想清路线。",
		"V4-06 urgent deadline hint")
	_assert_true(CampResolver.context_hint({"completed_title": "勘测：古代遗迹"}).contains("委托达成"),
		"V4-06 quest completion hint")
	_assert_true(CampResolver.context_hint({
		"completed_title": "勘测：古代遗迹", "evolved_title": "危机：裂隙失控"
	}).contains("危机演化"), "V4-06 crisis evolution outranks completion")
	_assert_true(CampResolver.context_hint({
		"evolved_title": "危机：裂隙失控", "boss_pending": true
	}).contains("终末守望者"), "V4-06 boss pre-battle hint outranks evolution")
	_assert_true(CampResolver.context_hint({"urgent_days_left": -5, "urgent_title": ""}) == CampResolver.HINT_CALM,
		"V4-06 negative days with no title stays calm")


func _test_resolver_rest_dialogue() -> void:
	var resolver := CampResolver.new()
	var solo_a: Array[Dictionary] = [_hero()]
	var solo_b: Array[Dictionary] = [_hero()]
	var res_a := resolver.resolve_rest(solo_a, 4, _make_rng(1234))
	var res_b := resolver.resolve_rest(solo_b, 4, _make_rng(1234))
	_assert_eq(str(res_a["dialogue"]), str(res_b["dialogue"]),
		"V4-06 injected rng gives deterministic solo dialogue")
	_assert_true(CampResolver.SOLO_DIALOGUES.has(str(res_a["dialogue"])),
		"V4-06 solo rest picks from solo pool")
	_assert_eq(StringName(str(res_a["dialogue_mode"])), &"solo", "V4-06 solo rest reports mode")
	_assert_eq(res_a["role_lines"], ["凯：「补给还稳，今晚可以多看一页地图。」"],
		"V4-06 solo rest role line")
	_assert_eq(int(solo_a[0]["hp"]), 30, "V4-06 core heal ratio still 25%")
	_assert_eq(int(solo_a[0]["stress"]), 20, "V4-06 core stress relief still 20")

	var duo_a: Array[Dictionary] = [_hero(), _hero(&"hero_2", "tide_sorceress")]
	var duo_res := resolver.resolve_rest(duo_a, 4, _make_rng(77))
	_assert_true(CampResolver.DUO_DIALOGUES.has(str(duo_res["dialogue"])),
		"V4-06 duo rest picks from duo pool")
	_assert_eq(StringName(str(duo_res["dialogue_mode"])), &"duo", "V4-06 duo rest reports mode")
	_assert_eq(duo_res["role_lines"], ["溟月：「收到，共鸣频道已经对齐啦～」"],
		"V4-06 duo rest supplies 4->3 uses sufficient line")
	_assert_eq(int(duo_res["supplies_left"]), 3, "V4-06 rest consumes one supply")

	var squad: Array[Dictionary] = [
		_hero(), _hero(&"hero_2", "tide_sorceress"), _hero(&"hero_3", "ranger")
	]
	var squad_res := resolver.resolve_rest(squad, 1, _make_rng(19))
	_assert_true(CampResolver.SQUAD_DIALOGUES.has(str(squad_res["dialogue"])),
		"V4-06 squad rest picks from squad pool")
	_assert_eq(StringName(str(squad_res["dialogue_mode"])), &"squad", "V4-06 squad rest reports mode")
	_assert_eq(squad_res["role_lines"], ["溟月：「对不起，白饭不够，潮汐要散掉啦……」"],
		"V4-06 squad rest supplies 1->0 uses apology line")

	var seen_solo: Dictionary = {}
	var seen_duo: Dictionary = {}
	for seed in range(1, 31):
		var r1: Array[Dictionary] = [_hero()]
		var r2: Array[Dictionary] = [_hero(), _hero(&"hero_2", "tide_sorceress")]
		seen_solo[str(resolver.resolve_rest(r1, 3, _make_rng(seed))["dialogue"])] = true
		seen_duo[str(resolver.resolve_rest(r2, 3, _make_rng(seed))["dialogue"])] = true
	_assert_eq(seen_solo.size(), CampResolver.SOLO_DIALOGUES.size(),
		"V4-06 seeded solo rolls cover the whole solo pool")
	_assert_eq(seen_duo.size(), CampResolver.DUO_DIALOGUES.size(),
		"V4-06 seeded duo rolls cover the whole duo pool")

	var fail_res := resolver.resolve_rest([_hero()], 0, _make_rng(7))
	_assert_false(bool(fail_res["ok"]), "V4-06 rest blocked without supplies")
	_assert_eq(str(fail_res["dialogue"]), "", "V4-06 failed rest has empty dialogue")
	_assert_eq(StringName(str(fail_res["dialogue_mode"])), &"none", "V4-06 failed rest mode is none")
	_assert_eq((fail_res["role_lines"] as Array).size(), 0, "V4-06 failed rest has no role lines")


func _on_completed_capture(_quest_id: StringName, title: String) -> void:
	_captured_completed.append(title)


func _on_evolved_capture(_from_id: StringName, _to_id: StringName, title: String) -> void:
	_captured_evolved.append(title)


func _test_narrative_signals() -> void:
	var bus: Node = root.get_node_or_null("EventBus")
	var gs: Node = root.get_node_or_null("GameState")
	var qm: Node = root.get_node_or_null("QuestManager")
	_assert_true(bus != null and gs != null and qm != null, "V4-06 autoloads exist")
	if bus == null or gs == null or qm == null:
		return
	qm.call("register_quest_templates", GameSession.new().quest_templates)
	var st: CycleStateData = gs.call("get_cycle_state")
	var saved_state := st.quest_states.duplicate(true)
	var saved_day := st.current_day
	st.quest_states.clear()
	_captured_completed.clear()
	_captured_evolved.clear()
	bus.connect("quest_completed", Callable(self, "_on_completed_capture"))
	bus.connect("quest_evolved", Callable(self, "_on_evolved_capture"))

	_assert_true(bool(qm.call("accept_quest", &"survey_ruins")), "V4-06 accept survey quest")
	_assert_true(bool(qm.call("complete_quest", &"survey_ruins")), "V4-06 complete survey quest")
	_assert_eq(_captured_completed, ["勘测：古代遗迹"],
		"V4-06 complete_quest emits quest_completed with title")

	_assert_true(bool(qm.call("accept_quest", &"bounty_goblin_chief")), "V4-06 accept bounty quest")
	st.quest_states["bounty_goblin_chief"]["days_left"] = 1
	gs.call("advance_days", 1)
	_assert_eq(_captured_evolved, ["危机：村庄防御战"],
		"V4-06 quest expiry evolution emits quest_evolved with successor title")
	_assert_eq(String(st.quest_states["bounty_goblin_chief"].get("status", "")), "expired",
		"V4-06 expired quest marked expired after evolution")
	_assert_eq(String(st.quest_states["crisis_village_siege"].get("status", "")), "active",
		"V4-06 successor crisis quest auto-accepted")

	bus.disconnect("quest_completed", Callable(self, "_on_completed_capture"))
	bus.disconnect("quest_evolved", Callable(self, "_on_evolved_capture"))
	st.quest_states = saved_state
	st.current_day = saved_day


func _test_live_ui() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var qm := root.get_node_or_null("QuestManager")
	var banner_panel := main.get_node_or_null("EventBannerPanel") as PanelContainer
	var banner := main.get_node_or_null("EventBannerPanel/EventBanner") as Label
	var mute := main.get_node_or_null("MuteButton") as Button
	_assert_true(banner_panel != null and banner != null, "V4-06 Main renders EventBanner")
	_assert_true(mute != null, "V4-06 Main still renders MuteButton")

	if banner_panel != null and banner != null and mute != null:
		var rect := banner_panel.get_global_rect()
		var mute_rect := mute.get_global_rect()
		_assert_false(banner_panel.visible, "V4-06 banner hidden initially")
		_assert_true(rect.position.x >= 0.0 and rect.position.y >= 0.0,
			"V4-06 banner anchored inside viewport")
		_assert_true(rect.end.x <= 1280.5 and rect.end.y <= 720.5,
			"V4-06 banner fits 1280x720 viewport")
		_assert_true(rect.position.y >= mute_rect.end.y,
			"V4-06 banner stays below mute button")

		# Quest completion cue.
		_assert_true(bool(qm.call("accept_quest", &"survey_ruins")), "V4-06 live accept survey")
		_assert_true(bool(qm.call("complete_quest", &"survey_ruins")), "V4-06 live complete survey")
		_assert_true(banner_panel.visible and banner.text.contains("委托完成 · 勘测：古代遗迹"),
			"V4-06 quest completion shows event banner")
		_assert_true(str(session.event_log.back()).contains("委托完成：勘测：古代遗迹"),
			"V4-06 quest completion logged once")

		# Crisis evolution cue.
		_assert_true(bool(qm.call("accept_quest", &"bounty_goblin_chief")), "V4-06 live accept bounty")
		var gs: Node = root.get_node_or_null("GameState")
		var st: CycleStateData = gs.call("get_cycle_state")
		st.quest_states["bounty_goblin_chief"]["days_left"] = 1
		gs.call("advance_days", 1)
		_assert_true(banner.text.contains("危机演化 · 危机：村庄防御战"),
			"V4-06 crisis evolution shows event banner")
		var crisis_logged := false
		for entry in session.event_log:
			if str(entry).contains("危机演化：悬赏：哥布林头目 → 危机：村庄防御战"):
				crisis_logged = true
		_assert_true(crisis_logged,
			"V4-06 crisis evolution logged with predecessor and successor")

		# CampView dynamic perspective, role lines, and situation hint.
		main.call("show_screen", &"camp")
		await process_frame
		var camp: Control = main.get("screens")[&"camp"]
		var mode_label: Label = camp.get("_mode_label")
		var hint_label: Label = camp.get("_hint_label")
		var dialogue_label: Label = camp.get("_dialogue_label")
		_assert_true(mode_label != null and hint_label != null and dialogue_label != null,
			"V4-06 CampView renders mode/hint labels")
		if mode_label != null and hint_label != null and dialogue_label != null:
			_assert_true(mode_label.text.contains("双人互动") and mode_label.text.contains("2 人"),
				"V4-06 CampView shows duo perspective for two heroes")
			_assert_true(hint_label.text.contains("危机演化"),
				"V4-06 CampView hint reflects recent crisis evolution")

			var duo_backup := session.roster.duplicate(true)
			session.roster = [duo_backup[0].duplicate(true)]
			camp.call("refresh")
			_assert_true(mode_label.text.contains("单人独白") and mode_label.text.contains("1 人"),
				"V4-06 CampView switches to solo perspective for one hero")

			session.set_supplies(4)
			camp.call("_on_rest")
			_assert_true(CampResolver.SOLO_DIALOGUES.has(dialogue_label.text.split("\n")[0]) or
				dialogue_label.text.contains("凯"),
				"V4-06 solo rest shows Kai monologue")
			_assert_true(dialogue_label.text.contains("凯：「补给还稳"),
				"V4-06 solo rest appends Kai supply line")

			session.roster = duo_backup
			session.set_supplies(1)
			camp.call("refresh")
			camp.call("_on_rest")
			_assert_true(mode_label.text.contains("双人互动"),
				"V4-06 CampView restores duo perspective")
			_assert_true(dialogue_label.text.contains("对不起，白饭不够"),
				"V4-06 duo low-supply rest shows Mingyue apology")

			# Boss pre-battle cue and camp hint.
			session.pending_boss_id = &"boss_abyss_warden"
			main.call("show_screen", &"battle")
			_assert_true(banner.text.contains("决战将至") and banner.text.contains("终末守望者"),
				"V4-06 final boss entry shows pre-battle banner")
			_assert_false(banner_panel.visible,
				"V4-15 final boss banner panel stays hidden on battle screen")
			_assert_true(str(session.event_log.back()).contains("战前提示：终末守望者"),
				"V4-06 final boss entry logs pre-battle cue")
			var log_size := session.event_log.size()
			main.call("show_screen", &"battle")
			_assert_eq(session.event_log.size(), log_size,
				"V4-06 repeated boss screen switch does not duplicate cue")
			main.call("show_screen", &"camp")
			_assert_true(hint_label.text.contains("战前提示"),
				"V4-06 CampView hint reflects pending boss battle")

	main.queue_free()
	await process_frame


func _test_v415_extensions() -> void:
	var mingyue := _hero(&"hero_2", "tide_sorceress")
	var duo: Array = [_hero(), mingyue]
	# 1. Legacy 2-arg role_lines contract untouched.
	_assert_eq(CampResolver.role_lines([_hero()], 3),
		["凯：「补给还稳，今晚可以多看一页地图。」"], "V4-15 role_lines solo Lv3 unchanged")
	_assert_eq(CampResolver.role_lines(duo, 3),
		["溟月：「收到，共鸣频道已经对齐啦～」"], "V4-15 role_lines duo supplies 3 unchanged")
	_assert_eq(CampResolver.role_lines(duo, 0),
		["溟月：「对不起，白饭不够，潮汐要散掉啦……」"], "V4-15 role_lines duo supplies 0 unchanged")
	_assert_eq(CampResolver.role_lines(duo, 2),
		["溟月：「白饭还够撑一阵，我把潮汐调稳些。」"], "V4-15 role_lines duo supplies 2 unchanged")
	_assert_eq(CampResolver.SOLO_DIALOGUES.size(), 3, "V4-15 SOLO_DIALOGUES size unchanged")
	_assert_eq(CampResolver.DUO_DIALOGUES.size(), 3, "V4-15 DUO_DIALOGUES size unchanged")
	_assert_eq(CampResolver.SQUAD_DIALOGUES.size(), 3, "V4-15 SQUAD_DIALOGUES size unchanged")

	# 2. bond_lines gating, tiers, and rng determinism.
	_assert_eq(CampResolver.bond_lines([_hero()], 4), [] as Array[String],
		"V4-15 bond_lines empty without Mingyue")
	_assert_eq(CampResolver.bond_lines(duo, 0), [] as Array[String],
		"V4-15 bond_lines empty at bond_level 0")
	var lv1 := CampResolver.bond_lines(duo, 1)
	var lv4 := CampResolver.bond_lines(duo, 4)
	var lv5 := CampResolver.bond_lines(duo, 5)
	_assert_true(lv1.size() == 1 and lv4.size() == 1 and lv5.size() == 1,
		"V4-15 bond_lines returns one line for active bond tiers")
	_assert_true(lv1 != lv4 and lv4 != lv5 and lv1 != lv5,
		"V4-15 bond_lines tiers return distinct content")
	var pool_1: Array = CampResolver.BOND_LINES[&"initial"]
	var pool_4: Array = CampResolver.BOND_LINES[&"resonance"]
	_assert_true(pool_1.has(lv1[0]) and pool_4.has(lv4[0]),
		"V4-15 bond_lines picks from matching tier pools")
	var r1 := _make_rng(42)
	var r2 := _make_rng(42)
	_assert_eq(CampResolver.bond_lines(duo, 4, r1), CampResolver.bond_lines(duo, 4, r2),
		"V4-15 bond_lines deterministic with same rng seed")
	var seen_bond: Dictionary = {}
	var roll_rng := _make_rng(99)
	for _i in range(20):
		seen_bond[CampResolver.bond_lines(duo, 3, roll_rng)[0]] = true
	_assert_true(seen_bond.size() >= 2, "V4-15 injected rng covers multiple bond variants")

	# 3. story_lines branches.
	_assert_eq(CampResolver.story_lines({}), [] as Array[String],
		"V4-15 story_lines empty context returns empty")
	var boss_line := CampResolver.story_lines({"boss_cleared": true})
	_assert_true(boss_line.size() == 1 and (CampResolver.STORY_LINES[&"victory_boss"] as Array).has(boss_line[0]),
		"V4-15 story_lines boss_cleared hits victory_boss branch")
	var crisis_line := CampResolver.story_lines({"evolved_title": "危机：村庄防御战"})
	_assert_true(crisis_line.size() == 1 and (CampResolver.STORY_LINES[&"crisis"] as Array).has(crisis_line[0]),
		"V4-15 story_lines evolved_title hits crisis branch")
	var legacy_line := CampResolver.story_lines({"in_cycle": 2})
	_assert_true(legacy_line.size() == 1 and (CampResolver.STORY_LINES[&"legacy"] as Array).has(legacy_line[0]),
		"V4-15 story_lines in_cycle=2 hits legacy branch")
	var token_line := CampResolver.story_lines({"legacy_tokens": 3})
	_assert_true(token_line.size() == 1 and (CampResolver.STORY_LINES[&"legacy"] as Array).has(token_line[0]),
		"V4-15 story_lines legacy_tokens>0 hits legacy branch")

	# 4. resolve_rest bonuses opt-in merge and default preservation.
	var resolver := CampResolver.new()
	var base_duo_a: Array[Dictionary] = [_hero(), mingyue.duplicate()]
	var base_duo_b: Array[Dictionary] = [_hero(), mingyue.duplicate()]
	var rest_base := resolver.resolve_rest(base_duo_a, 4, _make_rng(77))
	_assert_eq(rest_base["role_lines"], CampResolver.role_lines(duo, 3),
		"V4-15 resolve_rest without new bonuses keeps exact role_lines")
	_assert_eq(rest_base["bond_lines"], [] as Array[String],
		"V4-15 resolve_rest without bond_level has empty bond_lines")
	_assert_eq(rest_base["story_lines"], [] as Array[String],
		"V4-15 resolve_rest without story_context has empty story_lines")

	var ext_duo_a: Array[Dictionary] = [_hero(), mingyue.duplicate()]
	var ext_duo_b: Array[Dictionary] = [_hero(), mingyue.duplicate()]
	var rest_ext := resolver.resolve_rest(ext_duo_a, 4, _make_rng(77),
		{"bond_level": 4, "story_context": {"boss_cleared": true}})
	var rest_ext_b := resolver.resolve_rest(ext_duo_b, 4, _make_rng(77),
		{"bond_level": 4, "story_context": {"boss_cleared": true}})
	_assert_eq(rest_ext["role_lines"], rest_ext_b["role_lines"],
		"V4-15 resolve_rest extended role_lines deterministic under same seed")
	_assert_true((rest_ext["role_lines"] as Array).size() > (rest_base["role_lines"] as Array).size(),
		"V4-15 resolve_rest extended role_lines longer than base")
	var base_prefix := rest_base["role_lines"] as Array
	var ext_merged := rest_ext["role_lines"] as Array
	_assert_eq(ext_merged.slice(0, base_prefix.size()), base_prefix,
		"V4-15 resolve_rest base role_lines stay first in order")
	for b_line in rest_ext["bond_lines"]:
		_assert_true(ext_merged.has(b_line), "V4-15 merged role_lines contains bond_lines item")
	for s_line in rest_ext["story_lines"]:
		_assert_true(ext_merged.has(s_line), "V4-15 merged role_lines contains story_lines item")
	_assert_true(CampResolver.DUO_DIALOGUES.has(str(rest_ext["dialogue"])),
		"V4-15 extended resolve_rest main dialogue still from DUO_DIALOGUES")

	# 5. Live Main boss banner suppression + non-boss banner recovery + CampView integration.
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var banner_panel := main.get_node_or_null("EventBannerPanel") as PanelContainer
	var banner := main.get_node_or_null("EventBannerPanel/EventBanner") as Label
	_assert_true(banner_panel != null and banner != null, "V4-15 live Main EventBanner exists")

	if banner_panel != null and banner != null:
		main.call("show_event_banner", "残留提示 · 入战前应清除", 6.0)
		_assert_true(banner_panel.visible, "V4-15 pre-battle non-boss banner visible before battle")
		session.pending_boss_id = &"boss_abyss_warden"
		main.call("show_screen", &"battle")
		await process_frame
		_assert_false(banner_panel.visible,
			"V4-15 Boss battle top-right banner panel not visible")
		_assert_true(banner.text.contains("决战将至") and banner.text.contains("终末守望者"),
			"V4-15 Boss banner text still contains boss cue for compatibility")
		_assert_eq(str(banner.text), "决战将至 · 终末守望者",
			"V4-15 Boss banner exact text preserved")
		_assert_true(str(session.event_log.back()).contains("战前提示：终末守望者"),
			"V4-15 Boss pre-battle log written")
		_assert_eq(str(main.get("_last_suppressed_boss_banner")), "决战将至 · 终末守望者",
			"V4-15 _last_suppressed_boss_banner recorded")
		_assert_true(bool(main.get_script().call("boss_banner_suppressed_on_battle")),
			"V4-15 boss_banner_suppressed_on_battle() returns true")
		var boss_log_size := session.event_log.size()
		main.call("show_screen", &"battle")
		_assert_eq(session.event_log.size(), boss_log_size,
			"V4-15 repeated Boss screen switch does not duplicate log")
		_assert_false(banner_panel.visible,
			"V4-15 repeated Boss screen switch keeps banner panel hidden")

		# Switch to non-boss screen: quest_completed banner works normally again.
		main.call("show_screen", &"town")
		main.call("_on_quest_completed", &"v415_check_quest", "共鸣试炼")
		await process_frame
		_assert_true(banner_panel.visible and banner.text == "委托完成 · 共鸣试炼",
			"V4-15 quest_completed EventBanner still shows on non-battle screen")

		# CampView live rest with high bond + story context.
		var gs: Node = root.get_node_or_null("GameState")
		var st: CycleStateData = gs.call("get_cycle_state")
		var saved_bonds: Dictionary = st.hero_bond_levels.duplicate(true)
		var saved_flags: Array[StringName] = st.world_flags.duplicate()
		session.pending_boss_id = &""
		st.hero_bond_levels["hero_2"] = 4
		if not st.world_flags.has(&"abyss_warden_slain"):
			st.world_flags.append(&"abyss_warden_slain")
		session.roster = [_hero(), mingyue.duplicate()]
		session.set_supplies(6)
		main.call("show_screen", &"camp")
		await process_frame
		var camp: Control = main.get("screens")[&"camp"]
		camp.call("_on_rest")
		var dialogue_label: Label = camp.get("_dialogue_label")
		_assert_true(CampResolver.DUO_DIALOGUES.has(dialogue_label.text.split("\n")[0]),
			"V4-15 CampView first dialogue line is still main DUO_DIALOGUES entry")
		var has_bond_fragment := false
		for line in CampResolver.BOND_LINES[&"resonance"]:
			if dialogue_label.text.contains(str(line)):
				has_bond_fragment = true
		_assert_true(has_bond_fragment,
			"V4-15 CampView rest dialogue includes bond Lv4 line")
		var has_story_fragment := false
		for line in CampResolver.STORY_LINES[&"victory_boss"]:
			if dialogue_label.text.contains(str(line)):
				has_story_fragment = true
		_assert_true(has_story_fragment,
			"V4-15 CampView rest dialogue includes boss_cleared story line")
		var lines_shown := dialogue_label.text.split("\n").size()
		_assert_true(lines_shown <= 5,
			"V4-15 CampView dialogue stays compact (<= 5 lines)")

		st.hero_bond_levels = saved_bonds
		st.world_flags = saved_flags

	main.queue_free()
	await process_frame
