class_name JobTalentSystem
extends RefCounted

## Pure protagonist job-change + talent-tree logic (no scene nodes, no .tres mutation).
## Protagonist is hero_1 ("凯"); job definitions & job skill ids are authored in
## data/skills/mvp_skills.json ("job_classes"), while talent tree nodes live here.
## Persistence uses CycleStateData Meta fields so jobs and talents carry across cycles.

const DEFAULT_JOB_ID: StringName = &"warrior"
const JOB_ORDER: Array[StringName] = [&"warrior", &"mage", &"archer"]
const JOB_CLASSES_JSON_PATH: String = "res://data/skills/mvp_skills.json"

## Talent point economy (anti-farming: quest completion is a one-way active->completed
## transition per cycle; new-cycle bonus only fires on cycle advance).
const INITIAL_TALENT_POINTS: int = 2
const QUEST_TALENT_POINTS: int = 1
const MAIN_QUEST_EXTRA_TALENT_POINTS: int = 1
const CYCLE_TALENT_POINTS: int = 2

const TALENT_ORDER: Array[StringName] = [
	&"tal_root_hp", &"tal_root_atk",
	&"tal_war_hp", &"tal_war_atk", &"tal_war_master",
	&"tal_mag_atk", &"tal_mag_spd", &"tal_mag_master",
	&"tal_arc_crit", &"tal_arc_spd", &"tal_arc_master",
]

## job = &"" -> bonus applies to Kai in every job; otherwise only when in that job.
const TALENT_NODES: Dictionary = {
	&"tal_root_hp": {
		"id": &"tal_root_hp", "name": "体魄淬炼", "branch": &"root", "cost": 1, "req": &"",
		"job": &"", "bonus": {"max_hp": 8, "atk": 0, "speed": 0.0, "crit_bonus": 0.0},
		"desc": "全职业：凯最大生命 +8",
	},
	&"tal_root_atk": {
		"id": &"tal_root_atk", "name": "磨砺锋芒", "branch": &"root", "cost": 1, "req": &"",
		"job": &"", "bonus": {"max_hp": 0, "atk": 2, "speed": 0.0, "crit_bonus": 0.0},
		"desc": "全职业：凯攻击 +2",
	},
	&"tal_war_hp": {
		"id": &"tal_war_hp", "name": "重装血脉", "branch": &"warrior", "cost": 1, "req": &"",
		"job": &"warrior", "bonus": {"max_hp": 12, "atk": 0, "speed": 0.0, "crit_bonus": 0.0},
		"desc": "战士限定：最大生命 +12",
	},
	&"tal_war_atk": {
		"id": &"tal_war_atk", "name": "破阵重锋", "branch": &"warrior", "cost": 1, "req": &"tal_war_hp",
		"job": &"warrior", "bonus": {"max_hp": 0, "atk": 3, "speed": 0.0, "crit_bonus": 0.0},
		"desc": "战士限定：攻击 +3",
	},
	&"tal_war_master": {
		"id": &"tal_war_master", "name": "不灭战意", "branch": &"warrior", "cost": 2, "req": &"tal_war_atk",
		"job": &"warrior", "bonus": {"max_hp": 8, "atk": 4, "speed": 0.0, "crit_bonus": 0.08},
		"desc": "战士限定：生命 +8、攻击 +4、暴击 +8%",
	},
	&"tal_mag_atk": {
		"id": &"tal_mag_atk", "name": "星辉专注", "branch": &"mage", "cost": 1, "req": &"",
		"job": &"mage", "bonus": {"max_hp": 0, "atk": 3, "speed": 0.0, "crit_bonus": 0.0},
		"desc": "法师限定：攻击 +3",
	},
	&"tal_mag_spd": {
		"id": &"tal_mag_spd", "name": "疾咏心智", "branch": &"mage", "cost": 1, "req": &"tal_mag_atk",
		"job": &"mage", "bonus": {"max_hp": 4, "atk": 0, "speed": 1.5, "crit_bonus": 0.0},
		"desc": "法师限定：速度 +1.5、生命 +4",
	},
	&"tal_mag_master": {
		"id": &"tal_mag_master", "name": "天陨咏唱", "branch": &"mage", "cost": 2, "req": &"tal_mag_spd",
		"job": &"mage", "bonus": {"max_hp": 0, "atk": 5, "speed": 0.0, "crit_bonus": 0.10},
		"desc": "法师限定：攻击 +5、暴击 +10%",
	},
	&"tal_arc_crit": {
		"id": &"tal_arc_crit", "name": "鹰眼锐目", "branch": &"archer", "cost": 1, "req": &"",
		"job": &"archer", "bonus": {"max_hp": 0, "atk": 2, "speed": 0.0, "crit_bonus": 0.08},
		"desc": "弓手限定：攻击 +2、暴击 +8%",
	},
	&"tal_arc_spd": {
		"id": &"tal_arc_spd", "name": "风行疾步", "branch": &"archer", "cost": 1, "req": &"tal_arc_crit",
		"job": &"archer", "bonus": {"max_hp": 0, "atk": 0, "speed": 2.0, "crit_bonus": 0.0},
		"desc": "弓手限定：速度 +2.0",
	},
	&"tal_arc_master": {
		"id": &"tal_arc_master", "name": "追猎神射", "branch": &"archer", "cost": 2, "req": &"tal_arc_spd",
		"job": &"archer", "bonus": {"max_hp": 0, "atk": 4, "speed": 0.0, "crit_bonus": 0.10},
		"desc": "弓手限定：攻击 +4、暴击 +10%",
	},
}

static var _jobs_cache: Dictionary = {}


