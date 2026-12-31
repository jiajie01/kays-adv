class_name CampResolver
extends RefCounted

## Pure camp rest resolution (heal, stress relief, companion dialogue).

const SUPPLY_COST: int = 1
const HEAL_RATIO: float = 0.25
const STRESS_RELIEF: int = 20
const MAX_STRESS: int = 100
## V4-08: one-time pre-boss restoration shrine (no supply / no day cost).
const PRE_BOSS_HEAL_RATIO: float = 0.30
const PRE_BOSS_STRESS_RELIEF: int = 20

const DIALOGUES: PackedStringArray = [
	"「火光还亮着，就还没到认输的时候。」——队员整理着绷带，彼此确认了下一步的路线。",
	"「先睡一会儿吧，明天的委托不会等我们。」——营地安静下来，只有柴火偶尔爆出一声轻响。",
	"「这次别再被拉到前排了。」——有人笑着把备用钩锁递了过来，紧绷的气氛松了一点。",
]

## V4-06: dialogue perspective by party size (pure logic, deterministic with injected rng).
const DIALOGUE_MODE_SOLO: StringName = &"solo"
const DIALOGUE_MODE_DUO: StringName = &"duo"
const DIALOGUE_MODE_SQUAD: StringName = &"squad"

const SOLO_DIALOGUES: PackedStringArray = [
	"「只有我也得把火守旺。」——凯把明天的路线重新刻在灰烬里，营地安静得只剩柴火爆响。",
	"「……还活着，就还赶得上。」——凯独自绕紧绷带，把最后一口热汤留给明天的自己。",
	"「等这趟回去，得给据点带回点像样的消息。」——凯望着半张地图，夜色里只有自己的呼吸。",
]
const DUO_DIALOGUES: PackedStringArray = [
	"「前排照旧交给我。」凯拨开炭火，溟月把汤勺搁在锅沿：「那我把潮汐留在你身后，别硬撑。」",
	"「火别压太暗，我看不清你的节拍。」溟月添了根柴，凯低声应道：「那你先顾好白饭。」",
	"「要是真撞上守望者……」凯没说完，溟月接上：「一起把它的拍子打断就是了。」",
]
const SQUAD_DIALOGUES: PackedStringArray = [
	"火光围成一圈，前排核对盾面、后排校准共鸣；没人多说漂亮话，却都记住了彼此站的位置。",
	"「轮流守夜，谁也别想一个人扛完。」——小队把补给摊在火边，按明天的路线分好份。",
	"「听我数拍，一起上。」——柴火噼啪作响，小队把各自的手势对了一遍。",
]

## V4-06: camp situational hint priority (boss > crisis evolution > quest completion > urgent > calm).
const HINT_BOSS: String = "战前提示｜终末守望者已在深处苏醒，营火之后便是决定本轮轮回的一战。"
const HINT_EVOLVED: String = "危机演化｜%s 已接替失效的委托，压力比先前更重。"
const HINT_COMPLETED: String = "委托达成｜%s 已结案，趁火光还在把气息稳住。"
const HINT_URGENT: String = "时限告急｜%s 仅剩 %d 日，休整前先想清路线。"
const HINT_CALM: String = "形势平稳｜火光尚暖，暂无迫近的危机。"


func can_camp(node_kind: StringName) -> bool:
	return node_kind == &"camp"


## V4-08: the pre-boss shrine is a distinct node kind from the supply-based camp.
static func can_use_shrine(node_kind: StringName) -> bool:
	return node_kind == &"shrine"


## V4-08: pure pre-boss recovery. Unlike rest, it consumes no supplies or days,
## heals a fixed share of max_hp (including reviving downed 0 HP members),
## relieves stress and clears temporary tide weak/apology states.
static func resolve_pre_boss_recovery(
	roster: Array[Dictionary],
	bonuses: Dictionary = {}
) -> Dictionary:
	var heal_ratio := maxf(0.0, PRE_BOSS_HEAL_RATIO + float(bonuses.get("shrine_heal_bonus", 0.0)))
	var stress_relief := maxi(0, PRE_BOSS_STRESS_RELIEF + int(bonuses.get("shrine_stress_bonus", 0)))
	var results: Array[Dictionary] = []
	for unit in roster:
		if typeof(unit) != TYPE_DICTIONARY:
			continue
		var max_hp := maxi(1, int(unit.get("max_hp", 1)))
		var before_hp := int(unit.get("hp", 0))
		var before_stress := int(unit.get("stress", 0))
		var healed_hp := mini(max_hp, before_hp + maxi(1, int(round(max_hp * heal_ratio))))
		var next_stress := clampi(before_stress - stress_relief, 0, MAX_STRESS)
		unit["hp"] = healed_hp
		unit["stress"] = next_stress
		var cleared_tide_weak := false
		if int(unit.get("tide_weak_rounds", 0)) > 0 or bool(unit.get("tide_apology_state", false)):
			TideResonanceSystem.clear_weak_state(unit)
			cleared_tide_weak = true
		results.append({
			"unit_id": StringName(str(unit.get("id", ""))),
			"hp_gain": healed_hp - before_hp,
			"stress_relief": before_stress - next_stress,
			"tide_weak_cleared": cleared_tide_weak,
			"hp": healed_hp,
			"stress": next_stress,
		})
	return {"ok": true, "heal_ratio": heal_ratio, "results": results}


