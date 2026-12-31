class_name ATQueue
extends RefCounted

signal queue_updated(order: Array[StringName])
signal interrupt_triggered(unit_id: StringName, reason: StringName)

const MAX_DELAY_PER_TARGET: int = 2

class ATEntry:
	var unit_id: StringName
	var is_player: bool
	var speed: float = 10.0
	var at_progress: float = 0.0
	var is_casting: bool = false
	var cast_remaining: float = 0.0
	var cast_skill_id: StringName = &""
	var cast_target_cell: Vector2i = Vector2i(-1, -1)
	var s_craft_queued: bool = false
	var alive: bool = true
	var haste_speed_bonus: float = 0.0
	var haste_rounds_left: int = 0

	func _init(p_id: StringName, p_is_player: bool, p_speed: float, p_initial_at: float = 0.0) -> void:
		unit_id = p_id
		is_player = p_is_player
		speed = maxf(1.0, p_speed)
		at_progress = clampf(p_initial_at, 0.0, 99.9)

	func effective_speed() -> float:
		return speed * (1.0 + haste_speed_bonus)

var _entries: Dictionary = {}
var _turn_interrupt_used_this_round: bool = false
var _round_index: int = 1
## O-04: positive delay applied per target this battle (capped at MAX_DELAY_PER_TARGET).
var _delay_counts: Dictionary = {}

func register_unit(unit_id: StringName, is_player: bool, speed: float, initial_at: float = 0.0) -> void:
	_entries[unit_id] = ATEntry.new(unit_id, is_player, speed, initial_at)
	_emit_order()

func get_entry_snapshot(unit_id: StringName) -> Dictionary:
	if not _entries.has(unit_id):
		return {}
	var e: ATEntry = _entries[unit_id]
	return {
		"unit_id": e.unit_id,
		"is_player": e.is_player,
		"speed": e.speed,
		"effective_speed": e.effective_speed(),
		"at_progress": e.at_progress,
		"is_casting": e.is_casting,
		"cast_skill_id": e.cast_skill_id,
		"cast_target_cell": e.cast_target_cell,
		"s_craft_queued": e.s_craft_queued,
		"alive": e.alive,
		"delay_count": int(_delay_counts.get(unit_id, 0)),
		"haste_speed_bonus": e.haste_speed_bonus,
		"haste_rounds_left": e.haste_rounds_left,
	}

func set_alive(unit_id: StringName, alive: bool) -> void:
	if not _entries.has(unit_id):
		return
	var e: ATEntry = _entries[unit_id]
	e.alive = alive
	if not alive:
		e.is_casting = false
		e.s_craft_queued = false
	_emit_order()

func start_round_reset() -> void:
	_turn_interrupt_used_this_round = false
	_round_index += 1
	for id in _entries:
		var e: ATEntry = _entries[id]
		if e.haste_rounds_left > 0:
			e.haste_rounds_left -= 1
			if e.haste_rounds_left <= 0:
				e.haste_speed_bonus = 0.0
	_emit_order()

func advance_to_next_actor(max_steps: int = 200) -> Dictionary:
	var queued_interrupt := _pop_queued_s_craft()
	if not queued_interrupt.is_empty():
		return queued_interrupt

	var steps := 0
	while steps < max_steps:
		steps += 1
		var ready_ids: Array[StringName] = []
		var min_gap := INF

		for id in _entries:
			var e: ATEntry = _entries[id]
			if not e.alive:
				continue
			if e.at_progress >= 100.0:
				ready_ids.append(id)
			else:
				var gap := (100.0 - e.at_progress) / e.effective_speed()
				if gap < min_gap:
					min_gap = gap

		if not ready_ids.is_empty():
			ready_ids.sort_custom(func(a: StringName, b: StringName) -> bool:
				var ea: ATEntry = _entries[a]
				var eb: ATEntry = _entries[b]
				if not is_equal_approx(ea.at_progress, eb.at_progress):
					return ea.at_progress > eb.at_progress
				if ea.is_player != eb.is_player:
					return ea.is_player
				return ea.effective_speed() > eb.effective_speed()
			)
			var chosen_id := ready_ids[0]
			var chosen: ATEntry = _entries[chosen_id]
			_emit_order()
			return {
				"unit_id": chosen_id,
				"type": "cast_resolve" if chosen.is_casting else "normal",
				"skill_id": chosen.cast_skill_id,
				"target_cell": chosen.cast_target_cell,
			}

		if is_inf(min_gap):
			break

		for id in _entries:
			var e: ATEntry = _entries[id]
			if e.alive:
				e.at_progress += e.effective_speed() * min_gap

	return {}

