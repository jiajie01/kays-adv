class_name QuestData
extends Resource

enum QuestType { BOUNTY, SURVEY, CHARACTER, MAIN }
enum ExpireAction { FAIL, EVOLVE, PERSIST }

@export var id: StringName
@export var title: String
@export_multiline var description: String
@export var type: QuestType = QuestType.BOUNTY

@export_group("Unlock & Time")
@export var min_cycle: int = 1
@export var required_quests: Array[StringName] = []
@export var required_flags: Array[StringName] = []
@export var duration_days: int = 0
@export var expire_action: ExpireAction = ExpireAction.FAIL
@export var evolve_to_quest_id: StringName = &""

@export_group("Objectives")
@export var target_dungeon_id: StringName = &""
@export var target_type: StringName = &"clear_boss"
@export var target_id: StringName = &""
@export var target_count: int = 1

@export_group("Rewards & Consequences")
@export var reward_gold: int = 100
@export var reward_reputation: int = 20
@export var reward_flags: Array[StringName] = []
@export var fail_flags: Array[StringName] = []