static func _ensure_jobs_loaded() -> void:
	if not _jobs_cache.is_empty():
		return
	var text := FileAccess.get_file_as_string(JOB_CLASSES_JSON_PATH)
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		for item_var in (parsed as Dictionary).get("job_classes", []):
			if item_var is Dictionary:
				var d: Dictionary = item_var
				var jid := StringName(str(d.get("id", "")))
				if jid != &"":
					_jobs_cache[jid] = d.duplicate(true)


static func is_valid_job(job_id: StringName) -> bool:
	_ensure_jobs_loaded()
	return _jobs_cache.has(job_id)


static func get_job_ids() -> Array[StringName]:
	_ensure_jobs_loaded()
	var out: Array[StringName] = []
	for jid in JOB_ORDER:
		if _jobs_cache.has(jid):
			out.append(jid)
	return out


static func get_job_def(job_id: StringName) -> Dictionary:
	_ensure_jobs_loaded()
	if _jobs_cache.has(job_id):
		return (_jobs_cache[job_id] as Dictionary).duplicate(true)
	if _jobs_cache.has(DEFAULT_JOB_ID):
		return (_jobs_cache[DEFAULT_JOB_ID] as Dictionary).duplicate(true)
	return {}


static func get_job_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for jid in get_job_ids():
		out.append(get_job_def(jid))
	return out


static func get_job_id(state: CycleStateData) -> StringName:
	if state != null and is_valid_job(state.protagonist_job_id):
		return state.protagonist_job_id
	return DEFAULT_JOB_ID


static func get_job_name(job_id: StringName) -> String:
	return str(get_job_def(job_id).get("name", "战士"))


static func get_talent_def(talent_id: StringName) -> Dictionary:
	return TALENT_NODES.get(talent_id, {})


static func get_talent_bonuses(state: CycleStateData, job_id: StringName = &"") -> Dictionary:
	var eff_job := job_id
	if eff_job == &"":
		eff_job = get_job_id(state)
	var bonus_max_hp := 0
	var bonus_atk := 0
	var bonus_speed := 0.0
	var bonus_crit := 0.0
	for tid in TALENT_ORDER:
		if state == null or not state.unlocked_talents.has(tid):
			continue
		var node: Dictionary = TALENT_NODES[tid]
		var scope_job := StringName(str(node.get("job", "")))
		if scope_job != &"" and scope_job != eff_job:
			continue
		var b: Dictionary = node.get("bonus", {})
		bonus_max_hp += int(b.get("max_hp", 0))
		bonus_atk += int(b.get("atk", 0))
		bonus_speed += float(b.get("speed", 0.0))
		bonus_crit += float(b.get("crit_bonus", 0.0))
	return {"max_hp": bonus_max_hp, "atk": bonus_atk, "speed": bonus_speed, "crit_bonus": bonus_crit}


static func get_effective_stats(state: CycleStateData, job_id: StringName = &"") -> Dictionary:
	var eff_job := job_id
	if eff_job == &"":
		eff_job = get_job_id(state)
	if not is_valid_job(eff_job):
		eff_job = DEFAULT_JOB_ID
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
	if state == null or not TALENT_NODES.has(talent_id):
		return {"ok": false, "reason": "未知天赋"}
	if state.unlocked_talents.has(talent_id):
		return {"ok": false, "reason": "已习得"}
	var node: Dictionary = TALENT_NODES[talent_id]
	var req := StringName(str(node.get("req", &"")))
	if req != &"" and not state.unlocked_talents.has(req):
		return {"ok": false, "reason": "需前置：%s" % str((TALENT_NODES[req] as Dictionary).get("name", req))}
	var cost := int(node.get("cost", 1))
	if state.talent_points < cost:
		return {"ok": false, "reason": "天赋点不足（需 %d）" % cost}
	return {"ok": true, "reason": "可学习"}


static func learn_talent(state: CycleStateData, talent_id: StringName) -> bool:
	var check := can_learn(state, talent_id)
	if not bool(check["ok"]):
		return false
	var node: Dictionary = TALENT_NODES[talent_id]
	state.talent_points -= int(node.get("cost", 1))
	state.unlocked_talents.append(talent_id)
	return true


static func respec_talents(state: CycleStateData) -> int:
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
	if state == null or tpl == null:
		return 0
	var gain := QUEST_TALENT_POINTS
	if tpl.type == QuestData.QuestType.MAIN:
		gain += MAIN_QUEST_EXTRA_TALENT_POINTS
	state.talent_points += gain
	return gain


static func grant_for_new_cycle(state: CycleStateData) -> int:
	if state == null:
		return 0
	state.talent_points += CYCLE_TALENT_POINTS
	return CYCLE_TALENT_POINTS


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
	var job_id := get_job_id(state)
	var def := get_job_def(job_id)
	var stats := get_effective_stats(state, job_id)
	var new_max := maxi(1, int(stats["max_hp"]))
	var old_max := maxi(1, int(entry.get("max_hp", new_max)))
	var old_hp := int(entry.get("hp", new_max))

	entry["job_id"] = job_id
	entry["job_name"] = str(def.get("name", "战士"))
	entry["role"] = StringName(str(def.get("role", "vanguard_breaker")))
	entry["role_label"] = str(def.get("role_label", "战士"))
	var ids := PackedStringArray()
	for sid_var in def.get("skill_ids", []):
		ids.append(str(sid_var))
	entry["skill_ids"] = ids
	entry["s_craft_id"] = StringName(str(def.get("s_craft_id", "")))
	entry["max_hp"] = new_max
	entry["atk"] = int(stats["atk"])
	entry["speed"] = float(stats["speed"])

	if rescale_hp:
		entry["hp"] = 0 if old_hp <= 0 else clampi(int(round(float(old_hp) * float(new_max) / float(old_max))), 1, new_max)
	else:
		entry["hp"] = clampi(old_hp, 0, new_max)
