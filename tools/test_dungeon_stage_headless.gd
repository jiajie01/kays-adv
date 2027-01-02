extends SceneTree

## V4-37 (Task A): independent gate test for the seamless scroll-rig dungeon stage.
## Covers the skeleton/material contract, the biome strip periodicity, party foot
## anchoring, the real keyboard/action input path (which must never touch session
## business state), parallax rates and held scrolling, the encounter
## highlight/latch/signal ladder (including retreating off an already latched cue),
## a strict per-frame recycling audit across thousands of scrolled frames (slot
## swaps only happen off screen, plates stay stable, no viewport holes), the strip
## period replay, degenerate routes/sizes and endpoint clamping.
##
## Every node lookup is null-checked before use so a broken build reports a
## failure instead of a SCRIPT ERROR that silently kills the coroutine.

var _passed: int = 0
var _failures: Array[String] = []

const STAGE_SIZE: Vector2 = Vector2(1280.0, 320.0)
const SMALL_SIZE: Vector2 = Vector2(360.0, 180.0)
const TINY_SIZE: Vector2 = Vector2(240.0, 120.0)
const SLOT_SENTINEL: int = -2147483648
const BG_DIR: String = "res://assets/dungeon/backgrounds/"
const ENEMY_NAMES: Array[String] = ["EncounterSilhouette", "EncounterMinionLeft", "EncounterMinionRight"]


func _initialize() -> void:
	call_deferred("_run_all_tests")


func _run_all_tests() -> void:
	_test_skeleton_contract()
	_test_strip_keys()
	_test_party_contract()
	# Awaited: the probes below dispatch real engine input, and an un-awaited
	# coroutine would otherwise leave its focused LineEdit alive mid-probe.
	await _test_input_path()
	_test_parallax_and_hold()
	_test_encounter_ladder()
	await _test_seamless_recycling()
	await _test_degenerate_routes()
	_test_endpoint_clamp()
	_test_edge_walk_and_transition()
	_test_non_hostile_walk_arrival()
	_test_scroll_rest_spacing()
	_test_resize_during_glide_keeps_motion()
	_test_encounter_silhouette_roster()
	_test_v453_horizon_seam_and_ground_contact()
	_test_v454_five_layer_depth_and_kerb()

	print("=== Dungeon Stage Headless Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


## ---------- assertion helpers ----------


func _assert_eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _assert_true(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _assert_false(cond: bool, label: String) -> void:
	_assert_true(not cond, label)


func _assert_type(source: Dictionary, key: String, type_id: int, label: String) -> void:
	_assert_true(source.has(key), "%s exposes %s" % [label, key])
	if not source.has(key):
		return
	_assert_eq(typeof(source[key]), type_id, "%s[%s] keeps its typed contract" % [label, key])


## ---------- fixture helpers ----------


func _make_stage(stage_size: Vector2) -> DungeonStage:
	var stage := DungeonStage.new()
	stage.set_anchors_preset(Control.PRESET_TOP_LEFT)
	stage.size = stage_size
	root.add_child(stage)
	return stage


func _make_key(keycode: int, physical_keycode: int, pressed: bool = true) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = physical_keycode
	event.pressed = pressed
	return event


func _make_action(action: StringName, pressed: bool = true) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	return event


func _rig_tiles(rig: Control) -> Array[TextureRect]:
	var tiles: Array[TextureRect] = []
	if rig == null or not is_instance_valid(rig):
		return tiles
	for child in rig.get_children():
		var tile := child as TextureRect
		if tile != null:
			tiles.append(tile)
	return tiles


func _party_sprite_count(stage: DungeonStage) -> int:
	var rig := stage.find_child("PartyStageRig", true, false) as Control
	if rig == null or not is_instance_valid(rig):
		return -1
	var count := 0
	for child in rig.get_children():
		if child is PixelUnitSprite:
			count += 1
	return count


func _first_party_sprite(stage: DungeonStage) -> PixelUnitSprite:
	var rig := stage.find_child("PartyStageRig", true, false) as Control
	if rig == null or not is_instance_valid(rig):
		return null
	for child in rig.get_children():
		var sprite := child as PixelUnitSprite
		if sprite != null:
			return sprite
	return null


func _valid_roster_count(roster: Array) -> int:
	var count := 0
	for entry in roster:
		if not (entry is Dictionary):
			continue
		if str((entry as Dictionary).get("id", "")) != "":
			count += 1
	return count


func _state_scroll_valid(state: Dictionary) -> bool:
	var scroll := float(state.get("scroll_x", 0.0))
	var lo := float(state.get("scroll_min", 0.0))
	var hi := float(state.get("scroll_max", 0.0))
	return is_finite(scroll) and is_finite(lo) and is_finite(hi) and lo <= scroll + 0.001 and scroll <= hi + 0.001


func _rect_inside(rect: Rect2, bounds: Rect2) -> bool:
	return bounds.encloses(rect) or (rect.position.x >= -0.01 and rect.position.y >= -0.01
		and rect.position.x + rect.size.x <= bounds.size.x + 0.01
		and rect.position.y + rect.size.y <= bounds.size.y + 0.01)


func _on_screen(rect: Rect2, view_width: float) -> bool:
	return rect.position.x < view_width and rect.position.x + rect.size.x > 0.0


## Layout-friendly containment with a sub-pixel slack for container-driven rects.
func _rect_encloses(outer: Rect2, inner: Rect2) -> bool:
	return inner.position.x >= outer.position.x - 0.01 and inner.end.x <= outer.end.x + 0.01 \
		and inner.position.y >= outer.position.y - 0.01 and inner.end.y <= outer.end.y + 0.01


## Autoload singletons are not compile-time identifiers in `--script` runs; resolve
## the active cycle day the same way the other dungeon tests reach GameState.
func _current_cycle_day() -> int:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		return -1
	var st := gs.call("get_cycle_state") as CycleStateData
	if st == null:
		return -1
	return int(st.current_day)


## ---------- 1. skeleton + material contract ----------


func _test_skeleton_contract() -> void:
	var session := GameSession.new()
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 2, "哥布林巡逻")

	_assert_true(stage.clip_contents, "stage clips every child inside its own rect")
	_assert_eq(stage.mouse_filter, Control.MOUSE_FILTER_IGNORE, "stage never intercepts pointer input")
	_assert_eq(stage.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR, "stage samples art with LINEAR filtering")

	var backdrop := stage.find_child("StageBaseBackdrop", true, false) as TextureRect
	_assert_true(backdrop != null, "stage owns a StageBaseBackdrop TextureRect")
	if backdrop != null:
		_assert_true(backdrop.texture != null, "StageBaseBackdrop carries a fallback texture")
		_assert_eq(backdrop.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR, "StageBaseBackdrop samples LINEAR")
		_assert_eq(backdrop.expand_mode, TextureRect.EXPAND_IGNORE_SIZE, "StageBaseBackdrop ignores texture size")
		_assert_eq(backdrop.stretch_mode, TextureRect.STRETCH_KEEP_ASPECT_COVERED,
			"StageBaseBackdrop covers the stage without stretching")
		_assert_eq(backdrop.mouse_filter, Control.MOUSE_FILTER_IGNORE, "StageBaseBackdrop ignores pointer input")
		_assert_true(backdrop.position.is_equal_approx(Vector2.ZERO), "StageBaseBackdrop starts at the stage origin")
		_assert_true(backdrop.size.is_equal_approx(stage.size), "StageBaseBackdrop fills the stage rect")
		_assert_true(backdrop.modulate.b > backdrop.modulate.r, "StageBaseBackdrop is tinted a cool slate")

	for rig_name in ["FarScrollRig", "MidScrollRig", "GroundScrollRig", "FrontScrollRig"]:
		var rig := stage.find_child(rig_name, true, false) as Control
		_assert_true(rig != null, "stage owns %s" % rig_name)
		if rig == null:
			continue
		_assert_eq(rig.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR, "%s samples LINEAR" % rig_name)
		_assert_true(rig.clip_contents, "%s clips its own tiles" % rig_name)
		_assert_eq(rig.mouse_filter, Control.MOUSE_FILTER_IGNORE, "%s ignores pointer input" % rig_name)
		_assert_true(rig.position.is_equal_approx(Vector2.ZERO), "%s keeps a fixed zero position" % rig_name)
		_assert_true(rig.size.x >= stage.size.x - 0.01, "%s spans the stage width" % rig_name)
		var tiles := _rig_tiles(rig)
		_assert_true(tiles.size() >= 5, "%s keeps a fixed tile pool of at least 5" % rig_name)
		for tile in tiles:
			_assert_eq(tile.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR,
				"%s tile %s samples LINEAR" % [rig_name, str(tile.name)])
			_assert_eq(tile.expand_mode, TextureRect.EXPAND_IGNORE_SIZE,
				"%s tile %s ignores texture size" % [rig_name, str(tile.name)])
			_assert_eq(tile.stretch_mode, TextureRect.STRETCH_SCALE,
				"%s tile %s stretches to its slot" % [rig_name, str(tile.name)])
			_assert_eq(tile.mouse_filter, Control.MOUSE_FILTER_IGNORE,
				"%s tile %s ignores pointer input" % [rig_name, str(tile.name)])

	var ground := stage.find_child("GroundScrollRig", true, false) as Control
	var party := stage.find_child("PartyStageRig", true, false) as Control
	_assert_true(party != null, "stage owns a PartyStageRig")
	_assert_true(party != null and ground != null and party.get_parent() == ground,
		"PartyStageRig hangs directly under GroundScrollRig")
	_assert_true(party != null and party.position.is_equal_approx(Vector2.ZERO),
		"PartyStageRig keeps a fixed zero position inside the scrolling ground")

	var dust := stage.find_child("FootDustLayer", true, false) as Control
	_assert_true(dust != null, "PartyStageRig owns a FootDustLayer")
	if dust != null:
		_assert_eq(dust.mouse_filter, Control.MOUSE_FILTER_IGNORE, "FootDustLayer ignores pointer input")
		_assert_eq(dust.get_child_count(), 16, "FootDustLayer holds the fixed 16 particle pool")
		for child in dust.get_children():
			_assert_true(str(child.name).begins_with("Dust_"), "dust particle %s is named Dust_*" % str(child.name))

	_assert_true(stage.find_child("DarknessVignette", true, false) == null, "stage has no vignette overlay")
	_assert_true(stage.find_child("TorchHalo", true, false) == null, "stage has no torch halo")
	_assert_true(stage.find_child("TorchGauge", true, false) == null, "stage has no torch gauge")

	var mist := stage.find_child("StageMistOverlay", true, false) as TextureRect
	_assert_true(mist != null, "stage owns the thin StageMistOverlay")
	if mist != null:
		_assert_eq(mist.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR, "StageMistOverlay samples LINEAR")
		_assert_true(mist.modulate.a <= 0.18, "StageMistOverlay stays a thin band (alpha <= 0.18)")
		var mist_tex := mist.texture as GradientTexture2D
		_assert_true(mist_tex != null, "StageMistOverlay is a GradientTexture2D")
		if mist_tex != null:
			_assert_true(mist_tex.gradient.offsets.size() >= 2, "mist gradient sets explicit offsets")
			_assert_true(mist_tex.gradient.colors.size() >= 2, "mist gradient sets explicit colors")

	var group := stage.find_child("EncounterGroup", true, false) as Control
	_assert_true(group != null, "stage owns an EncounterGroup")
	_assert_true(group != null and group.visible, "a reachable forward node keeps the silhouette group visible")
	for enemy_name in ENEMY_NAMES:
		var rect := stage.find_child(enemy_name, true, false) as TextureRect
		_assert_true(rect != null, "stage owns %s" % enemy_name)
		if rect == null:
			continue
		_assert_true(rect.texture != null, "%s keeps a non-empty texture" % enemy_name)
		_assert_true(rect.texture is AtlasTexture, "%s crops the enemy sheet" % enemy_name)
		if rect.texture is AtlasTexture:
			_assert_eq((rect.texture as AtlasTexture).region, Rect2(0, 0, 64, 64),
				"%s uses the enemy idle frame" % enemy_name)
		_assert_eq(rect.expand_mode, TextureRect.EXPAND_IGNORE_SIZE, "%s ignores texture size" % enemy_name)
		_assert_eq(rect.stretch_mode, TextureRect.STRETCH_KEEP_ASPECT_CENTERED,
			"%s keeps the enemy aspect" % enemy_name)
		_assert_eq(rect.mouse_filter, Control.MOUSE_FILTER_IGNORE, "%s ignores pointer input" % enemy_name)
		var bounds := Rect2(Vector2.ZERO, stage.size)
		_assert_true(_rect_inside(Rect2(rect.position, rect.size), bounds),
			"%s stays inside the stage rect" % enemy_name)

	var badge := stage.find_child("EncounterBadge", true, false) as PanelContainer
	_assert_true(badge != null, "stage owns an EncounterBadge PanelContainer")
	if badge != null:
		_assert_true(badge.get_theme_stylebox("panel") is StyleBoxFlat, "EncounterBadge uses a StyleBoxFlat")
		var flat := badge.get_theme_stylebox("panel") as StyleBoxFlat
		if flat != null:
			_assert_eq(flat.bg_color, Color("#13222A"), "EncounterBadge background is the dark slate")
			_assert_eq(flat.border_color, Color("#D9A441"), "EncounterBadge border is the gold accent")
			_assert_eq(flat.border_width_top, 1, "EncounterBadge keeps a 1px border")
			_assert_eq(flat.border_width_left, 1, "EncounterBadge keeps a 1px side border")
			_assert_eq(flat.corner_radius_top_left, 6.0, "EncounterBadge keeps a 6px radius")
			_assert_eq(flat.content_margin_left, 6.0, "EncounterBadge keeps a 6px content margin")
			_assert_eq(flat.content_margin_right, 6.0, "EncounterBadge keeps a 6px right content margin")
			_assert_eq(flat.content_margin_top, 6.0, "EncounterBadge keeps a 6px top content margin")
			_assert_eq(flat.content_margin_bottom, 6.0, "EncounterBadge keeps a 6px bottom content margin")
	var hint := stage.find_child("EncounterHint", true, false) as Label
	_assert_true(hint != null, "EncounterBadge owns the EncounterHint label")
	if hint != null:
		_assert_eq(hint.get_theme_font_size("font_size"), 12, "EncounterHint uses font_size 12")
		_assert_eq(hint.get_theme_color("font_color"), Color("#D9A441"), "EncounterHint uses the gold accent")
		_assert_eq(hint.autowrap_mode, TextServer.AUTOWRAP_OFF, "EncounterHint never wraps")
		_assert_eq(hint.text_overrun_behavior, TextServer.OVERRUN_TRIM_ELLIPSIS, "EncounterHint trims with an ellipsis")
		_assert_true(hint.clip_text, "EncounterHint clips instead of overflowing the badge")
		_assert_eq(hint.max_lines_visible, 1, "EncounterHint stays on one line")
		_assert_eq(hint.text, "哥布林巡逻", "EncounterHint passes the encounter text through verbatim")
		var bounds := Rect2(Vector2.ZERO, stage.size)
		var badge_rect := Rect2(badge.position, badge.size)
		_assert_true(_rect_inside(badge_rect, bounds), "EncounterBadge stays inside the stage rect")
		_assert_true(badge.position.x + badge.size.x <= stage.size.x + 0.01,
			"EncounterBadge right edge stays inside the stage")
		var badge_global := badge.get_global_rect()
		var hint_global := hint.get_global_rect()
		_assert_true(_rect_encloses(badge_global, hint_global),
			"the badge frame encloses its label inside the 6px content margins")
		_assert_true(_rect_encloses(stage.get_global_rect(), badge_global),
			"EncounterBadge stays inside the stage frame")
		_assert_true(_rect_encloses(stage.get_global_rect(), hint_global),
			"EncounterHint stays inside the stage frame")

	var ground_strip := DungeonStage.ground_strip_texture()
	_assert_true(ground_strip != null, "ground strip texture is generated")
	_assert_true(ground_strip is ImageTexture, "ground strip is baked once into an ImageTexture")
	_assert_true((stage.stage_state()["strip_keys"] as Array).size() >= 10,
		"stage reports a multi-plate scenery strip")

	stage.queue_free()


## ---------- 2. biome strip periodicity ----------


func _test_strip_keys() -> void:
	var session := GameSession.new()
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 1, "营火·休整")
	var key_state := stage.stage_state()
	var keys_any: Variant = key_state["strip_keys"]
	_assert_true(keys_any is Array, "strip_keys is an Array")
	var keys := keys_any as Array
	_assert_true(keys.size() >= 10, "strip_keys holds at least 10 plates")
	var families := {"forest": false, "ruins": false, "cave": false, "swamp": false}
	for key_variant in keys:
		var key := str(key_variant)
		if key.begins_with("bg_forest_"):
			families["forest"] = true
		if key.begins_with("bg_ruins_"):
			families["ruins"] = true
		if key.begins_with("bg_cave"):
			families["cave"] = true
		if key == "bg_swamp_1":
			families["swamp"] = true
		_assert_true(ResourceLoader.exists(BG_DIR + key + ".png"), "strip key %s exists on disk" % key)
		_assert_false(key.begins_with("bg_town") or key.contains("lighting"),
			"strip key %s stays out of town interiors and lighting art" % key)
	for family in ["forest", "ruins", "cave", "swamp"]:
		_assert_true(bool(families[family]), "strip_keys carries a %s plate" % family)

	var period := keys.size()
	for slot in [0, 3, -7, 11, -23, 97]:
		var plate := str(stage.call("_plate_key_for_slot", int(slot)))
		_assert_eq(plate, str(stage.call("_plate_key_for_slot", int(slot) + period)),
			"slot %d repeats after one strip period" % int(slot))
		_assert_eq(plate, str(stage.call("_plate_key_for_slot", int(slot) - 2 * period)),
			"slot %d repeats after two negative periods" % int(slot))
		_assert_true(keys.has(plate), "slot %d resolves to a key from the strip" % int(slot))

	var mid := stage.find_child("MidScrollRig", true, false) as Control
	_assert_true(mid != null, "mid rig is reachable for the plate audit")
	if mid != null:
		for tile in _rig_tiles(mid):
			var slot := int(tile.get_meta("world_slot", SLOT_SENTINEL))
			var tile_key := str(tile.get_meta("plate_key", ""))
			_assert_eq(tile_key, str(stage.call("_plate_key_for_slot", slot)),
				"mid tile %s paints the plate its slot demands" % str(tile.name))
			_assert_true(str((tile.texture as Texture2D).resource_path).contains(tile_key),
				"mid tile %s really loaded the %s plate" % [str(tile.name), tile_key])
	_assert_true(str(key_state["mid_bg_key"]).begins_with("bg_"), "stage reports the mid plate under the screen centre")
	var center_x := stage.size.x * 0.5
	var center_tile: TextureRect = null
	for tile in _rig_tiles(mid):
		if tile.position.x <= center_x and tile.position.x + tile.size.x >= center_x:
			center_tile = tile
			break
	_assert_true(center_tile != null, "a mid tile covers the screen centre")
	if center_tile != null:
		_assert_eq(str(key_state["mid_bg_key"]),
			str(stage.call("_plate_key_for_slot", int(center_tile.get_meta("world_slot", 0)))),
			"mid_bg_key names the plate drawn under the centre")

	var far := stage.find_child("FarScrollRig", true, false) as Control
	if far != null:
		for tile in _rig_tiles(far):
			_assert_true(str((tile.texture as Texture2D).resource_path).contains(DungeonStage.FAR_PLATE_KEY),
				"far tile %s uses the distant forest plate" % str(tile.name))

	var ground := stage.find_child("GroundScrollRig", true, false) as Control
	if ground != null:
		for tile in _rig_tiles(ground):
			_assert_eq(tile.texture, DungeonStage.ground_strip_texture(),
				"ground tile %s reuses the single seamless strip" % str(tile.name))

	# ---- V4-39: dedicated parallax plates ----
	_assert_true(DungeonStage.FRONT_PARALLAX > DungeonStage.GROUND_PARALLAX,
		"the front occlusion layer scrolls faster than the camera")
	_assert_true(ResourceLoader.exists(
		"res://assets/dungeon/backgrounds/%s.png" % DungeonStage.FAR_PLATE_KEY),
		"V4-39 far parallax plate %s.png is on disk" % DungeonStage.FAR_PLATE_KEY)
	var front_path := "res://assets/dungeon/backgrounds/%s.png" % DungeonStage.FRONT_PLATE_KEY
	_assert_true(ResourceLoader.exists(front_path),
		"V4-39 front occlusion plate %s.png is on disk" % DungeonStage.FRONT_PLATE_KEY)
	var front := stage.find_child("FrontScrollRig", true, false) as Control
	if front != null:
		_assert_true(is_equal_approx(float(front.get_meta("parallax_rate", 0.0)), DungeonStage.FRONT_PARALLAX),
			"FrontScrollRig carries the V4-39 front parallax rate")
		for tile in _rig_tiles(front):
			_assert_true(str((tile.texture as Texture2D).resource_path).contains(DungeonStage.FRONT_PLATE_KEY),
				"front tile %s really loaded the %s plate" % [str(tile.name), DungeonStage.FRONT_PLATE_KEY])
		var front_img: Image = null
		if ResourceLoader.exists(front_path):
			var front_tex := load(front_path) as Texture2D
			if front_tex != null:
				front_img = front_tex.get_image()
		_assert_true(front_img != null and front_img.detect_alpha() != Image.ALPHA_NONE,
			"V4-39 front plate is alpha-keyed (not an opaque black plate)")
		if front_img != null:
			var mid_pixel := front_img.get_pixel(int(front_img.get_width() * 0.5), int(front_img.get_height() * 0.72))
			_assert_true(mid_pixel.a < 0.2,
				"V4-39 front plate keeps the lower centre clear for the party rig")
	# Draw order: backdrop < far < mid < ground/party < front < encounter UI.
	var child_names: Array[String] = []
	for child in stage.get_children():
		child_names.append(str(child.name))
	_assert_true(child_names.find("FrontScrollRig") > child_names.find("GroundScrollRig"),
		"V4-39 FrontScrollRig paints over the party rig")
	_assert_true(child_names.find("StageEncounterLayer") > child_names.find("FrontScrollRig"),
		"V4-39 encounter UI paints over the front occlusion layer")
	if ResourceLoader.exists("res://assets/dungeon/backgrounds/%s.png" % DungeonStage.GROUND_PLATE_KEY):
		var strip_img := DungeonStage.ground_strip_texture().get_image()
		_assert_true(strip_img != null and strip_img.get_height() == 160 and strip_img.get_width() == 2048,
			"V4-39 ground strip bakes the hand-painted 2048x160 plate")

	# ---- V4-42: aspect-true plates (hand-drawn art is never stretched) ----
	_assert_true(is_equal_approx(stage._rig_plate_aspect(&"far"), 3.0),
		"V4-42 far rig reports the 3:1 parallax plate aspect")
	_assert_true(is_equal_approx(stage._rig_plate_aspect(&"front"), 3.0),
		"V4-42 front rig reports the 3:1 plate aspect")
	_assert_true(is_equal_approx(stage._rig_plate_aspect(&"mid"), 4.0),
		"V4-42 mid rig reports the 4:1 bg pool plate aspect")
	_assert_true(is_equal_approx(stage._rig_plate_aspect(&"ground"), 12.8),
		"V4-42 ground rig reports the 2048x160 strip aspect")
	for rig_pair_v42 in [[&"far", "FarScrollRig"], [&"mid", "MidScrollRig"],
			[&"ground", "GroundScrollRig"], [&"front", "FrontScrollRig"]]:
		var rig_v42 := stage.find_child(str(rig_pair_v42[1]), true, false) as Control
		if rig_v42 == null:
			continue
		var aspect_v42: float = stage._rig_plate_aspect(rig_pair_v42[0])
		for tile in _rig_tiles(rig_v42):
			_assert_true(absf(tile.size.x - tile.size.y * aspect_v42) <= 1.5,
				"V4-42 %s tile %s keeps the plate aspect (no vertical stretch)"
					% [str(rig_pair_v42[1]), str(tile.name)])

	# The seamless strip must join itself: the wrap-around column step may not be
	# larger than the biggest interior column step.
	var img := DungeonStage.ground_strip_texture().get_image()
	_assert_true(img != null and img.get_width() > 8, "ground strip exposes a readable image")
	if img != null and img.get_width() > 8:
		var width := img.get_width()
		var height := img.get_height()
		var laps := Vector3.INF
		var seam := 0.0
		for y in [2, 10, 20, 30]:
			if y >= height:
				continue
			laps = Vector3.ZERO
			seam = 0.0
			var row_max := 0.0
			for x in range(1, width):
				var step := absf(img.get_pixel(x, y).get_luminance() - img.get_pixel(x - 1, y).get_luminance())
				row_max = maxf(row_max, step)
			seam = absf(img.get_pixel(0, y).get_luminance() - img.get_pixel(width - 1, y).get_luminance())
			laps = Vector3(row_max, seam, 0.0)
			_assert_true(seam <= maxf(row_max, 0.002) + 0.0015,
				"ground strip row %d wraps without a visible seam" % y)

	# The intercity route carries town nodes; their cartoon town placeholder
	# plates stay out of the scroll strip (before and after the cave-detour
	# splice).
	var twin := GameSession.new()
	twin.set_route(&"twin_city_road", true)
	_assert_eq(twin.dungeon_nodes.size(), 5, "twin_city_road starts as a 5-node route")
	stage.refresh_stage(twin.roster, twin.dungeon_nodes, twin.current_node, "")
	var twin_keys := stage.stage_state()["strip_keys"] as Array
	_assert_true(twin_keys.size() >= 10, "twin_city_road strip holds at least 10 plates")
	for key_variant in twin_keys:
		var twin_key := str(key_variant)
		_assert_false(twin_key.begins_with("bg_town") or twin_key.contains("lighting"),
			"twin_city_road strip key %s stays out of town interiors and lighting art" % twin_key)
		_assert_true(ResourceLoader.exists(BG_DIR + twin_key + ".png"),
			"twin_city_road strip key %s exists on disk" % twin_key)
	twin.expedition_active = true
	twin.current_node = 2
	var spliced_ok := twin.apply_side_branch_splice()
	_assert_true(spliced_ok and twin.dungeon_nodes.size() == 8,
		"twin_city_road crossroad splices the cave branch to 8 nodes")
	stage.refresh_stage(twin.roster, twin.dungeon_nodes, twin.current_node, "")
	var spliced_keys := stage.stage_state()["strip_keys"] as Array
	_assert_true(spliced_keys.size() >= 10, "spliced twin_city_road strip holds at least 10 plates")
	for key_variant in spliced_keys:
		var spliced_key := str(key_variant)
		_assert_false(spliced_key.begins_with("bg_town") or spliced_key.contains("lighting"),
			"spliced twin_city_road strip key %s stays out of town interiors and lighting art" % spliced_key)
		_assert_true(ResourceLoader.exists(BG_DIR + spliced_key + ".png"),
			"spliced twin_city_road strip key %s exists on disk" % spliced_key)

	stage.queue_free()


