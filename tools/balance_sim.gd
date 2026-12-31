extends SceneTree

## V4-03 balance simulator (dev tool, NOT part of the headless gate).
## Drives the real combat math (GridBoard / ATQueue / CombatResolver / EncounterTable /
## BossPhaseController / TideResonanceSystem / CampResolver / LightSystem / JobTalentSystem)
## with a deterministic greedy player policy and seeded RNG.
##
## Modes:
##   mode=matrix (default): single full-HP battles per setup x encounter.
##   mode=run: full dungeon route with carried HP/CP/stress/supplies:
##             corridor(goblin_patrol) -> camp rest -> outpost(shield_outpost) -> treasure
##             -> V4-08 pre-boss restoration shrine (pre_boss_heal=0.30, 0 supply/day) -> boss.
##
## Usage (from the project root):
##   godot --headless --path . --script res://tools/balance_sim.gd -- runs=40
##   godot --headless --path . --script res://tools/balance_sim.gd -- mode=run runs=60
##   godot --headless --path . --script res://tools/balance_sim.gd -- mode=run runs=60 talents=tal_root_hp,tal_root_atk
##
## Optional overrides (key=value): only=<setup substring>, only_enc=<encounter id>, trace=1,
## talents=<csv>, hp_start=0.65 (entry HP ratio), stress_start=<n>, cp_start=<n>, sup=<n>,
## boss_hp=/boss_atk=/add_hp=/add_atk=, adds=<n>, p2=/p3=/counter=, solo_ehp=/solo_eatk=/
## solo_bhp=/solo_batk=/solo_adds=. The simulator is a conservative balance probe: the
## greedy policy never plans around AT math and dies to focus fire, so real players
## usually clear at or above these win rates.

const SKILL_DIR := "res://data/skills"

const BASIC_ATTACK := {
	"cp_cost": 0, "cp_gain_on_hit": 15, "damage_ratio": 1.0, "stress_delta": 0, "overload_stress": 0,
	"shape": &"single", "radius": 1, "push_distance": 0, "delay_at": 0.0, "stun": false, "friendly_fire": false,
}

var catalog: Dictionary = {}
var runs: int = 40
var ov: Dictionary = {}
var mode: String = "matrix"


func _initialize() -> void:
	call_deferred("_run")


func _load_catalog() -> void:
	catalog.clear()
	var dir := DirAccess.open(SKILL_DIR)
	if dir == null:
		return
	for fn in dir.get_files():
		if not fn.ends_with(".tres"):
			continue
		var res: SkillData = load(SKILL_DIR + "/" + fn) as SkillData
		if res != null:
			catalog[res.id] = res.to_spec()


func _make_party(setup: Dictionary, talents_csv: String = "") -> Array[Dictionary]:
	var st := CycleStateData.new()
	var job := StringName(str(setup.get("job", "warrior")))
	st.protagonist_job_id = job
	for tid in talents_csv.split(",", false):
		st.unlocked_talents.append(StringName(tid))
	var jdef: Dictionary = JobTalentSystem.get_job_def(job)
	var jstats: Dictionary = JobTalentSystem.get_effective_stats(st, job)
	var hero1: Dictionary = {
		"id": &"hero_1", "name": "凯", "hp": int(jstats["max_hp"]), "max_hp": int(jstats["max_hp"]),
		"cp": 20, "stress": 0, "atk": int(jstats["atk"]), "speed": float(jstats["speed"]),
		"is_player": true, "skill_ids": jdef["skill_ids"], "s_craft_id": StringName(str(jdef["s_craft_id"])),
		"job_id": job, "role": jdef["role"],
	}
	var party: Array[Dictionary] = [hero1]
	if bool(setup.get("with_mingyue", false)):
		var cd: CompanionData = load("res://data/skills/companions/hero_2.tres") as CompanionData
		party.append(cd.to_roster_entry())
	return party


