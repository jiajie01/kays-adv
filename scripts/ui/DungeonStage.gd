class_name DungeonStage
extends Control

## V4-37 (dungeon forest scroll): clipped, layered side-scrolling exploration stage.
## Presentation only — reads roster / route nodes / current node and renders
## layered forest plates, a continuous ground strip, standing party sprites and
## the forward encounter silhouette. Directional input (←/→ and A/D) moves the
## presentation scroll only: it never touches the session node, day, supplies or
## route graph. `DungeonMap` owns every business transition and calls
## `move_to_waypoint()` once it has committed one.

## --- art hooks (existing dungeon art only; every load fails soft) ---
const BG_DIR: String = "res://assets/dungeon/backgrounds/"
const ENEMY_DIR: String = "res://assets/battle/enemies/"
const FRAME_RECT: Rect2 = Rect2(0, 0, 64, 64)
## Kind -> plate used when a route node carries no explicit bg_key (seed 0 keeps
## the bare RouteTemplates nodes, whose scenery key is empty).
const KIND_BG_KEYS: Dictionary = {
	&"town": "bg_town_a", &"battle": "bg_forest_1", &"crossroad": "bg_crossroad",
	&"camp": "bg_forest_2", &"treasure": "bg_ruins_1", &"shrine": "bg_ruins_2",
	&"boss": "bg_cave", &"exit": "bg_forest_4",
}
const HOSTILE_KINDS: Array[StringName] = [&"battle", &"boss"]
const ENEMY_FILES: Dictionary = {
	&"battle": "goblin.png",
	&"boss": "boss_warden.png",
}

## --- scroll geometry ---
const MIN_VIEW_SIZE: Vector2 = Vector2(480.0, 240.0)
## World distance between two route node anchors; the camera converges on them.
const NODE_SPACING: float = 420.0
const WORLD_MARGIN: float = 160.0
## Presentation scroll travelled by one ←/→ (A/D) press, and how far the party
## may walk away from the node anchor before the stage clamps it.
const WALK_STEP: float = 40.0
const WALK_RANGE: float = 220.0
const PARTY_LANE_RATIO: float = 0.30
const PARTY_DRIFT: float = 0.35
const SCROLL_SETTLE_SPEED: float = 520.0
const WALK_HOLD: float = 0.18

## --- layer composition (two differently scrolling plates + continuing ground) ---
const PLATE_ASPECT: float = 4.0
const FAR_TILE_MIN_WIDTH: float = 480.0
const GROUND_TILE_MIN_WIDTH: float = 192.0
const MID_HEIGHT_RATIO: float = 0.88
const GROUND_HEIGHT_RATIO: float = 0.24
const FAR_PARALLAX: float = 0.25
const MID_PARALLAX: float = 0.55
const GROUND_PARALLAX: float = 1.0
const FAR_TINT: Color = Color(0.30, 0.36, 0.44, 0.92)
const MID_TINT: Color = Color(0.76, 0.82, 0.88, 1.0)
const GROUND_TINT: Color = Color(1.0, 1.0, 1.0, 1.0)
const SILHOUETTE_ON: Color = Color(0.16, 0.18, 0.23, 0.95)
const SILHOUETTE_FOG: Color = Color(0.20, 0.24, 0.30, 0.34)

## --- party standing sprites ---
const SPRITE_SCALE: float = 2.0
const SPRITE_PITCH: float = 84.0
const PARTY_BASELINE_RATIO: float = 0.80
const WALK_STATE: StringName = &"run"
const IDLE_STATE: StringName = &"idle"

var _roster: Array = []
var _nodes: Array[Dictionary] = []
var _encounter_text: String = ""
## Presentation-only state exposed by `stage_state()`.
var _waypoint_index: int = -1
var _party_facing: int = 1
var _scroll_x: float = 0.0
var _target_scroll_x: float = 0.0
var _animating: bool = false
var _walk_hold: float = 0.0
var _mid_bg_key: String = ""
var _far_bg_key: String = ""
var _encounter_hostile: bool = false
var _layout_signature: String = ""

