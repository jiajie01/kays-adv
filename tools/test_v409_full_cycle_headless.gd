extends SceneTree

## V4-09 gate: full-cycle playthrough contract (town -> quest evolution -> 7-node
## dungeon route with 2 real battles + camp + relic + pre-boss shrine + boss ->
## cycle summary -> cycle 2 inheritance) driven through the real Main.tscn UI.
## Also guards the four V4-09 playtest fixes: cycle-2 party state reset, BGM loop_end,
## log-label overflow clamp, and the dungeon item-bar empty-hint wrap.
## Deterministic: battle/dungeon RNG seeds are pinned before each fight.

var _passed: int = 0
var _failures: Array[String] = []
var _battle_seed_base: int = 40961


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


func _collect_controls(node: Node, out: Array[Control]) -> void:
	if node is Control and (node as Control).visible:
		out.append(node as Control)
	for child in node.get_children():
		_collect_controls(child, out)


func _layout_overflow(screen: Control) -> Array[String]:
	var rect := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var ctrls: Array[Control] = []
	_collect_controls(screen, ctrls)
	var over: Array[String] = []
	for c in ctrls:
		if not (c is Button or c is Label):
			continue
		var r: Rect2 = c.get_global_rect()
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if not rect.encloses(r):
			over.append("%s '%s' rect=%s" % [c.get_class(), str(c.get("text")), str(r)])
	return over


func _party_hp_pct(session: GameSession) -> float:
	var hp := 0
	var mx := 0
	for hero in session.roster:
		hp += maxi(0, int(hero.get("hp", 0)))
		mx += maxi(0, int(hero.get("max_hp", 0)))
	return 100.0 * float(hp) / float(maxi(mx, 1))


func _unit_texture_path(battle: Control, uid: StringName) -> String:
	var board: GridBoard = battle.get("board")
	var cell_views: Dictionary = battle.get("_cell_views")
	var view = cell_views.get(board.get_unit_cell(uid))
	if view == null:
		return ""
	var stage = view.get("pixel_stage") as PixelUnitSprite
	if stage == null:
		return ""
	var spr := stage.get_sprite_node()
	if spr == null or spr.texture == null:
		return ""
	return str(spr.texture.resource_path)


