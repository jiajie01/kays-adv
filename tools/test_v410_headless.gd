extends SceneTree

## V4-10 gate (O-05 .. O-08): the four playtest observation fixes.
##   O-05  legacy reputation progress carries across cycles (Meta `legacy_progress`)
##   O-06  event banner is dismissed when entering the cycle settlement screen
##   O-07/O-08a  per-archetype enemy AI (`EnemyIntentSystem`) + caster chant/interrupt
##   O-08b  per-archetype enemy sheets are picked from the unit's `archetype`
##          (sheet contract coverage lives in test_v404_art; here: live mapping)
## Pure logic is asserted first; the BattleScene wiring is then exercised on a
## real `abyss_cult` encounter with the AT cascade frozen via `finished = true`
## so every assertion is deterministic.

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


func _assert_almost(actual: float, expected: float, label: String) -> void:
	if absf(actual - expected) <= 0.0001:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _has_all_keys(d: Dictionary, keys: Array) -> bool:
	for k in keys:
		if not d.has(k):
			return false
	return true


func _run_tests() -> void:
	_test_o05_progress_ledger()
	_test_o05_save_validation_and_roundtrip()
	_test_o05_cycle_carry()
	_test_o07_intent_system()
	await _test_o05_o06_o08b_live_ui()
	await _test_o07_live_battle_flow()
	print("=== V4-10 O-05..O-08 Gate Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


# ---------------------------------------------------------------------------
# O-05: cumulative legacy progress
# ---------------------------------------------------------------------------
func _test_o05_progress_ledger() -> void:
	var per_token := FacilitySystem.LEGACY_REP_PER_TOKEN
	_assert_eq(per_token, 20, "V4-10 O-05 legacy token still costs 20 converted reputation")

	var s := CycleStateData.new()
	_assert_eq(int(s.legacy_progress), 0, "V4-10 O-05 default legacy_progress is 0")
	s.reputation = 20
	var p := FacilitySystem.compute_reputation_inheritance(s)
	_assert_eq(int(p["reputation"]), 20, "V4-10 O-05 plan echoes reputation")
	_assert_almost(float(p["rate"]), 0.5, "V4-10 O-05 baseline inherit rate is 50%")
	_assert_eq(int(p["inherited_reputation"]), 10, "V4-10 O-05 20 reputation converts to 10")
	_assert_eq(int(p["legacy_gain"]), 0, "V4-10 O-05 10 converted reputation mints 0 tokens this cycle")
	_assert_eq(int(p["progress_before"]), 0, "V4-10 O-05 fresh state has no carried progress")
	_assert_eq(int(p["progress_total"]), 10, "V4-10 O-05 progress total = carried + converted")
	_assert_eq(int(p["progress_after"]), 10, "V4-10 O-05 leftover 10 becomes carried progress")
	_assert_eq(int(p["tokens_before"]), 0, "V4-10 O-05 tokens_before echoed")
	_assert_eq(int(p["tokens_after"]), 0, "V4-10 O-05 tokens_after = tokens_before + gain")
	_assert_eq(int(p["rep_per_token"]), per_token, "V4-10 O-05 plan reports rep_per_token")

	var gain := FacilitySystem.settle_reputation_inheritance(s)
	_assert_eq(gain, 0, "V4-10 O-05 settle returns 0 tokens for 10 progress")
	_assert_eq(int(s.legacy_tokens), 0, "V4-10 O-05 legacy_tokens unchanged")
	_assert_eq(int(s.legacy_progress), 10, "V4-10 O-05 settle persists 10/20 progress on state")
	_assert_eq(int(s.reputation), 0, "V4-10 O-05 settle resets cycle reputation")

	# Second cycle at 20 reputation: 10 carried + 10 new = 20 -> exactly 1 token, 0 left.
	s.reputation = 20
	var p2 := FacilitySystem.compute_reputation_inheritance(s)
	_assert_eq(int(p2["progress_before"]), 10, "V4-10 O-05 carried progress carried into next plan")
	_assert_eq(int(p2["inherited_reputation"]), 10, "V4-10 O-05 second cycle converts 10 again")
	_assert_eq(int(p2["progress_total"]), 20, "V4-10 O-05 10 carried + 10 converted = 20")
	_assert_eq(int(p2["legacy_gain"]), 1, "V4-10 O-05 cumulative progress crosses the token threshold")
	_assert_eq(int(p2["progress_after"]), 0, "V4-10 O-05 progress resets to 0 after minting a token")
	_assert_eq(int(p2["tokens_after"]), 1, "V4-10 O-05 tokens_after increments")
	var gain2 := FacilitySystem.settle_reputation_inheritance(s)
	_assert_eq(gain2, 1, "V4-10 O-05 settle returns 1 token")
	_assert_eq(int(s.legacy_tokens), 1, "V4-10 O-05 legacy_tokens now 1")
	_assert_eq(int(s.legacy_progress), 0, "V4-10 O-05 progress consumed to 0")

	# Odd accumulation: 14 rep -> 7 converted per cycle; 7, 14, then 21 -> 1 token + 1 left.
	var t := CycleStateData.new()
	t.reputation = 14
	_assert_eq(FacilitySystem.settle_reputation_inheritance(t), 0, "V4-10 O-05 14 rep cycle 1 mints 0")
	_assert_eq(int(t.legacy_progress), 7, "V4-10 O-05 14 rep cycle 1 keeps 7")
	t.reputation = 14
	_assert_eq(FacilitySystem.settle_reputation_inheritance(t), 0, "V4-10 O-05 14 rep cycle 2 mints 0")
	_assert_eq(int(t.legacy_progress), 14, "V4-10 O-05 14 rep cycle 2 keeps 14")
	t.reputation = 14
	var p3 := FacilitySystem.compute_reputation_inheritance(t)
	_assert_eq(int(p3["progress_total"]), 21, "V4-10 O-05 14 rep cycle 3 total 21")
	_assert_eq(int(p3["legacy_gain"]), 1, "V4-10 O-05 14 rep cycle 3 mints 1 token")
	_assert_eq(int(p3["progress_after"]), 1, "V4-10 O-05 14 rep cycle 3 keeps 1/20")
	FacilitySystem.settle_reputation_inheritance(t)
	_assert_eq(int(t.legacy_tokens), 1, "V4-10 O-05 t legacy_tokens 1")
	_assert_eq(int(t.legacy_progress), 1, "V4-10 O-05 t progress 1")

	# Out-of-range carried value is clamped defensively (save validation rejects it earlier).
	var c := CycleStateData.new()
	c.legacy_progress = 25
	c.reputation = 0
	var pc := FacilitySystem.compute_reputation_inheritance(c)
	_assert_eq(int(pc["progress_before"]), 19, "V4-10 O-05 carried progress clamped to 19")
	_assert_eq(int(pc["progress_after"]), 19, "V4-10 O-05 clamped progress stays 19 with 0 rep")

	# Guild board Lv2 raises the rate to 55%: converted = floor(20 * 0.55) = 11.
	var g := CycleStateData.new()
	g.building_levels = {"sanitarium": 1, "guild_board": 2, "forge": 1}
	g.reputation = 20
	var pg := FacilitySystem.compute_reputation_inheritance(g)
	_assert_almost(float(pg["rate"]), 0.55, "V4-10 O-05 guild_board Lv2 rate is 55%")
	_assert_eq(int(pg["inherited_reputation"]), 11, "V4-10 O-05 20 rep at 55% converts to 11")
	_assert_eq(int(pg["progress_after"]), 11, "V4-10 O-05 11 converted rep becomes progress")


func _test_o05_save_validation_and_roundtrip() -> void:
	var sm: Node = root.get_node_or_null("SaveManager")
	var gs: Node = root.get_node_or_null("GameState")
	if sm == null or gs == null:
		_assert_true(false, "V4-10 O-05 SaveManager/GameState autoloads available")
		return
	var prev_state: CycleStateData = gs.call("get_cycle_state")
	var s := CycleStateData.new()
	s.legacy_progress = 0
	_assert_eq(StringName(sm.call("validate_state", s)), &"", "V4-10 O-05 validate accepts legacy_progress 0")
	s.legacy_progress = 19
	_assert_eq(StringName(sm.call("validate_state", s)), &"", "V4-10 O-05 validate accepts legacy_progress 19")
	s.legacy_progress = -1
	_assert_eq(StringName(sm.call("validate_state", s)), &"invalid_legacy_progress",
		"V4-10 O-05 validate rejects legacy_progress -1")
	s.legacy_progress = 20
	_assert_eq(StringName(sm.call("validate_state", s)), &"invalid_legacy_progress",
		"V4-10 O-05 validate rejects legacy_progress 20")

	# Round trip through a temp slot (never touches the real save slot).
	var tmp_path := "user://test_v410_legacy_roundtrip.tres"
	s.legacy_progress = 10
	s.legacy_tokens = 3
	s.reputation = 40
	_assert_true(bool(sm.call("save_game", s, tmp_path)), "V4-10 O-05 save_game writes legacy_progress to disk")
	var res: Dictionary = sm.call("load_game", tmp_path)
	_assert_true(bool(res.get("ok", false)), "V4-10 O-05 load_game reads temp slot back")
	var loaded: CycleStateData = res.get("state", null)
	if loaded != null:
		_assert_eq(int(loaded.legacy_progress), 10, "V4-10 O-05 legacy_progress survives save/load")
		_assert_eq(int(loaded.legacy_tokens), 3, "V4-10 O-05 legacy_tokens survive save/load")
		_assert_eq(int(loaded.reputation), 40, "V4-10 O-05 reputation survives save/load")
	s.legacy_progress = 20
	_assert_false(bool(sm.call("save_game", s, tmp_path)), "V4-10 O-05 save_game rejects legacy_progress 20")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))
	gs.call("set_cycle_state", prev_state)


