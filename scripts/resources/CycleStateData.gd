class_name CycleStateData
extends Resource

# 跨轮回继承区（Meta Progression）
@export var cycle_number: int = 1
@export var unlocked_endings: Array[StringName] = []
@export var permanent_flags: Array[StringName] = []
@export var building_levels: Dictionary = {
	"sanitarium": 1,
	"guild_board": 1,
	"forge": 1,
}
@export var hero_bond_levels: Dictionary = {}
@export var legacy_tokens: int = 0
## V4-10 (O-05): converted reputation carried toward the next legacy token (0..19, Meta).
@export var legacy_progress: int = 0
@export var carried_item_ids: Array[StringName] = []
## Protagonist (hero_1 "凯") job & talent Meta progression (preserved across cycles).
@export var protagonist_job_id: StringName = &"warrior"
@export var talent_points: int = 2
@export var unlocked_talents: Array[StringName] = []

# 当前轮回状态区（Cycle Local）
@export var current_day: int = 1
@export var doom_day_limit: int = 30
@export var gold: int = 200
@export var reputation: int = 0
@export var world_flags: Array[StringName] = []
@export var roster_runtime: Dictionary = {}
@export var quest_states: Dictionary = {}
