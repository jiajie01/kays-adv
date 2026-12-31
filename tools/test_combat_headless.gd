extends SceneTree

var _failures: Array[String] = []
var _passed: int = 0

func _initialize() -> void:
	_test_grid_wall_and_collision_damage()
	_test_at_queue_cast_interrupt_threshold()
	_test_v305_pull_wall_slam_and_threshold()
	_test_combat_resolver_cp_cap_and_stress_break()
	_test_s_craft_per_round_interrupt_cap()

	print("=== Combat Headless Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)

	quit(1 if not _failures.is_empty() else 0)

func _assert_true(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)

func _assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])

func _make_rng(seed_val: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	return rng

func _find_virtuous_seed() -> int:
	for s in range(1, 200):
		var rng := _make_rng(s)
		if rng.randf() >= 0.65:
			return s
	return 1

func _find_afflicted_seed() -> int:
	for s in range(1, 200):
		var rng := _make_rng(s)
		if rng.randf() < 0.65:
			return s
	return 42

func _test_grid_wall_and_collision_damage() -> void:
	var board := GridBoard.new(5, 3)
	var queue := ATQueue.new()
	var resolver := CombatResolver.new()

	board.set_terrain(Vector2i(3, 1), GridBoard.TerrainType.WALL)
	_assert_true(board.place_unit(&"hero", Vector2i(0, 1)), "place hero")
	_assert_true(board.place_unit(&"enemy", Vector2i(2, 1)), "place enemy next to wall")

	queue.register_unit(&"hero", true, 12.0, 100.0)
	queue.register_unit(&"enemy", false, 10.0, 0.0)

	var states := {
		&"hero": {"hp": 100, "max_hp": 100, "atk": 20, "cp": 40, "stress": 0, "is_player": true},
		&"enemy": {"hp": 100, "max_hp": 100, "atk": 10, "cp": 0, "stress": 0, "is_player": false},
	}

	var skill := {
		"id": &"shield_bash",
		"kind": &"skill",
		"cp_cost": 20,
		"cp_gain_on_hit": 10,
		"damage_ratio": 1.0,
		"stress_delta": 0,
		"overload_stress": 0,
		"shape": &"single",
		"radius": 1,
		"push_distance": 2,
		"delay_at": 0.0,
		"stun": false,
		"friendly_fire": false,
	}

	var res := resolver.resolve_action(&"hero", skill, Vector2i(2, 1), board, queue, states, _make_rng(7))
	_assert_true(bool(res.get("ok", false)), "wall bash should succeed")
	_assert_eq(board.get_unit_cell(&"enemy"), Vector2i(2, 1), "enemy stops before wall")

	var wall_dmg_events := 0
	for ev in res["events"]:
		if ev.get("type") == &"damage" and ev.get("unit_id") == &"enemy":
			wall_dmg_events += 1
	_assert_eq(wall_dmg_events, 2, "enemy receives base damage and wall collision damage")
	_assert_eq(int(states[&"enemy"][&"hp"]), 73, "enemy hp after 20 base + 7 collision")

func _test_at_queue_cast_interrupt_threshold() -> void:
	var board := GridBoard.new(7, 3)
	var queue := ATQueue.new()
	var resolver := CombatResolver.new()

	var fired_signals: Array = []
	queue.interrupt_triggered.connect(func(unit_id: StringName, reason: StringName) -> void:
		fired_signals.append([unit_id, reason])
	)

	board.place_unit(&"ranger", Vector2i(0, 1))
	board.place_unit(&"mage", Vector2i(4, 1))
	queue.register_unit(&"ranger", true, 12.0, 100.0)
	queue.register_unit(&"mage", false, 10.0, 0.0)
	queue.begin_cast(&"mage", &"astral_nova_cast", Vector2i(1, 1), 40.0)

	var states := {
		&"ranger": {"hp": 100, "max_hp": 100, "atk": 20, "cp": 50, "stress": 0, "is_player": true},
		&"mage": {"hp": 100, "max_hp": 100, "atk": 15, "cp": 0, "stress": 0, "is_player": false},
	}

	var pull_1 := {
		"id": &"light_tug",
		"cp_cost": 10,
		"cp_gain_on_hit": 5,
		"damage_ratio": 0.5,
		"stress_delta": 0,
		"shape": &"single",
		"push_distance": -1,
		"delay_at": 0.0,
	}
	resolver.resolve_action(&"ranger", pull_1, Vector2i(4, 1), board, queue, states, _make_rng(1))
	_assert_eq(fired_signals.size(), 0, "1-tile pull must NOT interrupt cast")
	_assert_eq(board.get_unit_cell(&"mage"), Vector2i(3, 1), "mage pulled 1 tile")

	var pull_2 := {
		"id": &"gale_hook_break",
		"cp_cost": 30,
		"cp_gain_on_hit": 10,
		"damage_ratio": 0.9,
		"stress_delta": 4,
		"shape": &"single",
		"push_distance": -2,
		"delay_at": 20.0,
	}
	var res2 := resolver.resolve_action(&"ranger", pull_2, Vector2i(3, 1), board, queue, states, _make_rng(1))
	_assert_true(bool(res2.get("ok", false)), "2-tile pull succeeds")
	_assert_eq(fired_signals.size(), 1, "2-tile pull triggers interrupt_triggered once")
	_assert_eq(fired_signals[0][0], &"mage", "interrupted unit is mage")
	_assert_eq(board.get_unit_cell(&"mage"), Vector2i(1, 1), "mage pulled 2 tiles")

	var next_actor := queue.advance_to_next_actor()
	_assert_true(next_actor.get("type") != &"cast_resolve", "interrupted cast will not resolve")

func _test_combat_resolver_cp_cap_and_stress_break() -> void:
	var board := GridBoard.new(5, 3)
	var queue := ATQueue.new()
	var resolver := CombatResolver.new()

	board.place_unit(&"attacker", Vector2i(0, 1))
	board.place_unit(&"target", Vector2i(2, 1))
	queue.register_unit(&"attacker", true, 10.0, 100.0)
	queue.register_unit(&"target", false, 10.0, 0.0)

	var cp_states := {
		&"attacker": {"hp": 100, "max_hp": 100, "atk": 10, "cp": 90, "stress": 0, "is_player": true},
		&"target": {"hp": 200, "max_hp": 200, "atk": 10, "cp": 0, "stress": 0, "is_player": false},
	}
	var cp_skill := {
		"id": &"over_charge",
		"cp_cost": 10,
		"cp_gain_on_hit": 30,
		"damage_ratio": 1.0,
		"stress_delta": 0,
		"shape": &"single",
	}
	resolver.resolve_action(&"attacker", cp_skill, Vector2i(2, 1), board, queue, cp_states, _make_rng(1))
	_assert_eq(int(cp_states[&"attacker"][&"cp"]), 100, "CP clamped to MAX_CP=100")

	var stress_states := {
		&"attacker": {"hp": 100, "max_hp": 100, "atk": 10, "cp": 0, "stress": 0, "is_player": true},
		&"target": {"hp": 200, "max_hp": 200, "atk": 10, "cp": 70, "stress": 95, "is_player": false},
	}
	var stress_skill := {
		"id": &"dread_pulse",
		"cp_cost": 0,
		"cp_gain_on_hit": 0,
		"damage_ratio": 0.5,
		"stress_delta": 10,
		"shape": &"single",
	}
	resolver.resolve_action(&"attacker", stress_skill, Vector2i(2, 1), board, queue, stress_states, _make_rng(_find_afflicted_seed()))
	_assert_eq(stress_states[&"target"][&"affliction"], &"afflicted", "stress 100 triggers afflicted")
	_assert_eq(int(stress_states[&"target"][&"stress"]), 60, "afflicted resets stress to 60")
	_assert_eq(int(stress_states[&"target"][&"cp"]), 0, "afflicted clears CP to 0")

	stress_states[&"target"][&"stress"] = 95
	stress_states[&"target"][&"cp"] = 20
	resolver.resolve_action(&"attacker", stress_skill, Vector2i(2, 1), board, queue, stress_states, _make_rng(_find_virtuous_seed()))
	_assert_eq(stress_states[&"target"][&"affliction"], &"virtuous", "stress 100 triggers virtuous")
	_assert_eq(int(stress_states[&"target"][&"stress"]), 40, "virtuous resets stress to 40")
	_assert_eq(int(stress_states[&"target"][&"cp"]), 62, "virtuous: 20 + 12(hit) + 30(virtue) = 62")

func _test_s_craft_per_round_interrupt_cap() -> void:
	var queue := ATQueue.new()
	queue.register_unit(&"a", true, 10.0, 0.0)
	queue.register_unit(&"b", true, 10.0, 0.0)

	_assert_true(queue.request_s_craft_interrupt(&"a"), "first S-craft interrupt allowed")
	_assert_true(not queue.request_s_craft_interrupt(&"b"), "second S-craft in same round blocked")

	queue.start_round_reset()
	_assert_true(queue.request_s_craft_interrupt(&"b"), "new round resets S-craft cap")

## V3-05: pull/push interruption honours interrupt_on_knockback_tiles and wall-slam impact.
func _test_v305_pull_wall_slam_and_threshold() -> void:
	# Case A: pull 2 toward a wall 2 tiles away -> target moves 1 tile then slams wall
	# (moved_tiles == 1, hit_wall == true) and the cast is interrupted by impact.
	var board := GridBoard.new(7, 3)
	var queue := ATQueue.new()
	var resolver := CombatResolver.new()
	board.place_unit(&"ranger", Vector2i(0, 1))
	board.place_unit(&"mage", Vector2i(4, 1))
	board.set_terrain(Vector2i(2, 1), GridBoard.TerrainType.WALL)
	queue.register_unit(&"ranger", true, 12.0, 100.0)
	queue.register_unit(&"mage", false, 10.0, 0.0)
	queue.begin_cast(&"mage", &"astral_nova_cast", Vector2i(1, 1), 40.0)
	var states := {
		&"ranger": {"hp": 100, "max_hp": 100, "atk": 20, "cp": 50, "stress": 0, "is_player": true},
		&"mage": {"hp": 100, "max_hp": 100, "atk": 15, "cp": 0, "stress": 0, "is_player": false},
	}
	var pull_wall := {
		"id": &"gale_hook_break", "cp_cost": 20, "cp_gain_on_hit": 14, "damage_ratio": 0.9,
		"stress_delta": 5, "push_distance": -2, "delay_at": 20.0, "stun": false,
		"interrupt_on_knockback_tiles": 2,
	}
	var r_wall: Dictionary = resolver.resolve_action(&"ranger", pull_wall, Vector2i(4, 1), board, queue, states, _make_rng(3))
	_assert_true(bool(r_wall["ok"]), "V3-05 pull toward wall resolves ok")
	_assert_eq(board.get_unit_cell(&"mage"), Vector2i(3, 1), "V3-05 caster pulled 1 tile before wall block")
	var wall_interrupted := false
	for ev in r_wall["events"]:
		if ev.get("type") == &"cast_interrupted":
			wall_interrupted = true
	_assert_true(wall_interrupted, "V3-05 1-tile pull into wall collision interrupts casting")

	# Case B: threshold=1 JSON field lets a 1-tile pull without wall interrupt.
	queue.begin_cast(&"mage", &"astral_nova_cast", Vector2i(1, 1), 40.0)
	var light_hook := {
		"id": &"test_short_hook", "cp_cost": 10, "damage_ratio": 0.5, "push_distance": -1,
		"delay_at": 0.0, "stun": false, "interrupt_on_knockback_tiles": 1,
	}
	# Place mage away from wall (wall at 2,1; mage at 4,1 pulled 1 -> 3,1, no wall touch).
	board._occupants.erase(Vector2i(3, 1))
	board._occupants[Vector2i(4, 1)] = &"mage"
	var r_short: Dictionary = resolver.resolve_action(&"ranger", light_hook, Vector2i(4, 1), board, queue, states, _make_rng(3))
	var short_interrupted := false
	for ev in r_short["events"]:
		if ev.get("type") == &"cast_interrupted":
			short_interrupted = true
	_assert_true(short_interrupted and board.get_unit_cell(&"mage") == Vector2i(3, 1),
		"V3-05 interrupt_on_knockback_tiles=1 interrupts on 1-tile pull without wall")

	# Catalog JSON export check: tuned values landed in generated .tres resources.
	var hook_res: SkillData = load("res://data/skills/kai_archer_tether_shot.tres") as SkillData
	var star_res: SkillData = load("res://data/skills/dawn_judgment_scraft.tres") as SkillData
	_assert_true(hook_res != null and int(hook_res.to_spec()["push_distance"]) == -2 and int(hook_res.to_spec()["interrupt_on_knockback_tiles"]) == 2,
		"Exported tether shot .tres keeps pull 2 and interrupt threshold 2")
	_assert_true(star_res != null and is_equal_approx(float(star_res.to_spec()["delay_at"]), 35.0) and int(star_res.to_spec()["overload_stress"]) == 12,
		"Exported dawn_judgment S-Craft keeps delay 35 and overload_stress 12")