func _test_o05_cycle_carry() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	var cm: Node = root.get_node_or_null("CycleManager")
	if gs == null or cm == null:
		_assert_true(false, "V4-10 O-05 GameState/CycleManager autoloads available")
		return
	var prev_state: CycleStateData = gs.call("get_cycle_state")
	var s := CycleStateData.new()
	s.cycle_number = 3
	s.legacy_tokens = 2
	s.legacy_progress = 6
	s.reputation = 20
	gs.call("set_cycle_state", s)
	FacilitySystem.settle_reputation_inheritance(s)
	var next_obj = cm.call("start_next_cycle")
	_assert_true(next_obj is CycleStateData, "V4-10 O-05 start_next_cycle returns CycleStateData")
	if next_obj is CycleStateData:
		var nxt: CycleStateData = next_obj
		_assert_eq(int(nxt.cycle_number), 4, "V4-10 O-05 next cycle number 4")
		_assert_eq(int(nxt.legacy_tokens), 2, "V4-10 O-05 legacy_tokens carried (no token minted this cycle)")
		_assert_eq(int(nxt.legacy_progress), 16, "V4-10 O-05 Meta legacy_progress 6 + 10 = 16 carried into new cycle")
		_assert_eq(int(nxt.reputation), 0, "V4-10 O-05 new cycle reputation resets to 0")

	# Defensive clamp on rollover even if the state was tampered with.
	var s2 := CycleStateData.new()
	s2.cycle_number = 1
	s2.legacy_progress = 45
	gs.call("set_cycle_state", s2)
	var next2 = cm.call("start_next_cycle")
	if next2 is CycleStateData:
		var nxt2: CycleStateData = next2
		_assert_eq(int(nxt2.legacy_progress), 19, "V4-10 O-05 start_next_cycle clamps out-of-range progress to 19")
	else:
		_assert_true(false, "V4-10 O-05 second start_next_cycle returns CycleStateData")
	gs.call("set_cycle_state", prev_state)


