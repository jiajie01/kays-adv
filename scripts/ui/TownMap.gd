class_name TownMap
extends Control

## V4-24: interactive town map stage — map backdrop + 6 clickable building
## anchors with hover highlight, status badges and a walking party leader.
## Presentation only: no gameplay state lives here; TownHub owns the logic.
##
## Art contract (pixel style / nearest neighbour / no antialiasing):
##   assets/env/town_a_map.png            1280x720 city A backdrop (no buildings/text/UI)
##   assets/env/town_b_map.png            1280x720 city B backdrop (reserved)
##   assets/ui/buildings/guild.png        48px building icon (transparent or #00FF00 key)
##   assets/ui/buildings/church.png
##   assets/ui/buildings/inn.png
##   assets/ui/buildings/shop.png
##   assets/ui/buildings/house.png
##   assets/ui/buildings/gate.png
##   assets/ui/buildings/interior_<id>.png 960x540 building interior illustration (V4-26)
##   assets/ui/icons/badge_quest.png      32px status badge (single accent color)
##   assets/ui/icons/badge_upgrade.png
##   assets/ui/icons/badge_supply.png
## Every file that is missing on disk is wired as a clearly-labeled placeholder
## node (see meta("asset_path")); missing_asset_paths() reports the checklist.

signal building_clicked(building_id: StringName)

const ICON_SIZE: Vector2 = Vector2(48.0, 48.0)
const BADGE_SIZE: Vector2 = Vector2(20.0, 20.0)
const DESIGN_SIZE: Vector2 = Vector2(1280.0, 720.0)

## Building anchors/doors/waypoints are normalized (0..1) against the map rect,
## so any backdrop resolution or window scaling keeps the same layout.
## `BUILDINGS` holds the city_a (village) alignment; `TOWN_ANCHORS` supplies
## per-town anchor/door overrides so city_b's grey citadel landmarks line up
## with the same six icon contracts (V4-31).
const BUILDINGS: Array[Dictionary] = [
	{"id": &"guild", "label": "冒险者公会", "glyph": "公",
		"desc": "接取/提交委托与当前轮回目标。",
		"accent": UiTheme.GOLD,
		"icon": "res://assets/ui/buildings/guild.png",
		"interior": "res://assets/ui/buildings/interior_guild.png",
		"anchor": Vector2(0.223, 0.32), "door": Vector2(0.223, 0.44),
		"badge": &"quest"},
	{"id": &"church", "label": "教堂·疗养院", "glyph": "堂",
		"desc": "疗养院降压、恢复与羁绊/祈祷事件。",
		"accent": UiTheme.CYAN,
		"icon": "res://assets/ui/buildings/church.png",
		"interior": "res://assets/ui/buildings/interior_church.png",
		"anchor": Vector2(0.50, 0.075), "door": Vector2(0.48, 0.21),
		"badge": &""},
	{"id": &"inn", "label": "酒店·酒馆", "glyph": "酒",
		"desc": "购买干粮补给、休整与溟月补给状态台词。",
		"accent": UiTheme.GREEN,
		"icon": "res://assets/ui/buildings/inn.png",
		"interior": "res://assets/ui/buildings/interior_inn.png",
		"anchor": Vector2(0.60, 0.52), "door": Vector2(0.60, 0.64),
		"badge": &"supply"},
	{"id": &"shop", "label": "商店·锻造坊", "glyph": "铺",
		"desc": "设施升级与购买战地包扎等市集商品。",
		"accent": UiTheme.PURPLE,
		"icon": "res://assets/ui/buildings/shop.png",
		"interior": "res://assets/ui/buildings/interior_shop.png",
		"anchor": Vector2(0.859, 0.208), "door": Vector2(0.855, 0.36),
		"badge": &"upgrade"},
	{"id": &"house", "label": "民宅", "glyph": "宅",
		"desc": "城邦传闻与他城受理情报（折叠展示）。",
		"accent": UiTheme.TEXT,
		"icon": "res://assets/ui/buildings/house.png",
		"interior": "res://assets/ui/buildings/interior_house.png",
		"anchor": Vector2(0.306, 0.71), "door": Vector2(0.30, 0.82),
		"badge": &""},
	{"id": &"gate", "label": "城门·驿站", "glyph": "门",
		"desc": "出发森林/前往下一座城，或触发轮回结算。",
		"accent": UiTheme.RED,
		"icon": "res://assets/ui/buildings/gate.png",
		"interior": "res://assets/ui/buildings/interior_gate.png",
		"anchor": Vector2(0.12, 0.60), "door": Vector2(0.12, 0.72),
		"badge": &""},
]