## ---------- 3. party anchors ----------


func _test_party_contract() -> void:
	var session := GameSession.new()
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 2, "哥布林巡逻")
	var foot := DungeonStage.foot_local()
	var extent := DungeonStage.sprite_size()
	_assert_eq(extent, Vector2(128.0, 128.0), "sprite_size is 128x128 at SPRITE_SCALE 2.0")
	_assert_eq(foot, Vector2(64.0, 108.0), "foot_local sits at the foot contact pixel")

	var state := stage.stage_state()
	var expected := _valid_roster_count(session.roster)
	_assert_true(expected > 0, "the fixture roster carries real hero ids")
	_assert_type(state, "scroll_x", TYPE_FLOAT, "stage_state")
	_assert_type(state, "scroll_min", TYPE_FLOAT, "stage_state")
	_assert_type(state, "scroll_max", TYPE_FLOAT, "stage_state")
	_assert_type(state, "scroll_rest", TYPE_FLOAT, "stage_state")
	_assert_type(state, "target_scroll_x", TYPE_FLOAT, "stage_state")
	_assert_type(state, "animating", TYPE_BOOL, "stage_state")
	_assert_type(state, "waypoint_index", TYPE_INT, "stage_state")
	_assert_type(state, "party_facing", TYPE_INT, "stage_state")
	_assert_type(state, "party_count", TYPE_INT, "stage_state")
	_assert_type(state, "node_count", TYPE_INT, "stage_state")
	_assert_type(state, "next_node_index", TYPE_INT, "stage_state")
	_assert_type(state, "view_size", TYPE_VECTOR2, "stage_state")
	_assert_type(state, "layer_offsets", TYPE_DICTIONARY, "stage_state")
	_assert_type(state, "party_foot_positions", TYPE_ARRAY, "stage_state")
	_assert_type(state, "party_baseline_y", TYPE_FLOAT, "stage_state")
	_assert_type(state, "encounter_text", TYPE_STRING, "stage_state")
	_assert_type(state, "encounter_hostile", TYPE_BOOL, "stage_state")
	_assert_type(state, "encounter_highlight", TYPE_BOOL, "stage_state")
	_assert_type(state, "encounter_remaining", TYPE_FLOAT, "stage_state")
	_assert_type(state, "dust_active", TYPE_INT, "stage_state")
	_assert_type(state, "mid_bg_key", TYPE_STRING, "stage_state")
	_assert_type(state, "strip_keys", TYPE_ARRAY, "stage_state")
	_assert_type(state, "party_state", TYPE_STRING, "stage_state")
	var offsets := state["layer_offsets"] as Dictionary
	for layer_key in ["far", "mid", "ground"]:
		_assert_type(offsets, layer_key, TYPE_FLOAT, "layer_offsets")

	_assert_eq(int(state["party_count"]), expected, "party_count matches the roster ids")
	_assert_eq(_party_sprite_count(stage), expected, "PartyStageRig holds one sprite per roster id")
	_assert_eq(int(state["node_count"]), session.dungeon_nodes.size(), "node_count matches the route")
	_assert_eq(int(state["waypoint_index"]), 2, "setup anchors on the requested node")
	_assert_true(is_equal_approx(float(state["scroll_x"]), clampf(float(state["scroll_rest"]),
		float(state["scroll_min"]), float(state["scroll_max"]))), "setup snaps the scroll onto the node anchor")
	_assert_true(is_equal_approx(float(state["scroll_x"]), float(state["target_scroll_x"])),
		"setup leaves no pending waypoint animation")
	_assert_false(bool(state["animating"]), "setup cancels the waypoint animation")
	_assert_eq(int(state["party_facing"]), 1, "setup always enters facing right")
	_assert_eq(str(state["party_state"]), "idle", "setup parks the party in idle")
	_assert_eq(int(state["dust_active"]), 0, "setup clears leftover foot dust")
	_assert_true(_state_scroll_valid(state), "setup reports a valid scroll window")

	var baseline := float(state["party_baseline_y"])
	_assert_true(baseline >= foot.y + 2.0, "party baseline clears the foot contact line")
	_assert_true(baseline <= STAGE_SIZE.y - (extent.y - foot.y) - 2.0, "party baseline leaves headroom for the sprite")
	var feet_any: Variant = state["party_foot_positions"]
	var feet := feet_any as Array
	_assert_eq(feet.size(), expected, "stage reports one foot point per hero")
	var bounds := Rect2(Vector2.ZERO, STAGE_SIZE)
	var party := stage.find_child("PartyStageRig", true, false) as Control
	if party != null:
		var index := 0
		for child in party.get_children():
			var sprite := child as PixelUnitSprite
			if sprite == null:
				continue
			_assert_eq(sprite.get_foot_anchor(), foot, "sprite %s anchors on the foot contact point" % str(sprite.name))
			_assert_eq(sprite.size, extent, "sprite %s keeps the 128x128 frame" % str(sprite.name))
			_assert_eq(sprite.custom_minimum_size, extent, "sprite %s keeps the 128x128 minimum" % str(sprite.name))
			_assert_eq(sprite.pixel_scale, DungeonStage.SPRITE_SCALE, "sprite %s renders at scale 2.0" % str(sprite.name))
			_assert_true(sprite.has_unit_sprite(), "sprite %s resolved its hero sheet" % str(sprite.name))
			_assert_eq(sprite.anim_state, &"idle", "sprite %s stands idle before input" % str(sprite.name))
			_assert_false(sprite.is_facing_left(), "sprite %s enters facing right" % str(sprite.name))
			_assert_true(_rect_inside(Rect2(sprite.position, sprite.size), bounds),
				"sprite %s rect stays inside the stage" % str(sprite.name))
			if index < feet.size():
				var foot_point := feet[index] as Vector2
				_assert_eq(typeof(feet[index]), TYPE_VECTOR2, "foot point %d is a Vector2" % index)
				_assert_true(is_equal_approx(foot_point.y, baseline), "foot point %d sits on the shared baseline" % index)
				_assert_true(is_equal_approx(sprite.position.x + foot.x, foot_point.x),
					"foot point %d is the stage-local foot x" % index)
			index += 1
	_assert_eq(int(state["party_count"]), feet.size(), "party_count matches the reported foot points")

	stage.queue_free()


## ---------- 4. input path ----------