# ---------------------------------------------------------------------------
# O-07 / O-08a: pure EnemyIntentSystem
# ---------------------------------------------------------------------------
func _test_o07_intent_system() -> void:
	var base_keys: Array = EnemyIntentSystem.BASE_ACTION.keys()
	var base_ratio_before := float(EnemyIntentSystem.BASE_ACTION["damage_ratio"])

	# shield: 盾击 0.95x + AT delay 4
	var shield: Dictionary = EnemyIntentSystem.choose_intent({"archetype": "shield"})
	_assert_eq(StringName(shield["kind"]), &"attack", "V4-10 O-08 shield intent kind attack")
	_assert_eq(StringName(shield["archetype"]), &"shield", "V4-10 O-08 shield intent echoes archetype")
	_assert_eq(StringName(shield["id"]), &"shield_bash", "V4-10 O-08 shield intent id shield_bash")
	_assert_eq(str(shield["label"]), "盾击", "V4-10 O-08 shield label 盾击")
	_assert_eq(str(shield["suffix"]), "（AT 延迟）", "V4-10 O-08 shield suffix notes AT delay")
	var sspec: Dictionary = shield["spec"]
	_assert_almost(float(sspec["damage_ratio"]), 0.95, "V4-10 O-08 shield bash ratio 0.95")
	_assert_almost(float(sspec["delay_at"]), 4.0, "V4-10 O-08 shield bash AT delay 4")
	_assert_eq(StringName(sspec["shape"]), &"single", "V4-10 O-08 shield bash single target")
	_assert_eq(int(sspec["radius"]), 1, "V4-10 O-08 shield bash radius 1")
	_assert_eq(int(sspec["cp_cost"]), 0, "V4-10 O-08 enemy skill has no CP cost")
	_assert_eq(int(sspec["cp_gain_on_hit"]), 0, "V4-10 O-08 enemy skill grants no CP")
	_assert_false(bool(sspec["friendly_fire"]), "V4-10 O-08 enemy skill no friendly fire")
	_assert_eq(StringName(sspec["id"]), &"shield_bash", "V4-10 O-08 spec carries its id")
	_assert_true(_has_all_keys(sspec, base_keys), "V4-10 O-08 shield spec satisfies CombatResolver contract")

	# ranged: 投石 1.0x line radius 2
	var ranged: Dictionary = EnemyIntentSystem.choose_intent({"archetype": "ranged"})
	_assert_eq(StringName(ranged["id"]), &"ranged_shot", "V4-10 O-08 ranged intent id ranged_shot")
	_assert_eq(str(ranged["label"]), "投石", "V4-10 O-08 ranged label 投石")
	_assert_eq(str(ranged["suffix"]), "（直线）", "V4-10 O-08 ranged suffix notes line")
	var rspec: Dictionary = ranged["spec"]
	_assert_almost(float(rspec["damage_ratio"]), 1.0, "V4-10 O-08 ranged shot ratio 1.0")
	_assert_eq(StringName(rspec["shape"]), &"line", "V4-10 O-08 ranged shot is a line")
	_assert_eq(int(rspec["radius"]), 2, "V4-10 O-08 ranged shot reaches 2 tiles")
	_assert_almost(float(rspec["delay_at"]), 0.0, "V4-10 O-08 ranged shot has no AT delay")
	_assert_true(_has_all_keys(rspec, base_keys), "V4-10 O-08 ranged spec satisfies CombatResolver contract")

	# skirmisher: 扰袭 1.0x + AT delay 2
	var skirm: Dictionary = EnemyIntentSystem.choose_intent({"archetype": "skirmisher"})
	_assert_eq(StringName(skirm["id"]), &"skirmisher_harass", "V4-10 O-08 skirmisher intent id skirmisher_harass")
	_assert_eq(str(skirm["label"]), "扰袭", "V4-10 O-08 skirmisher label 扰袭")
	_assert_eq(str(skirm["suffix"]), "（AT 延迟）", "V4-10 O-08 skirmisher suffix notes AT delay")
	var kspec: Dictionary = skirm["spec"]
	_assert_almost(float(kspec["damage_ratio"]), 1.0, "V4-10 O-08 skirmisher harass ratio 1.0")
	_assert_almost(float(kspec["delay_at"]), 2.0, "V4-10 O-08 skirmisher harass AT delay 2")
	_assert_eq(StringName(kspec["shape"]), &"single", "V4-10 O-08 skirmisher harass single target")
	_assert_true(_has_all_keys(kspec, base_keys), "V4-10 O-08 skirmisher spec satisfies CombatResolver contract")

	# bruiser: basic <-> 重砸 1.3x every 2nd action
	var bruiser: Dictionary = {"archetype": "bruiser"}
	var b0: Dictionary = EnemyIntentSystem.choose_intent(bruiser)
	_assert_eq(StringName(b0["id"]), &"basic", "V4-10 O-08 bruiser action 1 is basic attack")
	_assert_eq(StringName(b0["kind"]), &"attack", "V4-10 O-08 bruiser basic intent kind attack")
	_assert_almost(float((b0["spec"] as Dictionary)["damage_ratio"]), 1.0, "V4-10 O-08 bruiser basic ratio 1.0")
	_assert_true(_has_all_keys(b0["spec"], base_keys), "V4-10 O-08 bruiser basic spec satisfies contract")
	EnemyIntentSystem.record_action(bruiser)
	var b1: Dictionary = EnemyIntentSystem.choose_intent(bruiser)
	_assert_eq(StringName(b1["id"]), &"bruiser_heavy", "V4-10 O-08 bruiser action 2 is heavy smash")
	_assert_eq(str(b1["label"]), "重砸", "V4-10 O-08 bruiser heavy label 重砸")
	_assert_eq(str(b1["suffix"]), "（重击）", "V4-10 O-08 bruiser heavy suffix 重击")
	_assert_almost(float((b1["spec"] as Dictionary)["damage_ratio"]), 1.3, "V4-10 O-08 bruiser heavy ratio 1.3")
	_assert_true(_has_all_keys(b1["spec"], base_keys), "V4-10 O-08 bruiser heavy spec satisfies contract")
	EnemyIntentSystem.record_action(bruiser)
	var b2: Dictionary = EnemyIntentSystem.choose_intent(bruiser)
	_assert_eq(StringName(b2["id"]), &"basic", "V4-10 O-08 bruiser action 3 returns to basic")
	_assert_eq(int(bruiser.get("ai_actions", 0)), 2, "V4-10 O-08 record_action increments ai_actions")

	# caster: telegraphed chant -> 深渊咒炎 diamond r1 1.35x + 10 stress; interrupted -> 反噬 jab
	var caster: Dictionary = {"archetype": "caster"}
	var cast_intent: Dictionary = EnemyIntentSystem.choose_intent(caster)
	_assert_eq(StringName(cast_intent["kind"]), &"cast", "V4-10 O-08 caster intent kind cast")
	_assert_eq(StringName(cast_intent["id"]), &"enemy_cinder_glyph", "V4-10 O-08 caster spell id enemy_cinder_glyph")
	_assert_eq(str(cast_intent["label"]), "深渊咒炎", "V4-10 O-08 caster spell label 深渊咒炎")
	_assert_eq(str(cast_intent["suffix"]), "（读条）", "V4-10 O-08 caster intent suffix 读条")
	_assert_almost(float(cast_intent["cast_start_at"]), 45.0, "V4-10 O-08 caster restarts AT at 45 while chanting")
	var cspec: Dictionary = cast_intent["spec"]
	_assert_almost(float(cspec["damage_ratio"]), 1.35, "V4-10 O-08 cinder glyph ratio 1.35")
	_assert_eq(StringName(cspec["shape"]), &"diamond", "V4-10 O-08 cinder glyph diamond shape")
	_assert_eq(int(cspec["radius"]), 1, "V4-10 O-08 cinder glyph radius 1")
	_assert_eq(int(cspec["stress_delta"]), 10, "V4-10 O-08 cinder glyph adds 10 stress")
	_assert_almost(float(cspec["cast_time_at"]), 25.0, "V4-10 O-08 cinder glyph cast_time_at 25")
	_assert_true(_has_all_keys(cspec, base_keys), "V4-10 O-08 cinder glyph spec satisfies CombatResolver contract")
	var spell: Dictionary = EnemyIntentSystem.get_spell(&"enemy_cinder_glyph")
	_assert_almost(float(spell["damage_ratio"]), 1.35, "V4-10 O-08 get_spell returns the cinder glyph")
	_assert_eq(StringName(spell["shape"]), &"diamond", "V4-10 O-08 get_spell returns diamond shape")
	_assert_true(EnemyIntentSystem.get_spell(&"no_such_spell").is_empty(),
		"V4-10 O-08 get_spell returns {} for unknown ids")

	EnemyIntentSystem.on_cast_interrupted(caster)
	_assert_eq(int(caster.get("ai_recast_block", 0)), EnemyIntentSystem.CASTER_RECAST_BLOCK_ACTIONS,
		"V4-10 O-08 on_cast_interrupted sets recast block")
	_assert_eq(int(caster.get("ai_recast_block", 0)), 1, "V4-10 O-08 recast block lasts one action")
	var jab: Dictionary = EnemyIntentSystem.choose_intent(caster)
	_assert_eq(StringName(jab["kind"]), &"attack", "V4-10 O-08 blocked caster casts a jab attack")
	_assert_eq(StringName(jab["id"]), &"caster_jab", "V4-10 O-08 blocked caster id caster_jab")
	_assert_eq(str(jab["label"]), "反噬", "V4-10 O-08 blocked caster label 反噬")
	_assert_eq(str(jab["suffix"]), "（读条被打断）", "V4-10 O-08 blocked caster suffix notes interrupt")
	_assert_almost(float((jab["spec"] as Dictionary)["damage_ratio"]), 0.5, "V4-10 O-08 caster jab ratio 0.5")
	EnemyIntentSystem.record_action(caster)
	_assert_eq(int(caster.get("ai_recast_block", 0)), 0, "V4-10 O-08 recast block consumed by the jab action")
	_assert_eq(int(caster.get("ai_actions", 0)), 1, "V4-10 O-08 caster ai_actions incremented")
	_assert_eq(StringName(EnemyIntentSystem.choose_intent(caster)["kind"]), &"cast",
		"V4-10 O-08 caster resumes chanting after the forced jab")

	# record_action without a block leaves block untouched at 0.
	var no_block: Dictionary = {"archetype": "shield"}
	EnemyIntentSystem.record_action(no_block)
	_assert_eq(int(no_block.get("ai_actions", 0)), 1, "V4-10 O-08 record_action counts non-caster actions")
	_assert_eq(int(no_block.get("ai_recast_block", 0)), 0, "V4-10 O-08 record_action does not create a block")

	# unknown / missing archetype falls back to the basic single attack.
	var unknown: Dictionary = EnemyIntentSystem.choose_intent({"archetype": "dragon"})
	_assert_eq(StringName(unknown["kind"]), &"attack", "V4-10 O-08 unknown archetype intent kind attack")
	_assert_eq(StringName(unknown["id"]), &"basic", "V4-10 O-08 unknown archetype falls back to basic")
	_assert_eq(str(unknown["label"]), "普通攻击", "V4-10 O-08 unknown archetype label 普通攻击")
	_assert_eq(str(unknown["suffix"]), "", "V4-10 O-08 unknown archetype has no suffix")
	_assert_true(_has_all_keys(unknown["spec"], base_keys), "V4-10 O-08 fallback spec satisfies contract")
	var missing: Dictionary = EnemyIntentSystem.choose_intent({})
	_assert_eq(StringName(missing["id"]), &"basic", "V4-10 O-08 missing archetype falls back to basic")
	_assert_eq(EnemyIntentSystem.archetype_of({"archetype": &"shield"}), &"shield", "V4-10 O-08 archetype_of reads StringName")
	_assert_eq(EnemyIntentSystem.archetype_of({}), &"", "V4-10 O-08 archetype_of defaults to empty")
	_assert_almost(float(EnemyIntentSystem.BASE_ACTION["damage_ratio"]), base_ratio_before,
		"V4-10 O-08 BASE_ACTION constant is never mutated")
	_assert_eq(EnemyIntentSystem.BRUISER_HEAVY_EVERY, 2, "V4-10 O-08 bruiser heavy cadence is every 2nd action")


