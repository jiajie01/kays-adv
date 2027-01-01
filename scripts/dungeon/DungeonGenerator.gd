class_name DungeonGenerator
extends RefCounted

## V4-33: seeded dungeon map variants on top of RouteTemplates.
## Keeps the canonical skeleton (node count, kinds, encounters, items,
## supplies costs and the pre-boss shrine / boss / exit anchors) intact so
## balance and all existing contracts stay stable. Only the middle-leg
## scenery (bg / bg_key), place names and atmospheric omens vary per seed.
## seed == 0 or the fixed intercity route returns the exact template baseline.

const SEED_FIELD: String = "map_seed"
const BG_POOL: PackedStringArray = [
	&"bg_forest_1", &"bg_forest_2", &"bg_crossroad", &"bg_cave",
	&"bg_forest_3", &"bg_forest_4", &"bg_ruins_1", &"bg_ruins_2",
	&"bg_cave_2", &"bg_swamp_1",
]
const LABEL_POOLS: Dictionary = {
	1: ["林径·歇脚", "古井·扎营", "苔坡·整备", "树影·篝火"],
	2: ["雾谷·伏击", "断桥·截击", "碑林·遭遇", "荆径·巡哨"],
	3: ["密室·补给", "石龛·遗物", "旧仓·藏物", "枯井·拾遗"],
}
const OMEN_POOLS: Dictionary = {
	1: [
		"树影低垂，尚可在火边喘口气。",
		"潮湿石井旁留着旧营地余温。",
		"苔坡背风，适合短暂整备。",
		"藤蔓间透出暗淡的提灯光。",
	],
	2: [
		"浓雾深处传来枝叶折断声。",
		"断桥下的暗影似乎在移动。",
		"风化石碑后掠过一道黑影。",
		"荆棘丛里闪过数点幽黄目光。",
	],
	3: [
		"塌半的石室里仍有可用的干粮。",
		"苔痕斑驳的小龛藏着旧日遗物。",
		"废弃木箱未被搜刮干净。",
		"枯井底部泛着微弱金属光泽。",
	],
}


## Pure, deterministic (route_id, seed) -> node list. Never mutates TEMPLATES.
static func generate(route_id: StringName, seed: int = 0) -> Array[Dictionary]:
	var nodes := RouteTemplates.nodes_for(route_id)
	var clean_seed := maxi(0, seed)
	if clean_seed == 0 or not is_randomized_route(route_id):
		return nodes
	if nodes.size() <= RouteTemplates.SHRINE_NODE_INDEX:
		return nodes
	var rng := RandomNumberGenerator.new()
	rng.seed = clean_seed
	for i in range(1, RouteTemplates.SHRINE_NODE_INDEX):
		var node: Dictionary = nodes[i]
		var bg := str(BG_POOL[rng.randi_range(0, BG_POOL.size() - 1)])
		# R-01 keeps bg_key mirrored to legacy bg for every node.
		node["bg"] = bg
		node["bg_key"] = bg
		var labels: Array = LABEL_POOLS.get(i, [])
		if not labels.is_empty():
			node["label"] = labels[rng.randi_range(0, labels.size() - 1)]
		var omens: Array = OMEN_POOLS.get(i, [])
		if not omens.is_empty():
			node["omen"] = omens[rng.randi_range(0, omens.size() - 1)]
		nodes[i] = node
	if not nodes.is_empty():
		nodes[0][SEED_FIELD] = clean_seed
	return nodes


## Only the three 7-node expedition routes are randomized; twin_city_road is a
## fixed intercity mainline whose cave splice relies on stable node indices.
static func is_randomized_route(route_id: StringName) -> bool:
	if not RouteTemplates.is_valid_route(route_id):
		return false
	var tpl := RouteTemplates.get_template(route_id)
	return StringName(str(tpl.get("structure", ""))) != &"intercity"


## Recover the seed carried by a generated node list (0 for legacy templates).
static func seed_from_nodes(nodes: Array[Dictionary]) -> int:
	if nodes.is_empty():
		return 0
	return maxi(0, int(nodes[0].get(SEED_FIELD, 0)))


## All scenery keys emitted by generate(); used by tests and asset checks.
static func valid_bg_keys() -> Array[StringName]:
	var out: Array[StringName] = []
	for key in BG_POOL:
		out.append(StringName(key))
	return out