var _far_layer: Control = null
var _mid_layer: Control = null
var _ground_layer: Control = null
var _party_layer: Control = null
var _encounter_layer: Control = null
var _fog_overlay: TextureRect = null
var _encounter_silhouette: TextureRect = null
var _encounter_hint: Label = null
var _party_sprites: Array[PixelUnitSprite] = []

static var _ground_strip_cache: Texture2D = null


func _ready() -> void:
	_build_skeleton()
	_apply_presentation()


func _process(delta: float) -> void:
	if _walk_hold > 0.0:
		_walk_hold = maxf(0.0, _walk_hold - delta)
		if _walk_hold <= 0.0:
			_play_party_state(IDLE_STATE, true)
	if _animating:
		advance_scroll(delta)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_VISIBILITY_CHANGED:
		if _far_layer == null:
			return
		_apply_presentation()


## ---------- public interface ----------


## Bind the stage to a freshly entered exploration state; snaps to `current_node`.
func setup(roster: Array, nodes: Array[Dictionary], current_node: int, encounter_text: String) -> void:
	_apply_state(roster, nodes, current_node, encounter_text)
	_party_facing = 1
	_apply_party_facing()
	_snap_to_waypoint()
	_play_party_state(IDLE_STATE, true)


## Re-anchor from session state after a route change, battle return or splice.
func refresh_stage(roster: Array, nodes: Array[Dictionary], current_node: int, encounter_text: String) -> void:
	_apply_state(roster, nodes, current_node, encounter_text)
	_apply_party_facing()
	_snap_to_waypoint()
	_play_party_state(IDLE_STATE, true)


## Update the forward cue while the stage animates; the encounter text belongs
## to the caller, so a business step can refresh it without re-anchoring.
func set_encounter_text(text: String) -> void:
	_encounter_text = text
	_refresh_encounter()


## Animate the scroll onto the node anchor after the business step committed.
func move_to_waypoint(index: int, immediate: bool = false) -> void:
	if _nodes.is_empty():
		return
	_waypoint_index = clampi(index, 0, _nodes.size() - 1)
	_refresh_scenery()
	_refresh_encounter()
	_target_scroll_x = clampf(_camera_rest(), _scroll_min(), _scroll_max())
	_walk_hold = WALK_HOLD
	_play_party_state(WALK_STATE, true)
	if immediate or not is_inside_tree():
		_scroll_x = _target_scroll_x
		_animating = false
	else:
		_animating = true
	_apply_presentation()


## Deterministic stepper for the waypoint animation (also driven by `_process`).
func advance_scroll(delta: float) -> void:
	if not _animating or delta <= 0.0:
		return
	var step := SCROLL_SETTLE_SPEED * delta
	var gap := _target_scroll_x - _scroll_x
	if absf(gap) <= step:
		_scroll_x = _target_scroll_x
		_animating = false
		_walk_hold = 0.0
		_play_party_state(IDLE_STATE, true)
	else:
		_scroll_x += signf(gap) * step
	_apply_presentation()


## Presentation-only directional step (-1 left, +1 right). Returns false for 0.
func step_direction(direction: int) -> bool:
	if direction == 0:
		return false
	_animating = false
	_party_facing = 1 if direction > 0 else -1
	_apply_party_facing()
	_scroll_x = clampf(_scroll_x + float(direction) * WALK_STEP, _scroll_min(), _scroll_max())
	_walk_hold = WALK_HOLD
	_play_party_state(WALK_STATE, true)
	_apply_presentation()
	return true


func stage_state() -> Dictionary:
	var view := _view_size()
	var offsets: Dictionary = {
		"far": _layer_offset(_far_layer, FAR_PARALLAX),
		"mid": _layer_offset(_mid_layer, MID_PARALLAX),
		"ground": _layer_offset(_ground_layer, GROUND_PARALLAX),
	}
	var feet: Array[Vector2] = []
	for sprite in _party_sprites:
		if is_instance_valid(sprite):
			feet.append(sprite.position + foot_local())
	return {
		"scroll_x": _scroll_x,
		"scroll_min": _scroll_min(),
		"scroll_max": _scroll_max(),
		"scroll_rest": _camera_rest(),
		"target_scroll_x": _target_scroll_x,
		"animating": _animating,
		"waypoint_index": _waypoint_index,
		"party_facing": _party_facing,
		"party_count": _party_sprites.size(),
		"node_count": _nodes.size(),
		"view_size": view,
		"layer_offsets": offsets,
		"party_foot_positions": feet,
		"party_baseline_y": _party_baseline(view),
		"encounter_text": _encounter_text,
		"encounter_hostile": _encounter_hostile,
		"next_node_index": _next_node_index(),
	}