func _test_input_path() -> void:
	var session := GameSession.new()
	session.set_supplies(6)
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 2, "哥布林巡逻")
	var node_before := session.current_node
	var supplies_before := session.get_supplies()
	var day_before := _current_cycle_day()

	_assert_eq(DungeonStage.direction_for_key(_make_key(KEY_RIGHT, KEY_RIGHT)), 1, "→ maps to a rightward walk")
	_assert_eq(DungeonStage.direction_for_key(_make_key(KEY_LEFT, KEY_LEFT)), -1, "← maps to a leftward walk")
	_assert_eq(DungeonStage.direction_for_key(_make_key(0, KEY_D)), 1, "physical D maps to a rightward walk")
	_assert_eq(DungeonStage.direction_for_key(_make_key(0, KEY_A)), -1, "physical A maps to a leftward walk")
	_assert_eq(DungeonStage.direction_for_key(_make_key(KEY_UP, KEY_UP)), 0, "unrelated keys map to no direction")

	var scroll0 := float(stage.stage_state()["scroll_x"])
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT))
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT, false))
	var right_state := stage.stage_state()
	_assert_true(float(right_state["scroll_x"]) > scroll0, "→ scrolls the stage rightwards")
	_assert_eq(int(right_state["party_facing"]), 1, "→ turns the party right")
	_assert_eq(str(right_state["party_state"]), "run", "→ starts the run gait")
	var sprite := _first_party_sprite(stage)
	_assert_true(sprite != null, "party sprite is reachable for the flip audit")
	if sprite != null:
		_assert_false(sprite.is_facing_left(), "→ keeps the hero sheet facing right")

	var scroll1 := float(right_state["scroll_x"])
	stage._input(_make_key(KEY_LEFT, KEY_LEFT))
	stage._input(_make_key(KEY_LEFT, KEY_LEFT, false))
	stage._input(_make_key(KEY_LEFT, KEY_LEFT))
	stage._input(_make_key(KEY_LEFT, KEY_LEFT, false))
	var left_state := stage.stage_state()
	_assert_true(float(left_state["scroll_x"]) < scroll1, "← scrolls the stage leftwards")
	_assert_eq(int(left_state["party_facing"]), -1, "← turns the party left")
	if sprite != null:
		_assert_true(sprite.is_facing_left(), "← flips the hero sheet left")

	var scroll2 := float(left_state["scroll_x"])
	stage._input(_make_key(0, KEY_D))
	stage._input(_make_key(0, KEY_D, false))
	var d_state := stage.stage_state()
	_assert_true(float(d_state["scroll_x"]) > scroll2, "physical D scrolls the stage rightwards")
	_assert_eq(int(d_state["party_facing"]), 1, "physical D turns the party right")

	var scroll3 := float(d_state["scroll_x"])
	stage._input(_make_key(0, KEY_A))
	stage._input(_make_key(0, KEY_A, false))
	_assert_true(float(stage.stage_state()["scroll_x"]) < scroll3, "physical A scrolls the stage leftwards")

	var scroll4 := float(stage.stage_state()["scroll_x"])
	stage._input(_make_action(&"ui_right"))
	stage._input(_make_action(&"ui_right", false))
	_assert_true(float(stage.stage_state()["scroll_x"]) > scroll4, "ui_right action scrolls the stage rightwards")

	var scroll5 := float(stage.stage_state()["scroll_x"])
	stage._input(_make_action(&"ui_left"))
	stage._input(_make_action(&"ui_left", false))
	_assert_true(float(stage.stage_state()["scroll_x"]) < scroll5, "ui_left action scrolls the stage leftwards")

	var scroll6 := float(stage.stage_state()["scroll_x"])
	stage._unhandled_key_input(_make_key(KEY_RIGHT, KEY_RIGHT))
	stage._unhandled_key_input(_make_key(KEY_RIGHT, KEY_RIGHT, false))
	_assert_true(float(stage.stage_state()["scroll_x"]) > scroll6,
		"_unhandled_key_input walks the stage on its own path")
	_assert_eq(str(stage.stage_state()["party_state"]), "run", "the unhandled path also starts the run gait")

	var dusk := stage.stage_state()
	_assert_true(int(dusk["dust_active"]) > 0, "a walked step kicks up foot dust")
	var dust := stage.find_child("FootDustLayer", true, false) as Control
	if dust != null:
		var visible_dust := 0
		for child in dust.get_children():
			var particle := child as TextureRect
			if particle != null and particle.visible and particle.modulate.a > 0.01:
				visible_dust += 1
		_assert_eq(visible_dust, int(dusk["dust_active"]), "dust_active counts the visible particles")

	_assert_false(stage.step_direction(0), "a zero direction is never consumed")
	_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), float(dusk["scroll_x"])),
		"a zero direction leaves the scroll untouched")
	_assert_true(stage.step_direction(-1), "a non-zero direction reports a consumed step")
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT))
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT, false))

	# held keys keep walking through _process; opposite holds cancel out
	var hold_before := float(stage.stage_state()["scroll_x"])
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT))
	stage._process(0.05)
	stage._process(0.05)
	_assert_true(float(stage.stage_state()["scroll_x"]) - hold_before > DungeonStage.WALK_STEP,
		"a held key keeps walking through _process")
	stage._input(_make_key(KEY_LEFT, KEY_LEFT))
	var cancel_before := float(stage.stage_state()["scroll_x"])
	stage._process(0.05)
	_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), cancel_before),
		"opposite holds cancel each other out")
	_assert_eq(int(stage.stage_state()["party_facing"]), -1, "the last pressed direction owns the facing")
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT, false))
	stage._input(_make_key(KEY_LEFT, KEY_LEFT, false))
	_assert_eq(str(stage.stage_state()["party_state"]), "run", "the walk hold survives the key release")
	stage._process(0.05)
	stage._process(0.30)
	_assert_eq(str(stage.stage_state()["party_state"]), "idle", "the party drops back to idle once the walk hold expires")
	_assert_true(int(stage.stage_state()["dust_active"]) > 0, "the kicked-up dust outlives the walk hold")

	stage.step_direction(1)
	stage._process(0.25)
	_assert_true(int(stage.stage_state()["dust_active"]) > 0, "walking into a settle keeps the dust alive")
	stage._process(0.45)
	_assert_eq(int(stage.stage_state()["dust_active"]), 0, "foot dust expires after its lifetime with no more walking")

	# Foot dust must follow the walk itself, not a `_process` tick.
	stage.set_process(false)
	for _i in range(6):
		stage.advance_directional_scroll(1, 0.05)
	var held_dust := int(stage.stage_state()["dust_active"])
	stage.set_process(true)
	_assert_true(held_dust > 0, "held scroll kicks up foot dust without a single `_process` tick")

	# hidden stage: no walk at all
	stage.visible = false
	await process_frame
	var hidden_before := float(stage.stage_state()["scroll_x"])
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT))
	_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), hidden_before),
		"a hidden stage ignores directional input")
	stage.visible = true
	await process_frame

	# a focused text field owns the arrows: the stage must stay out of the way
	var field := LineEdit.new()
	field.name = "SiblingTextField"
	root.add_child(field)
	field.grab_focus()
	_assert_true(root.gui_get_focus_owner() == field, "the sibling text field owns the GUI focus")
	var field_before := float(stage.stage_state()["scroll_x"])
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT))
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT, false))
	_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), field_before),
		"a focused LineEdit swallows the direction keys")
	field.queue_free()
	await process_frame

	# a focused sibling Button must not swallow the key
	var button := Button.new()
	button.name = "SiblingFocusButton"
	root.add_child(button)
	button.grab_focus()
	_assert_true(root.gui_get_focus_owner() == button, "the sibling button owns the GUI focus")
	var focus_before := float(stage.stage_state()["scroll_x"])
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT))
	stage._input(_make_key(KEY_RIGHT, KEY_RIGHT, false))
	_assert_true(float(stage.stage_state()["scroll_x"]) > focus_before,
		"★ a focused button still lets the stage walk")
	button.queue_free()

	_assert_eq(session.current_node, node_before, "directional input never moves the session node")
	_assert_eq(session.get_supplies(), supplies_before, "directional input never spends supplies")
	_assert_eq(_current_cycle_day(), day_before, "directional input never advances the day")
	_assert_eq(str(stage.stage_state()["encounter_text"]), "哥布林巡逻",
		"directional input never rewrites the encounter cue")

	stage.queue_free()


## ---------- 5. parallax rates + held scroll ----------


func _test_parallax_and_hold() -> void:
	var session := GameSession.new()
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 1, "")
	var state0 := stage.stage_state()
	var offs0 := state0["layer_offsets"] as Dictionary
	_assert_true(float(offs0["far"]) >= 0.0, "far parallax offset stays non-negative")
	_assert_true(float(offs0["mid"]) >= 0.0, "mid parallax offset stays non-negative")
	_assert_true(float(offs0["ground"]) >= 0.0, "ground parallax offset stays non-negative")

	stage.advance_directional_scroll(1, 0.137)
	var state1 := stage.stage_state()
	var offs1 := state1["layer_offsets"] as Dictionary
	_assert_false(is_equal_approx(float(offs1["far"]), float(offs1["ground"])),
		"far parallax differs from the ground strip after a non-integral scroll")
	_assert_false(is_equal_approx(float(offs1["mid"]), float(offs1["ground"])),
		"mid parallax differs from the ground strip after a non-integral scroll")
	_assert_false(is_equal_approx(float(offs1["far"]), float(offs1["mid"])),
		"far and mid parallax rates stay distinct")
	_assert_true(float(offs1["far"]) < stage._tile_width(&"far", stage._view_size().y) + 0.01,
		"far offset wraps inside its aspect-true tile")
	_assert_true(float(offs1["mid"]) < stage._tile_width(&"mid", stage._view_size().y) + 0.01,
		"mid offset wraps inside its aspect-true tile")
	var v_wrap := stage._view_size()
	var bl_wrap := stage._party_baseline(v_wrap)
	var g_h := stage._tile_height(&"ground", v_wrap, bl_wrap, stage._tile_y(&"ground", v_wrap, bl_wrap))
	_assert_true(float(offs1["ground"]) < stage._tile_width(&"ground", g_h) + 0.01,
		"ground offset wraps inside its aspect-true tile")
	_assert_true(float(state1["scroll_x"]) > float(state0["scroll_x"]),
		"advance_directional_scroll moves the stage rightwards")
	_assert_eq(int(state1["party_facing"]), 1, "continuous scroll faces the party right")
	_assert_eq(str(state1["party_state"]), "run", "continuous scroll keeps the run gait")

	stage.step_direction(1)
	var offs2 := (stage.stage_state()["layer_offsets"] as Dictionary)
	_assert_false(is_equal_approx(float(offs2["far"]), float(offs2["ground"])),
		"one discrete step also separates the far and ground offsets")
	_assert_false(is_equal_approx(float(offs2["mid"]), float(offs2["ground"])),
		"one discrete step also separates the mid and ground offsets")

	var hold_start := float(stage.stage_state()["scroll_x"])
	for _i in range(6):
		stage.advance_directional_scroll(1, 0.05)
	var hold_end := float(stage.stage_state()["scroll_x"])
	_assert_true(hold_end - hold_start > DungeonStage.WALK_STEP,
		"held scrolling covers more ground than a single discrete step")
	_assert_true(is_equal_approx(hold_end - hold_start, 6.0 * DungeonStage.SCROLL_SPEED * 0.05),
		"held scrolling moves at SCROLL_SPEED * delta")
	_assert_false(stage.advance_directional_scroll(0, 0.05), "a zero direction never scrolls")
	_assert_true(stage.advance_directional_scroll(-1, 0.05), "a non-zero direction reports consumption")
	_assert_true(float(stage.stage_state()["scroll_x"]) < hold_end, "a leftward hold scrolls back")
	var settled := stage.stage_state()
	_assert_true(_state_scroll_valid(settled), "held scrolling respects the scroll window")
	_assert_true(float(settled["target_scroll_x"]) >= float(settled["scroll_min"]) - 0.01,
		"the pending target never drops below the scroll minimum")
	_assert_true(is_finite(float(settled["target_scroll_x"])), "target_scroll_x stays finite while walking")

	var party := stage.find_child("PartyStageRig", true, false) as Control
	if party != null:
		for child in party.get_children():
			var sprite := child as PixelUnitSprite
			if sprite == null:
				continue
			_assert_true(is_equal_approx(sprite.position.y + DungeonStage.foot_local().y,
				float(settled["party_baseline_y"])), "sprite %s keeps its foot on the baseline" % str(sprite.name))

	stage.queue_free()


## ---------- 6. encounter ladder ----------


func _test_encounter_ladder() -> void:
	var session := GameSession.new()
	session.set_route(&"standard_patrol", true)
	var stage := _make_stage(STAGE_SIZE)
	var fired: Array[int] = []
	stage.encounter_reached.connect(func(node_index: int) -> void: fired.append(node_index))

	# Waypoint 1: node 2 is the battle outpost, so the cue is hostile.
	stage.setup(session.roster, session.dungeon_nodes, 1, "哥布林巡逻")
	var state := stage.stage_state()
	_assert_eq(int(state["next_node_index"]), 2, "waypoint 1 points the cue at node 2")
	_assert_true(bool(state["encounter_hostile"]), "a battle node ahead reports a hostile encounter")
	_assert_false(bool(state["encounter_highlight"]), "a fresh anchor does not highlight yet")
	_assert_true(is_equal_approx(float(state["encounter_remaining"]), DungeonStage.ENCOUNTER_TRIGGER_DISTANCE),
		"a fresh anchor reports the full trigger distance")
	_assert_true(fired.is_empty(), "no encounter signal is emitted before walking")
	var silhouette := stage.find_child("EncounterSilhouette", true, false) as TextureRect
	_assert_true(silhouette != null and silhouette.texture != null, "hostile silhouette carries the enemy frame")
	var dark_tint := Color(0, 0, 0, 0)
	if silhouette != null:
		dark_tint = silhouette.modulate
		_assert_eq(dark_tint, Color(0.14, 0.20, 0.24, 0.92), "a hostile-but-far silhouette uses the dark shadow tint")

	stage.step_direction(1)
	var step1 := stage.stage_state()
	_assert_eq(int(step1["next_node_index"]), 2, "walking never moves the business waypoint")
	_assert_true(fired.is_empty(), "the first step stays before the highlight range")
	_assert_false(bool(step1["encounter_highlight"]), "one step is still outside the highlight range")
	_assert_true(is_equal_approx(float(step1["encounter_remaining"]),
		DungeonStage.ENCOUNTER_TRIGGER_DISTANCE - DungeonStage.WALK_STEP), "one step consumes exactly WALK_STEP")

	stage.step_direction(1)
	var step2 := stage.stage_state()
	_assert_true(bool(step2["encounter_highlight"]), "the second step enters the highlight range")
	_assert_true(fired.is_empty(), "the highlight alone never emits the encounter signal")
	_assert_true(float(step2["encounter_remaining"]) <= DungeonStage.ENCOUNTER_HIGHLIGHT_RANGE,
		"the highlight range is reached at 120px and closer")
	if silhouette != null:
		_assert_eq(silhouette.modulate, Color(0.95, 0.62, 0.22, 1.0), "the highlighted silhouette turns warm gold")
		_assert_true(silhouette.modulate != dark_tint, "the highlight really swaps the silhouette tint")
	for enemy_name in ["EncounterMinionLeft", "EncounterMinionRight"]:
		var minion := stage.find_child(enemy_name, true, false) as TextureRect
		if minion != null:
			_assert_eq(minion.modulate, Color(0.95, 0.62, 0.22, 1.0), "%s highlights with the group" % enemy_name)

	for _i in range(3):
		stage.step_direction(1)
	var step5 := stage.stage_state()
	_assert_eq(fired, [2] as Array[int], "walking onto the encounter point fires the next node index")
	_assert_true(float(step5["encounter_remaining"]) <= 0.01, "the trigger leaves no remaining distance")
	_assert_false(bool(step5["encounter_highlight"]), "a latched encounter stops highlighting")
	for _i in range(5):
		stage.step_direction(1)
	_assert_eq(fired.size(), 1, "the latch keeps the encounter signal from repeating")
	_assert_true(float(stage.stage_state()["scroll_x"]) <= float(step5["scroll_max"]) + 0.01,
		"walking past the trigger still respects the scroll window")

	# Business commit: the map advances and re-anchors, the latch re-arms.
	stage.move_to_waypoint(2)
	stage.advance_scroll(5.0)
	var arrived := stage.stage_state()
	_assert_false(bool(arrived["animating"]), "advance_scroll settles the waypoint animation")
	_assert_true(is_equal_approx(float(arrived["scroll_x"]), float(arrived["scroll_rest"])),
		"the settled scroll sits on the arrived node anchor")
	_assert_true(is_equal_approx(float(arrived["scroll_x"]), float(arrived["target_scroll_x"])),
		"the settled scroll equals its animation target")
	_assert_eq(int(arrived["waypoint_index"]), 2, "move_to_waypoint commits the new waypoint")
	_assert_eq(int(arrived["next_node_index"]), 3, "the cue now points at the treasure node")
	_assert_false(bool(arrived["encounter_hostile"]), "a treasure node ahead reports no hostile encounter")
	_assert_eq(fired.size(), 1, "the waypoint settle itself never fires the encounter signal")
	var group := stage.find_child("EncounterGroup", true, false) as Control
	_assert_true(group != null and group.visible, "a non-hostile forward node still shows a fog outline")
	if silhouette != null:
		_assert_true(silhouette.modulate.a < 0.5, "a non-hostile forward node drops to the low-contrast fog outline")

	# Re-anchor in front of the boss (node 5) and walk to its trigger point.
	stage.refresh_stage(session.roster, session.dungeon_nodes, 4, "战前·恢复点")
	var refreshed := stage.stage_state()
	_assert_eq(int(refreshed["waypoint_index"]), 4, "refresh_stage re-anchors on the session node")
	_assert_eq(int(refreshed["party_facing"]), 1, "refresh_stage resets the party facing right")
	_assert_false(bool(refreshed["animating"]), "refresh_stage cancels any pending animation")
	_assert_true(is_equal_approx(float(refreshed["scroll_x"]), float(refreshed["scroll_rest"])),
		"refresh_stage snaps the scroll onto the new anchor")
	_assert_true(bool(refreshed["encounter_hostile"]), "a boss node ahead reports a hostile encounter")
	_assert_eq(int(refreshed["next_node_index"]), 5, "the cue points at the boss node")
	_assert_true(is_equal_approx(float(refreshed["encounter_remaining"]), DungeonStage.ENCOUNTER_TRIGGER_DISTANCE),
		"refresh_stage re-arms the full trigger distance")
	for _i in range(5):
		stage.step_direction(1)
	_assert_eq(fired, [2, 5] as Array[int], "a later encounter fires its own node index")

	# Retreating in place (no re-anchor) must disarm the latch again: three back
	# steps pull the party 120px off the trigger point, back inside the highlight
	# range, without ever firing the cue.
	for _i in range(3):
		stage.step_direction(-1)
	var backed := stage.stage_state()
	_assert_eq(fired, [2, 5] as Array[int], "retreating off the trigger never fires the cue")
	_assert_eq(int(backed["party_facing"]), -1, "the retreat leaves the party facing left")
	_assert_true(is_equal_approx(float(backed["encounter_remaining"]), DungeonStage.WALK_STEP * 3.0),
		"three back steps leave 120px between the party and the trigger point")
	stage.step_direction(1)
	_assert_eq(fired, [2, 5] as Array[int], "walking back in one step never re-fires the cue")
	var relit := stage.stage_state()
	_assert_true(bool(relit["encounter_highlight"]),
		"an un-latched approach lights the highlight band again")
	if silhouette != null:
		_assert_eq(silhouette.modulate, Color(0.95, 0.62, 0.22, 1.0),
			"the re-armed silhouette glows gold again")
	for _i in range(5):
		stage.step_direction(1)
	_assert_eq(fired, [2, 5, 5] as Array[int], "walking back onto the trigger point fires exactly one more cue")
	_assert_false(bool(stage.stage_state()["encounter_highlight"]), "the re-fired cue latches again")

	# The same re-arm has to work for held scroll, which never runs `_process`:
	# three 48px ticks back, then three forward onto the trigger point.
	for _i in range(3):
		stage.advance_directional_scroll(-1, 0.2)
	var held_back := stage.stage_state()
	_assert_eq(fired, [2, 5, 5] as Array[int], "held-scroll retreat never fires the cue")
	_assert_true(float(held_back["encounter_remaining"]) > DungeonStage.ENCOUNTER_TRIGGER_DISTANCE * 0.5,
		"held-scroll retreat really backs off past half the trigger distance")
	_assert_false(bool(held_back["encounter_highlight"]),
		"held-scroll retreat leaves the 120px highlight band")
	for _i in range(3):
		stage.advance_directional_scroll(1, 0.2)
	_assert_eq(fired, [2, 5, 5, 5] as Array[int], "the held-scroll approach fires exactly one more cue")

	# A waypoint commit re-anchors the cue: the settle never fires, the next
	# approach from the new anchor does.
	stage.move_to_waypoint(1, false)
	# V4-47: NODE_SPACING doubled, so a long re-anchor glide (node 4 -> node 1)
	# exceeds one 5.0s settle step; glide until converged.
	for _settle_i in range(3):
		stage.advance_scroll(5.0)
	_assert_eq(fired.size(), 4, "the waypoint settle itself never fires the encounter cue")
	_assert_eq(int(stage.stage_state()["waypoint_index"]), 1, "the waypoint commit moved the anchor")
	_assert_true(bool(stage.stage_state()["encounter_hostile"]), "waypoint 1 still faces the battle outpost")
	_assert_true(is_equal_approx(float(stage.stage_state()["encounter_remaining"]),
		DungeonStage.ENCOUNTER_TRIGGER_DISTANCE), "the re-anchor re-arms the full trigger distance")
	for _i in range(5):
		stage.step_direction(1)
	_assert_eq(fired, [2, 5, 5, 5, 2] as Array[int], "a re-anchored approach fires its own node index")

	# set_encounter_text only rewrites the cue.
	var before_text := stage.stage_state()
	stage.set_encounter_text("自定义遭遇提示")
	var after_text := stage.stage_state()
	var hint := stage.find_child("EncounterHint", true, false) as Label
	_assert_true(hint != null, "EncounterHint is reachable after the text update")
	if hint != null:
		_assert_eq(hint.text, "自定义遭遇提示", "set_encounter_text rewrites the badge immediately")
	_assert_eq(str(after_text["encounter_text"]), "自定义遭遇提示", "stage_state reports the new encounter text")
	_assert_true(is_equal_approx(float(after_text["scroll_x"]), float(before_text["scroll_x"])),
		"set_encounter_text leaves the scroll untouched")
	_assert_eq(int(after_text["waypoint_index"]), int(before_text["waypoint_index"]),
		"set_encounter_text never re-anchors the waypoint")
	_assert_true(is_equal_approx(float(after_text["scroll_rest"]), float(before_text["scroll_rest"])),
		"set_encounter_text never moves the camera rest")
	_assert_eq(str(after_text["mid_bg_key"]), str(before_text["mid_bg_key"]),
		"set_encounter_text never swaps the scenery plate")

	stage.queue_free()


