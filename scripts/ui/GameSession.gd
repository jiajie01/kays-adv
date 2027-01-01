class_name GameSession
extends RefCounted

## Runtime-only session data shared across presentation scenes.
## Pure data + pure-logic holders; never mutates .tres templates.

const STARTING_SUPPLIES: int = 6
const STARTING_CP: int = 20
## V3-06 economy balance constants (anti-farming curve).
const CHEST_GOLD: int = 80
const BATTLE_WIN_LOOT_GOLD: int = 60
const RETREAT_LOOT_TAX_RATIO: float = 0.2

var light_system: LightSystem
var camp_resolver: CampResolver = CampResolver.new()
var roster: Array[Dictionary] = []
var quest_templates: Array[QuestData] = []
var dungeon_nodes: Array[Dictionary] = []
## V4-08: quest-driven route template + Cycle Local consumable inventory.
var route_id: StringName = &"standard_patrol"
## V4-33: seed for the current expedition's procedural map variant.
## 0 = exact RouteTemplates baseline (new session, legacy saves, gate tests).
var map_seed: int = 0
static var _map_seed_nonce: int = 0
## V4-13: current town the party is stationed in (city A departure -> city B arrival).
var current_town_id: StringName = RouteTemplates.DEFAULT_TOWN_ID
## V4-21: true once the party chose the cave detour at the crossroad
## (side-branch nodes spliced into dungeon_nodes; persisted in the sidecar).
var side_branch_taken: bool = false
var inventory_ids: Array[StringName] = []
## V4-08: once-per-cycle pre-boss shrine claims (keyed by route:node, cycle guarded).
var claimed_shrines: Dictionary = {}
var shrine_cycle_number: int = 1
## V4-16: Cycle Local town market ledger, keyed by str(offer_id) -> non-negative count.
var market_purchases: Dictionary = {}
var current_node: int = -1
var battles_won: int = 0
var retreats: int = 0
var last_battle_result: Dictionary = {}
## T-20: set by DungeonMap when stepping onto the boss node; consumed by BattleScene.
var pending_boss_id: StringName = &""
## V4-02: normal encounter id selected by dungeon routing (empty = default baseline encounter).
var pending_encounter_id: StringName = &""
## True while an unfinished battle instance should be preserved across screen switches.
var battle_session_active: bool = false
## V3-06: expedition lifecycle + one-time loot tracking (persisted in session sidecar).
var expedition_active: bool = false
var claimed_treasures: Dictionary = {}
var cleared_battle_loot: Dictionary = {}
var run_gold_earned: int = 0
var economy_cycle_number: int = 1
var event_log: Array[String] = []


func _init() -> void:
	light_system = LightSystem.new(LightSystem.MAX_LIGHT, STARTING_SUPPLIES)
	_init_roster()
	_init_quest_templates()
	_init_dungeon_nodes()
	log_event("队伍抵达据点，准备接取委托。")


func _init_roster() -> void:
	roster.clear()
	var dir := DirAccess.open("res://data/skills/companions")
	if dir != null:
		var files: Array[String] = []
		for name in dir.get_files():
			if name.ends_with(".tres"):
				files.append(name)
		files.sort()
		for file in files:
			var path := "res://data/skills/companions/%s" % file
			var data: CompanionData = load(path)
			if data != null and data.id != &"":
				roster.append(data.to_roster_entry())
	# Protagonist (hero_1) always leads the party strip regardless of filename order.
	for i in range(roster.size()):
		if StringName(str(roster[i].get("id", ""))) == &"hero_1" and i > 0:
			var lead: Dictionary = roster.pop_at(i)
			roster.push_front(lead)
			break
	if not roster.is_empty():
		return
	# Fallback only if exported companion templates are missing: protagonist 凯 only.
	roster = [
		{"id": &"hero_1", "name": "凯", "role": &"vanguard_breaker", "role_label": "前排破甲", "hp": 44, "max_hp": 44, "cp": 20, "stress": 0, "atk": 13, "speed": 11.0, "is_player": true, "skill_ids": ["breaker_shield_bash", "piercing_lunge", "iron_wall_counter"], "s_craft_id": &"dawn_judgment_scraft"},
	]


## Syncs hero_1 (凯) job loadout, job/talent stats into roster in place.
## rescale_hp=true on explicit job switches (keeps HP ratio, no free heal abuse).
func apply_job_talents(st: CycleStateData, rescale_hp: bool = false) -> void:
	for hero in roster:
		if StringName(str(hero.get("id", ""))) == &"hero_1":
			JobTalentSystem.apply_to_roster_entry(hero, st, rescale_hp)
			return


func change_protagonist_job(st: CycleStateData, job_id: StringName) -> bool:
	if st == null or not JobTalentSystem.is_valid_job(job_id):
		return false
	var prev_job := JobTalentSystem.get_job_id(st)
	if not JobTalentSystem.change_job(st, job_id):
		return false
	apply_job_talents(st, prev_job != job_id)
	return true


func _init_quest_templates() -> void:
	# V4-28: the quest web lives in the pure QuestCatalog so RouteTemplates
	# can validate town boards against the same id list (no second copy).
	quest_templates = QuestCatalog.build_templates()


