class_name RouteTemplates
extends RefCounted

## V4-08: pure dungeon route templates (no UI, no combat math).
## All routes place the one-time pre-boss restoration shrine before the boss node
## so balance risk #1 (no mid-run recovery) is addressed consistently.

const ROUTE_ORDER: PackedStringArray = [
	&"standard_patrol", &"ruin_survey", &"abyss_ascent"
]
const NODE_KINDS: PackedStringArray = [
	&"battle", &"camp", &"treasure", &"shrine", &"boss", &"exit"
]
const SHRINE_NODE_INDEX: int = 4
const BOSS_NODE_INDEX: int = 5
const EXIT_NODE_INDEX: int = 6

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


static func nodes_for(route_id: StringName) -> Array[Dictionary]:
	var tpl := get_template(route_id)
	if tpl.is_empty():
		return []
	var out: Array[Dictionary] = []
	for node in tpl.get("nodes", []):
		if node is Dictionary:
			out.append((node as Dictionary).duplicate(true))
	return out


## Pure validation used by headless gate tests; returns &"" on success.
static func validate(route_id: StringName) -> StringName:
	if not is_valid_route(route_id):
		return &"unknown_route"
	var tpl := get_template(route_id)
	if str(tpl.get("id", "")) != String(route_id):
		return &"route_id_mismatch"
	if str(tpl.get("name", "")).is_empty() or str(tpl.get("description", "")).is_empty():
		return &"missing_route_text"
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