## ---------- stage-local keyboard input (presentation only) ----------


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	var direction := direction_for_key(key_event)
	if not step_direction(direction):
		return
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


## Shared key -> direction table (←/→ arrows plus A/D).
static func direction_for_key(event: InputEventKey) -> int:
	for code in [event.keycode, event.physical_keycode]:
		match int(code):
			KEY_LEFT, KEY_A:
				return -1
			KEY_RIGHT, KEY_D:
				return 1
	return 0


## ---------- state binding ----------


func _apply_state(roster: Array, nodes: Array[Dictionary], current_node: int, encounter_text: String) -> void:
	_build_skeleton()
	_roster = roster.duplicate()
	_nodes = nodes.duplicate()
	_waypoint_index = -1 if _nodes.is_empty() else clampi(current_node, -1, _nodes.size() - 1)
	_encounter_text = encounter_text
	_far_bg_key = _far_key_for_nodes()
	_refresh_scenery()
	_rebuild_party()
	_refresh_encounter()
	_apply_presentation()


func _snap_to_waypoint() -> void:
	_scroll_x = clampf(_camera_rest(), _scroll_min(), _scroll_max())
	_target_scroll_x = _scroll_x
	_animating = false
	_walk_hold = 0.0
	_apply_presentation()


## ---------- skeleton ----------


func _build_skeleton() -> void:
	if _far_layer != null and is_instance_valid(_far_layer):
		return
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var base := ColorRect.new()
	base.name = "StageBase"
	base.color = Color(0.035, 0.055, 0.085, 1.0)
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	_far_layer = _make_layer(&"FarScrollLayer")
	_mid_layer = _make_layer(&"MidScrollLayer")
	_ground_layer = _make_layer(&"GroundScrollLayer")
	_fog_overlay = TextureRect.new()
	_fog_overlay.name = "StageDepthFog"
	_fog_overlay.texture = _fog_texture()
	_fog_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fog_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fog_overlay.stretch_mode = TextureRect.STRETCH_SCALE
	_fog_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_fog_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fog_overlay)
	_party_layer = _make_layer(&"StagePartyLayer")
	_encounter_layer = _make_layer(&"StageEncounterLayer")
	_build_encounter_children()


func _make_layer(layer_name: StringName) -> Control:
	var layer := Control.new()
	layer.name = String(layer_name)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	return layer


func _build_encounter_children() -> void:
	if _encounter_layer == null:
		return
	_encounter_silhouette = TextureRect.new()
	_encounter_silhouette.name = "EncounterSilhouette"
	_encounter_silhouette.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_encounter_silhouette.offset_left = -88.0
	_encounter_silhouette.offset_top = 18.0
	_encounter_silhouette.offset_right = -18.0
	_encounter_silhouette.offset_bottom = 94.0
	_encounter_silhouette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_encounter_silhouette.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_encounter_silhouette.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_encounter_silhouette.modulate = SILHOUETTE_ON
	_encounter_silhouette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_encounter_layer.add_child(_encounter_silhouette)
	_encounter_hint = Label.new()
	_encounter_hint.name = "EncounterHint"
	_encounter_hint.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_encounter_hint.offset_left = -260.0
	_encounter_hint.offset_top = 98.0
	_encounter_hint.offset_right = -18.0
	_encounter_hint.offset_bottom = 124.0
	_encounter_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_encounter_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_encounter_hint.clip_text = true
	_encounter_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_encounter_hint.add_theme_constant_override("outline_size", 3)
	_encounter_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_encounter_layer.add_child(_encounter_hint)
	_refresh_encounter()


## ---------- scenery layers ----------


func _refresh_scenery() -> void:
	_mid_bg_key = _bg_key_for_node(_node_at(maxi(_waypoint_index, 0)))
	if _mid_bg_key.is_empty():
		_mid_bg_key = _far_bg_key
	_apply_presentation()


