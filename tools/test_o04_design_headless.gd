extends SceneTree

## O-04 self-test: delay cap (2 per target per battle), Haste speed path,
## light modifiers consumed by battle & dungeon, facing / back attack,
## and facility upgrades (pure logic + TownHub/CampView/BattleScene wiring).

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
	_assert_true(not cond, label)


func _make_rng(seed_val: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	return rng


func _has_event(events: Array[Dictionary], ev_type: StringName) -> bool:
	for ev in events:
		if StringName(str(ev.get("type", ""))) == ev_type:
			return true
	return false


func _first_damage_event(events: Array[Dictionary]) -> Dictionary:
	for ev in events:
		if StringName(str(ev.get("type", ""))) == &"damage":
			return ev
	return {}


func _catalog() -> Dictionary:
	var out: Dictionary = {}
	var dir := DirAccess.open("res://data/skills")
	if dir == null:
		return out
	for file in dir.get_files():
		if not file.ends_with(".tres"):
			continue
		var res: SkillData = load("res://data/skills/%s" % file)
		if res != null and res.id != &"":
			out[res.id] = res.to_spec()
	return out


func _reset_facilities(st: CycleStateData) -> void:
	st.building_levels = {"sanitarium": 1, "guild_board": 1, "forge": 1}


func _make_lab() -> Dictionary:
	var board := GridBoard.new(7, 3)
	var at_queue := ATQueue.new()
	var unit_states := {
		&"hero": {"id": &"hero", "name": "测试英雄", "hp": 100, "max_hp": 100, "cp": 100, "stress": 0, "atk": 20, "speed": 12.0, "is_player": true},
		&"enemy": {"id": &"enemy", "name": "测试敌人", "hp": 500, "max_hp": 500, "cp": 0, "stress": 0, "atk": 10, "speed": 10.0, "is_player": false},
	}
	board.place_unit(&"hero", Vector2i(0, 1))
	board.place_unit(&"enemy", Vector2i(3, 1))
	at_queue.register_unit(&"hero", true, 12.0, 50.0)
	at_queue.register_unit(&"enemy", false, 10.0, 80.0)
	return {
		"board": board,
		"at_queue": at_queue,
		"states": unit_states,
		"resolver": CombatResolver.new(),
	}


func _single_hit_spec(extra: Dictionary = {}) -> Dictionary:
	var spec := {
		"id": &"o04_hit",
		"cp_cost": 0,
		"cp_gain_on_hit": 0,
		"damage_ratio": 1.0,
		"stress_delta": 0,
		"shape": &"single",
		"radius": 1,
		"push_distance": 0,
		"delay_at": 0.0,
		"stun": false,
		"friendly_fire": false,
	}
	for k in extra:
		spec[k] = extra[k]
	return spec


func _test_delay_cap() -> void:
	var q := ATQueue.new()
	q.register_unit(&"a", true, 10.0, 80.0)
	q.register_unit(&"b", true, 10.0, 80.0)
	_assert_eq(ATQueue.MAX_DELAY_PER_TARGET, 2, "O-04 delay cap constant is 2")
	_assert_true(q.apply_delay(&"a", 25.0), "O-04 first delay applied")
	_assert_true(is_equal_approx(float(q.get_entry_snapshot(&"a")["at_progress"]), 55.0), "O-04 first delay pushes AT 80 -> 55")
	_assert_true(q.apply_delay(&"a", 45.0), "O-04 second delay applied")
	_assert_eq(q.get_delay_count(&"a"), 2, "O-04 delay counter reaches 2")
	_assert_false(q.apply_delay(&"a", 25.0), "O-04 third delay on same target rejected")
	_assert_true(is_equal_approx(float(q.get_entry_snapshot(&"a")["at_progress"]), 10.0), "O-04 rejected delay leaves AT unchanged at 10")
	_assert_true(q.apply_delay(&"b", 25.0), "O-04 delay cap is tracked per target")
	_assert_eq(int(q.get_entry_snapshot(&"a")["delay_count"]), 2, "O-04 snapshot exposes delay count")
	_assert_eq(q.get_delay_count(&"b"), 1, "O-04 other target has independent count")

	var lab := _make_lab()
	var board: GridBoard = lab["board"]
	var at_queue: ATQueue = lab["at_queue"]
	var states: Dictionary = lab["states"]
	var resolver: CombatResolver = lab["resolver"]
	var rng := _make_rng(11)
	var delay_skill := _single_hit_spec({"delay_at": 25.0})
	var out1: Dictionary = resolver.resolve_action(&"hero", delay_skill, Vector2i(3, 1), board, at_queue, states, rng)
	_assert_true(_has_event(out1["events"], &"delay_applied"), "O-04 resolver applies first delay")
	_assert_true(is_equal_approx(float(at_queue.get_entry_snapshot(&"enemy")["at_progress"]), 55.0), "O-04 resolver pushes enemy AT 80 -> 55")
	var out2: Dictionary = resolver.resolve_action(&"hero", delay_skill, Vector2i(3, 1), board, at_queue, states, rng)
	_assert_true(_has_event(out2["events"], &"delay_applied"), "O-04 resolver applies second delay")
	_assert_true(is_equal_approx(float(at_queue.get_entry_snapshot(&"enemy")["at_progress"]), 30.0), "O-04 resolver pushes enemy AT 55 -> 30")
	var out3: Dictionary = resolver.resolve_action(&"hero", delay_skill, Vector2i(3, 1), board, at_queue, states, rng)
	_assert_true(_has_event(out3["events"], &"delay_capped"), "O-04 resolver reports delay_capped on third hit")
	_assert_false(_has_event(out3["events"], &"delay_applied"), "O-04 capped hit emits no delay_applied")
	_assert_true(is_equal_approx(float(at_queue.get_entry_snapshot(&"enemy")["at_progress"]), 30.0), "O-04 enemy AT stays at 30 after capped delay")
	_assert_eq(int(states[&"enemy"]["hp"]), 440, "O-04 capped delay still deals damage on all 3 hits (500 -> 440)")

	# Haste progress does not consume the delay cap.
	var hero_at := float(at_queue.get_entry_snapshot(&"hero")["at_progress"])
	_assert_true(at_queue.apply_haste_progress(&"hero", 20.0), "O-04 haste progress applied")
	_assert_true(is_equal_approx(float(at_queue.get_entry_snapshot(&"hero")["at_progress"]), hero_at + 20.0), "O-04 haste progress raises AT by 20")
	_assert_eq(at_queue.get_delay_count(&"hero"), 0, "O-04 haste progress does not consume delay cap")


func _test_haste_speed_path() -> void:
	var q := ATQueue.new()
	q.register_unit(&"slow", true, 10.0, 0.0)
	q.register_unit(&"mid", true, 11.0, 0.0)
	_assert_eq(StringName(str(q.preview_order(1)[0]["unit_id"])), &"mid", "O-04 baseline faster unit acts first")
	_assert_true(q.apply_haste_speed(&"slow", 0.3, 2), "O-04 haste speed applied")
	var snap: Dictionary = q.get_entry_snapshot(&"slow")
	_assert_true(is_equal_approx(float(snap["effective_speed"]), 13.0), "O-04 +30% speed gives effective speed 13.0")
	_assert_true(is_equal_approx(float(snap["haste_speed_bonus"]), 0.3), "O-04 snapshot reports speed bonus 0.3")
	_assert_eq(int(snap["haste_rounds_left"]), 2, "O-04 snapshot reports 2 rounds left")
	_assert_eq(StringName(str(q.preview_order(1)[0]["unit_id"])), &"slow", "O-04 hasted unit overtakes in preview_order")
	q.start_round_reset()
	_assert_eq(int(q.get_entry_snapshot(&"slow")["haste_rounds_left"]), 1, "O-04 haste lasts 2 round resets (1 left)")
	_assert_true(is_equal_approx(float(q.get_entry_snapshot(&"slow")["effective_speed"]), 13.0), "O-04 speed bonus active with 1 round left")
	q.start_round_reset()
	_assert_eq(int(q.get_entry_snapshot(&"slow")["haste_rounds_left"]), 0, "O-04 haste expires after 2 rounds")
	_assert_true(is_equal_approx(float(q.get_entry_snapshot(&"slow")["effective_speed"]), 10.0), "O-04 speed returns to base after expiry")

	var catalog := _catalog()
	_assert_true(catalog.has(&"kai_archer_swift_draw"), "O-04 kai_archer_swift_draw exported")
	var swift: Dictionary = catalog[&"kai_archer_swift_draw"]
	_assert_true(is_equal_approx(float(swift.get("haste_speed_pct", 0.0)), 0.2), "O-04 swift_draw exports +20% haste speed")
	_assert_eq(int(swift.get("haste_rounds", 0)), 2, "O-04 swift_draw exports haste duration 2 rounds")
	_assert_true(is_equal_approx(float(swift.get("delay_at", 0.0)), -25.0), "O-04 swift_draw keeps -25 instant haste progress")

	var lab := _make_lab()
	var board: GridBoard = lab["board"]
	var at_queue: ATQueue = lab["at_queue"]
	var states: Dictionary = lab["states"]
	var resolver: CombatResolver = lab["resolver"]
	var hero_at := float(at_queue.get_entry_snapshot(&"hero")["at_progress"])
	var out: Dictionary = resolver.resolve_action(&"hero", swift, Vector2i(0, 1), board, at_queue, states, _make_rng(5))
	_assert_true(_has_event(out["events"], &"haste_speed"), "O-04 resolver emits haste_speed event")
	_assert_true(is_equal_approx(float(at_queue.get_entry_snapshot(&"hero")["at_progress"]) - hero_at, 25.0), "O-04 swift_draw grants +25 AT progress")
	_assert_true(is_equal_approx(float(at_queue.get_entry_snapshot(&"hero")["haste_speed_bonus"]), 0.2), "O-04 swift_draw grants +20% speed buff")
	_assert_eq(int(at_queue.get_entry_snapshot(&"hero")["haste_rounds_left"]), 2, "O-04 speed buff lasts 2 rounds")
	_assert_false(_has_event(out["events"], &"damage"), "O-04 swift_draw deals no damage")


func _test_light_modifiers() -> void:
	var bright := LightSystem.new(100, 0)
	var dim := LightSystem.new(50, 0)
	var dark := LightSystem.new(10, 0)
	_assert_eq(StringName(bright.get_modifiers()["tier"]), &"bright", "O-04 bright tier")
	_assert_eq(StringName(dim.get_modifiers()["tier"]), &"dim", "O-04 dim tier")
	_assert_eq(StringName(dark.get_modifiers()["tier"]), &"dark", "O-04 dark tier")
	_assert_true(is_equal_approx(float(bright.get_modifiers()["encounter_rate_mult"]), 1.0), "O-04 bright encounter rate x1.0")
	_assert_true(is_equal_approx(float(dim.get_modifiers()["encounter_rate_mult"]), 1.25), "O-04 dim encounter rate x1.25")
	_assert_true(is_equal_approx(float(dark.get_modifiers()["encounter_rate_mult"]), 1.5), "O-04 dark encounter rate x1.5")
	_assert_true(is_equal_approx(float(dark.get_modifiers()["enemy_stress_mult"]), 1.5), "O-04 dark enemy stress x1.5 kept")
	_assert_true(is_equal_approx(bright.get_encounter_chance(0.4), 0.4), "O-04 bright encounter chance 0.4 * 1.0")
	_assert_true(is_equal_approx(dim.get_encounter_chance(0.4), 0.5), "O-04 dim encounter chance 0.4 * 1.25")
	_assert_true(is_equal_approx(dark.get_encounter_chance(0.4), 0.6), "O-04 dark encounter chance 0.4 * 1.5")
	_assert_true(is_equal_approx(dark.get_encounter_chance(1.0), 1.0), "O-04 encounter chance clamped to 1.0")
	_assert_true(is_equal_approx(bright.get_encounter_chance(0.0), 0.0), "O-04 zero base chance stays zero")

	# Crit (bright): env player_crit_bonus=1.0 forces a critical hit (+50% damage).
	var lab := _make_lab()
	var res: Dictionary = lab["resolver"].resolve_action(
		&"hero", _single_hit_spec(), Vector2i(3, 1), lab["board"], lab["at_queue"], lab["states"],
		_make_rng(3), {"player_crit_bonus": 1.0, "enemy_stress_mult": 1.0}
	)
	var dmg_ev := _first_damage_event(res["events"])
	_assert_true(bool(dmg_ev.get("crit", false)), "O-04 crit flag set when player_crit_bonus=1.0")
	_assert_eq(int(dmg_ev.get("amount", 0)), 30, "O-04 crit deals 1.5x damage (20 -> 30)")
	_assert_eq(int(lab["states"][&"enemy"]["hp"]), 470, "O-04 enemy HP after crit 500 -> 470")
	_assert_false(bool(dmg_ev.get("back_attack", false)), "O-04 front hit is not flagged as back attack")

	# Neutral (no env): no crit roll, base damage unchanged.
	lab = _make_lab()
	res = lab["resolver"].resolve_action(
		&"hero", _single_hit_spec(), Vector2i(3, 1), lab["board"], lab["at_queue"], lab["states"], _make_rng(3)
	)
	dmg_ev = _first_damage_event(res["events"])
	_assert_false(bool(dmg_ev.get("crit", false)), "O-04 no env means no crit")
	_assert_eq(int(dmg_ev.get("amount", 0)), 20, "O-04 neutral damage stays 20")
	_assert_eq(int(lab["states"][&"enemy"]["hp"]), 480, "O-04 enemy HP after neutral hit 500 -> 480")

	# Dark crit bonus is negative -> clamped to zero, never crits.
	lab = _make_lab()
	res = lab["resolver"].resolve_action(
		&"hero", _single_hit_spec(), Vector2i(3, 1), lab["board"], lab["at_queue"], lab["states"],
		_make_rng(3), {"player_crit_bonus": -0.05, "enemy_stress_mult": 1.5}
	)
	dmg_ev = _first_damage_event(res["events"])
	_assert_false(bool(dmg_ev.get("crit", false)), "O-04 negative crit bonus never crits")
	_assert_eq(int(dmg_ev.get("amount", 0)), 20, "O-04 dark crit penalty keeps base damage 20")

	# Dark enemy stress multiplier applies to stress dealt to enemies (10 + 8 threat) * 1.5 = 27.
	lab = _make_lab()
	var stress_skill := _single_hit_spec({"damage_ratio": 0.0, "stress_delta": 10})
	lab["resolver"].resolve_action(
		&"hero", stress_skill, Vector2i(3, 1), lab["board"], lab["at_queue"], lab["states"],
		_make_rng(3), {"player_crit_bonus": -0.05, "enemy_stress_mult": 1.5}
	)
	_assert_eq(int(lab["states"][&"enemy"]["stress"]), 27, "O-04 dark enemy_stress_mult scales enemy stress 18 -> 27")

	lab = _make_lab()
	lab["resolver"].resolve_action(
		&"hero", stress_skill, Vector2i(3, 1), lab["board"], lab["at_queue"], lab["states"], _make_rng(3)
	)
	_assert_eq(int(lab["states"][&"enemy"]["stress"]), 18, "O-04 neutral enemy stress stays 18")


func _test_facing_and_back_attack() -> void:
	_assert_eq(CombatResolver.default_facing(true), Vector2i.RIGHT, "O-04 player default facing right")
	_assert_eq(CombatResolver.default_facing(false), Vector2i.LEFT, "O-04 enemy default facing left")
	_assert_eq(CombatResolver.get_facing({"is_player": true}), Vector2i.RIGHT, "O-04 get_facing defaults player right")
	_assert_eq(CombatResolver.get_facing({"is_player": false}), Vector2i.LEFT, "O-04 get_facing defaults enemy left")
	_assert_eq(CombatResolver.get_facing({"is_player": false, "facing": Vector2i(0, -1)}), Vector2i(0, -1), "O-04 explicit facing honored")

	# Front attack: enemy at (3,1) faces LEFT toward hero at (0,1).
	var lab := _make_lab()
	var res: Dictionary = lab["resolver"].resolve_action(
		&"hero", _single_hit_spec(), Vector2i(3, 1), lab["board"], lab["at_queue"], lab["states"], _make_rng(3)
	)
	var dmg_ev := _first_damage_event(res["events"])
	_assert_false(bool(dmg_ev.get("back_attack", false)), "O-04 attack into target front is not a back attack")
	_assert_eq(int(dmg_ev.get("amount", 0)), 20, "O-04 front attack deals base damage 20")
	_assert_eq(lab["states"][&"hero"]["facing"], Vector2i.RIGHT, "O-04 attacker faces target after action")

	# Back attack: enemy faces RIGHT (away from hero) -> hero hits from behind, x1.25.
	lab = _make_lab()
	lab["states"][&"enemy"]["facing"] = Vector2i.RIGHT
	res = lab["resolver"].resolve_action(
		&"hero", _single_hit_spec(), Vector2i(3, 1), lab["board"], lab["at_queue"], lab["states"], _make_rng(3)
	)
	dmg_ev = _first_damage_event(res["events"])
	_assert_true(bool(dmg_ev.get("back_attack", false)), "O-04 attack from behind sets back_attack flag")
	_assert_eq(int(dmg_ev.get("amount", 0)), 25, "O-04 back attack deals 1.25x damage (20 -> 25)")
	_assert_eq(int(lab["states"][&"enemy"]["hp"]), 475, "O-04 enemy HP after back attack 500 -> 475")

	# Attacker turns to face a target above it.
	var board := GridBoard.new(7, 3)
	var at_queue := ATQueue.new()
	board.place_unit(&"hero", Vector2i(2, 2))
	board.place_unit(&"enemy", Vector2i(2, 0))
	at_queue.register_unit(&"hero", true, 12.0, 50.0)
	at_queue.register_unit(&"enemy", false, 10.0, 80.0)
	var states := {
		&"hero": {"id": &"hero", "hp": 100, "max_hp": 100, "cp": 100, "stress": 0, "atk": 20, "is_player": true},
		&"enemy": {"id": &"enemy", "hp": 500, "max_hp": 500, "cp": 0, "stress": 0, "atk": 10, "is_player": false},
	}
	CombatResolver.new().resolve_action(&"hero", _single_hit_spec(), Vector2i(2, 0), board, at_queue, states, _make_rng(3))
	_assert_eq(states[&"hero"]["facing"], Vector2i(0, -1), "O-04 attacker turns to face target direction")

	# GridBoard: line AoE projects along facing when target == origin.
	var gb := GridBoard.new(7, 3)
	var left_cells: Array[Vector2i] = []
	for entry in gb.get_aoe_cells(Vector2i(3, 1), Vector2i(3, 1), &"line", 3, Vector2i.LEFT):
		left_cells.append(entry["cell"])
	_assert_eq(left_cells, [Vector2i(3, 1), Vector2i(2, 1), Vector2i(1, 1)], "O-04 self-centered line AoE projects along facing LEFT")
	var right_cells: Array[Vector2i] = []
	for entry in gb.get_aoe_cells(Vector2i(3, 1), Vector2i(3, 1), &"line", 3):
		right_cells.append(entry["cell"])
	_assert_eq(right_cells, [Vector2i(3, 1), Vector2i(4, 1), Vector2i(5, 1)], "O-04 self-centered line AoE defaults to RIGHT")


func _test_facility_logic() -> void:
	var gs := root.get_node_or_null("GameState")
	var qm := root.get_node_or_null("QuestManager")
	var cm := root.get_node_or_null("CycleManager")
	_assert_true(gs != null and qm != null and cm != null, "O-04 GameState/QuestManager/CycleManager exist")
	if gs == null or qm == null or cm == null:
		return
	gs.call("reset_cycle_state", 1)
	var st: CycleStateData = gs.call("get_cycle_state")
	_reset_facilities(st)
	st.gold = 200
	_assert_eq(FacilitySystem.get_level(st, &"sanitarium"), 1, "O-04 default sanitarium level 1")
	_assert_eq(FacilitySystem.get_level(st, &"guild_board"), 1, "O-04 default guild_board level 1")
	_assert_eq(FacilitySystem.get_level(st, &"forge"), 1, "O-04 default forge level 1")
	var eff := FacilitySystem.get_effects(st)
	_assert_true(is_equal_approx(float(eff["quest_gold_mult"]), 1.0), "O-04 baseline quest gold mult 1.0")
	_assert_eq(int(eff["forge_atk_bonus"]), 0, "O-04 baseline forge ATK bonus 0")
	_assert_true(is_zero_approx(float(eff["camp_heal_bonus"])), "O-04 baseline camp heal bonus 0")
	_assert_eq(int(eff["camp_stress_bonus"]), 0, "O-04 baseline camp stress bonus 0")
	_assert_eq(FacilitySystem.get_upgrade_cost(st, &"forge"), 120, "O-04 forge Lv1->2 cost 120")
	_assert_eq(FacilitySystem.get_upgrade_cost(st, &"guild_board"), 100, "O-04 guild board Lv1->2 cost 100")
	_assert_eq(FacilitySystem.get_upgrade_cost(st, &"sanitarium"), 80, "O-04 sanitarium Lv1->2 cost 80")
	_assert_true(FacilitySystem.can_upgrade(st, &"forge"), "O-04 forge upgrade affordable at 200 gold")
	_assert_true(FacilitySystem.upgrade(st, &"forge"), "O-04 forge upgraded to Lv2")
	_assert_eq(int(st.gold), 80, "O-04 forge upgrade deducts 120 gold (200 -> 80)")
	_assert_eq(FacilitySystem.get_level(st, &"forge"), 2, "O-04 forge level now 2")
	_assert_eq(int(FacilitySystem.get_effects(st)["forge_atk_bonus"]), 1, "O-04 forge Lv2 grants +1 ATK")
	_assert_false(FacilitySystem.can_upgrade(st, &"forge"), "O-04 forge Lv2->3 unaffordable at 80 gold")
	_assert_eq(FacilitySystem.get_upgrade_cost(st, &"forge"), 240, "O-04 forge Lv2->3 cost scales to 240")
	_assert_false(FacilitySystem.upgrade(st, &"forge"), "O-04 upgrade rejected when gold insufficient")
	st.gold = 1000
	_assert_true(FacilitySystem.upgrade(st, &"forge"), "O-04 forge upgraded to Lv3")
	_assert_eq(FacilitySystem.get_level(st, &"forge"), 3, "O-04 forge reaches max level 3")
	_assert_false(FacilitySystem.can_upgrade(st, &"forge"), "O-04 forge cannot exceed max level")
	_assert_eq(FacilitySystem.get_upgrade_cost(st, &"forge"), -1, "O-04 maxed facility cost is -1")
	_assert_true(FacilitySystem.upgrade(st, &"sanitarium"), "O-04 sanitarium upgraded to Lv2")
	_assert_true(FacilitySystem.upgrade(st, &"guild_board"), "O-04 guild board upgraded to Lv2")
	_assert_true(FacilitySystem.upgrade(st, &"guild_board"), "O-04 guild board upgraded to Lv3")
	eff = FacilitySystem.get_effects(st)
	_assert_true(is_equal_approx(float(eff["camp_heal_bonus"]), 0.05), "O-04 sanitarium Lv2 grants +5% camp heal")
	_assert_eq(int(eff["camp_stress_bonus"]), 5, "O-04 sanitarium Lv2 grants +5 camp destress")
	_assert_true(is_equal_approx(float(eff["quest_gold_mult"]), 1.2), "O-04 guild board Lv3 grants +20% quest gold")
	_assert_eq(int(st.gold), 380, "O-04 total facility spend 620 gold (1000 -> 380)")

	# CampResolver consumes sanitarium bonus (heal 25% + 5% = 30%, stress 20 + 5 = 25).
	var roster: Array[Dictionary] = [{"id": &"h", "hp": 10, "max_hp": 40, "stress": 70}]
	var rest: Dictionary = CampResolver.new().resolve_rest(roster, 2, _make_rng(3), FacilitySystem.get_effects(st))
	_assert_true(bool(rest["ok"]), "O-04 camp rest resolves with facility bonuses")
	_assert_eq(int(roster[0]["hp"]), 22, "O-04 camp heals 30% at sanitarium Lv2 (10 -> 22 of 40)")
	_assert_eq(int(roster[0]["stress"]), 45, "O-04 camp destresses 25 at sanitarium Lv2 (70 -> 45)")

	# QuestManager consumes guild_board gold multiplier.
	var q := QuestData.new()
	q.id = &"o04_facility_quest"
	q.title = "O-04 设施测试委托"
	q.type = QuestData.QuestType.BOUNTY
	q.duration_days = 3
	q.expire_action = QuestData.ExpireAction.FAIL
	q.target_type = &"battle_win"
	q.target_count = 1
	q.reward_gold = 100
	q.reward_reputation = 7
	qm.call("register_quest_templates", [q])
	gs.call("reset_cycle_state", 1)
	var st2: CycleStateData = gs.call("get_cycle_state")
	_reset_facilities(st2)
	st2.building_levels["guild_board"] = 3
	st2.gold = 50
	_assert_true(bool(qm.call("accept_quest", &"o04_facility_quest")), "O-04 facility quest accepted")
	_assert_true(bool(qm.call("complete_quest", &"o04_facility_quest")), "O-04 facility quest completed")
	_assert_eq(int(st2.gold), 170, "O-04 guild board Lv3 scales 100 gold reward to 120 (50 -> 170)")
	_assert_eq(int(st2.reputation), 7, "O-04 reputation reward unaffected by facility")

	# Meta persistence across cycle reset.
	st2.building_levels["sanitarium"] = 2
	st2.building_levels["forge"] = 2
	cm.call("start_next_cycle")
	var next_st: CycleStateData = gs.call("get_cycle_state")
	_assert_eq(int(next_st.cycle_number), 2, "O-04 next cycle started")
	_assert_eq(FacilitySystem.get_level(next_st, &"sanitarium"), 2, "O-04 sanitarium level persists across cycle")
	_assert_eq(FacilitySystem.get_level(next_st, &"forge"), 2, "O-04 forge level persists across cycle")
	_assert_eq(FacilitySystem.get_level(next_st, &"guild_board"), 3, "O-04 guild board level persists across cycle")
	_assert_eq(int(FacilitySystem.get_effects(next_st)["forge_atk_bonus"]), 1, "O-04 persisted forge still grants +1 ATK")
	_assert_eq(int(next_st.gold), 200, "O-04 next cycle gold resets to 200")
	gs.call("reset_cycle_state", 1)
	_reset_facilities(gs.call("get_cycle_state"))


func _run_tests() -> void:
	_test_delay_cap()
	_test_haste_speed_path()
	_test_light_modifiers()
	_test_facing_and_back_attack()
	_test_facility_logic()

	var gs := root.get_node_or_null("GameState")
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var st: CycleStateData = gs.call("get_cycle_state")

	# ---- TownHub facility upgrade UI ----
	_reset_facilities(st)
	st.gold = 500
	main.call("show_screen", &"town")
	await process_frame
	var town: Control = main.get("screens")[&"town"]
	town.call("refresh")
	await process_frame
	var fbox: VBoxContainer = town.get("_facility_box")
	_assert_eq(fbox.get_child_count(), 3, "O-04 town renders 3 facility rows")
	var forge_idx := FacilitySystem.FACILITY_ORDER.find(&"forge")
	var forge_row: Node = fbox.get_child(forge_idx)
	var forge_label := str((forge_row.get_child(0) as Label).text)
	_assert_true(forge_label.contains("锻造坊 Lv.1"), "O-04 forge row shows Lv.1")
	_assert_true(forge_label.contains("升级 120金"), "O-04 forge row shows upgrade cost 120")
	var forge_btn: Button = forge_row.get_child(1)
	_assert_false(forge_btn.disabled, "O-04 forge upgrade enabled at 500 gold")
	town.call("_on_upgrade_facility", &"forge")
	await process_frame
	_assert_eq(FacilitySystem.get_level(st, &"forge"), 2, "O-04 town upgrade raises forge to Lv2")
	_assert_eq(int(st.gold), 380, "O-04 town upgrade deducts 120 gold (500 -> 380)")
	_assert_true(str((town.get("_log_label") as Label).text).contains("锻造坊"), "O-04 town upgrade logged")
	fbox = town.get("_facility_box")
	var forge_row2: Node = fbox.get_child(FacilitySystem.FACILITY_ORDER.find(&"forge"))
	_assert_true(str((forge_row2.get_child(0) as Label).text).contains("Lv.2"), "O-04 town row refreshes to Lv.2")
	_assert_true(str((forge_row2.get_child(0) as Label).text).contains("升级 240金"), "O-04 town row shows Lv2->3 cost 240")
	st.gold = 0
	town.call("refresh")
	await process_frame
	fbox = town.get("_facility_box")
	var san_btn: Button = fbox.get_child(FacilitySystem.FACILITY_ORDER.find(&"sanitarium")).get_child(1)
	_assert_true(san_btn.disabled, "O-04 facility upgrade disabled when gold insufficient")
	_assert_false(FacilitySystem.upgrade(st, &"sanitarium"), "O-04 upgrade rejected when gold insufficient")

	# ---- BattleScene: forge atk, facing glyphs, light modifiers, previews, result ----
	_reset_facilities(st)
	st.gold = 200
	session.light_system.light = 100
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = main.get("screens")[&"battle"]
	var cell_views: Dictionary = battle.get("_cell_views")
	var catalog: Dictionary = battle.get("_skill_catalog")

	st.building_levels["forge"] = 2
	battle.call("reset_battle")
	await process_frame
	_assert_eq(int(battle.get("unit_states")[&"hero_1"]["atk"]), 14, "O-04 forge Lv2 adds +1 ATK in battle (13 -> 14)")
	st.building_levels["forge"] = 1
	battle.call("reset_battle")
	await process_frame
	_assert_eq(int(battle.get("unit_states")[&"hero_1"]["atk"]), 13, "O-04 forge Lv1 keeps base ATK 13")

	var battle_states: Dictionary = battle.get("unit_states")
	var at_queue: ATQueue = battle.get("at_queue")
	_assert_eq(StringName(str(battle.get("_light_modifiers").get("tier", ""))), &"bright", "O-04 battle snapshots bright light modifiers")
	_assert_true(str(battle.get("_status_label").text).contains("光照 bright"), "O-04 battle status shows light tier")
	_assert_eq(CombatResolver.get_facing(battle_states[&"hero_1"]), Vector2i.RIGHT, "O-04 player unit defaults to facing right")
	_assert_eq(CombatResolver.get_facing(battle_states[&"enemy_1"]), Vector2i.LEFT, "O-04 enemy unit defaults to facing left")
	var hero_cell_v404: Vector2i = (battle.get("board") as GridBoard).get_unit_cell(&"hero_1")
	_assert_true(str(cell_views[hero_cell_v404].text).contains("→"), "O-04 player cell shows facing arrow →")
	_assert_true(str(cell_views[Vector2i(5, 0)].text).contains("←"), "O-04 enemy cell shows facing arrow ←")

	# Back attack preview hint (hostile target facing away).
	battle.call("_on_cell_hover", Vector2i(5, 0))
	_assert_false(str(battle.get("_preview_label").text).contains("背击"), "O-04 front preview has no back-attack hint")
	battle_states[&"enemy_1"]["facing"] = Vector2i.RIGHT
	battle.call("_on_cell_hover", Vector2i(5, 0))
	_assert_true(str(battle.get("_preview_label").text).contains("背击 ×1.25"), "O-04 back-attack preview hint shown")
	battle_states[&"enemy_1"]["facing"] = Vector2i.LEFT
	battle.call("_on_cell_hover", Vector2i(5, 0))
	battle.call("_on_cell_unhover", Vector2i(5, 0))

	# Delay cap preview: 3rd delay on same target previews [延迟上限] instead of [延迟].
	var preview_skills: Array[Dictionary] = [catalog[&"kai_mage_arc_bolt"], catalog[&"kai_archer_swift_draw"], catalog[&"kai_mage_arc_bolt"]]
	battle.set("skills", preview_skills)
	battle_states[&"hero_1"]["cp"] = 100
	battle.call("_refresh_ui")
	battle.call("_on_skill_selected", 0)
	battle.call("_on_skill_hover", 0)
	battle.call("_on_cell_hover", Vector2i(5, 0))
	var tags: Dictionary = battle.get("_hover_at_tags")
	_assert_true((tags.get(&"enemy_1", []) as Array).has("DELAY"), "O-04 preview marks DELAY before cap")
	_assert_false((tags.get(&"enemy_1", []) as Array).has("DELAY_CAPPED"), "O-04 no capped tag before cap reached")
	_assert_true(at_queue.apply_delay(&"enemy_1", 5.0), "O-04 seed delay count 1")
	_assert_true(at_queue.apply_delay(&"enemy_1", 5.0), "O-04 seed delay count 2")
	battle.call("_on_cell_hover", Vector2i(5, 0))
	tags = battle.get("_hover_at_tags")
	_assert_true((tags.get(&"enemy_1", []) as Array).has("DELAY_CAPPED"), "O-04 preview marks DELAY_CAPPED at cap")
	_assert_false((tags.get(&"enemy_1", []) as Array).has("DELAY"), "O-04 capped preview no longer marks DELAY")
	var at_bar: ATBar = battle.get("_at_bar")
	_assert_true(" ".join(at_bar.get_slot_texts()).contains("[延迟上限]"), "O-04 AT bar renders [延迟上限] tag")
	battle.call("_on_skill_unhover")
	battle.call("_on_cell_unhover", Vector2i(5, 0))

	# Haste preview tag on self-target kai_archer_swift_draw.
	var hero_cell: Vector2i = (battle.get("board") as GridBoard).get_unit_cell(&"hero_1")
	battle.call("_on_skill_hover", 1)
	battle.call("_on_cell_hover", hero_cell)
	tags = battle.get("_hover_at_tags")
	_assert_true((tags.get(&"hero_1", []) as Array).has("HASTE"), "O-04 haste preview marks HASTE on hasted unit")
	battle.call("_on_skill_unhover")
	battle.call("_on_cell_unhover", hero_cell)

	# Dark light flows into BattleScene resolver (frost_ring stress (8 + 8) * 1.5 = 24, push 0).
	session.light_system.light = 10
	battle.call("reset_battle")
	await process_frame
	battle_states = battle.get("unit_states")
	_assert_eq(StringName(str(battle.get("_light_modifiers").get("tier", ""))), &"dark", "O-04 battle snapshots dark light modifiers")
	_assert_true(str(battle.get("_status_label").text).contains("光照 dark"), "O-04 battle status shows dark tier")
	battle.set("active_actor", &"hero_1")
	var dark_skills: Array[Dictionary] = [catalog[&"kai_mage_frost_ring"], catalog[&"kai_mage_frost_ring"], catalog[&"kai_mage_frost_ring"]]
	battle.set("skills", dark_skills)
	battle_states[&"hero_1"]["cp"] = 100
	battle.call("_refresh_ui")
	battle.call("_on_skill_selected", 0)
	battle.call("_on_cell_pressed", Vector2i(5, 0))
	await process_frame
	_assert_eq(int(battle_states[&"enemy_1"]["stress"]), 24, "O-04 BattleScene applies dark enemy_stress_mult in resolver")

	# Crit / back-attack FX hooks.
	var crit_before := int(battle.get("_crit_fx_count"))
	var back_before := int(battle.get("_back_attack_fx_count"))
	battle.call("_on_combat_event", {
		"type": &"damage", "unit_id": &"enemy_1", "amount": 10, "hp": 2,
		"crit": true, "back_attack": true, "fx_cell": Vector2i(5, 0),
	})
	_assert_eq(int(battle.get("_crit_fx_count")), crit_before + 1, "O-04 crit flag spawns CRIT! FX")
	_assert_eq(int(battle.get("_back_attack_fx_count")), back_before + 1, "O-04 back_attack flag spawns 背击 FX")

	# Battle result carries light tier.
	battle.call("_on_retreat")
	await process_frame
	_assert_eq(str(session.last_battle_result.get("light_tier", "")), "dark", "O-04 battle_result carries light_tier dark")

	# ---- Dungeon: flat camp-node ambush chance, no light scaling ----
	var dungeon: Control = main.get("screens")[&"dungeon"]
	session.current_node = 0
	session.light_system.light = 10
	session.set_supplies(5)
	main.call("show_screen", &"dungeon")
	await process_frame
	_assert_true(not str(dungeon.get("_status_label").text).contains("遇敌×") and str(dungeon.get("_bounty_label").text).contains("悬赏"),
		"V4-54 dungeon status omits encounter multiplier and keeps the bounty plaque")
	dungeon.call("set_ambush_seed", 7)
	_assert_true(bool(dungeon.call("_roll_ambush", 1.0)), "O-04 ambush roll triggers at 100% base chance")
	_assert_false(bool(dungeon.call("_roll_ambush", 0.0)), "O-04 ambush roll never triggers at 0% base chance")

	var ambush_seed := -1
	var probe := RandomNumberGenerator.new()
	for s in range(1, 500):
		probe.seed = s
		if probe.randf() < 0.3:
			ambush_seed = s
			break
	_assert_true(ambush_seed > 0, "O-04 found deterministic ambush seed")
	dungeon.call("set_ambush_seed", ambush_seed)
	session.current_node = 0
	session.light_system.light = 10
	session.set_supplies(5)
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(session.current_node, 1, "O-04 advanced into camp node")
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "O-04 ambush interrupts camp node with a battle")
	_assert_eq(session.pending_boss_id, &"", "O-04 ambush opens a regular battle")
	_assert_true(str(session.event_log.back()).contains("伏击"), "V4-37 ambush is logged")
	_assert_true(not str(session.event_log.back()).contains("×"), "V4-37 ambush log carries no light multiplier")

	var safe_seed := -1
	for s in range(1, 500):
		probe.seed = s
		if probe.randf() >= 0.3:
			safe_seed = s
			break
	_assert_true(safe_seed > 0, "O-04 found deterministic safe seed")
	session.current_node = 0
	session.light_system.light = 10
	session.set_supplies(5)
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("set_ambush_seed", safe_seed)
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"dungeon", "O-04 safe roll stays in dungeon at camp node")
	_assert_eq(session.current_node, 1, "O-04 camp node reached without ambush")
	_assert_true(str(session.event_log.back()).contains("营火"), "O-04 safe arrival logs camp node")

	# ---- CampView consumes sanitarium facility bonus ----
	st.building_levels["sanitarium"] = 2
	session.set_supplies(5)
	main.call("show_screen", &"camp")
	await process_frame
	var camp: Control = main.get("screens")[&"camp"]
	_assert_true(str(camp.get("_rule_label").text).contains("45%"), "O-04 camp hint reflects sanitarium Lv2 + Mingyue heal 45%")
	_assert_true(str(camp.get("_rule_label").text).contains("29 压力"), "O-04 camp hint reflects sanitarium Lv2 destress 25 + 溟月潮汐共鸣 +4")
	session.roster[0]["hp"] = 10
	session.roster[0]["stress"] = 70
	camp.call("_on_rest")
	_assert_eq(int(session.roster[0]["hp"]), 30, "O-04 camp rest heals 45% at sanitarium Lv2 + Mingyue (10 -> 30 of 44)")
	_assert_eq(int(session.roster[0]["stress"]), 41, "O-04 camp rest destresses 29 at sanitarium Lv2 (70 -> 41: 25 + 溟月潮汐共鸣 4)")

	print("=== O-04 Design Items Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)
