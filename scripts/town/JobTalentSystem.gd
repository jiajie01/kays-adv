class_name JobTalentSystem
extends RefCounted

## Pure protagonist job-change + talent-tree logic (no scene nodes, no .tres mutation).
## Data-driven from data/skills/mvp_skills.json:
##   - "job_classes": ordered job templates (stats, skill_ids, s_craft_id, sprite_sheet, ...)
##   - "talent_tree": economy, branches (columns & scope jobs) and nodes (cost, req/reqs, bonus, desc)
## To add a new job or talent node: edit JSON, run tools/import_skills.gd validation — no code edits
## required (UI columns, job cards, skill lists, validation and sprite lookup read this config).
## Persistence uses CycleStateData Meta fields so jobs and talents carry across cycles.

const DEFAULT_JOB_ID: StringName = &"warrior"
const JOB_CLASSES_JSON_PATH: String = "res://data/skills/mvp_skills.json"
const DEFAULT_HERO_SPRITE_DIR: String = "res://assets/battle/heroes/"

## Fallback default economy values (overridable via talent_tree.economy in JSON).
const INITIAL_TALENT_POINTS: int = 2
const QUEST_TALENT_POINTS: int = 1
const MAIN_QUEST_EXTRA_TALENT_POINTS: int = 1
const CYCLE_TALENT_POINTS: int = 2

## Runtime-populated ordered views kept as static vars for backward compatibility
## (JobTalentSystem.TALENT_ORDER.size() / TALENT_NODES[tid] keep working).
static var JOB_ORDER: Array[StringName] = []
static var TALENT_ORDER: Array[StringName] = []
static var TALENT_NODES: Dictionary = {}

static var _loaded: bool = false
static var _jobs_cache: Dictionary = {}
static var _branches_cache: Dictionary = {}
static var _branch_order: Array[StringName] = []
static var _root_branch: StringName = &"root"
static var _economy: Dictionary = {}