func _far_key_for_nodes() -> String:
	var key := _bg_key_for_node(_node_at(0))
	if key.is_empty() or not ResourceLoader.exists(BG_DIR + key + ".png"):
		return "bg_forest_1"
	return key


func _bg_key_for_node(node: Dictionary) -> String:
	if node.is_empty():
		return ""
	var key := str(node.get("bg_key", node.get("bg", "")))
	if key.is_empty():
		key = str(KIND_BG_KEYS.get(StringName(str(node.get("type", node.get("kind", "")))), ""))
	return key


func _layout_layers() -> void:
	if _far_layer == null or not is_instance_valid(_far_layer):
		return
	var view := _view_size()
	var signature := "%.1f|%.1f|%s|%s" % [view.x, view.y, _far_bg_key, _mid_bg_key]
	if signature == _layout_signature:
		return
	_layout_signature = signature
	var mid_h := view.y * MID_HEIGHT_RATIO
	var plate_w := maxf(FAR_TILE_MIN_WIDTH, mid_h * PLATE_ASPECT)
	var ground_h := maxf(32.0, view.y * GROUND_HEIGHT_RATIO)
	var ground_w := maxf(GROUND_TILE_MIN_WIDTH, view.x / 6.0)
	_fill_layer(_far_layer, _plate_texture(_far_bg_key), plate_w, view.y, 0.0, FAR_TINT)
	_fill_layer(_mid_layer, _plate_texture(_mid_bg_key), plate_w, mid_h, view.y - mid_h, MID_TINT)
	_fill_layer(_ground_layer, ground_strip_texture(), ground_w, ground_h,
		view.y - ground_h + 2.0, GROUND_TINT)


func _fill_layer(layer: Control, texture: Texture2D, tile_w: float, tile_h: float,
		y: float, tint: Color) -> void:
	if layer == null:
		return
	var view := _view_size()
	var count := int(ceil(view.x / maxf(1.0, tile_w))) + 2
	layer.set_meta("tile_width", tile_w)
	layer.set_meta("tile_height", tile_h)
	layer.set_meta("rest_y", y)
	layer.size = Vector2(count * tile_w, tile_h)
	layer.position = Vector2(0.0, y)
	_drop_children(layer)
	for i in range(count):
		var tile := TextureRect.new()
		tile.name = "Tile_%d" % i
		tile.texture = texture
		tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tile.stretch_mode = TextureRect.STRETCH_SCALE
		tile.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		tile.modulate = tint
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.position = Vector2(i * tile_w, 0.0)
		tile.size = Vector2(tile_w, tile_h)
		layer.add_child(tile)


func _apply_presentation() -> void:
	_layout_layers()
	_apply_scroll_offsets()
	_apply_party_layout()
	_apply_encounter_layout()


func _apply_scroll_offsets() -> void:
	_apply_layer_offset(_far_layer, FAR_PARALLAX)
	_apply_layer_offset(_mid_layer, MID_PARALLAX)
	_apply_layer_offset(_ground_layer, GROUND_PARALLAX)


func _apply_layer_offset(layer: Control, rate: float) -> void:
	if layer == null or not is_instance_valid(layer):
		return
	var tile_w := float(layer.get_meta("tile_width", 0.0))
	if tile_w <= 0.0:
		return
	var rest_y := float(layer.get_meta("rest_y", 0.0))
	layer.position = Vector2(-_layer_offset(layer, rate), rest_y)


func _layer_offset(layer: Control, rate: float) -> float:
	if layer == null or not is_instance_valid(layer):
		return 0.0
	var tile_w := float(layer.get_meta("tile_width", 0.0))
	if tile_w <= 0.0:
		return 0.0
	return fposmod(_scroll_x * rate, tile_w)


func _plate_texture(key: String) -> Texture2D:
	var path := BG_DIR + key + ".png"
	if key.is_empty() or not ResourceLoader.exists(path):
		return _mist_texture()
	var tex := load(path) as Texture2D
	if tex == null:
		return _mist_texture()
	return tex


