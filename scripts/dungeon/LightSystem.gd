class_name LightSystem
extends RefCounted

## Pure dungeon light/supply logic. No scene-tree or rendering dependencies.

const MAX_LIGHT: int = 100
const DIM_THRESHOLD: int = 60
const DARK_THRESHOLD: int = 30
const BASE_DECAY_PER_STEP: int = 9
const TORCH_RESTORE: int = 25

var light: int = MAX_LIGHT
var supplies: int = 6
var steps: int = 0
var torch_lit: bool = false


func _init(p_light: int = MAX_LIGHT, p_supplies: int = 6) -> void:
	light = clampi(p_light, 0, MAX_LIGHT)
	supplies = maxi(0, p_supplies)


func get_modifiers() -> Dictionary:
	if light >= DIM_THRESHOLD:
		return {
			"tier": &"bright",
			"enemy_stress_mult": 1.0,
			"player_crit_bonus": 0.05,
			"hidden_event_bonus": 0.05,
			"encounter_rate_mult": 1.0,
		}
	if light >= DARK_THRESHOLD:
		return {
			"tier": &"dim",
			"enemy_stress_mult": 1.25,
			"player_crit_bonus": 0.0,
			"hidden_event_bonus": 0.15,
			"encounter_rate_mult": 1.25,
		}
	return {
		"tier": &"dark",
		"enemy_stress_mult": 1.5,
		"player_crit_bonus": -0.05,
		"hidden_event_bonus": 0.25,
		"encounter_rate_mult": 1.5,
	}


## O-04: dungeon encounter rate scales with the current light tier.
func get_encounter_chance(base_chance: float) -> float:
	return clampf(base_chance * float(get_modifiers()["encounter_rate_mult"]), 0.0, 1.0)


func advance_step(use_torch: bool = true) -> Dictionary:
	var consumed_supply := false
	var next_light := light - BASE_DECAY_PER_STEP
	if use_torch and supplies > 0:
		supplies -= 1
		consumed_supply = true
		next_light += TORCH_RESTORE
	light = clampi(next_light, 0, MAX_LIGHT)
	torch_lit = consumed_supply
	steps += 1
	return {
		"ok": true,
		"light": light,
		"supplies": supplies,
		"torch_lit": torch_lit,
		"consumed_supply": consumed_supply,
		"steps": steps,
		"modifiers": get_modifiers(),
	}


func light_torch() -> bool:
	if supplies <= 0 or light >= MAX_LIGHT:
		return false
	supplies -= 1
	light = clampi(light + TORCH_RESTORE, 0, MAX_LIGHT)
	torch_lit = true
	return true


func roll_hidden_event(rng: RandomNumberGenerator = null) -> bool:
	if rng == null:
		rng = RandomNumberGenerator.new()
	var chance := float(get_modifiers()["hidden_event_bonus"])
	return rng.randf() < chance
