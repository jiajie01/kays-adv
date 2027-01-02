class_name RouteTemplates
extends RefCounted

## V4-08: pure dungeon route templates (no UI, no combat math).
## All routes place the one-time pre-boss restoration shrine before the boss node
## so balance risk #1 (no mid-run recovery) is addressed consistently.

const ROUTE_ORDER: PackedStringArray = [
	&"standard_patrol", &"ruin_survey", &"abyss_ascent", &"twin_city_road"
]
const NODE_KINDS: PackedStringArray = [
	&"battle", &"camp", &"treasure", &"shrine", &"boss", &"exit",
	# V4-13: fixed intercity main line node kinds.
	&"town", &"crossroad"
]
const SHRINE_NODE_INDEX: int = 4
const BOSS_NODE_INDEX: int = 5
const EXIT_NODE_INDEX: int = 6

## V4-52: lightweight encounter modes for the intercity exploration layer.
## fixed           — unavoidable encounter when the node is reached.
## scout_optional  —明牌斥候/路边伏击：可先手接触，也可花少量补给/金币绕行。
## bounty_only     — 城邦公会委托绑定的精英/头目节点（委托激活时高亮）。
const ENCOUNTER_MODES: PackedStringArray = ["fixed", "scout_optional", "bounty_only"]
const ENCOUNTER_MODE_FIXED: StringName = &"fixed"
const ENCOUNTER_MODE_SCOUT_OPTIONAL: StringName = &"scout_optional"
const ENCOUNTER_MODE_BOUNTY_ONLY: StringName = &"bounty_only"
## Supplies at or above this line count as "well fed": scouts are pointed out
## early and the bypass ambush chance drops slightly.
const SCOUT_SUPPLY_COMFORT: int = 2
const AMBUSH_COMFORT_RELIEF: float = 0.04
const AMBUSH_SHORTAGE_STEP: float = 0.05
const AMBUSH_CHANCE_MIN: float = 0.02
const AMBUSH_CHANCE_MAX: float = 0.25
const DEFAULT_AMBUSH_CHANCE: float = 0.12
const DEFAULT_SCOUT_BYPASS_COST: int = 1
## Paying with Meta gold when supplies run dry: 1 supply = 20 gold.
const BYPASS_GOLD_PER_SUPPLY: int = 20

## V4-13: fixed twin-city intercity main line (city A -> forest -> city B).
## V4-21: the cave side branch at the crossroad is now open (locked=false) and
## carries its own battle/treasure/battle node sequence (branch_nodes).
const TWIN_CITY_ROUTE_ID: StringName = &"twin_city_road"
const DEFAULT_TOWN_ID: StringName = &"city_a"
const MAX_NODE_SUPPLIES: int = 3
const TOWNS: Dictionary = {
	&"city_a": {
		"id": &"city_a",
		"name": "城邦A·晨风哨站",
		"bg": "bg_town_a",
		"market_title": "基础整备所",
		"description": "出发城邦：委托板、设施与补给整备齐备。",
		"quest_ids": [&"bounty_goblin_chief", &"survey_ruins", &"bond_campfire"],
	},
	&"city_b": {
		"id": &"city_b",
		"name": "城邦B·灰岩城",
		"bg": "bg_town_b",
		"market_title": "灰岩城·商旅市集",
		"description": "林道尽头的商贸城邦：受理走私贩悬赏与遗迹追查委托。",
		"quest_ids": [&"bounty_smuggler_ring", &"followup_ruin_echo", &"main_abyss_gate"],
	},
}

