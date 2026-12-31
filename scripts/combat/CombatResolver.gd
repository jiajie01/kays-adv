class_name CombatResolver
extends RefCounted

const MAX_CP := 100
const MAX_STRESS := 100
const COLLISION_DAMAGE_RATIO := 0.35
## O-04: hitting a target from behind its facing direction deals +25% damage.
const BACK_ATTACK_MULT := 1.25
## O-04: bright-light (or buffed) critical hits deal +50% damage.
const CRIT_MULT := 1.5

static func default_facing(is_player: bool) -> Vector2i:
	return Vector2i.RIGHT if is_player else Vector2i.LEFT

static func get_facing(unit: Dictionary) -> Vector2i:
	var raw = unit.get("facing", null)
	if raw is Vector2i and (raw as Vector2i) != Vector2i.ZERO:
		return raw
	return default_facing(bool(unit.get("is_player", false)))

## O-04: `env` carries the dungeon light modifiers (player_crit_bonus /
## enemy_stress_mult). When omitted the resolver behaves as neutral light.
func resolve_action(
	attacker_id: StringName,
	skill_spec: Dictionary,
	target_cell: Vector2i,
	board: GridBoard,
	at_queue: ATQueue,
	unit_states: Dictionary,
	rng: RandomNumberGenerator = null,
	env: Dictionary = {}
) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()

	var attacker: Dictionary = unit_states.get(attacker_id, {})
	var events: Array[Dictionary] = []
	if attacker.is_empty() or attacker.get("hp", 0) <= 0:
		return {"ok": false, "reason": &"invalid_attacker", "events": events}

	var cp_cost: int = int(skill_spec.get("cp_cost", 0))
	var current_cp: int = int(attacker.get("cp", 0))
	if current_cp < cp_cost:
		return {"ok": false, "reason": &"insufficient_cp", "events": events}

	attacker["cp"] = maxi(0, current_cp - cp_cost)
	var overload_stress: int = int(skill_spec.get("overload_stress", 0))
	if overload_stress > 0:
		_apply_stress(attacker_id, overload_stress, unit_states, events, rng)

	var origin := board.get_unit_cell(attacker_id)
	var attacker_is_player: bool = bool(attacker.get("is_player", true))
	if board.is_in_bounds(target_cell):
		var aim := target_cell - origin
		if aim != Vector2i.ZERO:
			attacker["facing"] = Vector2i(signi(aim.x), signi(aim.y))
	var attacker_facing := get_facing(attacker)
	var shape: StringName = skill_spec.get("shape", &"single")
	var radius: int = int(skill_spec.get("radius", 1))
	var cells := board.get_aoe_cells(origin, target_cell, shape, radius, attacker_facing)

	var base_atk: float = float(attacker.get("atk", 10))
	var dmg_ratio: float = float(skill_spec.get("damage_ratio", 1.0))
	var cp_gain: int = int(skill_spec.get("cp_gain_on_hit", 0))
	var push_dist: int = int(skill_spec.get("push_distance", 0))
	var interrupt_threshold: int = maxi(1, int(skill_spec.get("interrupt_on_knockback_tiles", 2)))
	var delay_at: float = float(skill_spec.get("delay_at", 0.0))
	var stun: bool = bool(skill_spec.get("stun", false))
	var friendly_fire: bool = bool(skill_spec.get("friendly_fire", false))
	var ally_only: bool = bool(skill_spec.get("ally_only", false))
	var haste_pct: float = float(skill_spec.get("haste_speed_pct", 0.0))
	var haste_rounds: int = int(skill_spec.get("haste_rounds", 0))

	# O-04: light-derived modifiers (neutral when env is empty).
	var crit_chance := 0.0
	var enemy_stress_mult := 1.0
	if not env.is_empty():
		if attacker_is_player:
			crit_chance = clampf(float(env.get("player_crit_bonus", 0.0)), 0.0, 1.0)
		enemy_stress_mult = maxf(0.0, float(env.get("enemy_stress_mult", 1.0)))

	var hit_any := false
	for entry in cells:
		var cell: Vector2i = entry["cell"]
		var weight: float = float(entry["weight"])
		var target_id := board.get_unit_at(cell)
		if target_id == &"" or not unit_states.has(target_id):
			continue

		var target: Dictionary = unit_states[target_id]
		if target.get("hp", 0) <= 0:
			continue
		var same_side := bool(target.get("is_player", false)) == attacker_is_player
		if ally_only and not same_side:
			continue
		if same_side and not friendly_fire and target_id != attacker_id:
			continue

		hit_any = true
		var terrain := board.get_terrain(cell)
		var cover_mult := 0.75 if terrain == GridBoard.TerrainType.COVER else 1.0
		# O-04: facing-based back attack (+25%) for hostile targets.
		var is_back_attack := false
		var back_mult := 1.0
		if not same_side and target_id != attacker_id:
			var to_attacker := Vector2i(signi(origin.x - cell.x), signi(origin.y - cell.y))
			var target_facing := get_facing(target)
			if to_attacker != Vector2i.ZERO and (to_attacker.x * target_facing.x + to_attacker.y * target_facing.y) < 0:
				is_back_attack = true
				back_mult = BACK_ATTACK_MULT
		# O-04: light-based crit chance for player attacks.
		var is_crit := false
		if not same_side and crit_chance > 0.0 and base_atk * dmg_ratio * weight * cover_mult * back_mult > 0.0:
			if rng.randf() < crit_chance:
				is_crit = true
		var crit_mult := CRIT_MULT if is_crit else 1.0
		# V4-03P (V4-03 residual #3): fractional carry keeps multi-hit totals on the
		# exact unrounded curve (sum then round) instead of snapping every hit to an
		# integer, removing the win-rate cliffs when tuning multipliers by ~0.02.
		var dmg := roll_damage(target, base_atk * dmg_ratio * weight * cover_mult * back_mult * crit_mult)
		var hit_flags: Dictionary = {}
		if is_back_attack:
			hit_flags["back_attack"] = true
		if is_crit:
			hit_flags["crit"] = true
		_apply_damage(target_id, dmg, unit_states, events, hit_flags)

		_gain_cp(target_id, 12, unit_states, events)
		var stress_gain: int = int(skill_spec.get("stress_delta", 0)) + (8 if not same_side else 0)
		if stress_gain > 0 and enemy_stress_mult != 1.0 and not bool(target.get("is_player", false)):
			stress_gain = int(round(float(stress_gain) * enemy_stress_mult))
		if stress_gain != 0:
			_apply_stress(target_id, stress_gain, unit_states, events, rng)

		# O-04: Delay (positive) is capped per target per battle; negative is Haste progress.
		if delay_at > 0.0:
			if at_queue.apply_delay(target_id, delay_at):
				events.append({"type": &"delay_applied", "target_id": target_id, "amount": delay_at})
			else:
				events.append({"type": &"delay_capped", "target_id": target_id})
		elif delay_at < 0.0:
			at_queue.apply_haste_progress(target_id, -delay_at)
			events.append({"type": &"haste_progress", "target_id": target_id, "amount": -delay_at})
		# O-04: Haste speed path (+30% speed for N rounds).
		if haste_pct > 0.0 and haste_rounds > 0:
			if at_queue.apply_haste_speed(target_id, haste_pct, haste_rounds):
				events.append({
					"type": &"haste_speed",
					"target_id": target_id,
					"pct": haste_pct,
					"rounds": haste_rounds,
				})

		var moved_tiles := 0
		var hit_wall := false
		if push_dist != 0:
			var dir := Vector2i(signi(cell.x - origin.x), signi(cell.y - origin.y))
			if dir == Vector2i.ZERO:
				dir = Vector2i.RIGHT if attacker_is_player else Vector2i.LEFT
			var mode: StringName = &"push" if push_dist > 0 else &"pull"
			var disp := board.apply_displacement(target_id, dir, absi(push_dist), mode)
			moved_tiles = int(disp["moved_tiles"])
			hit_wall = bool(disp.get("hit_wall", false))
			events.append({"type": &"displaced", "target_id": target_id, "report": disp})

			var collision_dmg := int(round(base_atk * COLLISION_DAMAGE_RATIO))
			if disp["hit_wall"]:
				_apply_damage(target_id, collision_dmg, unit_states, events)
				_apply_stress(target_id, 6, unit_states, events, rng)
			if disp["collided_with"] != &"":
				var blocker_id: StringName = disp["collided_with"]
				_apply_damage(target_id, collision_dmg, unit_states, events)
				_apply_damage(blocker_id, collision_dmg, unit_states, events)

			for hazard in disp["triggered_hazards"]:
				if hazard == &"fire":
					_apply_damage(target_id, int(round(base_atk * 0.25)), unit_states, events)
				elif hazard == &"spike":
					_apply_damage(target_id, int(round(base_atk * 0.2)), unit_states, events)
					_apply_stress(target_id, 8, unit_states, events, rng)

		# V3-05: pull/push interruption honours interrupt_on_knockback_tiles from JSON
		# and wall-slam impact even when the target only shifted 1 tile into a wall.
		# Core damage/AT formulas are untouched; ATQueue rule (>=2 tiles or stun) stays.
		var queue_knock := moved_tiles
		if push_dist != 0 and (moved_tiles >= interrupt_threshold or hit_wall):
			queue_knock = maxi(moved_tiles, 2)
		if at_queue.cancel_cast_if_needed(target_id, queue_knock, stun, &"disrupted"):
			_gain_cp(attacker_id, 10, unit_states, events)
			events.append({"type": &"cast_interrupted", "target_id": target_id})

	if hit_any and cp_gain > 0:
		_gain_cp(attacker_id, cp_gain, unit_states, events)

	return {"ok": true, "events": events}