static func _to_sn_array(raw_var: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if raw_var is Array:
		for item in raw_var:
			var s := StringName(str(item))
			if s != &"" and not out.has(s):
				out.append(s)
	elif raw_var != null:
		var s := StringName(str(raw_var))
		if s != &"" and not out.has(s):
			out.append(s)
	return out


static func _ensure_jobs_loaded() -> void:
	_ensure_loaded()


static func _ensure_loaded() -> void:
	if _loaded:
		return
	var path := JOB_CLASSES_JSON_PATH
	if not FileAccess.file_exists(path):
		push_warning("JobTalentSystem: missing config JSON " + path)
		_loaded = true
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		reload_from_dict(parsed as Dictionary)
	else:
		push_warning("JobTalentSystem: invalid JSON in " + path)
		_loaded = true


## Reloads job / branch / talent / economy tables from an arbitrary JSON file (modding & tests).
static func reload_from_file(path: String = JOB_CLASSES_JSON_PATH) -> bool:
	if not FileAccess.file_exists(path):
		push_warning("JobTalentSystem: cannot find config file " + path)
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_warning("JobTalentSystem: JSON root is not a Dictionary in " + path)
		return false
	reload_from_dict(parsed as Dictionary)
	return true


## Rebuilds all in-memory tables from a parsed JSON Dictionary.
static func reload_from_dict(data: Dictionary) -> void:
	_jobs_cache.clear()
	JOB_ORDER.clear()
	TALENT_ORDER.clear()
	TALENT_NODES.clear()
	_branches_cache.clear()
	_branch_order.clear()
	_root_branch = &"root"

	for item_var in data.get("job_classes", []):
		if not (item_var is Dictionary):
			continue
		var d: Dictionary = (item_var as Dictionary).duplicate(true)
		var jid := StringName(str(d.get("id", "")))
		if jid == &"" or _jobs_cache.has(jid):
			continue
		d["id"] = String(jid)
		_jobs_cache[jid] = d
		JOB_ORDER.append(jid)

	var tt_var: Variant = data.get("talent_tree", {})
	var tt: Dictionary = tt_var if tt_var is Dictionary else {}
	_root_branch = StringName(str(tt.get("root_branch", "root")))
	if _root_branch == &"":
		_root_branch = &"root"

	var raw_econ: Variant = tt.get("economy", {})
	if raw_econ is Dictionary:
		var ed: Dictionary = raw_econ
		_economy = {
			"initial_points": maxi(0, int(ed.get("initial_points", INITIAL_TALENT_POINTS))),
			"quest_points": maxi(0, int(ed.get("quest_points", QUEST_TALENT_POINTS))),
			"main_quest_extra_points": maxi(0, int(ed.get("main_quest_extra_points", MAIN_QUEST_EXTRA_TALENT_POINTS))),
			"cycle_points": maxi(0, int(ed.get("cycle_points", CYCLE_TALENT_POINTS))),
		}
	else:
		_economy = {
			"initial_points": INITIAL_TALENT_POINTS,
			"quest_points": QUEST_TALENT_POINTS,
			"main_quest_extra_points": MAIN_QUEST_EXTRA_TALENT_POINTS,
			"cycle_points": CYCLE_TALENT_POINTS,
		}

	for b_var in tt.get("branches", []):
		if not (b_var is Dictionary):
			continue
		var b: Dictionary = b_var
		var bid := StringName(str(b.get("id", "")))
		if bid == &"" or _branches_cache.has(bid):
			continue
		var b_jobs: Array[StringName] = []
		if b.has("jobs"):
			b_jobs = _to_sn_array(b["jobs"])
		elif b.has("job"):
			b_jobs = _to_sn_array(b["job"])
		var b_title := str(b.get("title", b.get("label", String(bid))))
		_branches_cache[bid] = {
			"id": bid,
			"title": b_title,
			"label": str(b.get("label", b_title)),
			"color": Color.from_string(str(b.get("color", "")), Color(0.32, 0.85, 0.9)),
			"jobs": b_jobs,
		}
		_branch_order.append(bid)
	if _root_branch != &"" and not _branches_cache.has(_root_branch):
		_branches_cache[_root_branch] = {
			"id": _root_branch, "title": "通用根基（任意职业生效）", "label": "通用根基",
			"color": Color(0.32, 0.85, 0.9), "jobs": [] as Array[StringName],
		}
		_branch_order.push_front(_root_branch)

	for n_var in tt.get("nodes", []):
		if not (n_var is Dictionary):
			continue
		var n: Dictionary = n_var
		var tid := StringName(str(n.get("id", "")))
		if tid == &"" or TALENT_NODES.has(tid):
			continue
		var branch_id := StringName(str(n.get("branch", String(_root_branch))))
		if branch_id == &"":
			branch_id = _root_branch

		var reqs: Array[StringName] = []
		if n.has("req"):
			for r_sn in _to_sn_array(n["req"]):
				if not reqs.has(r_sn):
					reqs.append(r_sn)
		if n.has("reqs"):
			for r_sn2 in _to_sn_array(n["reqs"]):
				if not reqs.has(r_sn2):
					reqs.append(r_sn2)
		var legacy_req: StringName = reqs[0] if not reqs.is_empty() else &""

		var scope_jobs: Array[StringName] = []
		if n.has("jobs"):
			scope_jobs = _to_sn_array(n["jobs"])
		elif n.has("job") and str(n.get("job", "")) != "":
			scope_jobs = _to_sn_array(n["job"])
		elif _branches_cache.has(branch_id):
			scope_jobs = ((_branches_cache[branch_id] as Dictionary)["jobs"] as Array[StringName]).duplicate()
		var legacy_job: StringName = scope_jobs[0] if scope_jobs.size() == 1 else &""

		var bonus_var: Variant = n.get("bonus", {})
		var bonus: Dictionary = (bonus_var as Dictionary).duplicate(true) if bonus_var is Dictionary else {}

		var node := {
			"id": tid,
			"name": str(n.get("name", String(tid))),
			"branch": branch_id,
			"cost": maxi(1, int(n.get("cost", 1))),
			"req": legacy_req,
			"reqs": reqs,
			"job": legacy_job,
			"jobs": scope_jobs,
			"bonus": bonus,
			"desc": str(n.get("desc", "")),
		}
		TALENT_NODES[tid] = node
		TALENT_ORDER.append(tid)

	# Ensure any branch id referenced by nodes has a column even if omitted from branches[].
	for tid0 in TALENT_ORDER:
		var ref_b := StringName(str((TALENT_NODES[tid0] as Dictionary).get("branch", _root_branch)))
		if ref_b != &"" and not _branches_cache.has(ref_b):
			_branches_cache[ref_b] = {
				"id": ref_b, "title": String(ref_b) + "系天赋", "label": String(ref_b) + "系天赋",
				"color": Color(0.55, 0.8, 1.0), "jobs": [ref_b] as Array[StringName],
			}
			_branch_order.append(ref_b)

	# Extensibility convenience: if a job has scoped talent nodes but no branch column in JSON,
	# synthesize an implicit column for that job automatically.
	var implicit_jobs: Array[StringName] = []
	for tid in TALENT_ORDER:
		var sj: Array = (TALENT_NODES[tid] as Dictionary)["jobs"]
		for job_ref in sj:
			var j_id := StringName(str(job_ref))
			if j_id == &"" or implicit_jobs.has(j_id):
				continue
			var covered := false
			for bid in _branch_order:
				if (((_branches_cache[bid] as Dictionary)["jobs"] as Array).has(j_id)) and bid != _root_branch:
					covered = true
					break
			if not covered:
				implicit_jobs.append(j_id)
	for j_id2 in implicit_jobs:
		if _branch_order.has(j_id2):
			continue
		var jname := get_job_name(j_id2)
		_branches_cache[j_id2] = {
			"id": j_id2, "title": jname + "系天赋", "label": jname + "系天赋",
			"color": Color(0.55, 0.8, 1.0), "jobs": [j_id2] as Array[StringName],
		}
		_branch_order.append(j_id2)

	_loaded = true


static func get_default_job_id() -> StringName:
	_ensure_loaded()
	if _jobs_cache.has(DEFAULT_JOB_ID):
		return DEFAULT_JOB_ID
	if not JOB_ORDER.is_empty():
		return JOB_ORDER[0]
	return DEFAULT_JOB_ID


static func get_economy() -> Dictionary:
	_ensure_loaded()
	return _economy.duplicate(true)


static func get_initial_talent_points() -> int:
	_ensure_loaded()
	return int(_economy.get("initial_points", INITIAL_TALENT_POINTS))


static func is_valid_job(job_id: StringName) -> bool:
	_ensure_jobs_loaded()
	return _jobs_cache.has(job_id)


static func get_job_ids() -> Array[StringName]:
	_ensure_loaded()
	return JOB_ORDER.duplicate()


static func get_job_def(job_id: StringName) -> Dictionary:
	_ensure_jobs_loaded()
	if _jobs_cache.has(job_id):
		return (_jobs_cache[job_id] as Dictionary).duplicate(true)
	var fallback := get_default_job_id()
	if _jobs_cache.has(fallback):
		return (_jobs_cache[fallback] as Dictionary).duplicate(true)
	return {}


static func get_job_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for jid in get_job_ids():
		out.append(get_job_def(jid))
	return out


static func get_job_id(state: CycleStateData) -> StringName:
	if state != null and is_valid_job(state.protagonist_job_id):
		return state.protagonist_job_id
	return get_default_job_id()


static func get_job_name(job_id: StringName) -> String:
	return str(get_job_def(job_id).get("name", String(job_id)))


## Returns the sheet path configured for a job ("sprite_sheet" override or convention).
## Only resolves valid jobs; returns "" for unknown job ids.
static func get_job_sprite_path(job_id: StringName) -> String:
	_ensure_loaded()
	if not _jobs_cache.has(job_id):
		return ""
	var def: Dictionary = _jobs_cache[job_id]
	var raw := str(def.get("sprite_sheet", "")).strip_edges()
	if raw != "":
		if raw.begins_with("res://"):
			return raw
		if raw.ends_with(".png"):
			return DEFAULT_HERO_SPRITE_DIR.path_join(raw)
		return DEFAULT_HERO_SPRITE_DIR.path_join(raw + ".png")
	if job_id == DEFAULT_JOB_ID:
		return DEFAULT_HERO_SPRITE_DIR.path_join("hero_1.png")
	return DEFAULT_HERO_SPRITE_DIR.path_join("hero_1_%s.png" % String(job_id))


static func get_talent_def(talent_id: StringName) -> Dictionary:
	_ensure_loaded()
	if TALENT_NODES.has(talent_id):
		return (TALENT_NODES[talent_id] as Dictionary).duplicate(true)
	return {}


static func get_talent_ids() -> Array[StringName]:
	_ensure_loaded()
	return TALENT_ORDER.duplicate()


static func get_root_branch_id() -> StringName:
	_ensure_loaded()
	return _root_branch


static func get_talent_branches() -> Array[Dictionary]:
	_ensure_loaded()
	var out: Array[Dictionary] = []
	for bid in _branch_order:
		if _branches_cache.has(bid):
			out.append((_branches_cache[bid] as Dictionary).duplicate(true))
	return out


static func get_talent_branch(branch_id: StringName) -> Dictionary:
	_ensure_loaded()
	if _branches_cache.has(branch_id):
		return (_branches_cache[branch_id] as Dictionary).duplicate(true)
	return {}


static func get_talent_bonuses(state: CycleStateData, job_id: StringName = &"") -> Dictionary:
	_ensure_loaded()
	var eff_job := job_id
	if eff_job == &"":
		eff_job = get_job_id(state)
	var out: Dictionary = {"max_hp": 0, "atk": 0, "speed": 0.0, "crit_bonus": 0.0}
	if state == null:
		return out
	for tid in TALENT_ORDER:
		if not state.unlocked_talents.has(tid):
			continue
		var node: Dictionary = TALENT_NODES[tid]
		var scope_jobs: Array = node.get("jobs", [])
		if not scope_jobs.is_empty():
			var matches_job := false
			for sj in scope_jobs:
				if StringName(str(sj)) == eff_job:
					matches_job = true
					break
			if not matches_job:
				continue
		var b: Dictionary = node.get("bonus", {})
		for k in b.keys():
			if b[k] is int or b[k] is float:
				var key := String(k)
				if out.has(key) and out[key] is float:
					out[key] = float(out[key]) + float(b[k])
				elif out.has(key):
					out[key] = int(out[key]) + int(b[k])
				else:
					out[key] = b[k]
	return out


static func get_effective_stats(state: CycleStateData, job_id: StringName = &"") -> Dictionary:
	var eff_job := job_id
	if eff_job == &"":
		eff_job = get_job_id(state)
	if not is_valid_job(eff_job):
		eff_job = get_default_job_id()
	var def := get_job_def(eff_job)
	var b := get_talent_bonuses(state, eff_job)
	return {
		"max_hp": int(def.get("max_hp", 44)) + int(b["max_hp"]),
		"atk": int(def.get("atk", 13)) + int(b["atk"]),
		"speed": float(def.get("speed", 11.0)) + float(b["speed"]),
		"crit_bonus": float(b["crit_bonus"]),
	}


static func crit_bonus_for(state: CycleStateData, job_id: StringName = &"") -> float:
	return float(get_talent_bonuses(state, job_id)["crit_bonus"])


static func can_learn(state: CycleStateData, talent_id: StringName) -> Dictionary:
	_ensure_loaded()
	if state == null or not TALENT_NODES.has(talent_id):
		return {"ok": false, "reason": "未知天赋"}
	if state.unlocked_talents.has(talent_id):
		return {"ok": false, "reason": "已习得"}
	var node: Dictionary = TALENT_NODES[talent_id]
	var missing: Array[String] = []
	for r_item in node.get("reqs", []):
		var rid := StringName(str(r_item))
		if rid != &"" and not state.unlocked_talents.has(rid):
			missing.append(str(get_talent_def(rid).get("name", String(rid))))
	if not missing.is_empty():
		return {"ok": false, "reason": "需前置：" + "、".join(missing)}
	var cost := int(node.get("cost", 1))
	if state.talent_points < cost:
		return {"ok": false, "reason": "天赋点不足（需 %d）" % cost}
	return {"ok": true, "reason": "可学习"}


static func learn_talent(state: CycleStateData, talent_id: StringName) -> bool:
	var check := can_learn(state, talent_id)
	if not bool(check["ok"]):
		return false
	var node: Dictionary = get_talent_def(talent_id)
	state.talent_points -= int(node.get("cost", 1))
	state.unlocked_talents.append(talent_id)
	return true


static func respec_talents(state: CycleStateData) -> int:
	_ensure_loaded()
	if state == null:
		return 0
	var refund := 0
	for tid in state.unlocked_talents:
		if TALENT_NODES.has(tid):
			refund += int((TALENT_NODES[tid] as Dictionary).get("cost", 1))
	state.unlocked_talents.clear()
	state.talent_points += refund
	return refund


static func grant_for_quest_completion(state: CycleStateData, tpl: QuestData) -> int:
	_ensure_loaded()
	if state == null or tpl == null:
		return 0
	var gain := int(_economy.get("quest_points", QUEST_TALENT_POINTS))
	if tpl.type == QuestData.QuestType.MAIN:
		gain += int(_economy.get("main_quest_extra_points", MAIN_QUEST_EXTRA_TALENT_POINTS))
	state.talent_points += gain
	return gain


static func grant_for_new_cycle(state: CycleStateData) -> int:
	_ensure_loaded()
	if state == null:
		return 0
	var gain := int(_economy.get("cycle_points", CYCLE_TALENT_POINTS))
	state.talent_points += gain
	return gain


static func change_job(state: CycleStateData, job_id: StringName) -> bool:
	if state == null or not is_valid_job(job_id):
		return false
	state.protagonist_job_id = job_id
	return true


## Updates hero_1's roster dictionary in place without touching name ("凯") or CP/stress.
## rescale_hp=true is used for explicit job switches (HP ratio preserved, dead stays 0);
## rescale_hp=false is idempotent for talent learn/respec (max_hp grows without free heal).
static func apply_to_roster_entry(entry: Dictionary, state: CycleStateData, rescale_hp: bool = false) -> void:
	if entry.is_empty():
		return
	_ensure_loaded()
	var job_id := get_job_id(state)
	var def := get_job_def(job_id)
	var stats := get_effective_stats(state, job_id)
	var new_max := maxi(1, int(stats["max_hp"]))
	var old_max := maxi(1, int(entry.get("max_hp", new_max)))
	var old_hp := int(entry.get("hp", new_max))

	entry["job_id"] = job_id
	entry["job_name"] = str(def.get("name", job_id))
	entry["role"] = StringName(str(def.get("role", "vanguard_breaker")))
	entry["role_label"] = str(def.get("role_label", def.get("name", job_id)))
	var ids := PackedStringArray()
	for sid_var in def.get("skill_ids", []):
		ids.append(str(sid_var))
	entry["skill_ids"] = ids
	entry["s_craft_id"] = StringName(str(def.get("s_craft_id", "")))
	entry["max_hp"] = new_max
	entry["atk"] = int(stats["atk"])
	entry["speed"] = float(stats["speed"])
	entry["talent_bonuses"] = get_talent_bonuses(state, job_id)

	if rescale_hp:
		entry["hp"] = 0 if old_hp <= 0 else clampi(int(round(float(old_hp) * float(new_max) / float(old_max))), 1, new_max)
	else:
		entry["hp"] = clampi(old_hp, 0, new_max)
