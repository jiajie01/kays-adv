class_name TideResonanceSystem
extends RefCounted

## V4-01 溟月（hero_2 · 海嗣术士）的补给联动与「潮汐共鸣池」规则层。
## 纯逻辑 RefCounted：不改动 scripts/combat/ 里的核心战斗数学，
## 补给校验 / 降格 / 透支 / 认错态 / 羁绊全部在表现与调律层调用本类处理。

const TIDE_HERO_ID: StringName = &"hero_2"
const TIDE_ROLE: StringName = &"tide_sorceress"

## 队伍补给（白饭）阈值。
const SUPPLY_SUFFICIENT_THRESHOLD: int = 3
const SUPPLY_LOW_THRESHOLD: int = 1

## 潮汐共鸣被动：补给充足时施法 / 调律的行动条微幅加速（AT）。
const CAST_HASTE_AT: float = 6.0
## 共鸣残响（羁绊 Lv.3 解锁）额外加速。
const ECHO_HASTE_AT: float = 2.0
const ECHO_BOND_LEVEL: int = 3
## 营地扎营时放大的降压收益（溟月在队且补给充足）。
const CAMP_STRESS_BONUS: int = 4
## V4-03P (V4-03 residual #2): 溟月在队且补给充足时，营地休整额外回复 10% 最大 HP
## （潮汐汤勺分饭）。仅叠加到 CampResolver 的 camp_heal_bonus，不改 HEAL_RATIO。
const CAMP_HEAL_BONUS: float = 0.15

## 示弱 / 认错态：承伤容错下降与行动条补偿。
const WEAK_ROUNDS: int = 2
const WEAK_DAMAGE_TAKEN_MULT: float = 1.25
const INTERRUPT_CP_REFUND_RATIO: float = 0.5
const RETREAT_CP_REFUND_RATIO: float = 0.3
const MAX_BOND_LEVEL: int = 5
const MAX_CP: int = 100

const APOLOGY_LABEL: String = "认错…"
const APOLOGY_LINES_BASE: PackedStringArray = [
	"对不起，白饭不够，潮汐要散掉啦……",
	"唔……共鸣频道发虚，我马上把潮汐收回来。",
	"收到，先省着用白饭，我会把节奏稳住。",
]
const APOLOGY_LINES_ECHO: PackedStringArray = [
	"对不起，但共鸣残响还连着，我还能再撑一下！",
	"潮汐的余音还没断……这次换我护住大家。",
]


## ---------- Identity & supply thresholds ----------


static func is_tide_sorceress(unit_id: StringName, unit: Dictionary = {}) -> bool:
	if unit_id == TIDE_HERO_ID:
		return true
	return StringName(str(unit.get("role", ""))) == TIDE_ROLE


static func roster_has_tide_sorceress(roster: Array) -> bool:
	for unit in roster:
		if unit is Dictionary and is_tide_sorceress(StringName(str((unit as Dictionary).get("id", ""))), unit as Dictionary):
			return true
	return false


static func is_supply_sufficient(supplies: int) -> bool:
	return supplies >= SUPPLY_SUFFICIENT_THRESHOLD


static func is_supply_low(supplies: int) -> bool:
	return supplies <= SUPPLY_LOW_THRESHOLD


## Resolves how a skill behaves against current party supplies.
## Returns { allowed, spec, supplies_cost, downgraded, overdraft, style, reason }.
static func prepare_skill(spec: Dictionary, supplies: int) -> Dictionary:
	var style := str(spec.get("supply_style", "strict"))
	var cost := maxi(0, int(spec.get("supplies_cost", 0)))
	var out := {
		"allowed": true,
		"spec": spec,
		"supplies_cost": cost,
		"downgraded": false,
		"overdraft": false,
		"style": style,
		"reason": &"",
	}
	if cost <= 0:
		return out
	var available := maxi(0, supplies)
	if style == "optional":
		if available < cost:
			var eff: Dictionary = spec.duplicate(true)
			var fb = spec.get("supply_fallback", {})
			if fb is Dictionary:
				for key in (fb as Dictionary).keys():
					eff[key] = (fb as Dictionary)[key]
			eff["supplies_cost"] = 0
			eff["supply_style"] = "strict"
			out["spec"] = eff
			out["supplies_cost"] = 0
			out["downgraded"] = true
			out["reason"] = &"downgraded"
		return out
	if style == "overdraft":
		out["supplies_cost"] = mini(available, cost)
		if available < cost:
			out["overdraft"] = true
			out["reason"] = &"overdraft"
		return out
	# strict (default)
	if available < cost:
		out["allowed"] = false
		out["supplies_cost"] = 0
		out["reason"] = &"insufficient_supplies"
	return out


## ---------- Tide resonance passive ----------


static func cast_haste_at(bond_level: int = 1) -> float:
	return CAST_HASTE_AT + (ECHO_HASTE_AT if bond_level >= ECHO_BOND_LEVEL else 0.0)


static func camp_bonuses_for(roster: Array, supplies: int, base_bonuses: Dictionary = {}) -> Dictionary:
	var out := base_bonuses.duplicate(true)
	if not is_supply_sufficient(supplies):
		return out
	if not roster_has_tide_sorceress(roster):
		return out
	out["camp_stress_bonus"] = int(out.get("camp_stress_bonus", 0)) + CAMP_STRESS_BONUS
	out["camp_heal_bonus"] = float(out.get("camp_heal_bonus", 0.0)) + CAMP_HEAL_BONUS
	return out


## ---------- Weak / apology (认错) state ----------


static func weak_rounds_for(supplies_after: int, overdraft: bool = false) -> int:
	if overdraft or is_supply_low(supplies_after):
		return WEAK_ROUNDS
	return 0


