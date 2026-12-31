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

## V4-15: bond-tier campfire lines for Mingyue (keyed by bond tier).
const BOND_LINES: Dictionary = {
	&"initial": [
		"溟月：「凯，你的地图画得真工整……借我画一页潮汐的波纹可以吗？」",
		"溟月：「第一回一起守火还有点紧张，不过把后背交给你，好像没那么怕了。」",
		"溟月：「凯你老是把干粮让给我，下次换我帮你盯着锅，不许偷偷饿着。」",
	],
	&"resonance": [
		"溟月：「听，柴火噼啪的间隔和我们的共鸣残响对上了……凯，你也听见了对吧？」",
		"溟月：「以前潮汐一乱我就慌，现在只要回头看到你在前排，节拍就自己稳住了。」",
		"溟月：「默契就是——我不用喊停，你就知道我下一秒要拉共鸣了。今晚再练一遍拍子吧。」",
	],
	&"confidant": [
		"溟月：「等轮回彻底停下来那天，我想在据点窗边晒着太阳，把没唱完的歌唱给你听。」",
		"溟月：「凯，我的潮汐记得每一次轮回里你挡在我前面的样子。这一次，换我护住你。」",
		"溟月：「白饭分你一半，秘密也分你一半——那些忘掉的记忆，我们一起把它们找回来。」",
	],
}

## V4-15: narrative branch campfire lines keyed by story branch.
const STORY_LINES: Dictionary = {
	&"crisis": [
		"溟月：「委托变成危机之后，镇上的灯都亮得不安稳……但我们已经知道该往哪里去了，不是吗？」",
		"凯：「危机演化夺走了原来的计划，夺不走今晚这堆火。溟月，把潮汐收拢好，明天去把它压回去。」",
	],
	&"victory_boss": [
		"溟月：「终末守望者的声音真的停下来了……凯，你听，连火光都比平时跳得轻快。」",
		"凯：「守望者倒下不等于潮汐终结，但至少今晚，我们可以不为明早的警报睁着眼睛睡觉。」",
	],
	&"legacy": [
		"溟月：「这条走廊我好像走过一次……可这次你身边还在，那些留下来的东西也不是没有意义的。」",
		"凯：「第二次、第三次重来又怎样？上一轮攒下的羁绊和遗产都还在，这次我们走得更稳。」",
	],
	&"rich_supplies": [
		"溟月：「锅里煮着满满的炖菜，背包里还有富余的白饭……今晚可以把防潮布也烘得暖洋洋的！」",
		"凯：「补给充裕就多吃一口，明天才有力气走快些。溟月，再添一勺，别只喝菜汤。」",
	],
}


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


## V4-15: bond tier for Mingyue's campfire lines (1-2 initial, 3-4 resonance, 5+ confidant).
static func bond_tier(bond_level: int) -> StringName:
	if bond_level >= 5:
		return &"confidant"
	if bond_level >= 3:
		return &"resonance"
	return &"initial"


## V4-15: bond-aware Mingyue line. Returns empty when bond_level <= 0 or no Mingyue in party.
static func bond_lines(roster: Array, bond_level: int = 0, rng: RandomNumberGenerator = null) -> Array[String]:
	var out: Array[String] = []
	if bond_level <= 0:
		return out
	var has_tide := false
	for item in roster:
		if item is Dictionary and _is_tide_sorceress(item as Dictionary):
			has_tide = true
			break
	if not has_tide:
		return out
	var pool: Array = BOND_LINES.get(bond_tier(bond_level), [])
	if pool.is_empty():
		return out
	var idx := rng.randi_range(0, pool.size() - 1) if rng != null else 0
	out.append(str(pool[idx]))
	return out


## V4-15: story-branch campfire line from narrative/meta context (deterministic, 0 or 1 line).
static func story_lines(context: Dictionary = {}) -> Array[String]:
	var out: Array[String] = []
	if context.is_empty():
		return out
	var branch := StringName(str(context.get("branch", "")))
	if branch == &"" or not STORY_LINES.has(branch):
		branch = &""
		if bool(context.get("boss_cleared", false)) or bool(context.get("boss_victory", false)):
			branch = &"victory_boss"
		elif not str(context.get("evolved_title", "")).is_empty() or bool(context.get("crisis", false)):
			branch = &"crisis"
		else:
			var cycle_num := int(context.get("cycle_number", 1))
			var in_cycle_val = context.get("in_cycle", 1)
			if in_cycle_val is int or in_cycle_val is float:
				cycle_num = maxi(cycle_num, int(in_cycle_val))
			elif bool(in_cycle_val):
				cycle_num = maxi(cycle_num, 2)
			if cycle_num >= 2 or int(context.get("legacy_tokens", 0)) > 0 or bool(context.get("legacy", false)):
				branch = &"legacy"
			elif int(context.get("supplies_left", context.get("supplies", 0))) >= 5 or bool(context.get("rich_supplies", false)):
				branch = &"rich_supplies"
	if branch == &"" or not STORY_LINES.has(branch):
		return out
	var pool: Array = STORY_LINES[branch]
	if pool.is_empty():
		return out
	out.append(str(pool[0]))
	return out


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
			"bond_lines": [],
			"story_lines": [],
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
	var base_role_lines := role_lines(roster, supplies - SUPPLY_COST)
	var extra_bond_lines: Array[String] = []
	var extra_story_lines: Array[String] = []
	if bonuses.has("bond_level"):
		extra_bond_lines = bond_lines(roster, int(bonuses.get("bond_level", 0)), rng)
	if bonuses.get("story_context", null) is Dictionary:
		extra_story_lines = story_lines(bonuses.get("story_context", {}))
	var merged_role_lines: Array[String] = base_role_lines.duplicate()
	merged_role_lines.append_array(extra_bond_lines)
	merged_role_lines.append_array(extra_story_lines)
	return {
		"ok": true,
		"reason": &"",
		"supplies_left": supplies - SUPPLY_COST,
		"days_spent": 1,
		"results": results,
		"dialogue": dialogue,
		"dialogue_mode": dialogue_mode(roster),
		"role_lines": merged_role_lines,
		"bond_lines": extra_bond_lines,
		"story_lines": extra_story_lines,
	}
