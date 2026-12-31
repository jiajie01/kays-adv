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

## V4-16: town-specific market offers (Cycle Local gold/supply/roster effects only;
## never mixed into ITEMS / ITEM_ORDER or Meta carried_item_ids).
const MARKET_STOCK: Dictionary = {
	&"city_a": [
		{
			"id": &"pack_rations",
			"name": "便携干粮",
			"short_name": "便携干粮",
			"short_effect": "粮+2",
			"kind": &"market_service",
			"price": 20,
			"limit_per_cycle": 3,
			"supplies_bonus": 2,
			"heal_ratio": 0.0,
			"stress_relief": 0,
			"clear_weak": false,
			"description": "便携干粮包：队伍补给 +2，适合城邦A出发前的基础补给整备。",
		},
		{
			"id": &"field_bandage",
			"name": "战地包扎",
			"short_name": "战地包扎",
			"short_effect": "回15%",
			"kind": &"market_service",
			"price": 25,
			"limit_per_cycle": 2,
			"supplies_bonus": 0,
			"heal_ratio": 0.15,
			"stress_relief": 0,
			"clear_weak": false,
			"description": "战地包扎：全队回复 15% 最大 HP（不低于 1 点，封顶最大 HP）。",
		},
	],
	&"city_b": [
		{
			"id": &"merchant_rations",
			"name": "灰岩商队口粮包",
			"short_name": "商队口粮",
			"short_effect": "粮+4",
			"kind": &"market_service",
			"price": 30,
			"limit_per_cycle": 2,
			"supplies_bonus": 4,
			"heal_ratio": 0.0,
			"stress_relief": 0,
			"clear_weak": false,
			"description": "灰岩商队口粮包：队伍补给 +4，商贸城邦的大宗补给价。",
		},
		{
			"id": &"calm_draught_pack",
			"name": "清心薰香礼盒",
			"short_name": "清心薰香",
			"short_effect": "压30回10%",
			"kind": &"market_service",
			"price": 40,
			"limit_per_cycle": 2,
			"supplies_bonus": 0,
			"heal_ratio": 0.10,
			"stress_relief": 30,
			"stress_delta": -30,
			"clear_weak": false,
			"description": "清心薰香礼盒：全队压力 -30 并回复 10% 最大 HP。",
		},
		{
			"id": &"banquet_service",
			"name": "灰岩城宴会整备",
			"short_name": "城邦宴会",
			"short_effect": "回25%清弱",
			"kind": &"market_service",
			"price": 60,
			"limit_per_cycle": 1,
			"supplies_bonus": 0,
			"heal_ratio": 0.25,
			"stress_relief": 20,
			"stress_delta": -20,
			"clear_weak": true,
			"description": "灰岩城宴会整备：全队回复 25% 最大 HP、压力 -20，并清除溟月示弱/临时弱态。",
		},
		{
			"id": &"starlit_charm",
			"name": "星砂护符",
			"short_name": "星砂护符",
			"short_effect": "回30%",
			"kind": &"market_service",
			"price": 120,
			"limit_per_cycle": 1,
			"supplies_bonus": 0,
			"heal_ratio": 0.30,
			"stress_relief": 0,
			"clear_weak": false,
			"description": "星砂护符（稀有整备服务）：购买时立即为全队回复 30% 最大 HP；效果当场结算，不写入跨轮回 Meta 遗物栏。",
		},
	],
}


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


## ---------- V4-16: town market pure helpers ----------