## ---------- 7. seamless off-screen recycling ----------


## Synthetic non-hostile route long enough that every parallax layer crosses many
## tile slots (and at least one whole plate period) while the party walks it.
func _long_route(count: int) -> Array[Dictionary]:
	var kinds: Array[String] = ["camp", "treasure", "shrine", "exit", "crossroad"]
	var nodes: Array[Dictionary] = []
	for index in range(count):
		nodes.append({"id": "long_route_%d" % index, "kind": kinds[index % kinds.size()]})
	return nodes


func _new_layer_audit() -> Dictionary:
	return {"frames": 0, "recycles": 0, "left": 0, "right": 0, "violations": []}


func _push_violation(layer: Dictionary, message: String) -> void:
	var list := layer["violations"] as Array
	if list.size() < 4:
		list.append(message)


func _rect_finite(rect: Rect2) -> bool:
	return is_finite(rect.position.x) and is_finite(rect.position.y) \
		and is_finite(rect.size.x) and is_finite(rect.size.y)


func _rect_offscreen(rect: Rect2, view_width: float) -> bool:
	return rect.position.x >= view_width or rect.position.x + rect.size.x <= 0.0


func _snapshot_rig(rig: Control) -> Array:
	var snapshot: Array = []
	for tile in _rig_tiles(rig):
		snapshot.append({
			"node": tile,
			"slot": int(tile.get_meta("world_slot", SLOT_SENTINEL)),
			"rect": Rect2(tile.position, tile.size),
			"texture": tile.texture,
			"plate_key": str(tile.get_meta("plate_key", "")),
		})
	return snapshot


func _take_frames(rigs: Dictionary) -> Dictionary:
	var frames: Dictionary = {}
	for kind in rigs:
		frames[kind] = _snapshot_rig(rigs[kind] as Control)
	return frames


## Plates actually painted on screen, per layer, keyed by world slot. Sampling a
## long sweep this way proves the strip loop without teleporting the camera.
func _sample_slots(samples: Dictionary, rigs: Dictionary, view_width: float) -> void:
	for kind in rigs:
		var bucket := samples[kind] as Dictionary
		for tile in _rig_tiles(rigs[kind] as Control):
			if not _on_screen(Rect2(tile.position, tile.size), view_width):
				continue
			var slot := int(tile.get_meta("world_slot", SLOT_SENTINEL))
			if slot == SLOT_SENTINEL:
				continue
			bucket[slot] = tile.texture


## Union of every tile rect must cover the whole viewport with no horizontal hole.
func _rig_covers(rig: Control, view_width: float) -> bool:
	var spans: Array[Vector2] = []
	for tile in _rig_tiles(rig):
		spans.append(Vector2(tile.position.x, tile.position.x + tile.size.x))
	if spans.is_empty():
		return false
	spans.sort_custom(_span_less)
	if spans[0].x > -0.5:
		return false
	var reach := spans[0].y
	for index in range(1, spans.size()):
		var span := spans[index]
		if span.x > reach + 0.5:
			return false
		reach = maxf(reach, span.y)
	return reach >= view_width + 0.5


func _span_less(a: Vector2, b: Vector2) -> bool:
	return a.x < b.x


## Strict per-frame audit of one layer. Every tile keeps its world slot or is
## moved to a new one, and a slot swap is only legal while the tile sits fully
## outside the viewport in both the old and the new frame. Tiles that keep their
## slot must keep the exact same plate and may only slide by the camera delta.
## `d_cam` is the parallax camera delta of this frame (`scroll delta * rate`).
func _audit_layer(layer: Dictionary, layer_name: String, rig: Control, was_frame: Array,
		now_frame: Array, view_width: float, d_cam: float, frame_label: String) -> void:
	layer["frames"] = int(layer["frames"]) + 1
	if not _rig_covers(rig, view_width):
		_push_violation(layer, "%s: %s layer opened a viewport hole" % [frame_label, layer_name])
	if was_frame.size() != now_frame.size():
		_push_violation(layer, "%s: %s pool changed %d -> %d while scrolling"
			% [frame_label, layer_name, was_frame.size(), now_frame.size()])
	var slot_textures: Dictionary = {}
	for entry in now_frame:
		var entry_slot := int((entry as Dictionary)["slot"])
		if entry_slot != SLOT_SENTINEL and not slot_textures.has(entry_slot):
			slot_textures[entry_slot] = (entry as Dictionary)["texture"]
	for index in range(mini(was_frame.size(), now_frame.size())):
		var was := was_frame[index] as Dictionary
		var now := now_frame[index] as Dictionary
		var was_rect := was["rect"] as Rect2
		var now_rect := now["rect"] as Rect2
		if not (_rect_finite(was_rect) and _rect_finite(now_rect)):
			_push_violation(layer, "%s: %s tile rect is not finite" % [frame_label, layer_name])
			continue
		var was_slot := int(was["slot"])
		var now_slot := int(now["slot"])
		if was_slot == now_slot:
			if was_slot != SLOT_SENTINEL and was["texture"] != now["texture"]:
				_push_violation(layer, "%s: %s slot %d was re-textured in place"
					% [frame_label, layer_name, was_slot])
			if _on_screen(was_rect, view_width) or _on_screen(now_rect, view_width):
				var slide := now_rect.position.x - was_rect.position.x
				# 0.05px absorbs float32 cancellation on slot*x - cam at world range.
				if absf(slide + d_cam) > 0.05:
					_push_violation(layer, "%s: %s slot %d slid %.2fpx but the camera moved %.2fpx"
						% [frame_label, layer_name, was_slot, slide, -d_cam])
			continue
		if not (_rect_offscreen(was_rect, view_width) and _rect_offscreen(now_rect, view_width)):
			_push_violation(layer, "%s: %s tile %s swapped slot %d -> %d on screen"
				% [frame_label, layer_name, str((now["node"] as Node).name), was_slot, now_slot])
		if was_slot == SLOT_SENTINEL:
			continue
		# Only a tile that teleports across the viewport is a real recycle; pool
		# slack parked left of the window moves without recycling anything.
		var was_right := was_rect.position.x >= view_width
		var was_left := was_rect.position.x + was_rect.size.x <= 0.0
		var now_right := now_rect.position.x >= view_width
		var now_left := now_rect.position.x + now_rect.size.x <= 0.0
		if was_left and now_right:
			layer["recycles"] = int(layer["recycles"]) + 1
			layer["right"] = int(layer["right"]) + 1
		elif was_right and now_left:
			layer["recycles"] = int(layer["recycles"]) + 1
			layer["left"] = int(layer["left"]) + 1
	# A slot's plate is a pure function of the slot index, so two frames must agree
	# on it even when the tile that carries the slot was recycled in between.
	for entry in was_frame:
		var slot := int((entry as Dictionary)["slot"])
		if slot == SLOT_SENTINEL or not slot_textures.has(slot):
			continue
		if (entry as Dictionary)["texture"] != slot_textures[slot]:
			_push_violation(layer, "%s: %s slot %d paints two different plates"
				% [frame_label, layer_name, slot])


func _audit_delta(audit: Dictionary, rigs: Dictionary, before: Dictionary, after: Dictionary,
		view_width: float, scroll_before: float, scroll_after: float, frame_label: String) -> void:
	var scroll_delta := scroll_after - scroll_before
	for kind in rigs:
		var rig := rigs[kind] as Control
		var rate := float(rig.get_meta("parallax_rate", 1.0))
		_audit_layer(audit[kind] as Dictionary, str(kind), rig, before[kind] as Array,
			after[kind] as Array, view_width, scroll_delta * rate, frame_label)


func _audited_step(audit: Dictionary, rigs: Dictionary, stage: DungeonStage, view_width: float,
		direction: int, frame_label: String) -> void:
	var before := _take_frames(rigs)
	var scroll_before := float(stage.stage_state()["scroll_x"])
	stage.step_direction(direction)
	_audit_delta(audit, rigs, before, _take_frames(rigs), view_width, scroll_before,
		float(stage.stage_state()["scroll_x"]), frame_label)


func _audited_held(audit: Dictionary, rigs: Dictionary, stage: DungeonStage, view_width: float,
		direction: int, delta: float, frame_label: String) -> void:
	var before := _take_frames(rigs)
	var scroll_before := float(stage.stage_state()["scroll_x"])
	stage.advance_directional_scroll(direction, delta)
	_audit_delta(audit, rigs, before, _take_frames(rigs), view_width, scroll_before,
		float(stage.stage_state()["scroll_x"]), frame_label)


func _audited_settle(audit: Dictionary, rigs: Dictionary, stage: DungeonStage, view_width: float,
		delta: float, frame_label: String) -> void:
	var before := _take_frames(rigs)
	var scroll_before := float(stage.stage_state()["scroll_x"])
	stage.advance_scroll(delta)
	_audit_delta(audit, rigs, before, _take_frames(rigs), view_width, scroll_before,
		float(stage.stage_state()["scroll_x"]), frame_label)


## A waypoint commit must leave the scroll exactly where the party stood and then
## glide onto the new anchor frame by frame, in either direction. Returns the
## measured glide so the caller can assert on it.
func _audit_waypoint_glide(audit: Dictionary, rigs: Dictionary, stage: DungeonStage,
		view_width: float, to_waypoint: int, label: String) -> Dictionary:
	var before := _take_frames(rigs)
	var scroll_before := float(stage.stage_state()["scroll_x"])
	stage.move_to_waypoint(to_waypoint, false)
	var scroll_after := float(stage.stage_state()["scroll_x"])
	_audit_delta(audit, rigs, before, _take_frames(rigs), view_width, scroll_before, scroll_after,
		"%s commit" % label)
	var target := float(stage.stage_state()["target_scroll_x"])
	var heading := signf(target - scroll_before)
	var previous := scroll_after
	var frames := 0
	var highlight_frames := 0
	var monotonic := true
	var overshoot := false
	while bool(stage.stage_state()["animating"]) and frames < 400:
		_audited_settle(audit, rigs, stage, view_width, 0.05, "%s glide %d" % [label, frames])
		if bool(stage.stage_state()["encounter_highlight"]):
			highlight_frames += 1
		var now := float(stage.stage_state()["scroll_x"])
		var step := now - previous
		if absf(step) > 0.0001:
			if step * heading < 0.0:
				monotonic = false
			if (now - target) * heading > 0.0001:
				overshoot = true
		previous = now
		frames += 1
	return {
		"scroll_before": scroll_before,
		"scroll_after": scroll_after,
		"end_scroll": float(stage.stage_state()["scroll_x"]),
		"target": target,
		"rest": float(stage.stage_state()["scroll_rest"]),
		"frames": frames,
		"monotonic": monotonic,
		"overshoot": overshoot,
		"highlight_frames": highlight_frames,
		"settled": not bool(stage.stage_state()["animating"]),
	}


func _assert_glide_result(result: Dictionary, label: String) -> void:
	var scroll_before := float(result["scroll_before"])
	var end_scroll := float(result["end_scroll"])
	var rest := float(result["rest"])
	_assert_true(absf(float(result["scroll_after"]) - scroll_before) < 0.0001,
		"%s leaves the scroll untouched inside the commit frame" % label)
	_assert_true(int(result["frames"]) > 1,
		"%s glides over %d frames instead of jumping in one" % [label, int(result["frames"])])
	_assert_true(bool(result["monotonic"]), "%s glides monotonically towards the anchor" % label)
	_assert_false(bool(result["overshoot"]), "%s never overshoots the anchor" % label)
	_assert_true(bool(result["settled"]), "%s finishes its glide animation" % label)
	_assert_true(absf(end_scroll - rest) < 0.01, "%s lands exactly on the anchor rest" % label)
	_assert_true(absf(end_scroll - float(result["target"])) < 0.01,
		"%s lands exactly on its scroll target" % label)
	_assert_true(absf((end_scroll - scroll_before) - (rest - scroll_before)) < 0.01,
		"%s travelled exactly the anchor distance" % label)


## A consumed direction press must also report the event as handled, otherwise
## `ui_left`/`ui_right` navigate GUI focus onto the next button while the stage glides.
func _test_glide_focus(session: GameSession) -> void:
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 0, "")
	stage.set_process(false)
	stage.move_to_waypoint(1, false)
	_assert_true(bool(stage.stage_state()["animating"]), "the focus probe keeps its commit gliding")
	# Only a container (or explicit neighbours) arms GUI focus navigation, so the
	# probe would otherwise pass without ever proving that the press was consumed.
	var hud := HBoxContainer.new()
	hud.position = Vector2(40.0, 40.0)
	root.add_child(hud)
	var focused := Button.new()
	focused.text = "focused"
	var neighbour := Button.new()
	neighbour.text = "neighbour"
	hud.add_child(focused)
	hud.add_child(neighbour)
	focused.grab_focus()
	await process_frame
	_assert_eq(root.gui_get_focus_owner(), focused, "the focus probe starts on its own button")
	var scroll_before := float(stage.stage_state()["scroll_x"])
	Input.parse_input_event(_make_key(KEY_RIGHT, KEY_RIGHT))
	await process_frame
	Input.parse_input_event(_make_key(KEY_RIGHT, KEY_RIGHT, false))
	await process_frame
	await process_frame
	_assert_eq(root.gui_get_focus_owner(), focused,
		"a direction press during the glide never steals GUI focus")
	_assert_true(absf(float(stage.stage_state()["scroll_x"]) - scroll_before) < 0.0001,
		"the consumed direction press never walked the party through the engine")
	_assert_true(stage._held_dirs.is_empty(),
		"the consumed direction press never enters the held table")
	_assert_true(bool(stage.stage_state()["animating"]),
		"the consumed direction press left the glide running")
	hud.queue_free()
	stage.queue_free()
	await process_frame


## Same-direction walking until the stage bounds stop it, judged every frame.
func _walk_to_bound(audit: Dictionary, rigs: Dictionary, stage: DungeonStage,
		view_width: float, direction: int, frame_label: String) -> int:
	var frames := 0
	while frames < 40:
		var scroll := float(stage.stage_state()["scroll_x"])
		_audited_held(audit, rigs, stage, view_width, direction, 0.05,
			"%s frame %d" % [frame_label, frames])
		frames += 1
		if is_equal_approx(float(stage.stage_state()["scroll_x"]), scroll):
			break
	return frames


## Bidirectional walking around a node anchor: press steps plus held bursts.
func _audit_anchor_activity(audit: Dictionary, rigs: Dictionary, stage: DungeonStage,
		view_width: float, anchor: int) -> void:
	for index in range(4):
		_audited_step(audit, rigs, stage, view_width, 1 if index % 2 == 0 else -1,
			"anchor %d step %d" % [anchor, index])
	for index in range(3):
		_audited_held(audit, rigs, stage, view_width, 1, 0.05, "anchor %d burst %d" % [anchor, index])
	for index in range(3):
		_audited_held(audit, rigs, stage, view_width, -1, 0.1, "anchor %d back %d" % [anchor, index])


