class_name ATBar
extends PanelContainer

## V4-12: thin horizontal AT timeline. Single row = caption + slot chips + hover tags,
## themed with the shared battle HUD StyleBoxFlat. Presentation only.

const TAG_LABELS := {
	"S-CRAFT": "[插队]",
	"INTERRUPT": "[打断]",
	"DELAY": "[延迟]",
	"DELAY_CAPPED": "[延迟上限]",
	"HASTE": "[加速]",
}
const TAG_COLORS := {
	"S-CRAFT": Color(1.0, 0.85, 0.35),
	"INTERRUPT": Color(1.0, 0.45, 0.35),
	"DELAY": Color(0.45, 0.82, 1.0),
	"DELAY_CAPPED": Color(0.72, 0.68, 0.62),
	"HASTE": Color(0.45, 1.0, 0.68),
}

var summary_label: Label
var highlight_label: Label
var _row: HBoxContainer
var _slots_box: HBoxContainer
var _slot_panels: Array[PanelContainer] = []
var _slot_labels: Array[Label] = []
var _last_tags: Dictionary = {}
var _active_uid: StringName = &""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UiTheme.battle_panel_box(UiTheme.CYAN.darkened(0.5), false, 1))
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 8)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_row)

	summary_label = Label.new()
	summary_label.add_theme_font_size_override("font_size", 12)
	summary_label.add_theme_color_override("font_color", UiTheme.MUTED)
	summary_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(summary_label)

	_slots_box = HBoxContainer.new()
	_slots_box.add_theme_constant_override("separation", 2)
	_slots_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(_slots_box)

	highlight_label = Label.new()
	highlight_label.add_theme_font_size_override("font_size", 11)
	highlight_label.add_theme_color_override("font_color", UiTheme.CYAN)
	highlight_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	highlight_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	highlight_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	highlight_label.clip_text = true
	_row.add_child(highlight_label)


func setup(
	order: Array[Dictionary],
	unit_names: Dictionary,
	tags: Dictionary = {},
	round_index: int = 1,
	active_uid: StringName = &""
) -> void:
	_last_tags = tags
	_active_uid = active_uid
	var names: Array[String] = []
	for item in order:
		var uid: StringName = StringName(str(item["unit_id"]))
		names.append("%s%s" % [str(unit_names.get(uid, uid)), _cast_mark(str(item.get("tag", "")))])
	summary_label.text = "AT 预测：" + " → ".join(names) + " | 轮次 %d" % round_index

	for child in _slots_box.get_children():
		_slots_box.remove_child(child)
		child.queue_free()
	_slot_panels.clear()
	_slot_labels.clear()

	for i in range(order.size()):
		if i > 0:
			var arrow := Label.new()
			arrow.text = "›"
			arrow.add_theme_font_size_override("font_size", 11)
			arrow.add_theme_color_override("font_color", UiTheme.BATTLE_EDGE)
			arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_slots_box.add_child(arrow)

		var uid: StringName = StringName(str(order[i]["unit_id"]))
		var slot_tags: Array[String] = _tags_for(uid)
		var is_active := uid == active_uid
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.set_meta("unit_id", uid)
		panel.set_meta("active", is_active)
		panel.set_meta("at_tags", slot_tags)
		panel.set_meta("delayed_or_interrupted", slot_tags.has("DELAY") or slot_tags.has("DELAY_CAPPED") or slot_tags.has("INTERRUPT"))
		panel.add_theme_stylebox_override("panel", UiTheme.battle_slot_box(
			UiTheme.GOLD if (is_active and slot_tags.is_empty()) else _border_color(slot_tags),
			is_active or not slot_tags.is_empty()
		))

		var label := Label.new()
		label.set_meta("unit_id", uid)
		label.text = ("▶ " if is_active else "") + str(unit_names.get(uid, uid)) + _cast_mark(str(order[i].get("tag", ""))) + _suffix(slot_tags)
		label.add_theme_font_size_override("font_size", 11)
		label.add_theme_color_override("font_color",
			UiTheme.GOLD if (is_active and slot_tags.is_empty()) else _text_color(slot_tags))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(label)
		_slots_box.add_child(panel)
		_slot_panels.append(panel)
		_slot_labels.append(label)

	if tags.is_empty():
		highlight_label.text = ""
	else:
		var parts: Array[String] = []
		for uid in tags:
			parts.append("%s %s" % [str(unit_names.get(uid, uid)), " ".join(_tags_for(uid))])
		highlight_label.text = "预览影响：" + " | ".join(parts)


func get_highlighted_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(_slot_labels.size()):
		if not _last_tags.has(StringName(str(_slot_labels[i].get_meta("unit_id", "")))):
			continue
		out.append({"unit_id": _slot_labels[i].get_meta("unit_id", ""), "text": _slot_labels[i].text})
	return out


func get_slot_texts() -> Array[String]:
	var out: Array[String] = []
	for label in _slot_labels:
		out.append(label.text)
	return out


func _cast_mark(tag: String) -> String:
	if tag == "S-CRAFT":
		return "[S]"
	if tag == "CAST":
		return "[读条]"
	return ""


func _tags_for(uid: StringName) -> Array[String]:
	var raw = _last_tags.get(uid, [])
	if raw is String:
		return [str(raw)]
	if raw is Array:
		var out: Array[String] = []
		for item in raw:
			out.append(str(item))
		return out
	return []


func _suffix(slot_tags: Array[String]) -> String:
	var out := ""
	for t in slot_tags:
		out += " " + str(TAG_LABELS.get(t, ""))
	return out.rstrip(" ")


func _border_color(slot_tags: Array[String]) -> Color:
	for key in ["INTERRUPT", "S-CRAFT", "DELAY", "DELAY_CAPPED", "HASTE"]:
		if slot_tags.has(key):
			return TAG_COLORS[key]
	return UiTheme.BATTLE_EDGE


func _text_color(slot_tags: Array[String]) -> Color:
	for key in ["INTERRUPT", "S-CRAFT", "DELAY", "DELAY_CAPPED", "HASTE"]:
		if slot_tags.has(key):
			return TAG_COLORS[key]
	return UiTheme.TEXT