static func apology_line(bond_level: int = 1, rng: RandomNumberGenerator = null) -> String:
	var pool: Array[String] = []
	for line in APOLOGY_LINES_BASE:
		pool.append(line)
	if bond_level >= ECHO_BOND_LEVEL:
		for line in APOLOGY_LINES_ECHO:
			pool.append(line)
	if pool.is_empty():
		return ""
	var idx := 0
	if rng != null:
		idx = rng.randi_range(0, pool.size() - 1)
	return pool[idx]


static func apply_apology(unit: Dictionary, reason: StringName, bond_level: int = 1, rng: RandomNumberGenerator = null) -> Dictionary:
	var line := apology_line(bond_level, rng)
	unit["tide_weak_rounds"] = maxi(int(unit.get("tide_weak_rounds", 0)), WEAK_ROUNDS)
	unit["tide_apology_state"] = true
	unit["tide_apology_reason"] = reason
	return {"line": line, "weak_rounds": int(unit["tide_weak_rounds"]), "reason": reason}


static func tick_weak_round(unit: Dictionary) -> bool:
	## Returns true when the weak state just expired.
	var rounds := int(unit.get("tide_weak_rounds", 0))
	if rounds <= 0:
		return false
	rounds -= 1
	unit["tide_weak_rounds"] = rounds
	if rounds <= 0:
		unit["tide_apology_state"] = false
		unit.erase("tide_apology_reason")
		return true
	return false


static func clear_weak_state(unit: Dictionary) -> void:
	unit["tide_weak_rounds"] = 0
	unit["tide_apology_state"] = false
	unit.erase("tide_apology_reason")


## Weak state: incoming damage on the tide sorceress is amplified by +25%.
## Core resolver stays untouched; this post-processes its damage events in the
## presentation layer (returns the original array untouched when no change).
static func amplify_weak_damage(events: Array[Dictionary], unit_states: Dictionary, weak_uid: StringName = TIDE_HERO_ID) -> Array[Dictionary]:
	if not unit_states.has(weak_uid):
		return events
	var unit: Dictionary = unit_states[weak_uid]
	if int(unit.get("tide_weak_rounds", 0)) <= 0:
		return events
	# Core resolver may already have appended a `downed` event for this unit (lethal hit);
	# never duplicate it when the +25% push finishes the unit off or confirms the kill.
	var has_downed := false
	for ev in events:
		if StringName(str(ev.get("type", ""))) == &"downed" and StringName(str(ev.get("unit_id", ""))) == weak_uid:
			has_downed = true
			break
	var out: Array[Dictionary] = []
	var changed := false
	for ev in events:
		if StringName(str(ev.get("type", ""))) == &"damage" and StringName(str(ev.get("unit_id", ""))) == weak_uid:
			var amount := int(ev.get("amount", 0))
			var extra := int(round(float(amount) * (WEAK_DAMAGE_TAKEN_MULT - 1.0)))
			if extra > 0 and amount > 0:
				var before_hp := int(unit.get("hp", 0))
				# Event `hp` is the resolver's post-hit HP; <= 0 means the core resolver
				# already killed the unit, so the weak bonus only updates the shown amount.
				var event_hp := int(ev.get("hp", before_hp))
				var after_hp := 0 if event_hp <= 0 else maxi(0, before_hp - extra)
				unit["hp"] = after_hp
				var amplified: Dictionary = ev.duplicate()
				amplified["amount"] = amount + extra
				amplified["hp"] = after_hp
				amplified["weak_amplified"] = true
				out.append(amplified)
				changed = true
				if after_hp <= 0 and not has_downed:
					out.append({"type": &"downed", "unit_id": weak_uid})
					has_downed = true
				continue
		out.append(ev)
	return out if changed else events


static func refund_cp(unit: Dictionary, cp_spent: int, ratio: float) -> int:
	## Refunds part of a spent CP cost (cast interrupted / retreat stop-loss).
	if cp_spent <= 0 or ratio <= 0.0 or int(unit.get("hp", 0)) <= 0:
		return 0
	var refund := int(round(float(cp_spent) * ratio))
	var before := int(unit.get("cp", 0))
	var after := mini(MAX_CP, before + refund)
	unit["cp"] = after
	return after - before


## ---------- Meta (cross-cycle) vs Cycle Local boundary ----------


static func ensure_meta(state: CycleStateData) -> void:
	if state == null:
		return
	if not state.hero_bond_levels.has("hero_2"):
		state.hero_bond_levels["hero_2"] = 1


static func bond_level(state: CycleStateData) -> int:
	if state == null:
		return 1
	return maxi(1, int(state.hero_bond_levels.get("hero_2", 1)))


static func is_echo_unlocked(state: CycleStateData) -> bool:
	return bond_level(state) >= ECHO_BOND_LEVEL


## Camp rest deepens the Meta bond (capped); persists across cycles in hero_bond_levels.
static func register_camp_bond(state: CycleStateData) -> int:
	if state == null:
		return 1
	ensure_meta(state)
	var lv := clampi(int(state.hero_bond_levels.get("hero_2", 1)) + 1, 1, MAX_BOND_LEVEL)
	state.hero_bond_levels["hero_2"] = lv
	return lv


## Cycle Local temporary states reset on a new cycle (supplies/HP restore separately).
static func reset_cycle_local(roster: Array) -> void:
	for unit in roster:
		if unit is Dictionary:
			clear_weak_state(unit as Dictionary)
			(unit as Dictionary).erase("tide_last_cp_spent")


static func town_bond_hint(roster: Array, state: CycleStateData) -> String:
	if state == null or not roster_has_tide_sorceress(roster):
		return ""
	return "溟月羁绊 Lv.%d" % bond_level(state)
