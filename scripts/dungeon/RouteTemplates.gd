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

## V4-13: fixed twin-city intercity main line (city A -> forest -> city B).
## The cave side branch at the crossroad is data-reserved only (locked=true).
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
			{"kind": &"battle", "label": "走廊·遭遇"},
			{"kind": &"camp", "label": "营火·休整"},
			{"kind": &"battle", "label": "哨所·守卫", "encounter_id": &"shield_outpost"},
			{"kind": &"treasure", "label": "密室·补给", "item_id": &"calm_incense"},
			{"kind": &"shrine", "label": "战前·恢复点"},
			{"kind": &"boss", "label": "深处·守望者"},
			{"kind": &"exit", "label": "出口·返回据点"},
		],
	},
	&"ruin_survey": {
		"id": &"ruin_survey",
		"name": "遗迹勘测线",
		"description": "勘测委托路线：崖径遭遇较少正面战，密室备有补给药，适合轻装探索",
		"recommended_quest": &"survey_ruins",
		"nodes": [
			{"kind": &"battle", "label": "走廊·遭遇"},
			{"kind": &"camp", "label": "营火·休整"},
			{"kind": &"battle", "label": "崖径·斥候", "encounter_id": &"crag_skirmishers"},
			{"kind": &"treasure", "label": "密室·补给", "item_id": &"healing_draught"},
			{"kind": &"shrine", "label": "战前·恢复点"},
			{"kind": &"boss", "label": "深处·守望者"},
			{"kind": &"exit", "label": "出口·返回据点"},
		],
	},
	&"abyss_ascent": {
		"id": &"abyss_ascent",
		"name": "深渊突入线",
		"description": "危机/主线路线：咒术师与盾卫把关，密室藏有跨轮回遗物深渊护符",
		"recommended_quest": &"main_abyss_gate",
		"nodes": [
			{"kind": &"battle", "label": "前庭·咒术", "encounter_id": &"abyss_cult"},
			{"kind": &"camp", "label": "营火·休整"},
			{"kind": &"battle", "label": "哨所·守卫", "encounter_id": &"shield_outpost"},
			{"kind": &"treasure", "label": "密室·遗物", "item_id": &"abyss_amulet"},
			{"kind": &"shrine", "label": "战前·恢复点"},
			{"kind": &"boss", "label": "深处·守望者"},
			{"kind": &"exit", "label": "出口·返回据点"},
		],
	},
	# V4-13: fixed intercity main line. R-01 node contract: id / type (kind) /
	# label / bg_key / supplies_cost / optional encounter_id; town nodes carry
	# town_id, the crossroad reserves the (locked) cave side branch data.
	&"twin_city_road": {
		"id": &"twin_city_road",
		"name": "双城官道",
		"structure": &"intercity",
		"description": "固定城际主干线：城邦A → 林间小径 → 岔路（洞穴支线暂锁） → 林间小径 → 城邦B",
		"recommended_quest": &"",
		"nodes": [
			{"id": &"city_a_depart", "kind": &"town", "label": "城邦A·晨风哨站", "bg": "bg_town_a",
				"supplies": 0, "town_id": &"city_a", "departure": true,
				"omen": "整备出发：检查补给与委托"},
			{"id": &"forest_patrol_1", "kind": &"battle", "label": "林间小径·巡逻", "bg": "bg_forest_1",
				"supplies": 1, "encounter_id": &"goblin_patrol",
				"omen": "林间有哥布林巡逻的足迹"},
			{"id": &"crossroad_clearing", "kind": &"crossroad", "label": "岔路空地·洞穴支线", "bg": "bg_crossroad",
				"supplies": 1,
				"side_branch": {"id": &"cave_detour", "label": "洞穴支线", "bg": "bg_cave",
					"preview_bg": "bg_cave", "locked": true, "unlock_hint": "洞穴支线尚未开放（数据预留）"},
				"omen": "岔路深处有洞穴入口（支线暂锁）"},
			{"id": &"forest_ambush_2", "kind": &"battle", "label": "林间小径·游袭", "bg": "bg_forest_2",
				"supplies": 1, "encounter_id": &"crag_skirmishers",
				"omen": "崖径斥候在林间游走"},
			{"id": &"city_b_arrive", "kind": &"town", "label": "城邦B·灰岩城", "bg": "bg_town_b",
				"supplies": 0, "town_id": &"city_b", "arrival": true,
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
			d["type"] = str(d.get("type", d.get("kind", "")))
			d["bg_key"] = str(d.get("bg_key", d.get("bg", "")))
			d["supplies_cost"] = int(d.get("supplies_cost", d.get("supplies", 0)))
			out.append(d)
	return out


## ---------- R-01: canonical node field accessors (legacy-key tolerant) ----------


static func node_id(node: Dictionary) -> StringName:
	return StringName(str(node.get("id", "")))


static func node_type(node: Dictionary) -> StringName:
	return StringName(str(node.get("type", node.get("kind", ""))))


static func node_bg_key(node: Dictionary) -> String:
	return str(node.get("bg_key", node.get("bg", "")))


## Pure validation used by headless gate tests; returns &"" on success.
static func validate(route_id: StringName) -> StringName:
	if not is_valid_route(route_id):
		return &"unknown_route"
	var tpl := get_template(route_id)
	if str(tpl.get("id", "")) != String(route_id):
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
	return &""


## V4-13: intercity line validation — town endpoints, per-node bg/supplies and
## encounter ids are checked; the reserved side_branch stays data-only.
static func _validate_intercity(tpl: Dictionary) -> StringName:
	var nodes: Array = tpl.get("nodes", [])
	if nodes.size() < 3:
		return &"invalid_intercity_node_count"
	for node in nodes:
		if not (node is Dictionary):
			return &"invalid_node_entry"
		var d := node as Dictionary
		var kind := StringName(str(d.get("kind", "")))
		if str(d.get("id", "")).is_empty():
			return &"invalid_node_id"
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
		if d.has("side_branch") and not (d["side_branch"] is Dictionary):
			return &"invalid_side_branch"
	var first := nodes[0] as Dictionary
	var last := nodes[nodes.size() - 1] as Dictionary
	if StringName(str(first.get("kind", ""))) != &"town" or not is_valid_town(StringName(str(first.get("town_id", "")))):
		return &"intercity_missing_departure_town"
	if StringName(str(last.get("kind", ""))) != &"town" or not is_valid_town(StringName(str(last.get("town_id", "")))):
		return &"intercity_missing_arrival_town"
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


## R-01: per-node supply toll (0 for town endpoints; forest/crossroad nodes cost
## supplies). Reads the canonical supplies_cost first, legacy supplies second.
static func node_supplies_cost(node: Dictionary) -> int:
	return maxi(0, int(node.get("supplies_cost", node.get("supplies", 0))))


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
