class_name EnemyIntentSystem
extends RefCounted

## V4-10 (O-07 / O-08): pure per-archetype enemy action AI.
##
## `choose_intent()` returns the action an enemy unit takes on its normal AT turn.
## It only builds specs for the existing CombatResolver contract (damage_ratio /
## shape / radius / push_distance / delay_at / stun / stress_delta); the core combat
## math in CombatResolver / ATQueue / GridBoard is untouched.
##
## Per-archetype identities:
##   shield     (盾卫)   「盾击」0.95x 单体 + AT 延迟 4（前排压制，不击退以保留后排保护规则）
##   ranged     (投石手) 「投石」1.0x 直线 2 格（可溅射目标身后的后排）
##   skirmisher (斥候)   「扰袭」1.0x 单体 + AT 延迟 2（快速骚扰）
##   bruiser    (头目)   普攻与「重砸」1.3x 交替（每第 2 个行动为重砸）
##   caster     (咒术师) 读条施法：ATQueue.begin_cast -> 下一 AT 回合 cast_resolve；
##                       「深渊咒炎」1.35x 菱格半径 1 + 10 压力；
##                       读条中被 2 格击退/眩晕打断（CombatResolver -> cancel_cast_if_needed）
##                       后，下一个行动只会打出弱化的「反噬」普攻（0.5x），随后重新读条。
## Enemy units without a known archetype (e.g. boss adds) keep the basic single attack.
## The boss itself is driven by BossPhaseController and never enters this module.
##
## Per-unit counters live on the battle-local unit dictionary (`ai_actions`,
## `ai_recast_block`); BattleScene / tools/balance_sim.gd call `record_action()` after
## a resolved enemy action and `on_cast_interrupted()` when a cast is cancelled.

const ARCH_SHIELD: StringName = &"shield"
const ARCH_RANGED: StringName = &"ranged"
const ARCH_CASTER: StringName = &"caster"
const ARCH_SKIRMISHER: StringName = &"skirmisher"
const ARCH_BRUISER: StringName = &"bruiser"

## Same shape as BattleScene.BASIC_ATTACK (enemy actions never cost or grant CP).
const BASE_ACTION: Dictionary = {
	"cp_cost": 0,
	"cp_gain_on_hit": 0,
	"damage_ratio": 1.0,
	"stress_delta": 0,
	"overload_stress": 0,
	"shape": &"single",
	"radius": 1,
	"push_distance": 0,
	"delay_at": 0.0,
	"stun": false,
	"friendly_fire": false,
}

const SHIELD_BASH: Dictionary = {
	"name": "盾击", "damage_ratio": 0.95, "delay_at": 4.0,
}
const RANGED_SHOT: Dictionary = {
	"name": "投石", "damage_ratio": 1.0, "shape": &"line", "radius": 2,
}
const SKIRMISHER_HARASS: Dictionary = {
	"name": "扰袭", "damage_ratio": 1.0, "delay_at": 2.0,
}
const BRUISER_HEAVY: Dictionary = {
	"name": "重砸", "damage_ratio": 1.3,
}
const CASTER_JAB: Dictionary = {
	"name": "反噬", "damage_ratio": 0.5,
}

## Bruiser heavy-smash cadence: every BRUISER_HEAVY_EVERY-th action (2 = basic, heavy, basic, heavy...).
const BRUISER_HEAVY_EVERY: int = 2
## AT progress the caster restarts from when it begins chanting (ATQueue.begin_cast).
const CASTER_CAST_START_AT: float = 45.0
## Weak melee actions forced on a caster after its chant was interrupted.
const CASTER_RECAST_BLOCK_ACTIONS: int = 1

const SPELL_CINDER_GLYPH: StringName = &"enemy_cinder_glyph"
const CASTER_SPELLS: Dictionary = {
	&"enemy_cinder_glyph": {
		"name": "深渊咒炎",
		"damage_ratio": 1.35,
		"shape": &"diamond",
		"radius": 1,
		"stress_delta": 10,
		"cp_cost": 0,
		"cp_gain_on_hit": 0,
		"overload_stress": 0,
		"push_distance": 0,
		"delay_at": 0.0,
		"stun": false,
		"friendly_fire": false,
		"cast_time_at": 25.0,
	},
}


static func archetype_of(unit: Dictionary) -> StringName:
	return StringName(str(unit.get("archetype", "")))


static func _build_action(id: StringName, def: Dictionary) -> Dictionary:
	var spec: Dictionary = BASE_ACTION.duplicate(true)
	for key in def.keys():
		spec[key] = def[key]
	spec["id"] = id
	return spec


## Pure spell lookup for the caster's `cast_resolve` turn. Returns {} for unknown ids.
static func get_spell(spell_id: StringName) -> Dictionary:
	if not CASTER_SPELLS.has(spell_id):
		return {}
	return _build_action(spell_id, CASTER_SPELLS[spell_id])


## Decide the intent for an enemy's normal turn.
## Returns {"kind": &"attack"|&"cast", "archetype", "id", "label", "suffix", "spec"}
## (`cast` intents also carry "cast_start_at"; their "spec" is the spell that will
## resolve later, not an immediate action).
static func choose_intent(unit: Dictionary) -> Dictionary:
	var arch := archetype_of(unit)
	var actions := int(unit.get("ai_actions", 0))
	match arch:
		ARCH_SHIELD:
			return _attack_intent(arch, &"shield_bash", SHIELD_BASH, "（AT 延迟）")
		ARCH_RANGED:
			return _attack_intent(arch, &"ranged_shot", RANGED_SHOT, "（直线）")
		ARCH_SKIRMISHER:
			return _attack_intent(arch, &"skirmisher_harass", SKIRMISHER_HARASS, "（AT 延迟）")
		ARCH_BRUISER:
			if BRUISER_HEAVY_EVERY > 0 and actions % BRUISER_HEAVY_EVERY == BRUISER_HEAVY_EVERY - 1:
				return _attack_intent(arch, &"bruiser_heavy", BRUISER_HEAVY, "（重击）")
			return _attack_intent(arch, &"basic", {"name": "普通攻击"}, "")
		ARCH_CASTER:
			if int(unit.get("ai_recast_block", 0)) > 0:
				return _attack_intent(arch, &"caster_jab", CASTER_JAB, "（读条被打断）")
			return {
				"kind": &"cast",
				"archetype": arch,
				"id": SPELL_CINDER_GLYPH,
				"label": str(CASTER_SPELLS[SPELL_CINDER_GLYPH]["name"]),
				"suffix": "（读条）",
				"spec": get_spell(SPELL_CINDER_GLYPH),
				"cast_start_at": CASTER_CAST_START_AT,
			}
		_:
			return _attack_intent(arch, &"basic", {"name": "普通攻击"}, "")


static func _attack_intent(arch: StringName, id: StringName, def: Dictionary, suffix: String) -> Dictionary:
	return {
		"kind": &"attack",
		"archetype": arch,
		"id": id,
		"label": str(def.get("name", "普通攻击")),
		"suffix": suffix,
		"spec": _build_action(id, def),
	}


## Call after an enemy action resolved (or an enemy was forced to skip via jab).
static func record_action(unit: Dictionary) -> void:
	unit["ai_actions"] = int(unit.get("ai_actions", 0)) + 1
	var block := int(unit.get("ai_recast_block", 0))
	if block > 0:
		unit["ai_recast_block"] = block - 1


## Call when a cast belonging to this enemy was cancelled by knockback / stun.
static func on_cast_interrupted(unit: Dictionary) -> void:
	unit["ai_recast_block"] = CASTER_RECAST_BLOCK_ACTIONS
