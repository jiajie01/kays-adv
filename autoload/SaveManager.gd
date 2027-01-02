extends Node

## Autoload: persists CycleStateData to user://save_slot_1.tres.
## State-only responsibilities; no scene tree animation or presentation logic.

const SAVE_PATH: String = "user://save_slot_1.tres"
const CORRUPT_BACKUP_NAME: String = "save_slot_1.corrupt.bak"
const SESSION_SIDECAR_SUFFIX: String = ".session.json"
const SESSION_SNAPSHOT_VERSION: int = 1
const SESSION_SIDECAR_SCHEMA_VERSION: int = 2
## CycleStateData @export names (+ legacy aliases) that must never live in the
## runtime sidecar; route/light/supplies/roster snapshot fields are Cycle Local.
const SIDECAR_FORBIDDEN_META_KEYS: PackedStringArray = [
	"cycle_number", "unlocked_endings", "permanent_flags", "building_levels",
	"hero_bond_levels", "legacy_tokens", "legacy_progress", "carried_item_ids",
	"protagonist_job_id", "talent_points", "unlocked_talents", "talents",
	"current_day", "doom_day_limit", "gold", "reputation", "world_flags",
	"roster_runtime", "quest_states",
]

signal save_finished(ok: bool, path: String, reason: StringName)
signal load_finished(ok: bool, reason: StringName)


func save_game(state: CycleStateData = null, path: String = SAVE_PATH) -> bool:
	var target: CycleStateData = state
	if target == null:
		var gs: Node = GameState
		if gs != null and gs.has_method("get_cycle_state"):
			target = gs.call("get_cycle_state") as CycleStateData

	var reason := validate_state(target)
	if reason != &"":
		save_finished.emit(false, path, reason)
		return false

	var err: int = ResourceSaver.save(target, path)
	var ok := err == OK
	save_finished.emit(ok, path, (reason if not ok else &""))
	return ok


func load_game(path: String = SAVE_PATH) -> Dictionary:
	var fallback := CycleStateData.new()
	if not FileAccess.file_exists(path):
		load_finished.emit(false, &"missing_file")
		return {"ok": false, "state": fallback, "reason": &"missing_file"}

	# Pre-check plain-text header before ResourceLoader.load() so corrupt non-.tres
	# payloads are quarantined without emitting engine-level Parse Error noise.
	if not _looks_like_text_resource(path):
		_quarantine_corrupt(path)
		load_finished.emit(false, &"unreadable_resource")
		return {"ok": false, "state": fallback, "reason": &"unreadable_resource"}

	var res: Resource = ResourceLoader.load(path, "CycleStateData", ResourceLoader.CACHE_MODE_IGNORE)
	if not (res is CycleStateData):
		_quarantine_corrupt(path)
		load_finished.emit(false, &"unreadable_resource")
		return {"ok": false, "state": fallback, "reason": &"unreadable_resource"}

	var state := res as CycleStateData
	var reason := validate_state(state)
	if reason != &"":
		_quarantine_corrupt(path)
		load_finished.emit(false, reason)
		return {"ok": false, "state": fallback, "reason": reason}

	_apply_to_game_state(state)
	load_finished.emit(true, &"")
	return {"ok": true, "state": state, "reason": &""}


