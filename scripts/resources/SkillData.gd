class_name SkillData
extends Resource

## Static skill template authored in data/skills/mvp_skills.json.
## Regenerated into data/skills/*.tres via tools/import_skills.gd.

@export var id: StringName
@export var skill_name: String
@export var kind: StringName = &"skill"
@export var role_tag: StringName

@export_group("AT & CP")
@export var cp_cost: int = 0
@export var cp_gain_on_hit: int = 0
## Positive = AT delay (capped per target per battle); negative = Haste progress (+AT).
@export var delay_at: float = 0.0
## O-04: Haste speed path — temporary speed bonus (0.3 = +30%) lasting haste_rounds rounds.
@export var haste_speed_pct: float = 0.0
@export var haste_rounds: int = 0
@export var cast_time_at: float = 0.0
@export var interrupt_on_knockback_tiles: int = 2
@export var allow_interrupt_queue: bool = false

@export_group("Effect")
@export var damage_ratio: float = 1.0
@export var stress_delta: int = 0
@export var overload_stress: int = 0
@export var shape: StringName = &"single"
@export var radius: int = 1
@export var push_distance: int = 0
@export var stun: bool = false
@export var friendly_fire: bool = false
@export var ally_only: bool = false

@export_multiline var notes: String

func to_spec() -> Dictionary:
	return {
		"id": id,
		"name": skill_name,
		"kind": kind,
		"role_tag": role_tag,
		"cp_cost": cp_cost,
		"cp_gain_on_hit": cp_gain_on_hit,
		"damage_ratio": damage_ratio,
		"stress_delta": stress_delta,
		"overload_stress": overload_stress,
		"shape": shape,
		"radius": radius,
		"push_distance": push_distance,
		"delay_at": delay_at,
		"haste_speed_pct": haste_speed_pct,
		"haste_rounds": haste_rounds,
		"stun": stun,
		"friendly_fire": friendly_fire,
		"ally_only": ally_only,
		"cast_time_at": cast_time_at,
		"interrupt_on_knockback_tiles": interrupt_on_knockback_tiles,
		"allow_interrupt_queue": allow_interrupt_queue,
	}
