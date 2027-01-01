class_name QuestCatalog
extends RefCounted

## V4-28: single source of truth for the quest web.
## GameSession builds its runtime templates from here, and RouteTemplates
## validates quest-driven town boards against the same id list — the old
## duplicated KNOWN_QUEST_IDS copy in RouteTemplates is gone.
## Pure data construction: no UI, no autoloads, no scene tree.


static var _quest_ids_cache: PackedStringArray = PackedStringArray()


## Every QuestData template shipped with the MVP, in board order.
static func build_templates() -> Array[QuestData]:
	var bounty := QuestData.new()
	bounty.id = &"bounty_goblin_chief"
	bounty.title = "悬赏：哥布林头目"
	bounty.description = "在时限内讨伐迷宫深处的头目，逾期将演变为村庄防御战。"
	bounty.type = QuestData.QuestType.BOUNTY
	bounty.duration_days = 3
	bounty.expire_action = QuestData.ExpireAction.EVOLVE
	bounty.evolve_to_quest_id = &"crisis_village_siege"
	bounty.fail_flags = [&"goblin_chief_escaped"]
	bounty.target_type = &"battle_win"
	bounty.target_count = 2

	var crisis := QuestData.new()
	crisis.id = &"crisis_village_siege"
	crisis.title = "危机：村庄防御战"
	crisis.description = "头目逃脱后对村庄发起袭击，必须在 5 日内击退。"
	crisis.type = QuestData.QuestType.MAIN
	crisis.duration_days = 5
	crisis.expire_action = QuestData.ExpireAction.FAIL
	crisis.fail_flags = [&"village_fallen"]
	crisis.target_type = &"battle_win"
	crisis.target_count = 2

	var survey := QuestData.new()
	survey.id = &"survey_ruins"
	survey.title = "勘测：古代遗迹"
	survey.description = "深入遗迹记录光照变化与机关分布。"
	survey.type = QuestData.QuestType.SURVEY
	survey.duration_days = 5
	survey.expire_action = QuestData.ExpireAction.FAIL
	survey.fail_flags = [&"ruins_unmapped"]
	survey.target_type = &"battle_win"
	survey.target_count = 1

	var bond := QuestData.new()
	bond.id = &"bond_campfire"
	bond.title = "羁绊：营火旁的约定"
	bond.description = "在营地生火休整，听取同伴的心声。无期限。"
	bond.type = QuestData.QuestType.CHARACTER
	bond.duration_days = 0
	bond.expire_action = QuestData.ExpireAction.PERSIST
	bond.target_type = &"character"

	# ---- T-20: causally linked quest web (2 expiry-evolution chains + main line) ----
	# Chain A: survey_ruins (completed) -> followup_ruin_echo --expire--> crisis_ruin_breach
	var followup := QuestData.new()
	followup.id = &"followup_ruin_echo"
	followup.title = "追查：遗迹回响"
	followup.description = "追查遗迹回响，逾期将演变为裂隙失控。"
	followup.type = QuestData.QuestType.SURVEY
	followup.required_quests = [&"survey_ruins"]
	followup.duration_days = 3
	followup.expire_action = QuestData.ExpireAction.EVOLVE
	followup.evolve_to_quest_id = &"crisis_ruin_breach"
	followup.fail_flags = [&"ruin_echo_lost"]
	followup.reward_gold = 120
	followup.reward_reputation = 15
	followup.reward_flags = [&"ruin_seal_located"]
	followup.target_type = &"battle_win"
	followup.target_count = 2

	var ruin_breach := QuestData.new()
	ruin_breach.id = &"crisis_ruin_breach"
	ruin_breach.title = "危机：裂隙失控"
	ruin_breach.description = "压回遗迹裂隙，阻止灾厄蔓延。"
	ruin_breach.type = QuestData.QuestType.MAIN
	ruin_breach.duration_days = 4
	ruin_breach.expire_action = QuestData.ExpireAction.FAIL
	ruin_breach.fail_flags = [&"ruin_breach_spread"]
	ruin_breach.reward_gold = 200
	ruin_breach.reward_reputation = 30
	ruin_breach.reward_flags = [&"ruin_breach_sealed"]
	ruin_breach.target_type = &"battle_win"
	ruin_breach.target_count = 2

	# Chain B: bounty_smuggler_ring --expire--> crisis_smuggler_uprising
	var smuggler_ring := QuestData.new()
	smuggler_ring.id = &"bounty_smuggler_ring"
	smuggler_ring.title = "悬赏：走私贩头目"
	smuggler_ring.description = "清剿走私贩，逾期将演变为暴动。"
	smuggler_ring.type = QuestData.QuestType.BOUNTY
	smuggler_ring.duration_days = 3
	smuggler_ring.expire_action = QuestData.ExpireAction.EVOLVE
	smuggler_ring.evolve_to_quest_id = &"crisis_smuggler_uprising"
	smuggler_ring.fail_flags = [&"smuggler_escaped"]
	smuggler_ring.reward_gold = 150
	smuggler_ring.reward_reputation = 20
	smuggler_ring.reward_flags = [&"smuggler_ledger"]
	smuggler_ring.target_type = &"battle_win"
	smuggler_ring.target_count = 2

	var smuggler_uprising := QuestData.new()
	smuggler_uprising.id = &"crisis_smuggler_uprising"
	smuggler_uprising.title = "危机：走私贩暴动"
	smuggler_uprising.description = "平息走私贩暴动，守住据点补给线。"
	smuggler_uprising.type = QuestData.QuestType.MAIN
	smuggler_uprising.duration_days = 4
	smuggler_uprising.expire_action = QuestData.ExpireAction.FAIL
	smuggler_uprising.fail_flags = [&"smuggler_uprising_burns"]
	smuggler_uprising.reward_gold = 220
	smuggler_uprising.reward_reputation = 30
	smuggler_uprising.reward_flags = [&"smuggler_ring_broken"]
	smuggler_uprising.target_type = &"battle_win"
	smuggler_uprising.target_count = 2

	# Convergence: both crises settled -> abyss gate -> final boss showdown.
	var abyss_gate := QuestData.new()
	abyss_gate.id = &"main_abyss_gate"
	abyss_gate.title = "主线：开启深渊之门"
	abyss_gate.description = "两处危机平息后开启深渊之门，三战定局。"
	abyss_gate.type = QuestData.QuestType.MAIN
	abyss_gate.required_quests = [&"crisis_ruin_breach", &"crisis_smuggler_uprising"]
	abyss_gate.duration_days = 4
	abyss_gate.expire_action = QuestData.ExpireAction.FAIL
	abyss_gate.fail_flags = [&"abyss_gate_broken"]
	abyss_gate.reward_gold = 260
	abyss_gate.reward_reputation = 35
	abyss_gate.reward_flags = [&"abyss_gate_keyed"]
	abyss_gate.target_type = &"battle_win"
	abyss_gate.target_count = 3

	var warden_showdown := QuestData.new()
	warden_showdown.id = &"main_warden_showdown"
	warden_showdown.title = "主线：终末守望者"
	warden_showdown.description = "讨伐终末守望者，终结本轮轮回。"
	warden_showdown.type = QuestData.QuestType.MAIN
	warden_showdown.required_quests = [&"main_abyss_gate"]
	warden_showdown.duration_days = 5
	warden_showdown.expire_action = QuestData.ExpireAction.FAIL
	warden_showdown.fail_flags = [&"warden_appeased_cycle"]
	warden_showdown.reward_gold = 400
	warden_showdown.reward_reputation = 60
	warden_showdown.reward_flags = [&"abyss_warden_slain"]
	warden_showdown.target_type = &"clear_boss"
	warden_showdown.target_id = &"boss_abyss_warden"
	warden_showdown.target_count = 1

	var templates: Array[QuestData] = [
		bounty, crisis, survey, bond,
		followup, ruin_breach, smuggler_ring, smuggler_uprising, abyss_gate, warden_showdown,
	]
	return templates


## Id list derived from the templates themselves (no hand-copied duplicate).
static func quest_ids() -> PackedStringArray:
	if _quest_ids_cache.is_empty():
		for tpl in build_templates():
			_quest_ids_cache.append(String(tpl.id))
	return _quest_ids_cache


static func has_quest(quest_id: StringName) -> bool:
	return quest_ids().has(String(quest_id))


static func find_template(quest_id: StringName) -> QuestData:
	for tpl in build_templates():
		if tpl.id == quest_id:
			return tpl
	return null