func has_save(path: String = SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


func validate_state(state: CycleStateData) -> StringName:
	if state == null:
		return &"null_state"
	if state.cycle_number < 1:
		return &"invalid_cycle_number"
	if state.current_day < 1:
		return &"invalid_current_day"
	if state.doom_day_limit < 1:
		return &"invalid_doom_day_limit"
	if state.gold < 0:
		return &"invalid_gold"
	if state.legacy_tokens < 0:
		return &"invalid_legacy_tokens"
	if state.legacy_progress < 0 or state.legacy_progress >= FacilitySystem.LEGACY_REP_PER_TOKEN:
		return &"invalid_legacy_progress"
	if not (state.building_levels is Dictionary):
		return &"invalid_building_levels"
	if not (state.hero_bond_levels is Dictionary):
		return &"invalid_hero_bond_levels"
	if not (state.roster_runtime is Dictionary):
		return &"invalid_roster_runtime"
	if not (state.quest_states is Dictionary):
		return &"invalid_quest_states"
	if not (state.unlocked_endings is Array):
		return &"invalid_unlocked_endings"
	if not (state.permanent_flags is Array):
		return &"invalid_permanent_flags"
	if not (state.world_flags is Array):
		return &"invalid_world_flags"
	if not (state.carried_item_ids is Array):
		return &"invalid_carried_item_ids"
	for item_id in state.carried_item_ids:
		if str(item_id).is_empty():
			return &"invalid_carried_item_entry"
	if String(state.protagonist_job_id) == "" or not JobTalentSystem.is_valid_job(state.protagonist_job_id):
		return &"invalid_protagonist_job_id"
	if state.talent_points < 0:
		return &"invalid_talent_points"
	if not (state.unlocked_talents is Array):
		return &"invalid_unlocked_talents"
	for key in state.quest_states.keys():
		if not (state.quest_states[key] is Dictionary):
			return &"invalid_quest_runtime"
	return &""


func _apply_to_game_state(state: CycleStateData) -> void:
	var gs: Node = GameState
	if gs != null and gs.has_method("set_cycle_state"):
		gs.call("set_cycle_state", state)


func _quarantine_corrupt(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path.get_base_dir())
	if dir == null:
		return
	var file_name := path.get_file()
	if file_name.is_empty():
		return
	if dir.file_exists(CORRUPT_BACKUP_NAME):
		dir.remove(CORRUPT_BACKUP_NAME)
	if dir.file_exists(file_name):
		var err: int = dir.rename(file_name, CORRUPT_BACKUP_NAME)
		if err != OK:
			dir.remove(file_name)


func _looks_like_text_resource(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var first_line := f.get_line()
	f.close()
	return first_line.strip_edges().begins_with("[")


## ---------- Session runtime snapshot (roster HP/CP/stress, light, supplies, node) ----------


func session_snapshot_path(state_path: String = SAVE_PATH) -> String:
	var base := state_path.get_basename()
	return base + SESSION_SIDECAR_SUFFIX


func capture_session_snapshot(session) -> Dictionary:
	if session == null:
		return {}
	var inventory_rows: Array[String] = []
	for item_id in session.inventory_ids:
		inventory_rows.append(str(item_id))
	var roster_rows: Array = []
	for hero in session.roster:
		roster_rows.append({
			"id": str(hero.get("id", "")),
			"hp": int(hero.get("hp", 0)),
			"cp": int(hero.get("cp", 0)),
			"stress": int(hero.get("stress", 0)),
			# V4-01: Cycle Local temporary tide states (weak / apology) live in the sidecar.
			"tide_weak_rounds": int(hero.get("tide_weak_rounds", 0)),
			"tide_apology_state": bool(hero.get("tide_apology_state", false)),
		})
	var route_id_str := str(session.route_id)
	var node_index := int(session.current_node)
	var current_node_id_str := ""
	if node_index >= 0:
		# V4-21: read the session's live node list first so mid-branch saves
		# store the spliced branch node id (not the unspliced mainline node).
		var route_nodes: Array = session.dungeon_nodes
		if route_nodes.is_empty():
			route_nodes = RouteTemplates.nodes_for(StringName(route_id_str))
		if node_index < route_nodes.size():
			current_node_id_str = str((route_nodes[node_index] as Dictionary).get("id", ""))
			if current_node_id_str.is_empty():
				current_node_id_str = str(node_index)
	return {
		"version": SESSION_SNAPSHOT_VERSION,
		"snapshot_version": SESSION_SIDECAR_SCHEMA_VERSION,
		"roster": roster_rows,
		"light": int(session.light_system.light),
		"supplies": int(session.light_system.supplies),
		"steps": int(session.light_system.steps),
		"torch_lit": bool(session.light_system.torch_lit),
		"current_node": int(session.current_node),
		"battles_won": int(session.battles_won),
		"retreats": int(session.retreats),
		"pending_boss_id": str(session.pending_boss_id),
		# V4-02: selected normal encounter id (dungeon routing) persisted with the sidecar.
		"pending_encounter_id": str(session.pending_encounter_id),
		# V3-06 anti-farming / expedition economy state persisted alongside .tres
		"expedition_active": bool(session.expedition_active),
		"claimed_treasures": session.claimed_treasures.duplicate(true),
		"cleared_battle_loot": session.cleared_battle_loot.duplicate(true),
		"run_gold_earned": int(session.run_gold_earned),
		"economy_cycle_number": int(session.economy_cycle_number),
		# V4-08: route template + Cycle Local consumables and once-per-cycle shrine claims.
		"route_id": route_id_str,
		# V4-33: seed of the procedural map variant; 0 = legacy fixed template.
		"map_seed": int(session.map_seed),
		"current_route_id": route_id_str,
		"current_node_id": current_node_id_str,
		# V4-13: stationed town (city A departure -> city B arrival) persisted too.
		"current_town_id": str(session.current_town_id),
		# V4-21: cave detour splice state persisted for mid-branch saves.
		"side_branch_taken": bool(session.side_branch_taken),
		"inventory_ids": inventory_rows,
		"claimed_shrines": session.claimed_shrines.duplicate(true),
		"shrine_cycle_number": int(session.shrine_cycle_number),
		# V4-16: Cycle Local town market purchase counts (keyed by str(offer_id)).
		"market_purchases": session.market_purchases.duplicate(true),
		# V4-52: encounter layer run history + bypass tally live only in the
		# sidecar (Cycle Local): which nodes were bypassed / already cleared.
		"encounter_history": _sanitize_encounter_history(_session_meta(session, "encounter_history", [])),
		"bypass_count": maxi(0, _safe_int(_session_meta(session, "bypass_count", 0), 0)),
	}


## V4-52: reads an encounter-layer run field from the session's runtime meta
## (GameSession.gd stays untouched; DungeonMap writes these keys).
static func _session_meta(session, key: String, fallback: Variant) -> Variant:
	if session == null:
		return fallback
	if session.has_meta(key):
		return session.get_meta(key)
	return fallback


static func _sanitize_encounter_history(raw: Variant) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for entry in (raw as Array):
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var action := str(d.get("action", ""))
		if action != "bypassed" and action != "defeated":
			continue
		var route := str(d.get("route", ""))
		var node := str(d.get("node", ""))
		if route.is_empty() or node.is_empty():
			continue
		out.append({
			"cycle": maxi(1, _safe_int(d.get("cycle", 1), 1)),
			"route": route,
			"node": node,
			"action": action,
		})
	return out


static func _safe_int(value: Variant, fallback: int) -> int:
	if value is int or value is float:
		return int(value)
	if value is String and (value as String).is_valid_int():
		return int(value)
	return fallback


## Route conflict priority (unchanged): a valid route_id wins over
## current_route_id; current_route_id is the fallback when route_id is missing
## or unknown; unknown values yield &"" and leave session.route_id untouched.
static func resolve_snapshot_route_id(snap: Dictionary) -> StringName:
	var snap_route := StringName(str(snap.get("route_id", "")))
	if RouteTemplates.is_valid_route(snap_route):
		return snap_route
	var alias_route := StringName(str(snap.get("current_route_id", "")))
	if RouteTemplates.is_valid_route(alias_route):
		return alias_route
	return &""


## Read-only Meta/Cycle Local isolation check for canonical sidecar dictionaries.
## Returns &"" on success, or a StringName reason describing the first violation.
static func validate_sidecar_isolation(snap: Dictionary) -> StringName:
	if snap.is_empty():
		return &"empty_sidecar"
	for key in SIDECAR_FORBIDDEN_META_KEYS:
		if snap.has(key):
			return &"forbidden_meta_field"
	if snap.get("supplies") == null:
		return &"missing_supplies"
	if snap.get("light") == null:
		return &"missing_light"
	if not snap.has("route_id"):
		return &"missing_route_id"
	if not (snap.get("roster") is Array):
		return &"missing_roster"
	if snap.get("current_node") == null and str(snap.get("current_node_id", "")).is_empty():
		return &"missing_position"
	if resolve_snapshot_route_id(snap) == &"":
		return &"invalid_sidecar_route"
	return &""


static func sidecar_summary(snap: Dictionary) -> Dictionary:
	var forbidden: Array[String] = []
	var missing: Array[String] = []
	for key in SIDECAR_FORBIDDEN_META_KEYS:
		if snap.has(key):
			forbidden.append(key)
	for req in ["supplies", "light", "route_id", "roster"]:
		if not snap.has(req):
			missing.append(req)
	if snap.get("current_node") == null and str(snap.get("current_node_id", "")).is_empty():
		missing.append("current_node")
	return {
		"valid": validate_sidecar_isolation(snap) == &"",
		"reason": validate_sidecar_isolation(snap),
		"forbidden_keys": forbidden,
		"missing_keys": missing,
		"route_id": str(resolve_snapshot_route_id(snap)),
		"supplies": maxi(0, _safe_int(snap.get("supplies"), 0)),
		"light": clampi(_safe_int(snap.get("light"), 0), 0, LightSystem.MAX_LIGHT),
		"snapshot_version": int(snap.get("snapshot_version", 1)),
	}


func apply_session_snapshot(session, snap: Dictionary) -> bool:
	if session == null or snap.is_empty():
		return false
	if _safe_int(snap.get("version", 0), 0) != SESSION_SNAPSHOT_VERSION:
		return false
	if not (snap.get("roster") is Array):
		return false
	var has_node_position := snap.get("current_node") != null or not str(snap.get("current_node_id", "")).is_empty()
	if snap.get("light") == null or snap.get("supplies") == null or not has_node_position:
		return false

	# Sync job/talent-driven max_hp & skills from loaded .tres Meta BEFORE clamping HP below,
	# so job-specific HP values restore against the correct max_hp after dual-file load.
	var gs: Node = GameState
	if session.has_method("apply_job_talents") and gs != null and gs.has_method("get_cycle_state"):
		session.call("apply_job_talents", gs.call("get_cycle_state"), false)

	# Update existing roster dictionaries in place so references held by views stay valid.
	for saved_hero in snap["roster"]:
		if not (saved_hero is Dictionary) or not saved_hero.has("id"):
			continue
		var hid := StringName(str(saved_hero["id"]))
		for hero in session.roster:
			if StringName(str(hero.get("id", ""))) == hid:
				var max_hp := maxi(1, int(hero.get("max_hp", 1)))
				hero["hp"] = clampi(int(saved_hero.get("hp", hero.get("hp", max_hp))), 0, max_hp)
				hero["cp"] = clampi(int(saved_hero.get("cp", hero.get("cp", 0))), 0, 100)
				hero["stress"] = clampi(int(saved_hero.get("stress", hero.get("stress", 0))), 0, 100)
				hero["tide_weak_rounds"] = clampi(int(saved_hero.get("tide_weak_rounds", 0)), 0, 10)
				hero["tide_apology_state"] = bool(saved_hero.get("tide_apology_state", false))
				break

	var ls = session.light_system
	ls.light = clampi(_safe_int(snap["light"], ls.light), 0, LightSystem.MAX_LIGHT)
	# Supplies have no upper cap (market/quest bonuses may exceed STARTING_SUPPLIES),
	# only the non-negative floor; light stays clamped to 0..LightSystem.MAX_LIGHT.
	ls.supplies = maxi(0, _safe_int(snap["supplies"], ls.supplies))
	ls.steps = maxi(0, _safe_int(snap.get("steps", 0), 0))
	ls.torch_lit = bool(snap.get("torch_lit", false))
	# V4-08: restore route template before clamping current_node to its node count.
	var snap_route := resolve_snapshot_route_id(snap)
	if snap_route != &"":
		session.route_id = snap_route
		# V4-33: rebuild the exact seeded variant; legacy saves carry map_seed=0
		# and therefore restore the original fixed template.
		var snap_seed := maxi(0, _safe_int(snap.get("map_seed", 0), 0))
		session.set_map_seed(snap_seed)
	# V4-13: restore the stationed town (legacy sidecars without the field keep city A).
	var snap_town := StringName(str(snap.get("current_town_id", "")))
	if RouteTemplates.is_valid_town(snap_town):
		session.current_town_id = snap_town
	# V4-21: re-splice the cave detour when the sidecar recorded taking it, so
	# mid-branch saves restore onto the spliced node list (node ids realign).
	session.side_branch_taken = bool(snap.get("side_branch_taken", false))
	if session.side_branch_taken and session.get("dungeon_nodes") != null:
		for i in range(session.dungeon_nodes.size()):
			var nd: Dictionary = session.dungeon_nodes[i]
			if StringName(str(nd.get("kind", ""))) == &"crossroad":
				var spliced := RouteTemplates.spliced_nodes(session.route_id, i, true)
				if spliced.size() > session.dungeon_nodes.size():
					session.dungeon_nodes = spliced
				break
	session.inventory_ids.clear()
	if snap.get("inventory_ids") is Array:
		for raw_id in snap["inventory_ids"]:
			var item_id := StringName(str(raw_id))
			if ItemCatalog.is_consumable(item_id):
				session.inventory_ids.append(item_id)
	session.claimed_shrines.clear()
	if snap.get("claimed_shrines") is Dictionary:
		for k3 in (snap["claimed_shrines"] as Dictionary).keys():
			session.claimed_shrines[str(k3)] = bool(snap["claimed_shrines"][k3])
	session.shrine_cycle_number = maxi(1, int(snap.get("shrine_cycle_number", 1)))
	# V4-16: restore market ledger; legacy / malformed fields safely fall back to {}.
	session.market_purchases.clear()
	if snap.get("market_purchases") is Dictionary:
		var raw_market: Dictionary = snap["market_purchases"]
		for mk in raw_market.keys():
			var mkey := str(mk)
			if mkey.is_empty():
				continue
			var mval = raw_market[mk]
			if mval is int or mval is float:
				session.market_purchases[mkey] = maxi(0, int(mval))
	var restored_node := _safe_int(snap.get("current_node", session.current_node), session.current_node)
	var snap_node_id := str(snap.get("current_node_id", ""))
	if not snap_node_id.is_empty():
		for i in range(session.dungeon_nodes.size()):
			if str(session.dungeon_nodes[i].get("id", "")) == snap_node_id:
				restored_node = i
				break
	session.current_node = clampi(restored_node, -1, maxi(-1, session.dungeon_nodes.size() - 1))
	session.battles_won = maxi(0, _safe_int(snap.get("battles_won", 0), 0))
	session.retreats = maxi(0, _safe_int(snap.get("retreats", 0), 0))
	session.pending_boss_id = StringName(str(snap.get("pending_boss_id", "")))
	session.pending_encounter_id = StringName(str(snap.get("pending_encounter_id", "")))
	# V3-06: restore anti-farming / expedition economy fields (optional for legacy saves).
	session.expedition_active = bool(snap.get("expedition_active", false))
	if snap.get("claimed_treasures") is Dictionary:
		session.claimed_treasures.clear()
		for k in (snap["claimed_treasures"] as Dictionary).keys():
			session.claimed_treasures[str(k)] = bool(snap["claimed_treasures"][k])
	if snap.get("cleared_battle_loot") is Dictionary:
		session.cleared_battle_loot.clear()
		for k2 in (snap["cleared_battle_loot"] as Dictionary).keys():
			session.cleared_battle_loot[str(k2)] = bool(snap["cleared_battle_loot"][k2])
	session.run_gold_earned = maxi(0, _safe_int(snap.get("run_gold_earned", 0), 0))
	session.economy_cycle_number = maxi(1, _safe_int(snap.get("economy_cycle_number", session.economy_cycle_number), session.economy_cycle_number))
	# V4-52: restore encounter layer sidecar state (legacy sidecars default to
	# an empty history and a zero bypass tally).
	session.set_meta("encounter_history", _sanitize_encounter_history(snap.get("encounter_history", [])))
	session.set_meta("bypass_count", maxi(0, _safe_int(snap.get("bypass_count", 0), 0)))
	return true


## Saves both CycleStateData (.tres) and session runtime snapshot (.session.json).
func save_session_game(session, state: CycleStateData = null, path: String = SAVE_PATH) -> Dictionary:
	var ok := save_game(state, path)
	if not ok:
		return {"ok": false, "reason": &"state_save_failed", "path": path}
	var snap := capture_session_snapshot(session)
	if snap.is_empty():
		return {"ok": false, "reason": &"invalid_session", "path": path}
	var sp := session_snapshot_path(path)
	var f := FileAccess.open(sp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "reason": &"sidecar_write_failed", "path": sp}
	f.store_string(JSON.stringify(snap, "  "))
	f.close()
	return {"ok": true, "reason": &"", "path": path}


## Loads CycleStateData (validated/quarantined as before) and then applies the
## session runtime sidecar when present. A damaged/missing sidecar never fails a
## valid state load; it reports session_restored=false instead.
func load_session_game(session, path: String = SAVE_PATH) -> Dictionary:
	var result := load_game(path)
	result["session_restored"] = false
	result["warning"] = &""
	if not bool(result.get("ok", false)):
		return result
	if session == null:
		result["warning"] = &"null_session"
		return result
	var sp := session_snapshot_path(path)
	if not FileAccess.file_exists(sp):
		result["warning"] = &"missing_sidecar"
		return result
	var f := FileAccess.open(sp, FileAccess.READ)
	if f == null:
		result["warning"] = &"sidecar_unreadable"
		return result
	var text := f.get_as_text()
	f.close()
	# Use JSON.parse() (non-throwing / silent on error) so damaged sidecar files do
	# not emit engine-level ERROR messages into gate logs.
	var parser := JSON.new()
	var parsed = null
	if parser.parse(text) == OK:
		parsed = parser.data
	if not (parsed is Dictionary) or not apply_session_snapshot(session, parsed):
		result["warning"] = &"invalid_sidecar"
		return result
	result["session_restored"] = true
	return result
