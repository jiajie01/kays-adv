class_name BossPhaseController
extends RefCounted

## T-20: pure-logic phase controller for the final boss (boss_abyss_warden).
## Phase thresholds are driven by HP ratio:
##   P1 (> 60%): no counter-interrupt.
##   P2 (30% < hp <= 60%): counters a player S-Craft interrupt at most once per round.
##   P3 (hp <= 30%): forced interrupt on phase entry; every player S-Craft interrupt
##       is countered (no per-round cap) and boss attack power rises.
## The controller never touches the scene tree; BattleScene calls it after each
## resolved action and feeds the verdicts into ATQueue.request_s_craft_interrupt(..., true).

const PHASE_TWO_RATIO: float = 0.6
const PHASE_THREE_RATIO: float = 0.3
const ATK_MULTIPLIER_P1: float = 1.0
const ATK_MULTIPLIER_P2: float = 1.08
const ATK_MULTIPLIER_P3: float = 1.18
const COUNTER_DAMAGE_RATIO: float = 1.2
## V3-05: counter-attack AT delay tuning (damage multipliers above stay locked).
const COUNTER_DELAY_AT_P2: float = 12.0
const COUNTER_DELAY_AT_P3: float = 18.0

const BOSS_ABYSS_WARDEN: Dictionary = {
	"id": &"boss_abyss_warden",
	"name": "终末守望者",
	"title": "关底 Boss",
	"hp": 100,
	"max_hp": 100,
	"atk": 8,
	"speed": 11.0,
	"cell": Vector2i(5, 1),
}

const BOSS_ABYSS_WARDEN_ADDS: Array[Dictionary] = [
	{
		"id": &"boss_add_1",
		"name": "深渊侍从·甲",
		"hp": 14,
		"max_hp": 14,
		"cp": 0,
		"stress": 0,
		"atk": 5,
		"speed": 9.0,
		"is_player": false,
		"cell": Vector2i(5, 0),
	},
	{
		"id": &"boss_add_2",
		"name": "深渊侍从·乙",
		"hp": 14,
		"max_hp": 14,
		"cp": 0,
		"stress": 0,
		"atk": 5,
		"speed": 9.0,
		"is_player": false,
		"cell": Vector2i(5, 2),
	},
]

var boss_id: StringName = &"boss_abyss_warden"
var phase: int = 1
var _counter_used_this_round: bool = false


func _init(p_boss_id: StringName = &"boss_abyss_warden") -> void:
	boss_id = p_boss_id


static func get_boss_definition(id: StringName) -> Dictionary:
	if id == &"boss_abyss_warden":
		return BOSS_ABYSS_WARDEN.duplicate(true)
	return {}


static func get_boss_adds(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if id == &"boss_abyss_warden":
		for add in BOSS_ABYSS_WARDEN_ADDS:
			out.append(add.duplicate(true))
	return out


func phase_for_hp(hp: int, max_hp: int) -> int:
	if max_hp <= 0:
		return 1
	var ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0)
	if ratio <= PHASE_THREE_RATIO:
		return 3
	if ratio <= PHASE_TWO_RATIO:
		return 2
	return 1


func evaluate_phase(hp: int, max_hp: int) -> Dictionary:
	var next_phase := phase_for_hp(hp, max_hp)
	var changed := next_phase != phase
	var entered_phase := phase
	if changed:
		phase = next_phase
		entered_phase = phase
		_counter_used_this_round = false
	return {
		"phase": phase,
		"changed": changed,
		"entered_phase": entered_phase,
		"force_interrupt": changed and phase == 3,
		"atk_multiplier": atk_multiplier(),
	}


func atk_multiplier() -> float:
	match phase:
		2:
			return ATK_MULTIPLIER_P2
		3:
			return ATK_MULTIPLIER_P3
		_:
			return ATK_MULTIPLIER_P1


func on_round_reset() -> void:
	_counter_used_this_round = false


func can_counter_interrupt() -> bool:
	if phase <= 1:
		return false
	if phase >= 3:
		return true
	return not _counter_used_this_round


func consume_counter_interrupt() -> bool:
	if not can_counter_interrupt():
		return false
	if phase == 2:
		_counter_used_this_round = true
	return true


## Returns a copy of a base attack spec scaled by the current phase (and counter bonus).
func boss_attack_spec(base: Dictionary, is_counter: bool) -> Dictionary:
	var spec := base.duplicate(true)
	var ratio := atk_multiplier()
	if is_counter:
		ratio *= COUNTER_DAMAGE_RATIO
	spec["damage_ratio"] = float(base.get("damage_ratio", 1.0)) * ratio
	return spec


## V3-05: tactical counter-action spec used on the battlefield. Damage ratio is
## delegated to boss_attack_spec (so multiplier math is unchanged); counters also
## carry phase-appropriate AT pressure and P3 radial shockwave geometry, telegraphed
## via describe_counter_rule() in BattleScene logs.
func boss_action_spec(base: Dictionary, is_counter: bool) -> Dictionary:
	var spec := boss_attack_spec(base, is_counter)
	if is_counter:
		spec["delay_at"] = COUNTER_DELAY_AT_P2 if phase < 3 else COUNTER_DELAY_AT_P3
		if phase >= 3:
			spec["shape"] = &"cross"
			spec["radius"] = 1
	return spec


func describe_counter_rule() -> String:
	match phase:
		2:
			return "反制：每轮 1 次 S 技插队还击（单体攻击，附加 AT-12 延迟）"
		3:
			return "终末反制：不限次 S 技反制 + 十字震荡（AT-18），请保留打断/拉扯应对"
		_:
			return "未进入反制阶段（HP<=60% 后解锁反制）"
