extends SceneTree

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_test_light_decay_and_tiers()
	_test_torch_consumes_supply()
	_test_hidden_event_determinism()
	_test_camp_rest_and_supply_guard()
	_test_v306_facility_and_inheritance_curve()

	print("=== Dungeon Headless Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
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


func _test_light_decay_and_tiers() -> void:
	var ls := LightSystem.new(100, 0)
	_assert_eq(StringName(ls.get_modifiers()["tier"]), &"bright", "initial bright tier")
	var r1 := ls.advance_step(false)
	_assert_eq(int(r1["light"]), 100 - LightSystem.BASE_DECAY_PER_STEP, "decay without torch")
	_assert_eq(int(r1["supplies"]), 0, "no supply consumed without torch")
	_assert_false(bool(r1["torch_lit"]), "torch not lit")

	for _i in range(6):
		ls.advance_step(false)
	_assert_eq(StringName(ls.get_modifiers()["tier"]), &"dim", "dim tier after sustained steps")
	for _i in range(5):
		ls.advance_step(false)
	_assert_eq(int(ls.light), 0, "light clamped to zero")
	_assert_eq(StringName(ls.get_modifiers()["tier"]), &"dark", "dark tier at zero light")
	_assert_true(float(ls.get_modifiers()["enemy_stress_mult"]) > 1.0, "dark increases enemy stress")
	_assert_eq(int(ls.steps), 12, "step count tracked")


func _assert_false(cond: bool, label: String) -> void:
	_assert_true(not cond, label)


func _test_torch_consumes_supply() -> void:
	var ls := LightSystem.new(50, 2)
	var r := ls.advance_step(true)
	_assert_eq(int(r["supplies"]), 1, "torch consumes one supply")
	_assert_eq(int(r["light"]), 50 - LightSystem.BASE_DECAY_PER_STEP + LightSystem.TORCH_RESTORE, "torch offsets decay")
	_assert_true(bool(r["torch_lit"]), "torch lit flag")
	_assert_true(ls.light_torch(), "explicit light_torch succeeds")
	_assert_eq(int(ls.supplies), 0, "supplies exhausted")
	_assert_false(ls.light_torch(), "light_torch fails without supplies")


func _test_hidden_event_determinism() -> void:
	var a := LightSystem.new(20, 0)
	var b := LightSystem.new(20, 0)
	var rng_a := RandomNumberGenerator.new()
	var rng_b := RandomNumberGenerator.new()
	rng_a.seed = 4242
	rng_b.seed = 4242
	var hits_a := 0
	var hits_b := 0
	for _i in range(20):
		if a.roll_hidden_event(rng_a):
			hits_a += 1
		if b.roll_hidden_event(rng_b):
			hits_b += 1
	_assert_eq(hits_a, hits_b, "seeded hidden event rolls are deterministic")
	_assert_true(hits_a > 0, "darkness enables hidden events")


func _test_camp_rest_and_supply_guard() -> void:
	var resolver := CampResolver.new()
	_assert_false(resolver.can_camp(&"battle"), "cannot camp at battle node")
	_assert_true(resolver.can_camp(&"camp"), "can camp at camp node")

	var roster: Array[Dictionary] = [
		{"id": &"hero_1", "hp": 10, "max_hp": 40, "stress": 70},
		{"id": &"hero_2", "hp": 40, "max_hp": 40, "stress": 5},
	]
	var fail := resolver.resolve_rest(roster, 0)
	_assert_false(bool(fail["ok"]), "rest blocked without supplies")
	_assert_eq(int(roster[0]["hp"]), 10, "failed rest does not mutate roster")

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var ok := resolver.resolve_rest(roster, 2, rng)
	_assert_true(bool(ok["ok"]), "rest succeeds with supplies")
	_assert_eq(int(ok["supplies_left"]), 1, "rest consumes one supply")
	_assert_eq(int(ok["days_spent"]), 1, "rest spends one day")
	_assert_eq(int(roster[0]["hp"]), 20, "heal 25% max_hp")
	_assert_eq(int(roster[0]["stress"]), 50, "stress relief 20")
	_assert_eq(int(roster[1]["hp"]), 40, "hp clamped to max_hp")
	_assert_eq(int(roster[1]["stress"]), 0, "stress clamped to zero")
	_assert_false(str(ok["dialogue"]).is_empty(), "companion dialogue provided")

## V3-06: sanitarium deep therapy curve (Lv3 only) and reputation legacy inheritance rate.
func _test_v306_facility_and_inheritance_curve() -> void:
	var st := CycleStateData.new()
	st.building_levels = {"sanitarium": 1, "guild_board": 1, "forge": 1}
	var eff1: Dictionary = FacilitySystem.get_effects(st)
	_assert_eq(float(eff1["camp_deep_stress_relief_pct"]), 0.0, "V3-06 Lv1 deep stress relief is 0")
	_assert_true(is_equal_approx(float(eff1["legacy_inherit_rate"]), 0.5), "V3-06 Lv1 guild legacy inherit rate is 50%")

	st.building_levels["sanitarium"] = 3
	st.building_levels["guild_board"] = 3
	var eff3: Dictionary = FacilitySystem.get_effects(st)
	_assert_true(is_equal_approx(float(eff3["camp_deep_stress_relief_pct"]), 0.10), "V3-06 Lv3 sanitarium grants 10% deep stress relief")
	_assert_true(is_equal_approx(float(eff3["quest_gold_mult"]), 1.2), "V3-06 guild Lv3 quest gold mult remains locked at 1.2")
	_assert_true(is_equal_approx(float(eff3["legacy_inherit_rate"]), 0.6), "V3-06 guild Lv3 raises legacy inherit rate to 60%")

	# CampResolver: Lv2 behavior unchanged, Lv3 applies extra deep relief.
	st.building_levels["sanitarium"] = 2
	var r2: Array[Dictionary] = [{"id": &"h1", "hp": 10, "max_hp": 40, "stress": 70}]
	CampResolver.new().resolve_rest(r2, 3, null, FacilitySystem.get_effects(st))
	_assert_eq(int(r2[0]["stress"]), 45, "V3-06 sanitarium Lv2 camp stress relief still exact (70 -> 45)")
	st.building_levels["sanitarium"] = 3
	var r3: Array[Dictionary] = [{"id": &"h1", "hp": 10, "max_hp": 40, "stress": 70}]
	CampResolver.new().resolve_rest(r3, 3, null, FacilitySystem.get_effects(st))
	# After flat 30 relief -> 40 remaining, 10% deep relief -> -4 -> 36 stress.
	_assert_eq(int(r3[0]["stress"]), 36, "V3-06 sanitarium Lv3 deep therapy reduces stress 70 -> 36")

	# Reputation -> legacy tokens settlement curve (50% base vs 60% guild Lv3).
	st.reputation = 200
	st.legacy_tokens = 7
	var plan1: Dictionary = FacilitySystem.compute_reputation_inheritance(st)
	_assert_eq(int(plan1["legacy_gain"]), 6, "V3-06 guild Lv3 converts 200 rep at 60% into 6 legacy tokens (120/20)")
	st.building_levels["guild_board"] = 1
	var plan_base: Dictionary = FacilitySystem.compute_reputation_inheritance(st)
	_assert_eq(int(plan_base["legacy_gain"]), 5, "V3-06 baseline guild converts 200 rep at 50% into 5 legacy tokens (100/20)")
	var gain := FacilitySystem.settle_reputation_inheritance(st)
	_assert_eq(gain, 5, "V3-06 settlement returns realized legacy gain")
	_assert_eq(st.legacy_tokens, 12, "V3-06 legacy tokens accumulated into permanent meta field")
	_assert_eq(st.reputation, 0, "V3-06 reputation consumed at cycle legacy settlement")
