class_name FacilitySystem
extends RefCounted

## O-04: pure facility upgrade logic. Levels live in the Meta progression field
## `CycleStateData.building_levels` (default 1 = baseline, max 3) and persist
## across cycles. Effects feed camp rest, quest rewards and party attack.

const MAX_LEVEL: int = 3
const FACILITY_ORDER: Array[StringName] = [&"sanitarium", &"guild_board", &"forge"]
## V3-06: cycle inheritance curve — 50% baseline reputation value is inherited as
## legacy tokens (20 converted reputation = 1 token); guild_board Lv2/Lv3 raises
## inheritance rate to 55% / 60% without altering locked quest gold multipliers.
## V4-10 (O-05): converted reputation that does not yet fill a token is carried in
## CycleStateData.legacy_progress (0..19) across cycles, so partial progress
## accumulates into the next token instead of being discarded every cycle.
const LEGACY_BASE_INHERIT_RATE: float = 0.5
const LEGACY_GUILD_STEP_RATE: float = 0.05
const LEGACY_REP_PER_TOKEN: int = 20
## V3-06: sanitarium Lv3 deep stress relief (% of remaining stress after base relief).
const SANITARIUM_DEEP_STRESS_STEP: float = 0.10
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
		"camp_deep_stress_relief_pct": SANITARIUM_DEEP_STRESS_STEP * float(maxi(0, get_level(state, &"sanitarium") - 2)),
		"legacy_inherit_rate": LEGACY_BASE_INHERIT_RATE + LEGACY_GUILD_STEP_RATE * float(guild_bonus),
	}


## V3-06: pure reputation -> legacy inheritance projection (does not mutate state).
## V4-10 (O-05): includes the cumulative-progress ledger — `progress_before` is the
## carried remainder, `progress_total` = carried + this cycle's converted reputation,
## `legacy_gain` = whole tokens realized now and `progress_after` = the remainder
## kept for the next cycles (0..LEGACY_REP_PER_TOKEN-1).
static func compute_reputation_inheritance(state: CycleStateData) -> Dictionary:
	var rep := maxi(0, state.reputation) if state != null else 0
	var rate := float(get_effects(state).get("legacy_inherit_rate", LEGACY_BASE_INHERIT_RATE))
	var converted := int(floor(float(rep) * rate))
	var carried := clampi(int(state.legacy_progress), 0, LEGACY_REP_PER_TOKEN - 1) if state != null else 0
	var total := carried + converted
	var tokens := int(total / LEGACY_REP_PER_TOKEN)
	var leftover := total - tokens * LEGACY_REP_PER_TOKEN
	var current_tokens := maxi(0, int(state.legacy_tokens)) if state != null else 0
	return {
		"reputation": rep,
		"rate": rate,
		"inherited_reputation": converted,
		"legacy_gain": tokens,
		"progress_before": carried,
		"progress_total": total,
		"progress_after": leftover,
		"tokens_before": current_tokens,
		"tokens_after": current_tokens + tokens,
		"rep_per_token": LEGACY_REP_PER_TOKEN,
	}


## Realizes cycle-end reputation into permanent legacy_tokens before cycle reset.
## V4-10 (O-05): also persists the leftover progress for the next cycle.
static func settle_reputation_inheritance(state: CycleStateData) -> int:
	if state == null:
		return 0
	var plan := compute_reputation_inheritance(state)
	var gain := int(plan["legacy_gain"])
	state.legacy_tokens = maxi(0, state.legacy_tokens + gain)
	state.legacy_progress = int(plan["progress_after"])
	state.reputation = 0
	return gain


static func get_quest_gold_mult(state: CycleStateData) -> float:
	return float(get_effects(state)["quest_gold_mult"])


static func describe_bonus(facility_id: StringName, level: int) -> String:
	var bonus := maxi(0, level - 1)
	match facility_id:
		&"sanitarium":
			var extra := " / 深度降压+%d%%" % int(round(SANITARIUM_DEEP_STRESS_STEP * 100.0)) if level >= 3 else ""
			return "营地回血 +%d%% / 降压 +%d%s" % [bonus * 5, bonus * 5, extra]
		&"guild_board":
			var rate := LEGACY_BASE_INHERIT_RATE + LEGACY_GUILD_STEP_RATE * float(bonus)
			return "委托金币 +%d%% / 声望继承 %d%%" % [bonus * 10, int(round(rate * 100.0))]
		&"forge":
			return "全队攻击 +%d" % bonus
	return ""