## V4-03P: rolls one raw (float) main-hit damage against a target, carrying the
## fractional remainder in the battle-local target dictionary (`dmg_carry`).
## The first hit equals `int(round(raw))` (carry starts at 0) and after N hits
## the dealt total equals `int(round(sum(raw)))`, so 8 x 1.08 (8.64) yields
## 9,9,8,9... instead of a flat 9 and 8 x 1.18 (9.44) keeps its +0.8 edge.
## The carry never leaves `unit_states` (fresh every battle, not in saves/roster).
static func roll_damage(target: Dictionary, raw: float) -> int:
	if raw <= 0.0:
		return 0
	var carried := float(target.get("dmg_carry", 0.0)) + raw
	var dmg := int(floor(carried + 0.5))
	target["dmg_carry"] = carried - float(dmg)
	return dmg

func _apply_damage(unit_id: StringName, amount: int, unit_states: Dictionary, events: Array[Dictionary], flags: Dictionary = {}) -> void:
	if amount <= 0:
		return
	var u: Dictionary = unit_states[unit_id]
	var before := int(u.get("hp", 0))
	var after := maxi(0, before - amount)
	u["hp"] = after
	var ev := {"type": &"damage", "unit_id": unit_id, "amount": amount, "hp": after}
	for key in flags:
		ev[key] = flags[key]
	events.append(ev)
	if after == 0 and before > 0:
		events.append({"type": &"downed", "unit_id": unit_id})