func _test_seamless_recycling() -> void:
	var session := GameSession.new()
	# V4-42: aspect-true mid tiles are wider than the old squeezed ones, so the
	# sweep needs a longer route to cross a whole strip period (15 slots).
	var route := _long_route(90)
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, route, 0, "")
	var rigs := {
		&"far": stage.find_child("FarScrollRig", true, false) as Control,
		&"mid": stage.find_child("MidScrollRig", true, false) as Control,
		&"ground": stage.find_child("GroundScrollRig", true, false) as Control,
	}
	for kind in rigs:
		_assert_true(rigs[kind] != null, "%s rig is reachable for the recycling audit" % str(kind))
	if rigs[&"far"] == null or rigs[&"mid"] == null or rigs[&"ground"] == null:
		stage.queue_free()
		await process_frame
		return
	var view_width := stage.size.x
	var audit := {
		&"far": _new_layer_audit(), &"mid": _new_layer_audit(), &"ground": _new_layer_audit(),
	}
	var samples := {&"far": {}, &"mid": {}, &"ground": {}}
	_sample_slots(samples, rigs, view_width)
	var dts: Array[float] = [1.0 / 60.0, 0.05, 0.1, 1.0 / 30.0]

	# Phase A: walk the whole route node by node the way gameplay commits: walk
	# to the forward bound, commit the waypoint, then settle frame by frame.
	for hop in range(route.size() - 1):
		_audit_anchor_activity(audit, rigs, stage, view_width, hop)
		_walk_to_bound(audit, rigs, stage, view_width, 1, "hop %d forward" % hop)
		var before_commit := float(stage.stage_state()["scroll_x"])
		stage.move_to_waypoint(hop + 1, false)
		_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), before_commit),
			"hop %d commits without shifting the scroll inside one frame" % hop)
		_sample_slots(samples, rigs, view_width)
		var settle_frames := 0
		while bool(stage.stage_state()["animating"]) and settle_frames < 200:
			_audited_settle(audit, rigs, stage, view_width, dts[settle_frames % dts.size()],
				"hop %d settle %d" % [hop, settle_frames])
			settle_frames += 1
		_sample_slots(samples, rigs, view_width)
		_assert_true(settle_frames > 0, "hop %d really animated its waypoint settle" % hop)
		_assert_true(_state_scroll_valid(stage.stage_state()),
			"hop %d keeps a valid scroll window" % hop)

	# Phase B: walk all the way back, which recycles every layer the other way.
	for hop in range(route.size() - 2, -1, -1):
		_audit_anchor_activity(audit, rigs, stage, view_width, hop)
		_walk_to_bound(audit, rigs, stage, view_width, -1, "return %d backward" % hop)
		var before_return := float(stage.stage_state()["scroll_x"])
		stage.move_to_waypoint(hop, false)
		_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), before_return),
			"return hop %d commits without shifting the scroll inside one frame" % hop)
		_sample_slots(samples, rigs, view_width)
		var return_frames := 0
		while bool(stage.stage_state()["animating"]) and return_frames < 200:
			_audited_settle(audit, rigs, stage, view_width, dts[return_frames % dts.size()],
				"return %d settle %d" % [hop, return_frames])
			return_frames += 1
		_sample_slots(samples, rigs, view_width)
		_assert_true(return_frames > 0, "return hop %d really animated its waypoint settle" % hop)

	# Phase C: explicit per-frame invariants while converging between distant
	# waypoints with oversized frame steps (dt up to half a second).
	var hop_stage := _make_stage(STAGE_SIZE)
	hop_stage.setup(session.roster, session.dungeon_nodes, 0, "")
	var hop_rigs := {
		&"far": hop_stage.find_child("FarScrollRig", true, false) as Control,
		&"mid": hop_stage.find_child("MidScrollRig", true, false) as Control,
		&"ground": hop_stage.find_child("GroundScrollRig", true, false) as Control,
	}
	var hop_audit := {
		&"far": _new_layer_audit(), &"mid": _new_layer_audit(), &"ground": _new_layer_audit(),
	}
	var hop_dts: Array[float] = [1.0 / 60.0, 0.05, 0.5, 0.1]
	var hops: Array = [[0, 6], [6, 0], [2, 5], [5, 1]]
	for hop_pair in hops:
		var from_waypoint := int(hop_pair[0])
		var to_waypoint := int(hop_pair[1])
		hop_stage.move_to_waypoint(from_waypoint, false)
		hop_stage.advance_scroll(5.0)
		hop_stage.move_to_waypoint(to_waypoint, false)
		var converged := 0
		while bool(hop_stage.stage_state()["animating"]) and converged < 200:
			_audited_settle(hop_audit, hop_rigs, hop_stage, view_width,
				hop_dts[converged % hop_dts.size()],
				"%d->%d converge frame %d" % [from_waypoint, to_waypoint, converged])
			converged += 1
		_assert_true(converged > 0,
			"the %d->%d re-anchor really converges frame by frame" % [from_waypoint, to_waypoint])
		_assert_true(is_equal_approx(float(hop_stage.stage_state()["scroll_x"]),
			float(hop_stage.stage_state()["scroll_rest"])),
			"the %d->%d settle lands exactly on the node anchor" % [from_waypoint, to_waypoint])

	# A waypoint commit must never teleport the camera: `move_to_waypoint(..., false)`
	# keeps the scroll where the party stood and glides onto the new anchor.
	var glide_stage := _make_stage(STAGE_SIZE)
	glide_stage.setup(session.roster, session.dungeon_nodes, 0, "")
	var glide_rigs := {
		&"far": glide_stage.find_child("FarScrollRig", true, false) as Control,
		&"mid": glide_stage.find_child("MidScrollRig", true, false) as Control,
		&"ground": glide_stage.find_child("GroundScrollRig", true, false) as Control,
	}
	_assert_true(is_equal_approx(float(glide_stage.stage_state()["scroll_x"]),
		float(glide_stage.stage_state()["scroll_rest"])), "setup anchors node 0 on its rest")
	var hop_one := _audit_waypoint_glide(hop_audit, glide_rigs, glide_stage, view_width, 1, "0->1")
	_assert_glide_result(hop_one, "the 0->1 waypoint commit")
	_assert_true(absf((float(hop_one["end_scroll"]) - float(hop_one["scroll_before"]))
		- DungeonStage.NODE_SPACING) <= 1.0,
		"the 0->1 glide covers one whole NODE_SPACING instead of a single-frame clamp")
	var hop_five := _audit_waypoint_glide(hop_audit, glide_rigs, glide_stage, view_width, 5, "1->5")
	_assert_glide_result(hop_five, "the 1->5 multi-node commit")
	_assert_true(absf(float(hop_five["scroll_before"]) - float(hop_one["end_scroll"])) < 0.01,
		"the 1->5 commit starts from the settled 0->1 anchor")
	_assert_true(int(hop_five["frames"]) > int(hop_one["frames"]),
		"the multi-node commit glides longer than a single hop")

	# The glide owns the keys until it lands; a press must not clamp the scroll
	# mid-flight and strand the party off its anchor.
	glide_stage.setup(session.roster, session.dungeon_nodes, 0, "")
	glide_stage.move_to_waypoint(1, false)
	var glide_press_before := float(glide_stage.stage_state()["scroll_x"])
	glide_stage._input(_make_key(KEY_RIGHT, KEY_RIGHT))
	glide_stage._input(_make_key(KEY_RIGHT, KEY_RIGHT, false))
	_assert_true(is_equal_approx(float(glide_stage.stage_state()["scroll_x"]), glide_press_before),
		"a key press never shifts the scroll while the commit glides")
	_assert_true(bool(glide_stage.stage_state()["animating"]),
		"the glide is still running after the ignored key press")
	_assert_eq(str(glide_stage.stage_state()["party_state"]), "run",
		"the party keeps its run gait through the glide")
	var glide_frames := 0
	while bool(glide_stage.stage_state()["animating"]) and glide_frames < 400:
		glide_stage.advance_scroll(0.05)
		glide_frames += 1
	var glide_landed := glide_stage.stage_state()
	_assert_true(is_equal_approx(float(glide_landed["scroll_x"]), float(glide_landed["scroll_rest"])),
		"the ignored key press still let the glide land on the anchor")
	var walk_from := float(glide_landed["scroll_x"])
	glide_stage._input(_make_key(KEY_RIGHT, KEY_RIGHT))
	glide_stage._input(_make_key(KEY_RIGHT, KEY_RIGHT, false))
	_assert_true(float(glide_stage.stage_state()["scroll_x"]) > walk_from,
		"keys walk again as soon as the glide has landed")

	# Backward re-anchor: committing an earlier node slides the scroll left.
	glide_stage.setup(session.roster, session.dungeon_nodes, 4, "")
	var hop_back := _audit_waypoint_glide(hop_audit, glide_rigs, glide_stage, view_width, 1, "4->1")
	_assert_glide_result(hop_back, "the 4->1 backward commit")
	_assert_true(float(hop_back["end_scroll"]) < float(hop_back["scroll_before"]),
		"the 4->1 glide runs leftwards from the old anchor")

	# Waypoint 1 faces the battle outpost: mid-flight the scroll sits far ahead of
	# the new anchor, so the cue would stay lit for the whole backward glide.
	_assert_eq(int(hop_back["highlight_frames"]), 0,
		"the 4->1 glide never lights the enemy cue mid-flight")
	var back_home := glide_stage.stage_state()
	_assert_true(bool(back_home["encounter_hostile"]), "the 4->1 commit faces the battle outpost again")
	_assert_false(bool(back_home["encounter_highlight"]), "the landed 4->1 anchor stays dark until approached")
	_assert_true(is_equal_approx(float(back_home["encounter_remaining"]),
		DungeonStage.ENCOUNTER_TRIGGER_DISTANCE),
		"the 4->1 anchor re-arms the full trigger distance")
	for _i in range(2):
		glide_stage.step_direction(1)
	_assert_true(bool(glide_stage.stage_state()["encounter_highlight"]),
		"two steps off the landed anchor light the cue again")

	# Per-layer evidence: thousands of audited frames, many recycles both ways.
	for kind in rigs:
		var layer := audit[kind] as Dictionary
		var layer_hops := hop_audit[kind] as Dictionary
		var frames := int(layer["frames"]) + int(layer_hops["frames"])
		var recycles := int(layer["recycles"]) + int(layer_hops["recycles"])
		var left := int(layer["left"]) + int(layer_hops["left"])
		var right := int(layer["right"]) + int(layer_hops["right"])
		_assert_true(frames >= 500, "%s layer was audited over %d frames" % [str(kind), frames])
		_assert_true(recycles >= 5, "%s layer recycled %d tiles across the sweep" % [str(kind), recycles])
		_assert_true(left > 0, "%s layer also recycled while walking back (%d)" % [str(kind), left])
		_assert_true(right > 0, "%s layer also recycled while walking on (%d)" % [str(kind), right])
		var violations := (layer["violations"] as Array) + (layer_hops["violations"] as Array)
		_assert_true(violations.is_empty(),
			"%s layer never re-textured on screen or opened a hole: %s"
				% [str(kind), str(violations)])

	# Ground tiles rise above the foot line so units sink into the band (V4-45).
	var ground := rigs[&"ground"] as Control
	var baseline := float(stage.stage_state()["party_baseline_y"])
	for tile in _rig_tiles(ground):
		var expected_y: float = (baseline - DungeonStage.GROUND_FOOT_SINK * stage.size.y) \
			/ (1.0 - DungeonStage.GROUND_FOOT_SINK)
		_assert_true(is_equal_approx(tile.position.y, expected_y),
			"ground tile %s tops out above the party baseline" % str(tile.name))
		_assert_true(tile.position.y + tile.size.y >= stage.size.y - 0.01,
			"ground tile %s reaches the bottom edge of the stage" % str(tile.name))
		var sink_depth: float = (baseline - tile.position.y) / tile.size.y
		_assert_true(absf(sink_depth - DungeonStage.GROUND_FOOT_SINK) < 0.01,
			"ground tile %s sinks the party %.0f%% into the band" % [str(tile.name), DungeonStage.GROUND_FOOT_SINK * 100.0])

	# Mid tiles carry the plate their slot resolves to.
	var mid := rigs[&"mid"] as Control
	for tile in _rig_tiles(mid):
		var slot := int(tile.get_meta("world_slot", SLOT_SENTINEL))
		if slot == SLOT_SENTINEL:
			continue
		_assert_eq(str(tile.get_meta("plate_key", "")), str(stage.call("_plate_key_for_slot", slot)),
			"mid tile %s keeps slot->plate purity at long range" % str(tile.name))

	# The strip repeats: slots one whole period apart painted the very same plate.
	var period := (stage.stage_state()["strip_keys"] as Array).size()
	var mid_samples := samples[&"mid"] as Dictionary
	var period_pairs := 0
	for sampled in mid_samples:
		var slot := int(sampled)
		var twin := slot + period
		if not mid_samples.has(twin):
			continue
		period_pairs += 1
		var plate := mid_samples[slot] as Texture2D
		_assert_eq(plate, mid_samples[twin] as Texture2D,
			"mid slot %d replay slot %d paints the same plate" % [slot, twin])
		_assert_true(plate == stage.call("_plate_texture", str(stage.call("_plate_key_for_slot", slot))),
			"mid slot %d paints the plate its slot resolves to" % slot)
	_assert_true(period_pairs >= 1,
		"the sweep crossed a whole plate period (%d pairs, period %d)" % [period_pairs, period])
	_assert_true(mid_samples.size() >= period,
		"the sweep sampled %d mid slots, a whole period at least" % mid_samples.size())

	# Far and ground layers paint one slot-independent plate by construction.
	for kind in [&"far", &"ground"]:
		var bucket := samples[kind] as Dictionary
		var unique: Array = []
		for sampled in bucket:
			var plate := bucket[sampled] as Texture2D
			if not unique.has(plate):
				unique.append(plate)
		_assert_eq(unique.size(), 1, "%s layer paints a single slot-independent plate" % str(kind))

	stage.queue_free()
	hop_stage.queue_free()
	glide_stage.queue_free()
	await process_frame

	# Runs last: the engine dispatch below reaches every node still in the tree.
	await _test_glide_focus(session)


## ---------- 8. degenerate routes and sizes ----------


func _test_degenerate_routes() -> void:
	var session := GameSession.new()
	var stage := _make_stage(STAGE_SIZE)

	var single: Array[Dictionary] = [{"kind": &"battle", "label": "独行遭遇", "bg_key": "bg_cave"}]
	stage.setup([] as Array, single, 0, "")
	var empty_state := stage.stage_state()
	_assert_eq(int(empty_state["party_count"]), 0, "an empty roster renders no party sprites")
	_assert_eq(_party_sprite_count(stage), 0, "an empty roster leaves PartyStageRig empty")
	_assert_eq(int(empty_state["waypoint_index"]), 0, "a single-node route still anchors on node 0")
	_assert_eq(int(empty_state["next_node_index"]), -1, "the last node has no forward node")
	_assert_false(bool(empty_state["encounter_hostile"]), "the last node has no hostile encounter ahead")
	_assert_false(bool(empty_state["encounter_highlight"]), "the last node never highlights")
	_assert_true(_state_scroll_valid(empty_state), "a single-node route reports a valid scroll window")
	var group := stage.find_child("EncounterGroup", true, false) as Control
	_assert_true(group != null and not group.visible, "a missing forward node hides the silhouette group")
	var hint := stage.find_child("EncounterHint", true, false) as Label
	_assert_true(hint != null, "the badge label survives an empty cue")
	if hint != null:
		_assert_eq(hint.text, "", "an empty encounter text clears the badge")
	_assert_eq((empty_state["party_foot_positions"] as Array).size(), 0, "an empty roster reports no foot points")
	_assert_eq(int(empty_state["dust_active"]), 0, "an empty roster has no foot dust")

	var short_day_before := _current_cycle_day()
	var short_scroll := float(empty_state["scroll_x"])
	for _i in range(10):
		stage.step_direction(1)
	_assert_true(float(stage.stage_state()["scroll_x"]) > short_scroll, "a single-node route still walks the scroll")
	_assert_true(_state_scroll_valid(stage.stage_state()), "a single-node route never leaves its bounds")
	_assert_eq(_current_cycle_day(), short_day_before, "short routes leave the cycle day alone")

	var mixed: Array = [{"id": &""}, {"id": &"hero_1", "name": "凯"}, {"role": &"striker"}, "not_a_dictionary"]
	stage.setup(mixed, single, 0, "雾中敌影")
	var mixed_state := stage.stage_state()
	_assert_eq(int(mixed_state["party_count"]), 1, "roster entries without an id are skipped")
	_assert_eq(_party_sprite_count(stage), 1, "only the identified hero gets a standing sprite")
	_assert_eq(str(mixed_state["encounter_text"]), "雾中敌影", "the supplied cue survives a malformed roster")
	_assert_true(_state_scroll_valid(mixed_state), "a malformed roster keeps a valid scroll window")
	if hint != null:
		_assert_eq(hint.text, "雾中敌影", "a malformed roster still shows the cue")
	var bounds := Rect2(Vector2.ZERO, STAGE_SIZE)
	var party := stage.find_child("PartyStageRig", true, false) as Control
	if party != null:
		for child in party.get_children():
			var sprite := child as PixelUnitSprite
			if sprite == null:
				continue
			_assert_true(_rect_inside(Rect2(sprite.position, sprite.size), bounds),
				"malformed-roster sprite %s stays inside the stage" % str(sprite.name))
			_assert_true(is_equal_approx(sprite.position.y + DungeonStage.foot_local().y,
				float(mixed_state["party_baseline_y"])), "malformed-roster sprite keeps the shared baseline")

	# Out-of-range current_node must clamp onto the route.
	stage.refresh_stage(session.roster, session.dungeon_nodes, 99, "越界节点")
	var overflow_state := stage.stage_state()
	_assert_eq(int(overflow_state["waypoint_index"]), session.dungeon_nodes.size() - 1,
		"an out-of-range current_node clamps onto the last node")
	_assert_eq(int(overflow_state["next_node_index"]), -1, "an out-of-range node leaves no forward node")
	_assert_true(_state_scroll_valid(overflow_state), "an out-of-range node keeps a valid scroll window")
	_assert_true(float(overflow_state["scroll_x"]) <= float(overflow_state["scroll_max"]) + 0.01,
		"an out-of-range node respects the scroll maximum")

	# An empty route is legal and stays bound to zero.
	var no_nodes: Array[Dictionary] = []
	stage.setup(session.roster, no_nodes, 0, "")
	var no_node_state := stage.stage_state()
	_assert_eq(int(no_node_state["node_count"]), 0, "an empty route reports zero nodes")
	_assert_eq(int(no_node_state["next_node_index"]), -1, "an empty route has no forward node")
	_assert_true(_state_scroll_valid(no_node_state), "an empty route keeps a valid scroll window")
	_assert_true(float(no_node_state["scroll_x"]) == 0.0, "an empty route parks the scroll at zero")

	stage.queue_free()
	await process_frame

	# Small stage: nothing may overflow the stage rect at 360x180.
	var small := _make_stage(SMALL_SIZE)
	small.setup(session.roster, session.dungeon_nodes, 2, "哥布林")
	var small_bounds := Rect2(Vector2.ZERO, SMALL_SIZE)
	var small_state := small.stage_state()
	_assert_true(_state_scroll_valid(small_state), "a 360x180 stage reports a valid scroll window")
	_assert_true(float(small_state["party_baseline_y"]) >= DungeonStage.foot_local().y + 2.0,
		"a 360x180 stage keeps the baseline below the foot contact")
	_assert_true(float(small_state["party_baseline_y"]) <= SMALL_SIZE.y - 22.0 + 0.01,
		"a 360x180 stage keeps headroom for the sprites")
	_assert_true(is_equal_approx(float(small_state["scroll_x"]), float(small_state["scroll_rest"])),
		"a 360x180 stage anchors on the node")
	_assert_eq(int(small_state["party_count"]), _valid_roster_count(session.roster),
		"a 360x180 stage still renders the whole party")
	var small_party := small.find_child("PartyStageRig", true, false) as Control
	_assert_true(small_party != null, "a 360x180 stage owns the party rig")
	if small_party != null:
		for child in small_party.get_children():
			var sprite := child as PixelUnitSprite
			if sprite == null:
				continue
			_assert_true(_rect_inside(Rect2(sprite.position, sprite.size), small_bounds),
				"small-stage sprite %s stays inside the 360x180 rect" % str(sprite.name))
	var small_badge := small.find_child("EncounterBadge", true, false) as Control
	_assert_true(small_badge != null, "a 360x180 stage owns the encounter badge")
	if small_badge != null:
		_assert_true(_rect_inside(Rect2(small_badge.position, small_badge.size), small_bounds),
			"the badge stays inside the 360x180 stage rect")
		_assert_true(small_badge.size.x <= minf(300.0, SMALL_SIZE.x * 0.32) + 0.5,
			"the badge honours the width cap on a small stage")
		var small_hint := small.find_child("EncounterHint", true, false) as Control
		_assert_true(small_hint != null, "the 360x180 badge owns its label")
		if small_hint != null:
			_assert_true(_rect_encloses(small.get_global_rect(), small_hint.get_global_rect()),
				"the 360x180 label stays inside the stage frame")
			_assert_true(_rect_encloses(small_badge.get_global_rect(), small_hint.get_global_rect()),
				"the 360x180 label stays inside its badge frame")
	var small_group := small.find_child("EncounterGroup", true, false) as Control
	if small_group != null:
		_assert_true(_rect_inside(Rect2(small_group.position, small_group.size), small_bounds),
			"the silhouette group stays inside the 360x180 stage rect")
	var small_dust := small.find_child("FootDustLayer", true, false) as Control
	_assert_true(small_dust != null, "a 360x180 stage owns the dust layer")
	if small_dust != null:
		_assert_true(_rect_inside(Rect2(small_dust.position, small_dust.size), small_bounds),
			"the dust layer covers exactly the small stage rect")
	for _i in range(12):
		small.step_direction(1)
	_assert_true(_state_scroll_valid(small.stage_state()), "small-stage walking respects the scroll window")
	if small_party != null:
		for child in small_party.get_children():
			var sprite := child as PixelUnitSprite
			if sprite == null:
				continue
			_assert_true(_rect_inside(Rect2(sprite.position, sprite.size), small_bounds),
				"small-stage sprite %s stays inside after walking" % str(sprite.name))
	for _i in range(12):
		small.step_direction(-1)
	_assert_true(_state_scroll_valid(small.stage_state()), "small-stage back-walking respects the scroll window")
	small.queue_free()
	await process_frame

	# Tiny stage: the sprite art is taller than the stage, so the root clip hides
	# the overflow, but every foot anchor still lands on the reported baseline.
	var tiny := _make_stage(TINY_SIZE)
	tiny.setup(session.roster, session.dungeon_nodes, 2, "哥布林")
	var tiny_state := tiny.stage_state()
	_assert_true(_state_scroll_valid(tiny_state), "a 240x120 stage reports a valid scroll window")
	var tiny_feet := tiny_state["party_foot_positions"] as Array
	_assert_eq(tiny_feet.size(), _valid_roster_count(session.roster),
		"a 240x120 stage still anchors every party sprite")
	for foot in tiny_feet:
		_assert_true(is_equal_approx((foot as Vector2).y, float(tiny_state["party_baseline_y"])),
			"a 240x120 stage keeps the drawn foot exactly on the reported baseline")
	var tiny_party := tiny.find_child("PartyStageRig", true, false) as Control
	_assert_true(tiny_party != null, "a 240x120 stage owns the party rig")
	if tiny_party != null:
		for child in tiny_party.get_children():
			var sprite := child as PixelUnitSprite
			if sprite == null:
				continue
			_assert_true(sprite.position.y >= -0.01,
				"tiny-stage sprite %s is never pushed above the stage top" % str(sprite.name))
			_assert_true(is_equal_approx(sprite.position.y,
				float(tiny_state["party_baseline_y"]) - DungeonStage.foot_local().y),
				"tiny-stage sprite %s sits a foot-strike above the baseline" % str(sprite.name))
	var tiny_badge := tiny.find_child("EncounterBadge", true, false) as Control
	_assert_true(tiny_badge != null, "a 240x120 stage owns the encounter badge")
	if tiny_badge != null:
		var tiny_hint := tiny.find_child("EncounterHint", true, false) as Control
		_assert_true(_rect_encloses(tiny.get_global_rect(), tiny_badge.get_global_rect()),
			"the 240x120 badge stays inside the stage frame")
		if tiny_hint != null:
			_assert_true(_rect_encloses(tiny.get_global_rect(), tiny_hint.get_global_rect()),
				"the 240x120 label stays inside the stage frame")
			_assert_true(_rect_encloses(tiny_badge.get_global_rect(), tiny_hint.get_global_rect()),
				"the 240x120 label stays inside its badge frame")
	tiny.queue_free()
	await process_frame