## V4-31: per-town anchor/door overrides keyed by town id -> building id.
## Coordinates are normalized against town_b_map.png landmarks:
## guild = NW walled courtyard pedestal, church = NE raised stone dais,
## inn = NE timber crate deck, shop = E forge yard well/anvil,
## house = SW laundry courtyard, gate = W gate tower /驿道 entrance.
const TOWN_ANCHORS: Dictionary = {
	&"city_a": {},
	&"city_b": {
		&"guild": {"anchor": Vector2(0.29, 0.22), "door": Vector2(0.37, 0.35)},
		&"church": {"anchor": Vector2(0.71, 0.11), "door": Vector2(0.64, 0.24)},
		&"inn": {"anchor": Vector2(0.90, 0.17), "door": Vector2(0.88, 0.32)},
		&"shop": {"anchor": Vector2(0.84, 0.60), "door": Vector2(0.78, 0.72)},
		&"house": {"anchor": Vector2(0.28, 0.72), "door": Vector2(0.30, 0.88)},
		&"gate": {"anchor": Vector2(0.13, 0.31), "door": Vector2(0.13, 0.47)},
	},
}

const PLAZA_POINT := Vector2(0.5, 0.62)
## V4-27: the party leader spawns each town visit at the gate station doorstep
## (城门·驿站), so the party arrives in town through the gate.
const PARTY_START_BUILDING: StringName = &"gate"

const MAP_TEX_PATHS: Dictionary = {
	&"city_a": "res://assets/env/town_a_map.png",
	&"city_b": "res://assets/env/town_b_map.png",
}
## While the dedicated town map backdrops are not on disk yet, fall back to the
## existing dungeon town backdrops so the hub never shows an empty canvas.
const MAP_FALLBACK_PATHS: Dictionary = {
	&"city_a": "res://assets/dungeon/backgrounds/bg_town_a.png",
	&"city_b": "res://assets/dungeon/backgrounds/bg_town_b.png",
}
const BADGE_PATHS: Dictionary = {
	&"quest": "res://assets/ui/icons/badge_quest.png",
	&"upgrade": "res://assets/ui/icons/badge_upgrade.png",
	&"supply": "res://assets/ui/icons/badge_supply.png",
}

var selected_building: StringName = &""

var _map_bg: TextureRect
var _walker: PartyWalker
var _building_nodes: Dictionary = {}
var _current_town: StringName = &"city_a"
var _map_texture_missing: bool = false
var _party_left_start: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	_map_bg = TextureRect.new()
	_map_bg.name = "MapBackground"
	_map_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_map_bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_map_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# V4-32: soften backdrop contrast so building icons, badges and labels stay
	# readable over detailed hand-painted maps (scrim sits above the backdrop,
	# below every interactive building node and the party walker).
	_map_bg.modulate = Color(0.90, 0.91, 0.94, 1.0)
	add_child(_map_bg)
	var scrim := ColorRect.new()
	scrim.name = "MapContrastScrim"
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.04, 0.05, 0.07, 0.22)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)

	for def in BUILDINGS:
		_building_nodes[def["id"]] = _build_building_node(def)

	_walker = PartyWalker.new()
	_walker.name = "PartyWalker"
	add_child(_walker)
	_relayout()
	set_town(_current_town)


func get_walker() -> PartyWalker:
	return _walker


func get_map_background() -> TextureRect:
	return _map_bg


## Switch the backdrop for the stationed town. Preferred order:
## dedicated town map art -> existing dungeon town backdrop -> flat placeholder.
func set_town(town_id: StringName) -> void:
	_current_town = town_id
	_apply_town_anchors(town_id)
	if _map_bg == null:
		return
	var tex: Texture2D = null
	_map_texture_missing = false
	var path := str(MAP_TEX_PATHS.get(town_id, ""))
	if path != "" and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	else:
		_map_texture_missing = true
		var fallback := str(MAP_FALLBACK_PATHS.get(town_id, ""))
		if fallback != "" and ResourceLoader.exists(fallback):
			tex = load(fallback) as Texture2D
	_map_bg.texture = tex


func map_texture_is_placeholder() -> bool:
	return _map_texture_missing


## V4-31: normalized anchor of a building under the currently stationed town.
func building_anchor(building_id: StringName) -> Vector2:
	var node := _building_nodes.get(building_id) as Dictionary
	if node.is_empty():
		return Vector2.ZERO
	return node["anchor"] as Vector2


## V4-31: restore baseline anchors, then apply the current town's overrides and
## refresh icon/walker placement (so switching city_b -> city_a is reversible).
func _apply_town_anchors(town_id: StringName) -> void:
	var overrides: Dictionary = TOWN_ANCHORS.get(town_id, {})
	for def in BUILDINGS:
		var id: StringName = def["id"]
		var node := _building_nodes.get(id) as Dictionary
		if node.is_empty():
			continue
		var o: Dictionary = overrides.get(id, {})
		node["anchor"] = o.get("anchor", def["anchor"])
		node["door"] = o.get("door", def["door"])
	_relayout()


