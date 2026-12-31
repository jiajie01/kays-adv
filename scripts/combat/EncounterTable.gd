class_name EncounterTable
extends RefCounted

## V4-02: data-driven normal encounter table (data/encounters/encounters.json).
## Pure logic (RefCounted): loads + validates the JSON schema and normalizes
## each entry into the same unit-state dictionaries BattleScene previously
## hard-coded in `_setup_normal_encounter()`. No combat math lives here.

const ENCOUNTERS_PATH := "res://data/encounters/encounters.json"
const SCHEMA_VERSION: int = 1
const BOARD_WIDTH: int = 7
const BOARD_HEIGHT: int = 3
const MIN_ENCOUNTERS: int = 3
const MAX_ENEMIES_PER_ENCOUNTER: int = 5
## Enemy deployment stays on the right half so dynamic party placement (cols 0-2) never collides.
const ENEMY_MIN_COLUMN: int = 3
const REQUIRED_ARCHETYPES: Array[StringName] = [&"shield", &"ranged", &"caster"]

## Enemy archetype tags carried on unit states (data profile + future AI hook).
const ARCHETYPES: Dictionary = {
	&"shield": "前排盾",
	&"ranged": "远程",
	&"caster": "读条怪",
	&"skirmisher": "游击",
	&"bruiser": "重击",
}

const TERRAIN_TYPES: Dictionary = {
	"normal": GridBoard.TerrainType.NORMAL,
	"wall": GridBoard.TerrainType.WALL,
	"cover": GridBoard.TerrainType.COVER,
	"hazard_fire": GridBoard.TerrainType.HAZARD_FIRE,
	"hazard_spike": GridBoard.TerrainType.HAZARD_SPIKE,
}

## Embedded copy of the legacy hard-coded baseline (`goblin_patrol`). Only used
## when the JSON file is missing/unreadable so a battle can never start empty.
const FALLBACK_ENCOUNTER: Dictionary = {
	"id": "goblin_patrol",
	"name": "哥布林遭遇战",
	"kind": "normal",
	"terrain": [
		{"cell": [3, 0], "type": "cover"},
		{"cell": [4, 2], "type": "hazard_spike"},
		{"cell": [6, 0], "type": "wall"},
	],
	"units": [
		{"id": "enemy_1", "name": "哥布林斥候", "archetype": "skirmisher", "hp": 24, "max_hp": 24, "atk": 8, "speed": 10.0, "cell": [5, 0]},
		{"id": "enemy_2", "name": "哥布林矛兵", "archetype": "shield", "hp": 30, "max_hp": 30, "atk": 10, "speed": 9.0, "cell": [5, 1]},
		{"id": "enemy_3", "name": "哥布林头目", "archetype": "bruiser", "hp": 42, "max_hp": 42, "atk": 12, "speed": 8.0, "cell": [6, 2]},
	],
}


static func archetype_label(archetype: StringName) -> String:
	return str(ARCHETYPES.get(archetype, "杂兵"))


## Loads and validates the whole table. `ok=false` + `errors` on any schema violation.
static func load_all(path: String = ENCOUNTERS_PATH) -> Dictionary:
	var out := {
		"ok": false,
		"errors": [],
		"default_id": &"",
		"order": [],
		"encounters": {},
		"using_fallback": false,
	}
	var raw := _read_raw(path)
	if raw.is_empty():
		out["errors"].append("cannot read encounter table: %s" % path)
		out["using_fallback"] = true
		return _with_fallback(out)
	var errors := validate(raw)
	out["errors"] = errors
	if not errors.is_empty():
		return out
	var order: Array[StringName] = []
	var by_id := {}
	for entry in raw["encounters"]:
		var enc := _normalize(entry)
		order.append(enc["id"])
		by_id[enc["id"]] = enc
	out["ok"] = true
	out["default_id"] = StringName(str(raw["default_id"]))
	out["order"] = order
	out["encounters"] = by_id
	return out


static func list_ids(path: String = ENCOUNTERS_PATH) -> Array[StringName]:
	var loaded := load_all(path)
	var ids: Array[StringName] = []
	for uid in loaded["order"]:
		ids.append(StringName(uid))
	return ids


static func default_id(path: String = ENCOUNTERS_PATH) -> StringName:
	var raw := _read_raw(path)
	if raw.is_empty():
		return StringName(str(FALLBACK_ENCOUNTER["id"]))
	return StringName(str(raw.get("default_id", FALLBACK_ENCOUNTER["id"])))


## Returns the normalized encounter for `id`. Unknown/empty id falls back to the
## configured default id, then to the embedded legacy baseline.
static func get_encounter(id: StringName, path: String = ENCOUNTERS_PATH) -> Dictionary:
	var raw := _read_raw(path)
	if raw.is_empty():
		return _normalize(FALLBACK_ENCOUNTER)
	var candidates: Array[StringName] = [id, StringName(str(raw.get("default_id", "")))]
	for candidate in candidates:
		if candidate == &"":
			continue
		for entry in raw.get("encounters", []):
			if entry is Dictionary and StringName(str(entry.get("id", ""))) == candidate:
				return _normalize(entry)
	return _normalize(FALLBACK_ENCOUNTER)


