class_name CompanionData
extends Resource

## Static companion template authored in data/skills/mvp_skills.json.
## Regenerated into data/skills/companions/*.tres via tools/import_skills.gd.

@export var id: StringName
@export var companion_name: String
@export var role: StringName
@export var role_label: String
@export var skill_ids: PackedStringArray = PackedStringArray()
@export var s_craft_id: StringName

@export_group("Base Stats")
@export var max_hp: int = 30
@export var cp: int = 0
@export var stress: int = 0
@export var atk: int = 10
@export var speed: float = 10.0

@export_multiline var notes: String

func to_roster_entry() -> Dictionary:
	return {
		"id": id,
		"name": companion_name,
		"role": role,
		"role_label": role_label,
		"hp": max_hp,
		"max_hp": max_hp,
		"cp": cp,
		"stress": stress,
		"atk": atk,
		"speed": speed,
		"is_player": true,
		"skill_ids": skill_ids,
		"s_craft_id": s_craft_id,
	}
