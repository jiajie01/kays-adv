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

## V4-03: party-size scaling tiers (enemy stats + boss add count) so a 1-hero party
## is not wiped by a 2-hero-tuned encounter and a 2-hero party never gets a free win.
## Tiers live in the same JSON (`party_scaling`); the neutral tier is the 2-hero baseline.
const SCALING_MULT_MIN: float = 0.3
const SCALING_MULT_MAX: float = 2.5
const MAX_BOSS_ADDS: int = 3
const NEUTRAL_SCALING: Dictionary = {
	"party_size": 2,
	"enemy_hp_mult": 1.0,
	"enemy_atk_mult": 1.0,
	"boss_hp_mult": 1.0,
	"boss_atk_mult": 1.0,
	"boss_add_count": 2,
}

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


## V4-03: normalized party-scaling tiers from JSON (falls back to the neutral tier).
static func party_scaling_table(path: String = ENCOUNTERS_PATH) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw := _read_raw(path)
	var list = raw.get("party_scaling", null)
	if list is Array:
		for entry in list:
			if entry is Dictionary:
				out.append(_normalize_scaling(entry))
	if out.is_empty():
		out.append(NEUTRAL_SCALING.duplicate(true))
	return out


## Picks the scaling tier for `party_size`: exact tier first, then the largest tier
## not exceeding the party size, then the smallest tier; neutral if nothing is defined.
static func scaling_for(party_size: int, path: String = ENCOUNTERS_PATH) -> Dictionary:
	var table := party_scaling_table(path)
	var best: Dictionary = {}
	var smallest: Dictionary = {}
	for tier in table:
		var ps := int(tier.get("party_size", 0))
		if ps == party_size:
			return tier.duplicate(true)
		if ps <= party_size and (best.is_empty() or ps > int(best.get("party_size", 0))):
			best = tier
		if smallest.is_empty() or ps < int(smallest.get("party_size", 0)):
			smallest = tier
	if not best.is_empty():
		return best.duplicate(true)
	if not smallest.is_empty():
		return smallest.duplicate(true)
	return NEUTRAL_SCALING.duplicate(true)


## Returns scaled copies of encounter units (hp/max_hp via enemy_hp_mult, atk via enemy_atk_mult).
static func apply_scaling_to_units(units: Array, party_size: int, path: String = ENCOUNTERS_PATH) -> Array[Dictionary]:
	var sc := scaling_for(party_size, path)
	var hp_m := float(sc.get("enemy_hp_mult", 1.0))
	var atk_m := float(sc.get("enemy_atk_mult", 1.0))
	var out: Array[Dictionary] = []
	for raw in units:
		if not (raw is Dictionary):
			continue
		var u: Dictionary = (raw as Dictionary).duplicate(true)
		if hp_m != 1.0:
			u = _scale_hp_fields(u, hp_m)
		if atk_m != 1.0:
			u["atk"] = maxi(1, roundi(float(int(u.get("atk", 1))) * atk_m))
		out.append(u)
	return out


## Returns {"boss": scaled boss def, "adds": scaled adds (truncated to boss_add_count), "scaling": tier}.
static func apply_scaling_to_boss(boss_def: Dictionary, adds: Array, party_size: int, path: String = ENCOUNTERS_PATH) -> Dictionary:
	var sc := scaling_for(party_size, path)
	var hp_m := float(sc.get("boss_hp_mult", 1.0))
	var atk_m := float(sc.get("boss_atk_mult", 1.0))
	var boss: Dictionary = boss_def.duplicate(true)
	if hp_m != 1.0:
		boss = _scale_hp_fields(boss, hp_m)
	if atk_m != 1.0:
		boss["atk"] = maxi(1, roundi(float(int(boss.get("atk", 1))) * atk_m))
	var add_count := clampi(int(sc.get("boss_add_count", adds.size())), 0, adds.size())
	var adds_out: Array[Dictionary] = []
	for i in range(add_count):
		var raw_add = adds[i]
		if not (raw_add is Dictionary):
			continue
		var a: Dictionary = (raw_add as Dictionary).duplicate(true)
		if hp_m != 1.0:
			a = _scale_hp_fields(a, hp_m)
		if atk_m != 1.0:
			a["atk"] = maxi(1, roundi(float(int(a.get("atk", 1))) * atk_m))
		adds_out.append(a)
	return {"boss": boss, "adds": adds_out, "scaling": sc.duplicate(true)}


static func _scale_hp_fields(unit: Dictionary, mult: float) -> Dictionary:
	var base_max := maxi(1, int(unit.get("max_hp", unit.get("hp", 1))))
	var base_hp := maxi(0, int(unit.get("hp", base_max)))
	var scaled_max := maxi(1, roundi(float(base_max) * mult))
	unit["max_hp"] = scaled_max
	unit["hp"] = clampi(roundi(float(base_hp) * mult), 1, scaled_max) if base_hp > 0 else 0
	return unit


static func _normalize_scaling(raw: Dictionary) -> Dictionary:
	return {
		"party_size": int(raw.get("party_size", 2)),
		"enemy_hp_mult": float(raw.get("enemy_hp_mult", 1.0)),
		"enemy_atk_mult": float(raw.get("enemy_atk_mult", 1.0)),
		"boss_hp_mult": float(raw.get("boss_hp_mult", 1.0)),
		"boss_atk_mult": float(raw.get("boss_atk_mult", 1.0)),
		"boss_add_count": int(raw.get("boss_add_count", 2)),
	}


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
	# ---- V4-03: party-size scaling tiers ----
	var scaling = root.get("party_scaling", null)
	if not (scaling is Array) or (scaling as Array).is_empty():
		errors.append("party_scaling must be a non-empty array")
	else:
		var seen_sizes := {}
		for si in range((scaling as Array).size()):
			var raw_sc = scaling[si]
			if not (raw_sc is Dictionary):
				errors.append("party_scaling[%d] must be an object" % si)
				continue
			var sc: Dictionary = raw_sc
			var psize := int(sc.get("party_size", 0))
			if psize < 1 or psize > 8:
				errors.append("party_scaling[%d] invalid party_size" % si)
			elif seen_sizes.has(psize):
				errors.append("party_scaling[%d] duplicate party_size %d" % [si, psize])
			seen_sizes[psize] = true
			for key in ["enemy_hp_mult", "enemy_atk_mult", "boss_hp_mult", "boss_atk_mult"]:
				if not sc.has(key):
					errors.append("party_scaling[%d] missing %s" % [si, key])
					continue
				var mv := float(sc.get(key, 0.0))
				if mv < SCALING_MULT_MIN or mv > SCALING_MULT_MAX:
					errors.append("party_scaling[%d] %s out of range" % [si, key])
			var addc := int(sc.get("boss_add_count", -1))
			if addc < 0 or addc > MAX_BOSS_ADDS:
				errors.append("party_scaling[%d] invalid boss_add_count" % si)
		if not seen_sizes.has(2):
			errors.append("party_scaling must define the 2-hero baseline tier (party_size=2)")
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