const TEMPLATES: Dictionary = {
	&"standard_patrol": {
		"id": &"standard_patrol",
		"name": "标准巡逻线",
		"description": "委托巡逻路线：哥布林走廊 → 营火 → 哨所 → 密室 → 战前恢复点 → 守望者",
		"recommended_quest": &"bounty_goblin_chief",
		"nodes": [
			{"kind": &"battle", "label": "走廊·遭遇", "encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0},
			{"kind": &"camp", "label": "营火·休整"},
			{"kind": &"battle", "label": "哨所·守卫", "encounter_id": &"shield_outpost", "encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0},
			{"kind": &"treasure", "label": "密室·补给", "item_id": &"calm_incense"},
			{"kind": &"shrine", "label": "战前·恢复点"},
			{"kind": &"boss", "label": "深处·守望者", "encounter_mode": "bounty_only", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0, "bounty_quest": &"bounty_goblin_chief"},
			{"kind": &"exit", "label": "出口·返回据点"},
		],
	},
	&"ruin_survey": {
		"id": &"ruin_survey",
		"name": "遗迹勘测线",
		"description": "勘测委托路线：崖径遭遇较少正面战，密室备有补给药，适合轻装探索",
		"recommended_quest": &"survey_ruins",
		"nodes": [
			{"kind": &"battle", "label": "走廊·遭遇", "encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0},
			{"kind": &"camp", "label": "营火·休整"},
			{"kind": &"battle", "label": "崖径·斥候", "encounter_id": &"crag_skirmishers", "encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0},
			{"kind": &"treasure", "label": "密室·补给", "item_id": &"healing_draught"},
			{"kind": &"shrine", "label": "战前·恢复点"},
			{"kind": &"boss", "label": "深处·守望者", "encounter_mode": "bounty_only", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0, "bounty_quest": &"survey_ruins"},
			{"kind": &"exit", "label": "出口·返回据点"},
		],
	},
	&"abyss_ascent": {
		"id": &"abyss_ascent",
		"name": "深渊突入线",
		"description": "危机/主线路线：咒术师与盾卫把关，密室藏有跨轮回遗物深渊护符",
		"recommended_quest": &"main_abyss_gate",
		"nodes": [
			{"kind": &"battle", "label": "前庭·咒术", "encounter_id": &"abyss_cult", "encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0},
			{"kind": &"camp", "label": "营火·休整"},
			{"kind": &"battle", "label": "哨所·守卫", "encounter_id": &"shield_outpost", "encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0},
			{"kind": &"treasure", "label": "密室·遗物", "item_id": &"abyss_amulet"},
			{"kind": &"shrine", "label": "战前·恢复点"},
			{"kind": &"boss", "label": "深处·守望者", "encounter_mode": "bounty_only", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0, "bounty_quest": &"main_abyss_gate"},
			{"kind": &"exit", "label": "出口·返回据点"},
		],
	},
	# V4-13: fixed intercity main line. R-01 node contract: id / type (kind) /
	# label / bg_key / supplies_cost / optional encounter_id; town nodes carry
	# town_id, the crossroad carries the (V4-21 unlocked) cave side branch data.
	&"twin_city_road": {
		"id": &"twin_city_road",
		"name": "双城官道",
		"structure": &"intercity",
		"description": "固定城际主干线：城邦A → 林间小径 → 岔路（洞穴支线已开放） → 林间小径 → 城邦B",
		"recommended_quest": &"",
		"nodes": [
			{"id": &"city_a_depart", "kind": &"town", "label": "城邦A·晨风哨站", "bg": "bg_town_a",
				"supplies": 0, "town_id": &"city_a", "departure": true,
				"encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0,
				"omen": "整备出发：检查补给与委托"},
			{"id": &"forest_patrol_1", "kind": &"battle", "label": "林间小径·巡逻", "bg": "bg_forest_1",
				"supplies": 1, "encounter_id": &"goblin_patrol",
				"encounter_mode": "scout_optional", "can_bypass": true, "bypass_supply_cost": 1, "ambush_chance": 0.12,
				"bounty_quest": &"bounty_goblin_chief",
				"omen": "林间有哥布林巡逻的足迹（明牌斥候·可绕行）"},
			{"id": &"crossroad_clearing", "kind": &"crossroad", "label": "岔路空地·洞穴支线", "bg": "bg_crossroad",
				"supplies": 1,
				"encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0,
				"side_branch": {"id": &"cave_detour", "label": "洞穴支线", "bg": "bg_cave",
					"preview_bg": "bg_cave", "locked": false, "unlock_hint": "洞穴支线已开放：岔路空地即可进入",
					"cave_preview": {
						"encounter_ids": [&"goblin_patrol", &"crag_skirmishers"],
						"encounter_hint": "穴居哥布林巡逻与崖径斥候游袭",
						"recommended_supplies": 4,
						"unlock_condition": "岔路空地即可进入，无额外解锁条件",
					},
					"branch_nodes": [
						{"id": &"cave_gate", "kind": &"battle", "label": "洞穴入口·穴居巡逻", "bg": "bg_cave",
							"supplies": 1, "encounter_id": &"goblin_patrol",
							"encounter_mode": "scout_optional", "can_bypass": true, "bypass_supply_cost": 1, "ambush_chance": 0.10,
							"bounty_quest": &"followup_ruin_echo",
							"omen": "洞口传来穴居哥布林的低吼（明牌斥候·可绕行）"},
						{"id": &"cave_depth", "kind": &"treasure", "label": "洞穴深处·晶簇", "bg": "bg_cave",
							"supplies": 0, "item_id": &"healing_draught",
							"encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0,
							"omen": "晶簇之间散落着旅人遗留的补给"},
						{"id": &"cave_exit", "kind": &"battle", "label": "洞穴出口·斥候游袭", "bg": "bg_cave",
							"supplies": 1, "encounter_id": &"crag_skirmishers",
							"encounter_mode": "scout_optional", "can_bypass": true, "bypass_supply_cost": 1, "ambush_chance": 0.15,
							"omen": "出口附近有崖径斥候埋伏的痕迹（明牌斥候·可绕行）"},
					]},
				"omen": "岔路深处有洞穴入口（支线已开放）"},
			{"id": &"forest_ambush_2", "kind": &"battle", "label": "林间小径·游袭", "bg": "bg_forest_2",
				"supplies": 1, "encounter_id": &"crag_skirmishers",
				"encounter_mode": "scout_optional", "can_bypass": true, "bypass_supply_cost": 1, "ambush_chance": 0.15,
				"bounty_quest": &"bounty_smuggler_ring",
				"omen": "崖径斥候在草丛后拉起了绊线（明牌斥候·可绕行）"},
			{"id": &"city_b_arrive", "kind": &"town", "label": "城邦B·灰岩城", "bg": "bg_town_b",
				"supplies": 0, "town_id": &"city_b", "arrival": true,
				"encounter_mode": "fixed", "can_bypass": false, "bypass_supply_cost": 0, "ambush_chance": 0.0,
				"omen": "城墙灯火可见：抵达城邦B"},
		],
	},
}


static func is_valid_route(route_id: StringName) -> bool:
	return TEMPLATES.has(route_id)


static func get_template(route_id: StringName) -> Dictionary:
	if not TEMPLATES.has(route_id):
		return {}
	return (TEMPLATES[route_id] as Dictionary).duplicate(true)


static func route_label(route_id: StringName) -> String:
	var tpl := get_template(route_id)
	return str(tpl.get("name", str(route_id)))


## R-01: nodes_for normalizes every node to the canonical contract —
## id / type / label / bg_key / supplies_cost — while keeping the legacy
## kind / bg / supplies keys for backwards compatibility.
## V4-52: encounter layer fields (encounter_mode / can_bypass /
## bypass_supply_cost / ambush_chance / bounty_quest) are normalized too, with
## data/encounters/encounters.json supplying the per-encounter defaults.
static func nodes_for(route_id: StringName) -> Array[Dictionary]:
	var tpl := get_template(route_id)
	if tpl.is_empty():
		return []
	var out: Array[Dictionary] = []
	var idx := 0
	for node in tpl.get("nodes", []):
		idx += 1
		if node is Dictionary:
			var d := (node as Dictionary).duplicate(true)
			if str(d.get("id", "")).is_empty():
				d["id"] = "%s_%02d" % [String(route_id), idx]
			_normalize_node_fields(d)
			out.append(d)
	return out


static var _encounter_defaults_cache: Dictionary = {}


## V4-52: per-encounter encounter-layer defaults read from the raw JSON table
## (encounter_mode / can_bypass / bypass_supply_cost / ambush_chance). Extra
## keys are ignored by EncounterTable.validate, so the encounter contract stays.
static func _encounter_defaults(encounter_id: StringName) -> Dictionary:
	if _encounter_defaults_cache.is_empty():
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/encounters/encounters.json"))
		if raw is Dictionary:
			for entry in (raw as Dictionary).get("encounters", []):
				if entry is Dictionary:
					_encounter_defaults_cache[StringName(str((entry as Dictionary).get("id", "")))] = entry
	var entry_var: Variant = _encounter_defaults_cache.get(encounter_id, {})
	return entry_var if entry_var is Dictionary else {}


static func _normalize_node_fields(d: Dictionary) -> void:
	d["type"] = str(d.get("type", d.get("kind", "")))
	d["bg_key"] = str(d.get("bg_key", d.get("bg", "")))
	d["supplies_cost"] = int(d.get("supplies_cost", d.get("supplies", 0)))
	var enc_defaults: Dictionary = {}
	var enc_id := StringName(str(d.get("encounter_id", "")))
	if enc_id != &"":
		enc_defaults = _encounter_defaults(enc_id)
	var kind := StringName(str(d.get("kind", d.get("type", ""))))
	var mode_raw := str(d.get("encounter_mode", enc_defaults.get("encounter_mode", "")))
	if mode_raw.is_empty():
		mode_raw = String(ENCOUNTER_MODE_BOUNTY_ONLY if kind == &"boss" else ENCOUNTER_MODE_FIXED)
	if not ENCOUNTER_MODES.has(mode_raw):
		mode_raw = String(ENCOUNTER_MODE_FIXED)
	d["encounter_mode"] = mode_raw
	var default_bypass := mode_raw == String(ENCOUNTER_MODE_SCOUT_OPTIONAL)
	d["can_bypass"] = bool(d.get("can_bypass", enc_defaults.get("can_bypass", default_bypass)))
	var default_cost := 0
	if bool(d["can_bypass"]):
		default_cost = int(enc_defaults.get("bypass_supply_cost", DEFAULT_SCOUT_BYPASS_COST))
	d["bypass_supply_cost"] = maxi(0, int(d.get("bypass_supply_cost", default_cost)))
	var default_chance := DEFAULT_AMBUSH_CHANCE if mode_raw == String(ENCOUNTER_MODE_SCOUT_OPTIONAL) else 0.0
	d["ambush_chance"] = clampf(float(d.get("ambush_chance", enc_defaults.get("ambush_chance", default_chance))),
		0.0, AMBUSH_CHANCE_MAX)


## ---------- R-01: canonical node field accessors (legacy-key tolerant) ----------


static func node_id(node: Dictionary) -> StringName:
	return StringName(str(node.get("id", "")))


static func node_type(node: Dictionary) -> StringName:
	return StringName(str(node.get("type", node.get("kind", ""))))


static func node_bg_key(node: Dictionary) -> String:
	return str(node.get("bg_key", node.get("bg", "")))


## Pure validation used by headless gate tests; returns &"" on success.
## template_override lets tests validate tampered deep copies without mutating TEMPLATES.
static func validate(route_id: StringName, template_override: Dictionary = {}) -> StringName:
	var tpl := get_template(route_id)
	if not template_override.is_empty():
		tpl = template_override.duplicate(true)
	elif not is_valid_route(route_id):
		return &"unknown_route"
	if tpl.is_empty() or str(tpl.get("id", "")) != String(route_id):
		return &"route_id_mismatch"
	if str(tpl.get("name", "")).is_empty() or str(tpl.get("description", "")).is_empty():
		return &"missing_route_text"
	if StringName(str(tpl.get("structure", ""))) == &"intercity":
		return _validate_intercity(tpl)
	var nodes: Array = tpl.get("nodes", [])
	if nodes.size() != EXIT_NODE_INDEX + 1:
		return &"invalid_node_count"
	if StringName(str((nodes[SHRINE_NODE_INDEX] as Dictionary).get("kind", ""))) != &"shrine":
		return &"missing_pre_boss_shrine"
	if StringName(str((nodes[BOSS_NODE_INDEX] as Dictionary).get("kind", ""))) != &"boss":
		return &"boss_not_after_shrine"
	for node in nodes:
		if not (node is Dictionary):
			return &"invalid_node_entry"
		var d := node as Dictionary
		if not NODE_KINDS.has(StringName(str(d.get("kind", "")))) or str(d.get("label", "")).is_empty():
			return &"invalid_node_kind_or_label"
		if d.has("item_id") and not ItemCatalog.is_valid_item(StringName(str(d["item_id"]))):
			return &"invalid_node_item"
		var enc_reason := _validate_encounter_fields(d)
		if enc_reason != &"":
			return enc_reason
	return &""


## V4-52: encounter layer fields are optional (legacy templates normalize to
## fixed), but when present each must be well-typed and in range.
static func _validate_encounter_fields(d: Dictionary) -> StringName:
	if d.has("encounter_mode"):
		if not ENCOUNTER_MODES.has(str(d["encounter_mode"])):
			return &"invalid_encounter_mode"
	if d.has("can_bypass") and not (d["can_bypass"] is bool):
		return &"invalid_can_bypass"
	if d.has("bypass_supply_cost"):
		var c = d["bypass_supply_cost"]
		if not (c is int or c is float) or int(c) < 0 or int(c) > 9:
			return &"invalid_bypass_cost"
	if d.has("ambush_chance"):
		var a = d["ambush_chance"]
		if not (a is int or a is float) or float(a) < 0.0 or float(a) > AMBUSH_CHANCE_MAX:
			return &"invalid_ambush_chance"
	if d.has("bounty_quest") and not QuestCatalog.has_quest(StringName(str(d["bounty_quest"]))):
		return &"invalid_bounty_quest"
	return &""


## V4-13: intercity line validation — town endpoints, per-node bg/supplies and
## encounter ids are checked; the reserved side_branch stays data-only.
static func _validate_intercity(tpl: Dictionary) -> StringName:
	var town_reason := validate_towns(TOWNS)
	if town_reason != &"":
		return town_reason
	var nodes: Array = tpl.get("nodes", [])
	if nodes.size() < 3:
		return &"invalid_intercity_node_count"
	var seen_ids: Dictionary = {}
	for node in nodes:
		if not (node is Dictionary):
			return &"invalid_node_entry"
		var d := node as Dictionary
		var kind := StringName(str(d.get("kind", "")))
		var nid := str(d.get("id", ""))
		if nid.is_empty():
			return &"invalid_node_id"
		if seen_ids.has(nid):
			return &"duplicate_node_id"
		seen_ids[nid] = true
		if not NODE_KINDS.has(kind) or str(d.get("label", "")).is_empty():
			return &"invalid_node_kind_or_label"
		if str(d.get("bg", "")).is_empty():
			return &"invalid_node_bg"
		if int(d.get("supplies", 0)) < 0 or int(d.get("supplies", 0)) > MAX_NODE_SUPPLIES:
			return &"invalid_node_supplies"
		if d.has("encounter_id"):
			var eid := StringName(str(d["encounter_id"]))
			if eid == &"" or not EncounterTable.list_ids().has(eid):
				return &"invalid_node_encounter"
		var enc_reason2 := _validate_encounter_fields(d)
		if enc_reason2 != &"":
			return enc_reason2
		if kind == &"crossroad" and not d.has("side_branch"):
			return &"invalid_side_branch"
		if d.has("side_branch"):
			var branch_reason := _validate_side_branch(d["side_branch"])
			if branch_reason != &"":
				return branch_reason
	var first := nodes[0] as Dictionary
	var last := nodes[nodes.size() - 1] as Dictionary
	if StringName(str(first.get("kind", ""))) != &"town" or not is_valid_town(StringName(str(first.get("town_id", "")))):
		return &"intercity_missing_departure_town"
	if StringName(str(last.get("kind", ""))) != &"town" or not is_valid_town(StringName(str(last.get("town_id", "")))):
		return &"intercity_missing_arrival_town"
	for node in nodes:
		var d2 := node as Dictionary
		if StringName(str(d2.get("kind", ""))) == &"town" and not is_valid_town(StringName(str(d2.get("town_id", "")))):
			return &"invalid_node_town"
	return &""


static func _validate_side_branch(raw: Variant) -> StringName:
	if not (raw is Dictionary):
		return &"invalid_side_branch"
	var branch := raw as Dictionary
	if str(branch.get("id", "")).is_empty() or str(branch.get("label", "")).is_empty():
		return &"invalid_side_branch"
	if not (branch.get("locked") is bool):
		return &"invalid_side_branch"
	if str(branch.get("unlock_hint", "")).is_empty():
		return &"invalid_side_branch"
	if branch.has("cave_preview"):
		if not (branch["cave_preview"] is Dictionary):
			return &"invalid_cave_preview"
		var preview := branch["cave_preview"] as Dictionary
		if preview.has("recommended_supplies"):
			var rec_sup = preview["recommended_supplies"]
			if not (rec_sup is int or rec_sup is float) or int(rec_sup) < 0:
				return &"invalid_cave_preview"
		if preview.has("encounter_ids"):
			if not (preview["encounter_ids"] is Array):
				return &"invalid_cave_preview"
			for eid_var in preview["encounter_ids"]:
				if not EncounterTable.list_ids().has(StringName(str(eid_var))):
					return &"invalid_cave_preview"
	# V4-21: an open branch must carry a validated battle/treasure node sequence;
	# a locked branch keeps branch_nodes optional (data-reserved form).
	if not bool(branch.get("locked", true)):
		var raw_nodes = branch.get("branch_nodes", null)
		if not (raw_nodes is Array) or (raw_nodes as Array).is_empty():
			return &"invalid_branch_nodes"
		var seen_branch_ids: Dictionary = {}
		for bn_var in (raw_nodes as Array):
			if not (bn_var is Dictionary):
				return &"invalid_branch_nodes"
			var bn := bn_var as Dictionary
			var bid := str(bn.get("id", ""))
			if bid.is_empty() or seen_branch_ids.has(bid):
				return &"invalid_branch_nodes"
			seen_branch_ids[bid] = true
			if not NODE_KINDS.has(StringName(str(bn.get("kind", "")))) or str(bn.get("label", "")).is_empty():
				return &"invalid_branch_nodes"
			if str(bn.get("bg", "")).is_empty():
				return &"invalid_branch_nodes"
			var bsup := int(bn.get("supplies", 0))
			if bsup < 0 or bsup > MAX_NODE_SUPPLIES:
				return &"invalid_branch_nodes"
			if bn.has("encounter_id"):
				var beid := StringName(str(bn["encounter_id"]))
				if beid == &"" or not EncounterTable.list_ids().has(beid):
					return &"invalid_branch_nodes"
			if bn.has("item_id") and not ItemCatalog.is_valid_item(StringName(str(bn["item_id"]))):
				return &"invalid_branch_nodes"
			var bn_enc := _validate_encounter_fields(bn)
			if bn_enc != &"":
				return bn_enc
	return &""


## Validates town registry metadata and quest board ownership (non-empty, unique
## per town, disjoint across towns, and resolvable against known QuestData ids).
static func validate_towns(towns: Dictionary) -> StringName:
	if towns.is_empty():
		return &"empty_town_registry"
	var used_quests: Dictionary = {}
	for key in towns.keys():
		var town_id := StringName(str(key))
		if not (towns[key] is Dictionary):
			return &"invalid_town_entry"
		var info := towns[key] as Dictionary
		if str(info.get("id", "")) != String(town_id):
			return &"town_id_mismatch"
		if str(info.get("name", "")).is_empty() or str(info.get("description", "")).is_empty():
			return &"missing_town_text"
		if str(info.get("bg", "")).is_empty():
			return &"invalid_town_bg"
		var qids_var = info.get("quest_ids", null)
		if not (qids_var is Array) or (qids_var as Array).is_empty():
			return &"invalid_town_quests"
		var local_seen: Dictionary = {}
		for q_var in (qids_var as Array):
			var qid := StringName(str(q_var))
			if qid == &"" or not QuestCatalog.has_quest(qid):
				return &"unknown_town_quest"
			if local_seen.has(qid):
				return &"duplicate_town_quest"
			if used_quests.has(qid):
				return &"town_quest_overlap"
			local_seen[qid] = true
			used_quests[qid] = town_id
	return &""


## ---------- V4-13: twin-city registry helpers ----------


static func is_valid_town(town_id: StringName) -> bool:
	return TOWNS.has(town_id)


static func town_info(town_id: StringName) -> Dictionary:
	if not TOWNS.has(town_id):
		return {}
	return (TOWNS[town_id] as Dictionary).duplicate(true)


static func town_label(town_id: StringName) -> String:
	var info := town_info(town_id)
	return str(info.get("name", str(town_id)))


## Read-only cave side-branch preview payload (always deep-copied, stays locked
## by template data; callers mutating the result never touch TEMPLATES).
static func side_branch_info(route_id: StringName, node_index: int = 2) -> Dictionary:
	var tpl := get_template(route_id)
	if tpl.is_empty():
		return {}
	var nodes: Array = tpl.get("nodes", [])
	if node_index < 0 or node_index >= nodes.size() or not (nodes[node_index] is Dictionary):
		return {}
	var node := nodes[node_index] as Dictionary
	if StringName(str(node.get("kind", ""))) != &"crossroad" or not (node.get("side_branch") is Dictionary):
		return {}
	var branch := (node["side_branch"] as Dictionary).duplicate(true)
	branch["route_id"] = route_id
	branch["node_index"] = node_index
	branch["node_id"] = str(node.get("id", ""))
	return branch


## V4-21: normalized side-branch node sequence (deep-copied; canonical
## id / type / bg_key / supplies_cost mirrors nodes_for). Empty when the
## crossroad has no open branch nodes.
static func side_branch_nodes(route_id: StringName, node_index: int = 2) -> Array[Dictionary]:
	var branch := side_branch_info(route_id, node_index)
	var out: Array[Dictionary] = []
	var raw = branch.get("branch_nodes", null)
	if not (raw is Array):
		return out
	var idx := 0
	for node in (raw as Array):
		idx += 1
		if node is Dictionary:
			var d := (node as Dictionary).duplicate(true)
			if str(d.get("id", "")).is_empty():
				d["id"] = "%s_branch_%02d" % [String(route_id), idx]
			_normalize_node_fields(d)
			out.append(d)
	return out


## V4-21: full route nodes with the side branch spliced in right after the
## crossroad (take_branch=false returns the plain mainline). Pure; never
## mutates TEMPLATES and never splices twice.
static func spliced_nodes(route_id: StringName, node_index: int, take_branch: bool) -> Array[Dictionary]:
	var main := nodes_for(route_id)
	if not take_branch or node_index < 0 or node_index >= main.size():
		return main
	if StringName(str((main[node_index] as Dictionary).get("type", ""))) != &"crossroad":
		return main
	var branch := side_branch_nodes(route_id, node_index)
	if branch.is_empty():
		return main
	var out: Array[Dictionary] = []
	for i in range(main.size()):
		out.append(main[i])
		if i == node_index:
			for bn in branch:
				out.append(bn)
	return out


## R-01: per-node supply toll (0 for town endpoints; forest/crossroad nodes cost
## supplies). Reads the canonical supplies_cost first, legacy supplies second.
static func node_supplies_cost(node: Dictionary) -> int:
	return maxi(0, int(node.get("supplies_cost", node.get("supplies", 0))))


## ---------- V4-52: encounter layer accessors ----------


static func node_encounter_mode(node: Dictionary) -> StringName:
	var raw := str(node.get("encounter_mode", ""))
	if raw.is_empty():
		var kind := StringName(str(node.get("kind", node.get("type", ""))))
		raw = String(ENCOUNTER_MODE_BOUNTY_ONLY if kind == &"boss" else ENCOUNTER_MODE_FIXED)
	if not ENCOUNTER_MODES.has(raw):
		return ENCOUNTER_MODE_FIXED
	return StringName(raw)


static func node_can_bypass(node: Dictionary) -> bool:
	if node.has("can_bypass"):
		return bool(node["can_bypass"])
	return node_encounter_mode(node) == ENCOUNTER_MODE_SCOUT_OPTIONAL


static func node_bypass_cost(node: Dictionary) -> int:
	return maxi(0, int(node.get("bypass_supply_cost", 0)))


## Gold alternative when supplies cannot cover the bypass (Meta currency).
static func bypass_gold_cost(node: Dictionary) -> int:
	var cost := node_bypass_cost(node)
	if cost <= 0:
		return 0
	return cost * BYPASS_GOLD_PER_SUPPLY


static func node_ambush_chance(node: Dictionary) -> float:
	return clampf(float(node.get("ambush_chance", 0.0)), 0.0, AMBUSH_CHANCE_MAX)


## Effective ambush risk for a bypass attempt: a well-fed party (supplies at or
## above SCOUT_SUPPLY_COMFORT) spots the tripwires and lowers the chance a
## little; an empty larder raises it slightly. Never a lethal penalty.
static func node_ambush_chance_for(node: Dictionary, supplies: int) -> float:
	var base := node_ambush_chance(node)
	if base <= 0.0:
		return 0.0
	var adjusted := base
	if supplies >= SCOUT_SUPPLY_COMFORT:
		adjusted -= AMBUSH_COMFORT_RELIEF
	elif supplies <= 0:
		adjusted += AMBUSH_SHORTAGE_STEP
	return clampf(adjusted, AMBUSH_CHANCE_MIN, AMBUSH_CHANCE_MAX)


static func node_bounty_quest(node: Dictionary) -> StringName:
	return StringName(str(node.get("bounty_quest", "")))


static func encounter_mode_label(mode: StringName) -> String:
	match mode:
		ENCOUNTER_MODE_SCOUT_OPTIONAL:
			return "明牌斥候"
		ENCOUNTER_MODE_BOUNTY_ONLY:
			return "委托目标"
		_:
			return "固定遇敌"


## Supply-aware scout line shown at the forest stop / in the map console.
## Enough rice: Mingyue calls out the scout tripwires. Empty larder: only the
## mild "漏看伏击风险小幅上升" reminder — never a punitive wipe.
static func scout_supply_hint(_node: Dictionary, supplies: int) -> String:
	if supplies >= SCOUT_SUPPLY_COMFORT:
		return "溟月：白饭管够，前方树影里的斥候绊线看得一清二楚，可先手也可绕草丛。"
	if supplies <= 0:
		return "缺粮：漏看伏击风险小幅上升，多留意路边绊线，可先手也可绕草丛。"
	return "溟月：前方有斥候游走，可先手接触或绕草丛避战。"


static func scout_hint_for_supplies(supplies: int) -> String:
	return scout_supply_hint({}, supplies)


## Quest-driven route selection by currently active quest states (pure read).
static func select_for_state(st: CycleStateData) -> StringName:
	if st == null:
		return &"standard_patrol"
	var has_crisis := false
	var has_survey := false
	for key in st.quest_states.keys():
		var entry = st.quest_states[key]
		if not (entry is Dictionary) or str(entry.get("status", "")) != "active":
			continue
		var qid := String(key)
		if qid == &"main_warden_showdown" or qid == &"main_abyss_gate" or qid.begins_with("crisis_"):
			has_crisis = true
		if qid == &"survey_ruins" or qid == &"followup_ruin_echo":
			has_survey = true
	if has_crisis:
		return &"abyss_ascent"
	if has_survey:
		return &"ruin_survey"
	return &"standard_patrol"