## Greedy policy mirrored from tools/balance_sim.gd (same as the live V4-09 driver).
func _score_action(
	battle: Control, actor_id: StringName, origin: Vector2i, facing: Vector2i,
	spec: Dictionary, target_cell: Vector2i, supplies: int
) -> float:
	var states: Dictionary = battle.get("unit_states")
	var board: GridBoard = battle.get("board")
	var queue: ATQueue = battle.get("at_queue")
	var boss_id := StringName(str(battle.get("boss_id")))
	var actor: Dictionary = states[actor_id]
	var cells := board.get_aoe_cells(
		origin, target_cell, StringName(str(spec.get("shape", "single"))),
		int(spec.get("radius", 1)), facing
	)
	var base_atk := float(actor.get("atk", 10))
	var ratio := float(spec.get("damage_ratio", 1.0))
	var delay_at := float(spec.get("delay_at", 0.0))
	var ally_only := bool(spec.get("ally_only", false))
	var friendly := bool(spec.get("friendly_fire", false))
	var push_dist := int(spec.get("push_distance", 0))
	var stun := bool(spec.get("stun", false))
	var haste_rounds := int(spec.get("haste_rounds", 0))
	var haste_pct := float(spec.get("haste_speed_pct", 0.0))
	var score := 0.0
	var hit_any := false
	for entry in cells:
		var cell: Vector2i = entry["cell"]
		var weight := float(entry["weight"])
		var tid := board.get_unit_at(cell)
		if tid == &"" or not states.has(tid):
			continue
		var t: Dictionary = states[tid]
		if int(t.get("hp", 0)) <= 0:
			continue
		var same_side := bool(t.get("is_player", false)) == bool(actor.get("is_player", false))
		if ally_only and not same_side:
			continue
		if same_side and not friendly and tid != actor_id:
			continue
		hit_any = true
		if not same_side:
			var cover_mult := 0.75 if board.get_terrain(cell) == GridBoard.TerrainType.COVER else 1.0
			var back_mult := 1.0
			var to_att := Vector2i(signi(origin.x - cell.x), signi(origin.y - cell.y))
			var tf := CombatResolver.get_facing(t)
			if to_att != Vector2i.ZERO and (to_att.x * tf.x + to_att.y * tf.y) < 0:
				back_mult = 1.25
			var dmg := base_atk * ratio * weight * cover_mult * back_mult
			score += minf(dmg, float(int(t["hp"])))
			if dmg >= float(int(t["hp"])):
				score += 0.2 * float(int(t["hp"])) + float(t.get("atk", 8)) * 1.0
				if tid == boss_id:
					score += 20.0
			if delay_at > 0.0 and queue.get_delay_count(tid) < ATQueue.MAX_DELAY_PER_TARGET:
				score += delay_at / 100.0 * float(t.get("atk", 8)) * 0.85
			if push_dist != 0 and ratio > 0.0:
				score += 1.5
			if stun:
				score += 3.0
		else:
			if delay_at < 0.0:
				score += (-delay_at) / 100.0 * float(t.get("atk", 10)) * 0.55
			if haste_rounds > 0 and haste_pct > 0.0:
				score += haste_pct * float(haste_rounds) * float(t.get("atk", 10)) * 0.55
			var sdel := int(spec.get("stress_delta", 0))
			if sdel < 0:
				var relief := mini(-sdel, int(t.get("stress", 0)))
				score += float(relief) * 0.45
				score += float(maxi(0, -sdel - relief)) * 0.05
	if not hit_any:
		return -99.0
	score -= float(spec.get("cp_cost", 0)) * 0.12
	if ratio > 0.0:
		score += float(spec.get("cp_gain_on_hit", 0)) * 0.12
	score -= float(spec.get("overload_stress", 0)) * 0.15
	var sc := int(spec.get("supplies_cost", 0))
	if sc > 0:
		var style := str(spec.get("supply_style", "strict"))
		if style == "optional":
			score -= float(sc) * (2.2 if supplies >= 3 else 0.8)
		elif style == "overdraft":
			score -= float(sc) * 2.0
			if supplies < sc:
				score -= 8.0
		else:
			score -= float(sc) * (1.6 if supplies >= 2 else 0.6)
	return score


func _choose_action(battle: Control, actor_id: StringName) -> Dictionary:
	var states: Dictionary = battle.get("unit_states")
	var actor: Dictionary = states.get(actor_id, {})
	if actor.is_empty():
		return {"kind": "guard", "cell": Vector2i(-1, -1), "index": -1}
	var board: GridBoard = battle.get("board")
	var queue: ATQueue = battle.get("at_queue")
	var skills: Array = battle.get("skills")
	var scraft: Dictionary = battle.get("s_craft")
	var supplies: int = int(battle.call("_party_supplies"))
	var origin: Vector2i = board.get_unit_cell(actor_id)
	var facing: Vector2i = CombatResolver.get_facing(actor)
	var best_score := 2.4
	var best: Dictionary = {"kind": "guard", "spec": {}, "cell": Vector2i(-1, -1), "index": -1}
	var candidates: Array[Dictionary] = []
	candidates.append({"kind": "basic", "spec": battle.call("_spec_for_slot", -1), "index": -1})
	for i in range(skills.size()):
		candidates.append({"kind": "skill", "spec": skills[i], "index": i})
	if not scraft.is_empty() and int(actor.get("cp", 0)) >= 100 \
			and not bool(queue.get("_turn_interrupt_used_this_round")):
		candidates.append({"kind": "scraft", "spec": scraft, "index": -2})
	for cand in candidates:
		var raw: Dictionary = cand["spec"]
		if raw.is_empty():
			continue
		var prep := TideResonanceSystem.prepare_skill(raw, supplies)
		if not bool(prep.get("allowed", true)):
			continue
		var spec: Dictionary = prep.get("spec", raw)
		if int(actor.get("cp", 0)) < int(spec.get("cp_cost", 0)):
			continue
		for y in range(board.height):
			for x in range(board.width):
				var cell := Vector2i(x, y)
				if board.get_terrain(cell) == GridBoard.TerrainType.WALL:
					continue
				var val := _score_action(battle, actor_id, origin, facing, spec, cell, supplies)
				if val > best_score + 0.0001:
					best_score = val
					best = {"kind": str(cand["kind"]), "spec": spec, "cell": cell, "index": int(cand["index"])}
	return best


