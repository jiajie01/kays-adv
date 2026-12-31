class_name CampResolver
extends RefCounted

## Pure camp rest resolution (heal, stress relief, companion dialogue).

const SUPPLY_COST: int = 1
const HEAL_RATIO: float = 0.25
const STRESS_RELIEF: int = 20
const MAX_STRESS: int = 100

const DIALOGUES: PackedStringArray = [
	"「火光还亮着，就还没到认输的时候。」——队员整理着绷带，彼此确认了下一步的路线。",
	"「先睡一会儿吧，明天的委托不会等我们。」——营地安静下来，只有柴火偶尔爆出一声轻响。",
	"「这次别再被拉到前排了。」——有人笑着把备用钩锁递了过来，紧绷的气氛松了一点。",
]


func can_camp(node_kind: StringName) -> bool:
	return node_kind == &"camp"


func resolve_rest(
	roster: Array[Dictionary],
	supplies: int,
	rng: RandomNumberGenerator = null,
	bonuses: Dictionary = {}
) -> Dictionary:
	if supplies < SUPPLY_COST:
		return {
			"ok": false,
			"reason": &"insufficient_supplies",
			"supplies_left": supplies,
			"days_spent": 0,
			"results": [],
			"dialogue": "",
		}
	if rng == null:
		rng = RandomNumberGenerator.new()
	var heal_ratio := maxf(0.0, HEAL_RATIO + float(bonuses.get("camp_heal_bonus", 0.0)))
	var stress_relief := maxi(0, STRESS_RELIEF + int(bonuses.get("camp_stress_bonus", 0)))
	# V3-06: sanitarium Lv3 deep therapy trims a fraction of remaining stress.
	# Defaults to 0 so Lv1/Lv2 heal and stress relief stay exact.
	var deep_pct := clampf(float(bonuses.get("camp_deep_stress_relief_pct", 0.0)), 0.0, 1.0)

	var results: Array[Dictionary] = []
	for unit in roster:
		if typeof(unit) != TYPE_DICTIONARY:
			continue
		var max_hp := int(unit.get("max_hp", 1))
		var before_hp := int(unit.get("hp", 0))
		var before_stress := int(unit.get("stress", 0))
		var healed_hp := mini(max_hp, before_hp + maxi(1, int(round(max_hp * heal_ratio))))
		var after_flat_stress := clampi(before_stress - stress_relief, 0, MAX_STRESS)
		var deep_relief := int(floor(float(after_flat_stress) * deep_pct))
		var next_stress := maxi(0, after_flat_stress - deep_relief)
		unit["hp"] = healed_hp
		unit["stress"] = next_stress
		# V4-01: rest clears Mingyue's temporary weak / apology state (Cycle Local only).
		var cleared_tide_weak := false
		if int(unit.get("tide_weak_rounds", 0)) > 0 or bool(unit.get("tide_apology_state", false)):
			TideResonanceSystem.clear_weak_state(unit)
			cleared_tide_weak = true
		results.append({
			"unit_id": StringName(str(unit.get("id", ""))),
			"hp_gain": healed_hp - before_hp,
			"stress_relief": before_stress - next_stress,
			"deep_stress_relief": deep_relief,
			"tide_weak_cleared": cleared_tide_weak,
			"hp": healed_hp,
			"stress": next_stress,
		})

	var dialogue := DIALOGUES[rng.randi_range(0, DIALOGUES.size() - 1)]
	return {
		"ok": true,
		"reason": &"",
		"supplies_left": supplies - SUPPLY_COST,
		"days_spent": 1,
		"results": results,
		"dialogue": dialogue,
	}
