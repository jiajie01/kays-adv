class_name FacilitySystem
extends RefCounted

## O-04: pure facility upgrade logic. Levels live in the Meta progression field
## `CycleStateData.building_levels` (default 1 = baseline, max 3) and persist
## across cycles. Effects feed camp rest, quest rewards and party attack.

const MAX_LEVEL: int = 3
const FACILITY_ORDER: Array[StringName] = [&"sanitarium", &"guild_board", &"forge"]
const DEFINITIONS: Dictionary = {
	&"sanitarium": {
		"name": "疗养院",
		"desc": "营地回血 +5% / 级，降压 +5 / 级",
		"base_cost": 80,
	},
	&"guild_board": {
		"name": "委托板",
		"desc": "委托金币奖励 +10% / 级",
		"base_cost": 100,
	},
	&"forge": {
		"name": "锻造坊",
		"desc": "全队攻击力 +1 / 级",
		"base_cost": 120,
	},
}


static func get_definition(facility_id: StringName) -> Dictionary:
	return DEFINITIONS.get(facility_id, {})


static func get_level(state: CycleStateData, facility_id: StringName) -> int:
	if state == null or not DEFINITIONS.has(facility_id):
		return 1
	if not (state.building_levels is Dictionary):
		return 1
	var raw = state.building_levels.get(String(facility_id), 1)
	return clampi(int(raw), 1, MAX_LEVEL)


## Cost to upgrade from the current level to the next; -1 when maxed/unknown.
static func get_upgrade_cost(state: CycleStateData, facility_id: StringName) -> int:
	if not DEFINITIONS.has(facility_id):
		return -1
	var level := get_level(state, facility_id)
	if level >= MAX_LEVEL:
		return -1
	return int(DEFINITIONS[facility_id]["base_cost"]) * level


static func can_upgrade(state: CycleStateData, facility_id: StringName) -> bool:
	var cost := get_upgrade_cost(state, facility_id)
	return state != null and cost > 0 and state.gold >= cost


static func upgrade(state: CycleStateData, facility_id: StringName) -> bool:
	if not can_upgrade(state, facility_id):
		return false
	var cost := get_upgrade_cost(state, facility_id)
	var level := get_level(state, facility_id)
	state.gold -= cost
	if not (state.building_levels is Dictionary):
		state.building_levels = {}
	state.building_levels[String(facility_id)] = level + 1
	return true


## Aggregated bonuses derived from the current facility levels.
## Level 1 of every facility is the neutral baseline.
static func get_effects(state: CycleStateData) -> Dictionary:
	var san_bonus := maxi(0, get_level(state, &"sanitarium") - 1)
	var guild_bonus := maxi(0, get_level(state, &"guild_board") - 1)
	var forge_bonus := maxi(0, get_level(state, &"forge") - 1)
	return {
		"sanitarium_bonus_levels": san_bonus,
		"guild_board_bonus_levels": guild_bonus,
		"forge_bonus_levels": forge_bonus,
		"camp_heal_bonus": 0.05 * float(san_bonus),
		"camp_stress_bonus": 5 * san_bonus,
		"quest_gold_mult": 1.0 + 0.10 * float(guild_bonus),
		"forge_atk_bonus": forge_bonus,
	}


static func get_quest_gold_mult(state: CycleStateData) -> float:
	return float(get_effects(state)["quest_gold_mult"])


static func describe_bonus(facility_id: StringName, level: int) -> String:
	var bonus := maxi(0, level - 1)
	match facility_id:
		&"sanitarium":
			return "营地回血 +%d%% / 降压 +%d" % [bonus * 5, bonus * 5]
		&"guild_board":
			return "委托金币 +%d%%" % (bonus * 10)
		&"forge":
			return "全队攻击 +%d" % bonus
	return ""