## ---------- 9. endpoint clamping ----------


func _test_endpoint_clamp() -> void:
	var session := GameSession.new()
	session.set_supplies(6)
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 0, "雾林边缘")
	var day_before := _current_cycle_day()
	var supplies_before := session.get_supplies()
	var node_before := session.current_node
	var start_state := stage.stage_state()
	_assert_true(_state_scroll_valid(start_state), "the route start reports a valid scroll window")
	_assert_true(float(start_state["scroll_rest"]) > 0.0, "waypoint 0 rests away from the world origin")
	_assert_true(is_equal_approx(float(start_state["scroll_x"]),
		clampf(float(start_state["scroll_rest"]), float(start_state["scroll_min"]), float(start_state["scroll_max"]))),
		"waypoint 0 anchors on its own camera rest")

	for _i in range(24):
		stage.step_direction(-1)
	var clamped_left := stage.stage_state()
	_assert_true(is_equal_approx(float(clamped_left["scroll_x"]), float(clamped_left["scroll_min"])),
		"repeated ← clamps at the scroll minimum")
	for _i in range(24):
		stage.step_direction(-1)
	_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), float(clamped_left["scroll_x"])),
		"clamped ← stays pinned at the same bound")
	_assert_true(_state_scroll_valid(stage.stage_state()), "clamped ← keeps a valid scroll window")
	_assert_eq(int(stage.stage_state()["waypoint_index"]), 0, "clamped ← never moves the waypoint")
	_assert_eq(int(stage.stage_state()["party_facing"]), -1, "clamped ← still faces the party left")
	_assert_eq(session.current_node, node_before, "clamped ← never advances the route")
	_assert_eq(session.get_supplies(), supplies_before, "clamped ← never spends supplies")
	_assert_eq(_current_cycle_day(), day_before, "clamped ← never advances the day")

	for _i in range(24):
		stage.step_direction(1)
	var clamped_right := stage.stage_state()
	_assert_true(is_equal_approx(float(clamped_right["scroll_x"]), float(clamped_right["scroll_max"])),
		"repeated → clamps at the scroll maximum")
	for _i in range(24):
		stage.step_direction(1)
	_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), float(clamped_right["scroll_x"])),
		"clamped → stays pinned at the same bound")
	_assert_true(_state_scroll_valid(stage.stage_state()), "clamped → keeps a valid scroll window")
	_assert_eq(int(stage.stage_state()["party_facing"]), 1, "clamped → keeps the rightward facing")
	_assert_eq(int(stage.stage_state()["waypoint_index"]), 0, "clamped → never moves the waypoint")
	_assert_eq(session.current_node, node_before, "clamped → never advances the route")
	_assert_eq(session.get_supplies(), supplies_before, "clamped → never spends supplies")
	_assert_eq(_current_cycle_day(), day_before, "clamped → never advances the day")
	_assert_true(float(clamped_right["scroll_max"]) >= float(clamped_right["scroll_min"]),
		"the clamped window never inverts its bounds")
	_assert_true(float(clamped_right["scroll_x"]) <= float(clamped_right["scroll_max"]) + 0.01,
		"the clamped scroll stays inside the maximum")
	_assert_false(bool(clamped_right["animating"]), "clamped walking cancels the waypoint animation")

	stage.queue_free()


## ---------- 9b. V4-48 world-edge walking + map-change curtain ----------


## At the world ends the scroll pins but the party keeps walking across the
## screen (edge drift), rewinds before the camera unclamps, and mid-map soft
## bounds keep their hard stop. `transition_to_waypoint` fades out, jumps the
## scroll behind the veil, and fades back in.
func _test_edge_walk_and_transition() -> void:
	var session := GameSession.new()
	session.set_supplies(6)
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 0, "雾林边缘")

	# --- world start: pin the scroll, then keep walking left on-screen ---
	for _i in range(40):
		stage.step_direction(-1)
		if is_equal_approx(float(stage.stage_state()["scroll_x"]), 0.0):
			break
	var pinned := stage.stage_state()
	_assert_true(is_equal_approx(float(pinned["scroll_x"]), 0.0), "world start pins the scroll at 0")
	var foot_pinned: Vector2 = pinned["party_foot_positions"][0]
	for _i in range(6):
		stage.step_direction(-1)
	var drifted := stage.stage_state()
	_assert_true(is_equal_approx(float(drifted["scroll_x"]), 0.0), "edge ← never unclamps the scroll")
	_assert_true(float(drifted["edge_drift"]) < -10.0, "edge ← accumulates screen-space drift")
	var foot_drifted: Vector2 = drifted["party_foot_positions"][0]
	_assert_true(foot_drifted.x < foot_pinned.x - 100.0, "edge ← keeps moving the party across the screen")
	_assert_true(foot_drifted.x >= 80.0, "edge ← never walks the party off-screen")

	# --- walking back rewinds the drift before the camera unclamps ---
	stage.step_direction(1)
	var rewound := stage.stage_state()
	_assert_true(is_equal_approx(float(rewound["scroll_x"]), 0.0), "edge → unwinds drift before the camera moves")
	_assert_true(float(rewound["party_foot_positions"][0].x) > foot_drifted.x, "edge → walks the party back toward the lane")
	for _i in range(12):
		stage.step_direction(1)
	_assert_true(float(stage.stage_state()["scroll_x"]) > 0.0, "the camera unclamps once the edge drift is spent")

	# --- mid-map soft bound keeps the hard stop ---
	stage.move_to_waypoint(1, true)
	for _i in range(40):
		stage.step_direction(-1)
	var mid_pinned := stage.stage_state()
	_assert_true(float(mid_pinned["scroll_x"]) > 0.0, "mid-map backward bound sits away from the world origin")
	_assert_true(is_equal_approx(float(mid_pinned["scroll_x"]), float(mid_pinned["scroll_min"])),
		"mid-map ← pins at the soft bound")
	var mid_foot: Vector2 = mid_pinned["party_foot_positions"][0]
	for _i in range(4):
		stage.step_direction(-1)
	var mid_extra := stage.stage_state()
	_assert_true(is_equal_approx(float(mid_extra["party_foot_positions"][0].x), mid_foot.x),
		"mid-map soft bounds stop hard (no edge drift)")

	# --- auto map-change curtain ---
	stage.move_to_waypoint(1, true)
	stage.transition_to_waypoint(2)
	var opened := stage.stage_state()
	_assert_true(bool(opened["transitioning"]), "transition_to_waypoint raises the curtain")
	_assert_true(float(opened["fade_alpha"]) < 1.0, "the curtain starts transparent")
	var scroll_before := float(opened["scroll_x"])
	stage.advance_transition(0.2)
	var midfade := stage.stage_state()
	_assert_true(bool(midfade["transitioning"]), "mid-fade the curtain stays up")
	_assert_true(is_equal_approx(float(midfade["scroll_x"]), scroll_before), "the scroll never moves during fade-out")
	stage.step_direction(1)
	_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), scroll_before),
		"the curtain consumes walk presses without moving the scroll")
	stage.advance_transition(0.2)
	var jumped := stage.stage_state()
	_assert_true(bool(jumped["transitioning"]), "fade-in keeps the curtain state")
	_assert_true(float(jumped["scroll_x"]) > scroll_before, "the veil drop re-anchors onto the next waypoint")
	_assert_eq(int(jumped["waypoint_index"]), 2, "the curtain jump lands on the target waypoint")
	_assert_true(is_equal_approx(float(jumped["scroll_x"]), float(jumped["scroll_rest"])),
		"the curtain jump parks the camera on the new anchor rest")
	_assert_eq(String(jumped["party_state"]), "idle", "the party re-enters idle behind the veil")
	_assert_true(float(jumped["fade_alpha"]) > 0.0, "fade-in starts from the black veil")
	stage.advance_transition(0.5)
	var done := stage.stage_state()
	_assert_false(bool(done["transitioning"]), "the curtain clears after fade-in")
	_assert_true(is_equal_approx(float(done["fade_alpha"]), 0.0), "fade-in ends transparent")
	_assert_true(is_equal_approx(float(done["edge_drift"]), 0.0), "the curtain jump resets edge drift")

	stage.queue_free()


## ---------- 9c. V4-50 non-hostile forward node arrival ----------


## Walking right must always lead somewhere. A hostile next node keeps its early
## 200px ambush point; any other forward node (camp / treasure / shrine / exit /
## crossroad) is reached at the far end of the roam window and fires the regular
## advance cue there instead of leaving the party at an invisible dead stop. The
## last node has no forward node, so its window runs into the world edge and the
## V4-48 edge drift takes over without firing a cue.
func _test_non_hostile_walk_arrival() -> void:
	var session := GameSession.new()
	session.set_route(&"standard_patrol", true)
	var stage := _make_stage(STAGE_SIZE)
	var fired: Array[int] = []
	stage.encounter_reached.connect(func(node_index: int) -> void: fired.append(node_index))

	# Node 0 (corridor battle) -> next node 1 is the camp (non-hostile).
	stage.setup(session.roster, session.dungeon_nodes, 0, "营火·休整")
	var start := stage.stage_state()
	_assert_false(bool(start["encounter_hostile"]), "a camp ahead is not a hostile encounter")
	_assert_true(is_equal_approx(float(start["scroll_max"]) - float(start["scroll_rest"]), DungeonStage.WALK_RANGE),
		"a non-hostile forward node keeps the full walk range ahead")
	_assert_true(fired.is_empty(), "a non-hostile anchor emits no arrival cue before walking")

	# Walk right: nothing fires until the far end of the roam window.
	var fired_forward := -1.0
	for _i in range(40):
		stage.step_direction(1)
		if not fired.is_empty():
			fired_forward = float(stage.stage_state()["scroll_x"]) - float(start["scroll_rest"])
			break
	_assert_eq(fired, [1] as Array[int], "walking to the end of the roam window fires the camp node")
	_assert_true(absf(fired_forward - DungeonStage.WALK_RANGE) < 1.0,
		"the camp arrival cue fires only at the end of the walk range")
	var at_wall := stage.stage_state()
	_assert_true(is_equal_approx(float(at_wall["scroll_x"]), float(at_wall["scroll_max"])),
		"the arrival sits on the forward window edge")
	_assert_true(is_equal_approx(float(at_wall["edge_drift"]), 0.0),
		"a mid-map arrival never drifts off the walk window")
	for _i in range(6):
		stage.step_direction(1)
	_assert_eq(fired.size(), 1, "the arrival cue latches while the party stays at the window edge")

	# Backing off past half the window re-arms the cue; walking in fires again.
	for _i in range(60):
		stage.step_direction(-1)
	for _i in range(60):
		stage.step_direction(1)
		if fired.size() >= 2:
			break
	_assert_eq(fired, [1, 1] as Array[int], "backing off and walking in again re-fires the camp arrival")

	# Held-key scroll (no _process) reaches and fires the same arrival point.
	fired.clear()
	stage.setup(session.roster, session.dungeon_nodes, 0, "营火·休整")
	var held_fired := false
	for _i in range(20):
		stage.advance_directional_scroll(1, 0.2)
		if not fired.is_empty():
			held_fired = true
			break
	_assert_true(held_fired and fired == ([1] as Array[int]), "held-key walking fires the camp arrival too")

	# Hostile nodes keep the early 200px ambush point.
	stage.refresh_stage(session.roster, session.dungeon_nodes, 1, "哨所·守卫")
	var hostile_window := stage.stage_state()
	_assert_true(bool(hostile_window["encounter_hostile"]), "node 2 ahead is hostile")
	_assert_true(is_equal_approx(float(hostile_window["scroll_max"]) - float(hostile_window["scroll_rest"]),
		DungeonStage.ENCOUNTER_TRIGGER_DISTANCE), "a hostile forward node keeps the 200px ambush point")

	# The last node has no forward node: the window runs into the world edge and
	# the party keeps walking on-screen (V4-48 edge drift) without any cue.
	fired.clear()
	stage.refresh_stage(session.roster, session.dungeon_nodes, session.dungeon_nodes.size() - 1, "")
	_assert_eq(int(stage.stage_state()["next_node_index"]), -1, "the last node has no forward node")
	for _i in range(40):
		stage.step_direction(1)
	var last_edge := stage.stage_state()
	_assert_true(fired.is_empty(), "the last node never fires a forward arrival cue")
	_assert_true(float(last_edge["edge_drift"]) > 10.0, "the last node drifts the party on-screen at the world edge")
	_assert_true(is_equal_approx(float(last_edge["scroll_x"]), float(last_edge["scroll_max"])),
		"the last-node walk pins the scroll on the world edge")

	stage.queue_free()


## ---------- 10. camera rest spacing across route shapes ----------


