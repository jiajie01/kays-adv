class_name PartyFormation
extends RefCounted

## V4-03P (V4-03 residual #2): pure battle-start formation for the player party.
##
## Frontline heroes (non-backline roles, sturdiest first) take the centre front
## cell (1,1) directly facing the enemy line; backline casters / support
## (e.g. Mingyue `tide_sorceress`) start one tile behind on (0,1). Because the
## enemy AI targets the NEAREST hero, the frontline soaks single-target attacks
## and the fragile backline is only exposed once the frontline falls. This file
## holds no combat math and never mutates roster entries.

## Roles that belong in the back row. Protagonist jobs (vanguard_breaker /
## job_mage / job_archer) keep the front slot: they are the sturdier anchor
## (>= 36 max HP vs Mingyue's 32) and carry the party's push/tether toolkit.
const BACKLINE_ROLES: Array[StringName] = [&"tide_sorceress", &"caster", &"support", &"healer", &"ranged"]

## Single-hero party keeps the legacy (1,0) start: with nobody to protect it makes
## no difference to enemy targeting, and it preserves solo line-attack geometry
## (e.g. archer piercing shot from (1,0) cutting diagonally through (5,1)->(6,2)).
const SOLO_CELL: Vector2i = Vector2i(1, 0)
const FRONT_ORDER: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, 0), Vector2i(1, 2)]
const BACK_ORDER: Array[Vector2i] = [Vector2i(0, 1), Vector2i(0, 0), Vector2i(0, 2)]
const OVERFLOW_ORDER: Array[Vector2i] = [Vector2i(2, 1), Vector2i(2, 0), Vector2i(2, 2)]
const BACK_ROW_ORDER: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, 0), Vector2i(1, 2), Vector2i(0, 1), Vector2i(0, 0), Vector2i(0, 2)]


## True when the hero prefers the back row. An explicit `formation_row`
## ("back" / "front") overrides the role lookup for future companions.
static func is_backline(hero: Dictionary) -> bool:
	var explicit := str(hero.get("formation_row", ""))
	if explicit == "back":
		return true
	if explicit == "front":
		return false
	return BACKLINE_ROLES.has(StringName(str(hero.get("role", ""))))


## Placement order: frontline first (higher max_hp first, roster index breaks
## ties), then backline in roster order.
static func placement_order(roster: Array) -> Array:
	var indexed: Array = []
	for i in range(roster.size()):
		var hero_var: Variant = roster[i]
		if not (hero_var is Dictionary):
			continue
		var hero: Dictionary = hero_var
		if StringName(str(hero.get("id", ""))) == &"":
			continue
		indexed.append({
			"idx": i,
			"hero": hero,
			"back": 1 if is_backline(hero) else 0,
			"hp": int(hero.get("max_hp", 0)),
		})
	indexed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["back"]) != int(b["back"]):
			return int(a["back"]) < int(b["back"])
		if int(a["hp"]) != int(b["hp"]):
			return int(a["hp"]) > int(b["hp"])
		return int(a["idx"]) < int(b["idx"])
	)
	var out: Array = []
	for item in indexed:
		out.append(item["hero"])
	return out


## V4-03P: enemy single-target focus rule (shared by BattleScene and balance_sim).
## Picks the living hero closest (Manhattan) to `origin`; equal distance goes to
## the hero with the higher max_hp (frontline tank) instead of board iteration
## order, so a fragile backline caster is never focused over a tank as close.
## Dead heroes (hp <= 0) are never valid targets.
static func pick_enemy_target(origin: Vector2i, player_cells: Dictionary, unit_states: Dictionary) -> Vector2i:
	var target_cell := Vector2i(-1, -1)
	var best_dist := INF
	var best_max_hp := -1
	for cell_var in player_cells:
		var cell: Vector2i = cell_var
		var uid := StringName(str(player_cells[cell]))
		if not unit_states.has(uid):
			continue
		var unit: Dictionary = unit_states[uid]
		if not bool(unit.get("is_player", false)) or int(unit.get("hp", 0)) <= 0:
			continue
		var dist := absi(cell.x - origin.x) + absi(cell.y - origin.y)
		var max_hp := int(unit.get("max_hp", 0))
		if dist < best_dist or (dist == best_dist and max_hp > best_max_hp):
			best_dist = dist
			best_max_hp = max_hp
			target_cell = cell
	return target_cell


## Maps each roster unit id (StringName) to its preferred battle-start cell.
## Solo party -> (1,0). With 2+ heroes: backline -> (0,1) (then 0,0 / 0,2),
## frontline -> (1,1) (then 1,0 / 1,2), overflow -> x=2 column; every hero gets a
## distinct cell. Terrain legality is checked by BattleScene when it calls
## GridBoard.place_unit (it falls back to scanning x < 3 if a preferred cell is blocked).
static func assign_cells(roster: Array) -> Dictionary:
	var ordered: Array = placement_order(roster)
	var out: Dictionary = {}
	if ordered.size() == 1:
		out[StringName(str((ordered[0] as Dictionary).get("id", "")))] = SOLO_CELL
		return out
	var used: Dictionary = {}
	for hero_var in ordered:
		var hero: Dictionary = hero_var
		var uid := StringName(str(hero.get("id", "")))
		if uid == &"" or out.has(uid):
			continue
		var prefs: Array = []
		if is_backline(hero):
			prefs.append_array(BACK_ORDER)
			prefs.append_array(FRONT_ORDER)
		else:
			prefs.append_array(FRONT_ORDER)
			prefs.append_array(BACK_ORDER)
		prefs.append_array(OVERFLOW_ORDER)
		for cell_var in prefs:
			var cell: Vector2i = cell_var
			if not used.has(cell):
				used[cell] = true
				out[uid] = cell
				break
	return out