func consume_turn(unit_id: StringName, extra_delay_at: float = 0.0, keep_overflow_ratio: float = 0.15) -> void:
	if not _entries.has(unit_id):
		return
	var e: ATEntry = _entries[unit_id]
	var overflow := maxf(0.0, e.at_progress - 100.0) * keep_overflow_ratio
	e.at_progress = clampf(overflow - extra_delay_at, -50.0, 99.0)
	e.is_casting = false
	e.cast_skill_id = &""
	_emit_order()

func request_s_craft_interrupt(unit_id: StringName, is_boss_override: bool = false) -> bool:
	if not _entries.has(unit_id):
		return false
	var e: ATEntry = _entries[unit_id]
	if not e.alive:
		return false
	if _turn_interrupt_used_this_round and not is_boss_override:
		return false
	e.s_craft_queued = true
	_turn_interrupt_used_this_round = true
	_emit_order()
	return true

func modify_at(unit_id: StringName, delta_at: float) -> void:
	if not _entries.has(unit_id):
		return
	var e: ATEntry = _entries[unit_id]
	if not e.alive:
		return
	e.at_progress = clampf(e.at_progress + delta_at, -50.0, 150.0)
	_emit_order()

## O-04: Delay rule — positive AT delay (pushing the target back). A single target
## can only be delayed MAX_DELAY_PER_TARGET times per battle; further delays are
## rejected (returns false) so slow units cannot be permanently locked out.
func apply_delay(unit_id: StringName, amount: float) -> bool:
	if amount <= 0.0 or not _entries.has(unit_id):
		return false
	var e: ATEntry = _entries[unit_id]
	if not e.alive:
		return false
	var used := int(_delay_counts.get(unit_id, 0))
	if used >= MAX_DELAY_PER_TARGET:
		return false
	_delay_counts[unit_id] = used + 1
	e.at_progress = clampf(e.at_progress - amount, -50.0, 150.0)
	_emit_order()
	return true

## O-04: Haste path A — instant AT progress ("瞬移 +35 进度").
func apply_haste_progress(unit_id: StringName, amount_at: float) -> bool:
	if amount_at <= 0.0 or not _entries.has(unit_id):
		return false
	if not _entries[unit_id].alive:
		return false
	modify_at(unit_id, amount_at)
	return true

## O-04: Haste path B — temporary speed boost ("加速 +30% 速度"), lasting `rounds`
## round resets. Re-applying refreshes duration and keeps the stronger bonus.
func apply_haste_speed(unit_id: StringName, bonus_pct: float, rounds: int) -> bool:
	if bonus_pct <= 0.0 or rounds <= 0 or not _entries.has(unit_id):
		return false
	var e: ATEntry = _entries[unit_id]
	if not e.alive:
		return false
	e.haste_speed_bonus = maxf(e.haste_speed_bonus, bonus_pct)
	e.haste_rounds_left = maxi(e.haste_rounds_left, rounds)
	_emit_order()
	return true

func get_delay_count(unit_id: StringName) -> int:
	return int(_delay_counts.get(unit_id, 0))