## Show/clear the status badge above a building. `badge_id` in
## quest/upgrade/supply, or &"" to clear. Placeholder badges (label dots) show
## whenever a badge id is set; texture badges need the art file on disk.
func set_badge(building_id: StringName, badge_id: StringName) -> void:
	var node := _building_nodes.get(building_id) as Dictionary
	if node.is_empty():
		return
	var badge: Control = node["badge"]
	var tex_path := str(BADGE_PATHS.get(badge_id, ""))
	var tex: Texture2D = null
	if badge_id != &"" and ResourceLoader.exists(tex_path):
		tex = load(tex_path) as Texture2D
	if badge is TextureRect:
		(badge as TextureRect).texture = tex
		badge.visible = badge_id != &"" and tex != null
	else:
		badge.visible = badge_id != &""


## V4-36: icon PNGs are already transparent; keep the frame transparent too
## so the 48px pixel art floats on the map, with a soft shadow for readability
## and a warm rim/glow only on hover.
func _icon_frame_style(accent: Color, on: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.86, 0.55, 0.18) if on else Color(0.0, 0.0, 0.0, 0.0)
	var edge := accent.lightened(0.35) if on else accent.darkened(0.45)
	edge.a = 0.90 if on else 0.45
	sb.border_color = edge
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.set_content_margin_all(0)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.50 if on else 0.38)
	sb.shadow_size = 5 if on else 3
	sb.shadow_offset = Vector2(0.0, 2.0)
	return sb


func highlight_building(building_id: StringName, on: bool) -> void:
	var node := _building_nodes.get(building_id) as Dictionary
	if node.is_empty():
		return
	var frame: PanelContainer = node["frame"]
	var accent: Color = node["accent"]
	frame.add_theme_stylebox_override("panel", _icon_frame_style(accent, on))


## V4-27: foot position where the party leader starts in this town (gate
## station doorstep, map-local pixels).
func party_start_point() -> Vector2:
	return building_door(PARTY_START_BUILDING)


## V4-27: snap the leader back to the gate station doorstep and idle there.
func reset_party_to_start() -> void:
	if _walker == null:
		return
	_walker.stop()
	_party_left_start = false
	_walker.position = party_start_point()


## V4-25R: walk the leader straight to the building door from wherever it
## currently stands (single waypoint, no plaza detour / no corner cutting).
func walk_to_building(building_id: StringName) -> void:
	if _walker == null:
		return
	var node := _building_nodes.get(building_id) as Dictionary
	if node.is_empty():
		return
	_party_left_start = true
	var door := _to_local(node["door"] as Vector2)
	_walker.walk_path(PackedVector2Array([door]))


func building_door(building_id: StringName) -> Vector2:
	var node := _building_nodes.get(building_id) as Dictionary
	if node.is_empty():
		return _to_local(PLAZA_POINT)
	return _to_local(node["door"] as Vector2)


## V4-31: both towns share the same six building contracts but place their
## icons on different landmarks; normalized anchor docs live in TOWN_ANCHORS.
## Paths of art files this screen references that are not on disk yet.
## `_current_town`'s backdrop is listed first, then every other registered
## town map, the 6 building icons, the 6 interior illustrations and the 3
## status badges.
func missing_asset_paths() -> Array[String]:
	var missing: Array[String] = []
	var current_path := str(MAP_TEX_PATHS.get(_current_town, ""))
	if current_path != "" and not ResourceLoader.exists(current_path):
		missing.append(current_path)
	for town_id in MAP_TEX_PATHS:
		var town_path := str(MAP_TEX_PATHS[town_id])
		if town_path != current_path and not ResourceLoader.exists(town_path):
			missing.append(town_path)
	for def in BUILDINGS:
		var icon := str(def["icon"])
		if not ResourceLoader.exists(icon):
			missing.append(icon)
		var interior := str(def.get("interior", ""))
		if interior != "" and not ResourceLoader.exists(interior):
			missing.append(interior)
	for badge_id in BADGE_PATHS:
		var bpath := str(BADGE_PATHS[badge_id])
		if not ResourceLoader.exists(bpath):
			missing.append(bpath)
	return missing


func _to_local(normalized: Vector2) -> Vector2:
	var w := maxf(size.x, custom_minimum_size.x)
	var h := maxf(size.y, custom_minimum_size.y)
	return Vector2(normalized.x * w, normalized.y * h)