func _auto_play_battle(battle: Control) -> Dictionary:
	var states: Dictionary = battle.get("unit_states")
	var steps := 0
	var counts := {"basic": 0, "skill": 0, "scraft": 0, "guard": 0}
	while not bool(battle.get("finished")) and steps < 400:
		var actor := StringName(str(battle.get("active_actor")))
		if not states.has(actor):
			break
		if not bool(states[actor].get("is_player", false)):
			break
		steps += 1
		var choice := _choose_action(battle, actor)
		var kind := str(choice.get("kind", "guard"))
		counts[kind] = int(counts.get(kind, 0)) + 1
		if kind == "guard":
			battle.call("_on_guard")
		elif kind == "scraft":
			battle.call("_on_scraft_selected")
			if int(battle.get("selected_skill_index")) == -2:
				battle.call("_on_cell_pressed", choice["cell"] as Vector2i)
			else:
				battle.call("_on_guard")
		elif kind == "basic":
			battle.call("_on_basic_attack_selected")
			battle.call("_on_cell_pressed", choice["cell"] as Vector2i)
		else:
			var idx := int(choice.get("index", -1))
			battle.call("_on_skill_selected", idx)
			if int(battle.get("selected_skill_index")) == idx:
				battle.call("_on_cell_pressed", choice["cell"] as Vector2i)
			else:
				battle.call("_on_guard")
		await process_frame
	var result: Dictionary = {}
	var raw = battle.get("battle_result")
	if raw is Dictionary:
		result = (raw as Dictionary).duplicate(true)
	return {"finished": bool(battle.get("finished")), "result": result, "steps": steps, "counts": counts}


func _test_bgm_loop_points(am: Node) -> void:
	_assert_true(am != null, "V4-09 AudioManager autoload exists")
	if am == null:
		return
	for bgm_id in [&"bgm_town", &"bgm_dungeon", &"bgm_battle", &"bgm_boss"]:
		var stream = am.call("_load_stream", bgm_id, true)
		if bgm_id == &"bgm_town":
			# V4-51: town ships as an MP3 track; looping comes from stream.loop.
			_assert_true(stream is AudioStreamMP3, "V4-09 bgm_town stream is AudioStreamMP3")
			if stream is AudioStreamMP3:
				_assert_true((stream as AudioStreamMP3).loop, "V4-09 bgm_town stream loops")
			continue
		_assert_true(stream is AudioStreamWAV, "V4-09 %s stream is AudioStreamWAV" % str(bgm_id))
		if not (stream is AudioStreamWAV):
			continue
		var wav := stream as AudioStreamWAV
		_assert_eq(wav.loop_mode, AudioStreamWAV.LOOP_FORWARD, "V4-09 %s loop_mode FORWARD" % str(bgm_id))
		_assert_eq(wav.loop_begin, 0, "V4-09 %s loop_begin 0" % str(bgm_id))
		var expected_end := int(round(wav.get_length() * float(wav.mix_rate)))
		_assert_true(expected_end > 0, "V4-09 %s expected loop_end positive" % str(bgm_id))
		_assert_eq(wav.loop_end, expected_end, "V4-09 %s loop_end pinned to full length" % str(bgm_id))


