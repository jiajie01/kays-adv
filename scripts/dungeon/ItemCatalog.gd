class_name ItemCatalog
extends RefCounted

## V4-08: minimal item/relic catalog (pure logic; no combat math, no UI).
## Consumables live in the Cycle Local session inventory; relics live in the
## cross-cycle Meta array CycleStateData.carried_item_ids.

const ITEM_ORDER: PackedStringArray = [
	&"healing_draught", &"calm_incense", &"abyss_amulet"
]
const ITEMS: Dictionary = {
	&"healing_draught": {
		"id": &"healing_draught",
		"name": "补给药",
		"kind": &"consumable",
		"heal_ratio": 0.30,
		"description": "全队回复 30% 最大 HP，可救回倒地队员",
	},
	&"calm_incense": {
		"id": &"calm_incense",
		"name": "降压香",
		"kind": &"consumable",
		"stress_relief": 25,
		"description": "全队降低 25 压力",
	},
	&"abyss_amulet": {
		"id": &"abyss_amulet",
		"name": "深渊护符",
		"kind": &"relic",
		"shrine_heal_bonus": 0.10,
		"description": "跨轮回遗物：战前恢复点额外回复 10% 最大 HP",
	},
}
const RELIC_SHRINE_BONUS: float = 0.10


static func is_valid_item(item_id: StringName) -> bool:
	return ITEMS.has(item_id)


static func get_definition(item_id: StringName) -> Dictionary:
	if not ITEMS.has(item_id):
		return {}
	return (ITEMS[item_id] as Dictionary).duplicate(true)


static func item_name(item_id: StringName) -> String:
	var def := get_definition(item_id)
	return str(def.get("name", str(item_id)))


static func is_consumable(item_id: StringName) -> bool:
	var def := get_definition(item_id)
	return StringName(str(def.get("kind", ""))) == &"consumable"


static func is_relic(item_id: StringName) -> bool:
	var def := get_definition(item_id)
	return StringName(str(def.get("kind", ""))) == &"relic"


## Meta passive read from the cross-cycle carried_item_ids array.
static func shrine_bonuses(state: CycleStateData) -> Dictionary:
	if state != null and state.carried_item_ids.has(&"abyss_amulet"):
		return {"shrine_heal_bonus": RELIC_SHRINE_BONUS}
	return {"shrine_heal_bonus": 0.0}


## Pure consumable application: mutates roster dictionaries in place (same
## convention as CampResolver.resolve_rest) and returns per-unit deltas.
static func apply_consumable(item_id: StringName, roster: Array[Dictionary]) -> Dictionary:
	if not is_consumable(item_id):
		return {"ok": false, "reason": &"invalid_consumable", "results": []}
	var def := get_definition(item_id)
	var results: Array[Dictionary] = []
	for unit in roster:
		if typeof(unit) != TYPE_DICTIONARY:
			continue
		var max_hp := maxi(1, int(unit.get("max_hp", 1)))
		var before_hp := int(unit.get("hp", 0))
		var before_stress := int(unit.get("stress", 0))
		var after_hp := before_hp
		var after_stress := before_stress
		if def.has("heal_ratio"):
			var heal_amount := maxi(1, int(round(float(max_hp) * float(def["heal_ratio"]))))
			after_hp = mini(max_hp, before_hp + heal_amount)
		if def.has("stress_relief"):
			after_stress = clampi(before_stress - int(def["stress_relief"]), 0, CampResolver.MAX_STRESS)
		unit["hp"] = after_hp
		unit["stress"] = after_stress
		results.append({
			"unit_id": StringName(str(unit.get("id", ""))),
			"hp_gain": after_hp - before_hp,
			"stress_relief": before_stress - after_stress,
			"hp": after_hp,
			"stress": after_stress,
		})
	return {"ok": true, "reason": &"", "results": results}