static func _mist_texture() -> Texture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.075, 0.10, 0.14, 1.0),
		Color(0.10, 0.135, 0.175, 1.0),
		Color(0.055, 0.075, 0.10, 1.0),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 64
	tex.height = 32
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	return tex


static func _fog_texture() -> Texture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.30, 0.70, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.03, 0.05, 0.08, 0.55),
		Color(0.03, 0.05, 0.08, 0.05),
		Color(0.03, 0.05, 0.08, 0.10),
		Color(0.03, 0.05, 0.08, 0.40),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 4
	tex.height = 96
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	return tex


## Continuous mud/moss ground strip: deterministic speckle, tiles seamlessly
## across the stage without any new art asset.
static func ground_strip_texture() -> Texture2D:
	if _ground_strip_cache != null:
		return _ground_strip_cache
	var w := 96
	var h := 24
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5F0E57
	for x in range(w):
		var moss := rng.randf_range(-0.01, 0.09)
		for y in range(h):
			var t := float(y) / float(maxi(1, h - 1))
			var c := Color(0.052, 0.070, 0.066, 1.0).lerp(Color(0.135, 0.122, 0.092, 1.0), t)
			var speck := rng.randf_range(-0.028, 0.028)
			c.r = clampf(c.r + speck, 0.0, 1.0)
			c.g = clampf(c.g + speck + moss * 0.7, 0.0, 1.0)
			c.b = clampf(c.b + speck, 0.0, 1.0)
			img.set_pixel(x, y, c)
	for i in range(24):
		var lx := rng.randi_range(0, w - 1)
		var ly := rng.randi_range(0, 5)
		img.set_pixel(lx, ly, Color(0.21, 0.20, 0.12, 1.0) if i % 2 == 0 else Color(0.24, 0.16, 0.09, 1.0))
	_ground_strip_cache = ImageTexture.create_from_image(img)
	return _ground_strip_cache


## ---------- party sprites ----------


func _rebuild_party() -> void:
	if _party_layer == null or not is_instance_valid(_party_layer):
		return
	_drop_children(_party_layer)
	_party_sprites.clear()
	for hero in _roster:
		if not (hero is Dictionary):
			continue
		var entry := hero as Dictionary
		var uid := StringName(str(entry.get("id", "")))
		if uid == &"":
			continue
		var sprite := PixelUnitSprite.new()
		sprite.name = "PartySprite_%s" % String(uid)
		sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sprite.pixel_scale = SPRITE_SCALE
		sprite.custom_minimum_size = sprite_size()
		sprite.size = sprite_size()
		_party_layer.add_child(sprite)
		sprite.set_foot_anchor(foot_local())
		sprite.set_unit(uid, bool(entry.get("is_player", true)),
			StringName(str(entry.get("job_id", ""))), &"", bool(entry.get("apology", false)))
		sprite.play_state(IDLE_STATE, true)
		_party_sprites.append(sprite)
	_apply_party_facing()


func _apply_party_layout() -> void:
	if _party_layer == null or not is_instance_valid(_party_layer):
		return
	var view := _view_size()
	_party_layer.size = view
	_party_layer.position = Vector2.ZERO
	var sprite_extent := sprite_size()
	var foot := foot_local()
	var half_w := sprite_extent.x * 0.5
	var baseline := _party_baseline(view)
	var lane := _party_lane()
	var drift := (_scroll_x - _camera_rest()) * PARTY_DRIFT
	var row_span := maxf(0.0, float(_party_sprites.size() - 1)) * SPRITE_PITCH
	var first_x := clampf(lane + drift, half_w, maxf(half_w, view.x - half_w - row_span))
	for i in range(_party_sprites.size()):
		var sprite := _party_sprites[i]
		if not is_instance_valid(sprite):
			continue
		if sprite.size != sprite_extent:
			sprite.size = sprite_extent
			sprite.set_foot_anchor(foot)
		var foot_point := Vector2(first_x + float(i) * SPRITE_PITCH, baseline)
		var origin := foot_point - foot
		origin.x = clampf(origin.x, 0.0, maxf(0.0, view.x - sprite_extent.x))
		origin.y = clampf(origin.y, 0.0, maxf(0.0, view.y - sprite_extent.y))
		sprite.position = origin