# ---------------------------------------------------------------------------
# O-05 / O-06 / O-08b: live UI (cycle texts, banner clear, archetype sheets)
# ---------------------------------------------------------------------------
func _test_o05_o06_o08b_live_ui() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		_assert_true(false, "V4-10 O-05 GameState autoload available for live UI test")
		return
	var prev_state: CycleStateData = gs.call("get_cycle_state")
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	# MainController._ready() calls reset_cycle_state(1) in place, so the scenario
	# state must be installed after the scene is up (same as the other UI tests).
	var s := CycleStateData.new()
	s.cycle_number = 2
	s.legacy_tokens = 0
	s.legacy_progress = 6
	s.reputation = 20
	gs.call("set_cycle_state", s)
	var session: GameSession = main.get("session")
	var cycle: Control = main.get("screens")[&"cycle"]
	var town: Control = main.get("screens")[&"town"]
	var battle: Control = main.get("screens")[&"battle"]
	if session == null or cycle == null or town == null or battle == null:
		_assert_true(false, "V4-10 Main tabs (town/cycle/battle) instantiated")
		main.queue_free()
		await process_frame
		gs.call("set_cycle_state", prev_state)
		return

	# ---- O-06: banner is cleared when entering the cycle summary ----
	var banner_panel := main.get_node_or_null("EventBannerPanel") as Control
	var banner_label := main.get_node_or_null("EventBannerPanel/EventBanner") as Label
	_assert_true(banner_panel != null and banner_label != null, "V4-10 O-06 Main renders EventBannerPanel/EventBanner")
	if banner_panel != null:
		main.call("show_screen", &"town")
		main.call("show_event_banner", "委托完成：清剿哥布林头目", 5.0)
		_assert_true(banner_panel.visible, "V4-10 O-06 show_event_banner shows the banner")
		_assert_true(float(main.get("_banner_timer")) > 0.0, "V4-10 O-06 banner timer is running")
		main.call("show_screen", &"town")
		_assert_true(banner_panel.visible, "V4-10 O-06 switching between non-cycle screens keeps the banner")
		main.call("show_screen", &"cycle")
		_assert_false(banner_panel.visible, "V4-10 O-06 entering cycle screen dismisses the lingering banner")
		_assert_almost(float(main.get("_banner_timer")), 0.0, "V4-10 O-06 banner timer reset to 0 on cycle screen")
		main.call("show_screen", &"town")
		main.call("show_event_banner", "Boss 讨伐完成：终末守望者", 5.0)
		_assert_true(banner_panel.visible, "V4-10 O-06 banner can be shown again after being cleared")
		main.call("clear_event_banner")
		_assert_false(banner_panel.visible, "V4-10 O-06 clear_event_banner hides the banner directly")
		_assert_almost(float(main.get("_banner_timer")), 0.0, "V4-10 O-06 clear_event_banner zeroes the timer")
		# Banner must not overlap the first Meta line once the cycle screen is shown.
		main.call("show_event_banner", "委托完成：清剿哥布林头目", 5.0)
		main.call("show_screen", &"cycle")
		_assert_false(banner_panel.visible, "V4-10 O-06 cycle settlement has no residual banner on top of Meta text")

	# ---- O-05: cycle summary shows cumulative progress, not a bare token count ----
	main.call("show_screen", &"cycle")
	cycle.call("refresh")
	var meta_label := cycle.get("_meta_label") as Label
	var local_label := cycle.get("_local_label") as Label
	_assert_true(meta_label != null and local_label != null, "V4-10 O-05 CycleSummary labels exist")
	if meta_label != null:
		_assert_true(meta_label.text.contains("遗产代币 0"), "V4-10 O-05 Meta line still shows legacy token count")
		_assert_true(meta_label.text.contains("累计进度 6/20"), "V4-10 O-05 Meta line shows cumulative legacy progress 6/20")
	if local_label != null:
		_assert_true(local_label.text.contains("折算 10"), "V4-10 O-05 Local line shows converted reputation 10")
		_assert_true(local_label.text.contains("本轮 +0 遗产代币"), "V4-10 O-05 Local line says 0 tokens this cycle")
		_assert_true(local_label.text.contains("结算后进度 16/20"), "V4-10 O-05 Local line previews 16/20 progress after settlement")

	main.call("show_screen", &"town")
	var summary_label := town.get("_summary_label") as Label
	_assert_true(summary_label != null, "V4-10 O-05 TownHub summary label exists")
	if summary_label != null:
		_assert_true(summary_label.text.contains("遗产 0（6/20）"),
			"V4-10 O-05 TownHub header shows legacy progress 6/20")

	# Rollover through the real UI: 6 carried + 10 converted = 16 -> 0 tokens, 16/20 kept.
	main.call("show_screen", &"cycle")
	cycle.call("_on_start_next_cycle")
	await process_frame
	var st_after: CycleStateData = gs.call("get_cycle_state")
	_assert_eq(int(st_after.cycle_number), 3, "V4-10 O-05 UI rollover advances to cycle 3")
	_assert_eq(int(st_after.legacy_tokens), 0, "V4-10 O-05 UI rollover mints 0 tokens for 16/20 progress")
	_assert_eq(int(st_after.legacy_progress), 16, "V4-10 O-05 UI rollover carries 16/20 Meta progress")
	_assert_eq(int(st_after.reputation), 0, "V4-10 O-05 UI rollover resets reputation")
	var last_log := ""
	if session.event_log.size() > 0:
		last_log = str(session.event_log[session.event_log.size() - 1])
	_assert_true(last_log.contains("累计进度 6/20 → +0 遗产代币（进度余 16/20）"),
		"V4-10 O-05 rollover log explains carried progress (got: %s)" % last_log)
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"town", "V4-10 O-05 UI rollover returns to town")
	town.call("refresh")
	if summary_label != null:
		_assert_true(summary_label.text.contains("（16/20）"), "V4-10 O-05 TownHub header updates to 16/20 progress")

	# ---- O-08b: live BattleScene picks sheets from unit archetype ----
	# v404 test owns the sheet pixel contract; here we prove BattleScene passes
	# `unit_states[uid].archetype` through UnitView -> PixelUnitSprite.
	session.pending_boss_id = &""
	session.pending_encounter_id = &"abyss_cult"
	battle.call("reset_battle")
	await process_frame
	var sheet_expect := {
		&"enemy_1": "goblin_shield.png",
		&"enemy_2": "goblin_warlock.png",
		&"enemy_3": "goblin_warlock.png",
	}
	var bboard: GridBoard = battle.get("board")
	var bviews: Dictionary = battle.get("_cell_views")
	var bstates: Dictionary = battle.get("unit_states")
	for eid in sheet_expect.keys():
		var cell: Vector2i = bboard.get_unit_cell(eid)
		var view = bviews.get(cell)
		_assert_true(view != null, "V4-10 O-08b %s has a cell view" % str(eid))
		if view == null:
			continue
		var stage := view.get("pixel_stage") as PixelUnitSprite
		_assert_true(stage != null and stage.has_unit_sprite(), "V4-10 O-08b %s renders a unit sprite" % str(eid))
		if stage != null:
			var tex_path := str(stage.get_sprite_node().texture.resource_path) if stage.get_sprite_node().texture != null else ""
			_assert_eq(tex_path.get_file(), String(sheet_expect[eid]),
				"V4-10 O-08b %s (%s) renders its archetype sheet" % [str(eid), str(bstates[eid].get("archetype", ""))])
			_assert_eq(stage.archetype, StringName(str(bstates[eid].get("archetype", ""))),
				"V4-10 O-08b %s pixel stage bound to archetype" % str(eid))

	main.queue_free()
	await process_frame
	gs.call("set_cycle_state", prev_state)


