@tool
extends SceneTree

const JSON_PATH := "res://data/skills/mvp_skills.json"
const OUT_DIR := "res://data/skills/"
const COMPANIONS_DIR := "res://data/skills/companions/"

## docs/CHARACTER_MINGYUE.md field contracts.
const SUPPLY_MAX_COST := 2
const SUPPLY_STYLES := ["strict", "optional", "overdraft"]
const SUPPLY_FALLBACK_KEYS := ["cp_cost", "stress_delta", "delay_at", "haste_speed_pct", "haste_rounds", "supplies_cost"]
const WEAPON_KEYS := ["id", "name", "category", "glow_min_supplies", "apology_sheet"]

func _initialize() -> void:
	var exit_code := _run_import()
	quit(exit_code)

func _run_import() -> int:
	if not FileAccess.file_exists(JSON_PATH):
		push_error("Missing skills JSON: %s" % JSON_PATH)
		return 1

	var raw_text := FileAccess.get_file_as_string(JSON_PATH)
	var parsed = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("skills"):
		push_error("Invalid skills JSON format.")
		return 1

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(COMPANIONS_DIR))

	var skills: Array = parsed["skills"]
	var skill_ids: Dictionary = {}
	var skill_entries: Dictionary = {}
	var written_skill_files: Dictionary = {}
	var imported := 0
	for item in skills:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var skill_id := StringName(str(item.get("id", "")))
		if skill_id == &"":
			continue
		if skill_ids.has(skill_id):
			push_error("Duplicate skill id in JSON: %s" % String(skill_id))
			return 1
		skill_ids[skill_id] = true
		skill_entries[skill_id] = item

		# V4-01: supply metadata schema (rules live in TideResonanceSystem, not core combat math).
		# Field contract: docs/CHARACTER_MINGYUE.md.
		var supply_cost := int(item.get("supplies_cost", 0))
		var supply_style := str(item.get("supply_style", "strict"))
		var supply_fallback_var: Variant = item.get("supply_fallback", {})
		if supply_cost < 0:
			push_error("Skill %s supplies_cost must be >= 0 (got %d)" % [String(skill_id), supply_cost])
			return 1
		if supply_cost > SUPPLY_MAX_COST:
			push_error("Skill %s supplies_cost must be <= %d (got %d)" % [String(skill_id), SUPPLY_MAX_COST, supply_cost])
			return 1
		if not (supply_style in SUPPLY_STYLES):
			push_error("Skill %s has unknown supply_style '%s'" % [String(skill_id), supply_style])
			return 1
		if supply_style != "strict" and supply_cost <= 0:
			push_error("Skill %s supply_style '%s' requires supplies_cost > 0" % [String(skill_id), supply_style])
			return 1
		if not (supply_fallback_var is Dictionary):
			push_error("Skill %s supply_fallback must be an object" % String(skill_id))
			return 1
		var supply_fallback: Dictionary = supply_fallback_var
		if supply_style == "optional" and supply_fallback.is_empty():
			push_error("Skill %s supply_style optional must define supply_fallback" % String(skill_id))
			return 1
		if supply_style != "optional" and not supply_fallback.is_empty():
			push_error("Skill %s supply_fallback is only allowed with supply_style optional" % String(skill_id))
			return 1
		for fk in supply_fallback.keys():
			if not (str(fk) in SUPPLY_FALLBACK_KEYS):
				push_error("Skill %s supply_fallback.%s is not an allowed override key (allowed: %s)" % [String(skill_id), str(fk), ", ".join(SUPPLY_FALLBACK_KEYS)])
				return 1
			var fv: Variant = supply_fallback[fk]
			if not (fv is int or fv is float or fv is bool or fv is String):
				push_error("Skill %s supply_fallback.%s must be a scalar override" % [String(skill_id), str(fk)])
				return 1
		if supply_fallback.has("supplies_cost") and int(supply_fallback["supplies_cost"]) != 0:
			push_error("Skill %s supply_fallback.supplies_cost must be 0 (downgraded casts never spend supplies)" % String(skill_id))
			return 1
		if int(item.get("ally_stress_relief", 0)) < 0:
			push_error("Skill %s ally_stress_relief must be >= 0" % String(skill_id))
			return 1

		var res := Resource.new()
		var script_path := "res://scripts/resources/SkillData.gd"
		if ResourceLoader.exists(script_path):
			res.set_script(load(script_path))

		var display_name := str(item.get("name", ""))
		var props := {
			"id": skill_id,
			"skill_name": display_name,
			"resource_name": display_name,
			"role_tag": StringName(str(item.get("role_tag", ""))),
			"notes": str(item.get("notes", "")),
			"kind": StringName(str(item.get("kind", "skill"))),
			"cp_cost": int(item.get("cp_cost", 0)),
			"cp_gain_on_hit": int(item.get("cp_gain_on_hit", 0)),
			"damage_ratio": float(item.get("damage_ratio", 1.0)),
			"stress_delta": int(item.get("stress_delta", 0)),
			"overload_stress": int(item.get("overload_stress", 0)),
			"shape": StringName(str(item.get("shape", "single"))),
			"radius": int(item.get("radius", 1)),
			"push_distance": int(item.get("push_distance", 0)),
			"delay_at": float(item.get("delay_at", 0.0)),
			"haste_speed_pct": float(item.get("haste_speed_pct", 0.0)),
			"haste_rounds": int(item.get("haste_rounds", 0)),
			"stun": bool(item.get("stun", false)),
			"friendly_fire": bool(item.get("friendly_fire", false)),
			"ally_only": bool(item.get("ally_only", false)),
			"cast_time_at": float(item.get("cast_time_at", 0.0)),
			"interrupt_on_knockback_tiles": int(item.get("interrupt_on_knockback_tiles", 2)),
			"allow_interrupt_queue": bool(item.get("allow_interrupt_queue", false)),
			"supplies_cost": supply_cost,
			"supply_style": StringName(supply_style),
			"supply_fallback": supply_fallback.duplicate(true),
			"ally_stress_relief": int(item.get("ally_stress_relief", 0)),
		}
		for k in props:
			res.set(k, props[k])

		var out_path := OUT_DIR.path_join("%s.tres" % String(skill_id))
		var err := ResourceSaver.save(res, out_path)
		if err != OK:
			push_error("Failed saving %s (err=%d)" % [out_path, err])
			return 1
		imported += 1
		written_skill_files[String(skill_id) + ".tres"] = true

	var companions: Array = parsed.get("companions", [])
	var companion_count := 0
	var written_companion_files: Dictionary = {}
	var used_s_crafts: Dictionary = {}
	var companion_kits: Dictionary = {}
	for item in companions:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var companion_id := StringName(str(item.get("id", "")))
		if companion_id == &"":
			continue
		var ids: Array[String] = []
		for sid in item.get("skill_ids", []):
			var candidate := StringName(str(sid))
			if not skill_ids.has(candidate):
				push_error("Companion %s references unknown skill %s" % [String(companion_id), String(candidate)])
				return 1
			if StringName(str((skill_entries[candidate] as Dictionary).get("kind", "skill"))) == &"s_craft":
				push_error("Companion %s battle skill %s must not be kind s_craft" % [String(companion_id), String(candidate)])
				return 1
			ids.append(String(candidate))
		if ids.size() != 3:
			push_error("Companion %s must define exactly 3 battle skills (got %d)" % [String(companion_id), ids.size()])
			return 1
		var s_craft := StringName(str(item.get("s_craft_id", "")))
		if s_craft == &"":
			push_error("Companion %s must define exactly 1 dedicated S-Craft (s_craft_id is empty)" % String(companion_id))
			return 1
		if not skill_ids.has(s_craft):
			push_error("Companion %s references unknown S-Craft %s" % [String(companion_id), String(s_craft)])
			return 1
		if used_s_crafts.has(s_craft):
			push_error("S-Craft %s is already assigned to companion %s" % [String(s_craft), String(used_s_crafts[s_craft])])
			return 1
		used_s_crafts[s_craft] = companion_id
		companion_kits[companion_id] = {"skill_ids": ids, "s_craft_id": s_craft}
		var sc_entry: Dictionary = skill_entries[s_craft]
		if StringName(str(sc_entry.get("kind", "skill"))) != &"s_craft":
			push_error("Companion %s s_craft_id %s must have kind \"s_craft\"" % [String(companion_id), String(s_craft)])
			return 1
		if int(sc_entry.get("cp_cost", 0)) != 100:
			push_error("S-Craft %s must cost exactly 100 CP (got %d)" % [String(s_craft), int(sc_entry.get("cp_cost", 0))])
			return 1
		if not bool(sc_entry.get("allow_interrupt_queue", false)):
			push_error("S-Craft %s must set allow_interrupt_queue=true" % String(s_craft))
			return 1
		if int(sc_entry.get("overload_stress", 0)) <= 0:
			push_error("S-Craft %s must define overload_stress > 0" % String(s_craft))
			return 1

		# Optional weapon metadata (contract: docs/CHARACTER_MINGYUE.md).
		var weapon_var: Variant = item.get("weapon", {})
		if not (weapon_var is Dictionary):
			push_error("Companion %s weapon must be an object" % String(companion_id))
			return 1
		var weapon: Dictionary = weapon_var
		for wk in weapon.keys():
			if not (str(wk) in WEAPON_KEYS):
				push_error("Companion %s weapon.%s is not an allowed key (allowed: %s)" % [String(companion_id), str(wk), ", ".join(WEAPON_KEYS)])
				return 1
		if not weapon.is_empty():
			if str(weapon.get("id", "")).strip_edges() == "" or str(weapon.get("name", "")).strip_edges() == "":
				push_error("Companion %s weapon requires non-empty id and name" % String(companion_id))
				return 1
			if weapon.has("category") and not (weapon["category"] is String):
				push_error("Companion %s weapon.category must be a string" % String(companion_id))
				return 1
			if weapon.has("glow_min_supplies"):
				var glow_var: Variant = weapon["glow_min_supplies"]
				if not (glow_var is int or glow_var is float) or int(glow_var) < 0:
					push_error("Companion %s weapon.glow_min_supplies must be a non-negative integer" % String(companion_id))
					return 1
			if weapon.has("apology_sheet") and not str(weapon["apology_sheet"]).begins_with("res://"):
				push_error("Companion %s weapon.apology_sheet must be a res:// path" % String(companion_id))
				return 1
		var weapon_export: Dictionary = weapon.duplicate(true)
		if weapon_export.has("glow_min_supplies"):
			weapon_export["glow_min_supplies"] = int(weapon_export["glow_min_supplies"])

		var res := Resource.new()
		var script_path := "res://scripts/resources/CompanionData.gd"
		if ResourceLoader.exists(script_path):
			res.set_script(load(script_path))

		var display_name := str(item.get("name", ""))
		var props := {
			"id": companion_id,
			"companion_name": display_name,
			"resource_name": display_name,
			"role": StringName(str(item.get("role", ""))),
			"role_label": str(item.get("role_label", "")),
			"skill_ids": PackedStringArray(ids),
			"s_craft_id": s_craft,
			"weapon": weapon_export,
			"max_hp": int(item.get("max_hp", 30)),
			"cp": int(item.get("cp", 0)),
			"stress": int(item.get("stress", 0)),
			"atk": int(item.get("atk", 10)),
			"speed": float(item.get("speed", 10.0)),
			"notes": str(item.get("notes", "")),
		}
		for k in props:
			res.set(k, props[k])

		var out_path := COMPANIONS_DIR.path_join("%s.tres" % String(companion_id))
		var err := ResourceSaver.save(res, out_path)
		if err != OK:
			push_error("Failed saving %s (err=%d)" % [out_path, err])
			return 1
		companion_count += 1
		written_companion_files[String(companion_id) + ".tres"] = true

	# Protagonist job classes: each owns skill_slot_count (default 3) battle skills + 1 exclusive S-Craft.
	# Their S-Crafts are registered in used_s_crafts so they pass the exclusive assignment check
	# below without disturbing companion template contracts (a job mirroring a companion's full kit is allowed).
	var job_classes: Array = parsed.get("job_classes", [])
	var seen_job_ids: Dictionary = {}
	for j_item in job_classes:
		if typeof(j_item) != TYPE_DICTIONARY:
			continue
		var job_id := String(str(j_item.get("id", "")))
		if job_id.is_empty():
			push_error("Job class with empty id")
			return 1
		if seen_job_ids.has(job_id):
			push_error("Duplicate job id in job_classes: %s" % job_id)
			return 1
		seen_job_ids[job_id] = true
		if str(j_item.get("name", "")).is_empty() or int(j_item.get("max_hp", 0)) <= 0 \
			or int(j_item.get("atk", 0)) <= 0 or float(j_item.get("speed", 0.0)) <= 0.0:
			push_error("Job %s must define non-empty name and positive max_hp/atk/speed" % job_id)
			return 1
		if j_item.has("sprite_sheet") and str(j_item.get("sprite_sheet", "")).strip_edges().is_empty():
			push_error("Job %s has empty sprite_sheet override (omit field to use convention)" % job_id)
			return 1
		var slot_count := int(j_item.get("skill_slot_count", 3))
		if slot_count < 1 or slot_count > 6:
			push_error("Job %s skill_slot_count must be between 1 and 6 (got %d)" % [job_id, slot_count])
			return 1
		var j_ids: Array = j_item.get("skill_ids", [])
		if j_ids.size() != slot_count:
			push_error("Job %s must define exactly %d battle skills (got %d)" % [job_id, slot_count, j_ids.size()])
			return 1
		var seen_job_skills: Dictionary = {}
		for sid_var in j_ids:
			var sid_j := StringName(str(sid_var))
			if not skill_ids.has(sid_j) or seen_job_skills.has(sid_j):
				push_error("Job %s invalid or duplicate battle skill %s" % [job_id, String(sid_j)])
				return 1
			if StringName(str((skill_entries[sid_j] as Dictionary).get("kind", "skill"))) == &"s_craft":
				push_error("Job %s battle skill %s must not be s_craft" % [job_id, String(sid_j)])
				return 1
			seen_job_skills[sid_j] = true
		var j_sc := StringName(str(j_item.get("s_craft_id", "")))
		var reused_full_kit := false
		if used_s_crafts.has(j_sc):
			# Allow a job to mirror an existing companion's S-Craft only when it mirrors
			# that companion's full battle-skill kit as well (e.g. Kai warrior == hero_1 template).
			for cid in companion_kits.keys():
				var ck: Dictionary = companion_kits[cid]
				if ck["s_craft_id"] == j_sc:
					var ck_ids: Array = ck["skill_ids"]
					var same_kit := ck_ids.size() == j_ids.size()
					for k_idx in range(mini(ck_ids.size(), j_ids.size())):
						if str(ck_ids[k_idx]) != str(j_ids[k_idx]):
							same_kit = false
					if same_kit:
						reused_full_kit = true
		if j_sc == &"" or not skill_ids.has(j_sc) or (used_s_crafts.has(j_sc) and not reused_full_kit):
			push_error("Job %s missing or duplicate S-Craft %s" % [job_id, String(j_sc)])
			return 1
		var jsc_entry: Dictionary = skill_entries[j_sc]
		if StringName(str(jsc_entry.get("kind", "skill"))) != &"s_craft" \
			or int(jsc_entry.get("cp_cost", 0)) != 100 \
			or not bool(jsc_entry.get("allow_interrupt_queue", false)) \
			or int(jsc_entry.get("overload_stress", 0)) <= 0:
			push_error("Job %s S-Craft %s violates S-Craft contract" % [job_id, String(j_sc)])
			return 1
		if not used_s_crafts.has(j_sc):
			used_s_crafts[j_sc] = "job:" + job_id

	if parsed.has("talent_tree"):
		var tt_err := validate_talent_tree(parsed.get("talent_tree"), job_classes)
		if tt_err != "":
			push_error(tt_err)
			return 1

	for sid in skill_entries:
		var entry: Dictionary = skill_entries[sid]
		if StringName(str(entry.get("kind", "skill"))) == &"s_craft" and not used_s_crafts.has(sid):
			push_error("S-Craft %s is not assigned to any companion or job" % String(sid))
			return 1

	# Only prune stale exported .tres after every schema check has passed.
	var removed_stale := _cleanup_stale_tres(OUT_DIR, written_skill_files) + _cleanup_stale_tres(COMPANIONS_DIR, written_companion_files)

	print("Imported %d skills and %d companions into %s (removed %d stale .tres)" % [imported, companion_count, OUT_DIR, removed_stale])
	return 0


