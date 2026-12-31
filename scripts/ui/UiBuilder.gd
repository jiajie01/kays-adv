class_name UiBuilder
extends RefCounted

## Helpers for building the code-driven MVP UI (O-01: themed & layout-aware).

static func make_root(parent: Control, separation: int = 10) -> VBoxContainer:
	var backdrop := PanelContainer.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.BG, UiTheme.BORDER_LIGHT, 1, 0, 0
	))
	parent.add_child(backdrop)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 12)
	backdrop.add_child(margin)

	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", separation)
	margin.add_child(root)
	return root


static func add_label(parent: Control, text: String, font_size: int = 16, color: Color = UiTheme.TEXT) -> Label:
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_label(label, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


static func add_button(parent: Control, text: String, callback: Callable, kind: String = "normal") -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	UiTheme.style_button(button, kind)
	parent.add_child(button)
	return button


static func add_spacer(parent: Control, min_height: int = 0) -> Control:
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.custom_minimum_size = Vector2(0, min_height)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(spacer)
	return spacer


static func add_divider(parent: Control, color: Color = UiTheme.BORDER) -> HSeparator:
	var sep := HSeparator.new()
	sep.add_theme_stylebox_override("separator", UiTheme.make_style(color, color, 0, 0, 0))
	sep.add_theme_constant_override("separation", 2)
	parent.add_child(sep)
	return sep


static func clear_children(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()