## V4-06: classify camp dialogue perspective by current party size.
static func dialogue_mode(roster: Array) -> StringName:
	if roster.size() <= 1:
		return DIALOGUE_MODE_SOLO
	if roster.size() == 2:
		return DIALOGUE_MODE_DUO
	return DIALOGUE_MODE_SQUAD


static func dialogue_mode_label(mode: StringName) -> String:
	match mode:
		DIALOGUE_MODE_SOLO:
			return "单人独白"
		DIALOGUE_MODE_DUO:
			return "双人互动"
		DIALOGUE_MODE_SQUAD:
			return "小队闲谈"
	return "营地独白"


static func dialogue_pool(roster: Array) -> PackedStringArray:
	match dialogue_mode(roster):
		DIALOGUE_MODE_SOLO:
			return SOLO_DIALOGUES
		DIALOGUE_MODE_DUO:
			return DUO_DIALOGUES
		DIALOGUE_MODE_SQUAD:
			return SQUAD_DIALOGUES
	return DIALOGUES


static func _is_tide_sorceress(unit: Dictionary) -> bool:
	if StringName(str(unit.get("id", ""))) == &"hero_2":
		return true
	return StringName(str(unit.get("role", ""))) == &"tide_sorceress"


## V4-06: role-aware follow-up lines (Mingyue supply reactions and solo protagonist lines).
static func role_lines(roster: Array, supplies_left: int) -> Array[String]:
	var lines: Array[String] = []
	var has_tide := false
	var count := 0
	for item in roster:
		if not (item is Dictionary):
			continue
		count += 1
		if _is_tide_sorceress(item as Dictionary):
			has_tide = true
	if has_tide:
		if supplies_left >= 3:
			lines.append("溟月：「收到，共鸣频道已经对齐啦～」")
		elif supplies_left <= 1:
			lines.append("溟月：「对不起，白饭不够，潮汐要散掉啦……」")
		else:
			lines.append("溟月：「白饭还够撑一阵，我把潮汐调稳些。」")
	elif count <= 1:
		if supplies_left <= 1:
			lines.append("凯：「白饭见底了……明天的路得省着点走。」")
		elif supplies_left >= 3:
			lines.append("凯：「补给还稳，今晚可以多看一页地图。」")
	elif count >= 2:
		lines.append("同伴：「火还亮着，明天的路线就还走得通。」")
	return lines


## V4-06: short situational camp hint from structured state collected by the UI layer.
static func context_hint(context: Dictionary) -> String:
	if bool(context.get("boss_pending", false)):
		return HINT_BOSS
	var evolved := str(context.get("evolved_title", ""))
	if not evolved.is_empty():
		return HINT_EVOLVED % evolved
	var completed := str(context.get("completed_title", ""))
	if not completed.is_empty():
		return HINT_COMPLETED % completed
	var urgent := str(context.get("urgent_title", ""))
	if not urgent.is_empty():
		return HINT_URGENT % [urgent, maxi(0, int(context.get("urgent_days_left", 0)))]
	return HINT_CALM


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
			"dialogue_mode": &"none",
			"role_lines": [],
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

	var pool := dialogue_pool(roster)
	var dialogue := pool[rng.randi_range(0, pool.size() - 1)]
	return {
		"ok": true,
		"reason": &"",
		"supplies_left": supplies - SUPPLY_COST,
		"days_spent": 1,
		"results": results,
		"dialogue": dialogue,
		"dialogue_mode": dialogue_mode(roster),
		"role_lines": role_lines(roster, supplies - SUPPLY_COST),
	}