func _init_dungeon_nodes() -> void:
	dungeon_nodes = DungeonGenerator.generate(route_id, map_seed)


## V4-33: apply a deterministic seed to the active route's node variants.
func set_map_seed(seed: int) -> void:
	map_seed = maxi(0, seed)
	_init_dungeon_nodes()


## V4-33: roll a fresh non-zero seed for a new expedition. The static nonce
## guarantees distinct maps even when two runs start within the same second.
func roll_new_map(seed_hint: int = 0) -> int:
	_map_seed_nonce += 1
	var candidate := int(Time.get_unix_time_from_system()) + _map_seed_nonce * 7919 + seed_hint * 2654435761
	set_map_seed(maxi(1, candidate))
	return map_seed


## ---------- V4-08: route templates, pre-boss shrine and consumables ----------


func set_route(next_route: StringName, force: bool = false) -> bool:
	if RouteTemplates.validate(next_route) != &"":
		return false
	if not force and expedition_active and current_node >= 0:
		return false
	if route_id == next_route and current_node < 0 and not expedition_active:
		return true
	route_id = next_route
	_init_dungeon_nodes()
	side_branch_taken = false
	current_node = -1
	log_event("路线切换为「%s」。" % RouteTemplates.route_label(route_id))
	return true


func select_route(st: CycleStateData, force: bool = false) -> StringName:
	var target := RouteTemplates.select_for_state(st)
	set_route(target, force)
	return route_id


## ---------- V4-21: cave detour side branch ----------


## V4-21: splice the cave detour nodes after the current crossroad node.
## Returns false when the current node is not an open crossroad or the branch
## was already taken; logs the detour decision on success.
func take_cave_detour() -> bool:
	if side_branch_taken or not _current_node_is_open_crossroad():
		return false
	if not apply_side_branch_splice():
		return false
	side_branch_taken = true
	var node := dungeon_nodes[current_node]
	var branch := node.get("side_branch", {}) as Dictionary
	var preview := branch.get("cave_preview", {}) as Dictionary
	log_event("队伍转入「%s」，洞穴支线并入行程（建议补给%d）。" % [
		str(branch.get("label", "洞穴支线")),
		maxi(0, int(preview.get("recommended_supplies", 0))),
	])
	return true


## V4-21: rebuild the side-branch splice from template data. Used by
## take_cave_detour and SaveManager restore; idempotent by node count.
func apply_side_branch_splice() -> bool:
	if not _current_node_is_open_crossroad():
		return false
	var spliced := RouteTemplates.spliced_nodes(route_id, current_node, true)
	if spliced.size() == dungeon_nodes.size():
		return false
	dungeon_nodes = spliced
	return true


func _current_node_is_open_crossroad() -> bool:
	if current_node < 0 or current_node >= dungeon_nodes.size():
		return false
	var node := dungeon_nodes[current_node]
	if StringName(str(node.get("kind", ""))) != &"crossroad":
		return false
	var branch: Dictionary = node.get("side_branch", {})
	return branch is Dictionary and not bool(branch.get("locked", true))


func shrine_key() -> String:
	return "%s:%d" % [String(route_id), RouteTemplates.SHRINE_NODE_INDEX]


func can_claim_shrine(cycle_number: int) -> bool:
	if shrine_cycle_number != cycle_number:
		return true
	return not bool(claimed_shrines.get(shrine_key(), false))


func claim_shrine_recovery(st: CycleStateData) -> Dictionary:
	var cycle_number := int(st.cycle_number) if st != null else 1
	if shrine_cycle_number != cycle_number:
		claimed_shrines.clear()
		shrine_cycle_number = cycle_number
	var key := shrine_key()
	if bool(claimed_shrines.get(key, false)):
		return {"ok": false, "reason": &"already_claimed", "results": [], "heal_ratio": 0.0}
	var bonuses := ItemCatalog.shrine_bonuses(st)
	var res := CampResolver.resolve_pre_boss_recovery(roster, bonuses)
	claimed_shrines[key] = true
	return {
		"ok": true,
		"reason": &"",
		"results": res["results"],
		"heal_ratio": float(res["heal_ratio"]),
	}


## Once-per-cycle item reward; relics go to Meta carried_item_ids,
## consumables to the Cycle Local session inventory.
func claim_node_item(item_id: StringName, node_index: int, cycle_number: int, st: CycleStateData) -> Dictionary:
	_ensure_economy_cycle(cycle_number)
	if not ItemCatalog.is_valid_item(item_id):
		return {"ok": false, "reason": &"invalid_item", "repeat": false}
	var key := "item_%d" % node_index
	if bool(claimed_treasures.get(key, false)):
		return {"ok": false, "reason": &"already_claimed", "repeat": true}
	claimed_treasures[key] = true
	if ItemCatalog.is_relic(item_id):
		if st == null:
			return {"ok": false, "reason": &"null_state", "repeat": false}
		if st.carried_item_ids.has(item_id):
			return {"ok": false, "reason": &"already_owned", "repeat": true}
		st.carried_item_ids.append(item_id)
		return {"ok": true, "reason": &"relic_granted", "repeat": false}
	inventory_ids.append(item_id)
	return {"ok": true, "reason": &"consumable_granted", "repeat": false}


