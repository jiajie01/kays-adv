extends Node

signal days_advanced(days: int)
signal battle_ended(result: Dictionary)
signal cycle_started(cycle_number: int)
signal combat_event(event: Dictionary)
## V4-06: lightweight narrative event cues consumed by the screen router.
signal quest_completed(quest_id: StringName, title: String)
signal quest_evolved(from_id: StringName, to_quest_id: StringName, title: String)
signal boss_announced(boss_id: StringName)
## V4-08: pre-boss restoration and consumable use cues.
signal shrine_restored(heal_pct: int)
signal item_used(item_id: StringName, item_name: String)