## Restores per-unit battle state onto a queue (used by read-only preview clones).
func set_entry_buffs(unit_id: StringName, delay_count: int, haste_bonus: float, haste_rounds: int) -> void:
	if not _entries.has(unit_id):
		return
	if delay_count <= 0:
		_delay_counts.erase(unit_id)
	else:
		_delay_counts[unit_id] = delay_count
	var e: ATEntry = _entries[unit_id]
	e.haste_speed_bonus = maxf(0.0, haste_bonus)
	e.haste_rounds_left = maxi(0, haste_rounds)

func begin_cast(unit_id: StringName, skill_id: StringName, target_cell: Vector2i, cast_start_at: float = 25.0) -> void:
	if not _entries.has(unit_id):
		return
	var e: ATEntry = _entries[unit_id]
	e.is_casting = true
	e.cast_skill_id = skill_id
	e.cast_target_cell = target_cell
	e.at_progress = clampf(cast_start_at, 0.0, 99.0)
	_emit_order()

func cancel_cast_if_needed(unit_id: StringName, knockback_tiles: int, is_stunned: bool, reason: StringName = &"disrupted") -> bool:
	if not _entries.has(unit_id):
		return false
	var e: ATEntry = _entries[unit_id]
	if not e.is_casting:
		return false
	if knockback_tiles >= 2 or is_stunned:
		e.is_casting = false
		e.cast_skill_id = &""
		e.at_progress = maxf(0.0, e.at_progress - 20.0)
		interrupt_triggered.emit(unit_id, reason)
		_emit_order()
		return true
	return false

func preview_order(slots: int = 8) -> Array[Dictionary]:
	var sim: Array[ATEntry] = []
	for id in _entries:
		var src: ATEntry = _entries[id]
		if not src.alive:
			continue
		var copy := ATEntry.new(src.unit_id, src.is_player, src.speed, src.at_progress)
		copy.is_casting = src.is_casting
		copy.s_craft_queued = src.s_craft_queued
		copy.haste_speed_bonus = src.haste_speed_bonus
		copy.haste_rounds_left = src.haste_rounds_left
		sim.append(copy)

	var result: Array[Dictionary] = []
	for i in range(sim.size() - 1, -1, -1):
		if sim[i].s_craft_queued:
			result.append({"unit_id": sim[i].unit_id, "is_player": sim[i].is_player, "tag": "S-CRAFT"})
			sim[i].s_craft_queued = false
			sim[i].at_progress = 0.0

	var guard := 0
	while result.size() < slots and guard < 400 and not sim.is_empty():
		guard += 1
		var ready: Array[ATEntry] = []
		var min_gap := INF
		for e in sim:
			if e.at_progress >= 100.0:
				ready.append(e)
			else:
				var gap := (100.0 - e.at_progress) / e.effective_speed()
				if gap < min_gap:
					min_gap = gap
		if ready.is_empty():
			for e in sim:
				e.at_progress += e.effective_speed() * min_gap
			continue
		ready.sort_custom(func(a: ATEntry, b: ATEntry) -> bool:
			if not is_equal_approx(a.at_progress, b.at_progress):
				return a.at_progress > b.at_progress
			if a.is_player != b.is_player:
				return a.is_player
			return a.effective_speed() > b.effective_speed()
		)
		var actor := ready[0]
		result.append({
			"unit_id": actor.unit_id,
			"is_player": actor.is_player,
			"tag": "CAST" if actor.is_casting else "NORMAL",
		})
		actor.is_casting = false
		actor.at_progress = 0.0
	return result

func _pop_queued_s_craft() -> Dictionary:
	for id in _entries:
		var e: ATEntry = _entries[id]
		if e.alive and e.s_craft_queued:
			e.s_craft_queued = false
			_emit_order()
			return {"unit_id": id, "type": "s_craft", "skill_id": &"", "target_cell": Vector2i(-1, -1)}
	return {}

func _emit_order() -> void:
	var order: Array[StringName] = []
	for item in preview_order(8):
		order.append(item["unit_id"])
	queue_updated.emit(order)