func _cleanup_stale_tres(dir_path: String, keep_files: Dictionary) -> int:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return 0
	var removed := 0
	for file_name in dir.get_files():
		if not file_name.ends_with(".tres") or keep_files.has(file_name):
			continue
		var full_path := dir_path.path_join(file_name)
		var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(full_path))
		if err != OK:
			push_error("Failed removing stale .tres %s (err=%d)" % [full_path, err])
		else:
			removed += 1
			print("Removed stale .tres: %s" % full_path)
	return removed


## Validates data-driven talent_tree schema and returns "" when valid (or an error message).
static func validate_talent_tree(tt_var: Variant, job_classes: Array) -> String:
	if not (tt_var is Dictionary):
		return "talent_tree must be an object"
	var tt: Dictionary = tt_var
	var job_ids: Dictionary = {}
	for j in job_classes:
		if j is Dictionary:
			job_ids[String(str((j as Dictionary).get("id", "")))] = true

	for e_key in ["initial_points", "quest_points", "main_quest_extra_points", "cycle_points"]:
		var econ_var: Variant = tt.get("economy", {})
		if econ_var is Dictionary and (econ_var as Dictionary).has(e_key):
			var v: Variant = (econ_var as Dictionary)[e_key]
			if not ((v is int) or (v is float and float(v) == floor(float(v)))) or int(v) < 0:
				return "talent_tree.economy.%s must be a non-negative integer" % e_key

	var branch_ids: Dictionary = {}
	var branches_var: Variant = tt.get("branches", [])
	if not (branches_var is Array) or (branches_var as Array).is_empty():
		return "talent_tree.branches must be a non-empty array"
	for b_var in branches_var:
		if not (b_var is Dictionary):
			return "talent_tree.branches entries must be objects"
		var b: Dictionary = b_var
		var bid := str(b.get("id", ""))
		if bid.is_empty() or branch_ids.has(bid):
			return "talent_tree.branches has empty or duplicate id '%s'" % bid
		if str(b.get("title", b.get("label", ""))).is_empty():
			return "talent_tree branch '%s' must have a non-empty title/label" % bid
		branch_ids[bid] = true
		var b_jobs: Array = b.get("jobs", [])
		for bj in b_jobs:
			if not job_ids.has(str(bj)):
				return "talent_tree branch '%s' references unknown job '%s'" % [bid, str(bj)]

	var root_b := str(tt.get("root_branch", "root"))
	if not branch_ids.has(root_b):
		return "talent_tree.root_branch '%s' is not declared in branches" % root_b

	var nodes_var: Variant = tt.get("nodes", [])
	if not (nodes_var is Array) or (nodes_var as Array).is_empty():
		return "talent_tree.nodes must be a non-empty array"
	var node_ids: Dictionary = {}
	for n_var in nodes_var:
		if not (n_var is Dictionary):
			return "talent_tree.nodes entries must be objects"
		var nid := str((n_var as Dictionary).get("id", ""))
		if nid.is_empty() or node_ids.has(nid):
			return "talent_tree.nodes has empty or duplicate id '%s'" % nid
		node_ids[nid] = true

	var node_reqs: Dictionary = {}
	for n_var2 in nodes_var:
		var n: Dictionary = n_var2
		var nid2 := str(n.get("id", ""))
		if not branch_ids.has(str(n.get("branch", ""))):
			return "talent node '%s' references unknown branch '%s'" % [nid2, str(n.get("branch", ""))]
		if int(n.get("cost", 0)) < 1:
			return "talent node '%s' cost must be >= 1" % nid2
		var bonus_var: Variant = n.get("bonus", {})
		if not (bonus_var is Dictionary) or (bonus_var as Dictionary).is_empty():
			return "talent node '%s' must define a non-empty bonus object" % nid2
		for bk in (bonus_var as Dictionary).keys():
			var bv: Variant = (bonus_var as Dictionary)[bk]
			if not (bv is int or bv is float):
				return "talent node '%s' bonus '%s' must be numeric" % [nid2, str(bk)]
		if n.has("jobs"):
			for nj in n["jobs"]:
				if not job_ids.has(str(nj)):
					return "talent node '%s' references unknown job '%s'" % [nid2, str(nj)]
		elif n.has("job") and str(n.get("job", "")) != "":
			if not job_ids.has(str(n.get("job"))):
				return "talent node '%s' references unknown job '%s'" % [nid2, str(n.get("job"))]

		var reqs: Array = []
		if n.has("req"):
			if n["req"] is Array:
				reqs.append_array(n["req"])
			elif str(n["req"]) != "":
				reqs.append(n["req"])
		if n.has("reqs"):
			for rq in (n["reqs"] if n["reqs"] is Array else [n["reqs"]]):
				if not reqs.has(rq):
					reqs.append(rq)
		for r in reqs:
			var rs := str(r)
			if not node_ids.has(rs):
				return "talent node '%s' has unknown prerequisite '%s'" % [nid2, rs]
			if rs == nid2:
				return "talent node '%s' cannot require itself" % nid2
		node_reqs[nid2] = reqs

	# Cycle check (DFS) so prerequisite chains are a valid DAG.
	var done: Dictionary = {}
	for start_id in node_ids.keys():
		if _talent_req_has_cycle(str(start_id), node_reqs, {}, done):
			return "talent_tree prerequisites contain a dependency cycle involving '%s'" % str(start_id)
	return ""


static func _talent_req_has_cycle(curr: String, node_reqs: Dictionary, visiting: Dictionary, done: Dictionary) -> bool:
	if done.has(curr):
		return false
	if visiting.has(curr):
		return true
	visiting[curr] = true
	for r in (node_reqs[curr] as Array):
		if _talent_req_has_cycle(str(r), node_reqs, visiting, done):
			return true
	visiting.erase(curr)
	done[curr] = true
	return false