func _gain_cp(unit_id: StringName, amount: int, unit_states: Dictionary, events: Array[Dictionary]) -> void:
	var u: Dictionary = unit_states[unit_id]
	if int(u.get("hp", 0)) <= 0:
		return
	var next_cp := clampi(int(u.get("cp", 0)) + amount, 0, MAX_CP)
	u["cp"] = next_cp
	events.append({"type": &"cp_changed", "unit_id": unit_id, "cp": next_cp})

func _apply_stress(
	unit_id: StringName,
	delta: int,
	unit_states: Dictionary,
	events: Array[Dictionary],
	rng: RandomNumberGenerator
) -> void:
	var u: Dictionary = unit_states[unit_id]
	if int(u.get("hp", 0)) <= 0:
		return
	var next_stress := clampi(int(u.get("stress", 0)) + delta, 0, MAX_STRESS)
	u["stress"] = next_stress
	events.append({"type": &"stress_changed", "unit_id": unit_id, "stress": next_stress})

	if next_stress >= MAX_STRESS:
		if rng.randf() < 0.65:
			u["stress"] = 60
			u["cp"] = 0
			u["affliction"] = &"afflicted"
			events.append({"type": &"stress_break", "unit_id": unit_id, "state": &"afflicted"})
		else:
			u["stress"] = 40
			u["cp"] = mini(MAX_CP, int(u.get("cp", 0)) + 30)
			u["affliction"] = &"virtuous"
			events.append({"type": &"stress_break", "unit_id": unit_id, "state": &"virtuous"})