func _party_baseline(view: Vector2) -> float:
	var foot := foot_local()
	var bottom := maxf(foot.y, view.y - 4.0)
	return clampf(view.y * PARTY_BASELINE_RATIO, foot.y, bottom)


func _play_party_state(state: StringName, force_restart: bool) -> void:
	for sprite in _party_sprites:
		if is_instance_valid(sprite):
			sprite.play_state(state, force_restart)


func _apply_party_facing() -> void:
	for sprite in _party_sprites:
		if is_instance_valid(sprite):
			sprite.set_flip(_party_facing < 0)


## ---------- encounter silhouette ----------


func _apply_encounter_layout() -> void:
	if _encounter_layer == null or not is_instance_valid(_encounter_layer):
		return
	_encounter_layer.size = _view_size()
	_encounter_layer.position = Vector2.ZERO


func _refresh_encounter() -> void:
	if _encounter_hint == null or _encounter_silhouette == null:
		return
	var next_node := _node_at(_next_node_index())
	var kind := StringName(str(next_node.get("type", next_node.get("kind", ""))))
	_encounter_hostile = HOSTILE_KINDS.has(kind)
	var texture: Texture2D = null
	if _encounter_hostile:
		texture = _enemy_silhouette(str(ENEMY_FILES.get(kind, "goblin.png")))
	_encounter_silhouette.texture = texture
	_encounter_silhouette.modulate = SILHOUETTE_ON if texture != null else SILHOUETTE_FOG
	var hint := _encounter_text.strip_edges()
	if hint.is_empty() and not next_node.is_empty():
		hint = str(next_node.get("label", ""))
	_encounter_hint.text = hint
	_encounter_hint.add_theme_color_override("font_color",
		Color(0.96, 0.79, 0.42, 1.0) if _encounter_hostile else Color(0.62, 0.69, 0.80, 0.75))


func _enemy_silhouette(file: String) -> Texture2D:
	var path := ENEMY_DIR + file
	if not ResourceLoader.exists(path):
		return null
	var sheet := load(path) as Texture2D
	if sheet == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = FRAME_RECT
	return atlas


## ---------- node/scroll helpers ----------


func _node_at(index: int) -> Dictionary:
	if index < 0 or index >= _nodes.size():
		return {}
	var node = _nodes[index]
	if node is Dictionary:
		return node
	return {}


func _next_node_index() -> int:
	var index := 0 if _waypoint_index < 0 else _waypoint_index + 1
	if index >= _nodes.size():
		return -1
	return index


func _anchor_x(index: int) -> float:
	var clamped := clampi(index, 0, maxi(0, _nodes.size() - 1))
	return WORLD_MARGIN + float(clamped) * NODE_SPACING


func _party_lane() -> float:
	var view := _view_size()
	var half_w := sprite_size().x * 0.5
	return clampf(view.x * PARTY_LANE_RATIO, half_w + 6.0, maxf(half_w + 6.0, view.x - half_w - 6.0))


func _world_scroll_max() -> float:
	var view := _view_size()
	var world_width := _anchor_x(maxi(0, _nodes.size() - 1)) + WORLD_MARGIN
	return maxf(WALK_RANGE, world_width - view.x)


func _camera_rest() -> float:
	return clampf(_anchor_x(maxi(_waypoint_index, 0)) - _party_lane(), 0.0, _world_scroll_max())


func _scroll_min() -> float:
	return clampf(_camera_rest() - WALK_RANGE, 0.0, _world_scroll_max())


func _scroll_max() -> float:
	return clampf(_camera_rest() + WALK_RANGE, 0.0, _world_scroll_max())


func _view_size() -> Vector2:
	return Vector2(maxf(size.x, MIN_VIEW_SIZE.x), maxf(size.y, MIN_VIEW_SIZE.y))


static func sprite_size() -> Vector2:
	return Vector2(PixelUnitSprite.FRAME_W * SPRITE_SCALE, PixelUnitSprite.FRAME_H * SPRITE_SCALE)


static func foot_local() -> Vector2:
	return Vector2(PixelUnitSprite.FRAME_W * 0.5 * SPRITE_SCALE, PixelUnitSprite.FEET_Y * SPRITE_SCALE)


func _drop_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
