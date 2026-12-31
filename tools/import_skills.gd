@tool
extends SceneTree

const JSON_PATH := "res://data/skills/mvp_skills.json"
const OUT_DIR := "res://data/skills/"
const COMPANIONS_DIR := "res://data/skills/companions/"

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
		}
		for k in props:
			res.set(k, props[k])

		var out_path := OUT_DIR.path_join("%s.tres" % String(skill_id))
		var err := ResourceSaver.save(res, out_path)
		if err != OK:
			push_error("Failed saving %s (err=%d)" % [out_path, err])
			return 1
		imported += 1

	var companions: Array = parsed.get("companions", [])
	var companion_count := 0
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

	# Protagonist job classes (warrior / mage / archer): each owns 3 battle skills + 1 exclusive S-Craft.
	# Their S-Crafts are registered in used_s_crafts so they pass the exclusive assignment check
	# below without disturbing the 4-companion template contracts.
	var job_classes: Array = parsed.get("job_classes", [])
	for j_item in job_classes:
		if typeof(j_item) != TYPE_DICTIONARY:
			continue
		var job_id := String(str(j_item.get("id", "")))
		if job_id.is_empty():
			push_error("Job class with empty id")
			return 1
		var j_ids: Array = j_item.get("skill_ids", [])
		if j_ids.size() != 3:
			push_error("Job %s must define exactly 3 battle skills" % job_id)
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
			# that companion's full 3-skill kit as well (e.g. Kai warrior == hero_1 template).
			for cid in companion_kits.keys():
				var ck: Dictionary = companion_kits[cid]
				if ck["s_craft_id"] == j_sc:
					var ck_ids: Array = ck["skill_ids"]
					var same_kit := ck_ids.size() == 3
					for k_idx in range(mini(ck_ids.size(), j_ids.size())):
						if str(ck_ids[k_idx]) != str(j_ids[k_idx]):
							same_kit = false
					if same_kit and j_ids.size() == ck_ids.size():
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

	for sid in skill_entries:
		var entry: Dictionary = skill_entries[sid]
		if StringName(str(entry.get("kind", "skill"))) == &"s_craft" and not used_s_crafts.has(sid):
			push_error("S-Craft %s is not assigned to any companion or job" % String(sid))
			return 1

	print("Imported %d skills and %d companions into %s" % [imported, companion_count, OUT_DIR])
	return 0