func _run_tests() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var gs: Node = root.get_node_or_null("GameState")
	var am: Node = root.get_node_or_null("AudioManager")
	var session: GameSession = main.get("session")
	var st: CycleStateData = gs.call("get_cycle_state")
	var screens: Dictionary = main.get("screens")
	var town: Control = screens[&"town"]
	var dungeon: Control = screens[&"dungeon"]
	var camp: Control = screens[&"camp"]
	var job: Control = screens[&"job"]
	var battle: Control = screens[&"battle"]
	var cycle: Control = screens[&"cycle"]
	var banner := main.get_node_or_null("EventBannerPanel/EventBanner") as Label
	_assert_true(banner != null, "V4-09 live Main renders EventBanner")

	_test_bgm_loop_points(am)

	# ---- initial state ----
	_assert_eq(int(st.cycle_number), 1, "V4-09 starts at cycle 1")
	_assert_eq(int(st.current_day), 1, "V4-09 starts at day 1")
	_assert_eq(int(st.gold), 200, "V4-09 starting gold 200")
	_assert_eq(int(st.talent_points), 2, "V4-09 2 starting talent points")
	_assert_eq(str(session.route_id), "standard_patrol", "V4-09 fresh run uses standard patrol route")
	_assert_eq(_layout_overflow(town), [] as Array[String], "V4-09 town layout fits 1280x720 at start")
	_assert_eq(int(session.roster.size()), 2, "V4-09 duo party (hero_1 + hero_2)")
	_assert_eq(int(session.roster[0]["max_hp"]), 44, "V4-09 Kai base max HP 44")
	_assert_eq(int(session.roster[1]["max_hp"]), 32, "V4-09 Mingyue max HP 32")

	# ---- talents: spend the 2 initial points on the root branch ----
	main.call("show_screen", &"job")
	await process_frame
	job.call("_on_learn_talent", &"tal_root_hp")
	job.call("_on_learn_talent", &"tal_root_atk")
	await process_frame
	_assert_eq(int(st.talent_points), 0, "V4-09 initial 2 talent points spent")
	_assert_true(st.unlocked_talents.has(&"tal_root_hp") and st.unlocked_talents.has(&"tal_root_atk"),
		"V4-09 root talents unlocked")
	_assert_eq(int(session.roster[0]["max_hp"]), 52, "V4-09 tal_root_hp raises Kai max HP 44->52")
	_assert_eq(int(session.roster[0]["atk"]), 15, "V4-09 tal_root_atk raises Kai ATK 13->15")
	_assert_eq(_layout_overflow(job), [] as Array[String], "V4-09 job screen layout fits 1280x720")

	# ---- town: accept bounty, let it expire -> crisis evolution ----
	main.call("show_screen", &"town")
	await process_frame
	town.call("_on_accept_quest", &"bounty_goblin_chief")
	await process_frame
	_assert_eq(String(str(st.quest_states["bounty_goblin_chief"].get("status", ""))), "active",
		"V4-09 bounty accepted and active")
	for _i in range(3):
		town.call("_on_advance_day")
	await process_frame
	_assert_eq(int(st.current_day), 4, "V4-09 3 days advanced (day 4)")
	_assert_eq(String(str(st.quest_states["bounty_goblin_chief"].get("status", ""))), "expired",
		"V4-09 bounty expired after 3 days")
	_assert_eq(String(str(st.quest_states["crisis_village_siege"].get("status", ""))), "active",
		"V4-09 crisis_village_siege auto-accepted")
	_assert_true(st.world_flags.has(&"goblin_chief_escaped"), "V4-09 bounty fail flag written")
	_assert_eq(str(session.route_id), "abyss_ascent", "V4-09 crisis quest switches route to abyss_ascent")
	_assert_eq(str(banner.text), "危机演化 · 危机：村庄防御战", "V4-09 evolution banner text")
	_assert_true(banner.visible, "V4-09 evolution banner visible")
	# Full log tail now has 6 entries; the town layout must still fit (V4-09 clamp).
	_assert_eq(_layout_overflow(town), [] as Array[String], "V4-09 town layout fits with full event log")

	# ---- dungeon: 7-node abyss_ascent route ----
	town.call("_on_enter_dungeon")
	await process_frame
	dungeon.call("set_ambush_seed", 20261231)
	_assert_eq(int(session.dungeon_nodes.size()), 7, "V4-09 abyss_ascent has 7 nodes")
	_assert_eq(StringName(str(session.dungeon_nodes[4]["kind"])), &"shrine", "V4-09 node 5 is the pre-boss shrine")
	_assert_eq(StringName(str(session.dungeon_nodes[5]["kind"])), &"boss", "V4-09 node 6 is the boss")
	await process_frame
	_assert_eq(_layout_overflow(dungeon), [] as Array[String], "V4-09 dungeon layout fits 1280x720")
	# V4-09 fix: the empty item hint must render on one line, not as a vertical column.
	var item_box = dungeon.get("_item_box")
	_assert_true(item_box != null, "V4-09 dungeon has _item_box")
	if item_box is HBoxContainer:
		var empty_hint: Label = null
		for child in (item_box as HBoxContainer).get_children():
			if child is Label and str((child as Label).text).contains("无（"):
				empty_hint = child as Label
		_assert_true(empty_hint != null, "V4-09 empty item hint exists with empty inventory")
		if empty_hint != null:
			_assert_eq(empty_hint.autowrap_mode, TextServer.AUTOWRAP_OFF, "V4-09 empty item hint disables autowrap")
			_assert_true(empty_hint.size.y < 28.0,
				"V4-09 empty item hint stays a single line (height=%s)" % str(empty_hint.size.y))

	# ---- walk nodes 0..6 ----
	# node 0: battle abyss_cult
	dungeon.call("_on_advance")
	await process_frame
	await process_frame
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"battle", "V4-09 node 0 enters battle")
	_assert_eq(str(session.pending_encounter_id), "abyss_cult", "V4-09 node 0 encounter is abyss_cult")
	_assert_eq(int(battle.get("unit_states").size()), 5, "V4-09 abyss_cult fields 5 units (2 heroes + 3 enemies)")
	_assert_eq(_unit_texture_path(battle, &"enemy_1").get_file(), "goblin_shield.png", "V4-10 abyss_cult shield enemy uses goblin_shield.png sheet")
	_assert_eq(_unit_texture_path(battle, &"enemy_2").get_file(), "goblin_warlock.png", "V4-10 abyss_cult caster enemy uses goblin_warlock.png sheet")
	_assert_eq(_unit_texture_path(battle, &"enemy_3").get_file(), "goblin_warlock.png", "V4-10 abyss_cult caster enemy 2 uses goblin_warlock.png sheet")
	_assert_eq(_unit_texture_path(battle, &"hero_1").get_file(), "hero_1.png", "V4-09 Kai uses hero_1 sheet")
	_assert_eq(_unit_texture_path(battle, &"hero_2").get_file(), "hero_2.png", "V4-09 Mingyue uses hero_2 sheet")
	await process_frame
	_assert_eq(_layout_overflow(battle), [] as Array[String], "V4-09 battle layout fits 1280x720")
	(battle.get("_rng") as RandomNumberGenerator).seed = _battle_seed_base
	var b0 := await _auto_play_battle(battle)
	await process_frame
	_assert_true(bool(b0["finished"]), "V4-09 abyss_cult battle finishes")
	_assert_true(bool(b0["result"].get("victory", false)), "V4-09 abyss_cult battle is won")
	_assert_true(int(b0["result"].get("rounds", 0)) >= 1, "V4-09 abyss_cult records rounds")
	_assert_eq(int(st.gold), 260, "V4-09 abyss_cult victory loot +60 gold")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"dungeon", "V4-09 battle returns to dungeon")
	_assert_eq(int(session.current_node), 0, "V4-09 still on node 0 after battle")

	# node 1: campfire rest
	dungeon.call("_on_advance")
	await process_frame
	await process_frame
	# Ambush is seed-pinned; if it ever rolls, resolve the battle first.
	if StringName(str(main.get("current_screen_id"))) == &"battle":
		(battle.get("_rng") as RandomNumberGenerator).seed = _battle_seed_base + 1
		var ambush := await _auto_play_battle(battle)
		_assert_true(bool(ambush["result"].get("victory", false)), "V4-09 campfire ambush (if any) is won")
		await process_frame
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"dungeon", "V4-09 camp node stays on dungeon until camp action")
	var hp_before_camp := _party_hp_pct(session)
	var supplies_before_camp := session.get_supplies()
	dungeon.call("_on_camp")
	await process_frame
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"camp", "V4-09 camp button opens CampView")
	camp.call("_on_rest")
	await process_frame
	await process_frame
	_assert_true(_party_hp_pct(session) > hp_before_camp, "V4-09 camp rest heals party")
	_assert_eq(session.get_supplies(), supplies_before_camp - 1, "V4-09 camp rest consumes 1 supply")
	_assert_true(str((camp.get("_mode_label") as Label).text).contains("双人互动"), "V4-09 camp dialogue uses duo mode")
	_assert_true(str((camp.get("_dialogue_label") as Label).text).contains("溟月"),
		"V4-09 camp dialogue includes Mingyue companion line")
	_assert_true(str((camp.get("_hint_label") as Label).text).contains("危机演化"),
		"V4-09 camp hint reports the crisis evolution")
	_assert_eq(_layout_overflow(camp), [] as Array[String], "V4-09 camp layout fits 1280x720")
	camp.call("_on_back")
	await process_frame
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"dungeon", "V4-09 camp back returns to dungeon")

	# node 2: shield_outpost battle -> completes crisis_village_siege
	dungeon.call("_on_advance")
	await process_frame
	await process_frame
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"battle", "V4-09 node 2 enters battle")
	_assert_eq(str(session.pending_encounter_id), "shield_outpost", "V4-09 node 2 encounter is shield_outpost")
	(battle.get("_rng") as RandomNumberGenerator).seed = _battle_seed_base + 2
	var b2 := await _auto_play_battle(battle)
	await process_frame
	_assert_true(bool(b2["result"].get("victory", false)), "V4-09 shield_outpost battle is won")
	_assert_eq(String(str(st.quest_states["crisis_village_siege"].get("status", ""))), "completed",
		"V4-09 crisis_village_siege completed after 2 wins")
	_assert_eq(int(st.talent_points), 2, "V4-09 main quest grants +2 talent points")
	_assert_eq(int(st.gold), 420, "V4-09 shield_outpost loot +60 + quest reward 100")
	_assert_eq(str(banner.text), "委托完成 · 危机：村庄防御战", "V4-09 quest completed banner text")

	# node 3: treasure -> meta relic
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), 3, "V4-09 stepped to treasure node 3")
	_assert_eq(int(st.gold), 500, "V4-09 treasure chest +80 gold")
	_assert_true(st.carried_item_ids.has(&"abyss_amulet"), "V4-09 abyss_amulet stored in Meta carried_item_ids")
	_assert_eq(session.inventory_ids.size(), 0, "V4-09 relic does not enter Cycle Local consumables")
	await process_frame
	_assert_eq(_layout_overflow(dungeon), [] as Array[String], "V4-09 dungeon layout fits after treasure pickup")

	# node 4: pre-boss shrine (30% + 10% relic = 40%)
	var hp_before_shrine := _party_hp_pct(session)
	var hp_snap_before: Array[int] = []
	for hero in session.roster:
		hp_snap_before.append(int(hero.get("hp", 0)))
	var shrine_ratio: float = CampResolver.PRE_BOSS_HEAL_RATIO + float(ItemCatalog.shrine_bonuses(st).get("shrine_heal_bonus", 0.0))
	_assert_true(is_equal_approx(shrine_ratio, 0.40), "V4-09 shrine ratio is 30% + 10% relic = 40%")
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), 4, "V4-09 stepped to shrine node 4")
	var expected_shrine_total := 0
	for i in range(session.roster.size()):
		var max_hp_i := int(session.roster[i]["max_hp"])
		expected_shrine_total += mini(max_hp_i, hp_snap_before[i] + maxi(1, int(round(max_hp_i * shrine_ratio))))
	var actual_shrine_total := 0
	for hero in session.roster:
		actual_shrine_total += int(hero.get("hp", 0))
	_assert_eq(actual_shrine_total, expected_shrine_total, "V4-09 shrine heals 40% max HP per hero (clamped)")
	if hp_before_shrine < 99.0:
		_assert_true(_party_hp_pct(session) > hp_before_shrine, "V4-09 shrine increases party HP when not full")
	_assert_eq(str(banner.text), "战前恢复点 · 全队回复 40% 最大 HP", "V4-09 shrine banner text")
	var claim_again := session.claim_shrine_recovery(st)
	_assert_true(not bool(claim_again["ok"]), "V4-09 shrine is one-time per cycle")
	_assert_eq(StringName(str(claim_again["reason"])), &"already_claimed", "V4-09 second shrine claim rejected")

	# node 5: final boss
	dungeon.call("_on_advance")
	await process_frame
	await process_frame
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"battle", "V4-09 node 5 enters boss battle")
	_assert_eq(str(session.pending_boss_id), "boss_abyss_warden", "V4-09 boss node arms boss_abyss_warden")
	_assert_eq(str(banner.text), "决战将至 · 终末守望者", "V4-09 boss pre-battle banner")
	var boss_states: Dictionary = battle.get("unit_states")
	_assert_eq(int(boss_states["boss_abyss_warden"]["max_hp"]), 100, "V4-09 duo boss 100 max HP")
	_assert_eq(int(boss_states["boss_add_1"]["max_hp"]), 14, "V4-09 boss add 14 max HP")
	_assert_eq(int(boss_states.size()), 5, "V4-09 boss fields 5 units (2 heroes + boss + 2 adds)")
	_assert_eq(_unit_texture_path(battle, &"boss_abyss_warden").get_file(), "boss_warden.png",
		"V4-09 boss uses formal boss_warden sheet")
	_assert_eq(_unit_texture_path(battle, &"boss_add_1").get_file(), "boss_warden.png",
		"V4-09 boss adds reuse the formal boss_warden sheet")
	_assert_eq(_layout_overflow(battle), [] as Array[String], "V4-09 boss battle layout fits 1280x720")
	(battle.get("_rng") as RandomNumberGenerator).seed = _battle_seed_base + 5
	var bb := await _auto_play_battle(battle)
	await process_frame
	_assert_true(bool(bb["result"].get("victory", false)), "V4-09 boss battle is won")
	_assert_eq(str(bb["result"].get("boss_id", "")), "boss_abyss_warden", "V4-09 boss result carries boss_id")
	_assert_eq(int(st.gold), 560, "V4-09 boss victory loot +60 gold")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"dungeon", "V4-09 boss battle returns to dungeon")

	# node 6: exit
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), 6, "V4-09 stepped to exit node 6")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"town", "V4-09 exit node returns to town")
	_assert_true(not bool(session.expedition_active), "V4-09 expedition ends at exit")
	_assert_eq(int(st.current_day), 12, "V4-09 full run consumes 12 days (day 12)")
	_assert_eq(int(st.gold), 560, "V4-09 end-of-run gold 560")
	_assert_true(int(st.reputation) > 0, "V4-09 quest completion grants reputation")
	_assert_eq(int(session.battles_won), 3, "V4-09 three battles won this cycle")
	_assert_eq(int(session.retreats), 0, "V4-09 no retreats this cycle")
	_assert_true(st.hero_bond_levels.has("hero_2") and int(st.hero_bond_levels["hero_2"]) >= 2,
		"V4-09 campfire rest raised Mingyue bond to Lv.2")
	await process_frame

	# ---- cycle summary -> cycle 2 inheritance ----
	main.call("show_screen", &"cycle")
	await process_frame
	await process_frame
	_assert_eq(_layout_overflow(cycle), [] as Array[String], "V4-09 cycle summary layout fits 1280x720")
	var rep_before_cycle := int(st.reputation)
	var expected_tokens := 0
	cycle.call("_on_start_next_cycle")
	await process_frame
	await process_frame
	var st2: CycleStateData = gs.call("get_cycle_state")
	_assert_eq(int(st2.cycle_number), 2, "V4-09 next cycle is cycle 2")
	_assert_eq(int(st2.current_day), 1, "V4-09 new cycle resets day to 1")
	_assert_eq(int(st2.gold), 200, "V4-09 new cycle resets gold to 200")
	_assert_eq(int(st2.reputation), 0, "V4-09 new cycle resets reputation")
	_assert_eq(st2.world_flags.size(), 0, "V4-09 new cycle clears world flags")
	_assert_eq(st2.quest_states.size(), 0, "V4-09 new cycle clears quest states")
	_assert_eq(int(st2.talent_points), 4, "V4-09 cycle points +2 stacked on 2 unspent quest points")
	_assert_true(st2.unlocked_talents.has(&"tal_root_hp") and st2.unlocked_talents.has(&"tal_root_atk"),
		"V4-09 unlocked talents persist across cycles")
	_assert_true(st2.carried_item_ids.has(&"abyss_amulet"), "V4-09 abyss_amulet persists in Meta")
	_assert_eq(st2.hero_bond_levels.get("hero_2", 0), st.hero_bond_levels.get("hero_2", 0),
		"V4-09 Mingyue bond persists in Meta")
	_assert_eq(session.inventory_ids.size(), 0, "V4-09 consumables cleared on new cycle")
	_assert_eq(str(session.route_id), "standard_patrol", "V4-09 route re-selected for new cycle")
	_assert_eq(session.get_supplies(), 6, "V4-09 supplies reset to 6")
	_assert_eq(int(session.light_system.light), 100, "V4-09 light reset to 100")
	var converted_rep := int(floor(float(rep_before_cycle) * 0.5))
	var expected_gain := int(converted_rep / FacilitySystem.LEGACY_REP_PER_TOKEN)
	var expected_progress := converted_rep - expected_gain * FacilitySystem.LEGACY_REP_PER_TOKEN
	_assert_eq(int(st2.legacy_tokens), expected_tokens,
		"V4-09 reputation inheritance: 20 rep * 50%% -> 0 tokens this cycle")
	_assert_eq(int(st2.legacy_tokens), expected_gain,
		"V4-09 legacy token conversion matches 50%% floor(rep/20)")
	# V4-10 (O-05): converted reputation below one token is carried as progress
	# instead of being discarded.
	_assert_eq(int(st2.legacy_progress), expected_progress,
		"V4-10 (O-05) leftover converted reputation carries into Meta legacy_progress")
	_assert_eq(int(st2.legacy_progress), converted_rep,
		"V4-10 (O-05) 20 rep * 50%% = 10 progress kept even when 0 tokens are minted")
	# V4-09 fix: Cycle Local party state (HP/CP/stress) must reset at cycle rollover.
	_assert_eq(int(session.roster[0]["hp"]), int(session.roster[0]["max_hp"]),
		"V4-09 cycle 2 Kai starts at full HP")
	_assert_eq(int(session.roster[1]["hp"]), int(session.roster[1]["max_hp"]),
		"V4-09 cycle 2 Mingyue starts at full HP")
	_assert_eq(int(session.roster[0]["cp"]), GameSession.STARTING_CP, "V4-09 cycle 2 Kai CP resets to 20")
	_assert_eq(int(session.roster[1]["cp"]), GameSession.STARTING_CP, "V4-09 cycle 2 Mingyue CP resets to 20")
	_assert_eq(int(session.roster[0]["stress"]), 0, "V4-09 cycle 2 Kai stress resets to 0")
	_assert_eq(int(session.roster[1]["stress"]), 0, "V4-09 cycle 2 Mingyue stress resets to 0")
	_assert_eq(int(session.roster[0]["max_hp"]), 52, "V4-09 cycle 2 Kai keeps talent max HP 52")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"town", "V4-09 new cycle returns to town")
	_assert_eq(_layout_overflow(town), [] as Array[String], "V4-09 cycle 2 town layout fits 1280x720")

	# ---- audio event routing over the whole run (headless logic counters) ----
	if am != null:
		_assert_true(int(am.call("triggered_count", &"victory")) >= 3,
			"V4-09 victory SFX triggered for all 3 battles")
		_assert_true(int(am.call("triggered_count", &"s_craft")) >= 1,
			"V4-09 s_craft SFX triggered (boss forced interrupt)")
		_assert_true(int(am.call("triggered_count", &"ui_click")) >= 10,
			"V4-09 ui_click SFX routed through screen switches")
		_assert_eq(str(am.call("current_bgm")), "bgm_town", "V4-09 ends on town BGM")
		_assert_true(bool(am.call("is_headless")), "V4-09 AudioManager stays in headless-safe mode")

	print("=== V4-09 Full Cycle Headless Gate Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)