func _build_building_node(def: Dictionary) -> Dictionary:
	var building := Control.new()
	building.name = "Building_" + str(def["id"])
	building.mouse_filter = Control.MOUSE_FILTER_IGNORE
	building.size = Vector2(ICON_SIZE.x, ICON_SIZE.y + 18.0)
	building.set_meta("asset_path", str(def["icon"]))
	building.set_meta("building_id", def["id"])
	add_child(building)

	var frame := PanelContainer.new()
	frame.name = "IconFrame"
	frame.size = ICON_SIZE
	frame.mouse_filter = Control.MOUSE_FILTER_PASS
	frame.add_theme_stylebox_override("panel", _icon_frame_style(def["accent"], false))
	building.add_child(frame)

	var icon_path := str(def["icon"])
	var icon: TextureRect = null
	if ResourceLoader.exists(icon_path):
		icon = TextureRect.new()
		icon.name = "IconTexture"
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.texture = load(icon_path) as Texture2D
		frame.add_child(icon)
	else:
		# Placeholder: glyph label with the asset path recorded for artists.
		var glyph := Label.new()
		glyph.name = "IconPlaceholderGlyph"
		glyph.text = str(def["glyph"])
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UiTheme.style_label(glyph, 26, def["accent"])
		glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		glyph.position = Vector2.ZERO
		glyph.size = ICON_SIZE
		building.add_child(glyph)

	var name_label := Label.new()
	name_label.name = "BuildingName"
	name_label.text = str(def["label"])
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	UiTheme.style_label(name_label, 11, UiTheme.TEXT)
	name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	name_label.add_theme_constant_override("outline_size", 3)
	name_label.position = Vector2(-20.0, ICON_SIZE.y + 1.0)
	name_label.size = Vector2(ICON_SIZE.x + 40.0, 16.0)
	building.add_child(name_label)

	var badge_id: StringName = def["badge"]
	var badge: Control
	var badge_path := str(BADGE_PATHS.get(badge_id, ""))
	if badge_id != &"" and ResourceLoader.exists(badge_path):
		var tex_rect := TextureRect.new()
		tex_rect.name = "StatusBadge"
		tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		badge = tex_rect
	else:
		# Placeholder badge: high-contrast dot with the asset path recorded.
		var dot := Label.new()
		dot.name = "StatusBadgePlaceholder"
		dot.text = "●"
		UiTheme.style_label(dot, 16, def["accent"] if badge_id == &"" else _badge_accent(badge_id))
		dot.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		dot.add_theme_constant_override("outline_size", 2)
		badge = dot
	badge.name = "StatusBadge"
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.custom_minimum_size = BADGE_SIZE
	badge.position = Vector2(ICON_SIZE.x - BADGE_SIZE.x * 0.5, -BADGE_SIZE.y * 0.4)
	badge.size = BADGE_SIZE
	badge.visible = false
	building.add_child(badge)

	# Input is handled on an invisible click target covering icon + name row.
	var hit := Control.new()
	hit.name = "HitArea"
	hit.size = Vector2(ICON_SIZE.x + 40.0, ICON_SIZE.y + 18.0)
	hit.position = Vector2(-20.0, 0.0)
	hit.mouse_filter = Control.MOUSE_FILTER_STOP
	hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	building.add_child(hit)
	hit.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			building_clicked.emit(def["id"])
	)
	hit.mouse_entered.connect(func() -> void:
		highlight_building(def["id"], true)
	)
	hit.mouse_exited.connect(func() -> void:
		highlight_building(def["id"], false)
	)
	# Keep the click target on top of the frame but under the walker.
	building.move_child(hit, building.get_child_count() - 1)
	hit.z_index = 2

	return {
		"id": def["id"], "node": building, "frame": frame, "icon": icon,
		"name_label": name_label, "badge": badge, "accent": def["accent"],
		"anchor": def["anchor"], "door": def["door"], "badge_kind": badge_id,
	}


func _badge_accent(badge_id: StringName) -> Color:
	match badge_id:
		&"quest":
			return UiTheme.GOLD
		&"upgrade":
			return UiTheme.PURPLE
		&"supply":
			return UiTheme.GREEN
		_:
			return UiTheme.TEXT


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_relayout()


func _relayout() -> void:
	if _map_bg == null:
		return
	for id in _building_nodes:
		var node := _building_nodes[id] as Dictionary
		var building := node["node"] as Control
		building.position = _to_local(node["anchor"] as Vector2) - Vector2(ICON_SIZE.x * 0.5, 0.0)
	# Walker keeps its own foot position; nothing to rescale. Until the player
	# starts walking, keep it parked on the gate station doorstep so the start
	# position follows the current map size (V4-27).
	if _walker != null and not _party_left_start and not _walker.is_walking:
		_walker.position = party_start_point()