func inventory_counts() -> Dictionary:
	var counts: Dictionary = {}
	for item_id in inventory_ids:
		counts[item_id] = int(counts.get(item_id, 0)) + 1
	return counts


func use_consumable(item_id: StringName) -> Dictionary:
	if not ItemCatalog.is_consumable(item_id):
		return {"ok": false, "reason": &"invalid_item", "results": []}
	var idx := inventory_ids.find(item_id)
	if idx < 0:
		return {"ok": false, "reason": &"not_in_inventory", "results": []}
	var res := ItemCatalog.apply_consumable(item_id, roster)
	if not bool(res.get("ok", false)):
		return res
	inventory_ids.remove_at(idx)
	return {"ok": true, "reason": &"", "results": res["results"]}


func log_event(text: String) -> void:
	var day := 1
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var gs := tree.root.get_node_or_null("GameState")
		if gs != null:
			var state: CycleStateData = gs.call("get_cycle_state")
			if state != null:
				day = int(state.current_day)
	event_log.append("第 %d 天 | %s" % [day, text])
	if event_log.size() > 40:
		event_log.pop_front()


func current_node_info() -> Dictionary:
	if current_node < 0 or current_node >= dungeon_nodes.size():
		return {"kind": &"none", "label": "无"}
	return dungeon_nodes[current_node]


func market_bought_count(offer_id: StringName) -> int:
	var key := str(offer_id)
	if market_purchases.has(key):
		return maxi(0, int(market_purchases[key]))
	if market_purchases.has(offer_id):
		return maxi(0, int(market_purchases[offer_id]))
	return 0


func get_supplies() -> int:
	return light_system.supplies


func set_supplies(value: int) -> void:
	light_system.supplies = maxi(0, value)


## ---------- V3-06: deterministic anti-farming economy helpers ----------


## V4-09: HP/CP/stress are Cycle Local. A new cycle starts with a full party
## (HP at max, CP back to the companion template's 20, stress 0). Previous code
## only cleared weak/apology states, so cycle 2 opened at leftover boss-fight HP.
func reset_roster_for_new_cycle() -> void:
	for hero in roster:
		var max_hp := int(hero.get("max_hp", 0))
		hero["hp"] = maxi(0, max_hp)
		hero["cp"] = STARTING_CP
		hero["stress"] = 0


func reset_economy_for_cycle(cycle_number: int) -> void:
	claimed_treasures.clear()
	cleared_battle_loot.clear()
	claimed_shrines.clear()
	market_purchases.clear()
	shrine_cycle_number = maxi(1, cycle_number)
	run_gold_earned = 0
	economy_cycle_number = maxi(1, cycle_number)
	# V4-13: the stationed town is Cycle Local — a new cycle always redeploys at city A.
	current_town_id = RouteTemplates.DEFAULT_TOWN_ID


func _ensure_economy_cycle(cycle_number: int) -> void:
	if cycle_number > 0 and cycle_number != economy_cycle_number:
		reset_economy_for_cycle(cycle_number)


## Treasure node gold can only be collected once per cycle -> no chest loop.
func claim_treasure_gold(node_index: int, cycle_number: int) -> int:
	_ensure_economy_cycle(cycle_number)
	var key := str(node_index)
	if bool(claimed_treasures.get(key, false)):
		return 0
	claimed_treasures[key] = true
	run_gold_earned += CHEST_GOLD
	return CHEST_GOLD


## Victory loot per node/boss once per cycle; defeat grants zero gold (kills loss farming).
func claim_battle_loot(victory: bool, boss_id: StringName, node_index: int, cycle_number: int) -> Dictionary:
	_ensure_economy_cycle(cycle_number)
	if not victory:
		return {"gold": 0, "repeat": false}
	var key := ("boss_" + String(boss_id)) if boss_id != &"" else ("node_%d" % node_index)
	if bool(cleared_battle_loot.get(key, false)):
		return {"gold": 0, "repeat": true}
	cleared_battle_loot[key] = true
	run_gold_earned += BATTLE_WIN_LOOT_GOLD
	return {"gold": BATTLE_WIN_LOOT_GOLD, "repeat": false}


## Retreat tax applies ONLY to unbanked gold earned on the current expedition, so
## town savings are never penalized and both retreat paths share one rule.
func compute_retreat_tax(gold_on_hand: int) -> int:
	var taxable := maxi(0, mini(gold_on_hand, run_gold_earned))
	return int(round(float(taxable) * RETREAT_LOOT_TAX_RATIO))


func apply_retreat_settlement(st: CycleStateData) -> Dictionary:
	if st == null:
		return {"tax": 0, "gold_after": 0}
	var tax := compute_retreat_tax(st.gold)
	st.gold = maxi(0, st.gold - tax)
	run_gold_earned = 0
	current_node = -1
	expedition_active = false
	pending_boss_id = &""
	pending_encounter_id = &""
	battle_session_active = false
	return {"tax": tax, "gold_after": int(st.gold)}