func _fight(party: Array, encounter: String, supplies: int, bond: int, seed_val: int, crit_bonus: float, trace: bool) -> Dictionary:
	var f := SimFight.new()
	f.catalog = catalog
	f.party_in = party
	f.encounter = encounter
	f.start_supplies = supplies
	f.bond = bond
	f.seed_val = seed_val
	f.ov = ov
	f.crit_bonus = crit_bonus
	f.trace = trace
	return f.run()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("runs="):
			runs = int(a.substr(5))
		elif a.contains("="):
			var kv := a.split("=", true, 1)
			if kv[0] == "mode":
				mode = kv[1]
			else:
				ov[kv[0]] = kv[1]
	_load_catalog()
	var trace := bool(int(ov.get("trace", "0")))
	var _traced_any: Dictionary = {}
	var talents_csv := str(ov.get("talents", ""))
	var only_label := str(ov.get("only", ""))
	var only_enc := str(ov.get("only_enc", ""))

	var setups: Array[Dictionary] = []
	for job in ["warrior", "mage", "archer"]:
		setups.append({"label": "solo:" + job, "job": job, "with_mingyue": false})
	for job in ["warrior", "mage", "archer"]:
		setups.append({"label": "duo:" + job + "+mingyue", "job": job, "with_mingyue": true})
	var encounters: Array[String] = ["goblin_patrol", "shield_outpost", "crag_skirmishers", "abyss_cult", "boss_abyss_warden"]

	if mode == "run":
		print("=== FULL RUN MODE (corridor -> camp -> outpost -> boss) talents=[%s] runs=%d ===" % [talents_csv, runs])
		print("%-22s %7s %7s %7s %7s %6s %6s %6s %6s" % ["setup", "runWin%", "reach2%", "reachB%", "bossWin%", "bHp%", "hp%", "sup", "apol"])
		for setup in setups:
			if only_label != "" and not str(setup["label"]).contains(only_label):
				continue
			var total := 0
			var win := 0
			var reach_outpost := 0
			var reach_boss := 0
			var sum_hp := 0.0
			var sum_sup := 0.0
			var sum_apol := 0.0
			var sum_boss_hp := 0.0
			for i in range(runs):
				var seedv := 2000 + i * 29 + (i * i) % 17
				var r := _run_dungeon(setup, seedv, talents_csv, trace and i == 0 and not _traced_any.has(str(setup["label"])))
				if trace and i == 0:
					_traced_any[str(setup["label"])] = true
				total += 1
				if bool(r["victory"]):
					win += 1
				sum_hp += float(r["hp_pct"])
				sum_sup += float(r["supplies_left"])
				sum_apol += float(r["apologies"])
				sum_boss_hp += float(r.get("boss_entry_hp", 0.0))
				if bool(r["reached_outpost"]):
					reach_outpost += 1
				if bool(r["reached_boss"]):
					reach_boss += 1
			print("%-22s %6.0f%% %6.0f%% %6.0f%% %6.0f%% %5.0f%% %5.0f%% %6.1f %6.2f" % [
				str(setup["label"]), 100.0 * float(win) / total,
				100.0 * float(reach_outpost) / total,
				100.0 * float(reach_boss) / total,
				(100.0 * float(win) / float(reach_boss)) if reach_boss > 0 else 0.0,
				100.0 * sum_boss_hp / total,
				100.0 * sum_hp / total, sum_sup / total, sum_apol / total,
			])
		quit(0)
		return

	if trace:
		runs = 1
	print("%-22s %-18s %6s %6s %6s %6s %6s %6s %6s" % ["setup", "encounter", "win%", "rounds", "actions", "hp%", "sup", "apol", "avgHp"])
	for setup in setups:
		if only_label != "" and not str(setup["label"]).contains(only_label):
			continue
		for enc in encounters:
			if only_enc != "" and enc != only_enc:
				continue
			var total := 0
			var wins := 0
			var sum_rounds := 0.0
			var sum_actions := 0.0
			var sum_hp := 0.0
			var sum_sup := 0.0
			var sum_apol := 0.0
			var sum_surv_hp := 0.0
			for i in range(runs):
				var seedv := 1000 + i * 17 + (i * i) % 13
				var party := _make_party(setup, talents_csv)
				for p in party:
					p["hp"] = maxi(1, roundi(float(p["hp"]) * float(ov.get("hp_start", "1.0"))))
					p["stress"] = int(ov.get("stress_start", "0"))
					if ov.has("cp_start"):
						p["cp"] = int(ov["cp_start"])
				var res := _fight(party, enc, int(ov.get("sup", "6")), 1, seedv, 0.05, trace)
				total += 1
				if bool(res["victory"]):
					wins += 1
					sum_surv_hp += float(res["hp_pct"])
				sum_rounds += float(res["rounds"])
				sum_actions += float(res["actions"])
				sum_hp += float(res["hp_pct"])
				sum_sup += float(res["supplies_left"])
				sum_apol += float(res["apology_triggers"])
			print("%-22s %-18s %5.0f%% %6.1f %7.1f %5.0f%% %6.1f %6.2f %5.0f%%" % [
				str(setup["label"]), enc, 100.0 * float(wins) / maxi(1, total),
				sum_rounds / total, sum_actions / total,
				100.0 * sum_hp / total, sum_sup / total, sum_apol / total,
				(100.0 * sum_surv_hp / float(wins)) if wins > 0 else 0.0,
			])
	quit(0)