## Terrain of the default encounter; Boss battles keep the legacy baseline terrain.
static func default_terrain(path: String = ENCOUNTERS_PATH) -> Array[Dictionary]:
	var enc := get_encounter(default_id(path), path)
	var out: Array[Dictionary] = []
	for t in enc.get("terrain", []):
		out.append(t)
	return out


## Pure schema validation; returns human-readable errors (empty = valid).
static func validate(data) -> Array[String]:
	var errors: Array[String] = []
	if not (data is Dictionary):
		errors.append("root must be a JSON object")
		return errors
	var root: Dictionary = data
	if int(root.get("version", 0)) != SCHEMA_VERSION:
		errors.append("version must be %d" % SCHEMA_VERSION)
	var encounters = root.get("encounters", null)
	if not (encounters is Array) or (encounters as Array).is_empty():
		errors.append("encounters must be a non-empty array")
		return errors
	if (encounters as Array).size() < MIN_ENCOUNTERS:
		errors.append("at least %d encounters required" % MIN_ENCOUNTERS)
	var ids := {}
	var terrain_sigs := {}
	var archetypes_seen := {}
	for i in range((encounters as Array).size()):
		var raw_entry = encounters[i]
		if not (raw_entry is Dictionary):
			errors.append("encounters[%d] must be an object" % i)
			continue
		var enc: Dictionary = raw_entry
		var eid := str(enc.get("id", ""))
		var label := "encounters[%d] %s" % [i, eid]
		if not _is_valid_id(eid):
			errors.append("%s has invalid id" % label)
		elif ids.has(eid):
			errors.append("%s duplicate encounter id" % label)
		else:
			ids[eid] = true
		if str(enc.get("name", "")).strip_edges() == "":
			errors.append("%s missing name" % label)

		# ---- terrain ----
		var terrain_cells := {}
		var cell_terrain := {}
		var sig_parts: Array[String] = []
		var terrain = enc.get("terrain", [])
		if not (terrain is Array):
			errors.append("%s terrain must be an array" % label)
			terrain = []
		for j in range((terrain as Array).size()):
			var raw_t = terrain[j]
			if not (raw_t is Dictionary):
				errors.append("%s terrain[%d] must be an object" % [label, j])
				continue
			var tcell := _parse_cell(raw_t.get("cell", null))
			var tname := str(raw_t.get("type", ""))
			if tcell.x < 0:
				errors.append("%s terrain[%d] invalid cell (out of bounds)" % [label, j])
				continue
			if not TERRAIN_TYPES.has(tname):
				errors.append("%s terrain[%d] unknown type '%s'" % [label, j, tname])
				continue
			if terrain_cells.has(tcell):
				errors.append("%s terrain[%d] duplicate cell %s" % [label, j, str(tcell)])
				continue
			terrain_cells[tcell] = true
			cell_terrain[tcell] = tname
			sig_parts.append("%d,%d:%s" % [tcell.x, tcell.y, tname])
		sig_parts.sort()
		terrain_sigs[",".join(sig_parts)] = true

		# ---- units ----
		var units = enc.get("units", null)
		if not (units is Array) or (units as Array).is_empty():
			errors.append("%s units must be a non-empty array" % label)
			continue
		if (units as Array).size() > MAX_ENEMIES_PER_ENCOUNTER:
			errors.append("%s has too many enemies (%d > %d)" % [label, (units as Array).size(), MAX_ENEMIES_PER_ENCOUNTER])
		var unit_ids := {}
		var unit_cells := {}
		for k in range((units as Array).size()):
			var raw_u = units[k]
			if not (raw_u is Dictionary):
				errors.append("%s units[%d] must be an object" % [label, k])
				continue
			var u: Dictionary = raw_u
			var uid := str(u.get("id", ""))
			var ulabel := "%s units[%d] %s" % [label, k, uid]
			if not _is_valid_id(uid) or uid.begins_with("hero_") or uid.begins_with("boss_"):
				errors.append("%s invalid or reserved unit id" % ulabel)
			elif unit_ids.has(uid):
				errors.append("%s duplicate unit id" % ulabel)
			else:
				unit_ids[uid] = true
			if str(u.get("name", "")).strip_edges() == "":
				errors.append("%s missing name" % ulabel)
			var arch := str(u.get("archetype", ""))
			if not ARCHETYPES.has(StringName(arch)):
				errors.append("%s unknown archetype '%s'" % [ulabel, arch])
			else:
				archetypes_seen[StringName(arch)] = true
			var hp := int(u.get("hp", 0))
			var max_hp := int(u.get("max_hp", hp))
			if hp <= 0 or max_hp <= 0 or hp > max_hp:
				errors.append("%s invalid hp/max_hp" % ulabel)
			if int(u.get("atk", -1)) < 0:
				errors.append("%s invalid atk" % ulabel)
			if float(u.get("speed", 0.0)) <= 0.0:
				errors.append("%s invalid speed" % ulabel)
			var ucell := _parse_cell(u.get("cell", null))
			if ucell.x < 0:
				errors.append("%s invalid cell (out of bounds)" % ulabel)
				continue
			if ucell.x < ENEMY_MIN_COLUMN:
				errors.append("%s cell x=%d is in the player half (x >= %d required)" % [ulabel, ucell.x, ENEMY_MIN_COLUMN])
			if unit_cells.has(ucell):
				errors.append("%s cell %s overlaps another unit" % [ulabel, str(ucell)])
			unit_cells[ucell] = true
			if str(cell_terrain.get(ucell, "")) == "wall":
				errors.append("%s stands on a wall cell %s" % [ulabel, str(ucell)])

	var default_id_value := str(root.get("default_id", ""))
	if default_id_value == "" or not ids.has(default_id_value):
		errors.append("default_id must reference an existing encounter id")
	for arch in REQUIRED_ARCHETYPES:
		if not archetypes_seen.has(arch):
			errors.append("archetype coverage requires at least one '%s' enemy" % String(arch))
	if terrain_sigs.size() < MIN_ENCOUNTERS:
		errors.append("at least %d distinct terrain layouts required" % MIN_ENCOUNTERS)
	return errors