## Every route length rests one spacing apart, on its own target, inside its
## window: `_world_scroll_max()` reaches one full walk range past the last node
## rest, so the clamp keeps that node's camera rest (and the one before it)
## intact.
func _test_scroll_rest_spacing() -> void:
	var sessions: Array[GameSession] = []
	var default_session := GameSession.new()
	sessions.append(default_session)
	var twin_session := GameSession.new()
	twin_session.set_route(&"twin_city_road", true)
	sessions.append(twin_session)
	var spliced_session := GameSession.new()
	spliced_session.set_route(&"twin_city_road", true)
	spliced_session.expedition_active = true
	spliced_session.current_node = 2
	var spliced_ok := spliced_session.apply_side_branch_splice()
	_assert_true(spliced_ok and spliced_session.dungeon_nodes.size() == 8,
		"twin_city_road splices to 8 nodes for the spacing probe")
	sessions.append(spliced_session)
	var stage := _make_stage(STAGE_SIZE)
	for session in sessions:
		var route_name := String(session.route_id)
		var node_count := session.dungeon_nodes.size()
		stage.setup(session.roster, session.dungeon_nodes, 0, "")
		var rests: Array[float] = []
		for index in range(node_count):
			stage.move_to_waypoint(index, true)
			var state := stage.stage_state()
			rests.append(float(state["scroll_rest"]))
			_assert_true(absf(float(state["scroll_rest"]) - float(state["target_scroll_x"])) < 0.01,
				"route %s node %d rests exactly on its own target" % [route_name, index])
			_assert_true(float(state["scroll_min"]) <= float(state["scroll_rest"]) + 0.01
					and float(state["scroll_rest"]) <= float(state["scroll_max"]) + 0.01,
				"route %s node %d rest stays inside the scroll window" % [route_name, index])
		for index in range(1, rests.size()):
			_assert_true(absf((rests[index] - rests[index - 1]) - DungeonStage.NODE_SPACING) < 0.01,
				"route %s rest step %d->%d equals one NODE_SPACING" % [route_name, index - 1, index])
	stage.queue_free()


## ---------- 11. resize during a waypoint glide ----------


## Entering a crossroad toggles the side rows, which changes the stage height
## while the party is still gliding in. That glide has to finish: no snap onto
## the rest, no cancelled animation, exact landing.
func _test_resize_during_glide_keeps_motion() -> void:
	var session := GameSession.new()
	session.set_route(&"twin_city_road", true)
	var stage := _make_stage(STAGE_SIZE)
	stage.setup(session.roster, session.dungeon_nodes, 1, "岔路空地")
	var start := float(stage.stage_state()["scroll_x"])
	stage.move_to_waypoint(2, false)
	var launched := stage.stage_state()
	_assert_true(bool(launched["animating"]), "move_to_waypoint launches a non-immediate glide")
	var target := float(launched["target_scroll_x"])
	_assert_true(absf(target - start) > DungeonStage.NODE_SPACING * 0.5,
		"the crossroad glide spans most of one NODE_SPACING")
	stage.advance_scroll(0.1)
	var mid := stage.stage_state()
	_assert_true(bool(mid["animating"]), "the glide is still running mid-flight")
	_assert_true(absf(float(mid["scroll_x"]) - start) > 0.5, "the glide left its start point")
	_assert_true(absf(float(mid["scroll_x"]) - target) > 0.5, "the glide has not reached its target yet")

	# A height-only resize keeps the node rest where it was, so the landing can
	# be compared against the target and the recomputed rest alike.
	stage.size = Vector2(STAGE_SIZE.x, 260.0)
	var resized := stage.stage_state()
	_assert_true(bool(resized["animating"]), "a mid-glide resize leaves the glide running")
	_assert_true(absf(float(resized["scroll_x"]) - float(mid["scroll_x"])) < 0.001,
		"a mid-glide resize never snaps the scroll")
	_assert_true(absf(float(resized["scroll_x"]) - float(resized["scroll_rest"])) > 0.5,
		"the resized stage still sits short of the new rest")
	_assert_true(absf(float(resized["scroll_rest"]) - float(mid["scroll_rest"])) < 0.01,
		"the height-only resize keeps the node rest unchanged")

	# The text-only refresh a mid-glide map handler performs is equally harmless.
	stage.set_encounter_text("岔路空地·已开放")
	var after_text := stage.stage_state()
	_assert_true(bool(after_text["animating"]), "set_encounter_text leaves the glide running")
	_assert_true(absf(float(after_text["scroll_x"]) - float(resized["scroll_x"])) < 0.001,
		"set_encounter_text never moves the scroll")
	_assert_eq(str(after_text["encounter_text"]), "岔路空地·已开放", "set_encounter_text updates the cue text")

	var frames := 0
	while bool(stage.stage_state()["animating"]) and frames < 200:
		stage.advance_scroll(0.05)
		frames += 1
	var landed := stage.stage_state()
	_assert_false(bool(landed["animating"]), "the resized glide settles")
	_assert_true(frames > 0 and frames < 200, "the resized glide took a finite number of frames")
	_assert_eq(int(landed["waypoint_index"]), 2, "the glide lands on the committed waypoint")
	_assert_true(absf(float(landed["scroll_x"]) - float(landed["target_scroll_x"])) < 0.01,
		"the resized glide lands exactly on its own target")
	_assert_true(absf(float(landed["scroll_x"]) - float(landed["scroll_rest"])) < 0.01,
		"the resized glide lands on the node rest")
	_assert_true(float(landed["scroll_x"]) >= float(landed["scroll_min"]) - 0.01
			and float(landed["scroll_x"]) <= float(landed["scroll_max"]) + 0.01,
		"the landed scroll stays inside the resized window")
	stage.queue_free()


## ---------- 12. encounter silhouette roster ----------


## The three cue slots read as the next encounter's real line-up: two tanks in
## the shield outpost, a pair of slingers on the crag path, the cult's casters,
## the patrol's brute, and only the legacy fallbacks for a boss or a calm node.
func _test_encounter_silhouette_roster() -> void:
	var session := GameSession.new()
	var stage := _make_stage(STAGE_SIZE)
	var cases: Array[Dictionary] = [
		{
			"eid": "shield_outpost",
			"frames": ["goblin_shield.png", "goblin_shield.png", "goblin_slinger.png"],
		},
		{
			"eid": "crag_skirmishers",
			"frames": ["goblin_slinger.png", "goblin.png", "goblin_slinger.png"],
		},
		{
			"eid": "abyss_cult",
			"frames": ["goblin_shield.png", "goblin_warlock.png", "goblin_warlock.png"],
		},
		{
			"eid": "goblin_patrol",
			"frames": ["goblin.png", "goblin_shield.png", "goblin_brute.png"],
		},
	]
	var group := stage.find_child("EncounterGroup", true, false) as Control
	_assert_true(group != null, "stage owns an EncounterGroup for the roster probe")
	if group != null:
		_assert_eq(group.get_child_count(), ENEMY_NAMES.size(),
			"the encounter cue keeps exactly three named silhouette slots")
	for entry in cases:
		var eid := str(entry["eid"])
		var expected := entry["frames"] as Array
		var nodes: Array[Dictionary] = [
			{"kind": &"camp", "label": "战前营地", "bg_key": "bg_forest_1"},
			{"kind": &"battle", "label": "林间遭遇", "bg_key": "bg_forest_2", "encounter_id": eid},
			{"kind": &"treasure", "label": "密室", "bg_key": "bg_ruins_2"},
		]
		stage.refresh_stage(session.roster, nodes, 0, "前方遇敌")
		var state := stage.stage_state()
		_assert_true(bool(state["encounter_hostile"]), "%s ahead reports a hostile encounter" % eid)
		_assert_eq(int(state["next_node_index"]), 1, "%s cue points at the battle node" % eid)
		for slot in range(ENEMY_NAMES.size()):
			var rect := stage.find_child(ENEMY_NAMES[slot], true, false) as TextureRect
			_assert_true(rect != null and rect.visible, "%s slot %d stays visible" % [eid, slot])
			if rect == null:
				continue
			var atlas := rect.texture as AtlasTexture
			_assert_true(atlas != null, "%s slot %d keeps the cropped enemy frame" % [eid, slot])
			if atlas == null or atlas.atlas == null:
				_assert_eq("", str(expected[slot]), "%s slot %d paints %s" % [eid, slot, str(expected[slot])])
				continue
			_assert_eq(atlas.atlas.resource_path.get_file(), str(expected[slot]),
				"%s slot %d paints %s" % [eid, slot, str(expected[slot])])
		for enemy_name in ENEMY_NAMES:
			var rect := stage.find_child(enemy_name, true, false) as TextureRect
			if rect != null:
				_assert_eq(rect.modulate, Color(0.14, 0.20, 0.24, 0.92),
					"%s %s starts on the dark ON tint" % [eid, enemy_name])
		stage.step_direction(1)
		stage.step_direction(1)
		var lit := stage.stage_state()
		_assert_true(bool(lit["encounter_highlight"]), "%s reaches the highlight band" % eid)
		for enemy_name in ENEMY_NAMES:
			var rect := stage.find_child(enemy_name, true, false) as TextureRect
			if rect != null:
				_assert_eq(rect.modulate, Color(0.95, 0.62, 0.22, 1.0),
					"%s %s highlights with the whole group" % [eid, enemy_name])

	# Boss: no encounter id, so the warden keeps the legacy minion pair.
	var boss_nodes: Array[Dictionary] = [
		{"kind": &"camp", "label": "战前营地", "bg_key": "bg_forest_1"},
		{"kind": &"boss", "label": "终末守望者", "bg_key": "bg_cave_2"},
	]
	stage.refresh_stage(session.roster, boss_nodes, 0, "战前·恢复点")
	var boss_frames: Array[String] = ["boss_warden.png", "goblin_slinger.png", "goblin_shield.png"]
	for slot in range(ENEMY_NAMES.size()):
		var rect := stage.find_child(ENEMY_NAMES[slot], true, false) as TextureRect
		if rect == null:
			_assert_eq("missing", str(boss_frames[slot]), "boss slot %d is reachable" % slot)
			continue
		var atlas := rect.texture as AtlasTexture
		if atlas == null or atlas.atlas == null:
			_assert_eq("", str(boss_frames[slot]), "boss slot %d paints %s" % [slot, str(boss_frames[slot])])
			continue
		_assert_eq(atlas.atlas.resource_path.get_file(), str(boss_frames[slot]),
			"boss slot %d paints %s" % [slot, str(boss_frames[slot])])

	# Calm node: baseline goblin art, all three slots on the fog outline.
	var calm_nodes: Array[Dictionary] = [
		{"kind": &"camp", "label": "营地", "bg_key": "bg_forest_1"},
		{"kind": &"treasure", "label": "密室", "bg_key": "bg_ruins_2"},
	]
	stage.refresh_stage(session.roster, calm_nodes, 0, "")
	var calm_state := stage.stage_state()
	_assert_false(bool(calm_state["encounter_hostile"]), "a treasure node ahead reports no hostile encounter")
	var calm_main := stage.find_child("EncounterSilhouette", true, false) as TextureRect
	_assert_true(calm_main != null and calm_main.texture is AtlasTexture, "the calm cue keeps an enemy frame")
	if calm_main != null and calm_main.texture is AtlasTexture:
		_assert_eq((calm_main.texture as AtlasTexture).atlas.resource_path.get_file(), "goblin.png",
			"a calm node paints the baseline goblin frame")
	for enemy_name in ENEMY_NAMES:
		var rect := stage.find_child(enemy_name, true, false) as TextureRect
		if rect != null:
			_assert_true(rect.modulate.a < 0.5, "%s drops to the low-contrast fog outline" % enemy_name)
	stage.queue_free()

## ---------- 16. V4-53 horizon / seam / ground contact ----------


## One horizon for far/mid/ground/front, a gradient fog band on the树根/地面
## junction, the retired vignette closing the stage edges, enemy feet on the same
## ground band as the party, and one Nearest-Neighbour sampling rule for every
## pixel-art sprite in the stage.
func _test_v453_horizon_seam_and_ground_contact() -> void:
	var session := GameSession.new()
	for stage_size in [STAGE_SIZE, SMALL_SIZE, TINY_SIZE]:
		var stage := _make_stage(stage_size)
		stage.setup(session.roster, session.dungeon_nodes, 2, "哥布林巡逻")
		var view: Vector2 = stage_size
		var state := stage.stage_state()
		_assert_type(state, "horizon_y", TYPE_FLOAT, "stage_state")
		_assert_type(state, "ground_band_top_y", TYPE_FLOAT, "stage_state")
		_assert_type(state, "parallax_rates", TYPE_DICTIONARY, "stage_state")
		_assert_type(state, "seam_mist_rect", TYPE_RECT2, "stage_state")
		_assert_type(state, "seam_mist_visible", TYPE_BOOL, "stage_state")
		_assert_type(state, "edge_vignette_visible", TYPE_BOOL, "stage_state")
		_assert_type(state, "enemy_foot_y", TYPE_FLOAT, "stage_state")
		var horizon := float(state["horizon_y"])
		_assert_true(horizon > 0.0 and horizon < view.y,
			"%s V4-53 horizon sits inside the stage" % str(view))
		_assert_true(is_equal_approx(float(state["ground_band_top_y"]), horizon),
			"%s V4-53 ground band top IS the shared horizon" % str(view))

		# ---- every parallax plate anchors its own root line on that horizon ----
		var rigs: Dictionary = {}
		for rig_name in ["FarScrollRig", "MidScrollRig", "GroundScrollRig", "FrontScrollRig"]:
			var rig := stage.find_child(rig_name, true, false) as Control
			_assert_true(rig != null, "%s V4-53 stage owns %s" % [str(view), rig_name])
			rigs[rig_name] = rig
		var plate_rigs: Array = ["FarScrollRig", "MidScrollRig", "FrontScrollRig"]
		for rig_name in plate_rigs:
			var rig := rigs[rig_name] as Control
			if rig == null:
				continue
			var tiles := _rig_tiles(rig)
			_assert_true(tiles.size() >= 5, "%s V4-53 %s keeps its tile pool" % [str(view), rig_name])
			for tile in tiles:
				var root_y: float = tile.position.y \
					+ tile.size.y * DungeonStage.PLATE_ROOT_RATIO
				_assert_true(absf(root_y - horizon) <= 0.6,
					"%s V4-53 %s tile %s roots on the shared horizon (%.2f vs %.2f)"
						% [str(view), rig_name, str(tile.name), root_y, horizon])
				var bottom: float = tile.position.y + tile.size.y
				_assert_true(bottom >= horizon - 0.01,
					"%s V4-53 %s tile %s overhangs the horizon" % [str(view), rig_name, str(tile.name)])
				_assert_true(bottom <= view.y + 0.01,
					"%s V4-53 %s tile %s never reaches a second horizon at the frame bottom"
						% [str(view), rig_name, str(tile.name)])
		var ground := rigs["GroundScrollRig"] as Control
		if ground != null:
			for tile in _rig_tiles(ground):
				_assert_true(absf(tile.position.y - horizon) <= 0.01,
					"%s V4-53 ground tile %s starts exactly on the horizon"
						% [str(view), str(tile.name)])
				_assert_true(tile.position.y + tile.size.y >= view.y - 0.01,
					"%s V4-53 ground tile %s still reaches the bottom edge"
						% [str(view), str(tile.name)])

		# ---- parallax rates stay camera-anchored (ground is the 1.0 reference) ----
		var rates := state["parallax_rates"] as Dictionary
		_assert_eq(typeof(rates.get("ground", null)), TYPE_FLOAT,
			"%s V4-53 parallax table reports the ground rate" % str(view))
		_assert_true(is_equal_approx(float(rates.get("ground", 0.0)), 1.0),
			"%s V4-53 ground layer is the camera-true 1.0 reference" % str(view))
		_assert_true(float(rates.get("far", 1.0)) < float(rates.get("mid", 1.0)),
			"%s V4-53 far parallax stays slower than mid" % str(view))
		_assert_true(float(rates.get("mid", 1.0)) < float(rates.get("ground", 1.0)),
			"%s V4-53 mid parallax stays slower than the camera" % str(view))
		_assert_true(float(rates.get("front", 0.0)) > float(rates.get("ground", 0.0)),
			"%s V4-53 foreground still rushes past the camera" % str(view))

		# ---- gradient fog band closing the junction ----
		var seam := stage.find_child("GroundSeamMist", true, false) as Sprite2D
		_assert_true(seam != null, "%s V4-53 stage owns the GroundSeamMist band" % str(view))
		if seam != null:
			_assert_eq(seam.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR,
				"%s V4-53 seam band blends with LINEAR sampling" % str(view))
			_assert_true(is_equal_approx(seam.modulate.a, DungeonStage.SEAM_MIST_ALPHA),
				"%s V4-53 seam band keeps its configured opacity" % str(view))
			var gradient := seam.texture as GradientTexture2D
			_assert_true(gradient != null, "%s V4-53 seam band is a GradientTexture2D" % str(view))
			if gradient != null:
				_assert_true(gradient.gradient.offsets.size() >= 3,
					"%s V4-53 seam gradient sets at least three stops" % str(view))
				_assert_true(is_zero_approx(gradient.gradient.colors[0].a)
					and is_zero_approx(gradient.gradient.colors[gradient.gradient.colors.size() - 1].a),
					"%s V4-53 seam gradient stays transparent at both ends" % str(view))
				var mid_slot := gradient.gradient.colors.size() / 2
				_assert_true(gradient.gradient.colors[mid_slot].a > 0.2,
					"%s V4-53 seam gradient peaks on the horizon" % str(view))
			_assert_true(seam.get_parent() == ground,
				"%s V4-53 seam band rides the ground rig" % str(view))
			var expected_rect := state["seam_mist_rect"] as Rect2
			_assert_true(seam.position.is_equal_approx(expected_rect.position),
				"%s V4-53 seam band sits on its reported rect" % str(view))
			_assert_true(seam.position.y < horizon and
				seam.position.y + expected_rect.size.y > horizon,
				"%s V4-53 seam band straddles the horizon" % str(view))
			_assert_true(is_equal_approx(expected_rect.size.y,
				maxf(24.0, view.y * DungeonStage.SEAM_MIST_HEIGHT_RATIO)),
				"%s V4-53 seam band keeps its proportional height" % str(view))
			var party := stage.find_child("PartyStageRig", true, false) as Control
			if ground != null and party != null:
				_assert_eq(seam.get_index(), party.get_index() - 1,
					"%s V4-53 seam band paints over the ground but under the party" % str(view))

		# ---- retired vignette art closes the four stage edges ----
		var vignette := stage.find_child("StageEdgeVignette", true, false) as TextureRect
		_assert_true(vignette != null, "%s V4-53 stage owns the StageEdgeVignette" % str(view))
		if vignette != null:
			_assert_true(vignette.texture != null
				and vignette.texture.resource_path.ends_with("darkness_vignette.png"),
				"%s V4-53 edge closure reuses darkness_vignette.png" % str(view))
			_assert_eq(vignette.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR,
				"%s V4-53 edge closure samples LINEAR" % str(view))
			_assert_eq(vignette.expand_mode, TextureRect.EXPAND_IGNORE_SIZE,
				"%s V4-53 edge closure ignores texture size" % str(view))
			_assert_true(is_equal_approx(vignette.modulate.a, DungeonStage.EDGE_VIGNETTE_ALPHA),
				"%s V4-53 edge closure keeps its opacity" % str(view))
			_assert_true(vignette.size.is_equal_approx(view),
				"%s V4-53 edge closure covers the whole stage" % str(view))
			_assert_true(vignette.position.is_equal_approx(Vector2.ZERO),
				"%s V4-53 edge closure starts at the stage origin" % str(view))
			var front := rigs["FrontScrollRig"] as Control
			var encounter := stage.find_child("StageEncounterLayer", true, false) as Control
			if front != null and encounter != null:
				_assert_true(vignette.get_index() > front.get_index()
					and vignette.get_index() < encounter.get_index(),
					"%s V4-53 edge closure paints over the plates but under the encounter UI"
						% str(view))

		# ---- enemy group joins the party's ground band ----
		var baseline := float(state["party_baseline_y"])
		var enemy_foot := float(state["enemy_foot_y"])
		_assert_true(absf(enemy_foot - (baseline - view.y * DungeonStage.ENEMY_BASELINE_LIFT)) <= 0.01,
			"%s V4-53 enemy foot line sits just behind the party lane" % str(view))
		var group := stage.find_child("EncounterGroup", true, false) as Control
		_assert_true(group != null, "%s V4-53 stage owns the EncounterGroup" % str(view))
		if group != null:
			var group_bottom: float = group.position.y + group.size.y
			_assert_true(absf(group_bottom - enemy_foot) <= 0.6,
				"%s V4-53 enemy group bottom meets the enemy foot line (%.2f vs %.2f)"
					% [str(view), group_bottom, enemy_foot])
			for enemy_name in ENEMY_NAMES:
				var rect := stage.find_child(enemy_name, true, false) as TextureRect
				if rect == null:
					continue
				_assert_eq(rect.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST,
					"%s V4-53 %s samples NEAREST like the party" % [str(view), enemy_name])
				var foot_line: float = rect.position.y + rect.size.y * DungeonStage.ENEMY_FOOT_RATIO \
					+ group.position.y
				_assert_true(absf(foot_line - enemy_foot) <= 1.0,
					"%s V4-53 %s stands its feet on the group line (%.2f vs %.2f)"
						% [str(view), enemy_name, foot_line, enemy_foot])
				_assert_true(_rect_inside(Rect2(group.position + rect.position, rect.size),
					Rect2(Vector2.ZERO, view)),
					"%s V4-53 %s stays inside the stage rect" % [str(view), enemy_name])

		# ---- party sprites + contact shadows keep one Nearest contract ----
		var party := stage.find_child("PartyStageRig", true, false) as Control
		_assert_true(party != null, "%s V4-53 stage owns the party rig" % str(view))
		if party != null:
			var foot := DungeonStage.foot_local()
			var shadow_index := 0
			for child in party.get_children():
				var sprite := child as PixelUnitSprite
				if sprite == null:
					continue
				_assert_eq(sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST,
					"%s V4-53 party sprite %s samples NEAREST" % [str(view), str(sprite.name)])
				var shadow := sprite.get_shadow_node()
				_assert_true(shadow != null and shadow.visible,
					"%s V4-53 party sprite %s keeps its contact shadow" % [str(view), str(sprite.name)])
				if shadow != null:
					_assert_eq(shadow.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST,
						"%s V4-53 contact shadow of %s samples NEAREST" % [str(view), str(sprite.name)])
					_assert_true(shadow.position.is_equal_approx(
						foot + PixelUnitSprite.SHADOW_GROUND_OFFSET * sprite.pixel_scale),
						"%s V4-53 contact shadow of %s lands on the scaled foot line"
							% [str(view), str(sprite.name)])
				_assert_true(is_equal_approx(sprite.position.y + foot.y, baseline),
					"%s V4-53 party sprite %d foot point #%d stays on the baseline"
						% [str(view), shadow_index, shadow_index])
				shadow_index += 1
		stage.queue_free()