# ---------------------------------------------------------------------------
# O-07 / O-08a: live BattleScene enemy turn wiring (scan / interrupt / jab)
# ---------------------------------------------------------------------------
func _test_o07_live_battle_flow() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var battle: Control = main.get("screens")[&"battle"]
	if session == null or battle == null:
		_assert_true(false, "V4-10 O-08 live battle available")
		main.queue_free()
		await process_frame
		return
	session.pending_boss_id = &""
	session.pending_encounter_id = &"abyss_cult"
	battle.call("reset_battle")
	await process_frame

	var states: Dictionary = battle.get("unit_states")
	var board: GridBoard = battle.get("board")
	var atq: ATQueue = battle.get("at_queue")
	if not states.has(&"enemy_2") or board == null or atq == null:
		_assert_true(false, "V4-10 O-08 abyss_cult battle exposes unit_states/board/at_queue")
		main.queue_free()
		await process_frame
		return
	_assert_eq(StringName(str(states[&"enemy_2"].get("archetype", ""))), &"caster", "V4-10 O-08 abyss_cult enemy_2 is the caster")
	_assert_eq(StringName(str(states[&"enemy_1"].get("archetype", ""))), &"shield", "V4-10 O-08 abyss_cult enemy_1 is the shield guard")
	_assert_false(bool(states[&"enemy_2"].get("is_player", true)), "V4-10 O-08 caster is an enemy")

	# Freeze the AT cascade so each hooked action can be observed in isolation.
	battle.set("finished", true)

	# --- 1. caster begins a telegraphed chant ---
	battle.set("active_actor", &"enemy_2")
	battle.call("_enemy_turn")
	var log1 := str(battle.get("_log_text"))
	_assert_true(log1.contains("开始吟唱「深渊咒炎」"), "V4-10 O-08 live caster logs the chant start")
	_assert_true(log1.contains("击退 2 格或眩晕可打断"), "V4-10 O-08 chant log teaches the interrupt rule")
	var caster_entry = atq._entries.get(&"enemy_2")
	_assert_true(caster_entry != null and bool(caster_entry.is_casting), "V4-10 O-08 live caster entry is casting")
	if caster_entry != null:
		_assert_eq(StringName(str(caster_entry.cast_skill_id)), &"enemy_cinder_glyph", "V4-10 O-08 ATQueue stores the cinder glyph id")
		_assert_true(caster_entry.cast_target_cell != Vector2i(-1, -1), "V4-10 O-08 chant stores a target cell")
		_assert_true(absf(float(caster_entry.at_progress) - 45.0) <= 0.01, "V4-10 O-08 chant restarts AT progress at 45")
		_assert_eq(int(states[&"enemy_2"].get("ai_actions", 0)), 0,
			"V4-10 O-08 beginning a chant does not yet count as a resolved action")

	# --- 2. chant resolves: 深渊咒炎 hits the hero cluster for 1.35x + 10 stress ---
	var cast_cell := Vector2i(-1, -1)
	if caster_entry != null:
		cast_cell = caster_entry.cast_target_cell
	var hp_before := int(states[&"hero_1"].get("hp", 0)) + int(states[&"hero_2"].get("hp", 0))
	var stress_before := int(states[&"hero_1"].get("stress", 0)) + int(states[&"hero_2"].get("stress", 0))
	battle.call("_resolve_enemy_cast", &"enemy_cinder_glyph", cast_cell)
	var log2 := str(battle.get("_log_text"))
	_assert_true(log2.contains("完成「深渊咒炎」的吟唱"), "V4-10 O-08 live cast resolve logs the chant completion")
	var hp_after := int(states[&"hero_1"].get("hp", 0)) + int(states[&"hero_2"].get("hp", 0))
	var stress_after := int(states[&"hero_1"].get("stress", 0)) + int(states[&"hero_2"].get("stress", 0))
	_assert_true(hp_after < hp_before, "V4-10 O-08 cinder glyph damages the heroes (hp %d -> %d)" % [hp_before, hp_after])
	# CombatResolver adds the universal +8 hostile-hit stress on top of stress_delta 10.
	var stress_gain := stress_after - stress_before
	_assert_eq(stress_gain, 2 * (10 + 8),
		"V4-10 O-08 cinder glyph adds stress_delta 10 (+8 hostile) to both struck heroes")
	_assert_eq(int(states[&"enemy_2"].get("ai_actions", 0)), 1, "V4-10 O-08 resolved enemy cast records one action")

	# --- 3. caster starts another chant, then hero knockback (2 tiles into the wall) interrupts ---
	battle.set("active_actor", &"enemy_2")
	battle.call("_enemy_turn")
	_assert_true(caster_entry != null and bool(caster_entry.is_casting), "V4-10 O-08 caster begins a second chant")
	states[&"enemy_2"]["hp"] = 99  # isolate the interrupt logic from damage rolls
	var caster_cell: Vector2i = board.get_unit_cell(&"enemy_2")
	var push_spec: Dictionary = battle.BASIC_ATTACK.duplicate(true)
	push_spec["push_distance"] = 2
	battle.set("active_actor", &"hero_1")
	battle.call("_execute_action", &"hero_1", push_spec, caster_cell)
	var log3 := str(battle.get("_log_text"))
	_assert_true(log3.contains("的读条被打断！"), "V4-10 O-08 knockback logs the interrupted chant")
	_assert_true(log3.contains("的吟唱被打断，下一动只能反噬！"), "V4-10 O-08 interrupted enemy caster is marked for a jab")
	_assert_true(caster_entry != null and not bool(caster_entry.is_casting), "V4-10 O-08 interrupt clears the ATQueue casting flag")
	_assert_eq(int(states[&"enemy_2"].get("ai_recast_block", 0)), 1, "V4-10 O-08 interrupt sets the one-action recast block")

	# --- 4. next caster turn is the forced 反噬 jab (0.5x), block consumed ---
	battle.set("active_actor", &"enemy_2")
	battle.call("_enemy_turn")
	var log4 := str(battle.get("_log_text"))
	_assert_true(log4.contains("发动「反噬」（读条被打断）"), "V4-10 O-08 interrupted caster's next action logs 反噬（读条被打断）")
	_assert_eq(int(states[&"enemy_2"].get("ai_actions", 0)), 2, "V4-10 O-08 jab counts as the caster's next action")
	_assert_eq(int(states[&"enemy_2"].get("ai_recast_block", 0)), 0, "V4-10 O-08 recast block consumed by the jab")
	_assert_true(caster_entry != null and not bool(caster_entry.is_casting), "V4-10 O-08 jab is an attack, not a new chant")

	# --- 5. the action after the jab resumes chanting ---
	battle.call("_enemy_turn")
	var log5 := str(battle.get("_log_text"))
	_assert_true(log5.contains("开始吟唱「深渊咒炎」"), "V4-10 O-08 caster resumes chanting after the forced jab")
	_assert_true(caster_entry != null and bool(caster_entry.is_casting), "V4-10 O-08 resumed chant sets the ATQueue casting flag")
	_assert_eq(int(states[&"enemy_2"].get("ai_actions", 0)), 2,
		"V4-10 O-08 beginning the new chant does not increment ai_actions yet")

	battle.set("finished", false)
	main.queue_free()
	await process_frame