func _advance_step(light: int, supplies: int) -> Dictionary:
	var next_light := light - LightSystem.BASE_DECAY_PER_STEP
	if supplies > 0:
		supplies -= 1
		next_light += LightSystem.TORCH_RESTORE
	return {"light": clampi(next_light, 0, LightSystem.MAX_LIGHT), "supplies": supplies}


func _run_dungeon(setup: Dictionary, seed_val: int, talents_csv: String, trace: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var party: Array[Dictionary] = _make_party(setup, talents_csv)
	var supplies := int(ov.get("sup", "6"))
	var light := 100
	var apologies := 0
	var out := {"victory": false, "stage": "corridor", "hp_pct": 0.0, "supplies_left": supplies, "apologies": 0, "reached_outpost": false, "reached_boss": false, "boss_entry_hp": 0.0}

	# Node 0: corridor battle
	var crit_bonus := float(LightSystem.new(light, supplies).get_modifiers()["player_crit_bonus"])
	var f1 := _fight(party, "goblin_patrol", supplies, 1, seed_val + 11, crit_bonus, trace)
	party = f1["party_out"]
	if trace:
		print("[run] corridor victory=%s rounds=%d sup=%d hp=%s" % [str(f1["victory"]), int(f1["rounds"]), int(f1["supplies_left"]), str(_party_hp_pct(party))])
	supplies = int(f1["supplies_left"])
	apologies += int(f1["apology_triggers"])
	if not bool(f1["victory"]):
		out["supplies_left"] = supplies
		out["apologies"] = apologies
		out["hp_pct"] = _party_hp_pct(party)
		return out

	# Step to camp node
	var st1 := _advance_step(light, supplies)
	light = int(st1["light"])
	supplies = int(st1["supplies"])
	if supplies >= 1:
		var bonuses: Dictionary = TideResonanceSystem.camp_bonuses_for(party, supplies, {})
		var camp := CampResolver.new()
		var cres: Dictionary = camp.resolve_rest(party, supplies, rng, bonuses)
		if bool(cres.get("ok", false)):
			supplies = int(cres["supplies_left"])
	if trace:
		print("[run] camp -> hp=%s sup=%d" % [str(_party_hp_pct(party)), supplies])

	# Step to outpost battle
	var st2 := _advance_step(light, supplies)
	light = int(st2["light"])
	supplies = int(st2["supplies"])
	out["reached_outpost"] = true
	crit_bonus = float(LightSystem.new(light, supplies).get_modifiers()["player_crit_bonus"])
	var f2 := _fight(party, "shield_outpost", supplies, 1, seed_val + 23, crit_bonus, trace)
	party = f2["party_out"]
	if trace:
		print("[run] outpost victory=%s rounds=%d sup=%d hp=%s" % [str(f2["victory"]), int(f2["rounds"]), int(f2["supplies_left"]), str(_party_hp_pct(party))])
	supplies = int(f2["supplies_left"])
	apologies += int(f2["apology_triggers"])
	if not bool(f2["victory"]):
		out["supplies_left"] = supplies
		out["apologies"] = apologies
		out["hp_pct"] = _party_hp_pct(party)
		out["stage"] = "outpost"
		return out

	# Step to treasure, then step to boss
	var st3 := _advance_step(light, supplies)
	light = int(st3["light"])
	supplies = int(st3["supplies"])
	var st4 := _advance_step(light, supplies)
	light = int(st4["light"])
	supplies = int(st4["supplies"])
	# V4-08: pre-boss restoration shrine (zero supply / zero day, once per cycle).
	var pre_boss_heal := clampf(float(ov.get("pre_boss_heal", "0.30")), 0.0, 1.0)
	if pre_boss_heal > 0.0:
		for hero in party:
			var max_hp := maxi(1, int(hero.get("max_hp", 1)))
			hero["hp"] = mini(max_hp, int(hero.get("hp", 0)) + maxi(1, int(round(max_hp * pre_boss_heal))))
			hero["stress"] = clampi(int(hero.get("stress", 0)) - 20, 0, 100)
	out["reached_boss"] = true
	out["stage"] = "boss"
	out["boss_entry_hp"] = _party_hp_pct(party)
	crit_bonus = float(LightSystem.new(light, supplies).get_modifiers()["player_crit_bonus"])
	var fb := _fight(party, "boss_abyss_warden", supplies, 1, seed_val + 37, crit_bonus, trace)
	party = fb["party_out"]
	if trace:
		print("[run] boss victory=%s rounds=%d sup=%d hp=%s" % [str(fb["victory"]), int(fb["rounds"]), int(fb["supplies_left"]), str(_party_hp_pct(party))])
	supplies = int(fb["supplies_left"])
	apologies += int(fb["apology_triggers"])
	out["victory"] = bool(fb["victory"])
	out["supplies_left"] = supplies
	out["apologies"] = apologies
	out["hp_pct"] = _party_hp_pct(party) if bool(fb["victory"]) else 0.0
	return out


func _party_hp_pct(party: Array) -> float:
	var hp := 0.0
	var mx := 0.0
	for p in party:
		hp += float(maxi(0, int(p["hp"])))
		mx += float(maxi(1, int(p["max_hp"])))
	return hp / maxf(1.0, mx)


class SimFight:
	extends RefCounted
	var catalog: Dictionary
	var party_in: Array
	var encounter: String
	var start_supplies: int = 6
	var bond: int = 1
	var seed_val: int = 1
	var ov: Dictionary = {}
	var crit_bonus: float = 0.05
	var trace: bool = false

	var board: GridBoard
	var at_queue: ATQueue
	var resolver: CombatResolver
	var unit_states: Dictionary = {}
	var boss_phase: BossPhaseController = null
	var boss_id: StringName = &""
	var supply: int = 6
	var rng: RandomNumberGenerator
	var env_player: Dictionary = {}
	var round_acted: Dictionary = {}
	var counts_in_round: bool = true
	var boss_counter_turn: bool = false
	## V4-10: false when an enemy began a chant (ATQueue.begin_cast) instead of completing an action.
	var turn_consumed: bool = true
	var actions: int = 0
	var apology_triggers: int = 0
	var weak_hits: int = 0
	var max_actions: int = 400

	func run() -> Dictionary:
		rng = RandomNumberGenerator.new()
		rng.seed = seed_val
		board = GridBoard.new(7, 3)
		at_queue = ATQueue.new()
		resolver = CombatResolver.new()
		supply = start_supplies
		env_player = {"tier": &"bright", "player_crit_bonus": crit_bonus, "enemy_stress_mult": 1.0}
		_setup_units()

		var result := {"victory": false, "timeout": false, "rounds": 0, "actions": 0, "hp_pct": 0.0,
			"supplies_left": supply, "apology_triggers": 0, "weak_hits": 0, "party_out": party_in}
		while actions < max_actions:
			var next: Dictionary = at_queue.advance_to_next_actor()
			if next.is_empty():
				result["timeout"] = true
				break
			var active_actor := StringName(str(next["unit_id"]))
			var turn_type := str(next.get("type", "normal"))
			counts_in_round = turn_type != "s_craft"
			boss_counter_turn = turn_type == "s_craft" and active_actor == boss_id
			if not unit_states.has(active_actor) or int(unit_states[active_actor].get("hp", 0)) <= 0:
				at_queue.set_alive(active_actor, false)
				continue
			actions += 1
			if trace:
				print("-- act#%d round=%d actor=%s hp=%d cp=%d sup=%d boss_phase=%s" % [
					actions, at_queue._round_index, str(active_actor), int(unit_states[active_actor].hp),
					int(unit_states[active_actor].cp), supply, str(boss_phase.phase if boss_phase != null else -1)])
			turn_consumed = true
			if bool(unit_states[active_actor].get("is_player", false)):
				_player_turn(active_actor)
			elif turn_type == "cast_resolve":
				_enemy_cast_resolve(active_actor, StringName(str(next.get("skill_id", ""))), next.get("target_cell", Vector2i(-1, -1)))
			else:
				_enemy_turn(active_actor)
			var players := _count_side(true)
			var enemies := _count_side(false)
			if players == 0:
				break
			if enemies == 0:
				result["victory"] = true
				break
			if turn_consumed:
				_finish_round_tracking(active_actor)

		var hp_sum := 0.0
		var max_sum := 0.0
		for p in party_in:
			var u: Dictionary = unit_states.get(StringName(str(p["id"])), p)
			p["hp"] = int(u.get("hp", 0))
			p["cp"] = int(u.get("cp", 0))
			p["stress"] = int(u.get("stress", 0))
			hp_sum += float(maxi(0, int(p["hp"])))
			max_sum += float(int(p["max_hp"]))
		result["rounds"] = int(at_queue._round_index)
		result["actions"] = actions
		result["hp_pct"] = hp_sum / maxf(1.0, max_sum)
		result["supplies_left"] = supply
		result["apology_triggers"] = apology_triggers
		result["weak_hits"] = weak_hits
		result["party_out"] = party_in
		return result

	func _tier() -> Dictionary:
		var psize := maxi(1, party_in.size())
		var tier: Dictionary = EncounterTable.scaling_for(psize).duplicate(true)
		if ov.has("adds"):
			tier["boss_add_count"] = int(ov["adds"])
		if psize <= 1:
			if ov.has("solo_ehp"):
				tier["enemy_hp_mult"] = float(ov["solo_ehp"])
			if ov.has("solo_eatk"):
				tier["enemy_atk_mult"] = float(ov["solo_eatk"])
			if ov.has("solo_bhp"):
				tier["boss_hp_mult"] = float(ov["solo_bhp"])
			if ov.has("solo_batk"):
				tier["boss_atk_mult"] = float(ov["solo_batk"])
			if ov.has("solo_adds"):
				tier["boss_add_count"] = int(ov["solo_adds"])
		return tier

	func _setup_units() -> void:
		# V4-03P: mirror BattleScene's role-aware formation (Kai front (1,1), Mingyue back (0,1)).
		var preferred: Dictionary = PartyFormation.assign_cells(party_in)
		var used: Dictionary = {}
		for i in range(party_in.size()):
			var u: Dictionary = party_in[i]
			u.erase("dmg_carry")
			var uid := StringName(str(u["id"]))
			unit_states[uid] = u
			# V4-03P: heroes downed in a previous battle stay off the board (mirror BattleScene).
			if int(u.get("hp", 0)) <= 0:
				continue
			var pcell: Vector2i = preferred.get(uid, Vector2i(-1, -1))
			if pcell.x < 0 or used.has(pcell) or not board.place_unit(uid, pcell):
				for c in PartyFormation.BACK_ROW_ORDER:
					if not used.has(c) and board.place_unit(uid, c):
						pcell = c
						break
			used[pcell] = true
			at_queue.register_unit(uid, true, float(u["speed"]))
		var tier := _tier()
		if encounter == "boss_abyss_warden":
			for t in EncounterTable.default_terrain():
				board.set_terrain(t["cell"], int(t["type"]))
			boss_id = &"boss_abyss_warden"
			boss_phase = BossPhaseController.new(boss_id)
			var bdef: Dictionary = BossPhaseController.get_boss_definition(boss_id)
			var adds_all: Array = BossPhaseController.get_boss_adds(boss_id)
			var bhp_base := float(ov.get("boss_hp", str(int(bdef["hp"]))))
			var batk_base := float(ov.get("boss_atk", str(int(bdef["atk"]))))
			var add_hp_base := float(ov.get("add_hp", str(int(adds_all[0]["hp"]))))
			var add_atk_base := float(ov.get("add_atk", str(int(adds_all[0]["atk"]))))
			var bhp_m := float(tier.get("boss_hp_mult", 1.0))
			var batk_m := float(tier.get("boss_atk_mult", 1.0))
			var buid := StringName(str(bdef["id"]))
			var bhp := maxi(1, roundi(bhp_base * bhp_m))
			unit_states[buid] = {
				"id": buid, "name": str(bdef["name"]), "hp": bhp, "max_hp": bhp, "cp": 0, "stress": 0,
				"atk": maxi(1, roundi(batk_base * batk_m)), "speed": float(bdef["speed"]), "is_player": false,
			}
			board.place_unit(buid, bdef["cell"])
			at_queue.register_unit(buid, false, float(bdef["speed"]))
			var max_adds := mini(int(tier.get("boss_add_count", adds_all.size())), adds_all.size())
			for i in range(max_adds):
				var add: Dictionary = adds_all[i]
				var auid := StringName(str(add["id"]))
				var acell: Vector2i = add["cell"]
				var aunit: Dictionary = add.duplicate(true)
				aunit.erase("cell")
				var ahp := maxi(1, roundi(add_hp_base * bhp_m))
				aunit["hp"] = ahp
				aunit["max_hp"] = ahp
				aunit["atk"] = maxi(1, roundi(add_atk_base * batk_m))
				unit_states[auid] = aunit
				board.place_unit(auid, acell)
				at_queue.register_unit(auid, false, float(aunit["speed"]))
		else:
			var enc: Dictionary = EncounterTable.get_encounter(StringName(encounter))
			for t in enc.get("terrain", []):
				board.set_terrain(t["cell"], int(t["type"]))
			var hp_m := float(tier.get("enemy_hp_mult", 1.0))
			var atk_m := float(tier.get("enemy_atk_mult", 1.0))
			for ud in enc.get("units", []):
				var uid := StringName(str(ud["id"]))
				var cell: Vector2i = ud["cell"]
				var state: Dictionary = ud.duplicate(true)
				state.erase("cell")
				var shp := maxi(1, roundi(float(int(state["hp"])) * hp_m))
				state["hp"] = shp
				state["max_hp"] = shp
				state["atk"] = maxi(1, roundi(float(int(state["atk"])) * atk_m))
				unit_states[uid] = state
				board.place_unit(uid, cell)
				at_queue.register_unit(uid, false, float(state["speed"]))

	func _count_side(is_player: bool) -> int:
		var count := 0
		for uid in unit_states:
			var u: Dictionary = unit_states[uid]
			if bool(u.get("is_player", false)) == is_player and int(u.get("hp", 0)) > 0:
				count += 1
		return count

	func _apply_events(events: Array) -> void:
		for ev in events:
			if str(ev.get("type", "")) == "downed":
				var uid := StringName(str(ev["unit_id"]))
				board.remove_unit(uid)
				at_queue.set_alive(uid, false)
			if str(ev.get("type", "")) == "cast_interrupted":
				# V4-10: mirror BattleScene — enemy caster interrupted -> next action is a weak jab.
				var tid := StringName(str(ev.get("target_id", "")))
				if unit_states.has(tid) and not bool(unit_states[tid].get("is_player", false)):
					EnemyIntentSystem.on_cast_interrupted(unit_states[tid])
			if bool(ev.get("weak_amplified", false)):
				weak_hits += 1

	func _finish_round_tracking(actor_id: StringName) -> void:
		if not counts_in_round:
			return
		round_acted[actor_id] = true
		var alive := 0
		var all_acted := true
		for uid in unit_states:
			if int(unit_states[uid].get("hp", 0)) <= 0:
				continue
			alive += 1
			if not round_acted.has(uid):
				all_acted = false
		if alive > 0 and all_acted:
			round_acted.clear()
			at_queue.start_round_reset()
			for uid in unit_states:
				var u: Dictionary = unit_states[uid]
				if int(u.get("tide_weak_rounds", 0)) > 0:
					TideResonanceSystem.tick_weak_round(u)
			if boss_phase != null:
				boss_phase.on_round_reset()

	func _update_boss_phase() -> void:
		if boss_phase == null or not unit_states.has(boss_id):
			return
		var boss_unit: Dictionary = unit_states[boss_id]
		if int(boss_unit.get("hp", 0)) <= 0:
			return
		var res: Dictionary = boss_phase.evaluate_phase(int(boss_unit.get("hp", 0)), int(boss_unit.get("max_hp", 1)))
		if bool(res.get("force_interrupt", false)):
			at_queue.request_s_craft_interrupt(boss_id, true)

	func _try_boss_counter() -> void:
		if boss_phase == null or boss_id == &"" or not unit_states.has(boss_id):
			return
		if int(unit_states[boss_id].get("hp", 0)) <= 0:
			return
		if not boss_phase.can_counter_interrupt():
			return
		if bool(at_queue.get_entry_snapshot(boss_id).get("s_craft_queued", false)):
			boss_phase.consume_counter_interrupt()
			return
		if not at_queue.request_s_craft_interrupt(boss_id, true):
			return
		boss_phase.consume_counter_interrupt()

	func _boss_action_spec() -> Dictionary:
		if not (ov.has("p2") or ov.has("p3") or ov.has("counter")):
			return boss_phase.boss_action_spec(BASIC_ATTACK, boss_counter_turn)
		var pn := boss_phase.phase
		var m := 1.0
		if pn == 2:
			m = float(ov.get("p2", str(BossPhaseController.ATK_MULTIPLIER_P2)))
		elif pn >= 3:
			m = float(ov.get("p3", str(BossPhaseController.ATK_MULTIPLIER_P3)))
		if boss_counter_turn:
			m *= float(ov.get("counter", str(BossPhaseController.COUNTER_DAMAGE_RATIO)))
		var spec := BASIC_ATTACK.duplicate(true)
		spec["damage_ratio"] = m
		if boss_counter_turn:
			spec["delay_at"] = 12.0 if pn < 3 else 18.0
			if pn >= 3:
				spec["shape"] = &"cross"
				spec["radius"] = 1
		return spec

	func _enemy_turn(actor_id: StringName) -> void:
		# V4-03P: same nearest-living-tank rule as BattleScene._enemy_turn.
		turn_consumed = true
		var target_cell: Vector2i = PartyFormation.pick_enemy_target(
			board.get_unit_cell(actor_id), board._occupants, unit_states
		)
		if target_cell.x < 0:
			return
		var spec: Dictionary = BASIC_ATTACK
		var was_counter := false
		if actor_id == boss_id and boss_phase != null:
			spec = _boss_action_spec()
			was_counter = boss_counter_turn
			boss_counter_turn = false
		else:
			# V4-10 (O-07/O-08): per-archetype enemy AI, same pure module as BattleScene.
			var intent: Dictionary = EnemyIntentSystem.choose_intent(unit_states[actor_id])
			if str(intent.get("kind", "attack")) == "cast":
				at_queue.begin_cast(actor_id, StringName(str(intent["id"])), target_cell,
					float(intent.get("cast_start_at", EnemyIntentSystem.CASTER_CAST_START_AT)))
				turn_consumed = false
				return
			spec = intent.get("spec", BASIC_ATTACK)
		if trace:
			print("   E %s atk=%d target=%s counter=%s" % [str(actor_id), int(unit_states[actor_id].atk), str(target_cell), str(was_counter)])
		var outcome: Dictionary = resolver.resolve_action(actor_id, spec, target_cell, board, at_queue, unit_states, rng, {})
		if bool(outcome.get("ok", false)):
			if trace:
				for ev in outcome["events"]:
					if str(ev.get("type", "")) in ["damage", "downed", "stress_break", "cast_interrupted"]:
						print("      ", str(ev))
			_apply_events(outcome["events"])
			if boss_phase != null:
				_update_boss_phase()
			if actor_id != boss_id:
				EnemyIntentSystem.record_action(unit_states[actor_id])
		at_queue.consume_turn(actor_id)

	## V4-10 (O-07/O-08): enemy caster resolves its telegraphed spell on `cast_resolve`.
	func _enemy_cast_resolve(actor_id: StringName, spell_id: StringName, target_cell: Vector2i) -> void:
		turn_consumed = true
		var spell: Dictionary = EnemyIntentSystem.get_spell(spell_id)
		if spell.is_empty() or not board.is_in_bounds(target_cell):
			_enemy_turn(actor_id)
			return
		if trace:
			print("   E %s cast_resolve %s -> %s" % [str(actor_id), str(spell_id), str(target_cell)])
		var outcome: Dictionary = resolver.resolve_action(actor_id, spell, target_cell, board, at_queue, unit_states, rng, {})
		if bool(outcome.get("ok", false)):
			if trace:
				for ev in outcome["events"]:
					if str(ev.get("type", "")) in ["damage", "downed", "stress_break", "cast_interrupted"]:
						print("      ", str(ev))
			_apply_events(outcome["events"])
			if boss_phase != null:
				_update_boss_phase()
			EnemyIntentSystem.record_action(unit_states[actor_id])
		at_queue.consume_turn(actor_id)

	func _player_turn(actor_id: StringName) -> void:
		var choice := _choose_action(actor_id, true)
		var actor: Dictionary = unit_states[actor_id]
		if str(choice.get("kind", "guard")) == "guard":
			actor["cp"] = mini(100, int(actor.get("cp", 0)) + 20)
			at_queue.consume_turn(actor_id)
			return
		var spec: Dictionary = choice["spec"]
		var target: Vector2i = choice["cell"]
		var prep: Dictionary = TideResonanceSystem.prepare_skill(spec, supply)
		if not bool(prep.get("allowed", true)):
			actor["cp"] = mini(100, int(actor.get("cp", 0)) + 20)
			at_queue.consume_turn(actor_id)
			return
		var supply_charged := int(prep.get("supplies_cost", 0))
		var overdraft := bool(prep.get("overdraft", false))
		if bool(prep.get("downgraded", false)):
			spec = prep["spec"]
		var used_scraft := false
		if bool(spec.get("allow_interrupt_queue", false)):
			if int(actor.get("cp", 0)) < 100 or not at_queue.request_s_craft_interrupt(actor_id):
				choice = _choose_action(actor_id, false)
				if str(choice.get("kind", "guard")) == "guard":
					actor["cp"] = mini(100, int(actor.get("cp", 0)) + 20)
					at_queue.consume_turn(actor_id)
					return
				spec = choice["spec"]
				target = choice["cell"]
				prep = TideResonanceSystem.prepare_skill(spec, supply)
				supply_charged = int(prep.get("supplies_cost", 0))
				overdraft = bool(prep.get("overdraft", false))
				if bool(prep.get("downgraded", false)):
					spec = prep["spec"]
			else:
				used_scraft = true
		if trace:
			print("   P %s skill=%s cell=%s" % [str(actor_id), str(spec.get("id", spec.get("name", "basic"))), str(target)])
		var outcome: Dictionary = resolver.resolve_action(actor_id, spec, target, board, at_queue, unit_states, rng, env_player)
		if not bool(outcome.get("ok", false)):
			at_queue.consume_turn(actor_id)
			return
		supply = maxi(0, supply - supply_charged)
		var is_tide := TideResonanceSystem.is_tide_sorceress(actor_id, actor)
		if is_tide:
			actor["tide_last_cp_spent"] = int(spec.get("cp_cost", 0))
			if int(actor.get("hp", 0)) > 0 and TideResonanceSystem.weak_rounds_for(supply, overdraft) > 0:
				TideResonanceSystem.apply_apology(actor, &"overdraft" if overdraft else &"low_supplies", bond, rng)
				apology_triggers += 1
		var ally_relief := int(spec.get("ally_stress_relief", 0))
		if ally_relief > 0:
			for uid in unit_states:
				var ally: Dictionary = unit_states[uid]
				if bool(ally.get("is_player", false)) and int(ally.get("hp", 0)) > 0:
					ally["stress"] = maxi(0, int(ally.get("stress", 0)) - ally_relief)
		var events: Array = outcome["events"]
		events = TideResonanceSystem.amplify_weak_damage(events, unit_states, TideResonanceSystem.TIDE_HERO_ID)
		if trace:
			for ev in events:
				if str(ev.get("type", "")) in ["damage", "downed", "stress_break", "cast_interrupted"]:
					print("      ", str(ev))
		_apply_events(events)
		if boss_phase != null:
			_update_boss_phase()
			if used_scraft and actor_id != boss_id:
				_try_boss_counter()
		at_queue.consume_turn(actor_id)
		if is_tide and int(actor.get("hp", 0)) > 0 and TideResonanceSystem.is_supply_sufficient(supply):
			at_queue.apply_haste_progress(actor_id, TideResonanceSystem.cast_haste_at(bond))

	func _candidate_specs(actor_id: StringName, allow_scraft: bool) -> Array[Dictionary]:
		var actor: Dictionary = unit_states[actor_id]
		var out: Array[Dictionary] = []
		out.append({"kind": "basic", "spec": BASIC_ATTACK})
		for sid in actor.get("skill_ids", []):
			var spec = catalog.get(StringName(str(sid)), null)
			if spec != null and not (spec as Dictionary).is_empty():
				out.append({"kind": "skill", "spec": spec})
		if allow_scraft:
			var scid := StringName(str(actor.get("s_craft_id", "")))
			if scid != &"" and catalog.has(scid) and int(actor.get("cp", 0)) >= 100:
				out.append({"kind": "scraft", "spec": catalog[scid]})
		return out

	func _choose_action(actor_id: StringName, allow_scraft: bool) -> Dictionary:
		var actor: Dictionary = unit_states[actor_id]
		var origin := board.get_unit_cell(actor_id)
		var facing := CombatResolver.get_facing(actor)
		var guard_score := 2.4
		var best_score := guard_score
		var best := {"kind": "guard", "spec": {}, "cell": Vector2i(-1, -1)}
		var candidates: Array[Dictionary] = _candidate_specs(actor_id, allow_scraft)
		var cells: Array[Vector2i] = []
		for y in range(board.height):
			for x in range(board.width):
				if board.get_terrain(Vector2i(x, y)) != GridBoard.TerrainType.WALL:
					cells.append(Vector2i(x, y))
		for cand in candidates:
			var raw: Dictionary = cand["spec"]
			var prep: Dictionary = TideResonanceSystem.prepare_skill(raw, supply)
			if not bool(prep.get("allowed", true)):
				continue
			var spec: Dictionary = prep["spec"]
			if int(actor.get("cp", 0)) < int(spec.get("cp_cost", 0)):
				continue
			for cell in cells:
				var sc := _score_action(actor_id, origin, facing, spec, cell)
				if sc > best_score + 0.0001:
					best_score = sc
					best = {"kind": cand["kind"], "spec": spec, "cell": cell}
		return best

	func _score_action(actor_id: StringName, origin: Vector2i, facing: Vector2i, spec: Dictionary, target_cell: Vector2i) -> float:
		var actor: Dictionary = unit_states[actor_id]
		var cells: Array[Dictionary] = board.get_aoe_cells(origin, target_cell, spec.get("shape", &"single"), int(spec.get("radius", 1)), facing)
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
			var weight: float = float(entry["weight"])
			var tid := board.get_unit_at(cell)
			if tid == &"" or not unit_states.has(tid):
				continue
			var t: Dictionary = unit_states[tid]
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
				if delay_at > 0.0 and at_queue.get_delay_count(tid) < ATQueue.MAX_DELAY_PER_TARGET:
					score += delay_at / 100.0 * float(t.get("atk", 8)) * 0.85
				var sdelta := int(spec.get("stress_delta", 0)) + 8
				if sdelta > 0:
					score -= sdelta * 0.08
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
				score -= float(sc) * (2.2 if supply >= 3 else 0.8)
			elif style == "overdraft":
				score -= float(sc) * 2.0
				if supply < sc:
					score -= 8.0
			else:
				score -= float(sc) * (1.6 if supply >= 2 else 0.6)
		return score