static func market_stock_for(town_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not MARKET_STOCK.has(town_id):
		return out
	for offer_var in (MARKET_STOCK[town_id] as Array):
		if offer_var is Dictionary:
			out.append((offer_var as Dictionary).duplicate(true))
	return out


static func market_item_def(offer_id: StringName) -> Dictionary:
	var found := _find_market_offer(offer_id)
	return found.duplicate(true) if not found.is_empty() else {}


static func market_remaining(offer_id: StringName, session) -> int:
	var def := _find_market_offer(offer_id)
	if def.is_empty():
		return 0
	var limit := maxi(0, int(def.get("limit_per_cycle", 0)))
	if session == null:
		return limit
	var bought := 0
	if session.has_method("market_bought_count"):
		bought = int(session.call("market_bought_count", offer_id))
	return maxi(0, limit - bought)


static func buy_market_offer(offer_id: StringName, expected_town: StringName, session, st: CycleStateData) -> Dictionary:
	if session == null:
		return {"ok": false, "reason": &"null_session"}
	if st == null:
		return {"ok": false, "reason": &"null_state"}
	if expected_town == &"" or StringName(str(session.current_town_id)) != expected_town:
		return {"ok": false, "reason": &"wrong_town"}
	var global_def := _find_market_offer(offer_id)
	if global_def.is_empty():
		return {"ok": false, "reason": &"unknown_offer"}
	var def := _find_town_market_offer(offer_id, expected_town)
	if def.is_empty():
		return {"ok": false, "reason": &"offer_not_in_town"}
	var price := maxi(0, int(def.get("price", 0)))
	var limit := maxi(0, int(def.get("limit_per_cycle", 0)))
	var bought := int(session.market_bought_count(offer_id))
	if bought >= limit:
		return {"ok": false, "reason": &"purchase_limit_reached"}
	if int(st.gold) < price:
		return {"ok": false, "reason": &"insufficient_gold"}

	st.gold = int(st.gold) - price
	var key := str(offer_id)
	session.market_purchases[key] = bought + 1
	var supplies_bonus := maxi(0, int(def.get("supplies_bonus", 0)))
	if supplies_bonus > 0:
		session.set_supplies(int(session.get_supplies()) + supplies_bonus)

	var heal_ratio := clampf(float(def.get("heal_ratio", 0.0)), 0.0, 1.0)
	var stress_relief := int(def.get("stress_relief", 0))
	if not def.has("stress_relief") and def.has("stress_delta"):
		stress_relief = -int(def["stress_delta"])
	var clear_weak := bool(def.get("clear_weak", false))
	for unit in session.roster:
		if typeof(unit) != TYPE_DICTIONARY:
			continue
		var max_hp := maxi(1, int(unit.get("max_hp", 1)))
		var before_hp := int(unit.get("hp", 0))
		if heal_ratio > 0.0:
			var heal_amount := maxi(1, int(round(float(max_hp) * heal_ratio)))
			unit["hp"] = clampi(before_hp + heal_amount, 0, max_hp)
		if stress_relief != 0:
			var before_stress := int(unit.get("stress", 0))
			unit["stress"] = clampi(before_stress - stress_relief, 0, CampResolver.MAX_STRESS)
		if clear_weak:
			TideResonanceSystem.clear_weak_state(unit)

	return {
		"ok": true,
		"offer_id": offer_id,
		"town_id": expected_town,
		"price": price,
		"bought": bought + 1,
		"remaining": maxi(0, limit - bought - 1),
		"message": "%s（-%d 金，补给+%d，剩余可购 %d）" % [
			str(def.get("name", offer_id)), price, supplies_bonus, maxi(0, limit - bought - 1)
		],
	}


static func _find_market_offer(offer_id: StringName) -> Dictionary:
	for town_key in MARKET_STOCK.keys():
		var found := _find_town_market_offer(offer_id, StringName(str(town_key)))
		if not found.is_empty():
			return found
	return {}


static func _find_town_market_offer(offer_id: StringName, town_id: StringName) -> Dictionary:
	if not MARKET_STOCK.has(town_id):
		return {}
	for offer_var in (MARKET_STOCK[town_id] as Array):
		if offer_var is Dictionary and StringName(str((offer_var as Dictionary).get("id", ""))) == offer_id:
			return offer_var as Dictionary
	return {}