static func _read_raw(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges() == "":
		return {}
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {}
	var root: Dictionary = parsed
	if not (root.get("encounters", null) is Array):
		return {}
	return root


static func _with_fallback(out: Dictionary) -> Dictionary:
	var enc := _normalize(FALLBACK_ENCOUNTER)
	out["default_id"] = enc["id"]
	out["order"] = [enc["id"]]
	out["encounters"] = {enc["id"]: enc}
	return out


static func _parse_cell(raw) -> Vector2i:
	if raw is Vector2i:
		var v: Vector2i = raw
		if v.x >= 0 and v.x < BOARD_WIDTH and v.y >= 0 and v.y < BOARD_HEIGHT:
			return v
		return Vector2i(-1, -1)
	if raw is Array and (raw as Array).size() == 2:
		var cx := int(raw[0])
		var cy := int(raw[1])
		if cx >= 0 and cx < BOARD_WIDTH and cy >= 0 and cy < BOARD_HEIGHT:
			return Vector2i(cx, cy)
	return Vector2i(-1, -1)


static func _is_valid_id(text: String) -> bool:
	if text == "":
		return false
	for i in range(text.length()):
		var ch := text[i]
		var is_lower := ch >= "a" and ch <= "z"
		var is_digit := ch >= "0" and ch <= "9"
		if not (is_lower or is_digit or ch == "_"):
			return false
	return true


static func _normalize(raw: Dictionary) -> Dictionary:
	var terrain_out: Array[Dictionary] = []
	var raw_terrain = raw.get("terrain", [])
	if raw_terrain is Array:
		for raw_t in raw_terrain:
			if not (raw_t is Dictionary):
				continue
			var tcell := _parse_cell(raw_t.get("cell", null))
			var tname := str(raw_t.get("type", ""))
			if tcell.x < 0 or not TERRAIN_TYPES.has(tname):
				continue
			terrain_out.append({"cell": tcell, "type": int(TERRAIN_TYPES[tname])})
	var units_out: Array[Dictionary] = []
	var raw_units = raw.get("units", [])
	if raw_units is Array:
		for raw_u in raw_units:
			if not (raw_u is Dictionary):
				continue
			var ucell := _parse_cell(raw_u.get("cell", null))
			if ucell.x < 0:
				continue
			var uid := StringName(str(raw_u.get("id", "")))
			var arch := StringName(str(raw_u.get("archetype", "skirmisher")))
			var hp := int(raw_u.get("hp", 1))
			units_out.append({
				"id": uid,
				"name": str(raw_u.get("name", uid)),
				"archetype": arch,
				"archetype_label": archetype_label(arch),
				"hp": hp,
				"max_hp": int(raw_u.get("max_hp", hp)),
				"cp": int(raw_u.get("cp", 0)),
				"stress": int(raw_u.get("stress", 0)),
				"atk": int(raw_u.get("atk", 1)),
				"speed": float(raw_u.get("speed", 10.0)),
				"is_player": false,
				"cell": ucell,
			})
	return {
		"id": StringName(str(raw.get("id", ""))),
		"name": str(raw.get("name", "")),
		"kind": str(raw.get("kind", "normal")),
		"terrain": terrain_out,
		"units": units_out,
	}