## V4-54: five depth planes behind one monotonic parallax ladder. The new blend
## plane owns the mid/road junction, the three fringe sprites ride on top of their
## own tile pools, the party feet sink 2-4px into the road, and the baked road
## enters with an irregular verge instead of a straight cut.
func _test_v454_five_layer_depth_and_kerb() -> void:
	var session := GameSession.new()
	for stage_size in [STAGE_SIZE, SMALL_SIZE, TINY_SIZE]:
		var stage := _make_stage(stage_size)
		stage.setup(session.roster, session.dungeon_nodes, 2, "哥布林巡逻")
		var view: Vector2 = stage_size
		var state := stage.stage_state()
		_assert_type(state, "blend_band_rect", TYPE_RECT2, "stage_state")
		_assert_type(state, "mid_root_rect", TYPE_RECT2, "stage_state")
		_assert_type(state, "mid_fog_rect", TYPE_RECT2, "stage_state")
		_assert_type(state, "front_fringe_rect", TYPE_RECT2, "stage_state")
		_assert_type(state, "foot_contact_sink", TYPE_FLOAT, "stage_state")
		_assert_type(state, "ground_verge_amplitude", TYPE_FLOAT, "stage_state")
		_assert_type(state, "sampling", TYPE_DICTIONARY, "stage_state")

		# ---- five planes exist, paint back-to-front, and speed up frontward ----
		var rigs: Array[Control] = []
		var last_index := -1
		for rig_name in ["FarScrollRig", "MidScrollRig", "BlendScrollRig",
				"GroundScrollRig", "FrontScrollRig"]:
			var rig := stage.find_child(rig_name, true, false) as Control
			_assert_true(rig != null, "%s V4-54 stage owns the %s plane" % [str(view), rig_name])
			rigs.append(rig)
			if rig == null:
				continue
			_assert_true(rig.get_index() > last_index,
				"%s V4-54 %s paints in front of the plane behind it" % [str(view), rig_name])
			last_index = rig.get_index()
		var rates := state["parallax_rates"] as Dictionary
		var ladder: Array[String] = ["far", "mid", "blend", "ground", "front"]
		var previous_rate := -1.0
		for key in ladder:
			_assert_eq(typeof(rates.get(key, null)), TYPE_FLOAT,
				"%s V4-54 the parallax table reports the %s plane" % [str(view), key])
			var rate := float(rates.get(key, 0.0))
			_assert_true(rate > previous_rate,
				"%s V4-54 the %s plane stays slower than the plane behind it" % [str(view), key])
			previous_rate = rate
		_assert_true(is_equal_approx(float(rates.get("far", 0.0)), DungeonStage.FAR_PARALLAX),
			"%s V4-54 far keeps its 0.15-0.2 haze rate" % str(view))
		_assert_true(is_equal_approx(float(rates.get("blend", 0.0)), DungeonStage.BLEND_PARALLAX),
			"%s V4-54 blend keeps its 0.7-0.8 transition rate" % str(view))
		_assert_true(is_equal_approx(float(rates.get("front", 0.0)), DungeonStage.FRONT_PARALLAX),
			"%s V4-54 front still rushes past the camera" % str(view))

		# ---- the blend plane owns the junction band ----
		var horizon := float(state["horizon_y"])
		var blend_rect: Rect2 = state["blend_band_rect"]
		_assert_true(blend_rect.size.x >= view.x - 0.5,
			"%s V4-54 the blend band spans the stage width" % str(view))
		_assert_true(blend_rect.position.y < horizon
			and blend_rect.position.y + blend_rect.size.y > horizon,
			"%s V4-54 the blend band straddles the junction" % str(view))
		var blend_rig := rigs[2] as Control
		if blend_rig != null:
			var blend_tiles := _rig_tiles(blend_rig)
			_assert_true(blend_tiles.size() >= 5,
				"%s V4-54 BlendScrollRig keeps its tile pool" % str(view))
			for tile in blend_tiles:
				_assert_true(absf(tile.position.y - blend_rect.position.y) <= 0.6,
					"%s V4-54 blend tile %s starts on the junction band"
						% [str(view), str(tile.name)])
				_assert_true(absf(tile.size.y - blend_rect.size.y) <= 0.6,
					"%s V4-54 blend tile %s fills the junction band"
						% [str(view), str(tile.name)])
				_assert_true(tile.modulate.is_equal_approx(DungeonStage.BLEND_TINT),
					"%s V4-54 blend tile %s keeps the cool moss tint"
						% [str(view), str(tile.name)])

		# ---- every plane honours the reported sampling contract ----
		var sampling := state["sampling"] as Dictionary
		for key in ladder:
			var mode := str(sampling.get(key, ""))
			_assert_true(mode == "nearest" or mode == "linear",
				"%s V4-54 sampled %s plane is nearest or linear (got %s)" % [str(view), key, mode])
		for i in range(mini(rigs.size(), ladder.size())):
			var rig := rigs[i] as Control
			if rig == null:
				continue
			var expected := CanvasItem.TEXTURE_FILTER_LINEAR
			if str(sampling.get(ladder[i], "")) == "nearest":
				expected = CanvasItem.TEXTURE_FILTER_NEAREST
			for tile in _rig_tiles(rig):
				_assert_eq(tile.texture_filter, expected,
					"%s V4-54 %s tile %s honours the %s contract"
						% [str(view), ladder[i], str(tile.name), str(sampling.get(ladder[i], ""))])

		# ---- tree-base fringes close the mid/road junction ----
		var mid := rigs[1] as Control
		var front := rigs[4] as Control
		var mid_root := stage.find_child("MidRootBand", true, false) as Sprite2D
		var mid_fog := stage.find_child("MidGroundFog", true, false) as Sprite2D
		var fringe := stage.find_child("FrontBottomFringe", true, false) as Sprite2D
		var mid_root_rect: Rect2 = state["mid_root_rect"]
		var mid_fog_rect: Rect2 = state["mid_fog_rect"]
		var front_rect: Rect2 = state["front_fringe_rect"]
		var band_specs: Array = [
			[mid_root, "MidRootBand", mid, DungeonStage.MID_ROOT_ALPHA, mid_root_rect],
			[mid_fog, "MidGroundFog", mid, DungeonStage.MID_FOG_ALPHA, mid_fog_rect],
			[fringe, "FrontBottomFringe", front, DungeonStage.FRONT_FRINGE_ALPHA, front_rect],
		]
		for spec in band_specs:
			var band := spec[0] as Sprite2D
			var band_name := str(spec[1])
			var band_parent := spec[2] as Control
			var band_alpha := float(spec[3])
			var band_rect: Rect2 = spec[4]
			_assert_true(band != null, "%s V4-54 stage owns the %s fringe" % [str(view), band_name])
			if band == null or band_parent == null or band.texture == null:
				continue
			_assert_eq(band.centered, false,
				"%s V4-54 %s draws from its top-left corner" % [str(view), band_name])
			_assert_eq(band.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST,
				"%s V4-54 %s samples NEAREST like the characters" % [str(view), band_name])
			_assert_true(is_equal_approx(band.modulate.a, band_alpha),
				"%s V4-54 %s keeps its configured opacity" % [str(view), band_name])
			_assert_true(band.get_parent() == band_parent,
				"%s V4-54 %s rides its own depth plane" % [str(view), band_name])
			_assert_true(absf(band.position.y - band_rect.position.y) <= 0.6,
				"%s V4-54 %s starts on its reported band" % [str(view), band_name])
			var painted_h := float(band.texture.get_height()) * band.scale.y
			_assert_true(absf(painted_h - band_rect.size.y) <= 0.6,
				"%s V4-54 %s fills its band height (%.2f vs %.2f)"
					% [str(view), band_name, painted_h, band_rect.size.y])
			_assert_true(band.get_index() >= _rig_tiles(band_parent).size(),
				"%s V4-54 %s paints above the tile pool" % [str(view), band_name])
			if band_name == "FrontBottomFringe":
				_assert_true(absf(band_rect.position.y + band_rect.size.y - view.y) <= 0.6,
					"%s V4-54 the bottom fringe reaches the frame edge" % str(view))
			else:
				_assert_true(band_rect.position.y < horizon,
					"%s V4-54 %s hangs above the junction" % [str(view), band_name])
		_assert_true(mid_fog_rect.size.y >= 48.0 and mid_fog_rect.size.y <= 64.0,
			"%s V4-54 the mid haze band stays inside the 48-64px spec" % str(view))
		if mid_fog != null:
			var fog_gradient := mid_fog.texture as GradientTexture2D
			_assert_true(fog_gradient != null,
				"%s V4-54 the mid haze is a GradientTexture2D" % str(view))
			if fog_gradient != null:
				var stops := fog_gradient.gradient.colors
				_assert_true(stops.size() >= 3,
					"%s V4-54 the mid haze gradient sets at least three stops" % str(view))
				_assert_true(is_zero_approx(stops[0].a) and is_zero_approx(stops[stops.size() - 1].a),
					"%s V4-54 the mid haze vanishes at both ends" % str(view))

		# ---- the party feet sink 2-4px into the road ----
		var sink := float(state["foot_contact_sink"])
		_assert_true(sink >= 2.0 and sink <= 4.0,
			"%s V4-54 contact sink stays in the 2-4px spec (%.2f)" % [str(view), sink])
		_assert_true(is_equal_approx(sink, DungeonStage.FOOT_CONTACT_SINK),
			"%s V4-54 contact sink matches the reported constant" % str(view))
		var baseline := float(state["party_baseline_y"])
		var nominal := view.y * DungeonStage.PARTY_BASELINE_RATIO - sink
		var foot_y := DungeonStage.foot_local().y
		var lane_upper := maxf(0.0, view.y - DungeonStage.sprite_size().y) + foot_y
		if nominal >= foot_y and nominal <= lane_upper:
			_assert_true(absf(baseline - nominal) <= 0.01,
				"%s V4-54 the party lane sinks the nominal ratio by the contact sink" % str(view))
		else:
			_assert_true(baseline >= foot_y and baseline <= maxf(lane_upper, foot_y),
				"%s V4-54 the cramped stage clamps the party lane inside its sprite bounds"
					% str(view))
		_assert_true(baseline > horizon,
			"%s V4-54 the party lane stands in front of the junction" % str(view))
		stage.queue_free()

	# ---- the blend strip and the baked road edge, checked once per resource ----
	var strip := DungeonStage.blend_strip_texture()
	_assert_true(strip != null and strip.get_width() >= 128 and strip.get_height() >= 64,
		"V4-54 the blend strip stays a real hand-drawn-sized texture")
	if strip != null:
		var strip_img := strip.get_image()
		if strip_img != null:
			var strip_w := strip_img.get_width()
			# The top edge must melt into the mid plate; the bottom edge carries the
			# fern / vine feet and is covered by the road strip that paints over it.
			var top_clear := true
			for x in range(0, strip_w, 8):
				if strip_img.get_pixel(x, 0).a > 0.02:
					top_clear = false
			_assert_true(top_clear, "V4-54 the blend strip fades out at its top edge")
			var strip_h := strip_img.get_height()
			var top_alpha := 0.0
			var bottom_alpha := 0.0
			for y in range(strip_h):
				for x in range(0, strip_w, 4):
					var a := strip_img.get_pixel(x, y).a
					if y < strip_h / 4:
						top_alpha += a
					elif y >= strip_h / 2:
						bottom_alpha += a
			_assert_true(bottom_alpha > top_alpha * 1.5,
				"V4-54 the blend strip roots itself toward its bottom edge")

	var ground_img := DungeonStage.ground_strip_texture().get_image()
	_assert_true(ground_img != null, "V4-54 the road strip bakes into a readable image")
	if ground_img != null:
		var gw := ground_img.get_width()
		var gh := ground_img.get_height()
		_assert_true(gw >= 64 and gh >= 16,
			"V4-54 the road strip keeps real tile dimensions (%dx%d)" % [gw, gh])
		var tops := PackedInt32Array()
		tops.resize(gw)
		for x in range(gw):
			var top := gh
			for y in range(gh):
				if ground_img.get_pixel(x, y).a > 0.02:
					top = y
					break
			tops[x] = top
		var lo := gh
		var hi := 0
		var distinct := {}
		for x in range(gw):
			lo = mini(lo, tops[x])
			hi = maxi(hi, tops[x])
			distinct[tops[x]] = true
		_assert_true(hi - lo >= 3,
			"V4-54 the carved verge undulates instead of cutting straight (spread %d px)"
				% (hi - lo))
		_assert_true(distinct.size() >= 6,
			"V4-54 the carved verge uses %d distinct heights" % distinct.size())
		_assert_true(absi(tops[0] - tops[gw - 1]) <= 2,
			"V4-54 the carved verge wraps without a seam (%d vs %d)" % [tops[0], tops[gw - 1]])
		_assert_true(DungeonStage.GROUND_VERGE_AMPLITUDE >= 8.0,
			"V4-54 the verge amplitude stays visibly irregular")
		_assert_true(DungeonStage.GROUND_FAR_DARKEN < 1.0,
			"V4-54 the distant road rows stay darker than the near rows")
		# Far rows must read darker than the row right under the player's feet.
		var far_row := -1
		var near_row := gh - 2
		for y in range(gh):
			var opaque := 0
			for x in range(gw):
				if ground_img.get_pixel(x, y).a > 0.5:
					opaque += 1
			if float(opaque) / float(gw) >= 0.9:
				far_row = y
				break
		if far_row >= 0 and near_row > far_row:
			var far_lum := _row_luminance(ground_img, far_row)
			var near_lum := _row_luminance(ground_img, near_row)
			_assert_true(near_lum > far_lum + 0.02,
				"V4-54 the near road rows stay brighter than the distant ones (%.3f vs %.3f)"
					% [near_lum, far_lum])


func _row_luminance(img: Image, y: int) -> float:
	var total := 0.0
	var count := 0
	for x in range(img.get_width()):
		var px := img.get_pixel(x, y)
		if px.a <= 0.5:
			continue
		total += (px.r + px.g + px.b) / 3.0
		count += 1
	if count <= 0:
		return -1.0
	return total / float(count)
