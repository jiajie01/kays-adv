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
const CAST_ACCENT := Color(0.84, 0.60, 1.0)
const UPCOMING_ACCENT := Color(0.58, 0.94, 1.0)

var summary_label: Label
var highlight_label: Label
var _row: HBoxContainer
var _slots_box: HBoxContainer
var _slot_panels: Array[PanelContainer] = []
var _slot_labels: Array[Label] = []
var _last_tags: Dictionary = {}
var _active_uid: StringName = &""
var _casting_uids: Array[StringName] = []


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
	active_uid: StringName = &"",
	casting_uids: Array[StringName] = []
) -> void:
	_last_tags = tags
	_active_uid = active_uid
	_casting_uids = casting_uids.duplicate()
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

	var marked_active := false
	var marked_upcoming := false
	for i in range(order.size()):
		if i > 0:
			var arrow := Label.new()
			arrow.text = "›"
			arrow.add_theme_font_size_override("font_size", 11)
			arrow.add_theme_color_override("font_color", UiTheme.BATTLE_EDGE)
			arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_slots_box.add_child(arrow)

		var item: Dictionary = order[i]
		var uid: StringName = StringName(str(item["unit_id"]))
		var tag_str := str(item.get("tag", ""))
		var slot_tags: Array[String] = _tags_for(uid)
		var is_active := uid == active_uid and not marked_active
		if is_active:
			marked_active = true
		var is_casting := tag_str == "CAST" or bool(item.get("is_casting", false))
		var is_upcoming := not is_active and not marked_upcoming
		if is_upcoming:
			marked_upcoming = true
		var is_delayed_or_interrupted := slot_tags.has("DELAY") or slot_tags.has("DELAY_CAPPED") or slot_tags.has("INTERRUPT")
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.set_meta("unit_id", uid)
		panel.set_meta("active", is_active)
		panel.set_meta("at_tags", slot_tags)
		panel.set_meta("delayed_or_interrupted", is_delayed_or_interrupted)
		panel.set_meta("casting", is_casting)
		panel.set_meta("caster_unit", is_casting or casting_uids.has(uid))
		panel.set_meta("upcoming", is_upcoming)
		var border_col := UiTheme.BATTLE_EDGE
		if is_active:
			border_col = UiTheme.GOLD
		elif not slot_tags.is_empty():
			border_col = _border_color(slot_tags)
		elif is_casting:
			border_col = CAST_ACCENT
		elif is_upcoming or is_delayed_or_interrupted:
			border_col = UPCOMING_ACCENT if is_upcoming else _border_color(slot_tags)
		panel.add_theme_stylebox_override("panel", UiTheme.battle_slot_box(
			border_col, is_active or is_casting or is_upcoming or not slot_tags.is_empty()
		))

		var label := Label.new()
		label.set_meta("unit_id", uid)
		label.text = ("▶ " if is_active else "") + str(unit_names.get(uid, uid)) + _cast_mark(tag_str) + _suffix(slot_tags)
		label.add_theme_font_size_override("font_size", 11)
		var label_col := UiTheme.TEXT
		if is_active:
			label_col = UiTheme.GOLD
		elif not slot_tags.is_empty():
			label_col = _text_color(slot_tags)
		elif is_casting:
			label_col = CAST_ACCENT
		elif is_upcoming:
			label_col = UPCOMING_ACCENT
		label.add_theme_color_override("font_color", label_col)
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


func get_casting_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(_slot_panels.size()):
		if bool(_slot_panels[i].get_meta("casting", false)):
			out.append({"unit_id": _slot_panels[i].get_meta("unit_id", &""), "text": _slot_labels[i].text, "index": i})
	return out


func get_slot_states() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(_slot_panels.size()):
		var p := _slot_panels[i]
		out.append({
			"unit_id": p.get_meta("unit_id", &""),
			"active": bool(p.get_meta("active", false)),
			"casting": bool(p.get_meta("casting", false)),
			"caster_unit": bool(p.get_meta("caster_unit", false)),
			"upcoming": bool(p.get_meta("upcoming", false)),
			"delayed_or_interrupted": bool(p.get_meta("delayed_or_interrupted", false)),
			"text": _slot_labels[i].text,
		})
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
